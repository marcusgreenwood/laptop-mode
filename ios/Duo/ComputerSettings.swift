import LocalAuthentication
import SwiftUI

enum ScreenBorder {
    static let key = "screenBorderPixels"
    // Preserve the previous toggle until a width is explicitly selected.
    static let initial: Double = (UserDefaults.standard.object(forKey: "screenBorder") as? Bool) == false ? 0 : 12
}

struct ComputerSettings: View {
    @ObservedObject var remote: Remote
    let changeMac: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(NativeDesktop.muteKey) private var muted = false
    @AppStorage(NativeDesktop.limitKey) private var videoLimit = 0
    @State private var monitor: MonitorOptions?
    @State private var changingMode = false
    @State private var modeError = ""
    @AppStorage(NativeDesktop.reducedKey) private var reducedNativeVideo = false
    @AppStorage("threeFingerPan") private var threeFingerPan = false
    @AppStorage("speed") private var speed = 1.0
    @AppStorage("pointerSize") private var pointerSize = 2.0
    @AppStorage("sideSwipeKeyboard") private var sideKeyboard = true
    @AppStorage("bensonActions") private var bensonActions = false
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage(DockVisibility.key) private var dockVisibility = DockVisibility.initial
    @AppStorage(ScreenBorder.key) private var borderPixels = ScreenBorder.initial
    private var deck = LaptopBackground()
    private var keycaps = LaptopBackground(.keys)
    @AppStorage("readMacReplies") private var readMacReplies = true
    @AppStorage("requireUnlock") private var secure = false
    @AppStorage("autoPower") private var autoPower = false
    @AppStorage("padPrecision") private var precision = false
    @AppStorage("padHaptics") private var haptics = false
    @AppStorage("trackpadScrollSpeed") private var scrollSpeed = 1.0
    @AppStorage("padMomentum") private var momentum = false
    @AppStorage("shortcutKeys") private var shortcuts = "S F T W"
    @State private var lockMessage = ""

    @ViewBuilder private var inputSettings: some View {
        Section {
            VStack(spacing: 10) {
                LabeledContent("Mouse sensitivity", value: speed.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                Slider(value: $speed, in: 0.25...3, step: 0.05) {
                    Text("Mouse sensitivity")
                } minimumValueLabel: {
                    Image(systemName: "tortoise")
                } maximumValueLabel: {
                    Image(systemName: "hare")
                }
                .accessibilityValue(speed.formatted(.percent.precision(.fractionLength(0))))
            }
            VStack(spacing: 10) {
                LabeledContent("Pointer size", value: pointerSize.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                Slider(value: $pointerSize, in: 1...3, step: 0.25) {
                    Text("Pointer size")
                } minimumValueLabel: {
                    Image(systemName: "cursorarrow").font(.caption)
                } maximumValueLabel: {
                    Image(systemName: "cursorarrow").font(.title2)
                }
                .accessibilityValue(pointerSize.formatted(.percent.precision(.fractionLength(0))))
            }
            Toggle("Accelerate pointer and slow drags",isOn:$precision)
            Toggle("Haptic clicks",isOn:$haptics)
            VStack(spacing: 10) {
                let value = scrollSpeed.formatted(.percent.precision(.fractionLength(0)))
                LabeledContent("Two-finger scroll speed", value: value).monospacedDigit()
                Slider(value: $scrollSpeed, in: 0.25...2.5, step: 0.05) {
                    Text("Two-finger scroll speed")
                }.accessibilityValue(value)
            }
            Toggle("Momentum scrolling",isOn:$momentum)
            Button("Reset pointer settings") {
                speed = 1
                precision = false
                haptics = false
                momentum = false
                scrollSpeed = 1
                pointerSize = 2
            }.disabled(speed == 1 && scrollSpeed == 1 && pointerSize == 2 && !precision && !haptics && !momentum)
        } footer: {
            Text("Pointer size changes how the pointer looks on this phone. Sensitivity controls how far it moves.")
        }
        Section {
            TextField("Command shortcuts",text:$shortcuts)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
            Text("Mac menu shortcuts · Separate letters with spaces. Use + for Shift, for example S F +P.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section {
            Toggle("Three fingers pan zoomed desktop", isOn: $threeFingerPan)
            ForEach([MacAction.overview,.windows,.right,.left], id: \.rawValue) { action in
                Button {
                    dismiss()
                    remote.performAction(action)
                } label: {
                    switch action {
                    case .overview: Label("Up · Mission Control",systemImage:"arrow.up")
                    case .windows: Label("Down · App Windows",systemImage:"arrow.down")
                    case .right: Label("Swipe left · Next Space",systemImage:"arrow.left")
                    default: Label("Swipe right · Previous Space",systemImage:"arrow.right")
                    }
                }.disabled(!remote.ready || (remote.native != nil && !remote.inputAllowed))
            }
        } header: {
            Text("Three- and four-finger swipes")
        } footer: {
            Text("Tap a command above or swipe on the desktop or trackpad. Switching Spaces requires multiple desktops. Turn on panning to reserve three fingers for moving the zoomed view on the desktop. Four fingers still control the Mac.")
        }
        Section {
            Toggle("Keyboard beside trackpad", isOn: $sideKeyboard)
            ColorPicker("Bottom screen colour", selection: Binding(
                get: { deck.color }, set: { deck.color = $0 }
            ), supportsOpacity: false)
            if sideKeyboard {
                ColorPicker(selection: Binding(
                    get: { keycaps.color }, set: { keycaps.color = $0 }
                ), supportsOpacity: false) {
                    HStack {
                        Text("Aa").font(.body.weight(.medium))
                            .foregroundStyle(keycaps.keyText)
                            .frame(width: 36, height: 32)
                            .background(keycaps.keyFill, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.secondary.opacity(0.35)))
                            .accessibilityHidden(true)
                        Text("Keyboard colour")
                    }
                }
                if !keycaps.automatic {
                    Button("Restore automatic key colour") { keycaps.reset() }
                }
            }
            if !deck.automatic {
                Button("Restore automatic background") { deck.reset() }
            }
        } header: {
            Text("Laptop Mode")
        } footer: {
            Text("Swipe or tap English keys on the left and use the trackpad on the right. Tap the mic beside Space to dictate. Turn off for Apple’s keyboard.")
        }
    }

    private func monitorRequest(_ selection: String = "") async {
        guard !changingMode else { return }
        changingMode = true
        defer { changingMode = false }
        modeError = ""
        guard let data = await remote.requestTool(DesktopTool(action: "monitor", name: selection))?.data,
              let options = try? JSONDecoder().decode(MonitorOptions.self, from: data) else {
            if !Task.isCancelled { modeError = "Couldn’t read the display mode. Refresh and check Mac tools access." }
            return
        }
        monitor = options
        if !selection.isEmpty {
            remote.restartStream()
            dismiss()
        }
    }

    private func resizeDesktop(_ target: String) {
        guard !changingMode else { return }
        changingMode = true
        modeError = ""
        Task {
            defer { changingMode = false }
            guard await remote.requestTool(DesktopTool(action: "desktopSize", name: target)) != nil else {
                modeError = "Couldn’t change desktop size. Refresh the display and try again."
                return
            }
            // Let WindowServer finish updating the display list before capture resumes.
            try? await Task.sleep(for: .milliseconds(900))
            guard remote.ready else { return }
            remote.restartStream()
            dismiss()
        }
    }

    @ViewBuilder private func desktopChoices(_ options: MonitorOptions) -> some View {
        Menu("Change desktop size") {
            if let bounds = remote.native?.view.bounds.size, bounds.width > 0, bounds.height > 0 {
                Section("Match this screen") {
                    ForEach([1280, 1600, 1920, 2560], id: \.self) { edge in
                        let size = DesktopSize(view: bounds, longEdge: edge)
                        if min(size.width, size.height) >= 480 {
                            Button("\(String(size.width)) × \(String(size.height))") {
                                resizeDesktop("\(size.width)x\(size.height)")
                            }
                        }
                    }
                }
            }
            Section("Standard sizes") {
                ForEach(["1024x768", "1280x720", "1440x900", "1600x900", "1920x1080", "2560x1440"], id: \.self) { size in
                    Button(size.replacingOccurrences(of: "x", with: " × ")) { resizeDesktop(size) }
                }
            }
        }
        if options.phoneDesktop == true {
            Button("Bring front window here") {
                Task {
                    if await remote.requestTool(DesktopTool(action: "moveWindow", name: "main")) != nil {
                        dismiss()
                    } else { modeError = "Couldn’t move the front window." }
                }
            }
            Button("Return to Mac display") { resizeDesktop("main") }
        } else {
            Text("Creates a desktop for this phone. macOS may make it the main display and rearrange windows. Return to the Mac display here or close phone desktops from the Mac menu.").font(.footnote)
        }
    }

    @ViewBuilder private var displaySettings: some View {
        Section {
            Picker("Show Mac Dock", selection: $dockVisibility) {
                ForEach(DockVisibility.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
        } footer: {
            Text("Always keeps the Dock above the keyboard. In Laptop Mode it sits just below the hinge.")
        }
        Section {
            VStack(spacing: 10) {
                let width = borderPixels == 0 ? "Off" : "\(Int(borderPixels)) px"
                LabeledContent("Black screen border", value: width).monospacedDigit()
                Slider(value: $borderPixels, in: 0...48, step: 1) {
                    Text("Black screen border")
                }
                .accessibilityValue(borderPixels == 0 ? "Off" : "\(Int(borderPixels)) pixels")
            }
            Button("Reset View", systemImage: "viewfinder") {
                remote.native?.view.focus(on: CGPoint(x: 0.5, y: 0.5), zoom: 1)
                dismiss()
            }
        }
        Section("Video resolution") {
            LabeledContent("Receiving", value: remote.videoSize ?? "Connecting…")
            Picker("Maximum size", selection: $videoLimit) {
                Text("Automatic").tag(0)
                ForEach([1280, 1920, 2560, 3840], id: \.self) { edge in
                    Text("\(String(edge)) px").tag(edge)
                }
            }.onChange(of: videoLimit) { _, value in
                if value != 0 { reducedNativeVideo = false }
                remote.restartStream()
                dismiss()
            }
            if videoLimit == 0 {
                Toggle("High resolution", isOn: Binding(
                    get: { !reducedNativeVideo }, set: {
                        reducedNativeVideo = !$0
                        remote.restartStream()
                        dismiss()
                    }
                ))
            }
            if remote.temporaryLowBandwidth {
                Text("Video quality temporarily reduced.").font(.footnote)
            }
            Text("Limits the longer edge of the video. The picture keeps its proportions and cannot exceed the Mac’s available pixels.").font(.footnote)
        }
        Section("Desktop size") {
            if remote.ticket == nil || !remote.inputAllowed {
                Text("Waiting for Mac tools. Check Accessibility for Laptop Lab Host if this continues.")
            } else {
                if let monitor {
                    LabeledContent(monitor.phoneDesktop == true ? "Phone desktop" : "Mac display", value: monitor.current.label)
                    if monitor.supportsDesktop == true { desktopChoices(monitor) }
                    if monitor.modes.count > 1 {
                        Menu("Change monitor resolution") {
                            ForEach(monitor.modes) { mode in
                                Button(mode.label) { Task { await monitorRequest(mode.id) } }
                                    .disabled(mode.id == monitor.current.id)
                            }
                        }
                        Text("This changes the desktop size on the Mac too.").font(.footnote)
                    } else if monitor.supportsDesktop != true {
                        Text("macOS offers one resolution for this display.").font(.footnote)
                    }
                    if monitor.canRestore {
                        Button("Restore previous resolution") { Task { await monitorRequest("restore") } }
                    }
                }
                if !modeError.isEmpty { Text(modeError).font(.footnote) }
                Button("Refresh display") { Task { await monitorRequest() } }
            }
        }
        .disabled(changingMode)
        .task(id: remote.inputAllowed ? remote.ticket : nil) {
            monitor = nil
            if remote.ticket != nil && remote.inputAllowed { await monitorRequest() }
        }
    }

    @ViewBuilder private var sessionSettings: some View {
        Section {
            Toggle("Require Face ID or passcode on return",isOn:Binding(get:{ secure },set:{ value in
                if !value || LAContext().canEvaluatePolicy(.deviceOwnerAuthentication,error:nil) {
                    secure = value
                    lockMessage = ""
                } else { lockMessage = "Set a device passcode before enabling this option." }
            }))
            if !lockMessage.isEmpty { Text(lockMessage).font(.footnote) }
            if remote.native != nil {
                Toggle("Read replies after typing", isOn: $readMacReplies)
                if readMacReplies {
                    Text("Laptop Host checks the active window every second until the reply settles, for up to 90 seconds. Siri and the Dynamic Island can show new text.").font(.footnote)
                }
                Toggle("Save data on metered networks and Low Power Mode",isOn:$autoPower)
                NavigationLink("Workspace") { WorkspaceOptions(remote:remote) }
                NavigationLink("Mac tools") { MacTools(remote:remote) }
                    .disabled(remote.ticket == nil || !remote.inputAllowed)
                if remote.ticket == nil {
                    Text("Mac tools connect automatically. Check Accessibility on the Mac if they stay unavailable.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        if remote.pair != nil {
            Section {
                if remote.native != nil {
                    Toggle("Mac sound", isOn: Binding(get: { !muted },set: { enabled in
                        muted = !enabled
                        remote.restartStream()
                        dismiss()
                    }))
                    LabeledContent("Control", value: remote.inputAllowed ? "Allowed" : "View only")
                }
            } header: {
                Text("Laptop Host")
            } footer: {
                Text("Paired phones get control and Mac tools automatically. To remove access, choose Paired phones → Revoke on your Mac.")
            }
            if remote.native != nil { MacAlertSettings(remote: remote) }
        }
        if let host = remote.url.host {
            ActionsSharing(host: host).id(host)
        }
        Section {
            Toggle("Use Benson for Actions", isOn: $bensonActions)
        } footer: {
            Text("Uses your Mac’s ChatGPT sign-in. A task can share window text and screenshots with Codex and control the Mac. Turn off to use the standard controls.")
        }
        Section {
            Button {
                remote.restartStream()
                dismiss()
            } label: {
                Label("Restart video stream", systemImage: "arrow.clockwise")
            }
        }
        Section {
            Button("Help, privacy and licences") { about = true }
            Button("Change Mac", systemImage: "desktopcomputer", action: changeMac)
        } footer: {
            Text("Laptop Mode reconnects when you open it. Change Mac lets you switch computers or forget the saved address.")
        }
    }

    @AppStorage("saverSeconds") private var saver = 120
    @AppStorage("offSeconds") private var off = 600
    @AppStorage(SaverStyle.key) private var style = SaverStyle.toasters
    @State private var preview = false
    @State private var about = false
    @State private var tab = "Display"

    private func timeout(_ label: String, _ selection: Binding<Int>) -> some View {
        Picker(label, selection: selection) {
            Text("Never").tag(0)
            ForEach([15, 30, 60, 120, 300, 600, 900, 1800, 3600], id: \.self) { seconds in
                Text(seconds < 60 ? "\(seconds) seconds" : seconds == 60 ? "1 minute" : "\(seconds / 60) minutes")
                    .tag(seconds)
            }
        }
    }

    @ViewBuilder private var screensaverSettings: some View {
        Section {
            Button { preview = true } label: {
                Label("Preview \(style.rawValue)", systemImage: "play.circle.fill")
            }
            timeout("Start after", $saver)
            SaverGallery(selection: $style) { preview = true }
        } header: {
            Text("Screensaver")
        } footer: {
            Text("Tap a design to select it. Tap it again to preview, then tap anywhere to return.")
        }
        Section {
            timeout("Screen off after", $off)
            Toggle("Keep screen awake", isOn: $keepAwake)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Both timers start at your last interaction. Screen off turns the view black and lets iOS Auto-Lock take over.")
                Text("Keep screen awake prevents Auto-Lock until screen off. If disabled, iOS may lock earlier.")
                if off > 0 && saver >= off {
                    Text("Screen off comes first. Choose a later screen-off time to see the screensaver.").foregroundStyle(.orange)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Settings tab", selection: $tab) {
                    ForEach(["Display", "Input", "Screensaver", "Session"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal).padding(.vertical, 8)
                Form {
                    switch tab {
                    case "Display": displaySettings
                    case "Input": inputSettings
                    case "Screensaver": screensaverSettings
                    default: sessionSettings
                    }
                }.id(tab)
            }
            .sheet(isPresented: $about) { ProductInfo() }
            .fullScreenCover(isPresented: $preview) {
                IdleScreen(mode: .screensaver) { preview = false }
            }
            .navigationTitle("Computer settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct ActionsSharing: View {
    @AppStorage private var sharing: Bool

    init(host: String) {
        _sharing = AppStorage(wrappedValue: false, DeskDivePair.sharingKey(host))
    }

    var body: some View {
        Section {
            Toggle("Share Actions with OpenAI", isOn: $sharing)
        } footer: {
            Text("For this Mac, allow the separately paired Actions helper to send instructions, window text, screenshots and results to OpenAI through your Mac’s account. Tasks can control the Mac for up to five minutes, including tasks started by Siri. Turn this off to block new tasks. Stop any active task in Actions.")
        }
    }
}
