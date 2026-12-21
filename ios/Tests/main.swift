import CoreGraphics
import Foundation
import NaturalLanguage

for address in ["Mac.tail123.ts.net", " https://mac.tail123.ts.net:8443/ ", "mac.tail123.ts.net/"] {
    precondition(Endpoint.parse(address)?.absoluteString == "https://mac.tail123.ts.net:8443/")
}
for bad in [
    "", "http://mac.tail123.ts.net", "mac.tail123.ts.net:443", "https://mac.tail123.ts.net@evil.com",
    "mac.tail123.ts.net.evil.com", "mac.tail123.ts.net/?secret", "user@mac.tail123.ts.net",
    "mac.tail123.ts.net/other", "100.64.0.1", "mac.ts.net", "mac-.tail.ts.net", "mac.tail.ts.net#x",
] {
    precondition(Endpoint.parse(bad) == nil, bad)
}
print("Endpoint checks passed")

precondition(Endpoint.parse("mac.tail123.ts.net:7443") == nil)

for view in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402),
             CGSize(width: 832, height: 365), CGSize(width: 402, height: 508)] {
    for length in [1080, 1440, 1920] {
        let target = DesktopSize(view: view, longEdge: length)
        precondition(max(target.width, target.height) == length)
        precondition(target.width % 2 == 0 && target.height % 2 == 0)
        precondition(abs(CGFloat(target.width) * view.height - CGFloat(target.height) * view.width)
                     <= max(view.width, view.height))
    }
}
print("Desktop size checks passed")

precondition(KeyboardEdit(previous: "teh", current: "the ").backspaces == 2)
precondition(KeyboardEdit(previous: "teh", current: "the ").insertion == "he ")
precondition(KeyboardEdit(previous: "hello", current: "hello world").insertion == " world")
precondition(KeyboardEdit(previous: "hello 🌎", current: "hello ").backspaces == 1)
precondition(KeyboardEdit.shortcut("c") == "KeyC")
precondition(KeyboardEdit.shortcut("1") == "Digit1")
precondition(KeyboardEdit.shortcut("word") == nil)
print("Native keyboard edits and shortcuts passed")
// Rounded paths with deterministic fingertip offsets, expressed in key pitches.
do {
    let wordURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Duo/English.txt")
    let matcher = SwipeMatcher(text: try String(contentsOf: wordURL, encoding: .utf8))
    let words =
        "the you are here great what just can this which again hello keyboard there is work world test swipe remote screen with computer bring all your make please type better example change about really right help for how have time thanks phone good when people travel should want tonight home tomorrow now where see message going some work still because come very always meeting me would like dinner need ready best from sorry happy think after morning keyboard first last love today send something trying text long soon another nice will feel writing words app back later yes tomorrow everyone quick brown over show talk know wait make better"
        .split(separator: " ")
    var hit = 0
    var top = 0
    var keys = [Character: CGPoint]()
    for (i, row) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
        for (j, l) in row.enumerated() {
            keys[l] = CGPoint(x: CGFloat(j) + [0.5, 1.0, 2.0][i], y: CGFloat(i))
        }
    }
    let frames = keys.reduce(into: [String: CGRect]()) {
        $0[String($1.key)] = CGRect(
            x: $1.value.x - 0.45, y: $1.value.y - 0.45, width: 0.9, height: 0.9)
    }
    let scaled = frames.mapValues { $0.applying(CGAffineTransform(scaleX: 30, y: 40)) }
    let clean = "thought".map { scaled[String($0)]! }.map { CGPoint(x: $0.midX, y: $0.midY) }
    for outside in [CGPoint(x: -50, y: 10), CGPoint(x: 340, y: 10),
                    CGPoint(x: 100, y: -50), CGPoint(x: 100, y: 150)] {
        var drift = clean + [outside]
        drift.insert(outside, at: 3)
        let recovered = SwipeMatcher.letterPath(drift, keys: scaled)
        precondition(recovered == clean)
        precondition(matcher.matches(recovered, keys: scaled).first == "thought")
    }

    for (n, w) in words.enumerated() {
        let a = w.map { keys[$0]! }
        var points = [CGPoint]()
        for (i, p) in a.enumerated() {
            let m = i == 0 || i == a.count - 1 ? 0.0 : 0.14
            let b = a[max(0, i - 1)]
            let c = a[min(i + 1, a.count - 1)]
            let x =
                p.x + min(0.42, max(-0.42, m * (b.x + c.x - 2 * p.x))) + 0.36
                * sin(Double(n + i * 6))
            let y = p.y + m * (b.y + c.y - 2 * p.y) + 0.33 * cos(Double(n + i * 2))
            points.append(CGPoint(x: x, y: y))
        }
        let got = matcher.matches(points, keys: frames)
        if got.first == String(w) { hit += 1 }
        if got.contains(String(w)) { top += 1 }
    }

    print("Rounded swipes: \(hit)/\(words.count) first, \(top) in top three")
    precondition(hit >= 105 && top >= 108)
    let contextual = SwipeMatcher(text: "to\ntoo", continuations: "me\ttoo:23\nwant\tto:20")
    let stroke = [keys["t"]!, keys["o"]!]
    precondition(contextual.matches(stroke, keys: frames).first == "to")
    precondition(contextual.matches(stroke, keys: frames, previous: "Me").first == "too")
    var corrections = SwipeCorrections()
    corrections.record("Too", replacing: "To", after: "same")
    precondition(contextual.matches(stroke, keys: frames, previous: "Same", corrections: corrections).first == "too")
    precondition(contextual.matches(stroke, keys: frames, previous: "want", corrections: corrections).first == "to")
    corrections.record("to", replacing: "too", after: "same")
    precondition(contextual.matches(stroke, keys: frames, previous: "same", corrections: corrections).first == "to")
    let pairs = wordURL.deletingLastPathComponent().appendingPathComponent("english-next-words.txt")
    let english = SwipeMatcher(text: try String(contentsOf: wordURL, encoding: .utf8),
                               continuations: try String(contentsOf: pairs, encoding: .utf8))
    let ambiguous = [keys["o"]!, keys["f"]!]
    precondition(english.matches(ambiguous, keys: frames, previous: "turn").first == "off")
    precondition(english.matches(ambiguous, keys: frames, previous: "kind").first == "of")
    // The same overrun from A past S should favour a different word after "please".
    let overrun = (0...6).map { CGPoint(x: keys["a"]!.x + CGFloat($0) * 1.65 / 6, y: keys["a"]!.y) }
    precondition(english.matches(overrun, keys: frames, previous: "not").first == "as")
    precondition(english.matches(overrun, keys: frames, previous: "please").first == "add")
    // Same straight P-to-T path, with denser samples around the intended vowel.
    let vowels = SwipeMatcher(text: "pot\npit")
    for (vowel, word) in [("o", "pot"), ("i", "pit")] {
        var path = (0...20).map { keys["p"]!.x - CGFloat($0) / 4 }
        let x = keys[Character(vowel)]!.x
        path += (-3...3).map { x + CGFloat($0) * 0.06 }
        let points = path.sorted(by: >).map { CGPoint(x: $0, y: 0) }
        precondition(vowels.matches(points, keys: frames).first == word)
    }
    var mixed = SwipeEntry()
    for letter in ["t", "u", "r", "m", "⌫", "n", "space"] { _ = mixed.tap(letter) }
    precondition(mixed.context == "turn")
    precondition(english.matches(ambiguous, keys: frames, previous: mixed.context).first == "off")
    precondition(mixed.insert(["off"]).text == "off")
    precondition(mixed.sentence == ["turn", "off"])
    // Tap single-letter words and swipe the rest without pressing space.
    let sample = "I thought we could drive through the desert before sunset then stop at a little restaurant for dinner and share a delicious chocolate dessert"
    var replay = SwipeEntry()
    var output = ""
    for token in sample.split(separator: " ").map(String.init) {
        if token.count == 1 {
            if replay.tap(token) { output += " " }
            output += token
            precondition(replay.context == token.lowercased())
        } else {
            output += replay.insert([token]).text
        }
    }
    precondition(output == sample)
    var article = SwipeEntry()
    _ = article.tap("a")
    precondition(article.insert(["little"]).text == " little")
    precondition(article.undo() == .init(delete: 7))
    precondition(article.insert(["delicious"]).text == " delicious")
    _ = article.tap("a")
    _ = article.tap("space")
    precondition(article.sentence == ["a", "delicious", "a"])
    precondition(article.insert(["cake"]).text == "cake")
    var phrase = SwipeEntry()
    _ = phrase.insert(["sand", "cake"])
    _ = phrase.choose("cake")
    for key in ["f", "o", "r", "space"] { _ = phrase.tap(key) }
    precondition(phrase.sentence == ["cake", "for"])
    _ = phrase.insert(["dessert"])
    _ = phrase.undo()
    precondition(phrase.sentence == ["cake", "for"])
    _ = phrase.tap(".")
    precondition(phrase.sentence.isEmpty)
    for i in 0..<12 { _ = phrase.insert(["word\(i)"]) }
    precondition(phrase.sentence.count == 8 && phrase.sentence.first == "word4")
    if NLEmbedding.wordEmbedding(for: .english) != nil {
        let path = "desert".map { keys[$0]! }
        for (topic, expected) in [("chocolate cake", "dessert"), ("sand dunes", "desert")] {
            let sentence = topic.split(separator: " ").map(String.init) + ["in", "the"]
            let choices = english.matches(path, keys: frames, previous: "the", sentence: sentence)
            print(topic, choices)
            precondition(choices.first == expected)
        }
    }
    var entry = SwipeEntry()
    precondition(entry.insert(["go"]).text == "go")
    precondition(entry.insert(["to", "too"]).text == " to")
    precondition(entry.choose("too") == .init(text: "o"))
    precondition(entry.choose("to") == .init(delete: 1))
    precondition(entry.undo() == .init(delete: 3))
    precondition(entry.choices.isEmpty)
    precondition(entry.insert(["hello"]).text == " hello")
    precondition(entry.tap("a"))
    precondition(!entry.tap("b"))
    precondition(entry.insert(["world"]).text == "world")
    precondition(!entry.tap(","))
    precondition(entry.insert(["yes"]).text == " yes")
    precondition(!entry.tap("space"))
    precondition(entry.context == "yes")
    precondition(entry.insert(["no"]).text == "no")
    precondition(entry.undo() == .init(delete: 2))
    print("Swipe correction and spacing passed")
}

do {
    var speech = LiveTranscript()
    precondition(speech.tick("Hello their") == "")
    precondition(speech.tick("Hello there") == "Hello")
    precondition(speech.pressEnter("Hello there") == " there")
    precondition(speech.tick("Hello there.") == "")
    precondition(speech.flush("Hello there. Next line") == "Next line")
    precondition(speech.flush("Hello there. Next line") == "")
    print("Live dictation, corrections and Return passed")
}

do {
    let schedule = IdleSchedule(saver: 120, off: 600)
    precondition(schedule.mode(after: 119) == .desktop)
    precondition(schedule.mode(after: 120) == .screensaver)
    precondition(schedule.next(after: 120) == 480)
    precondition(schedule.mode(after: 600) == .black && schedule.next(after: 600) == nil)
    for saver in [0, 30, 60] {
        let earlyOff = IdleSchedule(saver: saver, off: 30)
        precondition(earlyOff.next(after: 0) == 30)
        precondition(earlyOff.mode(after: 30) == .black && earlyOff.next(after: 30) == nil)
    }
    let continuous = IdleSchedule(saver: 15, off: 0)
    precondition(continuous.mode(after: 600) == .screensaver && continuous.next(after: 600) == nil)
    precondition(IdleSchedule(saver: 0, off: 0).next(after: 0) == nil)
    print("Idle schedule checks passed")
}

for fingers in [3, 4] {
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: -52, y: 6)) == .right)
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: 35, y: 3)) == .left)
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: 5, y: -38)) == .overview)
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: -2, y: 41)) == .windows)
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: 9, y: 4)) == nil)
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: -40, y: 44)) == nil)
}
for fingers in [1, 2, 5] {
    precondition(MacAction.swipe(fingers: fingers, delta: CGPoint(x: 55, y: 0)) == nil)
}
print("Mac swipe direction and threshold checks passed")

do {
    let host = "studio.example.ts.net"
    let inventory = HostDirectory(source: host, computers: [
        host: "100.64.0.1", "book.example.ts.net": "100.127.255.254",
        "bad.example.ts.net": "127.0.0.1", "proxy.example.ts.net": "100.128.0.1",
        "bad.other.ts.net": "100.100.1.2", "https://alias.example.ts.net": "100.70.2.1",
        "admin.example.ts.net": "100.100.1.1:80", "evil.example.ts.net": "100.63.255.255"
    ])
    precondition(inventory.validated(for: host).count == 2)
    precondition(inventory.validated(for: "other.example.ts.net").isEmpty)
    let data = Data(#"{"name":"Studio","service":"laptop-host"}"#.utf8)
    precondition(DiscoveredHost(host: host, ip: nil, data: data)?.name == "Studio")
    let unrelated = Data(#"{"name":"Other","service":"other"}"#.utf8)
    precondition(DiscoveredHost(host: host, ip: nil, data: unrelated) == nil)
    precondition(DiscoveredHost(host: host, ip: nil, data: Data()) == nil)
    print("Directory and Laptop Host service identity checks passed")
}

precondition(DockVisibility.legacyDefault(nil) == .always)
precondition(DockVisibility.legacyDefault(true) == .always)
precondition(DockVisibility.legacyDefault(false) == .never)
for folded in [true, false] {
    precondition(DockVisibility.always.showsDock(laptop: folded))
    precondition(DockVisibility.laptopOnly.showsDock(laptop: folded) == folded)
    precondition(!DockVisibility.never.showsDock(laptop: folded))
}
print("Dock visibility modes and previous preference migration passed")

do {
    let window = CGSize(width: 750, height: 820)
    for size in [window, CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)] {
        let single = ReconnectPanel(layout: FoldLayout(size: size, division: nil, clockwise: true))
        precondition(single.frame == CGRect(origin: .zero, size: size))
        precondition(!single.squareTop && !single.squareLeft && !single.squareBottom && !single.squareRight)
    }
    let across = CGRect(x: 0, y: 395, width: 750, height: 14)
    let upright = CGRect(x: 345, y: 0, width: 12, height: 820)
    for clockwise in [false, true] {
        let row = ReconnectPanel(layout: FoldLayout(size: window, division: across, clockwise: clockwise))
        precondition(row.frame == CGRect(x: 0, y: 0, width: 750, height: 395))
        precondition(row.squareBottom && !row.squareTop && !row.squareLeft && !row.squareRight)
        let column = ReconnectPanel(layout: FoldLayout(size: window, division: upright, clockwise: clockwise))
        precondition(column.frame == CGRect(x: clockwise ? 357 : 0, y: 0, width: clockwise ? 393 : 345, height: 820))
        precondition(column.squareLeft == clockwise && column.squareRight != clockwise)
        precondition(!column.squareTop && !column.squareBottom && !column.frame.intersects(upright))
    }
    print("Reconnect glow layouts and hinge-facing square corners passed")
}

let foldedWindow = CGSize(width: 750, height: 820)
for clockwise in [true, false] {
    let division = CGRect(x: 351, y: 0, width: 14, height: 820)
    let layout = FoldLayout(size: foldedWindow, division: division, clockwise: clockwise)
    precondition(layout.size == CGSize(width: 820, height: 750))
    precondition(layout.degrees == (clockwise ? 90 : -90))
    precondition(layout.hinge == CGRect(x: 0, y: clockwise ? 385 : 351, width: 820, height: 14))
    let horizontal = FoldLayout(size: layout.size, division: layout.hinge, clockwise: clockwise)
    precondition(horizontal.degrees == 0 && horizontal.hinge == layout.hinge)
    let flat = FoldLayout(size: foldedWindow, division: nil, clockwise: clockwise)
    precondition(flat.degrees == 0 && flat.hinge == nil && flat.size == foldedWindow)
    precondition(flat.lowerDeck(available: 600, dock: true, sideBySide: false).dock == 0)
    for folded in [layout, horizontal] {
        let top = folded.hinge!.maxY
        let full = folded.lowerDeck(available: folded.size.height, dock: true, sideBySide: true)
        precondition(full.dock == 64 && full.toolbar == 0 && full.controls == folded.size.height - top - 64)
        for room in [0, 40, 84, 90, 108, 149, 150, 213, 214, 320] {
            for enabled in [true, false] {
                let deck = folded.lowerDeck(available: top + CGFloat(room), dock: enabled, sideBySide: false)
                precondition(deck.dock + deck.controls + deck.toolbar == CGFloat(room))
                precondition(deck.controls >= min(44, CGFloat(room)))
                precondition((deck.dock > 0) == (enabled && room >= 84))
                precondition(deck.compact == (deck.toolbar == 0))
            }
        }
    }
}
print("Fold orientation, Dock, keyboard and trackpad layout checks passed")

do {
    var viewport = DesktopViewport()
    let screen = CGRect(x: 0, y: 0, width: 400, height: 300)
    let video = CGSize(width: 1600, height: 900)
    func frame() -> CGRect { viewport.frame(in: screen, source: video) }
    let fit = frame()
    precondition(fit == CGRect(x: 0, y: 37.5, width: 400, height: 225))
    let anchor = CGPoint(x: 120, y: 140)
    let moved = CGPoint(x: 130, y: 160)
    viewport.pinch(from: anchor, to: moved, scale: 2, frame: fit, bounds: screen)
    let enlarged = frame()
    let suite = "viewport-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    viewport.save(for: "one", defaults: defaults)
    precondition(DesktopViewport.saved(for: "two", defaults: defaults) == nil)
    var resumed = DesktopViewport.saved(for: "one", defaults: defaults)!
    precondition(resumed.frame(in: screen, source: video) == enlarged)
    precondition(resumed.frame(in: screen, source: CGSize(width: 800, height: 450)) == enlarged)
    DesktopViewport().save(for: "two", defaults: defaults)
    precondition(DesktopViewport.saved(for: "two", defaults: defaults)?.zoom == 1)
    DesktopViewport.forget("one", defaults: defaults)
    precondition(DesktopViewport.saved(for: "one", defaults: defaults) == nil)
    print("Per-Mac viewport restoration, reset and forgetting passed")
    precondition(abs(enlarged.minX + 2 * anchor.x - moved.x) < 0.001)
    precondition(abs(enlarged.minY + 2 * (anchor.y - fit.minY) - moved.y) < 0.001)
    precondition(viewport.frame(in: screen, source: CGSize(width: 800, height: 450)) == enlarged)
    viewport.pinch(from: .zero, to: CGPoint(x: 900, y: 900), scale: 1, frame: enlarged, bounds: screen)
    let edge = frame()
    precondition(edge.origin == .zero)
    viewport.pinch(from: anchor, to: anchor, scale: 100, frame: edge, bounds: screen)
    let maximum = frame()
    precondition(maximum.width == 8 * fit.width)
    viewport.pinch(from: moved, to: anchor, scale: 0.01, frame: maximum, bounds: screen)
    precondition(frame() == fit)
    for visible: CGFloat in [1, 0.98, 0.90, 0.899, 0.75] {
        viewport.setFocus(CGPoint(x: 0.48, y: 0.51), zoom: 1 / visible)
        let prior = viewport.center
        viewport.finishPinch()
        if visible >= 0.90 {
            precondition(viewport.zoom == 1 && viewport.center == CGPoint(x: 0.5, y: 0.5))
            precondition(frame() == fit)
        } else {
            precondition(viewport.zoom == 1 / visible && viewport.center == prior)
        }
    }
    viewport = DesktopViewport()
    for _ in 0..<3 {
        let previous = frame()
        viewport.pinch(from: anchor, to: anchor, scale: 1.05, frame: previous, bounds: screen)
    }
    viewport.finishPinch()
    precondition(viewport.zoom > 1.15)
    print("Desktop pinch, 90% fit snapping and pan checks passed")
}

do {
    let phone = CGRect(x: 0, y: 0, width: 402, height: 874)
    let keyboard = CGRect(x: 0, y: 538, width: 402, height: 336)
    precondition(ActionsKeyboard.overlap(frame: keyboard, bounds: phone) == 336)
    precondition(ActionsKeyboard.overlap(frame: keyboard.offsetBy(dx: 0, dy: 336), bounds: phone) == 0)
    precondition(ActionsKeyboard.overlap(frame: keyboard.offsetBy(dx: 0, dy: -90), bounds: phone) == 0)
    let landscape = CGRect(x: 0, y: 0, width: 874, height: 402)
    let rotated = CGRect(x: 0, y: 193, width: 874, height: 209)
    precondition(ActionsKeyboard.overlap(frame: rotated, bounds: landscape) == 209)
    print("Actions keyboard geometry passed")
}

precondition(LaptopInstruction("  TYPE Hello, world!\n") == .type("Hello, world!"))
precondition(LaptopInstruction("Type: Hi 🌍") == .type("Hi 🌍"))
precondition(LaptopInstruction("type") == .invalid)
precondition(LaptopInstruction("type \n") == .invalid)
precondition(LaptopInstruction("type one\ntwo") == .invalid)
precondition(LaptopInstruction("typewriter") == .task("typewriter"))
precondition(LaptopInstruction("Open Notes") == .task("Open Notes"))
precondition(LaptopInstruction(String(repeating: "x", count: 4097)) == .invalid)
print("Siri instruction routing passed")

for phrase in ["Tell Laptop Mode to type hello there", "Laptop Mode, type hello there",
               "Hey Siri, tell Laptop Mode to type hello there", "Siri, Laptop Mode type: hello there",
               "Laptop mode to type hello there", "Tell laptop mode type hello there"] {
    precondition(LaptopInstruction(phrase) == .type("hello there"), phrase)
}
precondition(LaptopInstruction("Tell Laptop Mode to type.") == .invalid)
precondition(LaptopInstruction("Laptop Mode, type: Type A, then B!") == .type("Type A, then B!"))
precondition(LaptopInstruction("type Laptop Mode, type hello") == .type("Laptop Mode, type hello"))
precondition(LaptopInstruction("Show me how to type hello") == .task("Show me how to type hello"))
print("Single-utterance Laptop Mode commands passed")

do {
    for height: CGFloat in [180, 260, 380, 600] {
        let gain = TrackpadScroll.gain(macHeight: 1080, surfaceHeight: height, displayedHeight: nil, speed: 1)
        var scroll = TrackpadScroll()
        var travelled: CGFloat = 0
        for _ in 0..<120 {
            for p in scroll.packets(for: CGPoint(x: 0, y: -height * 0.85 / 120), gain: gain) {
                travelled += p.y
                precondition(p.x == 0)
            }
        }
        precondition(travelled == 1080)
    }
    let fit = TrackpadScroll.gain(macHeight: 1080, surfaceHeight: 720, displayedHeight: 270, speed: 1)
    let zoom = TrackpadScroll.gain(macHeight: 1080, surfaceHeight: 720, displayedHeight: 540, speed: 1)
    precondition(fit == 4 && zoom == 2)
    var scroll = TrackpadScroll()
    let pieces = scroll.packets(for: CGPoint(x: -205, y: 270), gain: fit)
    precondition(pieces.allSatisfy { abs($0.x) <= 300 && abs($0.y) <= 300 })
    precondition(pieces.reduce(0) { $0 + $1.x } == 820)
    precondition(pieces.reduce(0) { $0 + $1.y } == -1080)
    precondition(scroll.packets(for: .zero, gain: fit).isEmpty)
    print("Trackpad travel, precision, zoom, horizontal and fast scroll checks passed")
}

do {
    let left = CGPoint(x: 30, y: 320), right = CGPoint(x: 110, y: 320)
    var gesture = DesktopGesture(left, right)
    precondition(gesture.move(CGPoint(x: 29, y: 317), CGPoint(x: 111, y: 317)) == .pending)
    var distance: CGFloat = 0
    for i in 1...50 {
        let drift = CGFloat(i) * 0.5
        let y = 320 - CGFloat(i) * 5
        let a = CGPoint(x: 30 - drift, y: y), b = CGPoint(x: 110 + drift, y: y)
        let motion = gesture.move(b, a)
        if i == 1 { precondition(motion == .pending); continue }
        guard case .scroll(let delta) = motion else { fatalError("Spacing drift stole a scroll") }
        distance -= delta.y
    }
    precondition(distance == 250)
    var pinch = DesktopGesture(left, right)
    precondition(pinch.move(left, CGPoint(x: 130, y: 320)) ==
        .zoom(from: CGPoint(x: 70, y: 320), to: CGPoint(x: 80, y: 320), scale: 1.25))
    guard case .zoom(_, _, let scale) = pinch.move(CGPoint(x: 30, y: 210), CGPoint(x: 110, y: 210))
    else { fatalError("Moving pinch turned into a scroll") }
    precondition(scale == 0.8)
    var horizontal = DesktopGesture(left, right)
    precondition(horizontal.move(CGPoint(x: 43, y: 320), CGPoint(x: 125, y: 320)) ==
        .scroll(CGPoint(x: 14, y: 0)))
    print("Desktop scroll drift, direction, pinch anchoring and gesture locking passed")
}
