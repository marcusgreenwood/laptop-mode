import AppKit

@MainActor enum Input {
  static var selectedDisplay: CGDirectDisplayID?
  static var displayID: CGDirectDisplayID { selectedDisplay ?? CGMainDisplayID() }
  private static var held = false
  private static var lastClick: (TimeInterval, CGPoint)?
  static func point(_ packet: PointerPacket) -> CGPoint {
    let bounds = CGDisplayBounds(displayID)
    let pos = packet.position
    let target = CGPoint(x:bounds.minX + (pos.x*(bounds.width-1)).rounded(),
                         y:bounds.minY + (pos.y*(bounds.height-1)).rounded())
    guard AXIsProcessTrusted() else {return target}
    let e = CGEvent(mouseEventSource: nil,mouseType:held ? .leftMouseDragged : .mouseMoved,
                    mouseCursorPosition:target,mouseButton:.left)
    e?.flags = []
    e?.post(tap:.cghidEventTap)
    return target
  }
  // macOS matches the hardware classification bits as well as Control for
  // Mission Control, App Exposé and horizontal Space navigation.
  static func keyboardFlags(_ code: CGKeyCode, modifiers: CGEventFlags) -> CGEventFlags {
    (123...126).contains(code) ? modifiers.union([.maskSecondaryFn, .maskNumericPad]) : modifiers
  }
  static func apply(_ command: LabInput, at point:CGPoint? = nil) {
    guard command.acceptable, AXIsProcessTrusted() else { return }
    let source = CGEventSource(stateID: .privateState)
    var flags: CGEventFlags = []
    func setModifiers(_ mods: [String]) {
      if mods.contains("ShiftLeft") { flags.insert(.maskShift) }
      if mods.contains("MetaLeft") { flags.insert(.maskCommand) }
      if mods.contains("AltLeft") { flags.insert(.maskAlternate) }
      if mods.contains("ControlLeft") { flags.insert(.maskControl) }
    }
    var count: Int64 = 1
    func mouse(_ type: CGEventType, _ point: CGPoint) {
      let e = CGEvent(
        mouseEventSource: source, mouseType: type, mouseCursorPosition: point,
        mouseButton: type == .rightMouseDown || type == .rightMouseUp ? .right : .left)
      e?.flags = flags
      if type != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: count) }
      e?.post(tap: .cghidEventTap)
    }
    func key(_ code: CGKeyCode, _ text: String? = nil) {
      for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else {
          continue
        }
        e.flags = keyboardFlags(code, modifiers: flags)
        if let text {
          Array(text.utf16).withUnsafeBufferPointer { chars in
            e.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars.baseAddress)
          }
        }
        e.post(tap: .cghidEventTap)
      }
    }
    let screen = CGDisplayBounds(displayID)
    let location = point ?? CGEvent(source: nil)?.location ?? .zero
    switch command {
    case .move(let x, let y):
      mouse(
        held ? .leftMouseDragged : .mouseMoved,
        CGPoint(
          x: max(screen.minX, min(screen.maxX - 1, location.x + CGFloat(x))),
          y: max(screen.minY, min(screen.maxY - 1, location.y + CGFloat(y)))))
    case .key(let code, let mods):
      guard let keyCode = LabInput.keyCodes[code] else { return }
      setModifiers(mods)
      key(keyCode)
    case .wheel(let x, let y):
      CGEvent(
        scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(-y),
        wheel2: Int32(-x), wheel3: 0)?.post(tap: .cghidEventTap)
    case .up:
      if held { mouse(.leftMouseUp, location) }
      held = false
    case .down:
      guard !held, screen.contains(location) else { return }
      held = true
      mouse(.leftMouseDown, location)
    case .press, .click:
      guard !held, screen.contains(location) else { return }
      if case .press(let button, let mods) = command {
        setModifiers(mods)
        if button == 2 {
          mouse(.rightMouseDown, location)
          mouse(.rightMouseUp, location)
          return
        }
      }
      let now = ProcessInfo.processInfo.systemUptime
      if let lastClick, now - lastClick.0 < NSEvent.doubleClickInterval,
        hypot(location.x - lastClick.1.x, location.y - lastClick.1.y) < 5
      {
        count = 2
      }
      lastClick = count == 2 ? nil : (now, location)
      mouse(.leftMouseDown, location)
      mouse(.leftMouseUp, location)
    case .delete: key(51)
    case .enter: key(36)
    case .text(let text): key(0, text)
    }
  }
}
