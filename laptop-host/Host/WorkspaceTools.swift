import AppKit
import Carbon
import CoreAudio
import IOKit.ps

@MainActor enum WorkspaceTools {
    static func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        AXUIElementSetMessagingTimeout(element, 0.06)
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }
    static func node(_ element: AXUIElement, _ key: String) -> AXUIElement? {
        guard let raw = read(element, key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        var rect = CGRect.zero
        guard let p = read(element, kAXPositionAttribute), let s = read(element, kAXSizeAttribute),
            CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
            AXValueGetValue(p as! AXValue, .cgPoint, &rect.origin),
            AXValueGetValue(s as! AXValue, .cgSize, &rect.size)
        else { return nil }
        return rect
    }
    static func battery() -> String {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return "AC" }
        for source in list {
            if let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                let n = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0
            {
                return "\(100*n/max)%" + (d["Is Charging"] as? Bool == true ? " ⚡" : "")
            }
        }
        return "AC"
    }
    static func listening() -> Bool {
        var device: UInt32 = 0
        var running: UInt32 = 0
        var size: UInt32 = 4
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: 0)
        guard
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
                == noErr
        else { return false }
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
    }
    static func keyboard() -> String {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        else { return "" }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }
    static func run(_ request: DesktopTool) throws -> DesktopTool {
        var result = DesktopTool(action: request.action, detail: "Done")
        if request.action == "loginReady" || request.action == "loginSubmit" {
            guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
                session["CGSSessionScreenIsLocked"] as? Bool == true,
                session["kCGSSessionOnConsoleKey"] as? Bool == true,
                let field = node(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute),
                read(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole,
                read(field, kAXFocusedAttribute) as? Bool == true
            else { throw LinkError.denied }
            var pid: pid_t = 0
            guard AXUIElementGetPid(field, &pid) == .success,
                let owner = NSRunningApplication(processIdentifier: pid),
                owner.bundleIdentifier == "com.apple.loginwindow",
                owner.executableURL?.path
                    == "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"
            else { throw LinkError.denied }
            if request.action == "loginReady" { return result }
            guard let data = request.data, (1...512).contains(data.count),
                let value = String(data: data, encoding: .utf8), !value.contains(where: { $0.isNewline }),
                AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, value as CFString) == .success
            else { throw LinkError.denied }
            if AXUIElementPerformAction(field, kAXConfirmAction as CFString) != .success {
                AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
                throw LinkError.denied
            }
            result.detail = "Login submitted. Check your Mac."
            return result
        }
        if request.action == "power" {
            let args: [String]
            switch request.name {
            case "sleep": args = ["sleepnow"]
            case "wake": args = ["-u", "-t", "5"]
            case "lock":
                let source = CGEventSource(stateID: .privateState)
                guard let down = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: true),
                    let up = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: false)
                else { throw LinkError.denied }
                down.flags = [.maskControl, .maskCommand]
                up.flags = down.flags
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                result.detail = "Lock requested"
                return result
            default: throw LinkError.denied
            }
            let process = Process()
            process.executableURL = URL(
                fileURLWithPath: request.name == "wake" ? "/usr/bin/caffeinate" : "/usr/bin/pmset")
            process.arguments = args
            try process.run()
            result.detail = request.name == "wake" ? "Display wake requested" : "Sleep requested"
            return result
        }
        guard let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier,
            bundle != "com.apple.loginwindow"
        else { throw LinkError.denied }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let screen = CGDisplayBounds(Input.displayID)
        let window = node(root, kAXFocusedWindowAttribute)
        switch request.action {
        case "shortcut":
            guard request.name == bundle, let bytes = request.data,
                let chord = try? JSONDecoder().decode(LabInput.self, from: bytes),
                case .key = chord, chord.acceptable, app.isActive, AXIsProcessTrusted()
            else { throw LinkError.denied }
            Input.apply(chord)
        case "context":
            var values = [
                "bundle": bundle, "app": app.localizedName ?? bundle, "keyboard": keyboard(),
                "mic": listening() ? "yes" : "no", "battery": battery(),
            ]
            if let field = node(root, kAXFocusedUIElementAttribute),
                let role = read(field, kAXRoleAttribute) as? String,
                [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
                read(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
            {
                values["editor"] = "yes"
                if let rect = frame(field), screen.intersects(rect) {
                    values["x"] = String((rect.midX - screen.minX) / screen.width)
                    values["y"] = String((rect.midY - screen.minY) / screen.height)
                }
            }
            if let window, let rect = frame(window), screen.intersects(rect) {
                values["wx"] = String((rect.midX - screen.minX) / screen.width)
                values["wy"] = String((rect.midY - screen.minY) / screen.height)
            }
            result.data = try JSONEncoder().encode(values)
        case "moveWindow":
            guard let window, let bounds = frame(window), app.isActive else { throw LinkError.denied }
            let screens = NSScreen.screens.map { s in
                CGRect(
                    x: s.visibleFrame.minX, y: CGDisplayBounds(CGMainDisplayID()).height - s.visibleFrame.maxY, width: s.visibleFrame.width,
                    height: s.visibleFrame.height)
            }
            let index = screens.firstIndex(where: { $0.contains(CGPoint(x: bounds.midX, y: bounds.midY)) }) ?? 0
            guard !screens.isEmpty else { throw LinkError.denied }
            let target = request.name == "next" ? screens[(index + 1) % screens.count]
                : screens.first(where: { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) }) ?? screen
            var position = CGPoint(
                x: target.minX + max(0, (target.width - bounds.width) / 2),
                y: target.minY + max(0, (target.height - bounds.height) / 2))
            guard let value = AXValueCreate(.cgPoint, &position),
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
            else { throw LinkError.denied }
        case "menu", "choose":
            guard bundle == request.name, let bar = node(root, kAXMenuBarAttribute) else { throw LinkError.denied }
            var items = [String: AXUIElement]()
            let until = ContinuousClock.now + .milliseconds(650)
            var seen = 0
            func visit(_ element: AXUIElement, _ path: [String], _ depth: Int) {
                guard depth < 10, seen < 900, ContinuousClock.now < until else { return }
                seen += 1
                let title = read(element, kAXTitleAttribute) as? String ?? ""
                let parts = title.isEmpty || title == path.last ? path : path + [title]
                let children = read(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
                if children.isEmpty, !title.isEmpty, read(element, kAXRoleAttribute) as? String == kAXMenuItemRole,
                    read(element, kAXEnabledAttribute) as? Bool == true
                {
                    items[parts.joined(separator: " › ")] = element
                }
                for child in children.prefix(300) { visit(child, parts, depth + 1) }
            }
            for child in (read(bar, kAXChildrenAttribute) as? [AXUIElement] ?? []).dropFirst() {
                visit(child, [], 0)
            }
            if request.action == "choose" {
                guard app.isActive, let item = items[request.detail],
                    AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                else { throw LinkError.denied }
            } else {
                result.data = try JSONEncoder().encode(items.keys.sorted())
            }
        default: throw LinkError.denied
        }
        return result
    }
}
