import CoreGraphics
import Foundation

// Match the shape of a gesture to paths through the actual key centers.
// Arc-length sampling makes fast and slow swipes comparable.
struct SwipeMatcher {
    private struct Candidate {
        let word: String
        let patterns: [(points: [CGPoint], length: CGFloat)]
        let prior: CGFloat
    }
    // Use key pitches so cached paths work across different keyboard sizes.
    private static let centers: [UInt8: CGPoint] = {
        var result = [UInt8: CGPoint]()
        for (row, letters) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            for (column, letter) in letters.utf8.enumerated() {
                result[letter] = CGPoint(x: CGFloat(column) + [-0.5, 0, 1][row], y: CGFloat(row - 1))
            }
        }
        return result
    }()
    private var index: [UInt8: [UInt8: [Candidate]]] = [:]
    private var nextWords: [String: [String: CGFloat]] = [:]
    static let english: SwipeMatcher = {
        guard let url = Bundle.main.url(forResource: "English", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return SwipeMatcher(text: "") }
        let pairs = Bundle.main.url(forResource: "english-next-words", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return SwipeMatcher(text: text, continuations: pairs ?? "")
    }()

    init(text: String, continuations: String = "") {
        for line in continuations.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard let first = parts.first else { continue }
            var scores: [String: CGFloat] = [:]
            for pair in parts.dropFirst() {
                let fields = pair.split(separator: ":")
                guard fields.count == 2, let weight = Int(fields[1]) else { continue }
                scores[String(fields[0])] = CGFloat(weight) / 100
            }
            nextWords[String(first)] = scores
        }
        let contractions = ["I’m", "I’ve", "I’ll", "I’d", "don’t", "doesn’t", "didn’t", "won’t",
                            "isn’t", "can’t", "wouldn’t", "shouldn’t", "couldn’t", "you’re", "you’ve",
                            "they’re", "that’s", "wasn’t", "aren’t", "we’re", "we’ve", "it’s", "let’s"]
        let words = contractions + text.split(whereSeparator: \.isNewline).map(String.init)
        for (i, word) in words.enumerated() {
            var letters: [UInt8] = []
            for code in word.lowercased().utf8 where (97...122).contains(code) && letters.last != code {
                letters.append(code)
            }
            guard letters.count > 1 else { continue }
            let rank = i < contractions.count ? 300 : i - contractions.count
            let line = letters.map { Self.centers[$0]! }
            var patterns = [Self.samples(line)]
            if line.count > 2 {
                var rounded = line
                for i in 1..<(line.count - 1) {
                    let p = line[i], u = line[i-1], v = line[i+1]
                    func bend(_ delta: CGFloat) -> CGFloat { min(0.55, max(-0.55, delta * 0.14)) }
                    rounded[i].x += bend(u.x + v.x - 2*p.x)
                    rounded[i].y += bend(u.y + v.y - 2*p.y)
                }
                patterns.append(Self.samples(rounded))
            }
            let entry = Candidate(word: word, patterns: patterns, prior: 0.052 * log(CGFloat(rank + 12)))
            index[letters.first!, default: [:]][letters.last!, default: []].append(entry)
        }
    }

    private static func samples(_ points: [CGPoint]) -> ([CGPoint], CGFloat) {
        var lengths: [CGFloat] = [0]
        for (a, b) in zip(points, points.dropFirst()) {
            lengths.append(lengths.last! + hypot(b.x - a.x, b.y - a.y))
        }
        let length = lengths.last!
        guard length > 0 else { return ([], 0) }
        var index = 1
        let path = (0...20).map { i -> CGPoint in
            let d = length * CGFloat(i) / 20
            while index < points.count - 1 && lengths[index] < d { index += 1 }
            let a = points[index - 1]
            let b = points[index]
            let t = (d - lengths[index - 1]) / max(0.001, lengths[index] - lengths[index - 1])
            return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
        }
        return (path, length)
    }

    // Adapted from JBoard's LocalSwipeDecoder (MIT, see JBoard-Notices.txt).
    // Align nearby turns even when the user cuts a corner or overshoots a key.
    private func warpedDistance(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
        let n = a.count, m = b.count
        var previous = Array(repeating: CGFloat.infinity, count: m + 1)
        var current = Array(repeating: CGFloat.infinity, count: m + 1)
        previous[0] = 0
        let band = 6
        for i in 1...n {
            for j in 0...m { current[j] = .infinity }
            let lo = max(1, i - band)
            let hi = min(m, i + band)
            let ai = a[i - 1]
            for j in lo...hi {
                let cost = hypot(ai.x - b[j - 1].x, ai.y - b[j - 1].y)
                let diag = previous[j - 1]
                let up = previous[j] + 0.04
                let left = current[j - 1] + 0.04
                current[j] = cost + min(diag, min(up, left))
            }
            swap(&previous, &current)
        }
        return previous[m] / CGFloat(n)
    }

    func matches(_ points: [CGPoint], keys: [String: CGRect], previous: String = "",
                 corrections: SwipeCorrections = SwipeCorrections()) -> [String] {
        let preferred = nextWords[previous.lowercased()] ?? [:]
        guard let start = points.first, let end = points.last, let key = keys["a"],
            key.width > 0, key.height > 0
        else { return [] }
        let pitchX = max(key.width, (keys["s"]?.midX ?? key.midX) - key.midX)
        let pitchY = max(key.height, (keys["z"]?.midY ?? key.midY) - key.midY)
        func normalized(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - key.midX) / pitchX, y: (p.y - key.midY) / pitchY)
        }
        let centers = keys.mapValues { normalized(CGPoint(x: $0.midX, y: $0.midY)) }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        let (path, length) = Self.samples(points.map(normalized))
        guard length > 0.55 else { return [] }
        let first = normalized(start)
        let last = normalized(end)
        var starts: [UInt8: CGFloat] = [:]
        var ends: [UInt8: CGFloat] = [:]
        for (letter, center) in centers {
            guard let code = letter.utf8.first else { continue }
            let a = distance(first, center)
            let b = distance(last, center)
            if a < 1.35 { starts[code] = a }
            if b < 1.35 { ends[code] = b }
        }
        var scores: [(word: String, cost: CGFloat, spatial: CGFloat, shape: [CGPoint])] = []
        for (head, a) in starts {
            guard let group = index[head] else { continue }
            for (tail, b) in ends {
                for entry in group[tail] ?? [] {
                    var best = CGFloat.infinity
                    var shape: [CGPoint] = []
                    var spatial: CGFloat = 0
                    for (pattern, size) in entry.patterns {
                        var dx: CGFloat = 0, dy: CGFloat = 0, error: CGFloat = 0
                        for i in path.indices {
                            let x = path[i].x - pattern[i].x
                            let y = path[i].y - pattern[i].y
                            dx += x
                            dy += y
                            error += x*x + 1.7*y*y
                        }
                        // Compare shape independently of a small consistent finger offset.
                        let n = CGFloat(path.count)
                        let variance = max(0, error / n - 0.72 * (dx*dx + 1.7*dy*dy) / (n*n))
                        let cost = sqrt(variance) + 0.045 * abs(size - length)
                        if cost < best {
                            best = cost
                            shape = pattern
                            spatial = sqrt(variance)
                        }
                    }
                    let bonus = (preferred[entry.word] ?? 0) + corrections.bonus(for: entry.word, after: previous)
                    let cost = best + 0.23 * (a + b) + entry.prior - bonus
                    if cost < 2.2 { scores.append((entry.word, cost, spatial, shape)) }
                }
            }
        }
        // Only run dynamic time warping for plausible matches.
        scores.sort { $0.cost == $1.cost ? $0.word < $1.word : $0.cost < $1.cost }
        var final: [(word: String, cost: CGFloat)] = []
        for item in scores.prefix(16) {
            let cost = item.cost + 0.40 * (warpedDistance(path, item.shape) - item.spatial)
            if cost < 1.85 { final.append((item.word, cost)) }
        }
        final.sort { $0.cost == $1.cost ? $0.word < $1.word : $0.cost < $1.cost }
        return final.prefix(3).map(\.word)
    }
}

// Learn only from explicit suggestion changes, in memory for this keyboard session.
// A correction should break close ties, especially in the same phrase.
struct SwipeCorrections {
    private var contexts: [String: String] = [:]

    mutating func record(_ choice: String, replacing old: String, after previous: String) {
        guard choice != old else { return }
        contexts.removeValue(forKey: old.lowercased())
        contexts[choice.lowercased()] = previous.lowercased()
    }

    func bonus(for word: String, after previous: String) -> CGFloat {
        guard let context = contexts[word.lowercased()] else { return 0 }
        return context == previous.lowercased() ? 0.24 : 0.08
    }
}

// Keep just the most recent insertion. Pointer contact and keyboard navigation
// discard this state because the Mac may now have a different insertion point.
struct SwipeEntry {
    struct Edit: Equatable {
        var delete = 0
        var text = ""
    }
    private(set) var choices: [String] = []
    private(set) var current = ""

    private var pendingSpace = false
    private var insertedSpace = false
    private(set) var previous = ""

    var context: String { current.isEmpty ? previous : current }

    // Keep the selected suggestion in the middle without changing its tap target after correction.
    var displayedChoices: [String] {
        guard choices.count == 3 else { return choices }
        return [choices[1], choices[0], choices[2]]
    }

    mutating func tap(_ key: String) -> Bool {
        let letter = key.count == 1 && key.first?.isLetter == true
        let separate = letter && (!current.isEmpty || pendingSpace)
        let last = current
        self = SwipeEntry()
        if key == "space" { previous = last }
        if !last.isEmpty && [".", ",", "!", "?", ":", ";"].contains(key) { pendingSpace = true }
        return separate
    }

    mutating func insert(_ words: [String]) -> Edit {
        guard let word = words.first else { return Edit() }
        insertedSpace = !current.isEmpty || pendingSpace
        previous = context
        pendingSpace = false
        let separator = insertedSpace ? " " : ""
        choices = words
        current = word
        return Edit(text: separator + word)
    }

    mutating func choose(_ word: String) -> Edit {
        guard choices.contains(word), current != word else { return Edit() }
        let prefix = zip(current, word).prefix { $0 == $1 }.count
        defer { current = word }
        return Edit(delete: current.count - prefix, text: String(word.dropFirst(prefix)))
    }

    mutating func undo() -> Edit {
        guard !current.isEmpty else { return Edit() }
        let count = current.count + (insertedSpace ? 1 : 0)
        pendingSpace = insertedSpace
        insertedSpace = false
        choices = []
        current = ""
        return Edit(delete: count)
    }
}
