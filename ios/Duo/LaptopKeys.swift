import SwiftUI

struct LetterFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// Keep the native touch samples, including the first turn before SwiftUI
// would normally recognise a drag. Only the letter rows use this surface.
private struct LetterSurface: UIViewRepresentable {
    let frames: [String: CGRect]
    let commit: (String, [CGPoint]) -> Void
    let cancelled: () -> Void

    final class Surface: UIView {
        var frames: [String: CGRect] = [:]
        var commit: ((String, [CGPoint]) -> Void)?
        var cancelled: (() -> Void)?
        private struct Stroke {
            let letter: String
            var path: [CGPoint]
            var moved = false
        }
        private var touches: [UITouch: Stroke] = [:]

        private func letter(at point: CGPoint) -> String? {
            frames.first { $0.value.insetBy(dx: -2.5, dy: -2.5).contains(point) }?.key
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            letter(at: point) != nil
        }

        override func touchesBegan(_ fingers: Set<UITouch>, with event: UIEvent?) {
            for finger in fingers {
                let point = finger.location(in: self)
                guard let key = letter(at: point) else { continue }
                touches[finger] = Stroke(letter: key, path: [point])
            }
            setNeedsDisplay()
        }

        override func touchesMoved(_ fingers: Set<UITouch>, with event: UIEvent?) {
            for finger in fingers {
                guard var stroke = touches.removeValue(forKey: finger) else { continue }
                for sample in event?.coalescedTouches(for: finger) ?? [finger] {
                    let p = sample.location(in: self)
                    let last = stroke.path.last!
                    if hypot(p.x-last.x, p.y-last.y) < 1.5 { continue }
                    let start = stroke.path[0]
                    if hypot(p.x-start.x, p.y-start.y) >= 10 { stroke.moved = true }
                    stroke.path.append(p)
                }
                touches[finger] = stroke
            }
            setNeedsDisplay()
        }

        override func touchesEnded(_ fingers: Set<UITouch>, with event: UIEvent?) {
            touchesMoved(fingers, with: event)
            for finger in fingers {
                guard let stroke = touches.removeValue(forKey: finger) else { continue }
                commit?(stroke.letter, stroke.moved ? stroke.path : [])
            }
            setNeedsDisplay()
        }

        override func touchesCancelled(_ fingers: Set<UITouch>, with event: UIEvent?) {
            for finger in fingers {
                if touches.removeValue(forKey: finger)?.moved == true { cancelled?() }
            }
            setNeedsDisplay()
        }

        override func draw(_ rect: CGRect) {
            for stroke in touches.values {
                if !stroke.moved, let frame = frames[stroke.letter] {
                    UIColor.label.withAlphaComponent(0.16).setFill()
                    UIBezierPath(roundedRect: frame, cornerRadius: 9).fill()
                    continue
                }
                // A tapered, translucent tail measured in points, not frames.
                var tip = stroke.path.last!
                var length: CGFloat = 0
                for point in stroke.path.reversed().dropFirst() {
                    length += hypot(tip.x-point.x, tip.y-point.y)
                    if length > 115 { break }
                    let strength = 1 - length / 115
                    let segment = UIBezierPath()
                    segment.move(to: tip)
                    segment.addLine(to: point)
                    segment.lineCapStyle = .round
                    segment.lineWidth = 2 + 8 * strength
                    UIColor.systemGray.withAlphaComponent(0.56 * strength).setStroke()
                    segment.stroke()
                    tip = point
                }
            }
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isMultipleTouchEnabled = true
        view.isOpaque = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.frames = frames
        view.commit = commit
        view.cancelled = cancelled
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
    @State private var feedbackID = 0
    @State private var missed = false
    @State private var flash = false
    @State private var corrections = SwipeCorrections()
    @State private var letterFrames: [String: CGRect] = [:]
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
                    }
                    .accessibilityLabel("Spotlight")
                }
                .buttonStyle(DeckButtonStyle(fill: Color(white: keyScheme == .dark ? 0.22 : 0.38), ink: .white))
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
            // Reserve suggestion space so the controls and letters never jump.
            VStack(spacing: 0) {
                Group {
                    if voice.active {
                        HStack {
                            Image(systemName: "waveform").foregroundStyle(.red)
                            Text(voice.phase == .requesting ? "Preparing…" :
                                    voice.phase == .finishing ? "Finishing…" :
                                    voice.text.isEmpty ? "Listening…" : voice.text)
                                .lineLimit(1).truncationMode(.head)
                        }
                    } else if missed {
                        Label("Swipe again", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                    } else {
                        suggestions
                    }
                }.frame(height: layout.bar)
            }
            .frame(minHeight: layout.bar, maxHeight: .infinity, alignment: .bottom)
            keys.frame(height: layout.typingHeight).environment(\.colorScheme, keyScheme)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(layout.padding)
        .coordinateSpace(name: "letters")
        .overlay {
            if !symbols && !UIAccessibility.isVoiceOverRunning {
                LetterSurface(frames: letterFrames, commit: enter, cancelled: {
                    if phase == .active && remote.ready { wordFeedback(miss: true) }
                })
                    .id(context)
                    .accessibilityHidden(true)
            }
        }
        .onPreferenceChange(LetterFrames.self) { letterFrames = $0 }
        .task(id: feedbackID) {
            guard feedbackID != 0 else { return }
            try? await Task.sleep(for: .milliseconds(missed ? 850 : 300))
            guard !Task.isCancelled else { return }
            missed = false
            withAnimation(.easeOut(duration: 0.12)) { flash = false }
        }
        .onChange(of: context) { _, _ in
            missed = false
            flash = false
            swipe = SwipeEntry()
            // Permission prompts briefly make the app inactive.
            if remote.showDeskDive || voice.phase != .requesting { voice.cancel() }
        }
        .onChange(of: phase) { _, next in
            if next == .background {
                swipe = SwipeEntry()
                corrections = SwipeCorrections()
            }
            if next == .background || (next == .inactive && voice.phase != .requesting) { voice.cancel() }
        }
        .onChange(of: remote.ready) { _, ready in
            if !ready {
                swipe = SwipeEntry()
                voice.cancel()
            }
        }
        .onChange(of: remote.showSettings) { _, shown in if shown { voice.cancel() } }
        .onDisappear {
            swipe = SwipeEntry()
            voice.cancel()
        }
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
        }
        .accessibilityLabel(action.rawValue)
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
            ForEach(swipe.displayedChoices, id: \.self) { word in
                Button {
                    guard word != swipe.current else { return }
                    corrections.record(word, replacing: swipe.current, after: swipe.previous)
                    apply(swipe.choose(word))
                    wordFeedback()
                } label: {
                    Text(word).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(word == swipe.current ? (flash ? Color.blue.opacity(0.32) : Color.primary.opacity(0.085)) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
            }
        }
        .foregroundStyle(Color.primary)
        .font(.system(size: 16))
        .overlay {
            if swipe.displayedChoices.count == 3 {
                HStack(spacing: 0) {
                    Spacer()
                    Divider()
                    Spacer()
                    Divider()
                    Spacer()
                }.padding(.vertical, 6).allowsHitTesting(false)
            }
        }
    }

    private var keys: some View {
        VStack(spacing: 5) {
            if symbols {
                row(Array(more ? "[]{}#%^*+=" : "1234567890").map(String.init))
                row(Array(more ? "_\\|~<>`£€•" : "-/:;()$&@\"").map(String.init))
                row([more ? "123" : "#+=",".",",","?","!","'","⌫"])
            } else {
                row(Array(remote.letterRows[0]).map(String.init))
                GeometryReader { geo in
                    row(Array(remote.letterRows[1]).map(String.init))
                        .padding(.horizontal, (geo.size.width + 5) / 20)
                }
                row(["⇧"] + Array(remote.letterRows[2]).map(String.init) + ["⌫"])
            }
            row([symbols ? "ABC" : "123", "desk", "space", "mic", "return"])
        }
    }

    private func width(_ key: String) -> CGFloat {
        switch key {
        case "⇧", "⌫", "#+=", "123", "ABC": 1.5
        case "mic", "desk": 1.2
        case "space": 4.1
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
                                Image(systemName: voice.active ? "stop.fill" : "mic")
                                    .font(.system(size: 19))
                                    .foregroundStyle(voice.active ? Color.white : keycaps.keyText)
                            } else if key == "desk" {
                                ActionsIcon()
                            } else if key == "space" {
                                Color.clear
                            } else if key == "return" {
                                Image(systemName: "return")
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
                        .foregroundStyle(keycaps.keyText)
                        .background(key == "mic" && voice.active ? Color.red : selected ? Color(uiColor: .systemGray3) : keycaps.keyFill,
                                    in: RoundedRectangle(cornerRadius: min(11, pitch * 0.32), style: .continuous))
                        .contentShape(Rectangle().inset(by: -2.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(["⌫":"Delete","⇧":"Shift","desk":"Speak and run an action","mic": voice.active ? "Stop dictation" : "Dictate to Mac"][key] ?? key)
                    .buttonRepeatBehavior(key == "⌫" ? .enabled : .disabled)
                    if key.count == 1 && key.first?.isLetter == true {
                        button.background {
                            GeometryReader { bounds in
                                Color.clear.preference(key: LetterFrames.self,
                                    value: [key: bounds.frame(in: .named("letters"))])
                            }
                        }
                    } else {
                        button
                    }
                }
            }
        }
    }

    private func wordFeedback(miss: Bool = false) {
        missed = miss
        flash = !miss
        feedbackID += 1
        if miss {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func enter(_ letter: String, path: [CGPoint]) {
        guard remote.ready, !symbols else { return }
        guard !path.isEmpty, remote.modifiers.allSatisfy({ $0 == "ShiftLeft" }) else {
            press(letter, modifier: nil)
            return
        }
        voice.cancel()
        let trace = SwipeMatcher.letterPath(path, keys: letterFrames)
        let words = SwipeMatcher.english.matches(trace, keys: letterFrames, previous: swipe.context,
                                                 sentence: swipe.sentence, corrections: corrections)
        guard !words.isEmpty else {
            if let frame = letterFrames[letter], path.allSatisfy({ frame.insetBy(dx: -4, dy: -4).contains($0) }) {
                press(letter, modifier: nil)
            } else {
                wordFeedback(miss: true)
            }
            return
        }
        let choices = shift ? words.map { $0.prefix(1).uppercased() + $0.dropFirst() } : words
        remote.modifiers.removeAll()
        apply(swipe.insert(choices))
        wordFeedback()
    }

    private func apply(_ edit: SwipeEntry.Edit) {
        guard remote.ready else { return }
        for _ in 0..<edit.delete { remote.send("key", "Backspace") }
        if !edit.text.isEmpty { remote.send("text", edit.text) }
    }

    private func press(_ key: String, modifier: String?) {
        missed = false
        if (key == "space" || key == "return") && swipe.hasTappedWord {
            wordFeedback()
        } else {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        if key == "desk" {
            voice.cancel()
            remote.tapWaveform()
            return
        }
        if key == "mic" {
            if voice.phase == .listening { voice.stop() }
            else if voice.active { voice.cancel() }
            else if remote.ready && phase == .active {
                swipe = SwipeEntry()
                remote.send("release")
                remote.voiceLink.stop()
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
