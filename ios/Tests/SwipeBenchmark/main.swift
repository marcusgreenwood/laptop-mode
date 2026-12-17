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
