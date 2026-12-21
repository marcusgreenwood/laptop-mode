import SwiftUI

struct Pad: UIViewRepresentable {
    let remote: Remote
    let speed: Double

    @AppStorage("trackpadScrollSpeed") private var scrollSpeed = 1.0
    var desktop = false

    final class Surface: UIView {
        private var pair: DesktopGesture?
        private var lastMotion: TimeInterval = 0
        private var pinched = false
        private var localPan = false
        private var onDesktop = false

        func enableZoom() { onDesktop = true }

        private func handlePair(_ touches: Set<UITouch>, at time: TimeInterval) {
            let points = touches.map { $0.location(in: self) }
            guard points.count == 2, let motion = pair?.move(points[0], points[1]) else { return }
            switch motion {
            case .pending: return
            case .scroll(let delta):
                let elapsed = max(time - lastMotion, 1.0 / 120)
                let velocity = CGPoint(x: delta.x / elapsed, y: delta.y / elapsed)
                if scrolling {
                    scrollVelocity.x = 0.65 * scrollVelocity.x + 0.35 * velocity.x
                    scrollVelocity.y = 0.65 * scrollVelocity.y + 0.35 * velocity.y
                } else {
                    scrollVelocity = velocity
                }
                scrolling = true
                sendScroll(delta)
            case .zoom(let start, let end, let scale):
                pinched = true
                remote?.native?.view.pinch(from: start, to: end, scale: scale)
            }
            lastMotion = time
        }

        var remote: Remote?
        var speed = 1.0
        var scrollSpeed = 1.0
        private var scroll = TrackpadScroll()
        private var scrollVelocity = CGPoint.zero
        private var scrolling = false

        private func sendScroll(_ delta: CGPoint) {
            guard let remote else { return }
            let gain = TrackpadScroll.gain(
                macHeight: remote.native?.scrollHeight ?? 0,
                surfaceHeight: bounds.height,
                displayedHeight: onDesktop ? remote.native?.view.displayedHeight : nil,
                speed: scrollSpeed)
            for packet in scroll.packets(for: delta, gain: gain) {
                remote.send("wheel", delta: packet)
            }
        }
        var coast: Task<Void,Never>?
        private func feedback() {
            if UserDefaults.standard.bool(forKey:"padHaptics") {
                UIImpactFeedbackGenerator(style:.light).impactOccurred()
            }
        }
        private func gain(_ velocity:CGPoint) -> Double {
            guard UserDefaults.standard.bool(forKey:"padPrecision") else { return speed }
            if held { return speed * 0.55 }
            return speed * min(1.8,0.45 + hypot(velocity.x,velocity.y)/700)
        }
        private func glide() {
            guard UserDefaults.standard.bool(forKey:"padMomentum") else { return }
            let velocity = scrollVelocity
            coast = Task { [weak self] in
                var scale = 1.0 / 60
                for _ in 0..<36 {
                    do { try await Task.sleep(for:.milliseconds(16)) } catch { return }
                    guard let self, self.window != nil, let remote = self.remote, remote.ready,
                          !remote.showSettings, !remote.showDeskDive, UIApplication.shared.applicationState == .active,
                          scale * hypot(velocity.x,velocity.y) > 0.7 else { return }
                    self.sendScroll(CGPoint(x:velocity.x * scale,y:velocity.y * scale))
                    scale *= 0.87
                }
            }
        }

        // Move one composited highlight without invalidating the keyboard or grid.
        private let reflection = CAGradientLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
            layer.cornerRadius = TrackpadFinish.radius
            layer.cornerCurve = .continuous
            clipsToBounds = true
            reflection.type = .radial
            reflection.bounds = CGRect(x: 0, y: 0, width: 154, height: 154)
            reflection.startPoint = CGPoint(x: 0.5, y: 0.5)
            reflection.endPoint = CGPoint(x: 1, y: 1)
            let light = UIColor(red: 0.43, green: 0.75, blue: 1, alpha: 1)
            reflection.colors = [0.32, 0.13, 0].map { light.withAlphaComponent($0).cgColor }
            reflection.opacity = 0
            layer.addSublayer(reflection)
            isAccessibilityElement = true
            accessibilityLabel = "Trackpad"
            accessibilityTraits = [.allowsDirectInteraction]
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
            pan.maximumNumberOfTouches = 2
            pan.cancelsTouchesInView = false
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(drag))
            hold.cancelsTouchesInView = false
            hold.minimumPressDuration = 0.36
            addGestureRecognizer(pan)
            addGestureRecognizer(hold)
            for count in 1...2 {
                let tap = UITapGestureRecognizer(target: self, action: #selector(click))
                tap.numberOfTouchesRequired = count
                tap.cancelsTouchesInView = false
                tap.require(toFail: hold)
                addGestureRecognizer(tap)
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        private var lastTap: CGPoint?
        private var tappedAt: TimeInterval = 0
        private var secondTap = false
        private var held = false
        private var swipeStart: CGPoint?
        private var swipeCount = 0

        private func center(_ touches: Set<UITouch>) -> CGPoint {
            let sum = touches.reduce(CGPoint.zero) { result, touch in
                let p = touch.location(in: self)
                return CGPoint(x: result.x + p.x, y: result.y + p.y)
            }
            return CGPoint(x: sum.x / CGFloat(touches.count), y: sum.y / CGFloat(touches.count))
        }

        func releaseButton() {
            lastTap = nil
            secondTap = false
            if held { remote?.send("up") }
            held = false
        }

        private func pressButton() {
            if !held { feedback(); remote?.send("down") }
            held = true
        }

        private func updateReflection(_ event: UIEvent?) {
            guard !onDesktop else { return }
            let active = (event?.touches(for: self) ?? []).filter {
                $0.phase != .ended && $0.phase != .cancelled
            }
            if !active.isEmpty && !UIAccessibility.isReduceMotionEnabled {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                reflection.removeAnimation(forKey: "fade")
                reflection.position = center(active)
                reflection.opacity = 1
                CATransaction.commit()
            } else if reflection.opacity > 0 {
                reflection.opacity = 0
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.24
                reflection.add(fade, forKey: "fade")
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesMoved(touches, with: event)
            updateReflection(event)
            if pair != nil, let event, let all = event.touches(for: self) {
                handlePair(all, at: event.timestamp)
                return
            }
            if localPan, swipeCount == 3, let start = swipeStart,
               let all = event?.touches(for: self), all.count == 3 {
                let point = center(all)
                remote?.native?.view.pinch(from: start, to: point, scale: 1)
                swipeStart = point
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if event?.touches(for: self)?.count == touches.count {
                pair = nil
                pinched = false
                scrolling = false
                scroll = TrackpadScroll()
                localPan = false
            }
            coast?.cancel()
            scrollVelocity = .zero
            super.touchesBegan(touches, with: event)
            updateReflection(event)
            remote?.pointerContact.send()
            if onDesktop, swipeCount == 0, let event, let all = event.touches(for: self), all.count == 2 {
                releaseButton()
                let points = all.map { $0.location(in: self) }
                pair = DesktopGesture(points[0], points[1])
                lastMotion = event.timestamp
                pinched = false
                scrolling = false
                return
            }
            if let all = event?.touches(for: self), all.count >= 3 {
                pair = nil
                releaseButton()
                if swipeCount == 0 || swipeStart != nil {
                    swipeCount = all.count
                    localPan = onDesktop && swipeCount == 3 && remote?.native?.view.zoomed == true
                        && UserDefaults.standard.bool(forKey: "threeFingerPan")
                    swipeStart = all.count <= 4 ? center(all) : nil
                }
                return
            }
            guard let tap = lastTap, let touch = touches.first, event?.allTouches?.count == 1 else {
                if secondTap { releaseButton() }
                return
            }
            let p = touch.location(in: self)
            // After macOS's multi-click interval a slower second touch can
            // still start a fresh drag if it lands in almost the same spot.
            let elapsed = ProcessInfo.processInfo.systemUptime - tappedAt
            guard elapsed < 0.65, hypot(p.x - tap.x, p.y - tap.y) < (elapsed < 0.48 ? 48 : 12) else {
                releaseButton()
                return
            }
            remote?.send("tapContact")
            lastTap = nil
            secondTap = true
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesCancelled(touches, with: event)
            updateReflection(nil)
            pair = nil
            swipeStart = nil
            swipeCount = 0
            releaseButton()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            updateReflection(event)
            if pair != nil {
                if pinched { remote?.native?.view.finishPinch() }
                pair = nil
                if scrolling, let event, event.timestamp - lastMotion < 0.075 { glide() }
                return
            }
            if swipeCount > 0 {
                let all = event?.touches(for: self) ?? touches
                if !localPan, let start = swipeStart, all.count == swipeCount {
                    let end = center(all)
                    remote?.handleSwipe(fingers: swipeCount, delta: CGPoint(x: end.x - start.x, y: end.y - start.y))
                }
                swipeStart = nil
                if all.count == touches.count { swipeCount = 0 }
                return
            }
            // Cover brief movement in the gap between tap and pan recognition.
            DispatchQueue.main.async { [weak self] in
                if self?.secondTap == true { self?.releaseButton() }
            }
        }

        @objc func click(_ tap: UITapGestureRecognizer) {
            guard swipeCount == 0, !pinched, !onDesktop || !scrolling else { return }
            feedback()
            if tap.numberOfTouchesRequired == 2 {
                releaseButton()
                remote?.send("click", button: 2)
            } else if secondTap || remote?.modifiers.isEmpty == false {
                releaseButton()
                remote?.send("click")
            } else {
                remote?.send("tap")
                lastTap = tap.location(in: self)
                tappedAt = ProcessInfo.processInfo.systemUptime
            }
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard swipeCount == 0, !pinched, !onDesktop || !scrolling else { return }
            // Desktop pairs are handled in touchesMoved, including symmetric
            // pinches which never produce a pan. Keep the separate pad native.
            if onDesktop && (pair != nil || pan.numberOfTouches >= 2) { return }
            if pan.state == .began {
                if secondTap && pan.numberOfTouches == 1 { pressButton() }
                secondTap = false
            }
            if pan.state == .ended { glide() }
            guard pan.state == .changed || pan.state == .began else {
                releaseButton()
                return
            }
            let delta = pan.translation(in: self)
            pan.setTranslation(.zero, in: self)
            if pan.numberOfTouches == 2 {
                scrolling = true
                scrollVelocity = pan.velocity(in:self)
                releaseButton()
                sendScroll(delta)
            } else if !scrolling {
                scrollVelocity = .zero
                let factor = gain(pan.velocity(in:self))
                remote?.send("move", delta: CGPoint(x: delta.x * factor, y: delta.y * factor))
            }
        }

        private var previous = CGPoint.zero
        @objc func drag(_ press: UILongPressGestureRecognizer) {
            guard swipeCount == 0, !pinched, !onDesktop || !scrolling else { return }
            guard pair == nil else { return }
            let p = press.location(in: self)
            defer { previous = p }
            switch press.state {
            case .began:
                secondTap = false
                pressButton()
            case .changed:
                let factor = gain(.zero)
                remote?.send("move",delta:CGPoint(x:(p.x-previous.x)*factor,y:(p.y-previous.y)*factor))
            case .ended where held && remote?.native != nil && remote?.ticket != nil && UserDefaults.standard.bool(forKey:"dragLock"):
                held = false
                remote?.workspace.drag = true
            default: releaseButton()
            }
        }
    }

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        if desktop { surface.enableZoom() }
        return surface
    }
    func updateUIView(_ view: Surface, context: Context) {
        view.remote = remote
        view.speed = speed
        view.scrollSpeed = scrollSpeed
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.coast?.cancel(); view.releaseButton() }
}

/// A small, stable noise tile keeps the finish still during pointer movement.
struct TrackpadFinish: View {
    static let radius: CGFloat = 11
    private var keycaps = LaptopBackground(.keys)

    private static let grain: CGImage = {
        let length = 128
        var seed: UInt32 = 73
        let samples = (0..<(length * length)).map { _ -> UInt8 in
            seed = seed &* 1664525 &+ 1013904223
            return UInt8(seed >> 24)
        }
        return CGImage(width: length, height: length, bitsPerComponent: 8,
                       bitsPerPixel: 8, bytesPerRow: length, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: [], provider: CGDataProvider(data: Data(samples) as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()

    var body: some View {
        let rim = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let ink = keycaps.keyText
        ZStack {
            keycaps.keyFill
            Image(decorative: Self.grain, scale: 1.5)
                .resizable(resizingMode: .tile).opacity(0.025)
            Canvas { context, size in
                let spacing: CGFloat = 14
                let columns = max(0, Int((size.width - 16) / spacing))
                let rows = max(0, Int((size.height - 16) / spacing))
                let left = (size.width - CGFloat(columns) * spacing) / 2
                let top = (size.height - CGFloat(rows) * spacing) / 2
                var lines = Path()
                var dots = Path()
                for column in 0...columns {
                    let x = left + spacing * CGFloat(column)
                    lines.move(to: CGPoint(x: x, y: 0))
                    lines.addLine(to: CGPoint(x: x, y: size.height))
                    for row in 0...rows {
                        let y = top + spacing * CGFloat(row)
                        if column == 0 {
                            lines.move(to: CGPoint(x: 0, y: y))
                            lines.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        dots.addEllipse(in: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7))
                    }
                }
                context.stroke(lines, with: .color(ink.opacity(0.085)), lineWidth: 0.5)
                context.fill(dots, with: .color(ink.opacity(0.28)))
            }
        }
        .clipShape(rim)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
