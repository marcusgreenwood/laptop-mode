@main enum AdaptiveTests {
  static func main() {
    var pacing = IdlePacing()
    for _ in 0..<3 { pacing.sample(changes:0) }
    precondition(!pacing.idle)
    pacing.sample(changes:1)
    precondition(pacing.idle)
    pacing.activity()
    precondition(!pacing.idle)
    for _ in 0..<4 { pacing.sample(changes:0) }
    pacing.sample(changes:12)
    precondition(!pacing.idle)
    var policy = AdaptiveVideo()
    func unchanged(_ count: Int, _ source: Int, _ fps: Int) {
      for _ in 0..<count { precondition(policy.sample(captured: source, displayed: fps) == nil) }
    }
    unchanged(30, 0, 0)
    unchanged(30, 24, 24)
    unchanged(1, 60, 0)
    unchanged(1, 60, 57)
    unchanged(1, 60, 12)
    policy.resetSamples()
    unchanged(1, 60, 12)
    precondition(policy.sample(captured: 60, displayed: 12) == true)
    unchanged(20, 30, 12)
    unchanged(7, 30, 29)
    precondition(policy.sample(captured: 30, displayed: 28) == false)
    unchanged(1, 50, 0)
    precondition(policy.sample(captured: 50, displayed: 0) == true)
    unchanged(15, 0, 0)
    precondition(policy.sample(captured: 0, displayed: 0) == false)
    print("Idle, transient loss, fallback, recovery and backoff passed")
  }
}
