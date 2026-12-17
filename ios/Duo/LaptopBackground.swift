import SwiftUI

struct LaptopBackground: DynamicProperty {
    @AppStorage private var rgb: Int

    enum Surface: String {
        case background = "laptopBackgroundRGB"
        case keys = "laptopKeyRGB"
    }

    init(_ surface: Surface = .background) {
        _rgb = AppStorage(wrappedValue: -1, surface.rawValue)
    }

    var keyFill: Color { automatic ? Color(uiColor: .secondarySystemGroupedBackground) : color }
    var keyText: Color { automatic ? .primary : (controls(.light) == .dark ? .white : .black) }

    var automatic: Bool { rgb < 0 }

    var color: Color {
        get {
            guard !automatic else { return Color(uiColor: .systemGray4) }
            return Color(.sRGB, red: Double(rgb >> 16 & 255) / 255,
                         green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        nonmutating set {
            let value = newValue.resolve(in: EnvironmentValues())
            func byte(_ channel: Float) -> Int {
                Int((min(1, max(0, channel)) * 255).rounded())
            }
            rgb = byte(value.red) << 16 | byte(value.green) << 8 | byte(value.blue)
        }
    }

    func reset() { rgb = -1 }

    var fill: AnyShapeStyle {
        automatic ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(color)
    }

    // Use contrasting controls on custom colours without changing the desktop.
    func controls(_ system: ColorScheme) -> ColorScheme {
        guard !automatic else { return system }
        let c = color.resolve(in: EnvironmentValues())
        let luminance = 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue
        return luminance < 0.18 ? .dark : .light
    }
}
