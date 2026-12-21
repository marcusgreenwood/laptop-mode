import Foundation

@main enum ReplyTests {
  static func main() {
    func reply(_ before: [String], _ after: [String], _ prompt: String = "hello there") -> String {
      ReplyDifference.extract(before: before, after: after, prompt: prompt)
    }
    let old = ["Earlier conversation", "Unchanged toolbar"]
    precondition(reply(old, old) == "")
    precondition(reply(old, old + ["Hello there!", "The train leaves at noon."]) == "The train leaves at noon.")
    precondition(reply(old, ["Older text", "hello", "there", "Here is your answer", "Copy"]) == "Here is your answer")
    precondition(reply(old, ["Earlier", "conversation", "Unchanged toolbar", "New reply"]) == "New reply")
    precondition(reply(old, ["hello there", "42"]) == "42")
    precondition(reply([], ["unrelated material"]) == "")
    precondition(reply([], ["hello there", "Answer"]) == "Answer")
    precondition(reply(old, old + ["hello there", "Thinking…"]) == "")
    precondition(reply(old, ["hello there", "✅  All done! 👩🏽‍💻", "• Café   at noon ✓", "◻️"]) == "All done!\nCafé at noon")
    precondition(reply(old, ["\u{E001}Hello there", "Te\u{FFFD}st\u{200B} reply \u{FFFC}"]) == "Test reply")
    precondition(reply(old, ["1️⃣ First", "go🚂now", "Done ❤️!"]) == "1 First\ngo now\nDone!")
    let useful = "你好, café — £4.50 + 5% ≤ €10. C++ #1 * https://a.b/x?q=1&k=2"
    precondition(reply(old, [useful]) == useful)
    var icons = ReplyStability()
    for (index, icon) in ["✓", "✅", "★"].enumerated() {
      let result = icons.observe(reply(old, ["Finished " + icon]), generating: false)
      precondition(result == (index == 2 ? "Finished" : nil))
    }
    var stream = ReplyStability()
    for _ in 0..<5 { precondition(stream.observe("", generating: false) == nil) }
    for part in ["The", "The train", "The train", "The train leaves"] {
      precondition(stream.observe(part, generating: false) == nil)
    }
    for _ in 0..<8 { precondition(stream.observe("The train leaves", generating: true) == nil) }
    let answer = "The train leaves at noon."
    precondition(stream.observe(answer, generating: false) == nil)
    precondition(stream.observe(answer, generating: false) == nil)
    precondition(stream.observe("", generating: false) == nil)
    precondition(stream.observe(answer, generating: false) == nil)
    precondition(stream.observe(answer, generating: false) == nil)
    precondition(stream.observe(answer, generating: false) == answer)
    let long = String(repeating: "x", count: 4000)
    for i in 1...4 { precondition(stream.observe(long + String(i), generating: false) == nil) }
    print("OCR filtering, delayed start, streaming, pauses and completion passed")
  }
}
