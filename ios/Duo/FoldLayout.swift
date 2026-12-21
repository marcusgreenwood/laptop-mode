import CoreGraphics
import Foundation

enum DockVisibility: String, CaseIterable {
    case always = "Always"
    case laptopOnly = "Laptop Mode only"
    case never = "Never"

    static let key = "macDockVisibility"
    static let initial = legacyDefault(UserDefaults.standard.object(forKey: "showMacDock") as? Bool)

    static func legacyDefault(_ enabled: Bool?) -> Self {
        enabled == false ? .never : .always
    }

    func showsDock(laptop: Bool) -> Bool {
        self == .always || (self == .laptopOnly && laptop)
    }
}

/// Map an active hinge into desktop-above-keyboard coordinates.
struct FoldLayout {
    let size: CGSize
    let hinge: CGRect?
    let degrees: Double

    init(size: CGSize, division: CGRect?, clockwise: Bool) {
        if let rect = division, rect.height > rect.width,
           rect.minX > 0, rect.maxX < size.width {
            self.size = CGSize(width: size.height, height: size.width)
            degrees = clockwise ? 90 : -90
            // The top of a clockwise-rotated desktop is the window's right edge.
            hinge = CGRect(x: 0, y: clockwise ? size.width - rect.maxX : rect.minX,
                           width: size.height, height: rect.width)
        } else {
            self.size = size
            degrees = 0
            if let rect = division, rect.width > rect.height,
               rect.minY > 0, rect.maxY < size.height {
                hinge = rect
            } else {
                hinge = nil
            }
        }
    }

    // All three rows share only the space below the hinge and above the iOS keyboard.
    func lowerDeck(available: CGFloat, dock: Bool, sideBySide: Bool)
        -> (dock: CGFloat, controls: CGFloat, toolbar: CGFloat, compact: Bool) {
        guard let hinge else { return (0, 0, 0, false) }
        let total = max(0, available - hinge.maxY)
        let strip: CGFloat = dock && total >= 84 ? min(64, total - 44) : 0
        let compact = sideBySide || total - strip < 150
        let toolbar: CGFloat = compact ? 0 : 44
        return (strip, total - strip - toolbar, toolbar, compact)
    }
}

/// Reconnection is drawn in window coordinates, before any keyboard rotation.
struct ReconnectPanel {
    let frame: CGRect
    let squareTop, squareBottom, squareLeft, squareRight: Bool

    init(layout: FoldLayout) {
        // Invert the same rotation used by Console so only the video half is outlined.
        let height = layout.hinge?.minY ?? layout.size.height
        if layout.degrees == 0 {
            frame = CGRect(x: 0, y: 0, width: layout.size.width, height: height)
        } else {
            frame = CGRect(x: layout.degrees > 0 ? layout.size.height - height : 0, y: 0,
                           width: height, height: layout.size.width)
        }
        squareTop = false
        squareBottom = layout.hinge != nil && layout.degrees == 0
        squareLeft = layout.degrees > 0
        squareRight = layout.degrees < 0
    }
}
