import SwiftUI

struct Pad: UIViewRepresentable {
    let remote: Remote
    let speed: Double

    final class Surface: UIView {
        var remote: Remote?
        var speed = 1.0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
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
        private var releaseTask: Task<Void, Never>?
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
            releaseTask?.cancel()
            releaseTask = nil
            lastTap = nil
            secondTap = false
            if held { remote?.send("up") }
            held = false
        }

        private func pressButton() {
            if !held { remote?.send("down") }
            held = true
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            remote?.pointerContact.send()
            if let all = event?.touches(for: self), all.count >= 3 {
                releaseButton()
                if swipeCount == 0 || swipeStart != nil {
                    swipeCount = all.count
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
            guard elapsed < 0.65, hypot(p.x - tap.x, p.y - tap.y) < (held ? 48 : 12) else {
                releaseButton()
                return
            }
            releaseTask?.cancel()
            lastTap = nil
            secondTap = true
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesCancelled(touches, with: event)
            swipeStart = nil
            swipeCount = 0
            releaseButton()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            if swipeCount > 0 {
                let all = event?.touches(for: self) ?? touches
                if let start = swipeStart, all.count == swipeCount {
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
            guard swipeCount == 0 else { return }
            if tap.numberOfTouchesRequired == 2 {
                releaseButton()
                remote?.send("click", button: 2)
            } else if secondTap || remote?.modifiers.isEmpty == false {
                releaseButton()
                remote?.send("click")
            } else {
                pressButton()
                lastTap = tap.location(in: self)
                tappedAt = ProcessInfo.processInfo.systemUptime
                releaseTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(480))
                    guard !Task.isCancelled, let self, held else { return }
                    remote?.send("up")
                    held = false
                }
            }
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard swipeCount == 0 else { return }
            if pan.state == .began {
                if secondTap && pan.numberOfTouches == 1 { pressButton() }
                secondTap = false
            }
            guard pan.state == .changed || pan.state == .began else {
                releaseButton()
                return
            }
            let delta = pan.translation(in: self)
            pan.setTranslation(.zero, in: self)
            if pan.numberOfTouches == 2 {
                releaseButton()
                remote?.send("wheel", delta: CGPoint(x: -delta.x, y: -delta.y))
            } else {
                remote?.send("move", delta: CGPoint(x: delta.x * speed, y: delta.y * speed))
            }
        }

        private var previous = CGPoint.zero
        @objc func drag(_ press: UILongPressGestureRecognizer) {
            guard swipeCount == 0 else { return }
            let p = press.location(in: self)
            defer { previous = p }
            switch press.state {
            case .began:
                secondTap = false
                pressButton()
            case .changed:
                remote?.send(
                    "move", delta: CGPoint(x: (p.x - previous.x) * speed, y: (p.y - previous.y) * speed))
            default: releaseButton()
            }
        }
    }

    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        view.remote = remote
        view.speed = speed
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.releaseButton() }
}
