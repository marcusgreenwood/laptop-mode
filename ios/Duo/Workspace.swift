import SwiftUI
import UserNotifications

struct WorkspaceKey: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var menu: String?
    var steps: [String] = []
    static func defaults(_ app: String) -> [Self] {
        let rows: [(String, String)]
        switch app.lowercased() {
        case "safari", "google chrome", "firefox", "arc":
            rows = [("Back", "BracketLeft"), ("Reload", "R"), ("Address", "L"), ("New tab", "T"), ("Close", "W")]
        case "xcode": rows = [("Run", "R"), ("Stop", "Period"), ("Build", "B"), ("Find", "F")]
        case "finder": rows = [("New folder", "+N"), ("Quick Look", "!Space"), ("Copy", "C"), ("Paste", "V")]
        case "terminal", "iterm2":
            rows = [("Cancel", "^C"), ("Clear", "K"), ("History", "!ArrowUp"), ("Paste", "V")]
        case "chatgpt", "codex", "claude":
            rows = [("New chat", "N"), ("Escape", "!Escape"), ("Paste", "V"), ("Send", "!Enter")]
        case "music", "spotify": rows = [("Previous", "ArrowLeft"), ("Play", "!Space"), ("Next", "ArrowRight")]
        default: rows = [("Copy", "C"), ("Paste", "V"), ("Undo", "Z"), ("Find", "F"), ("Save", "S")]
        }
        return rows.map { WorkspaceKey(title: $0.0, steps: [$0.1]) }
    }
    static func chord(_ token: String) -> ([String], String)? {
        var mods = [String]()
        var key = token
        if !key.contains("!") && !key.contains("^") { mods.append("MetaLeft") }
        if key.contains("^") { mods.append("ControlLeft") }
        if key.contains("+") { mods.append("ShiftLeft") }
        if key.contains("~") { mods.append("AltLeft") }
        key.removeAll { "!^+~".contains($0) }
        if key.count == 1 { key = (key.first?.isNumber == true ? "Digit" : "Key") + key.uppercased() }
        guard let code = LabInput.keyCodes.keys.first(where: { $0.lowercased() == key.lowercased() }) else {
            return nil
        }
        return (mods, code)
    }
}

@MainActor final class Workspace: ObservableObject {
    @Published var info = [String: String]()
    @Published var keys = [WorkspaceKey]()
    @Published var panel = false
    @Published var floating = false
    @Published var keyboard = false
    @Published var agent = false
    @Published var offerMic = false
    @Published var drag = false
    @Published var busy = false
    @Published var messages = [String]()
    @Published var clips = [(String, Data)]()
    @Published var showBar = UserDefaults.standard.bool(forKey: "workspaceBar")
    var app: String { info["app"] ?? "Mac" }
    var bundle: String { info["bundle"] ?? "" }
    var dockVisible = false
    var storage = ""
    func save() {
        guard !storage.isEmpty else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(keys), forKey: storage)
    }
    func focus(_ remote: Remote, field: Bool) {
        guard let view = remote.native?.view else { return }
        let prefix = field ? "" : "w"
        let x = Double(info[prefix + "x"] ?? "") ?? 0.5
        let y = Double(info[prefix + "y"] ?? "") ?? 0.5
        view.focus(on: CGPoint(x: x, y: y), zoom: field ? 2.5 : 1.65)
    }
    func monitor(_ remote: Remote, keyboardVisible: Binding<Bool>, pointer: Binding<Double>) async {
        let prefs = UserDefaults.standard
        var lastEditor = ""
        var resuming = remote.restoredViewport
        var listening = false
        while remote.ticket != nil && !Task.isCancelled {
            if remote.ready && remote.inputAllowed && UIApplication.shared.applicationState == .active,
                let response = await remote.requestTool(DesktopTool(action: "context", name: dockVisible ? "dock" : "")),
                let data = response.data,
                let next = try? JSONDecoder().decode([String: String].self, from: data), let id = next["bundle"]
            {
                if dockVisible, let items = response.dock { remote.dock.update(items) }
                let key = "workspace." + (remote.url.host ?? "") + "." + id
                let changed = storage != key
                if changed {
                    storage = key
                    keys =
                        prefs.data(forKey: key).flatMap {
                            try? JSONDecoder().decode([WorkspaceKey].self, from: $0)
                        } ?? WorkspaceKey.defaults(next["app"] ?? "")
                    if prefs.bool(forKey: "appLayouts"), let layout = prefs.dictionary(forKey: key + ".layout") {
                        keyboardVisible.wrappedValue = layout["keyboard"] as? Bool ?? false
                        pointer.wrappedValue = layout["pointer"] as? Double ?? 2
                        showBar = layout["bar"] as? Bool ?? false
                        if !resuming {
                            remote.native?.view.focus(
                                on: CGPoint(x: layout["x"] as? Double ?? 0.5, y: layout["y"] as? Double ?? 0.5),
                                zoom: layout["zoom"] as? Double ?? 1)
                        }
                    }
                }
                if info != next { info = next }
                if prefs.bool(forKey: "appLayouts"), let view = remote.native?.view {
                    let layout: [String: Any] = [
                        "keyboard": keyboardVisible.wrappedValue, "pointer": pointer.wrappedValue, "bar": showBar,
                        "zoom": Double(view.workspaceZoom), "x": Double(view.workspaceCenter.x),
                        "y": Double(view.workspaceCenter.y),
                    ]
                    if !(prefs.dictionary(forKey: key + ".layout") as NSDictionary? ?? [:]).isEqual(to: layout) {
                        prefs.set(layout, forKey: key + ".layout")
                    }
                }
                if !remote.showSettings && !remote.showDeskDive && !panel && !agent {
                    let editor = next["editor"] == nil ? "" : id + (next["x"] ?? "") + (next["y"] ?? "")
                    if !editor.isEmpty && lastEditor != editor {
                        if prefs.bool(forKey: "autoKeyboard") { keyboardVisible.wrappedValue = true }
                        if !resuming && prefs.bool(forKey: "smartZoom") { focus(remote, field: true) }
                    }
                    lastEditor = editor
                    resuming = false
                    let mic = next["mic"] == "yes"
                    if mic && !listening && prefs.bool(forKey: "micPrompt") && !remote.voiceLink.active {
                        offerMic = true
                    }
                    if !mic { offerMic = false }
                    listening = mic
                }
                if let battery = next["battery"] { BatteryCache.store(battery) }
            }
            do { try await Task.sleep(for: .milliseconds(950)) } catch { break }
        }
    }
    func run(_ key: WorkspaceKey, _ remote: Remote) {
        guard !busy, remote.inputAllowed, let ticket = remote.ticket else { return }
        let target = bundle
        busy = true
        Task {
            defer { busy = false }
            if let menu = key.menu {
                let reply = await remote.requestTool(DesktopTool(action: "choose", name: target, detail: menu))
                if reply == nil { remote.banner = "Command unavailable in the active app." }
                return
            }
            for step in key.steps {
                guard target == bundle, ticket == remote.ticket, remote.inputAllowed,
                    let (mods, code) = WorkspaceKey.chord(step)
                else { return }
                guard let data = try? JSONEncoder().encode(LabInput.key(code, mods)),
                    await remote.requestTool(.init(action: "shortcut", name: target, data: data)) != nil
                else {
                    remote.banner = "Shortcut stopped. Check the front app and Mac access."
                    return
                }
                remote.inputActivity.send()
                try? await Task.sleep(for: .milliseconds(180))
            }
        }
    }
    func lockDrag(_ remote: Remote) {
        remote.send(drag ? "up" : "down")
        drag.toggle()
    }
    func remember(_ name: String, _ data: Data) {
        guard UserDefaults.standard.bool(forKey: "clipHistory") else { return }
        clips.removeAll { $0.1 == data }
        clips.insert((name, data), at: 0)
        clips = Array(clips.prefix(8))
    }
}

struct WorkspaceOptions: View {
    @ObservedObject var remote: Remote
    @AppStorage("dragLock") var dragLock = false
    @AppStorage("autoKeyboard") var autoKeyboard = false
    @AppStorage("smartZoom") var smartZoom = false
    @AppStorage("appLayouts") var layouts = false
    @AppStorage("micPrompt") var mic = false
    @AppStorage("saveDictations") var dictations = false
    @AppStorage("clipHistory") var clips = false
    @AppStorage("taskNotices") var notices = false
    @AppStorage("watchControl") var watch = false
    @AppStorage("hardwareInput") var external = false
    @AppStorage("keyRegion") var region = "Automatic"
    @AppStorage("favouriteTask") var favourite = ""
    var body: some View {
        Form {
            Section("Desktop") {
                Toggle("Keep dragging after a long press", isOn: $dragLock)
                Toggle("Automatic keyboard", isOn: $autoKeyboard)
                Toggle("Zoom to focused field", isOn: $smartZoom)
                Toggle("Remember layout per app", isOn: $layouts)
                Toggle("Offer phone mic when Mac listens", isOn: $mic)
                Toggle("Apple Watch control", isOn: $watch)
                Toggle("Physical keyboard and mouse", isOn: $external)
                Picker("Letter layout", selection: $region) {
                    ForEach(["Automatic", "QWERTY", "AZERTY", "QWERTZ"], id: \.self) { Text($0) }
                }
            }
            Section {
                Toggle("Remember clipboard transfers", isOn: $clips).onChange(of: clips) { _, on in
                    if !on { remote.workspace.clips = [] }
                }
                Toggle("Remember dictations", isOn: $dictations).onChange(of: dictations) { _, on in
                    if !on { DictationArchive.clear() }
                }
                Toggle("Notify when Actions finish", isOn: $notices).onChange(of: notices) { _, on in
                    if on {
                        Task {
                            notices =
                                (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                                    .alert, .sound,
                                ])) == true
                        }
                    }
                }
            } footer: {
                Text(
                    "Clipboard history keeps the last eight transfers in this session. Dictations stay on this phone until cleared."
                )
            }
            Section("Widget favourite") {
                TextField("Action to run", text: $favourite, axis: .vertical)
            }
            UnlockSetup(remote: remote)
        }.navigationTitle("Workspace")
    }
}

struct WorkspacePanel: View {
    @ObservedObject var remote: Remote
    @ObservedObject var space: Workspace
    @State private var menus = [String]()
    @State private var search = ""
    @State private var title = ""
    @State private var steps = [String]()
    @State private var step = ""
    @State private var recording = false
    @State private var shift = false
    @State private var modifier = ""
    @State private var option = false
    @State private var history = DictationArchive.load()
    @State private var status = ""
    @State private var edit: EditMode = .inactive
    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty {
                    Section {
                        Toggle("Show app toolbar", isOn: $space.showBar).onChange(of: space.showBar) { _, v in
                            UserDefaults.standard.set(v, forKey: "workspaceBar")
                        }
                        NavigationLink("Workspace settings") { WorkspaceOptions(remote: remote) }
                        Button("Agent mode", systemImage: "waveform") {
                            space.panel = false
                            space.agent = true
                        }
                        Button("Floating keyboard and pad") {
                            space.panel = false
                            space.floating.toggle()
                        }
                        Button(space.drag ? "Drop" : "Lock drag") {
                            space.panel = false
                            space.lockDrag(remote)
                        }
                        Button("Zoom to window") {
                            space.focus(remote, field: false)
                            space.panel = false
                        }
                        Button("Reset zoom") {
                            remote.native?.view.focus(on: CGPoint(x: 0.5, y: 0.5), zoom: 1)
                            space.panel = false
                        }
                        Button("Bring window here") { tool("moveWindow", "main") }
                        Button("Move to next display") { tool("moveWindow", "next") }
                    }
                    Section("Toolbar · " + space.app) {
                        ForEach(space.keys) { key in
                            Button(key.title) {
                                space.run(key, remote)
                                space.panel = false
                            }
                        }.onMove { source, to in
                            space.keys.move(fromOffsets: source, toOffset: to)
                            space.save()
                        }
                        .onDelete { offsets in
                            space.keys.remove(atOffsets: offsets)
                            space.save()
                        }
                        Button("Restore suggested keys") {
                            space.keys = WorkspaceKey.defaults(space.app)
                            space.save()
                        }
                    }
                    Section("Record a shortcut") {
                        TextField("Button name", text: $title)
                        Button(recording ? "Stop recording" : "Record keys") { recording.toggle() }
                        if recording {
                            Picker("Modifier", selection: $modifier) {
                                Text("Command").tag("")
                                Text("Control").tag("^")
                                Text("Plain").tag("!")
                            }.pickerStyle(.segmented)
                            Toggle("Shift", isOn: $shift)
                            Toggle("Option", isOn: $option)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                                ForEach(
                                    Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init) + [
                                        "Tab", "Enter", "Space", "Escape", "ArrowLeft", "ArrowRight", "ArrowUp",
                                        "ArrowDown",
                                    ], id: \.self
                                ) { key in
                                    Button(key.replacingOccurrences(of: "Arrow", with: "")) {
                                        steps.append(modifier + (shift ? "+" : "") + (option ? "~" : "") + key)
                                        if steps.count == 12 { recording = false }
                                    }.buttonStyle(.borderless).disabled(steps.count >= 12)
                                }
                            }
                        }
                        TextField("Keystroke, e.g. +P", text: $step).autocorrectionDisabled()
                        Button("Record step") {
                            steps.append(step)
                            step = ""
                        }.disabled(WorkspaceKey.chord(step) == nil || steps.count >= 12)
                        if !steps.isEmpty {
                            Text(steps.joined(separator: " → "))
                            Button("Undo last step") { _ = steps.popLast() }
                            Button("Pin to toolbar") {
                                space.keys.append(WorkspaceKey(title: title, steps: steps))
                                space.save()
                                title = ""
                                steps = []
                            }.disabled(title.isEmpty)
                        }
                        Text(
                            "Letters use Command. Add + for Shift, ~ for Option, ^ for Control instead of Command, or ! for a plain key."
                        ).font(.footnote)
                    }
                    Section("Mac") {
                        NavigationLink("Mac tools") { MacTools(remote: remote) }
                        Button("Unlock with Face ID") { Task { status = await MacUnlock.unlock(remote) } }
                        ForEach(["wake", "lock", "sleep"], id: \.self) { item in
                            Button(item.capitalized) { tool("power", item) }
                        }
                        if !status.isEmpty { Text(status) }
                    }
                    if !history.isEmpty {
                        Section("Dictations") {
                            ForEach(history, id: \.self) { text in
                                Button(text) {
                                    remote.send("text", text)
                                    space.panel = false
                                }
                            }
                            Button("Clear dictations", role: .destructive) {
                                DictationArchive.clear()
                                history = []
                            }
                        }
                    }
                }
                Section("Commands · " + space.app) {
                    if menus.isEmpty { Text("No available menu commands.") }
                    ForEach(
                        menus.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self
                    ) { item in
                        HStack {
                            Button(item) {
                                space.run(WorkspaceKey(title: item, menu: item), remote)
                                space.panel = false
                            }
                            Spacer()
                            Button("Pin", systemImage: "pin") {
                                space.keys.append(
                                    WorkspaceKey(
                                        title: item.components(separatedBy: " › ").last ?? item, menu: item))
                                space.save()
                            }.labelStyle(.iconOnly)
                        }.buttonStyle(.borderless)
                    }
                }
            }.searchable(text: $search, prompt: "Search Mac menu commands")
                .environment(\.editMode, $edit)
                .navigationTitle(space.app).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(edit == .active ? "Finish" : "Arrange") {
                            edit = edit == .active ? .inactive : .active
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { space.panel = false } }
                }
                .task(id: space.bundle) {
                    menus = []
                    if let data = await remote.requestTool(DesktopTool(action: "menu", name: space.bundle))?.data,
                        !Task.isCancelled
                    {
                        menus = (try? JSONDecoder().decode([String].self, from: data)) ?? []
                    }
                }
        }
    }
    func tool(_ action: String, _ name: String) {
        Task {
            status = await remote.requestTool(DesktopTool(action: action, name: name))?.detail ?? "Mac unavailable"
        }
    }
}

struct WorkspaceOverlay: View {
    @ObservedObject var remote: Remote
    @ObservedObject var space: Workspace
    @Binding var keyboard: Bool
    @Binding var pointer: Double
    let speed: Double
    @State private var offset = CGSize.zero
    @GestureState private var motion = CGSize.zero
    var body: some View {
        VStack {
            if space.drag || space.offerMic || space.showBar {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        Button {
                            space.panel = true
                        } label: {
                            Label(space.app, systemImage: "slider.horizontal.3")
                        }
                        if space.drag { Button("Drop") { space.lockDrag(remote) } }
                        if space.offerMic {
                            Button("Use iPhone mic") {
                                space.offerMic = false
                                remote.native?.beginVoice(
                                    VoiceRequest(id: UUID(), mode: .microphone, code: "", modifiers: []),
                                    captions: false)
                            }
                            Button("Dismiss") { space.offerMic = false }
                        }
                        if space.showBar {
                            ForEach(space.keys) { key in
                                Button(key.title) { space.run(key, remote) }
                                    .contextMenu {
                                        Button("Edit toolbar") { space.panel = true }
                                        Button("Remove", role: .destructive) {
                                            space.keys.removeAll { $0.id == key.id }
                                            space.save()
                                        }
                                    }
                            }
                        }
                    }.font(.footnote.bold()).buttonStyle(.bordered).padding(5)
                }.background(.regularMaterial, in: Capsule()).padding(.horizontal, 8)
            }
            Spacer()
        }
        .overlay {
            if space.floating {
                GeometryReader { geo in
                    let width = min(385, geo.size.width - 10)
                    let height = min(236, geo.size.height - 10)
                    VStack(spacing: 4) {
                        HStack {
                            Image(systemName: "line.3.horizontal").frame(maxWidth: .infinity, minHeight: 32)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture().updating($motion) { v, s, _ in s = v.translation }.onEnded { v in
                                        offset.width += v.translation.width
                                        offset.height += v.translation.height
                                        offset.width = max(
                                            (width - geo.size.width) / 2,
                                            min(offset.width, (geo.size.width - width) / 2))
                                        offset.height = max(
                                            (height - geo.size.height) / 2,
                                            min(offset.height, (geo.size.height - height) / 2))
                                    })
                            Button(space.keyboard ? "Trackpad" : "Keyboard") { space.keyboard.toggle() }
                            Button("Close") { space.floating = false }
                        }
                        if space.keyboard {
                            ForEach(remote.letterRows, id: \.self) { row in
                                HStack(spacing: 2) {
                                    ForEach(Array(row), id: \.self) { letter in
                                        Button(String(letter)) { remote.send("text", String(letter)) }.frame(
                                            maxWidth: .infinity)
                                    }
                                }.frame(maxHeight: .infinity)
                            }
                            HStack {
                                Button("Space") { remote.send("key", "Space") }
                                Spacer()
                                Button("⌫") { remote.send("key", "Backspace") }
                                Spacer()
                                Button("Return") { remote.send("key", "Enter") }
                            }
                        } else {
                            Pad(remote: remote, speed: speed).background(
                                Color.secondary.opacity(0.15), in: .rect(cornerRadius: 12))
                        }
                    }.padding(10).frame(width: width, height: height).background(
                        .thickMaterial, in: .rect(cornerRadius: 18)
                    )
                    .position(
                        x: max(
                            width / 2,
                            min(geo.size.width - width / 2, geo.size.width / 2 + offset.width + motion.width)),
                        y: max(
                            height / 2,
                            min(geo.size.height - height / 2, geo.size.height / 2 + offset.height + motion.height))
                    )
                }
            }
        }
        .task(id: remote.ticket) { await space.monitor(remote, keyboardVisible: $keyboard, pointer: $pointer) }
        .sheet(isPresented: $space.panel) { WorkspacePanel(remote: remote, space: space) }
        .sheet(isPresented: $space.agent) { AgentConsole(remote: remote, space: space) }
        .background(HardwareBridge(remote: remote, space: space, typing: keyboard).allowsHitTesting(false))
    }
}

struct AgentConsole: View {
    @ObservedObject var remote: Remote
    @ObservedObject var space: Workspace
    @State private var draft = ""
    @StateObject private var speech = Dictation()
    @State private var sending = false
    @ObservedObject private var commands = LaptopCommands.shared
    var body: some View {
        NavigationStack {
            VStack {
                List {
                    ForEach(Array(space.messages.enumerated()), id: \.offset) { _, line in
                        Text(line).textSelection(.enabled)
                    }
                    if let state = commands.status { Text(state.message).foregroundStyle(.secondary) }
                }
                if speech.active { Text(speech.text) }
                HStack {
                    Button {
                        if speech.active { speech.stop() } else { speech.start(live: false) }
                    } label: {
                        Image(systemName: speech.active ? "stop.circle.fill" : "mic.fill")
                    }
                    TextField("Message " + space.app, text: $draft, axis: .vertical).textFieldStyle(.roundedBorder)
                    Button("Send") {
                        let prompt = draft
                        space.messages.append("You · " + prompt)
                        draft = ""
                        sending = true
                        Task {
                            let result = await LaptopCommands.shared.type(prompt, on: remote)
                            space.messages.append(result.message)
                            sending = false
                        }
                    }.disabled(draft.isEmpty || sending || speech.active)
                }.padding()
            }.navigationTitle("Agent · " + space.app).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { space.agent = false } }
                .onReceive(speech.output) { draft = $0 }
                .onDisappear { speech.cancel() }
        }
    }
}

extension Remote {
    var letterRows: [String] {
        let region = UserDefaults.standard.string(forKey: "keyRegion") ?? "Automatic"
        let layout = (region == "Automatic" ? workspace.info["keyboard"] ?? "" : region).lowercased()
        if ["french", "belgian", "azerty"].contains(where: layout.contains) {
            return ["azertyuiop", "qsdfghjklm", "wxcvbn"]
        }
        if ["german", "swiss", "qwertz", "austrian"].contains(where: layout.contains) {
            return ["qwertzuiop", "asdfghjkl", "yxcvbnm"]
        }
        return ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    }
}

enum DictationArchive {
    static let file = URL.applicationSupportDirectory.appending(path: "dictations.json")
    static func load() -> [String] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
    static func add(_ text: String) {
        guard !text.isEmpty, UserDefaults.standard.bool(forKey: "saveDictations") else { return }
        var path = file
        try? FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let list = Array(([text] + load().filter { $0 != text }).prefix(100))
        try? JSONEncoder().encode(list).write(to: path, options: [.atomic, .completeFileProtection])
        var metadata = URLResourceValues()
        metadata.isExcludedFromBackup = true
        try? path.setResourceValues(metadata)
    }
    static func clear() { try? FileManager.default.removeItem(at: file) }
}
