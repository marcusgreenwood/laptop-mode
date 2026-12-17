import WebKit
import SwiftUI

struct MacDisplay: Decodable, Identifiable {
    let id, name: String
    let width, height, pixelWidth: Int
    let isVirtual, canRestore: Bool
    var modes: [[Int]]?
    var title: String { isVirtual ? "Virtual display" : name.isEmpty ? "Mac display" : name }
}

struct DisplayStatus: Decodable {
    var displays: [MacDisplay]?
    var current: String?
    var virtual: Bool?
    var error: String?
}

struct ComputerSettings: View {
    @ObservedObject var remote: Remote
    let desktop: CGSize
    let changeMac: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Remote.bandwidthPreference) private var reducedBandwidth = true
    @AppStorage("threeFingerPan") private var threeFingerPan = false
    @AppStorage("speed") private var speed = 1.0
    @AppStorage("pointerSize") private var pointerSize = 2.0
    @AppStorage("sideSwipeKeyboard") private var sideKeyboard = true
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("screenBorder") private var screenBorder = true
    @AppStorage("desktopLength") private var length = 1440
    @AppStorage("desktopRetina") private var retina = true
    private var deck = LaptopBackground()
    private var keycaps = LaptopBackground(.keys)
    @State private var status = DisplayStatus()
    @State private var health: [String: Int]?
    @State private var busy = false
    @State private var failure: String?
    @State private var pendingMode: [Int]?

    private var displays: [MacDisplay] { status.displays ?? [] }
    private var selected: MacDisplay? { displays.first { $0.id == status.current } }
    private var virtual: MacDisplay? { displays.first { $0.isVirtual } }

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
            Button("Reset pointer settings") {
                speed = 1
                pointerSize = 2
            }.disabled(speed == 1 && pointerSize == 2)
        } footer: {
            Text("Pointer size changes how the pointer looks on this phone. Sensitivity controls how far it moves.")
        }
        Section {
            Toggle("Three fingers pan zoomed desktop", isOn: $threeFingerPan)
            Label("Up · Mission Control", systemImage: "arrow.up")
            Label("Down · App Windows", systemImage: "arrow.down")
            Label("Left or right · Switch Spaces", systemImage: "arrow.left.and.right")
        } header: {
            Text("Three- and four-finger swipes")
        } footer: {
            Text("Swipe on the desktop or trackpad. Turn on panning to reserve three fingers for moving the zoomed view on the desktop. Four fingers still control the Mac.")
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
            Text("Laptop mode")
        } footer: {
            Text("Swipe or tap English keys on the left and use the trackpad on the right. Tap the mic beside Space to dictate. Turn off for Apple’s keyboard.")
        }
    }

    @ViewBuilder private var displaySettings: some View {
        Section { Toggle("Black screen border", isOn: $screenBorder) }
        if let failure {
            Section {
                Text(failure).foregroundStyle(.red)
                Button("Refresh displays") { request("status") }
            }
        }
        if !displays.isEmpty {
            if status.virtual == true { matching }
            Section("Mac displays") {
                ForEach(displays) { display in
                    Button {
                        request("select", id: display.id)
                    } label: {
                        HStack {
                            Image(systemName: display.isVirtual ? "rectangle.dashed" : "display")
                            VStack(alignment: .leading) {
                                Text(display.title)
                                Text(
                                    "\(display.width) × \(display.height)\(display.pixelWidth > display.width ? " · HiDPI" : "")"
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if display.id == status.current {
                                Image(systemName: "checkmark").foregroundStyle(.mint)
                            }
                        }
                    }.tint(.primary)
                }
                if let display = selected {
                    let modes = (display.modes ?? []).filter { $0.count == 3 }
                    if modes.count > 1 {
                        Menu("Change monitor resolution") {
                            ForEach(modes, id: \.self) { mode in
                                Button("\(mode[0]) × \(mode[1]) · \(mode[2])×") { pendingMode = mode }
                            }
                        }
                    }
                    if display.canRestore {
                        Button("Restore previous resolution") { request("restore", id: display.id) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var sessionSettings: some View {
        Section {
            Toggle("Reduce video bandwidth", isOn: $reducedBandwidth)
                .onChange(of: reducedBandwidth) { _, _ in
                    remote.refreshQuality()
                    dismiss()
                }
        } footer: {
            Text("Targets 30 fps at up to 1440 pixels per side and 5 Mbps. Changing this restarts video without resizing the Mac desktop. Turn off for full quality.")
        }
        Section {
            Button {
                remote.restartStream()
                dismiss()
            } label: {
                Label("Restart video stream", systemImage: "arrow.clockwise")
            }
            Button {
                request("toolbar")
            } label: {
                Label("Show viewer controls", systemImage: "slider.horizontal.3")
            }
        } footer: {
            Text("Adjust streaming quality, sound and pointer controls in the viewer toolbar.")
        }
        if let health {
            Section("Current session") {
                LabeledContent("Network interruptions", value: String(health["interruptions"] ?? 0))
                LabeledContent("Video view switches", value: String(health["swaps"] ?? 0))
                LabeledContent("Video recovery attempts", value: String(health["repairs"] ?? 0))
                LabeledContent("Connection replacements", value: String(health["replacements"] ?? 0))
                DisclosureGroup("Recent connection events") {
                    Text(remote.history).font(.footnote.monospacedDigit())
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        Section {
            Button("Change Mac", systemImage: "desktopcomputer", action: changeMac)
        } footer: {
            Text("Laptop reconnects when you open it. Change Mac lets you switch computers or forget the saved address.")
        }
    }

    @AppStorage("saverSeconds") private var saver = 120
    @AppStorage("offSeconds") private var off = 600
    @State private var preview = false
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

    @ViewBuilder private var idleSettings: some View {
        Section {
            Button { preview = true } label: {
                Label("Preview flying toasters", systemImage: "play.circle.fill")
            }
            timeout("Start after", $saver)
        } header: {
            Text("Screensaver")
        } footer: {
            Text("Tap anywhere to return. The first tap stays on this phone.")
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
                    ForEach(["Display", "Input", "Idle", "Session"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal).padding(.vertical, 8)
                Form {
                    switch tab {
                    case "Display": displaySettings
                    case "Input": inputSettings
                    case "Idle": idleSettings
                    default: sessionSettings
                    }
                }.id(tab)
            }
            .disabled(busy)
            .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Circle()) } }
            .fullScreenCover(isPresented: $preview) {
                IdleScreen(mode: .toasters) { preview = false }
            }
            .interactiveDismissDisabled(busy)
            .navigationTitle("Computer settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .task {
                let result = try? await remote.web.evaluateJavaScript("window.duoStreamHealth?.()")
                health = result as? [String: Int]
                await perform("status")
            }
            .confirmationDialog(
                "Change the physical Mac monitor resolution?",
                isPresented: Binding(
                    get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } }),
                titleVisibility: .visible, presenting: pendingMode
            ) { mode in
                Button("Change resolution") {
                    if let selected {
                        request(
                            "mode", id: selected.id,
                            mode: ["width": mode[0], "height": mode[1], "hiDPI": mode[2] == 2])
                    }
                }
            }
        }
    }

    private var matching: some View {
        let size = DesktopSize(view: desktop, longEdge: length)
        let applied =
            selected?.isVirtual == true && selected?.width == size.width && selected?.height == size.height
            && selected?.pixelWidth == size.width * (retina ? 2 : 1)
        return Section {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.mint.opacity(0.15))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.mint, lineWidth: 1.5))
                    .aspectRatio(desktop.width / max(1, desktop.height), contentMode: .fit)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Match phone aspect ratio").font(.headline)
                    Text("\(size.width) × \(size.height) · \(retina ? "2×" : "1×")").foregroundStyle(
                        .secondary)
                }
            }
            Picker("Desktop size", selection: $length) {
                Text("Larger text").tag(1080)
                Text("Balanced").tag(1440)
                Text("More space").tag(1920)
            }
            Toggle("HiDPI", isOn: $retina)
            Button {
                request(
                    "match", id: virtual?.id ?? "",
                    mode: ["width": size.width, "height": size.height, "hiDPI": retina])
            } label: {
                Text(
                    applied ? "Matched" : virtual == nil ? "Create matching display" : "Use matching display"
                )
                .fontWeight(.semibold).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).disabled(applied)
        } header: {
            Text("Phone layout")
        } footer: {
            Text(
                virtual == nil
                    ? "Adds a separate desktop on your Mac. Move windows there or open apps on it. Match again after rotating or folding."
                    : "Resizes the Mac’s shared virtual display to fit the current desktop area. Match again after rotating or folding."
            )
        }
    }

    private func request(_ action: String, id: String = "", mode: [String: Any] = [:]) {
        Task { await perform(action, id: id, mode: mode) }
    }

    private func perform(_ action: String, id: String = "", mode: [String: Any] = [:]) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        failure = nil
        do {
            let result = try await remote.display(action, id: id, mode: mode)
            if action == "status" { status = result } else { dismiss() }
        } catch { failure = error.localizedDescription }
    }
}
