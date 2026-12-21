import SwiftUI

extension Remote {
    private var agentKey: String { "agentVoice." + (url.host ?? "") }
    var savedAgent: VoiceRequest? {
        get {
            guard let data = UserDefaults.standard.data(forKey: agentKey),
                let voice = try? JSONDecoder().decode(VoiceRequest.self, from: data),
                voice.target != nil, voice.valid
            else { return nil }
            return voice
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: agentKey)
            } else {
                UserDefaults.standard.removeObject(forKey: agentKey)
            }
        }
    }

    func tapWaveform() {
        if voiceLink.active {
            voiceLink.stop()
            return
        }
        guard let native, ready, inputAllowed, ticket != nil, let saved = savedAgent,
            voiceLink.status.isEmpty
        else {
            showDeskDive = true
            return
        }
        send("release")
        let request = VoiceRequest(
            id: UUID(), mode: saved.mode, code: saved.code, modifiers: saved.modifiers, target: saved.target)
        native.beginVoice(
            request, captions: UserDefaults.standard.object(forKey: "voiceCaptions") as? Bool ?? true)
    }
}

struct VoiceActions: View {
    @State private var apps = [String: String]()
    @State private var targetID = ""
    @State private var autoInput = false
    @State private var loading = false
    @State private var loadError = false
    @State private var initialized = false
    @State private var automatic = true
    @State private var pinned = false

    private var selected: VoiceTarget? {
        guard let name = apps[targetID] else { return nil }
        return VoiceTarget(bundleID: targetID, name: name, useSystemInput: autoInput)
    }
    private var agentMode: VoiceRequest.Mode {
        if !targetID.isEmpty && automatic { return .voiceButton }
        return mode == .voiceButton ? .microphone : mode
    }
    private var sortedIDs: [String] {
        let preferred = ["chatgpt", "codex", "claude", "gemini", "perplexity", "copilot"]
        return apps.keys.sorted { lhs, rhs in
            let a = apps[lhs] ?? ""
            let b = apps[rhs] ?? ""
            let x = preferred.contains(a.lowercased())
            let y = preferred.contains(b.lowercased())
            if x != y { return x }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
    private func loadApps() async {
        guard remote.native != nil, remote.ticket != nil else { return }
        loading = true
        defer { loading = false }
        guard let data = await remote.requestTool(DesktopTool(action: "voiceAgents"))?.data,
            let names = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            if !Task.isCancelled { loadError = true }
            return
        }
        loadError = false
        apps = names
        if !initialized, let saved = remote.savedAgent, let app = saved.target {
            pinned = true
            if names[app.bundleID] != nil {
                targetID = app.bundleID
                automatic = saved.mode == .voiceButton
                autoInput = app.useSystemInput
                if !automatic { mode = saved.mode }
                code = saved.code
                command = saved.modifiers.contains("MetaLeft")
                option = saved.modifiers.contains("AltLeft")
                control = saved.modifiers.contains("ControlLeft")
                shift = saved.modifiers.contains("ShiftLeft")
            }
        }
        initialized = true
    }
    @ViewBuilder private var agentPicker: some View {
        Section {
            if remote.ticket == nil {
                Text("Waiting for Mac tools. Check Accessibility on your Mac.")
            } else if loading {
                ProgressView("Finding Mac apps…")
            } else if loadError {
                Text("Update Laptop Host to enable one-tap voice.")
                Button("Retry") { Task { await loadApps() } }
            } else {
                Picker(
                    "App",
                    selection: Binding(
                        get: { targetID },
                        set: { id in
                            targetID = id
                            automatic = true
                            autoInput = false

                        })
                ) {
                    Text("Manual microphone").tag("")
                    ForEach(sortedIDs, id: \.self) { id in Text(apps[id] ?? id).tag(id) }
                }.pickerStyle(.navigationLink)
                if selected != nil {
                    Toggle(
                        "Find voice button automatically",
                        isOn: Binding(
                            get: { automatic },
                            set: { value in
                                if !value && mode == .microphone { mode = .toggle }
                                automatic = value
                            }))
                    Toggle("Use BlackHole as Mac input while talking", isOn: $autoInput)
                }
            }
            if pinned {
                Button("Reset waveform to Actions") {
                    remote.savedAgent = nil
                    pinned = false
                    targetID = ""
                    autoInput = false
                }
            }
        } header: {
            Text("One-tap voice")
        } footer: {
            if selected != nil {
                Text(
                    autoInput
                        ? "All apps using the system input can hear your phone. Laptop Host restores the previous input on Stop unless you changed it."
                        : "Choose BlackHole 2ch in the agent. If it only uses the Mac’s default microphone, enable temporary switching."
                )
            } else {
                Text(
                    "Choose a Mac app once. Tap the waveform to talk, then tap it again to stop. Mac → Actions changes this choice."
                )
            }
        }
    }

    @ObservedObject var remote: Remote
    @AppStorage("voiceMode") private var mode = VoiceRequest.Mode.microphone
    @AppStorage("voiceCode") private var code = "Space"
    @AppStorage("voiceCmd") private var command = false
    @AppStorage("voiceAlt") private var option = true
    @AppStorage("voiceCtrl") private var control = false
    @AppStorage("voiceShift") private var shift = false
    @AppStorage("voiceDuplex") private var duplex = false
    @AppStorage("agentDuplex") private var agentDuplex = true
    @AppStorage("voiceCaptions") private var captions = true
    @Environment(\.dismiss) private var dismiss

    private var modifiers: [String] {
        [
            command ? "MetaLeft" : nil, option ? "AltLeft" : nil,
            control ? "ControlLeft" : nil, shift ? "ShiftLeft" : nil,
        ].compactMap { $0 }
    }
    private var hint: String {
        switch agentMode {
        case .voiceButton: "Laptop Host will open the app and press its voice button."
        case .microphone: "Start listening in the Mac app yourself."
        case .startOnly: "Press the shortcut once when audio starts."
        case .toggle: "Press once to start and again to stop. Begin with the Mac app’s microphone off."
        case .hold: "Hold the key with these modifiers until you stop."
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if remote.native != nil { agentPicker }
                Section("Voice control") {
                    if remote.native != nil {
                        if agentMode != .voiceButton {
                            Picker("Activation", selection: $mode) {
                                if targetID.isEmpty {
                                    Text("Microphone only").tag(VoiceRequest.Mode.microphone)
                                }
                                Text("Press once").tag(VoiceRequest.Mode.startOnly)
                                Text("Toggle").tag(VoiceRequest.Mode.toggle)
                                Text("Hold key").tag(VoiceRequest.Mode.hold)
                            }
                        }
                        if agentMode != .microphone && agentMode != .voiceButton {
                            Picker("Key", selection: $code) {
                                ForEach(LabInput.keyCodes.keys.sorted(), id: \.self) { item in
                                    Text(
                                        item.replacingOccurrences(of: "Key", with: "").replacingOccurrences(
                                            of: "Digit", with: "")
                                    ).tag(item)
                                }
                            }
                            HStack {
                                modifier("⌃", "Control", $control)
                                modifier("⌥", "Option", $option)
                                modifier("⇧", "Shift", $shift)
                                modifier("⌘", "Command", $command)
                            }
                        }
                        Text(hint).font(.footnote).foregroundStyle(.secondary)
                        Toggle("Live captions on iPhone", isOn: $captions)
                        if remote.native?.audio != nil {
                            Toggle("Hear Mac while speaking", isOn: targetID.isEmpty ? $duplex : $agentDuplex)
                            if targetID.isEmpty ? duplex : agentDuplex {
                                Text("Use headphones to avoid echo.").font(.footnote)
                            }
                        } else if selected != nil {
                            Text("Enable Mac sound in Computer settings → Session to hear replies.").font(
                                .footnote)
                        }
                    }
                }
                Section {
                    if targetID.isEmpty {
                        Text(
                            "Select BlackHole 2ch as your app’s microphone. Focus that app or set a global shortcut."
                        )
                    }
                    if remote.native != nil {
                        if !remote.inputAllowed {
                            Text("Waiting for control. Check Mac Accessibility.").foregroundStyle(.orange)
                        }
                        Button {
                            let voice = VoiceRequest(
                                id: UUID(), mode: agentMode, code: code, modifiers: modifiers, target: selected
                            )
                            if selected != nil { remote.savedAgent = voice }
                            remote.native?.beginVoice(voice, captions: captions)
                            remote.showDeskDive = false
                        } label: {
                            Label(
                                selected.map { "Save & talk to " + $0.name } ?? "Start microphone",
                                systemImage: "mic.fill"
                            ).frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).disabled(
                            !remote.ready || !remote.inputAllowed || loading
                                || (!targetID.isEmpty && (selected == nil || remote.ticket == nil)))
                    }
                } footer: {
                    Text(
                        "Tap Stop on the desktop to finish. Audio stops after one minute or when you leave Laptop Mode. Captions require on-device speech recognition."
                    )
                }
            }
            .task(id: remote.ticket) { await loadApps() }
            .navigationTitle("Voice apps").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }.presentationDetents([.large])
    }
    private func modifier(_ symbol: String, _ name: String, _ selection: Binding<Bool>) -> some View {
        Button {
            selection.wrappedValue.toggle()
        } label: {
            Text(symbol).font(.title3).frame(maxWidth: .infinity, minHeight: 38)
                .background(
                    selection.wrappedValue ? Color.indigo : Color.secondary.opacity(0.15),
                    in: .rect(cornerRadius: 10)
                )
                .foregroundStyle(selection.wrappedValue ? Color.white : Color.primary)
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(selection.wrappedValue ? "On" : "Off")
    }
}

struct VoiceOverlay: View {
    @ObservedObject var voice: VoiceLink
    var body: some View {
        if voice.active || !voice.status.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: voice.live ? "mic.fill" : "waveform").foregroundStyle(
                        voice.live ? .red : .mint)
                    Text(voice.status).font(.caption.bold())
                    Spacer(minLength: 4)
                    Button(voice.active ? "Stop" : "Dismiss") { voice.stop() }
                        .buttonStyle(.borderedProminent).tint(voice.active ? .red : .indigo)
                }
                if !voice.caption.isEmpty {
                    Text(verbatim: voice.caption).font(.body.weight(.medium)).lineLimit(3)
                        .truncationMode(.head).multilineTextAlignment(.leading)
                }
            }
            .foregroundStyle(.white).padding(10).background(.black.opacity(0.84), in: .rect(cornerRadius: 16))
            .frame(maxWidth: 560).padding(8)
        }
    }
}
