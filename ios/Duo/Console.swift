import SwiftUI

struct Console: View {
    @ObservedObject var remote: Remote
    let changeMac: () -> Void
    @Environment(\.displayScale) private var displayScale
    @AppStorage("sideSwipeKeyboard") private var sideKeyboard = true
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("screenBorder") private var screenBorder = true
    @AppStorage("threeFingerPan") private var threeFingerPan = false
    @AppStorage("speed") private var speed = 1.0
    @AppStorage("pointerSize") private var pointerSize = 2.0
    @Environment(\.colorScheme) private var systemScheme
    private var deck = LaptopBackground()
    @StateObject private var idle = IdleClock()
    @AppStorage("saverSeconds") private var saver = 120
    @AppStorage("offSeconds") private var off = 600
    private var schedule: IdleSchedule? {
        remote.ready && phase == .active && !remote.showSettings ? IdleSchedule(saver: saver, off: off) : nil
    }
    @State private var keyboardTop: CGFloat?
    @State private var inputContext = 0
    @Environment(\.scenePhase) private var phase
    @State private var keyboardVisible = false
    #if DEBUG
        @State private var previewKeyboard = ProcessInfo.processInfo.arguments.contains("-previewKeyboard")
    #endif
    private func horizontalFold(in geo: GeometryProxy) -> CGRect? {
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-previewFold") {
                return CGRect(x: 0, y: geo.size.height / 2 - 6, width: geo.size.width, height: 12)
            }
        #endif
        #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                return geo.reservedRegions(kind: .division).first {
                    $0.isActive && $0.frame.width > $0.frame.height && $0.frame.minY > 0
                        && $0.frame.maxY < geo.size.height
                }?.frame
            }
        #endif
        return nil
    }

    var body: some View {
        GeometryReader { outer in
            let safe = outer.safeAreaInsets
            GeometryReader { geo in
                let fold = horizontalFold(in: geo)
                let laptop = fold != nil
                let width = geo.size.width
                let height = geo.size.height
                let sideBySide = laptop && sideKeyboard
                let typing = !sideBySide && (laptop || keyboardVisible)
                let available = typing ? min(height, keyboardTop ?? (height - safe.bottom)) : height
                let compact = sideBySide || (fold.map { available - $0.maxY < 150 } ?? false)
                let toolbarHeight: CGFloat = typing && !compact ? 44 : 0
                let desktopHeight = fold?.minY ?? max(1, available - toolbarHeight)

                let inset = screenBorder ? 12 / displayScale : 0
                // Clear the upper corners without moving the hinge or controls.
                let topClearance: CGFloat = laptop ? 40 / displayScale : 0
                let desktop = CGSize(
                    width: max(1, width - 2 * inset),
                    height: max(1, desktopHeight - 2 * inset - topClearance))

                VStack(spacing: 0) {
                    Viewer(remote: remote)
                        .frame(width: desktop.width, height: desktop.height)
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
                                    Button("Try again") { remote.restartStream() }
                                        .buttonStyle(.borderedProminent)
                                }.foregroundStyle(.white).background(.black)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if !laptop && !typing {
                                keyboardButton.padding([.bottom, .trailing], 38)
                            }
                        }
                    if let fold {
                        Color.black.frame(height: fold.height)
                        let remaining = max(0, available - fold.maxY - toolbarHeight)
                        if sideBySide {
                            let gap: CGFloat = width < 500 ? 14 : 22
                            let layout = LaptopKeys.Layout(height: remaining - safe.bottom)
                            HStack(alignment: .bottom, spacing: gap) {
                                LaptopKeys(remote: remote, context: inputContext, layout: layout, keyScheme: systemScheme)
                                    .frame(width: (width - gap) * (width < 500 ? 0.73 : 0.70))
                                    .offset(x: 10 / displayScale)
                                VStack(spacing: layout.spacing) {
                                    trackpadControls(layout)
                                    trackpad
                                        .padding(.top, 8)
                                        .frame(height: layout.typingHeight)
                                }
                                .padding(.trailing, 8)
                                .padding(.bottom, layout.padding)
                                .offset(x: -10 / displayScale)
                            }
                            .padding(.bottom, safe.bottom)
                            .frame(height: remaining)
                            .background(deck.fill)
                            .environment(\.colorScheme, deck.controls(systemScheme))
                        } else {
                            HStack(spacing: 8) {
                                settingsButton()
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
                    if typing && !compact {
                        shortcuts(laptop: laptop)
                            .padding(.horizontal, max(5, min(safe.leading, safe.trailing)))
                            .frame(height: toolbarHeight)
                            .background(laptop ? deck.fill : AnyShapeStyle(.regularMaterial))
                            .environment(\.colorScheme, laptop ? deck.controls(systemScheme) : systemScheme)
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .background {
                    SystemKeyboard(remote: remote,
                        active: typing && idle.mode == .desktop && remote.ready && !remote.showSettings && phase == .active,
                        context: inputContext
                    ) { top in
                        if keyboardTop != top { keyboardTop = top }
                    }
                    .frame(width: 1, height: 1).clipped().allowsHitTesting(false)
                }
                .sheet(isPresented: $remote.showSettings) {
                    ComputerSettings(remote: remote, desktop: desktop, changeMac: changeMac)
                        .statusBarHidden()
                }
                .onChange(of: laptop && remote.ready, initial: true) { _, useDeckGear in
                    remote.setToolbarSettingsVisible(!useDeckGear)
                }
                .onChange(of: laptop) { _, _ in
                    resetInput()
                    keyboardVisible = false
                    remote.send("release")
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            if !remote.ready || remote.error != nil {
                Button("Change Mac", systemImage: "chevron.left", action: changeMac)
                    .buttonStyle(.bordered).background(.regularMaterial, in: Capsule()).padding()
            }
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea(.keyboard)
        .background(ActivityMonitor(clock: idle).allowsHitTesting(false))
        .overlay {
            if idle.mode != .desktop {
                IdleScreen(mode: idle.mode) { idle.wake() }
            }
        }
        .onChange(of: schedule, initial: true) { _, value in idle.configure(value) }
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
        .onChange(of: remote.ready ? [speed, pointerSize, threeFingerPan ? 1 : 0] : nil, initial: true) { _, _ in
            guard remote.ready else { return }
            remote.web.callAsyncJavaScript(
                """
                const stage = document.getElementById('stage');
                stage.dataset.duoSpeed = speed;
                stage.dataset.duoThreePan = String(pan);
                stage.style.setProperty('--duo-pointer-size', size);
                """,
                arguments: ["speed": speed, "size": pointerSize, "pan": threeFingerPan], in: nil, in: .page
            ) { _ in }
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
        .onReceive(remote.pointerContact) { resetInput() }
        .onChange(of: remote.showSettings) { _, shown in if shown { resetInput() } }
        .onChange(of: phase) { _, phase in
            if phase != .active { resetInput() }
        }
        .onDisappear {
            idle.configure(nil)
            UIApplication.shared.isIdleTimerDisabled = false
            resetInput()
        }
    }

    @ViewBuilder
    private func deckLabel(_ blue: Bool, content: () -> some View) -> some View {
        if blue {
            content()
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(.white)
                .background(Color.blue, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        } else {
            content()
        }
    }

    private func settingsButton(blue: Bool = false) -> some View {
        Button {
            remote.send("release")
            remote.showSettings = true
        } label: {
            deckLabel(blue) {
                Image(systemName: "gearshape").font(.title2).frame(width: blue ? nil : 44, height: 44)
            }
        }
        .accessibilityLabel("Computer settings")
    }

    private var trackpad: some View {
        Pad(remote: remote, speed: speed)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.14)))
    }

    private func resetInput() {
        inputContext += 1
    }

    private func setKeyboard(_ visible: Bool) {
        remote.send("release")
        if !visible { resetInput() }
        guard visible != keyboardVisible else { return }
        // Capture the viewer geometry before SwiftUI resizes the web view.
        remote.web.evaluateJavaScript("window.duoKeyboardResize?.()") { _, _ in
            keyboardVisible = visible
        }
    }

    private var keyboardButton: some View {
        Button { setKeyboard(true) } label: {
            Image(systemName: "keyboard")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.7)))
                .shadow(radius: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show keyboard")
        .disabled(!remote.ready)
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

    private func shortcuts(laptop: Bool) -> some View {
        HStack(spacing: 3) {
            if !laptop {
                Button { setKeyboard(false) } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .frame(width: 44, height: 34)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(.white)
                }.accessibilityLabel("Hide keyboard")
            }
            Button("esc") { special("Escape") }.frame(maxWidth: .infinity)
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

    private func trackpadControls(_ layout: LaptopKeys.Layout) -> some View {
        VStack(spacing: layout.spacing) {
            HStack(spacing: 7) {
                settingsButton(blue: true)
                macMenu(compact: true, blue: true)
            }
            .buttonStyle(.plain)
            .tint(.white)
            let compact = layout.controlsHeight < 110
            let rowHeight = max(0, (layout.controlsHeight - 44) / (compact ? 1 : 2) - layout.spacing)
            Grid(horizontalSpacing: 7, verticalSpacing: layout.spacing) {
                GridRow {
                    editButton("Copy", "doc.on.doc", "KeyC", rowHeight)
                    editButton("Paste", "doc.on.clipboard", "KeyV", rowHeight)
                    if compact {
                        editButton("Undo", "arrow.uturn.backward", "KeyZ", rowHeight)
                        editButton("Redo", "arrow.uturn.forward", "KeyZ", rowHeight, shift: true)
                    }
                }
                if !compact {
                    GridRow {
                        editButton("Undo", "arrow.uturn.backward", "KeyZ", rowHeight)
                        editButton("Redo", "arrow.uturn.forward", "KeyZ", rowHeight, shift: true)
                    }
                }
            }
        }
        .frame(height: layout.controlsHeight, alignment: .top)
    }

    private func editButton(_ name: String, _ icon: String, _ code: String, _ height: CGFloat,
                            shift: Bool = false) -> some View {
        Button {
            inputContext += 1
            remote.sendCommand(code, shift: shift)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .foregroundStyle(Color.blue)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    private func editCommand(_ name: String, _ code: String, shift: Bool = false) -> some View {
        Button(name) {
            inputContext += 1
            remote.sendCommand(code, shift: shift)
        }
    }

    private func macMenu(compact: Bool, blue: Bool = false) -> some View {
        Menu {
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
            Menu("Editing") {
                editCommand("Select all", "KeyA")
                editCommand("Copy", "KeyC")
                editCommand("Paste", "KeyV")
                editCommand("Undo", "KeyZ")
                editCommand("Redo", "KeyZ", shift: true)
                editCommand("Find", "KeyF")
            }
            Menu("Navigation") {
                ForEach(["ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown","Delete"], id: \.self) { code in
                    Button(code) { special(code) }
                }
            }
        } label: {
            deckLabel(blue) { Text("Mac").frame(maxWidth: .infinity) }
        }.accessibilityLabel("Mac shortcuts")
    }
}
