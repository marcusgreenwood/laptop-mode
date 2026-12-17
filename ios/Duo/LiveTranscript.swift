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
