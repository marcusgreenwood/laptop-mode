import AppKit
import CoreAudio

// The phone chooses an identifier from this Mac's applications, never a path
// or URL. Resolve it again on every launch, including after an app update.
@MainActor final class VoiceAgent {
  static func applications() -> [String: URL] {
    var result = [String: URL]()
    for directory in [
      URL(fileURLWithPath: "/Applications"),
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ] {
      let items = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      for url in items ?? [] where url.pathExtension == "app" {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
          bundle.executableURL != nil, result[id] == nil,
          id != Bundle.main.bundleIdentifier, !id.isEmpty
        else { continue }
        result[id] = url
      }
    }
    return result
  }

  private var originalInput: AudioDeviceID?
  private var loopback: AudioDeviceID?
  private var app: NSRunningApplication?
  private var buttonStarted = false
  private var finished = false
  var focused: Bool { app?.isActive == true && app?.isTerminated == false }

  private static func defaultInput(_ change: AudioDeviceID? = nil) -> AudioDeviceID? {
    var key = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultInputDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = change ?? 0
    var size = UInt32(MemoryLayout.size(ofValue: id))
    let system = AudioObjectID(kAudioObjectSystemObject)
    if change != nil && AudioObjectSetPropertyData(system, &key, 0, nil, size, &id) != noErr {
      return nil
    }
    guard AudioObjectGetPropertyData(system, &key, 0, nil, &size, &id) == noErr, id != 0 else {
      return nil
    }
    return id
  }

  enum Failure: String, Error { case launch, button, route, focus }
  func prepare(_ target: VoiceTarget, automatic: Bool) async throws {
    try Task.checkCancellation()
    guard !finished, let url = Self.applications()[target.bundleID] else { throw Failure.launch }
    if target.useSystemInput {
      guard let previous = Self.defaultInput(), let device = PhoneMicrophone.loopback() else {
        throw Failure.route
      }
      if device != previous {
        originalInput = previous
        loopback = device
        guard Self.defaultInput(device) == device else { throw Failure.route }
      }
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    let running = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    guard running.bundleIdentifier == target.bundleID else { throw Failure.launch }
    app = running
    let began = ContinuousClock.now
    while began.duration(to: .now) < .seconds(6) {
      try Task.checkCancellation()
      guard !finished, !running.isTerminated else { throw Failure.launch }
      if focused {
        if !automatic { return }
        if let button = findButton(start: true) {
          guard focused, AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
          else { throw Failure.button }
          buttonStarted = true
          return
        }
      }
      try await Task.sleep(for: .milliseconds(300))
    }
    throw focused ? Failure.button : Failure.focus
  }

  private func findButton(start: Bool) -> AXUIElement? {
    guard let app, !app.isTerminated else { return nil }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.08)
    func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
      var value: CFTypeRef?
      guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
        return nil
      }
      return value
    }
    guard let window = read(root, kAXFocusedWindowAttribute) ?? read(root, kAXMainWindowAttribute),
      CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return nil }
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(350))
    var queue = [window as! AXUIElement]
    var index = 0
    while index < queue.count && index < 450 && ContinuousClock.now < deadline {
      let node = queue[index]
      index += 1
      if read(node, kAXRoleAttribute) as? String == kAXButtonRole {
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
          if let label = read(node, attribute) as? String, VoiceTarget.matches(label, start: start),
            read(node, kAXEnabledAttribute) as? Bool != false
          {
            return node
          }
        }
      } else if let children = read(node, kAXChildrenAttribute) as? [AXUIElement] {
        queue.append(contentsOf: children.prefix(max(0, 450 - queue.count)))
      }
    }
    return nil
  }

  func finish() {
    guard !finished else { return }
    finished = true
    if buttonStarted, let button = findButton(start: false) {
      AXUIElementPerformAction(button, kAXPressAction as CFString)
    }
    if let originalInput, let loopback, Self.defaultInput() == loopback {
      _ = Self.defaultInput(originalInput)
    }
  }
}
