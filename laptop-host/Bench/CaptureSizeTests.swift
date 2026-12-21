@main enum CaptureSizeTests {
  static func main() {
    let size = CaptureSize.dimensions
    let cap = CaptureSize.limit
    precondition(cap(0, true, true) == 3840 && cap(-1, true, false) == 2560)
    precondition(cap(3840, false, false) == 1440 && cap(1280, false, true) == 1280)
    precondition(size(1920, 1080, 1, cap(1280, true, true)) == (1280, 720))
    precondition(size(1920, 1080, 1, cap(3840, true, false)) == (1920, 1080))
    precondition(size(1080, 724, 2, 2560) == (2160, 1448))
    precondition(size(1080, 724, 1, 1440) == (1080, 724))
    precondition(size(1920, 1080, 2, 2560) == (2560, 1440))
    precondition(size(1080, 1920, 2, 2560) == (1440, 2560))
    precondition(size(1280, 720, 1, 2560) == (1280, 720))
    precondition(size(1920, 1080, 1, 1440) == (1440, 810))
    print("Retina, reduced, portrait and standard capture dimensions passed")
  }
}
