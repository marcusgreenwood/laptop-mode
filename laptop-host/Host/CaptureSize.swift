enum CaptureSize {
  static func limit(requested: Int, high: Bool, detail: Bool) -> Int {
    let automatic = detail ? 3840 : 2560
    let cap = [1280, 1920, 2560, 3840].contains(requested) ? requested : automatic
    return high ? cap : min(cap, 1440)
  }

  static func dimensions(width: Int, height: Int, scale: Double, limit: Int) -> (Int, Int) {
    let factor = min(scale, Double(limit) / Double(max(width, height)))
    func even(_ n: Int) -> Int { max(2, Int((Double(n) * factor / 2).rounded()) * 2) }
    return (even(width), even(height))
  }
}
