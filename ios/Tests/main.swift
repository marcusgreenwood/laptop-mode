import CoreGraphics
import Foundation

for address in ["Mac.tail123.ts.net", " https://mac.tail123.ts.net:7443/ ", "mac.tail123.ts.net/"] {
    precondition(Endpoint.parse(address)?.absoluteString == "https://mac.tail123.ts.net:7443/")
}
for bad in [
    "", "http://mac.tail123.ts.net", "mac.tail123.ts.net:443", "https://mac.tail123.ts.net@evil.com",
    "mac.tail123.ts.net.evil.com", "mac.tail123.ts.net/?secret", "user@mac.tail123.ts.net",
    "mac.tail123.ts.net/other", "100.64.0.1", "mac.ts.net", "mac-.tail.ts.net", "mac.tail.ts.net#x",
] {
    precondition(Endpoint.parse(bad) == nil, bad)
}
print("Endpoint checks passed")

let origin = Endpoint.parse("mac.tail123.ts.net")!
precondition(Endpoint.isViewer(origin, for: origin))
precondition(Endpoint.isViewer(origin.appendingPathComponent("display/main"), for: origin))
for page in ["http://mac.tail123.ts.net:7443/display/main", "https://mac.tail123.ts.net/display/main",
             "https://other.tail123.ts.net:7443/display/main", "https://mac.tail123.ts.net:7443/api/status"] {
    precondition(!Endpoint.isViewer(URL(string: page), for: origin))
}
print("Viewer origin checks passed")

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
    precondition(schedule.mode(after: 120) == .toasters)
    precondition(schedule.next(after: 120) == 480)
    precondition(schedule.mode(after: 600) == .black && schedule.next(after: 600) == nil)
    for saver in [0, 30, 60] {
        let earlyOff = IdleSchedule(saver: saver, off: 30)
        precondition(earlyOff.next(after: 0) == 30)
        precondition(earlyOff.mode(after: 30) == .black && earlyOff.next(after: 30) == nil)
    }
    let continuous = IdleSchedule(saver: 15, off: 0)
    precondition(continuous.mode(after: 600) == .toasters && continuous.next(after: 600) == nil)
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
    let data = Data(#"{"name":"Studio","service":"tailremote"}"#.utf8)
    precondition(DiscoveredHost(host: host, ip: nil, data: data)?.name == "Studio")
    let unrelated = Data(#"{"name":"Other","service":"other"}"#.utf8)
    precondition(DiscoveredHost(host: host, ip: nil, data: unrelated) == nil)
    precondition(DiscoveredHost(host: host, ip: nil, data: Data()) == nil)
    print("Directory and TailRemote service identity checks passed")
}
