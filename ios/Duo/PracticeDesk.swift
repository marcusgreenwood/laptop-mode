import SwiftUI

/// A local input target for people who haven't paired a computer yet.
struct PracticeDesk: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var remote = Remote(practice: ())
    @State private var draft = ""
    @State private var offset = CGPoint(x: 0.75, y: 0.63)
    @State private var hint = "Slide to move • Tap to click"
    @State private var context = 0
    @State private var night = false

    var body: some View {
        GeometryReader { frame in
            let wide = frame.size.width > frame.size.height
            let height = min(310, frame.size.height * (wide ? 0.52 : 0.36))
            VStack(spacing: 6) {
                HStack {
                    Button("Done") { dismiss() }
                    Spacer()
                    Label("Offline demo", systemImage: "laptopcomputer").font(.headline)
                    Spacer()
                    Button("Reset") {
                        draft = ""
                        context += 1
                        offset = CGPoint(x: 0.75, y: 0.63)
                        hint = "Slide to move • Tap to click"
                        night = false
                    }
                }.padding(.horizontal, 14).frame(height: wide ? 28 : 44)
                desktop
                if wide {
                    HStack(spacing: 14) {
                        keyboard(height).frame(width: frame.size.width * 0.69)
                        pad
                    }.frame(height: height)
                } else {
                    pad.frame(height: min(150, frame.size.height * 0.16)).padding(.horizontal, 8)
                    keyboard(height)
                }
            }
            .onChange(of: frame.size, initial: true) { _, size in
                remote.practiceInput = { action, code, delta, mods in
                    switch action {
                    case "move":
                        offset.x = min(0.96, max(0.04, offset.x + delta.x / max(1, size.width)))
                        offset.y = min(0.94, max(0.06, offset.y + delta.y / max(1, size.height * 0.42)))
                    case "tap", "click":
                        night.toggle()
                        hint = "Clicked • Tap to change the sky"
                    case "wheel": hint = "Scrolling"
                    case "text": draft += code
                    case "key":
                        if mods.contains(where: { $0 != "ShiftLeft" }) {
                            hint = (mods + [code]).joined(separator: " + ")
                        } else if code == "Backspace" { draft = String(draft.dropLast()) }
                        else if code == "Enter" { draft += "\n" }
                        else if code == "Space" { draft += " " }
                        else if code.hasPrefix("Key") || code.hasPrefix("Digit") {
                            let letter = String(code.suffix(1))
                            draft += mods.contains("ShiftLeft") ? letter : letter.lowercased()
                        } else if let key = ".,;/'[]-=\u{60}\\\u{20}".first(where: { KeyboardEdit.shortcut(String($0)) == code }) {
                            draft.append(key)
                        } else { hint = code }
                    default: break
                    }
                    if draft.count > 1000 { draft = String(draft.suffix(1000)) }
                }
            }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-practiceSmoke") else { return }
                remote.send("text", "Weekend")
                remote.send("key", "Space")
                remote.send("text", "plans!")
                remote.send("key", "Backspace")
                precondition(draft == "Weekend plans")
                let original = offset
                remote.send("move", delta: CGPoint(x: -30, y: 25))
                precondition(offset.x < original.x && offset.y > original.y)
                remote.send("click")
                precondition(night)
                print("Offline input smoke passed")
            }
            #endif
            .onDisappear { remote.practiceInput = nil }
            .onReceive(remote.pointerContact) { context += 1 }
            .alert("Actions need a connected Mac", isPresented: $remote.showDeskDive) {
                Button("OK", role: .cancel) {}
            }
        }
        .background(Color(red: 0.05, green: 0.065, blue: 0.10).ignoresSafeArea())
        .tint(.mint).preferredColorScheme(.dark)
    }

    private func keyboard(_ height: CGFloat) -> some View {
        LaptopKeys(remote: remote, context: context, layout: .init(height: height), keyScheme: .dark)
            .frame(height: height)
    }

    private var pad: some View {
        Pad(remote: remote, speed: 1)
            .background { TrackpadFinish() }
            .overlay { Text(hint).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                .padding(8).background(.black.opacity(0.35), in: Capsule()).allowsHitTesting(false) }
    }

    private var desktop: some View {
        GeometryReader { bounds in
            ZStack {
                LinearGradient(colors: night ? [.indigo, .purple, .cyan] : [
                    Color(red: 0.14, green: 0.18, blue: 0.62), .purple,
                    Color(red: 1, green: 0.46, blue: 0.56), .orange
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { ctx, size in
                    for i in 0..<5 {
                        let y = size.height * (0.36 + 0.12 * Double(i))
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addCurve(to: CGPoint(x: size.width, y: y - size.height * 0.24),
                                   control1: CGPoint(x: size.width * 0.55, y: y + size.height * 0.74),
                                   control2: CGPoint(x: size.width * 0.66, y: y - size.height * 0.35))
                        p.addLine(to: CGPoint(x: size.width, y: size.height))
                        p.addLine(to: CGPoint(x: 0, y: size.height))
                        ctx.fill(p, with: .color(Color.indigo.opacity(0.32)))
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach([Color.red, .orange, .green], id: \.self) { Circle().fill($0).frame(width: 10, height: 10) }
                        Spacer()
                        Text("Scratchpad").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Divider()
                    Text(draft.isEmpty ? "Swipe a word…" : String(draft.suffix(60)))
                        .font(.system(.title2, design: .rounded, weight: .medium))
                        .lineLimit(3).truncationMode(.head).minimumScaleFactor(0.6)
                        .foregroundStyle(draft.isEmpty ? .secondary : .primary)
                    Spacer(minLength: 0)
                }
                .padding(16).frame(width: min(490, bounds.size.width * 0.79), height: min(220, bounds.size.height * 0.73))
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
                .shadow(color: .black.opacity(0.24), radius: 20, y: 14)
                Image(systemName: "cursorarrow").font(.system(size: 27, weight: .bold))
                    .shadow(radius: 3).position(x: offset.x * bounds.size.width, y: offset.y * bounds.size.height)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 8)
    }
}
