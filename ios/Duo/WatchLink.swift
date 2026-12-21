import UIKit
import WatchConnectivity

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    func activate() {
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func session(
        _ session: WCSession, didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in
            guard UIApplication.shared.applicationState == .active,
                let remote = LaptopCommands.shared.remote, remote.ready, remote.inputAllowed, remote.ticket != nil,
                UserDefaults.standard.bool(forKey: "watchControl"),
                let command = message["command"] as? String
            else {
                replyHandler(["status": "Connect on iPhone and enable Watch control."])
                return
            }
            if command == "screen", let bytes = remote.native?.view.watchSnapshot(), bytes.count < 60000 {
                replyHandler(["image": bytes])
                return
            }
            if command == "task", let task = message["task"] as? String, !task.isEmpty {
                replyHandler(["status": "Check Actions on iPhone"])
                do { _ = try await LaptopCommands.shared.run(task) } catch {
                    remote.banner = error.localizedDescription
                }
                return
            }
            if ["next", "play", "previous"].contains(command),
                ["music", "spotify"].contains(remote.workspace.app.lowercased())
            {
                let key = command == "play" ? "Space" : (command == "next" ? "ArrowRight" : "ArrowLeft")
                let event = LabInput.key(key, command == "play" ? [] : ["MetaLeft"])
                let ok =
                    await remote.requestTool(
                        .init(
                            action: "shortcut", name: remote.workspace.bundle,
                            data: try? JSONEncoder().encode(event))) != nil
                replyHandler(["status": ok ? "Sent" : "Bring Music or Spotify forward."])
                return
            }
            replyHandler(["status": command == "screen" ? "Waiting for video" : "Bring Music or Spotify forward."])
        }
    }
}
