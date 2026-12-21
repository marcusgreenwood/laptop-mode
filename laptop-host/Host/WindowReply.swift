import AppKit
import ScreenCaptureKit
import Vision

// Compare text, not pixels. Moving an existing line while the conversation
// scrolls, or wrapping it at a different word, shouldn't count as a reply.
enum ReplyDifference {
  // Remove OCR icon noise before matching or counting stable frames. Work in
  // whole characters so multi-scalar emoji leave no detached modifiers.
  static func cleanLine(_ raw: String) -> String {
    var text = ""
    var space = false
    for character in raw {
      guard let first = character.unicodeScalars.first else { continue }
      if character.isWhitespace { space = true; continue }
      switch first.properties.generalCategory {
      case .control, .format, .unassigned, .privateUse: continue
      default: break
      }
      if first == "\u{FFFD}" || first == "\u{FFFC}" { continue }
      if character.unicodeScalars.contains("\u{20E3}") {
        if space && !text.isEmpty { text.append(" ") }
        text.unicodeScalars.append(first)
        space = false
        continue
      }
      if first.properties.isEmojiPresentation ||
          character.unicodeScalars.contains("\u{FE0F}") ||
          "•◦▪▫●○◆◇■□▶▷▸★☆✓✔✗✘⌘⏎".contains(character) {
        space = true
        continue
      }
      if space && !text.isEmpty && !".,!?…:;)]}".contains(character) { text.append(" ") }
      text.append(character)
      space = false
    }
    return text
  }

  static func extract(before: [String], after: [String], prompt: String) -> String {
    func key(_ s: String) -> String {
      s.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    let old = before.map { key(cleanLine($0)) }.filter { !$0.isEmpty }
    let previous = Set(old)
    let joined = old.joined()
    let question = key(cleanLine(prompt))
    let lines = after.map(cleanLine).map { ($0, key($0)) }
    var start = 0
    if !question.isEmpty {
      // Ignore history newly revealed above a (possibly wrapped) outgoing message.
      for i in lines.indices where question.hasPrefix(lines[i].1) && !lines[i].1.isEmpty {
        var candidate = ""
        for j in i..<lines.count {
          candidate += lines[j].1
          if candidate == question { start = j + 1; break }
          if !question.hasPrefix(candidate) { break }
        }
        if start > 0 { break }
      }
    }
    guard !old.isEmpty || start > 0 else { return "" }
    var result = [String]()
    for (line, normalized) in lines.dropFirst(start) {
      guard !normalized.isEmpty, !previous.contains(normalized),
            normalized != question, !(normalized.count >= 6 && joined.contains(normalized)),
            !["copy", "regenerate", "goodresponse", "badresponse", "readaloud",
              "stopgenerating", "thinking", "chatgpt", "askanything"].contains(normalized)
      else { continue }
      if start == 0 && normalized.count >= 5 && question.contains(normalized) { continue }
      result.append(line)
    }
    return result.joined(separator: "\n")
  }
}

// Compare the entire visible response, including any changes beyond the
// Shortcuts output limit. Empty frames and generation indicators reset the count.
struct ReplyStability {
  private var previous = ""
  private var matches = 0

  mutating func observe(_ text: String, generating: Bool) -> String? {
    let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !generating, !content.isEmpty else {
      matches = 0
      previous = ""
      return nil
    }
    matches = content == previous ? matches + 1 : 1
    previous = content
    return matches >= 3 ? String(content.prefix(4000)) : nil
  }
}

@available(macOS 14, *)
struct WindowReply {
  let window: SCWindow
  let before: [String]

  @MainActor static func frontWindow() async throws -> SCWindow {
    guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier != "com.apple.loginwindow"
      else { throw CancellationError() }
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    guard app.isActive, let window = content.windows.first(where: {
      $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 &&
        $0.isOnScreen && $0.frame.width > 80 && $0.frame.height > 60
    }) else { throw CancellationError() }
    return window
  }

  @MainActor var active: Bool {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == window.owningApplication?.processID
  }

  @MainActor static func begin() async throws -> Self {
    let window = try await frontWindow()
    let lines = try await scan(window)
    let sample = Self(window: window, before: lines)
    guard try await sample.sameWindow() != nil else { throw CancellationError() }
    return sample
  }

  @MainActor func sameWindow() async throws -> SCWindow? {
    guard active else { return nil }
    let current = try await Self.frontWindow()
    return current.windowID == window.windowID ? current : nil
  }

  // ChatGPT can pause for tools or reasoning while a partial answer is visible.
  // Only inspect button labels, never the editor or conversation contents via AX.
  @MainActor private func generating() -> Bool {
    guard let owner = window.owningApplication,
          ["com.openai.codex", "com.openai.chat"].contains(owner.bundleIdentifier) else { return false }
    func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
      var value: CFTypeRef?
      guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
      return value
    }
    let root = AXUIElementCreateApplication(owner.processID)
    AXUIElementSetMessagingTimeout(root, 0.08)
    guard let raw = read(root, kAXFocusedWindowAttribute),
          CFGetTypeID(raw) == AXUIElementGetTypeID() else { return false }
    var stack = [raw as! AXUIElement]
    let deadline = ContinuousClock.now + .milliseconds(180)
    let labels = ["stop", "stop generating", "stop response", "stop streaming", "stop responding"]
    for _ in 0..<350 {
      guard let node = stack.popLast(), ContinuousClock.now < deadline else { break }
      if read(node, kAXRoleAttribute) as? String == kAXButtonRole {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
          guard let name = read(node, key) as? String else { continue }
          if labels.contains(name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)),
             read(node, kAXEnabledAttribute) as? Bool != false { return true }
        }
      } else if let children = read(node, kAXChildrenAttribute) as? [AXUIElement] {
        stack.append(contentsOf: children.suffix(350))
      }
    }
    return false
  }

  @MainActor func waitForReply(prompt: String, authorized: () -> Bool) async throws -> String? {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(90)
    var next = clock.now + .seconds(1)
    var stability = ReplyStability()
    while next <= deadline {
      try await clock.sleep(until: next)
      guard authorized(), let current = try await sameWindow() else { throw CancellationError() }
      let after = try await Self.scan(current)
      try Task.checkCancellation()
      guard active, authorized() else { throw CancellationError() }
      let text = ReplyDifference.extract(before: before, after: after, prompt: prompt)
      let busy = after.contains { ["stop generating", "stop responding"].contains(ReplyDifference.cleanLine($0).lowercased()) }
        || (!text.isEmpty && generating())
      if let result = stability.observe(text, generating: busy) { return result }
      // Anchor to the original cadence without stacking scans on a slow Mac.
      repeat { next += .seconds(1) } while next <= clock.now
    }
    return nil
  }

  private static func scan(_ window: SCWindow) async throws -> [String] {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    let scale = min(2.0, 3200 / max(window.frame.width, window.frame.height))
    config.width = Int(window.frame.width * scale)
    config.height = Int(window.frame.height * scale)
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
  }
}
