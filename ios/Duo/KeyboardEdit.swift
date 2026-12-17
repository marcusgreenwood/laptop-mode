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
