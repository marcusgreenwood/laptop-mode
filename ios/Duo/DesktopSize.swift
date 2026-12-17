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
