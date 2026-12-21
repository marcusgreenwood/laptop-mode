import SwiftUI

struct ActionsIcon: View {
    var body: some View {
        Image(systemName: "waveform.circle.fill")
            .resizable().scaledToFit()
            .frame(maxWidth: 30, maxHeight: 30)
            .padding(3)
            .foregroundStyle(.indigo)
    }
}

struct DeskDiveButton: View {
    @ObservedObject var remote: Remote
    var body: some View {
        Button { remote.tapWaveform() } label: {
            ActionsIcon()
                .frame(maxWidth: .infinity).frame(height: 36)
                .contentShape(Rectangle())
        }.accessibilityLabel("Open Actions or start voice")
    }
}

// Pair only with the named Mac. Actions credentials remain separate from video credentials.
struct DeskDivePair: Decodable {
    let host: String
    let token: String

    static func sharingKey(_ host: String) -> String { "actionsShareWithOpenAI." + host }
    var sharingEnabled: Bool { UserDefaults.standard.bool(forKey: Self.sharingKey(host)) }
    static let sharingMessage = "Enable Share Actions with OpenAI in Computer settings → Session on your iPhone first."

    static func load(for host: String, incomingOnly: Bool = false) -> Self? {
        let file = "DeskDivePair.json"
        let incoming = URL.documentsDirectory.appending(path: file)
        let saved = URL.applicationSupportDirectory.appending(path: file)
        let importing = FileManager.default.fileExists(atPath: incoming.path)
        if incomingOnly && !importing { return nil }
        guard let data = try? Data(contentsOf: importing ? incoming : saved),
              let pair = try? JSONDecoder().decode(Self.self, from: data),
              pair.host == host, pair.token.utf8.count == 64,
              pair.token.allSatisfy({ $0.isHexDigit }) else { return nil }
        if importing {
            do {
                try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
                try data.write(to: saved, options: [.atomic, .completeFileProtection])
                var local = saved
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try local.setResourceValues(values)
                try FileManager.default.removeItem(at: incoming)
            } catch { return nil }
        }
        return pair
    }

    struct Reply: Decodable {
        let state: String
        let message: String
        let approval: String?
        let tool: String?
        let bensonAvailable: Bool?
        let outcome: String?
    }

    @MainActor func request(_ action: String, prompt: String = "", approval: String? = nil) async -> Reply? {
        // All task entry points use this transport, including Siri, widgets and Watch.
        // Keep stop and decline available even after permission is withdrawn.
        if !["status", "stop", "decline"].contains(action) && !sharingEnabled { return nil }
        let ip = HostPair.paired(host)?.ip ?? (UserDefaults.standard.dictionary(forKey: "tailnetRoute")?[host] as? String)
        guard let body = try? JSONEncoder().encode(["action": action, "prompt": prompt, "approval": approval ?? ""]),
              let data = await Discovery.fetch(host, ip: ip, path: "api/laptop-hosts", post: body, token: token)
        else { return nil }
        return try? JSONDecoder().decode(Reply.self, from: data)
    }
}

struct DeskDiveSheet: View {
    @ObservedObject var remote: Remote
    let size: CGSize
    let safe: EdgeInsets
    @AppStorage("bensonActions") private var bensonActions = false
    @State private var bensonAvailable = false
    @State private var voiceApps = false
    @State private var keyboard: CGFloat = 0
    private func dismiss() {
        editing = false
        cancelVoice()
        remote.showDeskDive = false
    }
    @Environment(\.scenePhase) private var phase
    @StateObject private var speech = Dictation()
    @State private var draft = ""
    @State private var listeningForTask = false
    @State private var busy = false
    @State private var running = false
    @State private var paired = false
    @State private var approval: String?
    @State private var isScreenshot = false
    @State private var message = "Checking Mac…"
    @FocusState private var editing: Bool

    private var prompt: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var directInput: Bool { remote.inputAllowed }

    var body: some View {
        let height = keyboard > 0 ? keyboard : ActionsKeyboard.height(in: size, bottom: safe.bottom)
        let available = max(0, size.height - safe.top - keyboard)
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.27).contentShape(Rectangle()).onTapGesture {
                if editing { editing = false } else if !busy { dismiss() }
            }
            tray
                .padding(.horizontal, 16)
                .padding(.leading, safe.leading).padding(.trailing, safe.trailing)
                .padding(.top, 12).padding(.bottom, keyboard > 0 ? 10 : max(10, safe.bottom))
                .frame(maxWidth: .infinity)
                .frame(height: min(height, available))
                .background(.regularMaterial, in: .rect(topLeadingRadius: 22, topTrailingRadius: 22))
                .contentShape(Rectangle())
                .padding(.bottom, keyboard)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let window = remote.window,
                  let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let frame = window.convert(rect, from: window.screen.coordinateSpace)
            let overlap = ActionsKeyboard.overlap(frame: frame, bounds: window.bounds)
            guard editing || overlap == 0 else { return }
            ActionsKeyboard.remember(overlap, in: window.bounds.size)
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
            withAnimation(.easeOut(duration: duration)) { keyboard = overlap }
        }
        .onChange(of: editing) { _, focused in
            if !focused { withAnimation(.easeOut(duration: 0.25)) { keyboard = 0 } }
        }
        .sheet(isPresented: $voiceApps) { VoiceActions(remote: remote) }
    }

    private var tray: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").foregroundStyle(.indigo)
                    .symbolEffect(.variableColor.iterative, isActive: speech.active)
                Text("Actions").font(.headline).fixedSize()
                Text(remote.url.host?.components(separatedBy: ".").first ?? "Mac")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if !running && !speech.active {
                    Button("Voice apps", systemImage: "waveform.circle") {
                        editing = false
                        voiceApps = true
                    }.buttonStyle(.bordered).fixedSize().disabled(busy)
                }
                if running {
                    Button("Stop", systemImage: "stop.fill", role: .destructive) {
                        Task { await perform("stop") }
                    }.buttonStyle(.bordered).disabled(busy)
                } else {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle).disabled(busy)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !running && !speech.active {
                        Menu("Recent tasks and templates",systemImage:"clock.arrow.circlepath") {
                            ForEach(["Summarise the front window without changing anything.",
                                     "Arrange my two most recent windows side by side.",
                                     "Find my latest download and show it in Finder."],id:\.self) { task in
                                Button(task) { draft = task }
                            }
                            if !remote.actionsLog.isEmpty {
                                Section("This session") {
                                    ForEach(remote.actionsLog,id:\.self) { task in
                                        Button(task) { draft = task }
                                    }
                                    Button("Clear recent tasks",role:.destructive) { remote.actionsLog = [] }
                                }
                            }
                        }.disabled(busy)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        if running && approval == nil { ProgressView().controlSize(.small) }
                        Text(verbatim: speech.active ? "Say “Laptop Mode, type” and your sentence together. Pause to submit." : (running ? message : (speech.issue ?? message)))
                            .font(approval == nil ? .subheadline : .body)
                            .foregroundStyle(approval == nil ? Color.secondary : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if paired && !running && !speech.active {
                        Text("Tasks can control your Mac and share instructions, screenshots and results with OpenAI.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if isScreenshot {
                        Text("Sharing for this task allows up to 32 screenshots of this display over five minutes. Actions need separate approval.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.scrollDismissesKeyboard(.interactively)
            if !running {
                Group {
                    if speech.active {
                        Text(speech.text.isEmpty ? (speech.phase == .requesting ? "Preparing…" : "Listening…") : speech.text).lineLimit(2)
                    } else {
                        TextField("What should your Mac do?", text: $draft)
                            .focused($editing).submitLabel(.done)
                            .onSubmit { editing = false }
                            .disabled(busy)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
            }
            if let approval {
                if isScreenshot {
                    Button("Share for this task") {
                        Task { await perform("allowScreens", decision: approval) }
                    }.buttonStyle(.bordered).disabled(busy)
                }
                HStack {
                    Button { Task { await perform("decline", decision: approval) } } label: {
                        Text("Decline").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                    Button { Task { await perform("allow", decision: approval) } } label: {
                        Text("Allow once").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                }.disabled(busy)
            } else if !running {
                HStack {
                    Button(speech.active ? "Cancel" : "Dictate", systemImage: speech.active ? "xmark" : "mic.fill") {
                        if speech.active { cancelVoice() } else { dictate() }
                    }
                    .disabled(busy || (!speech.active && ((!paired && !directInput) || !remote.ready)))
                    .buttonStyle(.bordered)
                    Spacer()
                    Button(speech.active ? "Run now" : "Run task", systemImage: "play.fill") {
                        if speech.active {
                            speech.stop()
                        } else {
                            editing = false
                            Task { await perform("runTask") }
                        }
                    }
                    .disabled(!remote.ready || busy || (speech.active
                        ? speech.phase != .listening || speech.text.isEmpty
                        : !canSubmit))
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .tint(.indigo).buttonBorderShape(.capsule).controlSize(.regular)
        .task {
            await perform("status")
        }
        .task(id: running) {
            while running && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                if !busy { await perform("status") }
            }
        }
        .task(id: speech.text) {
            let words = speech.text
            guard listeningForTask, !words.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(1100)) } catch { return }
            guard !Task.isCancelled, listeningForTask, speech.text == words,
                  phase == .active, remote.ready else { return }
            speech.stop()
        }
        .onReceive(speech.output) { words in
            guard listeningForTask else { return }
            listeningForTask = false
            draft = prompt.isEmpty ? words : prompt + " " + words
            let instruction = prompt
            guard !instruction.isEmpty, instruction.utf8.count <= 4096 else { return }
            Task {
                guard phase == .active, remote.showDeskDive, remote.ready,
                      !running, !busy, prompt == instruction else { return }
                await perform("runTask")
            }
        }
        .onChange(of: phase) { _, state in if state != .active { cancelVoice() } }
        .onChange(of: remote.ready) { _, ready in if !ready { cancelVoice() } }
        .onDisappear { cancelVoice() }
    }

    private var canSubmit: Bool {
        switch LaptopInstruction(prompt) {
        case .type: return directInput
        case .task: return paired
        case .invalid: return false
        }
    }

    private func cancelVoice() {
        listeningForTask = false
        speech.cancel()
    }

    private func dictate() {
        editing = false
        listeningForTask = true
        speech.start(live: false)
    }

    private func perform(_ action: String, decision: String? = nil) async {
        guard !busy, decision == nil || decision == approval else { return }
        if action == "runTask" {
            switch LaptopInstruction(prompt) {
            case .invalid:
                message = "Give a task or say type followed by one line of text."
                return
            case .type(let text):
                busy = true
                defer { busy = false }
                let result = await LaptopCommands.shared.type(text, on: remote)
                message = result.message
                if result.sent { draft = "" }
                return
            case .task: break
            }
        }
        guard let host = remote.url.host, let pair = DeskDivePair.load(for: host) else {
            message = "Pair this phone with the Laptop Mode helper on your Mac to use Actions."
            return
        }
        if action == "runTask" && !pair.sharingEnabled {
            message = DeskDivePair.sharingMessage
            return
        }
        // Polls must not disable or race a tap on an approval button.
        let polling = action == "status" && running
        let before = approval
        if !polling { busy = true }
        defer { if !polling { busy = false } }
        if action == "runTask" && bensonActions && !bensonAvailable {
            message = "Benson is unavailable on this Mac. Turn it off in Session settings to use standard controls."
            return
        }
        let operation = action == "runTask" && bensonActions ? "runBenson" : action
        let response = await pair.request(operation, prompt: action == "runTask" ? prompt : "", approval: decision)
        if polling && (busy || before != approval || !running || Task.isCancelled) { return }
        guard let reply = response else {
            if running || action == "runTask" {
                approval = nil
                isScreenshot = false
                running = true
                message = "Reconnecting to check the action…"
                return
            }
            paired = false
            message = "Couldn’t connect to Actions. Check the Laptop Mode helper on your Mac."
            return
        }
        if action == "runTask" {
            let state = LaptopCommands.summary(reply)
            LaptopCommands.shared.show(state, monitor: reply.state == "running" ? pair : nil)
        }
        bensonAvailable = reply.bensonAvailable == true
        isScreenshot = reply.tool == "desktop_observe"
        approval = reply.approval
        running = reply.state == "running" || approval != nil
        paired = reply.state == "ready"
        message = reply.message.replacingOccurrences(of: "Laptop helper", with: "Laptop Mode helper")
        if paired && bensonActions && !bensonAvailable {
            paired = false
            message = "Benson is unavailable on this Mac. Turn it off in Session settings to use standard controls."
        }
        if action == "runTask" && running {
            remote.actionsLog = [prompt] + remote.actionsLog.filter { $0 != prompt }.prefix(9)
            draft = ""
        }
    }
}
