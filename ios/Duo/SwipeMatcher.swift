import CoreGraphics
import Foundation
import NaturalLanguage

// Match the shape of a gesture to paths through the actual key centers.
// Arc-length sampling makes fast and slow swipes comparable.
struct SwipeMatcher {
    // Once a swipe leaves the letters, keep the last valid sample. A finger
    // can return to the keyboard without the detour becoming another turn.
    static func letterPath(_ points: [CGPoint], keys: [String: CGRect]) -> [CGPoint] {
        let bounds = keys.values.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -3, dy: -3)
        return points.filter { bounds.contains($0) }
    }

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
    private struct Continuation {
        let score: CGFloat
        let shortStrokeBonus: CGFloat
    }
    private var nextWords: [String: [String: Continuation]] = [:]
    static let english: SwipeMatcher = {
        guard let url = Bundle.main.url(forResource: "English", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return SwipeMatcher(text: "") }
        let pairs = Bundle.main.url(forResource: "english-next-words", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        _ = embedding
        return SwipeMatcher(text: text, continuations: pairs ?? "")
    }()

    init(text: String, continuations: String = "") {
        for line in continuations.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard let first = parts.first else { continue }
            var scores: [String: Continuation] = [:]
            for (rank, pair) in parts.dropFirst().enumerated() {
                let fields = pair.split(separator: ":")
                guard fields.count == 2, let weight = Int(fields[1]) else { continue }
                // Pair data is sorted by frequency. Balance association with
                // how often the word actually follows this prefix.
                let order = log1p(CGFloat(rank))
                let frequency = max(0, 1 - order / 4)
                // Two-key paths have almost no shape information. For these,
                // retain the rank difference even outside the top few pairs.
                let short = 0.085 * max(0, 5.6 - max(2, order))
                scores[String(fields[0])] = Continuation(score: CGFloat(weight) / 76 + 0.12 * frequency,
                                                        shortStrokeBonus: short)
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
            // Short abbreviations have few turns and can otherwise crowd
            // everyday words out of the top three.
            let rare = max(0, log(CGFloat(rank + 1) / 4500))
            let penalty: CGFloat = word.count == 2 ? 0.27 : word.count == 3 ? 0.14 : 0.06
            let prior = 0.052 * log(CGFloat(rank + 12)) + penalty * rare
            let entry = Candidate(word: word, patterns: patterns, prior: prior)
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
        let band = 5
        // Distinguish a real turn from a pass over the same key. Compare
        // local travel vectors as well as position at each alignment.
        func vectors(_ path: [CGPoint]) -> [CGPoint] {
            path.indices.map { i in
                let a = path[max(0, i-1)], b = path[min(path.count-1, i+1)]
                let scale = max(0.65, hypot(b.x-a.x,b.y-a.y))
                return CGPoint(x:(b.x-a.x)/scale, y:(b.y-a.y)/scale)
            }
        }
        let u = vectors(a), v = vectors(b)
        var dx: CGFloat = 0, dy: CGFloat = 0
        for i in a.indices {
            dx += a[i].x - b[i].x
            dy += a[i].y - b[i].y
        }
        dx = min(0.32, max(-0.32, dx / CGFloat(n) * 0.65))
        dy = min(0.21, max(-0.21, dy / CGFloat(n) * 0.65))
        for i in 1...n {
            for j in 0...m { current[j] = .infinity }
            let lo = max(1, i - band)
            let hi = min(m, i + band)
            let ai = a[i - 1]
            for j in lo...hi {
                let location = hypot(ai.x - b[j - 1].x - dx, 1.45 * (ai.y - b[j - 1].y - dy))
                let direction = hypot(u[i-1].x - v[j-1].x, u[i-1].y - v[j-1].y)
                let cost = location + 0.32 * direction
                let diag = previous[j - 1]
                let up = previous[j] + 0.04
                let left = current[j - 1] + 0.04
                current[j] = cost + min(diag, min(up, left))
            }
            swap(&previous, &current)
        }
        return previous[m] / CGFloat(n)
    }

    // Measure how closely the gesture visits each letter in order. A point
    // near a turn or slowdown is better evidence than a fast crossing.
    private static func anchors(_ stroke: [CGPoint]) -> [(CGPoint, CGFloat)] {
        let stride = max(1, (stroke.count + 79) / 80)
        let last = stroke.count - 1
        let count = min(stroke.count, 80)
        return (0..<count).map { index in
            let i = index * last / (count - 1)
            let a = stroke[max(0, i - stride * 2)]
            let b = stroke[min(stroke.count - 1, i + stride * 2)]
            let displacement = hypot(b.x - a.x, b.y - a.y)
            return (stroke[i], min(1, displacement / 1.8))
        }
    }

    private static func visits(_ word: String, _ points: [(CGPoint, CGFloat)]) -> CGFloat {
        // Each cell holds the cheapest match of the word prefix ending
        // at or before this sample. The next letter can only move forward.
        var costs = Array(repeating: CGFloat.zero, count: points.count)
        var prev: UInt8 = 0
        var count: CGFloat = 0
        for c in word.lowercased().utf8 {
            guard c != prev, let center = centers[c] else { continue }
            prev = c
            count += 1
            var best = CGFloat.infinity
            for i in points.indices {
                let (p, motion) = points[i]
                let dx = p.x - center.x, dy = p.y - center.y
                let d = dx * dx + 1.5 * dy * dy
                best = min(best, costs[i] + d + 0.5 * motion)
                costs[i] = best
            }
        }
        return costs.last! / count
    }

    // Use semantic associations only to break close ties. The same stroke
    // can spell "desert" or "dessert" even with perfect touch coordinates.
    private static let embedding = NLEmbedding.wordEmbedding(for: .english)
    private static let common: Set<String> = [
        "about", "after", "also", "been", "before", "being", "could", "does", "from", "have",
        "into", "just", "like", "more", "some", "than", "that", "their", "them", "then",
        "there", "these", "they", "this", "very", "were", "what", "when", "where", "which",
        "will", "with", "would", "your"
    ]

    private func contextualize(_ choices: inout [(word: String, cost: CGFloat)], sentence: [String]) {
        guard sentence.count >= 2, choices.count > 1, let best = choices.first?.cost,
              choices[1].cost - best < 0.24, let model = Self.embedding else { return }
        let topics = sentence.suffix(8).reversed().map { $0.lowercased() }
            .filter { $0.count >= 4 && !Self.common.contains($0) }.prefix(4)
        guard !topics.isEmpty else { return }
        for i in choices.indices {
            guard choices[i].cost - best < 0.24 else { break }
            let word = choices[i].word.lowercased()
            guard word.count >= 3, !Self.common.contains(word) else { continue }
            var strength = 0.0
            for topic in topics where topic != word {
                let distance = model.distance(between: topic, and: word)
                strength = max(strength, 1.16 - distance)
            }
            choices[i].cost -= min(0.24, strength * 0.75)
        }
        choices.sort { $0.cost == $1.cost ? $0.word < $1.word : $0.cost < $1.cost }
    }

    func matches(_ points: [CGPoint], keys: [String: CGRect], previous: String = "",
                 sentence: [String] = [], corrections: SwipeCorrections = SwipeCorrections()) -> [String] {
        let preferred = nextWords[previous.lowercased()] ?? [:]
        guard let start = points.first, let key = keys["a"],
            key.width > 0, key.height > 0
        else { return [] }
        let pitchX = max(key.width, (keys["s"]?.midX ?? key.midX) - key.midX)
        let pitchY = max(key.height, (keys["z"]?.midY ?? key.midY) - key.midY)
        func normalized(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - key.midX) / pitchX, y: (p.y - key.midY) / pitchY)
        }
        let centers = keys.mapValues { normalized(CGPoint(x: $0.midX, y: $0.midY)) }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        var stroke = points.map(normalized)
        // A lifting finger can drift past the intended final key. Use the
        // last fraction of a key of travel, independent of the sampling rate.
        if stroke.count > 2 {
            var remaining: CGFloat = 0.32
            let tip = stroke.last!
            var inner = tip
            for p in stroke.dropLast().reversed() {
                let step = distance(p, inner)
                if step >= remaining {
                    inner.x += (p.x - inner.x) * remaining / step
                    inner.y += (p.y - inner.y) * remaining / step
                    break
                }
                inner = p
                remaining -= step
            }
            stroke[stroke.count-1] = CGPoint(x: (tip.x + inner.x)/2, y: (tip.y + inner.y)/2)
        }
        let (path, length) = Self.samples(stroke)
        guard length > 0.40 else { return [] }
        let shortWeight = min(1, max(0, 3 - length))
        let first = normalized(start)
        let last = stroke.last!
        var starts: [UInt8: CGFloat] = [:]
        var ends: [UInt8: CGFloat] = [:]
        for (letter, center) in centers {
            guard let code = letter.utf8.first else { continue }
            let a = distance(first, center)
            let b = distance(last, center)
            if a < 1.35 { starts[code] = a }
            if b < 1.35 { ends[code] = b }
        }
        var scores: [(word: String, cost: CGFloat, language: CGFloat, spatial: CGFloat, shape: [CGPoint], prior: CGFloat)] = []
        var bestFit = CGFloat.infinity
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
                        let cost = sqrt(variance) + 0.025 * abs(size - length)
                        if cost < best {
                            best = cost
                            shape = pattern
                            spatial = sqrt(variance)
                        }
                    }
                    let pair = preferred[entry.word]
                    let language = entry.prior - (pair?.score ?? 0) - shortWeight * (pair?.shortStrokeBonus ?? 0)
                    let endpoint = 0.22 * a + 0.18 * b + 0.15 * max(0, max(a, b) - 0.65)
                    let fit = best + endpoint
                    bestFit = min(bestFit, fit)
                    let cost = fit + language - corrections.bonus(for: entry.word, after: previous)
                    if cost < 2.2 { scores.append((entry.word, cost, language, spatial, shape, entry.prior)) }
                }
            }
        }
        // Only run dynamic time warping for plausible matches.
        scores.sort { $0.cost == $1.cost ? $0.word < $1.word : $0.cost < $1.cost }
        var final: [(word: String, cost: CGFloat)] = []
        // A precise trace needs less help from the language model. Keep
        // explicit corrections at full strength even for a precise swipe.
        let discount = min(0.55, max(0, (0.32 - bestFit) * 2.0))
        let anchors = Self.anchors(stroke)
        // Sparse samples can skip a whole turn. Fade in the ordered-key
        // score only when there is enough detail to distinguish a pass.
        let density = min(1, max(0, 2 - 4 * length / CGFloat(stroke.count)))
        let confidence = density * min(1, max(0, (CGFloat(stroke.count) - 6) / 12))
        for item in scores.prefix(24) {
            let warped = warpedDistance(path, item.shape)
            let correction = corrections.bonus(for: item.word, after: previous)
            let aligned = item.cost - item.language + correction + 0.69 * (warped - item.spatial)
            let adjusted = confidence > 0
                ? 0.55 * aligned + 0.60 * warped + 0.37 * Self.visits(item.word, anchors)
                : aligned
            let cost = aligned + confidence * (adjusted - aligned) + (1 - discount - 0.10 * confidence) * item.language
                + 0.14 * confidence * item.prior - correction
            if cost < 1.85 { final.append((item.word, cost)) }
        }
        final.sort { $0.cost == $1.cost ? $0.word < $1.word : $0.cost < $1.cost }
        contextualize(&final, sentence: sentence)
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

    // Only completed words from this field. Keep the editable swipe separate
    // so choosing a suggestion or undoing it immediately changes the context.
    private var completed: [String] = []
    private var history: [String] {
        current.isEmpty ? completed : Array(completed.suffix(7)) + [current]
    }
    // A new swipe commits a tapped English single-letter word. Wait for
    // that gesture so tapping another letter can still continue the word.
    private var tappedWord: Bool { typed == "a" || typed == "i" }
    var sentence: [String] {
        tappedWord ? Array(completed.suffix(7)) + [typed] : history
    }
    private var typed = ""
    var hasTappedWord: Bool { !typed.isEmpty }
    private var pendingSpace = false
    private var insertedSpace = false
    var previous: String { completed.last ?? "" }

    var context: String { tappedWord ? typed : (current.isEmpty ? previous : current) }

    // Keep the selected suggestion in the middle without changing its tap target after correction.
    var displayedChoices: [String] {
        guard choices.count == 3 else { return choices }
        return [choices[1], choices[0], choices[2]]
    }

    mutating func tap(_ key: String) -> Bool {
        let letter = key.count == 1 && key.first?.isLetter == true
        let separate = letter && (!current.isEmpty || pendingSpace)
        let last = current.isEmpty ? typed : current
        let prefix = typed
        var words = history
        if key == "space" && !typed.isEmpty { words.append(typed) }
        self = SwipeEntry()
        if letter || key == "space" || key == "," || (key == "⌫" && !prefix.isEmpty) {
            completed = Array(words.suffix(8))
        }
        if letter {
            typed = String((prefix + key.lowercased()).suffix(40))
        } else if key == "⌫" {
            typed = String(prefix.dropLast())
        }
        if !last.isEmpty && [".", ",", "!", "?", ":", ";"].contains(key) { pendingSpace = true }
        return separate
    }

    mutating func insert(_ words: [String]) -> Edit {
        guard let word = words.first else { return Edit() }
        insertedSpace = !current.isEmpty || pendingSpace || tappedWord
        completed = sentence
        typed = ""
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
