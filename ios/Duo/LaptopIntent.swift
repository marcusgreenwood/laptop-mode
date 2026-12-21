import ActivityKit
import UserNotifications
import AppIntents
import SwiftUI

struct TellLaptopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Tell Laptop Mode"
    static var description = IntentDescription("Run a task on the connected computer using Laptop Mode Actions. For requests to type or dictate text into the focused app, use Type with Laptop Mode.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Instruction", description: "The task to perform on the computer, excluding the invocation of Laptop Mode.", requestValueDialog: "What should your computer do?")
    var instruction: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let result = try await LaptopCommands.shared.run(instruction)
        return .result(value: result, dialog: "\(result)")
    }
}

struct TypeWithLaptopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Type with Laptop Mode"
    static var description = IntentDescription("Type the dictated sentence in the active app on the connected computer and press Return once. Use when asked to type with Laptop Mode or tell Laptop Mode to type.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Text", description: "The exact words to type after the command. For “Tell Laptop Mode to type hello there”, the text is “hello there”. Preserve the sentence without rewriting it.", requestValueDialog: "What should I type on your computer?")
    var text: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let result = try await LaptopCommands.shared.run("type " + text)
        return .result(value: result, dialog: "\(result)")
    }
}

// Expose both actions to natural-language Siri while retaining App Shortcuts
// and the iOS 17 deployment target.
#if compiler(>=6.4.4)
@available(iOS 27.3, *)
extension TypeWithLaptopIntent: ToolIntent {}
@available(iOS 27.3, *)
extension TellLaptopIntent: ToolIntent {}
#endif

private struct LaptopFailure: LocalizedError, CustomLocalizedStringResourceConvertible {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
    var localizedStringResource: LocalizedStringResource { "\(reason)" }
}

enum TypingResult: String {
    case entered, focus, blocked, unconfirmed, unknown, dispatched, secure, changed

    var message: String {
        switch self {
        case .entered: "Text verified. Return sent."
        case .focus: "The active Mac app has no accessible editor. Check which app is in front."
        case .blocked: "Check Mac control and Accessibility."
        case .unconfirmed: "Check the text on your Mac. Return was withheld."
        case .unknown: "No typing receipt. Check the Mac before retrying."
        case .dispatched: "Sent text and Return. Check your Mac."
        case .changed: "The active Mac window changed. Return was withheld."
        case .secure: "Can’t type into a secure field."
        }
    }
    var feedback: ActionStatus.ContentState {
        switch self {
        case .entered: .init(.done, "Text verified · Return sent")
        case .dispatched: .init(.sent, "Text and Return sent")
        case .unknown, .unconfirmed: .init(.review, message)
        default: .init(.failed, message)
        }
    }

    var sent: Bool { self == .entered || self == .dispatched }
}

struct LaptopShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TypeWithLaptopIntent(), phrases: [
            "Type with \(.applicationName)", "Tell \(.applicationName) to type"
        ], shortTitle: "Type with Laptop Mode", systemImageName: "keyboard")
        AppShortcut(intent: TellLaptopIntent(), phrases: [
            "Tell \(.applicationName)", "Run a task with \(.applicationName)"
        ], shortTitle: "Tell Laptop Mode", systemImageName: "laptopcomputer")
    }
}

@MainActor final class LaptopCommands: ObservableObject {
    static let shared = LaptopCommands()
    weak var remote: Remote?
    @Published private(set) var status: ActionStatus.ContentState?
    private var activity: Activity<ActionStatus>?
    private var timeout: Task<Void, Never>?
    private var poll: Task<Void, Never>?
    private var generation = UUID()
    private var background = UIBackgroundTaskIdentifier.invalid
    private var submitting = false

    #if DEBUG
    private var backgroundFixture = false
    func checkBackgroundTyping() async {
        let token = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        defer { if token != .invalid { UIApplication.shared.endBackgroundTask(token) } }
        let file = URL.documentsDirectory.appending(path: "background-test.txt")
        func record(_ result: String) {
            let report = "\(Date()) background=\(UIApplication.shared.applicationState == .background) noViewer=\(remote == nil) \(result)"
            try? report.write(to: file, atomically: true, encoding: .utf8)
        }
        record("starting")
        guard remote == nil else { return }
        backgroundFixture = true
        defer { backgroundFixture = false }
        let intent = TypeWithLaptopIntent()
        intent.text = "hello there"
        do {
            _ = try await intent.perform()
            record(status?.message ?? "no status")
        } catch { record(error.localizedDescription) }
    }

    private var tested = false
    func checkIsland() async {
        if !tested, CommandLine.arguments.contains("-verifyTypingFixture"), remote?.native != nil {
            tested = true
            let intent = TypeWithLaptopIntent()
            intent.text = "hello there"
            var result = "unknown"
            do {
                _ = try await intent.perform()
                result = status?.message ?? "no status"
            } catch { result = error.localizedDescription }
            try? "\(Date()) \(result)".write(to: URL.documentsDirectory.appending(path: "typing-test.txt"),
                                            atomically: true, encoding: .utf8)
            return
        }
        guard !tested, CommandLine.arguments.contains("-verifyLaptopIsland") else { return }
        tested = true
        let start = Date()
        show(.init(.working, "Testing Laptop Mode"))
        let live = activity
        let started = live?.activityState == .active
        let id = generation
        try? await Task.sleep(for: .seconds(1))
        guard generation == id else { return }
        await update(.init(.done, "Test complete"), id: id)
        // ActivityKit publishes the new content asynchronously after update returns.
        try? await Task.sleep(for: .seconds(1))
        let completed = live?.content.state.phase == .done
        try? await Task.sleep(for: .seconds(8))
        let visible = live?.content.state.phase == .done && live?.activityState == .active
        try? await Task.sleep(for: .milliseconds(1600))
        let report = "date=\(start) live=\(started) completed=\(completed) visibleAt9=\(visible) cleared=\(status == nil) state=\(String(describing: live?.activityState))"
        try? report.write(to: URL.documentsDirectory.appending(path: "island-test.txt"), atomically: true, encoding: .utf8)
    }
    #endif

    private func finish() {
        timeout?.cancel()
        poll?.cancel()
        generation = UUID()
        status = nil
        let old = activity
        activity = nil
        let token = background
        background = .invalid
        Task {
            await old?.end(nil, dismissalPolicy: .immediate)
            if token != .invalid { UIApplication.shared.endBackgroundTask(token) }
        }
    }

    private func scheduleDismissal(_ id: UUID, seconds: Int = 10) {
        timeout?.cancel()
        timeout = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            if generation == id { finish() }
        }
    }

    private func update(_ next: ActionStatus.ContentState, id: UUID) async {
        guard generation == id else { return }
        // Give the final result its own ten seconds, even for a slow task.
        scheduleDismissal(id)
        guard next != status else { return }
        status = next
        await activity?.update(ActivityContent(state: next, staleDate: nil))
    }

    func show(_ state: ActionStatus.ContentState, monitor pair: DeskDivePair? = nil) {
        finish()
        let id = generation
        status = state
        if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: ActionStatus(),
                content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        }
        background = UIApplication.shared.beginBackgroundTask {
            if self.generation == id { self.finish() }
        }
        scheduleDismissal(id)
        guard let pair else { return }
        poll = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                let reply = await pair.request("status")
                guard generation == id else { return }
                guard let reply else {
                    await update(.init(.review, "Check the connection to your Mac"), id: id)
                    return
                }
                // Only generic stages reach the Lock Screen.
                await update(Self.summary(reply), id: id)
                if reply.state != "running" {
                    if UserDefaults.standard.bool(forKey:"taskNotices") {
                        let notice = UNMutableNotificationContent()
                        notice.title = "Laptop Mode"
                        notice.body = Self.summary(reply).message
                        notice.sound = .default
                        try? await UNUserNotificationCenter.current().add(.init(identifier:id.uuidString,content:notice,trigger:nil))
                    }
                    return
                }
            }
        }
    }

    static func summary(_ reply: DeskDivePair.Reply) -> ActionStatus.ContentState {
        switch reply.state {
        case "approval": return .init(.review, "Review in Actions")
        case "running":
            return .init(.working, reply.message.contains("screen") ? "Checking the screen" : "Working on your Mac")
        case "ready":
            switch reply.outcome {
            case "completed": return .init(.done, "Task finished")
            case "stopped": return .init(.stopped, "Task stopped")
            case "failed": return .init(.failed, "Task failed · See Actions")
            default: return .init(.ended, "Task ended · See Actions")
            }
        default: return .init(.failed, "Check Actions")
        }
    }

    struct TypedResponse {
        let result: TypingResult
        var reply: String? = nil
        var sent: Bool { result.sent }
        var message: String { reply ?? result.message }
    }

    func type(_ text: String, on target: Remote) async -> TypedResponse {
        if target.native != nil, let pair = target.pair, readReplies {
            do { return try await backgroundType(text, pair: pair) }
            catch { return TypedResponse(result: .blocked, reply: error.localizedDescription) }
        }
        let result = await target.typeAndReturn(text)
        show(result.feedback)
        return TypedResponse(result: result)
    }

    private var readReplies: Bool {
        UserDefaults.standard.object(forKey: "readMacReplies") as? Bool ?? true
    }

    private func failure(_ message: String) -> LaptopFailure {
        show(.init(.failed, message))
        return LaptopFailure(message)
    }

    private func backgroundType(_ text: String, pair: HostPair) async throws -> TypedResponse {
        let request = BackgroundTyping(id: UUID(), issued: Date(), text: text, readReply: readReplies)
        let data = try JSONEncoder().encode(request)
        var path = "type"
        #if DEBUG
        if backgroundFixture { path = "type-fixture" }
        #endif
        func receipt(_ result: TypingResult) -> TypedResponse {
            show(result.feedback)
            return TypedResponse(result: result)
        }
        // Never retry typing on a lost response. Only the second request is read-only.
        guard let (code, body) = try? await pair.post(path, body: data) else { return receipt(.unknown) }
        if code == 403 { throw failure("Check this iPhone’s pairing and Mac Accessibility access.") }
        guard code == 200 else { return receipt(.unknown) }
        let parts = String(decoding: body, as: UTF8.self).split(separator: ":")
        guard parts.count >= 2, parts[0] == request.id.uuidString,
              let result = TypingResult(rawValue: String(parts[1])) else { return receipt(.unknown) }
        guard result.sent, parts.count == 3, parts[2] == "reading" else { return receipt(result) }
        show(.init(.sent, "Sent · Waiting for a reply"))
        let id = generation
        let deadline = ContinuousClock.now + .seconds(95)
        var response: (Int, Data)?
        repeat {
            try Task.checkCancellation()
            guard generation == id else { throw CancellationError() }
            scheduleDismissal(id, seconds: 15)
            response = try? await pair.post("type-reply", body: Data(request.id.uuidString.utf8))
        } while response?.0 == 202 && ContinuousClock.now < deadline
        let reply: String
        let phase: ActionStatus.ContentState.Phase
        if let (statusCode, bytes) = response, statusCode == 200, let text = String(data: bytes, encoding: .utf8) {
            reply = text.isEmpty ? "No new text appeared." : text
            phase = text.isEmpty ? .ended : .reply
        } else if response?.0 == 408 || response?.0 == 202 {
            reply = "No finished reply after 90 seconds. Check your Mac."
            phase = .review
        } else {
            reply = "Sent, but the Mac couldn’t read the reply."
            phase = .review
        }
        // Keep the ActivityKit payload small. Shortcuts receives the full result.
        let preview = reply.count > 220 ? String(reply.prefix(219)) + "…" : reply
        await update(.init(phase, preview), id: id)
        return TypedResponse(result: result, reply: reply)
    }

    func run(_ raw: String) async throws -> String {
        guard !submitting else { throw failure("Another request is starting.") }
        submitting = true
        defer { submitting = false }
        let instruction = LaptopInstruction(raw)
        guard instruction != .invalid else { throw failure("Give me a task or say type followed by one line of text.") }
        // The app may be launched without a scene. Never construct a Remote
        // here: that would start desktop capture and reconnect the viewer.
        let target = remote
        let saved = UserDefaults.standard.string(forKey: "lastMac") ?? ""
        guard target?.practiceInput == nil,
              let host = Endpoint.parse(target?.url.host ?? saved)?.host else {
            throw failure("Connect to a Mac in Laptop Mode first.")
        }
        try Task.checkCancellation()
        switch instruction {
        case .type(let text):
            let result: TypedResponse
            #if DEBUG
            let useViewer = !backgroundFixture
            #else
            let useViewer = true
            #endif
            if useViewer, let target, target.ready, target.window?.windowScene?.activationState == .foregroundActive,
               target.inputAllowed {
                result = await type(text, on: target)
            } else {
                guard let pair = HostPair.paired(host) else {
                    throw failure("Unlock your iPhone and check Laptop Host pairing.")
                }
                result = try await backgroundType(text, pair: pair)
            }
            guard result.sent else { throw LaptopFailure(result.message) }
            return result.message
        case .task(let prompt):
            guard let pair = DeskDivePair.load(for: host) else { throw failure("Pair the Actions helper on your Mac.") }
            guard pair.sharingEnabled else { throw failure(DeskDivePair.sharingMessage) }
            guard let current = await pair.request("status"), current.state == "ready" else {
                throw failure("Check the current task in Actions.")
            }
            let benson = UserDefaults.standard.bool(forKey: "bensonActions")
            if benson && current.bensonAvailable != true { throw failure("Benson is unavailable.") }
            try Task.checkCancellation()
            guard (remote?.url.host ?? UserDefaults.standard.string(forKey: "lastMac")) == host
            else { throw failure("Your Mac connection changed.") }
            guard let reply = await pair.request(benson ? "runBenson" : "runTask", prompt: prompt) else {
                throw failure("Check Actions before trying again.")
            }
            guard reply.state != "error" else { throw failure("Check the Actions helper on the Mac.") }
            let state = Self.summary(reply)
            show(state, monitor: reply.state == "running" ? pair : nil)
            return state.message
        case .invalid: throw failure("Give me an instruction.")
        }
    }
}

struct ActionBanner: View {
    @ObservedObject private var commands = LaptopCommands.shared
    var body: some View {
        if let state = commands.status {
            Label {
                Text(state.message).lineLimit(3).privacySensitive(state.phase == .reply)
            } icon: {
                Image(systemName: state.symbol).foregroundStyle(state.tint)
                    .contentTransition(.symbolEffect(.replace))
            }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(.black, in: Capsule()).shadow(radius: 6)
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
