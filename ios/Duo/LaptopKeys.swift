import SwiftUI

struct LetterFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct SwipeTrail: View {
    let points: [CGPoint]
    var body: some View {
        Canvas { context, _ in
            guard points.count > 1 else { return }
            let tail = points.suffix(20)
            for (index, pair) in zip(tail, tail.dropFirst()).enumerated() {
                let weight = CGFloat(index + 1) / CGFloat(tail.count - 1)
                var segment = Path()
                segment.move(to: pair.0)
                segment.addLine(to: pair.1)
                context.stroke(segment, with: .color(.blue.opacity(0.25 + 0.55 * weight)),
                               style: StrokeStyle(lineWidth: 2 + weight * 6, lineCap: .round))
            }
            if let end = points.last {
                context.fill(
                    Path(ellipseIn: CGRect(x: end.x - 6, y: end.y - 6, width: 12, height: 12)),
                    with: .color(.white))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct LaptopKeys: View {
    @ObservedObject var remote: Remote
    let context: Int
    let layout: Layout
    let keyScheme: ColorScheme
    private var keycaps = LaptopBackground(.keys)

    struct Layout {
        let showWindows: Bool
        let bar: CGFloat
        let typingHeight: CGFloat
        let controlsHeight: CGFloat
        let padding: CGFloat = 6
        let spacing: CGFloat = 5

        init(height: CGFloat) {
            let inner = max(0, height - 2 * padding)
            showWindows = inner >= 295
            bar = min(44, inner * (showWindows ? 0.118 : 0.135))
            let rows: CGFloat = showWindows ? 3 : 2
            controlsHeight = rows * bar + (rows - 1) * spacing
            typingHeight = max(0, min(235, inner - controlsHeight - spacing))
        }
    }
    @StateObject private var voice = Dictation()
    @Environment(\.scenePhase) private var phase
    @State private var swipe = SwipeEntry()
    @State private var corrections = SwipeCorrections()
    @State private var letterFrames: [String: CGRect] = [:]
    @State private var swipePoints: [CGPoint] = []
    @GestureState private var swiping = false
    @State private var symbols = false
    @State private var more = false

    private var shift: Bool { remote.modifiers.contains("ShiftLeft") }

    var body: some View {
        VStack(spacing: layout.spacing) {
            if layout.showWindows {
                HStack(spacing: 4) {
                    windowKey(.overview, "rectangle.3.group")
                    windowKey(.windows, "macwindow.on.rectangle")
                    windowKey(.cycle, "square.on.square")
                    windowKey(.full, "arrow.up.left.and.arrow.down.right")
                    Button {
                        swipe = SwipeEntry()
                        voice.cancel()
                        remote.sendCommand("Space")
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }.accessibilityLabel("Spotlight")
                }
                .buttonStyle(DeckButtonStyle(fill: customFill, ink: keycaps.keyText))
                .frame(height: layout.bar)
            }
            HStack(spacing: 4) {
                Button("esc") { special("Escape") }.accessibilityLabel("Escape")
                Button("tab") { special("Tab") }.accessibilityLabel("Tab")
                modifier("⌃", "Control", "ControlLeft")
                modifier("⌥", "Option", "AltLeft")
                modifier("⌘", "Command", "MetaLeft")
            }
            .buttonStyle(DeckButtonStyle(fill: customFill, ink: keycaps.keyText))
            .frame(height: layout.bar)
            Group {
                if voice.active {
                    HStack {
                        Image(systemName: "waveform").foregroundStyle(.red)
                        Text(voice.phase == .requesting ? "Preparing…" :
                                voice.phase == .finishing ? "Finishing…" :
                                voice.text.isEmpty ? "Listening…" : voice.text)
                            .lineLimit(1).truncationMode(.head)
                    }
                } else {
                    suggestions
                }
            }.frame(height: layout.bar)
            keys.frame(height: layout.typingHeight).environment(\.colorScheme, keyScheme)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(layout.padding)
        .coordinateSpace(name: "letters")
        .overlay { if swiping { SwipeTrail(points: swipePoints) } }
        .onPreferenceChange(LetterFrames.self) { letterFrames = $0 }
        .onChange(of: swiping) { _, active in if !active { swipePoints = [] } }
        .onChange(of: context) { _, _ in
            swipe = SwipeEntry()
            swipePoints = []
            // Permission prompts briefly make the app inactive.
            if voice.phase != .requesting { voice.cancel() }
        }
        .onChange(of: phase) { _, next in
            if next == .background { corrections = SwipeCorrections() }
            if next == .background || (next == .inactive && voice.phase != .requesting) { voice.cancel() }
        }
        .onChange(of: remote.ready) { _, ready in if !ready { voice.cancel() } }
        .onChange(of: remote.showSettings) { _, shown in if shown { voice.cancel() } }
        .onDisappear { voice.cancel() }
        .onReceive(voice.output) { chunk in
            guard remote.ready, phase == .active, !remote.showSettings else { return }
            remote.send("text", chunk)
        }
        .alert("Dictation", isPresented: Binding(
            get: { voice.issue != nil }, set: { if !$0 { voice.issue = nil } }
        )) {
            Button("OK") { voice.issue = nil }
        } message: {
            Text(voice.issue ?? "")
        }
        .task { _ = await Task.detached(priority: .utility) { SwipeMatcher.english }.value }
    }

    private var customFill: Color? { keycaps.automatic ? nil : keycaps.color }

    private struct DeckButtonStyle: ButtonStyle {
        let fill: Color?
        let ink: Color
        var active = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 17, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(active ? Color.white : ink)
                .background(active ? Color.blue : fill?.opacity(configuration.isPressed ? 0.7 : 1) ?? Color.primary.opacity(configuration.isPressed ? 0.22 : 0.08),
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
    }

    private func windowKey(_ action: MacAction, _ icon: String) -> some View {
        Button {
            voice.cancel()
            swipe = SwipeEntry()
            remote.performAction(action)
        } label: {
            Image(systemName: icon)
        }.accessibilityLabel(action.rawValue)
    }

    private func modifier(_ symbol: String, _ name: String, _ code: String) -> some View {
        let active = remote.modifiers.contains(code)
        return Button(symbol) { press(symbol, modifier: code) }
            .buttonStyle(DeckButtonStyle(fill: customFill, ink: keycaps.keyText, active: active))
            .accessibilityLabel(name)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func special(_ code: String) {
        voice.cancel()
        swipe = SwipeEntry()
        remote.send("key", code)
    }

    private var suggestions: some View {
        HStack(spacing: 4) {
            if swipe.choices.isEmpty {
                ForEach(["Left", "Up", "Down", "Right"], id: \.self) { direction in
                    Button {
                        special("Arrow" + direction)
                    } label: {
                        Image(systemName: "arrow." + direction.lowercased())
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Arrow" + direction)
                    .buttonRepeatBehavior(.enabled)
                }
            } else {
                ForEach(swipe.displayedChoices, id: \.self) { word in
                    Button {
                        corrections.record(word, replacing: swipe.current, after: swipe.previous)
                        apply(swipe.choose(word))
                    } label: {
                        Text(word).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(word == swipe.current ? Color.blue.opacity(0.18) : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        .font(.system(size: 16, weight: .medium))
    }

    private var keys: some View {
        VStack(spacing: 5) {
            if symbols {
                row(Array(more ? "[]{}#%^*+=" : "1234567890").map(String.init))
                row(Array(more ? "_\\|~<>`£€•" : "-/:;()$&@\"").map(String.init))
                row([more ? "123" : "#+=",".",",","?","!","'","⌫"])
            } else {
                row(Array("qwertyuiop").map(String.init))
                GeometryReader { geo in
                    row(Array("asdfghjkl").map(String.init))
                        .padding(.horizontal, (geo.size.width + 5) / 20)
                }
                row(["⇧"] + Array("zxcvbnm").map(String.init) + ["⌫"])
            }
            row([symbols ? "ABC" : "123", "mic", "space", "return"])
        }
    }

    private func width(_ key: String) -> CGFloat {
        switch key {
        case "⇧", "⌫", "#+=", "123", "ABC": 1.5
        case "mic": 1.5
        case "space": 3.5
        case "return": 2
        default: 1
        }
    }

    private func row(_ keys: [String]) -> some View {
        GeometryReader { geo in
            let pitch = (geo.size.width + 5) / keys.reduce(CGFloat.zero) { $0 + width($1) }
            HStack(spacing: 5) {
                ForEach(keys, id: \.self) { key in
                    let modifier = key == "⇧" ? "ShiftLeft" : nil
                    let selected = modifier.map(remote.modifiers.contains) ?? false
                    let button = Button { press(key, modifier: modifier) } label: {
                        Group {
                            if key == "mic" {
                                Image(systemName: voice.active ? "stop.fill" : "mic.fill")
                                    .font(.system(size: 19))
                                    .foregroundStyle(voice.active ? Color.white : (keycaps.automatic ? Color.blue : keycaps.keyText))
                            } else if key == "⌫" {
                                Image(systemName: "delete.left")
                            } else if key == "⇧" {
                                Image(systemName: shift ? "shift.fill" : "shift")
                            } else {
                                Text(verbatim: shift && key.count == 1 ? key.uppercased() : key)
                            }
                        }
                        .font(.system(size: key.count > 1 ? 15 : 21))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: max(0, pitch * width(key) - 5), height: geo.size.height)
                        .foregroundStyle(selected || key == "return" ? Color.white : keycaps.keyText)
                        .background(key == "mic" && voice.active ? Color.red : selected || key == "return" ? Color.blue : keycaps.keyFill,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle().inset(by: -2.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(["⌫":"Delete","⇧":"Shift","mic": voice.active ? "Stop dictation" : "Dictate to Mac"][key] ?? key)
                    .buttonRepeatBehavior(key == "⌫" ? .enabled : .disabled)
                    if key.count == 1 && key.first?.isLetter == true {
                        button.background {
                            GeometryReader { bounds in
                                Color.clear.preference(key: LetterFrames.self,
                                    value: [key: bounds.frame(in: .named("letters"))])
                            }
                        }
                        .highPriorityGesture(swipeGesture)
                    } else {
                        button
                    }
                }
            }
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .named("letters"))
            .updating($swiping) { _, active, _ in active = true }
            .onChanged { value in
                if swipePoints.isEmpty { swipePoints = [value.startLocation] }
                let point = value.location
                if let last = swipePoints.last, hypot(last.x - point.x, last.y - point.y) > 2 {
                    swipePoints.append(point)
                }
            }
            .onEnded { value in
                let path = swipePoints + [value.location]
                swipePoints = []
                guard remote.ready, !symbols, path.count > 1,
                      remote.modifiers.allSatisfy({ $0 == "ShiftLeft" }) else { return }
                voice.cancel()
                let words = SwipeMatcher.english.matches(path, keys: letterFrames, previous: swipe.context,
                                                         corrections: corrections)
                guard !words.isEmpty else { return }
                let choices = shift ? words.map { $0.prefix(1).uppercased() + $0.dropFirst() } : words
                remote.modifiers.removeAll()
                apply(swipe.insert(choices))
                UISelectionFeedbackGenerator().selectionChanged()
            }
    }

    private func apply(_ edit: SwipeEntry.Edit) {
        guard remote.ready else { return }
        for _ in 0..<edit.delete { remote.send("key", "Backspace") }
        if !edit.text.isEmpty { remote.send("text", edit.text) }
    }

    private func press(_ key: String, modifier: String?) {
        UISelectionFeedbackGenerator().selectionChanged()
        if key == "mic" {
            if voice.phase == .listening { voice.stop() }
            else if voice.active { voice.cancel() }
            else if remote.ready && phase == .active {
                swipe = SwipeEntry()
                remote.send("release")
                voice.start()
            }
            return
        }
        if voice.active && key == "return" {
            let pending = voice.beforeEnter()
            if !pending.isEmpty { remote.send("text", pending) }
            remote.send("key", "Enter")
            return
        }
        voice.cancel()
        if key == "⌫", !swipe.current.isEmpty, remote.modifiers.isEmpty {
            apply(swipe.undo())
            return
        }
        if !["⇧", "123", "ABC", "#+="].contains(key) {
            if remote.modifiers.allSatisfy({ $0 == "ShiftLeft" }) && modifier == nil {
                if swipe.tap(key) {
                    let uppercase = shift
                    remote.modifiers.removeAll()
                    remote.send("text", " " + (uppercase ? key.uppercased() : key))
                    return
                }
            } else {
                swipe = SwipeEntry()
            }
        }
        if let modifier {
            if remote.modifiers.contains(modifier) { remote.modifiers.removeAll { $0 == modifier } }
            else { remote.modifiers.append(modifier) }
            return
        }
        switch key {
        case "123", "ABC", "#+=":
            symbols = key != "ABC"
            more = key == "#+="
            remote.modifiers.removeAll { $0 == "ShiftLeft" }
        case "⌫": remote.send("key", "Backspace")
        case "return", "space":
            remote.send("key", key == "space" ? "Space" : "Enter")
            symbols = false
        default:
            if let code = KeyboardEdit.shortcut(key) {
                remote.send("key", code)
            } else {
                remote.modifiers.removeAll()
                remote.send("text", key)
            }
        }
    }
}
