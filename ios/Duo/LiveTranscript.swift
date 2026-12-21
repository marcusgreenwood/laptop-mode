import Foundation

// Speech returns the whole utterance on each update. Send only stable new
// text. Mac input has no selection feedback, so never backspace a late edit.
struct LiveTranscript {
    private var sample = ""
    private var committed = ""
    private var afterReturn = false

    mutating func tick(_ latest: String) -> String {
        defer { sample = latest }
        if latest == sample { return flush(latest) }
        let common = zip(sample.split(whereSeparator: \.isWhitespace),
                         latest.split(whereSeparator: \.isWhitespace)).prefix { $0 == $1 }
        guard let last = common.last?.1 else { return "" }
        return flush(String(latest[..<last.endIndex]))
    }

    mutating func flush(_ latest: String) -> String {
        let value = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != committed else { return "" }
        let suffix: String
        if value.hasPrefix(committed) {
            suffix = String(value.dropFirst(committed.count))
        } else {
            // Speech may revise capitalization, punctuation or a word already
            // sent. Leave those words alone and resume at the next boundary.
            let sent = committed.split(whereSeparator: \.isWhitespace).count
            let words = value.split(whereSeparator: \.isWhitespace)
            guard words.count > sent else { return "" }
            suffix = " " + value[words[sent].startIndex...]
        }
        committed = value
        if afterReturn {
            let remainder = suffix.drop(while: { $0.isWhitespace || $0.isPunctuation })
            guard !remainder.isEmpty else { return "" }
            afterReturn = false
            return String(remainder)
        }
        return suffix
    }

    mutating func pressEnter(_ latest: String) -> String {
        let remaining = flush(latest)
        sample = latest
        afterReturn = true
        return remaining
    }
}

// Siri may provide an instruction or a whole invocation. Match only at the
// start so that a sentence containing "type" stays intact.
enum LaptopInstruction: Equatable {
    case type(String), task(String), invalid

    var isTyping: Bool {
        if case .type = self { return true }
        return false
    }

    init(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 4096 else { self = .invalid; return }
        let command = #"(?i)^(?:(?:(?:hey\s+)?siri[,.:]?\s+)?(?:tell\s+)?laptop\s+mode[,.:]?\s+(?:to\s+)?)?type(?=$|[\s,:.!?])"#
        guard let match = value.range(of: command, options: .regularExpression) else {
            self = .task(value)
            return
        }
        var tail = value[match.upperBound...]
        if let separator = tail.first, ",:.!?".contains(separator) { tail = tail.dropFirst() }
        let body = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.rangeOfCharacter(from: .controlCharacters) == nil,
              !body.contains(where: { $0.isNewline || $0.utf16.count > 128 }) else {
            self = .invalid
            return
        }
        self = .type(body)
    }
}
