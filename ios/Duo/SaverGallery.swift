import SwiftUI

enum SaverStyle: String, CaseIterable {
    static let key = "screensaverStyle"
    case pipes = "Chrome Pipes"
    case trails = "Vector Trails"
    case terminal = "Green Screen"
    case floppy = "Disk Bounce"
    case tunnel = "Wire Tunnel"
    case copper = "Copper Bars"
    case toasters = "Flying Toasters"
    case sunset = "Neon Drive"
    case aurora = "Northern Lights"
    case warp = "Star Flight"
    case jellyfish = "Jellyfish"
    case ribbons = "Spirograph"
    case forest = "Fireflies"
    case clock = "Drifting Clock"
}

struct SaverGallery: View {
    @Binding var selection: SaverStyle
    var preview: () -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 12)], spacing: 14) {
            ForEach(SaverStyle.allCases, id: \.self) { style in
                let chosen = style == selection
                Button {
                    if chosen { preview() } else { selection = style }
                } label: {
                    VStack(spacing: 6) {
                        Color.black.aspectRatio(1.7, contentMode: .fit)
                            .overlay(alignment: .bottom) {
                                if style == .toasters {
                                    Image(.toasterThumbnail).resizable().scaledToFill()
                                } else {
                                    SaverFrame(style: style, date: .now, t: 4)
                                }
                            }
                            .clipShape(.rect(cornerRadius: 10))
                            .overlay(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.accentColor, lineWidth: chosen ? 3 : 0)
                            }
                            .overlay(alignment: .topTrailing) {
                                if chosen {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.indigo)
                                        .padding(5)
                                }
                            }
                        Text(style.rawValue).font(.caption.weight(chosen ? .bold : .medium))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.rawValue)
                .accessibilityHint(chosen ? "Preview full screen" : "Select screensaver")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }.padding(.vertical, 6)
    }
}

struct SaverAnimation: View {
    let style: SaverStyle
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var start = Date.now

    var body: some View {
        if style == .toasters {
            FlyingToasters()
        } else {
            TimelineView(.animation(minimumInterval: reduce ? 1 : 1.0 / 30)) { tick in
                SaverFrame(style: style, date: tick.date, t: reduce ? 4 : tick.date.timeIntervalSince(start))
            }
        }
    }
}

// Draw in units of the short edge so the same scene fits a thumbnail or either orientation.
struct SaverFrame: View {
    let style: SaverStyle
    let date: Date
    let t: Double

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 400
            guard scale > 0 else { return }
            context.scaleBy(x: scale, y: scale)
            let scene = ScenePainter(w: size.width / scale, h: size.height / scale, t: t)
            switch style {
            case .sunset: scene.sunset(&context)
            case .aurora: scene.woods(&context, northern: true)
            case .forest: scene.woods(&context, northern: false)
            case .warp: scene.stars(&context)
            case .jellyfish: scene.jellies(&context)
            case .ribbons: scene.loom(&context)
            case .clock: scene.clock(&context, date: date)
            case .pipes: scene.pipes(&context)
            case .trails: scene.trails(&context)
            case .terminal: scene.terminal(&context)
            case .floppy: scene.floppy(&context)
            case .tunnel: scene.tunnel(&context)
            case .copper: scene.copper(&context)
            case .toasters: break
            }
        }
    }
}

private struct ScenePainter {
    let w, h, t: Double
    func fraction(_ x: Double) -> Double { x - floor(x) }
    func seed(_ i: Int) -> Double { fraction(sin(Double(i) * 78.233) * 43758.5453) }
    func sky(_ c: inout GraphicsContext, _ colors: [Color]) {
        c.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: h)),
            with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    }
    func glow(_ c: inout GraphicsContext, _ p: CGPoint, _ r: Double, _ color: Color) {
        let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        c.fill(
            circle,
            with: .radialGradient(
                Gradient(colors: [color, color.opacity(0)]),
                center: p, startRadius: 0, endRadius: r))
    }

    func sunset(_ c: inout GraphicsContext) {
        sky(&c, [.black, .indigo, .pink, .purple])
        let horizon = h * 0.61
        let x = w / 2 + sin(t / 8) * 26
        let y = horizon - 85
        glow(&c, CGPoint(x: x, y: y), 210, .orange.opacity(0.65))
        var disk = Path(ellipseIn: CGRect(x: x - 91, y: y - 91, width: 182, height: 182))
        for i in 0..<8 {
            disk.addRect(CGRect(x: x - 92, y: y - 4 + Double(i) * 12, width: 184, height: Double(i + 1)))
        }
        var sun = c
        sun.clip(to: Path(ellipseIn: CGRect(x: x - 91, y: y - 91, width: 182, height: 182)))
        sun.fill(
            disk,
            with: .linearGradient(
                Gradient(colors: [.yellow, .orange, .pink]),
                startPoint: CGPoint(x: x, y: y - 90), endPoint: CGPoint(x: x, y: y + 90)),
            style: FillStyle(eoFill: true))
        for layer in 0...1 {
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: h))
            for i in 0...60 {
                let u = Double(i) / 60
                let ridge = 18 + 120 * abs(u - 0.5) + 23 * seed(i + layer * 81)
                hills.addLine(to: CGPoint(x: w * u, y: horizon - ridge + Double(layer) * 27))
            }
            hills.addLine(to: CGPoint(x: w, y: h))
            c.fill(hills, with: .color(layer == 0 ? Color(red: 0.20, green: 0.03, blue: 0.31) : .black))
        }
        var road = Path()
        for i in -14...14 {
            road.move(to: CGPoint(x: w / 2 + Double(i) * w / 56, y: horizon))
            road.addLine(to: CGPoint(x: w / 2 + Double(i) * w / 6, y: h))
        }
        for i in 0..<14 {
            let v = (Double(i) + fraction(t * 1.6)) / 14
            let line = horizon + v * v * (h - horizon)
            road.move(to: CGPoint(x: 0, y: line))
            road.addLine(to: CGPoint(x: w, y: line))
        }
        c.stroke(road, with: .color(.pink.opacity(0.85)), lineWidth: 1.35)
    }

    func woods(_ c: inout GraphicsContext, northern: Bool) {
        sky(&c, [.black, northern ? .indigo : Color(red: 0.02, green: 0.18, blue: 0.2), .black])
        if northern {
            for i in 0..<160 {
                glow(&c, CGPoint(x: w * seed(i), y: h * seed(i + 225)), 1.7, .white)
            }
            for layer in 0...1 {
                for i in 0..<44 {
                    let v = Double(i) / 44
                    var wave = Path()
                    for j in 0...64 {
                        let u = Double(j) / 64
                        let a = 0.13 * sin(6 * u + t * 0.27 + Double(layer) * 3 + v)
                        let b = 0.045 * cos(13 * u - t * 0.4 + v)
                        let y = h * (0.24 + Double(layer) * 0.16 + a + b + v * 0.24)
                        let point = CGPoint(x: u * w, y: y)
                        if j == 0 { wave.move(to: point) } else { wave.addLine(to: point) }
                    }
                    let color = layer == 0 ? Color.cyan : .mint
                    c.stroke(wave, with: .color(color.opacity(0.015 + v * v * 0.36)), lineWidth: h * 0.009)
                }
            }
        }
        for layer in 0..<3 {
            var trees = Path()
            for i in 0...Int(w / 12) + 1 {
                let x = Double(i) * 12
                let base = h * (0.72 + 0.15 * Double(layer))
                let height = (0.05 + 0.26 * seed(i + 100 * layer)) * h
                for k in 0...3 {
                    let top = base - height + Double(k) * height * 0.2
                    let r = 6 + Double(k) * 4
                    trees.move(to: CGPoint(x: x, y: top))
                    trees.addLine(to: CGPoint(x: x + r, y: top + height * 0.43))
                    trees.addLine(to: CGPoint(x: x - r, y: top + height * 0.43))
                    trees.closeSubpath()
                }
            }
            // Draw the ground separately to avoid winding cancellation with the trees.
            let shade = Color(
                red: 0.008, green: 0.10 - Double(layer) * 0.045, blue: 0.16 - Double(layer) * 0.07)
            c.fill(trees, with: .color(shade))
            c.fill(
                Path(CGRect(x: 0, y: h * (0.72 + 0.15 * Double(layer)), width: w, height: h)),
                with: .color(shade))
        }
        if !northern {
            for i in 0..<72 {
                let a = Double(i) * 9.7
                let p = CGPoint(
                    x: w * seed(i) + 26 * cos(t * 0.41 + a), y: h * seed(i + 91) + 35 * sin(t * 0.31 + a))
                let r = 1.2 + 2.6 * seed(i + 205)
                let light = Color.yellow.opacity(0.52 + 0.46 * sin(t * 1.4 + a))
                glow(&c, p, r * 7, light.opacity(0.5))
                glow(&c, p, r, light)
            }
        }
    }

    func stars(_ c: inout GraphicsContext) {
        let p = CGPoint(x: w * (0.5 + 0.13 * sin(t / 5)), y: h * (0.5 + 0.09 * cos(t / 4)))
        glow(&c, p, 250, .indigo.opacity(0.42))
        for i in 0..<480 {
            let depth = fraction(seed(i) + t * 0.17)
            let a = Double(i) * 2.39996
            let r = 3 + pow(depth, 3) * hypot(w, h) * 0.68
            let end = r * (1 + depth * 0.15)
            var streak = Path()
            streak.move(to: CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a)))
            streak.addLine(to: CGPoint(x: p.x + end * cos(a), y: p.y + end * sin(a)))
            let tint: Color = [.white, .mint, .cyan, .purple, .white][i % 5]
            c.stroke(streak, with: .color(tint.opacity(min(1, depth * 1.6))), lineWidth: 0.6 + depth * 2)
        }
    }

    func jellies(_ c: inout GraphicsContext) {
        sky(&c, [Color(red: 0.02, green: 0.2, blue: 0.32), .black])
        for i in 0..<85 {
            let p = CGPoint(x: w * seed(i), y: h * fraction(seed(i + 51) - t * 0.03))
            glow(&c, p, 1 + seed(i + 11) * 3, .cyan.opacity(0.6))
        }
        for i in 0..<7 {
            let phase = t * 2.1 + Double(i) * 5
            let r = 12 + Double(i) * 6
            let x = w * (0.12 + 0.76 * fraction(Double(i) * 0.618)) + 17 * sin(phase / 3)
            let drift = (t * 22 - 2 * sin(phase)) / (h + 6 * r)
            let y = fraction(0.14 + Double(i) * 0.407 - drift) * (h + 6 * r) - 4 * r
            let tint: Color = [.mint, .pink, .cyan, .purple][i % 4]
            glow(&c, CGPoint(x: x, y: y), r * 1.8, tint.opacity(0.38))
            let radius = r * (1 + 0.12 * cos(phase))
            let rise = r * (1 - 0.15 * cos(phase))
            for j in -4...4 {
                let u = Double(j) / 5
                var strand = Path()
                strand.move(to: CGPoint(x: x + radius * u, y: y))
                for k in 1...20 {
                    let v = Double(k) / 20
                    let bend = sin(phase + u * 2 - v * 7) * v * 0.25
                    let length = 2.2 + cos(u * 9) * 0.6
                    strand.addLine(to: CGPoint(x: x + radius * (u + bend), y: y + r * length * v))
                }
                c.stroke(strand, with: .color(tint.opacity(0.66)), lineWidth: r * 0.027)
            }
            var bell = Path()
            bell.move(to: CGPoint(x: x - radius, y: y))
            bell.addCurve(
                to: CGPoint(x: x + radius, y: y),
                control1: CGPoint(x: x - radius, y: y - rise * 1.45),
                control2: CGPoint(x: x + radius, y: y - rise * 1.45))
            bell.addQuadCurve(to: CGPoint(x: x - radius, y: y), control: CGPoint(x: x, y: y + r * 0.28))
            c.fill(
                bell,
                with: .linearGradient(
                    Gradient(colors: [.white, tint, tint.opacity(0.25)]),
                    startPoint: CGPoint(x: x, y: y - rise), endPoint: CGPoint(x: x, y: y)))
            c.stroke(bell, with: .color(tint), lineWidth: 1.6)
        }
    }

    func loom(_ c: inout GraphicsContext) {
        c.translateBy(x: w / 2, y: h / 2)
        c.rotate(by: .radians(t * 0.09))
        c.blendMode = .plusLighter
        for i in 0..<36 {
            let k = Double(i) / 36
            let phase = t * 0.55 + k * 2.4
            var thread = Path()
            for j in 0...240 {
                let a = Double(j) * Double.pi / 120
                let r = 124 + 66 * cos(5 * a + phase)
                let p = CGPoint(x: r * cos(a), y: r * sin(a))
                if j == 0 { thread.move(to: p) } else { thread.addLine(to: p) }
            }
            let tint = Color(hue: fraction(k * 0.4 + t * 0.025), saturation: 0.86, brightness: 1)
            c.stroke(thread, with: .color(tint.opacity(0.65)), lineWidth: 1.1)
        }
    }

    func clock(_ c: inout GraphicsContext, date: Date) {
        let p = CGPoint(x: w / 2 + (w / 2 - 168) * sin(t / 13), y: h / 2 + (h / 2 - 84) * cos(t / 17))
        glow(&c, p, 260, .indigo.opacity(0.55))
        let time = Text(date.formatted(date: .omitted, time: .shortened))
            .font(.system(size: 62, weight: .medium, design: .rounded)).monospacedDigit().foregroundColor(
                .white)
        let day = Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            .font(.system(size: 21, weight: .medium, design: .rounded)).foregroundColor(.mint)
        for (text, offset) in [(time, -12.0), (day, 43.0)] {
            let label = c.resolve(text)
            let width = label.measure(in: CGSize(width: 1200, height: 100)).width
            var line = c
            line.translateBy(x: p.x, y: p.y + offset)
            let scale = min(1, 310 / max(width, 1))
            line.scaleBy(x: scale, y: scale)
            line.draw(label, at: .zero)
        }
    }
}

extension ScenePainter {
    // Triangular waves reflect exactly at the viewport edges, including after rotation.
    fileprivate func bounce(_ phase: Double) -> Double { 1 - abs(2 * fraction(phase) - 1) }

    fileprivate func trails(_ c: inout GraphicsContext) {
        c.blendMode = .plusLighter
        for group in 0..<2 {
            for frame in 0..<18 {
                let time = t - Double(frame) * 0.041
                var path = Path()
                for corner in 0..<4 {
                    let n = corner + group * 4
                    let u = bounce(seed(n + 8) + time * (0.07 + seed(n) * 0.09))
                    let v = bounce(seed(n + 45) + time * (0.09 + seed(n + 15) * 0.1))
                    let p = CGPoint(x: u * w, y: v * h)
                    if corner == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
                let hue = fraction(time * 0.09 + Double(group) * 0.46)
                let ink = Color(hue: hue, saturation: 0.9, brightness: 1 - Double(frame) * 0.043)
                c.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: 1.9, lineJoin: .round))
            }
        }
    }

    fileprivate func pipes(_ c: inout GraphicsContext) {
        let gradients: [Color] = [.red, .cyan, .yellow, .green, .purple, .orange]
        let columns = Int(w / 64)
        let rows = Int(h / 64)
        // Each pipe follows a seeded grid walk. Keep a sliding window of segments
        // so the scene doesn't accumulate geometry as the phone sits idle.
        for lane in 0..<4 {
            let progress = t * 1.45 + Double(lane) * 4
            let epoch = Int(progress / 19)
            let steps = progress.truncatingRemainder(dividingBy: 19)
            let key = lane * 337 + epoch * 997
            let color = gradients[(lane + epoch) % gradients.count]
            var x = Int(seed(key + 1) * Double(columns))
            var y = Int(seed(key + 2) * Double(rows))
            func point() -> CGPoint {
                CGPoint(
                    x: w * 0.5 + (Double(x) - Double(columns) * 0.5) * 56 + Double(lane) * 5,
                    y: h * 0.5 + (Double(y) - Double(rows) * 0.5) * 56 + Double(lane) * 4)
            }
            var pipe = c
            pipe.opacity = min(1, 19 - steps)
            let gradient = Gradient(colors: [.black, color, .white, color, color.opacity(0.35), .black])
            for i in 0...Int(steps) {
                let a = point()
                let horizontal = (lane + i) % 2 == 0
                let r = seed(key + i + 13)
                func next(_ n: Int, _ limit: Int) -> Int {
                    let d = 1 + Int(r * 6) % 3
                    return n == 0 || (n < limit && r < 0.5) ? min(limit, n + d) : max(0, n - d)
                }
                if horizontal { x = next(x, columns) } else { y = next(y, rows) }
                if Double(i) < steps - 12 { continue }
                let f = min(1, steps - Double(i))
                let b = CGPoint(x: a.x + (point().x - a.x) * f, y: a.y + (point().y - a.y) * f)
                let dx: Double = horizontal ? 0 : 12
                let dy: Double = horizontal ? 12 : 0
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                pipe.stroke(
                    line,
                    with: .linearGradient(
                        gradient, startPoint: CGPoint(x: a.x - dx, y: a.y - dy),
                        endPoint: CGPoint(x: a.x + dx, y: a.y + dy)), lineWidth: 24)
                for p in [a, b] {
                    let ball = Path(ellipseIn: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28))
                    let light = CGPoint(x: p.x - 5, y: p.y - 5)
                    pipe.fill(
                        ball,
                        with: .radialGradient(
                            Gradient(colors: [.white, color, .black]), center: light, startRadius: 1,
                            endRadius: 21))
                }
            }
        }
    }

    fileprivate func terminal(_ c: inout GraphicsContext) {
        let green = Color(red: 0.22, green: 1, blue: 0.44)
        glow(&c, CGPoint(x: w / 2, y: h / 2), h * 0.86, green.opacity(0.14))
        let log = [
            "LM BIOS  v1.44", "640K RAM ........ OK", "MOUSE ON COM1", "VGA  320x200  256C",
            "A:> DIR /W", "PIXEL    EXE   8192", "INTRO    MOD  32768", "A:> LOAD INTRO.MOD",
            "READING TRACK 00", "READING TRACK 01", "READING TRACK 02", "SOUND CARD   IRQ 7",
            "4 CHANNELS   STEREO", "A:> PIXEL.EXE", "LOADING PALETTE", "VERTICAL SYNC ON",
            "PRESS ANY KEY...",
        ]
        let tick = t * 1.35
        let count = Int((h - 32) / 29)
        for i in 0..<count {
            let index = (Int(tick) + i) % log.count
            var text = log[index]
            if i == count - 1 {
                text = String(text.prefix(Int(fraction(tick) * Double(text.count)))) + "▌"
            }
            let line = Text(text).font(.system(size: 25, weight: .bold, design: .monospaced)).foregroundColor(
                green)
            c.draw(line, at: CGPoint(x: max(18, w * 0.5 - 178), y: 30 + Double(i) * 29), anchor: .leading)
        }
        var scan = Path()
        for y in stride(from: 0.0, to: h, by: 4) {
            scan.addRect(CGRect(x: 0, y: y, width: w, height: 1.4))
        }
        c.fill(scan, with: .color(.black.opacity(0.4)))
    }

    fileprivate func floppy(_ c: inout GraphicsContext) {
        let x = 0.11 + t * 0.087
        let y = 0.27 + t * 0.115
        let hit = Int(x * 2) + Int(y * 2)
        let shell: Color = [.cyan, .pink, .indigo, .orange, .mint, .purple][hit % 6]
        c.translateBy(x: (w - 176) * bounce(x), y: (h - 176) * bounce(y))
        c.scaleBy(x: 8, y: 8)
        func block(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ color: Color) {
            c.fill(
                Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(color),
                style: FillStyle(antialiased: false))
        }
        block(0, 2, 22, 20, shell)
        block(0, 0, 20, 2, shell)
        block(20, 1, 1, 1, shell)
        block(0, 0, 1, 22, .white.opacity(0.35))
        block(1, 21, 21, 1, .black.opacity(0.4))
        block(4, 0, 13, 9, .black)
        block(6, 0, 11, 8, .gray)
        block(6, 0, 10, 7, .white.opacity(0.6))
        block(12, 1, 3, 6, .black)
        block(3, 11, 16, 10, .white)
        block(3, 11, 16, 2, .red)
        for row in [15, 17, 19] { block(5, row, 12, 1, .gray.opacity(0.58)) }
        for col in [1, 20] { block(col, 18, 1, 2, .black) }
    }

    fileprivate func tunnel(_ c: inout GraphicsContext) {
        var previous = [CGPoint]()
        for ring in 0..<26 {
            let z = Double(ring) + 1 - fraction(t * 3.6)
            let radius = 1160 / (z + 0.5)
            let x = w / 2 + min(115, z * 10) * sin(t * 0.83 + z * 0.13)
            let y = h / 2 + min(105, z * 8) * cos(t * 0.72 + z * 0.12)
            var points = [CGPoint]()
            var mesh = Path()
            for i in 0..<16 {
                let a = Double(i) * Double.pi / 8 + z * 0.048 + t * 0.17
                let p = CGPoint(x: x + radius * cos(a), y: y + radius * sin(a))
                points.append(p)
                if i == 0 { mesh.move(to: p) } else { mesh.addLine(to: p) }
            }
            mesh.closeSubpath()
            for (a, b) in zip(previous, points) {
                mesh.move(to: a)
                mesh.addLine(to: b)
            }
            let ink = Color(hue: 0.52 + z * 0.012, saturation: 0.93, brightness: min(1, (26 - z) / 8))
            c.stroke(mesh, with: .color(ink), lineWidth: max(0.8, 3 - z * 0.14))
            previous = points
        }
    }

    fileprivate func copper(_ c: inout GraphicsContext) {
        let horizon = h * 0.68
        for row in 0..<14 {
            let z = Double(row) + 1.01 - fraction(t * 2.3)
            let near = (h - horizon) / z
            let far = (h - horizon) / (z + 1)
            var tiles = Path()
            for column in -18...18 where (column + row + Int(t * 2.3)) % 2 == 0 {
                let x = Double(column) + sin(t) * 1.5
                tiles.move(to: CGPoint(x: w / 2 + x * near, y: horizon + near))
                tiles.addLine(to: CGPoint(x: w / 2 + (x + 1) * near, y: horizon + near))
                tiles.addLine(to: CGPoint(x: w / 2 + (x + 1) * far, y: horizon + far))
                tiles.addLine(to: CGPoint(x: w / 2 + x * far, y: horizon + far))
                tiles.closeSubpath()
            }
            c.fill(tiles, with: .color(.indigo.opacity(min(1, 3 / z))))
        }
        for i in 0..<8 {
            let phase = Double(i) * 0.46
            let y = horizon * (0.5 + 0.4 * sin(t * 1.7 + phase))
            let color = Color(hue: Double(i) / 8, saturation: 0.98, brightness: 1)
            let bar = Path(CGRect(x: 0, y: y - 16, width: w, height: 32))
            c.fill(
                bar,
                with: .linearGradient(
                    Gradient(colors: [.black, color, .white, color, .black]),
                    startPoint: CGPoint(x: 0, y: y - 16), endPoint: CGPoint(x: 0, y: y + 16)))
        }
    }
}
