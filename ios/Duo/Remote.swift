import Combine
import SwiftUI

@MainActor
final class Remote: ObservableObject {
    let workspace = Workspace()
    let dock = DockCatalog()
    let voiceLink = VoiceLink()
    let inputActivity = PassthroughSubject<Void, Never>()
    let pointerContact = PassthroughSubject<Void, Never>()
    @Published var showSettings = false
    @Published var showDeskDive = false
    private(set) var pair: HostPair?
    private(set) var native: NativeDesktop?
    private(set) var restoredViewport = false
    var window: UIWindow? { native?.view.window }
    @Published var banner: String?
    @Published var alertState = "Waiting for Mac"
    @Published var alerts = false {
        didSet { if let pair { UserDefaults.standard.set(alerts,forKey:"alerts."+pair.host) } }
    }
    @Published var backgroundAlerts = false {
        didSet { if let pair { UserDefaults.standard.set(backgroundAlerts,forKey:"push."+pair.host) } }
    }
    @Published var temporaryLowBandwidth = false
    @Published var videoSize: String?
    @Published var ticket: String?
    @Published var actionsLog: [String] = []
    @Published var inputAllowed = false
    @Published var ready = false
    @Published var error: String?
    @Published var modifiers: [String] = []

    let url: URL
    var practiceInput: ((String, String, CGPoint, [String]) -> Void)?

    init(practice: Void) {
        url = URL(string: "about:blank")!
        ready = true
    }

    init(_ url: URL) {
        self.url = url
        guard let host = url.host, let pairing = HostPair.paired(host) else {
            error = "Import this Mac’s pairing under Change Mac → Laptop Host pairing."
            return
        }
        pair = pairing
        alerts = UserDefaults.standard.bool(forKey: "alerts." + host)
        backgroundAlerts = UserDefaults.standard.bool(forKey: "push." + host)
        native = NativeDesktop()
        if let saved = DesktopViewport.saved(for: host) {
            restoredViewport = true
            native?.view.focus(on: saved.center, zoom: saved.zoom)
        }
        native?.start(self, pair: pairing)
    }

    func restartStream() {
        guard let native, let pair else { return }
        send("release")
        error = nil
        ready = false
        native.start(self, pair: pair)
    }

    func saveViewport() {
        guard let host = pair?.host, let view = native?.view else { return }
        view.viewport.save(for: host)
    }

    func close() {
        saveViewport()
        send("release")
        ticket = nil
        inputAllowed = false
        native?.stop()
    }

    func handleSwipe(fingers: Int, delta: CGPoint) {
        guard ready, !showSettings, let action = MacAction.swipe(fingers: fingers, delta: delta) else { return }
        pointerContact.send()
        performAction(action)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func performAction(_ action: MacAction) {
        let (mods, code) = action.chord
        modifiers = mods
        send("key", code)
    }

    func edit(_ edit: MacEdit) {
        sendCommand(edit.code, shift: edit == .redo)
    }

    func sendCommand(_ code: String, shift: Bool = false) {
        // A shortcut always consumes the latch and sends exactly its advertised chord.
        modifiers = shift ? ["MetaLeft", "ShiftLeft"] : ["MetaLeft"]
        send("key", code)
    }

    func typeAndReturn(_ text: String) async -> TypingResult {
        guard ready, practiceInput == nil else { return .blocked }
        modifiers.removeAll()
        inputActivity.send()
        guard inputAllowed, let native else { return .blocked }
        return await native.typeAndReturn(text)
    }

    func send(_ action: String, _ code: String = "", delta: CGPoint = .zero, button: Int = 0) {
        if workspace.drag && ["click","tap","up","release"].contains(action) {
            workspace.drag = false
            native?.send(.up)
            if action != "release" {return}
        }
        if action != "release" { inputActivity.send() }
        let consume = ["key", "click", "release", "text"].contains(action)
        if let practiceInput {
            practiceInput(action, code, delta, modifiers)
            if consume { modifiers.removeAll() }
            return
        }
        if let native {
            defer { if consume { modifiers.removeAll() } }
            guard inputAllowed else { return }
            for event in LabInput.commands(action, code: code, delta: delta, button: button, mods: modifiers) {
                native.send(event)
            }
            return
        }
    }
}

struct Viewer: UIViewRepresentable {
    let remote: Remote
    func makeUIView(context: Context) -> UIView { remote.native?.view as UIView? ?? UIView() }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
