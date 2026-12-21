import SwiftUI
import WatchConnectivity

@main struct Wrist: App {
    var body: some Scene { WindowGroup { WristControl() } }
}

final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published var image: UIImage?
    @Published var status = "Open Laptop Mode on iPhone"
    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func send(_ command: String, _ task: String = "") {
        guard WCSession.default.isReachable else {
            status = "Open Laptop Mode on iPhone"
            return
        }
        status = "Connecting…"
        WCSession.default.sendMessage(["command": command, "task": task]) { reply in
            DispatchQueue.main.async {
                self.status = reply["status"] as? String ?? ""
                if let data = reply["image"] as? Data { self.image = UIImage(data: data) }
            }
        } errorHandler: { _ in
            DispatchQueue.main.async { self.status = "Phone unavailable" }
        }
    }
}
struct WristControl: View {
    @StateObject var link = PhoneLink()
    @State var task = ""
    @Environment(\.scenePhase) var phase
    var body: some View {
        ScrollView {
            if let image = link.image { Image(uiImage: image).resizable().scaledToFit().privacySensitive() }
            Button("View Mac") { link.send("screen") }
            HStack {
                ForEach(["previous", "play", "next"], id: \.self) { key in
                    Button {
                        link.send(key)
                    } label: {
                        Image(
                            systemName: key == "play"
                                ? "playpause.fill" : key == "next" ? "forward.end.fill" : "backward.end.fill")
                    }
                }
            }
            TextField("Dictate task", text: $task)
            Button("Run Action") {
                link.send("task", task)
                task = ""
            }.disabled(task.isEmpty)
            Text(link.status).font(.caption2)
        }.onChange(of: phase) { _, value in if value != .active { link.image = nil } }
    }
}
