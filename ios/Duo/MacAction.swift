import Foundation

enum MacAction: String, CaseIterable {
    case overview = "Mission Control"
    case windows = "App Windows"
    case left = "Space left"
    case right = "Space right"
    case cycle = "Next window"
    case full = "Full screen"

    var chord: ([String], String) {
        switch self {
        case .overview: (["ControlLeft"], "ArrowUp")
        case .windows: (["ControlLeft"], "ArrowDown")
        case .left: (["ControlLeft"], "ArrowLeft")
        case .right: (["ControlLeft"], "ArrowRight")
        case .cycle: (["MetaLeft"], "Backquote")
        case .full: (["ControlLeft", "MetaLeft"], "KeyF")
        }
    }
}

extension MacAction {
    // Fingers move the spaces themselves, like a Mac trackpad.
    static func swipe(fingers: Int, delta: CGPoint) -> MacAction? {
        guard fingers == 3 || fingers == 4 else { return nil }
        let x = abs(delta.x), y = abs(delta.y)
        guard max(x, y) >= 30, max(x, y) >= 1.4 * min(x, y) else { return nil }
        if x > y { return delta.x < 0 ? .right : .left }
        return delta.y < 0 ? .overview : .windows
    }
}
