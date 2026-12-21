import Foundation

let text = try! String(contentsOfFile: "ios/Duo/English.txt", encoding: .utf8)
let start = Date()
let matcher = SwipeMatcher(
  text: text,
  continuations: try! String(contentsOfFile: "ios/Duo/english-next-words.txt", encoding: .utf8))
var keys = [Character: CGPoint]()
for (i, row) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
  for (j, l) in row.enumerated() { keys[l] = CGPoint(x: Double(j) + [0.5, 1, 2][i], y: Double(i)) }
}
let frames = keys.reduce(into: [String: CGRect]()) {
  $0[String($1.key)] = CGRect(x: $1.value.x - 0.45, y: $1.value.y - 0.45, width: 0.9, height: 0.9)
}
let compact = frames.mapValues {
    CGRect(x: $0.midX * 29 - 12, y: $0.midY * 52 - 23, width: 24, height: 46)
}
// Replay normalized QWERTY traces from sample.py. One rank per line, zero for a miss.
if CommandLine.arguments.dropFirst().first == "--replay" {
    while let line = readLine() {
        let fields = line.split(separator: " ")
        precondition(fields.count >= 8 && (fields.count - 2) % 3 == 0)
        let points = stride(from: 2, to: fields.count, by: 3).map { index -> CGPoint in
            let x = Double(fields[index])!
            let y = Double(fields[index + 1])!
            return CGPoint(x: x * 290, y: (y * 3 - 0.5) * 52)
        }
        let sentence = fields[1] == "-" ? [] : fields[1].split(separator: ",").map(String.init)
        let choices = matcher.matches(points, keys: compact, previous: sentence.last ?? "", sentence: sentence)
        print(choices.firstIndex(of: String(fields[0])).map { $0 + 1 } ?? 0)
    }
    exit(0)
}
print("init", Date().timeIntervalSince(start))
// Use the correct previous word to isolate ranking from earlier mistakes.
let phrases = try! String(contentsOfFile: "ios/Tests/SwipeBenchmark/phrases.txt", encoding: .utf8)
  .split(whereSeparator: { $0.isNewline }).flatMap { row -> [(String, String)] in
    let words = row.split(separator: " ").map(String.init)
    return Array(zip(words, words.dropFirst())).filter { $1.count > 1 }
  }
let count = phrases.count * 5
for mode in [0, 1, 2] {
  let began = Date()
  var hit = 0
  var top = 0
  var misses = [String]()
  for n in 0..<count {
    let (prev, w) = phrases[n % phrases.count]
    let centers = w.map { keys[$0]! }
    let a: [CGPoint] = centers.enumerated().map { i, p -> CGPoint in
      let t = Double(n * 7 + i * 3)
      let u = centers[max(0, i - 1)]
      let v = centers[min(i + 1, centers.count - 1)]
      let m = i == 0 || i == centers.count - 1 ? 0 : 0.09
      let x = p.x + min(0.4, max(-0.4, m * (u.x + v.x - 2 * p.x)))
      let y = p.y + m * (u.y + v.y - 2 * p.y)
      let scale = [0.0, 0.38, 0.6][mode]
      return CGPoint(
        x: x + scale * sin(t * 0.83) + scale * 0.5 * cos(Double(n)),
        y: y + 0.7 * scale * cos(t * 0.63) + 0.35 * scale * sin(Double(n)))
    }
    var points = [a[0]]
    for (u, v) in zip(a, a.dropFirst()) {
      for j in 1...5 {
        let t = Double(j) / 5
        points.append(CGPoint(x: u.x + (v.x - u.x) * t, y: u.y + (v.y - u.y) * t))
      }
    }
    let raw: [CGPoint] = points
    for j in 1..<(points.count - 1) {
      points[j].x = raw[j].x * 0.5 + (raw[j - 1].x + raw[j + 1].x) * 0.25
      points[j].y = raw[j].y * 0.5 + (raw[j - 1].y + raw[j + 1].y) * 0.25
    }
    let got = matcher.matches(points, keys: frames, previous: prev)
    if got.first == String(w) {
      hit += 1
    } else if misses.count < 10 {
      misses.append("\(w)/\(got.first ?? "-")")
    }
    if got.contains(String(w)) { top += 1 }
  }
  print(
    "Noise level \(mode), first \(hit)/\(count), top three \(top)/\(count), ms per swipe",
    Date().timeIntervalSince(began) * 1000 / Double(count), misses.joined(separator: " "))
}

// Separate stress test: uneven timing, sparse samples, clipped turns and
// release drift. No previous word is supplied. Match the narrow key layout.
let vocabulary = text.split(whereSeparator: \.isNewline).prefix(6000)
    .filter { $0.count >= 3 && $0.allSatisfy { keys[$0] != nil } }
var first = 0, inThree = 0
let trials = 1800
for n in 0..<trials {
    let word = vocabulary[(n * 401) % vocabulary.count]
    let line = word.map { keys[$0]! }
    let seed = Double(n) * 1.17
    var trace: [CGPoint] = []
    for (i,p) in line.enumerated() {
        let a = line[max(0,i-1)], b = line[min(line.count-1,i+1)]
        let t = seed + Double(i)*2.21
        let bend = i == 0 || i == line.count-1 ? 0 : 0.13 + 0.08 * sin(t)
        let x = p.x + min(0.72,max(-0.72,bend*(a.x+b.x-2*p.x))) + 0.38*sin(t*1.71) + 0.32*cos(seed)
        let y = p.y + bend*(a.y+b.y-2*p.y) + 0.26*cos(t*1.32) + 0.17*sin(seed)
        let target = CGPoint(x:x*29,y:y*52)
        if let start = trace.last {
            let count = 1 + (i+n)%4
            for j in 1..<count {
                let f = CGFloat(j)/CGFloat(count)
                trace.append(CGPoint(x:start.x + f*(target.x-start.x),y:start.y + f*(target.y-start.y)))
            }
        }
        trace.append(target)
    }
    trace.append(CGPoint(x:trace.last!.x + 13*sin(seed), y:trace.last!.y + 16*cos(seed)))
    let result = matcher.matches(trace,keys:compact)
    if result.first == String(word) { first += 1 }
    if result.contains(String(word)) { inThree += 1 }
}
print("Compact fast swipes: first \(first)/\(trials), top three \(inThree)/\(trials)")
