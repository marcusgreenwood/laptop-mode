import Foundation

struct DesktopSize {
    let width, height: Int

    init(view: CGSize, longEdge: Int) {
        // Even dimensions keep the capture compatible with 4:2:0 encoders.
        let scale = CGFloat(longEdge) / max(1, view.width, view.height)
        func even(_ value: CGFloat) -> Int { max(2, Int((value * scale / 2).rounded()) * 2) }
        width = even(view.width)
        height = even(view.height)
    }
}

// Keep the viewport center in desktop coordinates across video and layout changes.
struct DesktopViewport {
    private(set) var zoom: CGFloat = 1
    private(set) var center = CGPoint(x: 0.5, y: 0.5)

    private static func key(_ host: String) -> String { "desktopViewport." + host }

    func save(for host: String, defaults: UserDefaults = .standard) {
        defaults.set([Double(zoom), Double(center.x), Double(center.y)], forKey: Self.key(host))
    }

    static func saved(for host: String, defaults: UserDefaults = .standard) -> Self? {
        guard let values = defaults.array(forKey: key(host)) as? [Double], values.count == 3,
              (1...8).contains(values[0]), (0...1).contains(values[1]), (0...1).contains(values[2])
        else { return nil }
        return Self(zoom: CGFloat(values[0]), center: CGPoint(x: values[1], y: values[2]))
    }

    static func forget(_ host: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(host))
    }

    mutating func setFocus(_ point:CGPoint,zoom value:CGFloat) {
        guard point.x.isFinite,point.y.isFinite,value.isFinite else {return}
        center = point
        zoom = min(8,max(1,value))
    }
    mutating func frame(in bounds: CGRect, source: CGSize) -> CGRect {
        let scale = zoom * min(bounds.width / source.width, bounds.height / source.height)
        let width = source.width * scale, height = source.height * scale
        func clamp(_ value: CGFloat, _ fraction: CGFloat) -> CGFloat {
            let edge = min(0.5, fraction / 2)
            return min(1 - edge, max(edge, value))
        }
        center.x = clamp(center.x, bounds.width / width)
        center.y = clamp(center.y, bounds.height / height)
        return CGRect(x: bounds.midX - center.x * width, y: bounds.midY - center.y * height,
                      width: width, height: height)
    }

    // The limiting dimension shows 1 / zoom of the desktop. Snap only on lift
    // so small incremental pinch movements can still zoom away from full fit.
    mutating func finishPinch() {
        if zoom <= 1 / 0.90 { self = DesktopViewport() }
    }

    mutating func pinch(from start: CGPoint, to end: CGPoint, scale: CGFloat,
                        frame: CGRect, bounds: CGRect) {
        guard !frame.isEmpty, scale.isFinite, scale > 0 else { return }
        let next = min(8, max(1, zoom * scale))
        let ratio = zoom / next
        center.x = (start.x - frame.minX - (end.x - bounds.midX) * ratio) / frame.width
        center.y = (start.y - frame.minY - (end.y - bounds.midY) * ratio) / frame.height
        zoom = next
    }
}

// Map a swipe to the visible part of the remote desktop, independently of
// pointer sensitivity. Preserve subpixel motion across high refresh-rate samples.
struct TrackpadScroll {
    private var remainder = CGPoint.zero

    static func gain(macHeight: CGFloat, surfaceHeight: CGFloat, displayedHeight: CGFloat?,
                     speed: CGFloat) -> CGFloat {
        let points = displayedHeight ?? (surfaceHeight * 0.85)
        let ratio = macHeight > 0 && points > 0 ? macHeight / points : 4
        return min(12, max(0.25, ratio)) * speed
    }

    mutating func packets(for delta: CGPoint, gain: CGFloat) -> [CGPoint] {
        guard delta.x.isFinite, delta.y.isFinite, gain.isFinite else { return [] }
        let x = remainder.x - delta.x * gain
        let y = remainder.y - delta.y * gain
        guard abs(x) <= 19_200, abs(y) <= 19_200 else { return [] }
        var dx = x.rounded(), dy = y.rounded()
        remainder = CGPoint(x: x - dx, y: y - dy)
        // Each native wheel message accepts at most 300 units per axis.
        // Split fast flicks proportionally so the transport never clips them.
        let count = Int(ceil(max(abs(dx), abs(dy)) / 300))
        var result = [CGPoint]()
        for n in stride(from: count, to: 0, by: -1) {
            let part = CGPoint(x: (dx / CGFloat(n)).rounded(), y: (dy / CGFloat(n)).rounded())
            result.append(part)
            dx -= part.x
            dy -= part.y
        }
        return result
    }
}

// One decision per two-finger contact. Normal finger drift during a long
// scroll must not hand the gesture over to zoom (or vice versa).
struct DesktopGesture {
    enum Motion: Equatable {
        case pending
        case scroll(CGPoint)
        case zoom(from: CGPoint, to: CGPoint, scale: CGFloat)
    }
    private enum Mode { case pending, scroll, zoom }
    private var mode = Mode.pending
    private var center: CGPoint
    private var span: CGFloat

    init(_ a: CGPoint, _ b: CGPoint) {
        center = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        span = max(1, hypot(a.x - b.x, a.y - b.y))
    }

    mutating func move(_ a: CGPoint, _ b: CGPoint) -> Motion {
        let next = DesktopGesture(a, b)
        let delta = CGPoint(x: next.center.x - center.x, y: next.center.y - center.y)
        if mode == .pending {
            let travel = hypot(delta.x, delta.y)
            let spread = abs(next.span - span)
            if spread >= 8 && spread > travel * 1.35 {
                mode = .zoom
            } else if travel >= 6 {
                mode = .scroll
            } else {
                return .pending
            }
        }
        defer { center = next.center; span = next.span }
        if mode == .scroll { return .scroll(delta) }
        return .zoom(from: center, to: next.center, scale: next.span / span)
    }
}
