import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct ActionStatus: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable {
            case working, sent, reply, done, review, failed, stopped, ended
        }
        let phase: Phase
        let message: String

        init(_ phase: Phase, _ message: String) {
            self.phase = phase
            self.message = message
        }

        var label: String {
            switch phase {
            case .reply: "Reply"
            case .working: "Busy"
            case .sent: "Sent"
            case .done: "Done"
            case .review: "Check"
            case .failed: "Error"
            case .stopped: "Ended"
            case .ended: "View"
            }
        }

        var symbol: String {
            switch phase {
            case .reply: "text.bubble.fill"
            case .working: "waveform"
            case .sent, .done: "checkmark.circle.fill"
            case .review: "exclamationmark.circle.fill"
            case .failed: "xmark.circle.fill"
            case .stopped: "stop.circle.fill"
            case .ended: "info.circle.fill"
            }
        }

        var tint: Color {
            switch phase {
            case .sent, .done, .reply: Color(red: 0.28, green: 0.93, blue: 0.62)
            case .working, .ended: .cyan
            case .review, .stopped: .orange
            case .failed: Color(red: 1, green: 0.42, blue: 0.39)
            }
        }
    }
}

enum BatteryCache {
    static var query: [String: Any] {
        let group = Bundle.main.object(forInfoDictionaryKey: "BatteryGroup") as? String ?? ""
        return [
            kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "LaptopMode.Battery", kSecAttrAccount as String: "latest",
        ]
    }
    static func read() -> String {
        var result: CFTypeRef?
        var request = query
        request[kSecReturnData as String] = true
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return "Connect" }
        return String(decoding: data, as: UTF8.self)
    }
    static var previous = ""
    static func store(_ value: String) {
        guard previous != value else { return }
        let attrs: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess
            || (status == errSecItemNotFound
                && SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil) == errSecSuccess)
        {
            previous = value
            WidgetCenter.shared.reloadTimelines(ofKind: "LaptopQuick")
        }
    }
}

enum QuickChoice: String, AppEnum {
    case wake, lock, sleep, favourite
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Mac action"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .wake: "Wake display", .lock: "Lock", .sleep: "Sleep", .favourite: "Favourite",
    ]
}
struct QuickMacIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Mac control"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Action") var choice: QuickChoice
    init() {}
    init(_ choice: QuickChoice) { self.choice = choice }
    @MainActor func perform() async throws -> some IntentResult {
        #if !ISLAND
            let commands = LaptopCommands.shared
            if choice == .favourite {
                let task = UserDefaults.standard.string(forKey: "favouriteTask") ?? ""
                guard !task.isEmpty else {
                    commands.show(.init(.review, "Set a favourite in Workspace settings."))
                    return .result()
                }
                _ = try await commands.run(task)
            } else if [.wake, .lock, .sleep].contains(choice) {
                let host = UserDefaults.standard.string(forKey: "lastMac") ?? ""
                guard let pair = HostPair.paired(host),
                    let (status, data) = try? await pair.post("power", body: Data(choice.rawValue.utf8)),
                    status == 200
                else {
                    commands.show(.init(.failed, "Check the Mac connection and phone pairing."))
                    return .result()
                }
                commands.show(.init(.done, String(decoding: data, as: UTF8.self)))
            }
        #endif
        return .result()
    }
}
