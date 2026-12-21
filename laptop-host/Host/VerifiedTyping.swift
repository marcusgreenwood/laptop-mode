import AppKit

// Only status codes travel back to the phone. Never read the full document.
@MainActor enum VerifiedTyping {
  private static func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
  }

  private static func selection(_ field: AXUIElement) -> CFRange? {
    guard let raw = read(field, kAXSelectedTextRangeAttribute),
          CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
    return range
  }

  // A ChatGPT conversation can take focus from the composer after a reply.
  // Restore it only for a single unambiguous text area in the active window.
  private static func chatEditor(_ window: CFTypeRef) -> AXUIElement? {
    guard CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
    var stack = [window as! AXUIElement]
    var editor: AXUIElement?
    let deadline = ContinuousClock.now + .milliseconds(500)
    for _ in 0..<500 {
      guard let node = stack.popLast(), ContinuousClock.now < deadline else { break }
      let role = read(node, kAXRoleAttribute) as? String
      if role == kAXTextAreaRole || role == kAXTextFieldRole {
        if read(node, kAXFocusedAttribute) as? Bool == true { return node }
        if role == kAXTextAreaRole {
          guard editor == nil else { return nil }
          editor = node
        }
        continue
      }
      if let children = read(node, kAXChildrenAttribute) as? [AXUIElement] {
        stack.append(contentsOf: children.suffix(500))
      }
    }
    return editor
  }

  static func run(_ text: String, authorized: () -> Bool) async -> String {
    guard authorized(), AXIsProcessTrusted(), !text.isEmpty, text.utf8.count <= 4096,
          text.rangeOfCharacter(from: .controlCharacters) == nil,
          !text.contains(where: { $0.isNewline }), let app = NSWorkspace.shared.frontmostApplication
    else { return "blocked" }
    // Pin all key events to the original process even if focus changes.
    func key(_ code: CGKeyCode, text: String? = nil) -> Bool {
      guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return false }
      for event in [down, up] {
        event.flags = []
        if let text {
          Array(text.utf16).withUnsafeBufferPointer { chars in
            event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars.baseAddress)
          }
        }
        event.postToPid(app.processIdentifier)
      }
      return true
    }
    func typeKeys(while focused: () -> Bool) -> Bool {
      guard text.allSatisfy({ $0.utf16.count <= 20 }) else { return false }
      var part = ""
      for char in text {
        if part.utf16.count + char.utf16.count > 20 {
          guard focused(), key(0, text: part) else { return false }
          part = ""
        }
        part.append(char)
      }
      return focused() && key(0, text: part)
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.25)
    let direct = read(root, kAXFocusedUIElementAttribute)
    if let direct, CFGetTypeID(direct) == AXUIElementGetTypeID(),
       read(direct as! AXUIElement, kAXSubroleAttribute) as? String == "AXSecureTextField" {
      return "secure"
    }
    // ChatGPT can have a live caret while exposing neither AXFocusedUIElement
    // nor a text range. Send ordinary keys to its active process in that case.
    #if TYPING_FIXTURE
    let useKeyboard = true
    #else
    let useKeyboard = ["com.openai.codex", "com.openai.chat"].contains(app.bundleIdentifier ?? "")
    #endif
    if useKeyboard {
      let window = read(root, kAXFocusedWindowAttribute)
      func active() -> Bool {
        authorized() && app.isActive && !app.isTerminated
          && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
      }
      func sameWindow() -> Bool {
        guard active() else { return false }
        guard let window else { return true }
        guard let current = read(root, kAXFocusedWindowAttribute) else { return false }
        return CFEqual(window, current)
      }
      let editor = window.flatMap { chatEditor($0) }
      guard sameWindow() else { return "changed" }
      if let editor {
        guard read(editor, kAXSubroleAttribute) as? String != "AXSecureTextField" else { return "secure" }
        if read(editor, kAXFocusedAttribute) as? Bool == false {
          _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          try? await Task.sleep(for: .milliseconds(80))
          guard sameWindow() else { return "changed" }
        }
      }
      guard typeKeys(while: active) else { return "unconfirmed" }
      // Give the web editor time to apply the final input event before Return.
      do { try await Task.sleep(for: .milliseconds(100)) } catch { return "unconfirmed" }
      guard sameWindow() else { return "changed" }
      if let editor, read(editor, kAXFocusedAttribute) as? Bool == false { return "unconfirmed" }
      return key(36, text: "\r") ? "dispatched" : "unconfirmed"
    }
    guard let direct, CFGetTypeID(direct) == AXUIElementGetTypeID() else { return "focus" }
    let field = direct as! AXUIElement
    AXUIElementSetMessagingTimeout(field, 0.25)
    guard read(field, kAXSubroleAttribute) as? String != "AXSecureTextField",
          let initial = selection(field) else { return "focus" }
    func focused() -> Bool {
      guard authorized(), app.isActive else { return false }
      guard let current = read(root, kAXFocusedUIElementAttribute) else { return false }
      return CFEqual(field, current)
    }
    var range = CFRange(location: initial.location, length: text.utf16.count)
    guard let query = AXValueCreate(.cfRange, &range), focused() else { return "focus" }
    var writable = DarwinBoolean(false)
    if AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable) == .success,
       writable.boolValue {
      guard AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString) == .success
      else { return "focus" }
    } else if !typeKeys(while: focused) {
      return "unconfirmed"
    }
    for _ in 0..<15 {
      try? await Task.sleep(for: .milliseconds(40))
      guard focused() else { return "unconfirmed" }
      guard let now = selection(field), now.location == range.location + range.length else { continue }
      var inserted: CFTypeRef?
      guard AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
          query, &inserted) == .success, inserted as? String == text, focused() else { continue }
      return key(36, text: "\r") ? "entered" : "unconfirmed"
    }
    return "unconfirmed"
  }
}
