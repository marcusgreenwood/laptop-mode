/// One sample per second. Only count missing frames when the desktop produced
/// enough changes to measure playback. An idle desktop can safely return to HD.
struct AdaptiveVideo {
  private var poor = 0
  private var stable = 0
  private var recovery = 8
  private var hdSeconds = 30
  private(set) var reduced = false

  mutating func resetSamples() {
    poor = 0
    stable = 0
  }

  mutating func sample(captured: Int, displayed: Int) -> Bool? {
    let expected = min(captured, reduced ? 30 : 60)
    if reduced {
      let healthy = expected < 6 || displayed * 5 >= expected * 4
      stable = healthy ? stable + 1 : 0
      guard stable >= recovery else { return nil }
      hdSeconds = 0
      reduced = false
    } else {
      hdSeconds += 1
      let slow = expected >= 12 && displayed < 40 && displayed * 10 < expected * 7
      poor = slow ? poor + 1 : 0
      guard poor >= 2 else { return nil }
      // If a probe quickly overloads the connection again, wait longer.
      recovery = hdSeconds < 25 ? min(60, recovery * 2) : 8
      reduced = true
    }
    stable = 0
    poor = 0
    return reduced
  }
}

struct IdlePacing {
  private var quiet = 0
  private(set) var idle = false
  mutating func activity() {
    quiet = 0
    idle = false
  }
  mutating func sample(changes: Int) {
    if changes > 2 {
      activity()
      return
    }
    quiet += 1
    idle = quiet >= 4
  }
}
