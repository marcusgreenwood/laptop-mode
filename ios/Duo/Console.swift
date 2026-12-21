import SwiftUI

struct Console: View {
    @ObservedObject var remote: Remote
    let changeMac: () -> Void
    @Environment(\.displayScale) private var displayScale
    @AppStorage("sideSwipeKeyboard") private var sideKeyboard = true
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage(ScreenBorder.key) private var borderPixels = ScreenBorder.initial
    @AppStorage("threeFingerPan") private var threeFingerPan = false
    @State private var speaking = false
    @State private var customRow = false
    @AppStorage("shortcutKeys") private var shortcuts = "S F T W"
    private var chords: [String] {
        shortcuts.uppercased().split(separator:" ").map(String.init).filter {
            $0.range(of:"^[+]?[A-Z]$",options:.regularExpression) != nil
        }.prefix(12).reduce(into:[]) { if !$0.contains($1) { $0.append($1) } }
    }
    @AppStorage("speed") private var speed = 1.0
    @AppStorage("pointerSize") private var pointerSize = 2.0
    @Environment(\.colorScheme) private var systemScheme
    private var deck = LaptopBackground()
    @StateObject private var idle = IdleClock()
    @AppStorage("saverSeconds") private var saver = 120
    @AppStorage("offSeconds") private var off = 600
    private var schedule: IdleSchedule? {
        remote.ready && phase == .active && !remote.showSettings && !remote.showDeskDive && !speaking ? IdleSchedule(saver: saver, off: off) : nil
    }
    @State private var keyboardTop: CGFloat?
    @State private var inputContext = 0
    @Environment(\.scenePhase) private var phase
    @State private var keyboardVisible = false
    @AppStorage(DockVisibility.key) private var dockVisibility = DockVisibility.initial
    @State private var opening = true
    @State private var slowStart = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
        @State private var previewUnfolded = false
        @State private var previewKeyboard = ProcessInfo.processInfo.arguments.contains("-previewKeyboard")
    #endif
    @State private var lockedScene: UIWindowScene?
    @Binding var clockwise: Bool

    private func activeFold(in geo: GeometryProxy) -> CGRect? {
        #if DEBUG && targetEnvironment(simulator)
            let testLock = ProcessInfo.processInfo.arguments.contains("-previewFoldLock")
            if testLock && previewUnfolded { return nil }
            if ProcessInfo.processInfo.arguments.contains("-previewVerticalFold") || (testLock && geo.size.width < geo.size.height) {
                return CGRect(x: geo.size.width / 2 - 6, y: 0, width: 12, height: geo.size.height)
            }
            if testLock || ProcessInfo.processInfo.arguments.contains("-previewFold") {
                return CGRect(x: 0, y: geo.size.height / 2 - 6, width: geo.size.width, height: 12)
            }
        #endif
        #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                return geo.reservedRegions(kind: .division).first { $0.isActive }?.frame
            }
        #endif
        return nil
    }

    var body: some View {
        GeometryReader { outer in
            GeometryReader { geo in
                let layout = FoldLayout(size: geo.size, division: activeFold(in: geo), clockwise: clockwise)
                let fold = layout.hinge
                let laptop = fold != nil
                let rotated = layout.degrees != 0
                let safe = outer.safeAreaInsets
                let bottom = rotated ? (clockwise ? safe.leading : safe.trailing) : safe.bottom
                let width = layout.size.width
                let height = layout.size.height
                // The system keyboard cannot rotate independently of the window.
                let sideBySide = laptop && (sideKeyboard || rotated)
                let typing = !sideBySide && (laptop || keyboardVisible)
                let available = typing ? min(height, keyboardTop ?? (height - safe.bottom)) : height
                let dockEnabled = dockVisibility.showsDock(laptop: laptop) && !remote.showDeskDive && remote.ready &&
                    remote.inputAllowed && remote.ticket != nil
                let dockVisible = dockEnabled && !laptop
                let dockSpace: CGFloat = dockVisible ? 68 + (typing ? 0 : bottom) : 0
                let lower = layout.lowerDeck(available: available, dock: dockEnabled, sideBySide: sideBySide)
                let compact = lower.compact
                let toolbarHeight = lower.toolbar
                let desktopHeight = fold?.minY ?? max(1, available - dockSpace)

                let inset = CGFloat(borderPixels) / displayScale
                // Clear the upper corners without moving the hinge or controls.
                let topClearance: CGFloat = laptop ? 40 / displayScale : 0
                let desktop = CGSize(
                    width: max(1, width - 2 * inset),
                    height: max(1, desktopHeight - 2 * inset - topClearance))

                VStack(spacing: 0) {
                    Viewer(remote: remote)
                        .overlay {
                            if remote.native != nil, remote.ready {
                                Pad(remote: remote, speed: speed, desktop: true)
                            }
                        }
                        .overlay(alignment: .top) {
                            if remote.native != nil, remote.ready, !remote.inputAllowed {
                                Button { remote.showSettings = true } label: {
                                    Label("View only · Check Mac Accessibility", systemImage: "lock")
                                        .font(.caption.weight(.medium)).padding(9)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }.padding(.top, 6)
                            }
                        }
                        .frame(width: desktop.width, height: desktop.height)
                        .overlay {
                            if remote.ready,remote.ticket != nil,remote.inputAllowed {
                                WorkspaceOverlay(remote:remote,space:remote.workspace,keyboard:$keyboardVisible,pointer:$pointerSize,speed:speed)
                            }
                        }
                        .overlay(alignment:.bottom) { VoiceOverlay(voice:remote.voiceLink) }
                        .clipped()
                        .padding(inset)
                        .padding(.top, topClearance)
                        .background(.black)
                        .overlay {
                            if let error = remote.error {
                                ContentUnavailableView {
                                    Label("Connection failed", systemImage: "wifi.exclamationmark")
                                } description: {
                                    Text(error)
                                } actions: {
                                    Button(remote.pair == nil ? "Pair Mac" : "Try again") {
                                            if remote.pair == nil { changeMac() } else { remote.restartStream() }
                                        }
                                        .buttonStyle(.borderedProminent)
                                }.foregroundStyle(.white).background(.black)
                            }
                        }
                        .overlay(alignment:.top) {
                            if let message = remote.banner {
                                Button { remote.banner = nil } label: {
                                    Label(message,systemImage:"bell.fill")
                                        .font(.callout).lineLimit(3).padding(12)
                                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:15))
                                }
                                .buttonStyle(.plain).padding().task(id:message) {
                                    do { try await Task.sleep(for:.seconds(5)) } catch { return }
                                    if remote.banner == message { remote.banner = nil }
                                }
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if !laptop && !typing && !dockVisible {
                                HStack(spacing: 10) {
                                    if remote.ticket != nil {floatingButton("slider.horizontal.3", "Workspace") {remote.workspace.panel = true}}
                                    floatingButton("gearshape", "Computer settings", action: openSettings)
                                    floatingButton("keyboard", "Show keyboard") { setKeyboard(true) }
                                        .disabled(!remote.ready)
                                }.padding([.bottom, .trailing], 38)
                            }
                        }
                    if dockVisible {
                        MacDock(catalog: remote.dock, space: remote.workspace, remote: remote,
                                laptop: false, height: 60, settings: openSettings,
                                keyboardVisible: keyboardVisible, keyboard: { setKeyboard(!keyboardVisible) })
                            .frame(maxWidth: 980)
                            .padding(.horizontal, max(8, max(safe.leading, safe.trailing)))
                            .frame(width: width, height: dockSpace, alignment: .top)
                    }
                    if let fold {
                        Color.black.frame(height: fold.height)
                        if lower.dock > 0 {
                            MacDock(catalog: remote.dock, space: remote.workspace, remote: remote,
                                    laptop: true, height: lower.dock - 4, settings: openSettings, keyboardVisible: true, keyboard: {})
                                .offset(y: -10 / displayScale)
                                .padding(.horizontal, max(8, rotated ? max(safe.top, safe.bottom) : max(safe.leading, safe.trailing)))
                                .padding(.bottom, 4)
                                .frame(width: width, height: lower.dock)
                                .background(deck.fill)
                        }
                        let remaining = lower.controls
                        if sideBySide {
                            let leading = rotated ? (clockwise ? safe.top : safe.bottom) : 0
                            let trailing = rotated ? (clockwise ? safe.bottom : safe.top) : 0
                            let deckWidth = max(1, width - leading - trailing)
                            let gap: CGFloat = deckWidth < 500 ? 14 : 22
                            let layout = LaptopKeys.Layout(height: remaining - bottom)
                            HStack(alignment: .bottom, spacing: gap) {
                                LaptopKeys(remote: remote, context: inputContext, layout: layout, keyScheme: systemScheme)
                                    .frame(width: (deckWidth - gap) * (deckWidth < 500 ? 0.73 : 0.70))
                                    .offset(x: 10 / displayScale)
                                VStack(spacing: layout.spacing) {
                                    trackpadControls(layout)
                                        .frame(maxHeight: .infinity, alignment: .top)
                                    trackpad
                                        .frame(height: layout.typingHeight)
                                }
                                .padding(.trailing, 8)
                                .padding(.vertical, layout.padding)
                                .offset(x: -10 / displayScale)
                            }
                            .padding(.leading, leading)
                            .padding(.trailing, trailing)
                            .padding(.bottom, bottom)
                            .frame(height: remaining)
                            .background(deck.fill)
                            .environment(\.colorScheme, deck.controls(systemScheme))
                        } else {
                            HStack(spacing: 8) {
                                settingsButton()
                                if compact {
                                    DeskDiveButton(remote: remote).frame(width: 40)
                                }
                                trackpad
                                if compact {
                                    macMenu(compact: true).frame(width: 44)
                                } else {
                                    Color.clear.frame(width: 44)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .frame(height: remaining)
                            .background(deck.fill)
                            .environment(\.colorScheme, deck.controls(systemScheme))
                        }
                    }
                    if !laptop && typing, let keyboardTop {
                        UnevenRoundedRectangle(bottomLeadingRadius: 48, bottomTrailingRadius: 48)
                            .fill(Color(uiColor: .systemGray4))
                            .frame(height: max(0, height - keyboardTop))
                            .overlay(alignment: .top) {
                                Color.black.opacity(systemScheme == .dark ? 0.53 : 0.09)
                                    .frame(height: SystemKeyboard.shortcutHeight)
                            }
                            .allowsHitTesting(false)
                    }
                    if laptop && typing && !compact {
                        laptopShortcuts
                            .padding(.horizontal, max(5, min(safe.leading, safe.trailing)))
                            .frame(height: toolbarHeight)
                            .background(deck.fill)
                            .environment(\.colorScheme, deck.controls(systemScheme))
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .overlay {
                    if opening {
                        Color.black
                            .overlay {
                                OpeningLaptop().offset(y: (desktopHeight - height) / 2)
                            }
                            .transition(.opacity)
                    }
                }
                .background {
                    SystemKeyboard(remote: remote,
                        active: typing && !remote.workspace.panel && !remote.workspace.agent && idle.mode == .desktop && remote.ready && !remote.showSettings && !remote.showDeskDive && phase == .active,
                        context: inputContext,
                        accessory: laptop ? nil : AnyView(keyboardShortcuts)
                    ) { top in
                        if keyboardTop != top { keyboardTop = top }
                    }
                    .frame(width: 1, height: 1).clipped().allowsHitTesting(false)
                }
                .rotationEffect(.degrees(layout.degrees))
                .frame(width: geo.size.width, height: geo.size.height)
                .overlay {
                    if !opening && !remote.ready && remote.error == nil && phase == .active {
                        ReconnectFlow(clockwise: clockwise, changeMac: changeMac)
                    }
                }
                .task(id: laptop && phase == .active) {
                    guard laptop else { unlockOrientation(); return }
                    guard phase == .active, lockedScene == nil else { return }
                    // The video surface can attach a frame after the fold is reported.
                    while remote.window?.windowScene == nil {
                        do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                    }
                    guard !Task.isCancelled, let scene = remote.window?.windowScene else { return }
                    while scene.effectiveGeometry.interfaceOrientation == .unknown {
                        do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                    }
                    let current = scene.effectiveGeometry.interfaceOrientation
                    let target: UIInterfaceOrientationMask
                    if rotated {
                        target = current.isLandscape ? .portrait : (clockwise ? .landscapeRight : .landscapeLeft)
                    } else {
                        target = UIInterfaceOrientationMask(rawValue: 1 << current.rawValue)
                    }
                    lockedScene = scene
                    LaptopSceneDelegate.setLock(target, in: scene)
                }
                .accessibilityHidden(remote.showDeskDive)
                .overlay {
                    if remote.showDeskDive {
                        DeskDiveSheet(remote: remote, size: geo.size, safe: safe)
                    }
                }
                .sheet(isPresented: $remote.showSettings) {
                    ComputerSettings(remote: remote, changeMac: changeMac)
                        .statusBarHidden()
                }
                .onChange(of: laptop ? layout.degrees : nil) { _, _ in
                    resetInput()
                    keyboardVisible = false
                    remote.send("release")
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            if (!remote.ready && opening && slowStart) || remote.error != nil {
                Button("Change Mac", systemImage: "chevron.left", action: changeMac)
                    .buttonStyle(.bordered).background(.regularMaterial, in: Capsule()).padding()
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { LaptopCommands.shared.remote = remote }
        .onDisappear {
            if LaptopCommands.shared.remote === remote { LaptopCommands.shared.remote = nil }
        }
        .overlay(alignment: .top) { ActionBanner().allowsHitTesting(false) }
        .onChange(of: remote.ready || remote.error != nil, initial: true) { _, finished in
            if finished && opening { reveal() }
        }
        .task(id: opening) {
            guard opening else { return }
            do {
                try await Task.sleep(for: .seconds(1.5))
                withAnimation(.easeIn(duration: 0.2)) { slowStart = true }
                // Keep connection errors and recovery controls accessible.
                try await Task.sleep(for: .seconds(5))
                reveal()
            } catch { return }
        }
        .ignoresSafeArea(.keyboard)
        .background(ActivityMonitor(clock: idle).allowsHitTesting(false))
        .overlay {
            if idle.mode != .desktop {
                IdleScreen(mode: idle.mode) { idle.wake() }
            }
        }
        .onChange(of: schedule, initial: true) { _, value in idle.configure(value) }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            let orientation = UIDevice.current.orientation
            if lockedScene == nil && orientation.isLandscape { clockwise = orientation == .landscapeLeft }
        }
        .onReceive(remote.inputActivity) { idle.activity() }
        .onChange(of: idle.mode) { _, mode in
            if mode != .desktop {
                resetInput()
                remote.send("release")
            }
        }
        .onChange(of: keepAwake && idle.mode != .black && remote.ready && phase == .active, initial: true) { _, watching in
            UIApplication.shared.isIdleTimerDisabled = watching
        }
        .onChange(of: remote.ready ? pointerSize : nil, initial: true) { _, _ in
            guard remote.ready else { return }
            remote.native?.view.pointerScale = pointerSize
        }
        .onChange(of: remote.ready) { _, ready in
            if !ready {
                resetInput()
            }
            #if DEBUG
                if ready && previewKeyboard {
                    previewKeyboard = false
                    // Give the initial video frame and portrait fit time to render.
                    Task {
                        try? await Task.sleep(for: .milliseconds(650))
                        setKeyboard(true)
                    }
                }
            #endif
        }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-previewFoldLock") else { return }
            do {
                try await Task.sleep(for: .seconds(3))
                guard let scene = remote.window?.windowScene else { return }
                let first = scene.effectiveGeometry.interfaceOrientation
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
                try await Task.sleep(for: .seconds(2))
                let held = scene.effectiveGeometry.interfaceOrientation
                previewUnfolded = true
                try await Task.sleep(for: .seconds(1))
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
                try await Task.sleep(for: .seconds(2))
                let last = scene.effectiveGeometry.interfaceOrientation
                let passed = first.isLandscape && first == held && last.isPortrait && lockedScene == nil
                try "\(passed) \(first.rawValue) \(held.rawValue) \(last.rawValue)".write(
                    to: URL.documentsDirectory.appending(path: "rotation-test.txt"), atomically: true, encoding: .utf8)
            } catch { return }
        }
        #endif
        .onReceive(remote.pointerContact) { resetInput() }
        .onReceive(remote.voiceLink.$active) { speaking = $0 }
        .onChange(of: remote.showDeskDive) { _, shown in
            if shown { remote.voiceLink.stop(); resetInput(); remote.send("release") }
        }
        .onChange(of: remote.showSettings) { _, shown in if shown { remote.voiceLink.stop(); resetInput() } }
        .onChange(of: phase) { _, phase in
            if phase == .background || (phase == .inactive && remote.voiceLink.live) { remote.voiceLink.stop() }
            if phase != .active { resetInput() }
        }
        .onDisappear {
            remote.voiceLink.stop()
            unlockOrientation()
            idle.configure(nil)
            UIApplication.shared.isIdleTimerDisabled = false
            resetInput()
        }
    }

    @ViewBuilder
    private func deckLabel(_ blueHeight: CGFloat?, content: () -> some View) -> some View {
        if let blueHeight {
            content()
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: blueHeight)
                .foregroundStyle(.white)
                .background(Color.blue, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        } else {
            content()
        }
    }

    private func unlockOrientation() {
        guard let scene = lockedScene else { return }
        lockedScene = nil
        LaptopSceneDelegate.setLock(nil, in: scene)
    }

    private func openSettings() {
        remote.send("release")
        remote.showSettings = true
    }

    private func settingsButton(blueHeight: CGFloat? = nil) -> some View {
        Button(action: openSettings) {
            deckLabel(blueHeight) {
                SettingsBattery(compact: blueHeight == nil)
                    .frame(width: blueHeight == nil ? 44 : nil, height: blueHeight ?? 44)
            }
        }
        .accessibilityLabel("Computer settings")
    }

    private var trackpad: some View {
        Pad(remote: remote, speed: speed)
            .background { TrackpadFinish().environment(\.colorScheme, systemScheme) }
    }

    private func reveal() {
        withAnimation(.easeOut(duration: reduceMotion ? 0.14 : 0.38)) { opening = false }
    }

    private func resetInput() {
        inputContext += 1
    }

    private func setKeyboard(_ visible: Bool) {
        remote.send("release")
        if !visible { resetInput() }
        guard visible != keyboardVisible else { return }
        keyboardVisible = visible
    }

    private func floatingButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.7)))
                .shadow(radius: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func special(_ code: String) {
        inputContext += 1
        remote.send("key", code)
    }

    private func modifier(_ symbol: String, _ name: String, _ code: String) -> some View {
        let selected = remote.modifiers.contains(code)
        return Button {
            inputContext += 1
            if selected { remote.modifiers.removeAll { $0 == code } }
            else { remote.modifiers.append(code) }
        } label: {
            Text(symbol).font(.system(size: 19))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var shortcutRow: some View {
        HStack {
            Button("Back", systemImage: "chevron.left") { customRow = false }
                .frame(minHeight: 36)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(chords, id: \.self) { chord in
                        Button((chord.hasPrefix("+") ? "⇧⌘" : "⌘") + String(chord.suffix(1))) {
                            remote.sendCommand("Key" + chord.suffix(1), shift: chord.hasPrefix("+"))
                        }
                        .frame(minWidth: 50, minHeight: 34)
                        .background(shortcutFill, in: Capsule())
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var laptopShortcuts: some View {
        if customRow && !chords.isEmpty { shortcutRow } else { regularLaptopShortcuts }
    }

    private var regularLaptopShortcuts: some View {
        HStack(spacing: 3) {
            Button("esc") { special("Escape") }.frame(maxWidth: .infinity)
            DeskDiveButton(remote: remote).frame(maxWidth: .infinity)
            Button { special("Tab") } label: {
                Image(systemName: "arrow.right.to.line").frame(maxWidth: .infinity)
            }.accessibilityLabel("Tab")
            modifier("⇧", "Shift modifier", "ShiftLeft")
            modifier("⌃", "Control", "ControlLeft")
            modifier("⌥", "Option", "AltLeft")
            modifier("⌘", "Command", "MetaLeft")
            macMenu(compact: false)
        }
        .font(.system(size: 15, weight: .medium))
        .buttonStyle(.plain)
    }

    @ViewBuilder private var keyboardShortcuts: some View {
        if customRow && !chords.isEmpty { shortcutRow.padding(.horizontal, 10) }
        else { regularKeyboardShortcuts }
    }

    private var regularKeyboardShortcuts: some View {
        GeometryReader { geo in
            #if DEBUG && targetEnvironment(simulator)
            let maximum: CGFloat = ProcessInfo.processInfo.arguments.contains("-compactBar") ? 375 : 810
            #else
            let maximum: CGFloat = 810
            #endif
            let width = min(maximum, geo.size.width - geo.safeAreaInsets.leading - geo.safeAreaInsets.trailing)
            let roomy = width >= 610
            let gap: CGFloat = roomy ? 10 : 5
            let inset: CGFloat = roomy ? 16 : 9
            let unit = max(1, (width - 2 * inset - gap * 4 - 2) / (roomy ? 10.6 : 9.4))
            HStack(spacing: gap) {
                Button { setKeyboard(false) } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: unit * 1.1, height: 36)
                        .foregroundStyle(.white)
                        .background(Color.blue, in: Capsule())
                }.accessibilityLabel("Hide keyboard")
                Button { remote.tapWaveform() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform").font(.system(size: 17, weight: .semibold))
                        if roomy { Text("Actions") }
                    }
                    .foregroundStyle(systemScheme == .dark ? Color(white: 0.98) : .indigo)
                    .frame(width: unit * (roomy ? 1.9 : 1), height: 36)
                    .background(shortcutFill, in: Capsule())
                }.accessibilityLabel("Speak and run an action")
                shortcutGroup {
                    Button { special("Escape") } label: {
                        Text("esc").frame(width: unit, height: 36).contentShape(Rectangle())
                    }.accessibilityLabel("Escape")
                    shortcutDivider
                    Button { special("Tab") } label: {
                        Image(systemName: "arrow.right.to.line").frame(width: unit, height: 36).contentShape(Rectangle())
                    }.accessibilityLabel("Tab")
                }
                shortcutGroup {
                    modifier("⇧", "Shift modifier", "ShiftLeft").frame(width: unit)
                    shortcutDivider
                    modifier("⌃", "Control", "ControlLeft").frame(width: unit)
                    shortcutDivider
                    modifier("⌥", "Option", "AltLeft").frame(width: unit)
                    shortcutDivider
                    modifier("⌘", "Command", "MetaLeft").frame(width: unit)
                }
                macMenu(compact: false, includeSettings: true)
                    .frame(width: unit * (roomy ? 1.6 : 1.3), height: 36)
                    .background(shortcutFill, in: Capsule())
            }
            .font(.system(size: roomy ? 15 : 14, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.75)
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var shortcutFill: Color {
        systemScheme == .dark ? Color(white: 0.34) : Color.white.opacity(0.86)
    }

    private var shortcutDivider: some View {
        Color.primary.opacity(0.14).frame(width: 0.5, height: 16).allowsHitTesting(false)
    }

    private func shortcutGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 0, content: content)
            .frame(height: 36)
            .background(shortcutFill)
            .clipShape(Capsule())
    }

    private func trackpadControls(_ layout: LaptopKeys.Layout) -> some View {
        VStack(spacing: layout.spacing) {
            let blueHeight = min(44, layout.bar * 1.15)
            HStack(spacing: 7) {
                settingsButton(blueHeight: blueHeight)
                macMenu(compact: true, blueHeight: blueHeight)
            }
            .buttonStyle(.plain)
            .tint(.white)
            let compact = layout.controlsHeight < 110
            let rowHeight = max(0, (layout.controlsHeight - blueHeight) / (compact ? 1 : 2) - layout.spacing)
            HStack(spacing: 5) {
                editButton(.copy, rowHeight)
                editButton(.paste, rowHeight)
                if compact {
                    editButton(.undo, rowHeight)
                    editButton(.redo, rowHeight)
                }
            }
            if !compact {
                HStack(spacing: 5) {
                    editButton(.undo, rowHeight)
                    editButton(.redo, rowHeight)
                }
            }
        }
        .frame(height: layout.controlsHeight, alignment: .top)
    }

    private func editButton(_ edit: MacEdit, _ height: CGFloat) -> some View {
        Button {
            inputContext += 1
            remote.edit(edit)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Image(systemName: edit.icon)
                    Text(edit.rawValue)
                }.fixedSize()
                Text(edit.rawValue).minimumScaleFactor(0.7)
            }
            .font(.system(size: min(14, height * 0.55), weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .foregroundStyle(Color.blue)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(edit.rawValue)
    }

    private func editCommand(_ name: String, _ code: String, shift: Bool = false) -> some View {
        Button(name) {
            inputContext += 1
            remote.sendCommand(code, shift: shift)
        }
    }

    private func macMenu(compact: Bool, blueHeight: CGFloat? = nil, includeSettings: Bool = false) -> some View {
        Menu {
            if remote.ticket != nil {Button("Workspace",systemImage:"slider.horizontal.3"){remote.workspace.panel = true}}
            Button("Actions",systemImage:"waveform") { remote.showDeskDive = true }
            if includeSettings {
                Button("Computer settings", systemImage: "gearshape", action: openSettings)
            }
            if compact {
                Button(sideKeyboard ? "Use iOS keyboard" : "Use side-by-side keyboard") {
                    remote.send("release")
                    sideKeyboard.toggle()
                }
                Button("Escape") { special("Escape") }
                Button("Tab") { special("Tab") }
                Menu("Modifiers") {
                    modifier("Shift", "Shift", "ShiftLeft")
                    modifier("Control", "Control", "ControlLeft")
                    modifier("Option", "Option", "AltLeft")
                    modifier("Command", "Command", "MetaLeft")
                }
            }
            Section("Windows") {
                ForEach(MacAction.allCases, id: \.rawValue) { action in
                    Button(action.rawValue) {
                        inputContext += 1
                        remote.performAction(action)
                    }
                }
            }
            if !chords.isEmpty {
                Menu("Shortcuts") {
                    if !compact {
                        Button("Show shortcut row") { customRow = true }
                    }
                    ForEach(chords,id:\.self) { chord in
                        Button((chord.hasPrefix("+") ? "⇧⌘" : "⌘") + String(chord.suffix(1))) {
                            remote.sendCommand("Key" + chord.suffix(1),shift:chord.hasPrefix("+"))
                        }
                    }
                }
            }
            Menu("Editing") {
                editCommand("Select all", "KeyA")
                ForEach(MacEdit.allCases, id: \.self) { edit in
                    Button(edit.rawValue) {
                        inputContext += 1
                        remote.edit(edit)
                    }
                }
                editCommand("Find", "KeyF")
            }
            Menu("Navigation") {
                ForEach(["ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown","Delete"], id: \.self) { code in
                    Button(code) { special(code) }
                }
            }
        } label: {
            if includeSettings {
                HStack(spacing: 3) {
                    Text("Mac")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }.frame(maxWidth: .infinity, minHeight: 36).contentShape(Rectangle())
            } else {
                deckLabel(blueHeight) { Text("Mac").frame(maxWidth: .infinity) }
            }
        }.accessibilityLabel("Mac shortcuts")
    }
}

private struct SettingsBattery: View {
    let compact: Bool
    @State private var level: Int?
    @State private var charging = false
    @State private var enabledHere = false

    private func update() {
        let phone = UIDevice.current
        level = phone.batteryLevel < 0 ? nil : Int((phone.batteryLevel * 100).rounded())
        charging = phone.batteryState == .charging || phone.batteryState == .full
    }

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Image(systemName: "gearshape").font(.system(size: compact ? 17 : 19, weight: .medium))
            if let level {
                HStack(spacing: 2) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(charging ? Color(red:0.04,green:0.52,blue:0.3) : level <= 20 ? Color.red : Color.primary)
                            .opacity(charging || level <= 20 ? 1 : 0.28)
                            .frame(width: 23 * CGFloat(level) / 100, height: 11)
                            .padding(.leading, 1.5)
                        Text("\(level)").font(.system(size: 10,weight: .bold,design: .rounded))
                            .monospacedDigit().frame(maxWidth: .infinity)
                    }
                    .frame(width: 26,height: 14)
                    Capsule().frame(width: 1.5,height: 5)
                    if charging { Image(systemName: "bolt.fill").font(.system(size: 9)) }
                }
                .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Computer settings")
        .accessibilityValue(level.map { "iPhone battery \($0) percent" + (charging ? ", plugged in" : "") } ?? "")
        .onAppear {
            let phone = UIDevice.current
            if !phone.isBatteryMonitoringEnabled {
                phone.isBatteryMonitoringEnabled = true
                enabledHere = true
            }
            update()
        }
        .onDisappear {
            if enabledHere { UIDevice.current.isBatteryMonitoringEnabled = false; enabledHere = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in update() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in update() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in update() }
    }
}
