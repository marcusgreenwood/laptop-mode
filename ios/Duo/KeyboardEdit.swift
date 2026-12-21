import Foundation

// UIKit delivers entire words and revises recent text during QuickPath,
// composition and autocorrection. Mirror only the changed suffix at the caret.
struct KeyboardEdit: Equatable {
    let backspaces: Int
    let insertion: String

    init(previous: String, current: String) {
        let shared = zip(previous, current).prefix { $0 == $1 }.count
        backspaces = previous.count - shared
        insertion = String(current.dropFirst(shared))
    }

    static func shortcut(_ character: String) -> String? {
        guard character.count == 1, let c = character.first, c.isASCII else { return nil }
        if c.isLetter { return "Key" + character.uppercased() }
        if c.isNumber { return "Digit" + character }
        return [" ": "Space", "-": "Minus", "=": "Equal", "[": "BracketLeft", "]": "BracketRight",
                ";": "Semicolon", "'": "Quote", ",": "Comma", ".": "Period", "/": "Slash",
                "\\": "Backslash", "`": "Backquote"][character]
    }
}

enum MacEdit: String, CaseIterable {
    case copy = "Copy", paste = "Paste", undo = "Undo", redo = "Redo"

    var code: String {
        switch self {
        case .copy: "KeyC"
        case .paste: "KeyV"
        case .undo, .redo: "KeyZ"
        }
    }

    var icon: String {
        switch self {
        case .copy: "doc.on.doc"
        case .paste: "clipboard"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        }
    }
}

enum ActionsKeyboard {
    static func overlap(frame: CGRect, bounds: CGRect) -> CGFloat {
        guard frame.maxY >= bounds.maxY - 1, frame.intersects(bounds) else { return 0 }
        return bounds.intersection(frame).height
    }

    private static func key(_ size: CGSize) -> String {
        "actions.keyboard.\(Int(size.width))x\(Int(size.height))"
    }

    static func remember(_ height: CGFloat, in size: CGSize) {
        guard height >= 140, height < size.height else { return }
        UserDefaults.standard.set(Double(height), forKey: key(size))
    }

    static func height(in size: CGSize, bottom: CGFloat) -> CGFloat {
        let measured = UserDefaults.standard.double(forKey: key(size))
        // iOS only reports the selected keyboard's frame once it appears.
        return measured > 0 ? measured : (size.width > size.height ? 172 : 260) + bottom
    }
}
