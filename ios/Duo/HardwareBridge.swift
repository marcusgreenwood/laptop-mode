import GameController
import PhotosUI
import SwiftUI

struct HardwareBridge: UIViewRepresentable {
    let remote: Remote
    @ObservedObject var space: Workspace
    let typing: Bool
    @AppStorage("hardwareInput") var enabled = false
    @Environment(\.scenePhase) var phase
    class Bridge: NSObject {
        weak var remote: Remote?
        var mouse: GCMouseInput?
        var keys: GCKeyboardInput?
        var observing = false
        var modifiers = [String]()
        func disconnect() {
            guard observing else { return }
            if mouse?.leftButton.isPressed == true {
                Task { @MainActor [weak remote] in remote?.send("up") }
            }
            NotificationCenter.default.removeObserver(self)
            observing = false
            mouse?.mouseMovedHandler = nil
            mouse?.scroll.valueChangedHandler = nil
            mouse?.leftButton.pressedChangedHandler = nil
            mouse?.rightButton?.pressedChangedHandler = nil
            keys?.keyChangedHandler = nil
            mouse = nil
            keys = nil
            modifiers = []
        }
        @MainActor func connect(_ remote: Remote) {
            self.remote = remote
            guard !observing else { return }
            observing = true
            for name in [
                Notification.Name.GCMouseDidConnect, .GCMouseDidDisconnect, .GCKeyboardDidConnect,
                .GCKeyboardDidDisconnect,
            ] {
                NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
            }
            refresh()
        }
        @objc func refresh() {
            Task { @MainActor in
                guard self.observing else { return }
                self.mouse = GCMouse.current?.mouseInput
                self.keys = GCKeyboard.coalesced?.keyboardInput
                self.mouse?.mouseMovedHandler = { [weak self] _, x, y in
                    Task { @MainActor in self?.remote?.send("move", delta: CGPoint(x: Double(x), y: Double(-y))) }
                }
                self.mouse?.scroll.valueChangedHandler = { [weak self] _, x, y in
                    Task { @MainActor in
                        self?.remote?.send("wheel", delta: CGPoint(x: Double(x) * 12, y: Double(-y) * 12))
                    }
                }
                self.mouse?.leftButton.pressedChangedHandler = { [weak self] _, _, down in
                    Task { @MainActor in self?.remote?.send(down ? "down" : "up") }
                }
                self.mouse?.rightButton?.pressedChangedHandler = { [weak self] _, _, down in
                    if down { Task { @MainActor in self?.remote?.send("click", button: 2) } }
                }
                self.keys?.keyChangedHandler = { [weak self] _, _, code, down in
                    Task { @MainActor in self?.key(Int(code.rawValue), down) }
                }
            }
        }
        @MainActor func key(_ scan: Int, _ down: Bool) {
            guard observing, let remote else { return }
            if (224...231).contains(scan) {
                let mod = ["ControlLeft", "ShiftLeft", "AltLeft", "MetaLeft"][scan % 4]
                modifiers.removeAll { $0 == mod }
                if down { modifiers.append(mod) }
                return
            }
            guard down else { return }
            let code: String
            switch scan {
            case 4...29: code = "Key" + String(UnicodeScalar(scan + 61)!)
            case 30...39: code = "Digit" + String((scan - 29) % 10)
            case 58...69: code = "F" + String(scan - 57)
            case 40...56:
                code =
                    [
                        "Enter", "Escape", "Backspace", "Tab", "Space", "Minus", "Equal", "BracketLeft",
                        "BracketRight", "Backslash", "Backslash", "Semicolon", "Quote", "Backquote", "Comma",
                        "Period", "Slash",
                    ][scan - 40]
            case 79...82: code = ["ArrowRight", "ArrowLeft", "ArrowDown", "ArrowUp"][scan - 79]
            case 76: code = "Delete"
            default: return
            }
            remote.modifiers = modifiers
            remote.send("key", code)
        }
    }
    func makeCoordinator() -> Bridge { Bridge() }
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ v: UIView, context: Context) {
        if enabled && phase == .active && !space.panel && !space.agent && !remote.showSettings
            && !remote.showDeskDive && !typing
        {
            context.coordinator.connect(remote)
        } else {
            context.coordinator.disconnect()
        }
    }
    static func dismantleUIView(_ v: UIView, coordinator: Bridge) { coordinator.disconnect() }
}

struct TransferCamera: UIViewControllerRepresentable {
    var send: (String, Data?) -> Void
    class Capture: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let send: (String, Data?) -> Void
        init(_ send: @escaping (String, Data?) -> Void) { self.send = send }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                let scale = min(1, 1920 / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(
                    withCompressionQuality: 0.8
                ) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                send("jpg", data)
            } else if let url = info[.mediaURL] as? URL, let file = try? FileHandle(forReadingFrom: url) {
                defer { try? file.close() }
                send("mov", try? file.read(upToCount: DesktopTool.limit + 1))
            }
            picker.dismiss(animated: true)
        }
    }
    func makeCoordinator() -> Capture { Capture(send) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = ["public.image", "public.movie"]
        picker.videoQuality = .typeLow
        picker.videoMaximumDuration = 12
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
}
