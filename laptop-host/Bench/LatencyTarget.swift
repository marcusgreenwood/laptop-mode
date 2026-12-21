import AppKit
import QuartzCore

// A reversible pointer target. Log only marker IDs and monotonic times.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let bounds = NSScreen.screens[0].frame
let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
window.level = .floating
window.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.14, alpha: 1)
window.isReleasedWhenClosed = false
let content = window.contentView!
content.wantsLayer = true
let canvas = content.layer!
func label(_ title: String, y: Double, size: Double) {
  let t = CATextLayer()
  t.contentsScale = 2
  t.string = title
  t.fontSize = size
  t.alignmentMode = .center
  t.frame = CGRect(x: 0, y: bounds.height * y, width: bounds.width, height: size * 1.5)
  canvas.addSublayer(t)
}
label("Laptop Mode   /   Pointer latency", y: 0.80, size: 26)
label("Automatic test in progress    •    Please leave the pointer still", y: 0.14, size: 16)
let bars: [CALayer] = (0..<12).map { i in
  let b = CALayer()
  b.frame = CGRect(
    x: bounds.width * (0.203 + 0.05 * Double(i)), y: bounds.height * 0.63,
    width: bounds.width * 0.044, height: bounds.height * 0.10)
  b.cornerRadius = 6
  canvas.addSublayer(b)
  return b
}
let line = CALayer()
line.backgroundColor = NSColor.systemBlue.cgColor
line.frame = CGRect(
  x: bounds.width * 0.25, y: bounds.height * 0.40, width: bounds.width * 0.5, height: 3)
canvas.addSublayer(line)
if CommandLine.arguments.contains("--motion") {
  let anim = CABasicAnimation(keyPath: "position.x")
  anim.fromValue = bounds.width * 0.35
  anim.toValue = bounds.width * 0.65
  anim.duration = 1
  anim.autoreverses = true
  anim.repeatCount = .infinity
  line.add(anim, forKey: "move")
}
let start = CGEvent(source: nil)!.location
let middle = CGPoint(x: bounds.midX, y: bounds.midY)
var last = middle
var id = 0
func mark() {
  let t = CACurrentMediaTime()
  CATransaction.begin()
  CATransaction.setDisableActions(true)
  for (i, b) in bars.enumerated() {
    let white = i == 0 || i == 11 || ((2...9).contains(i) && id & (1 << (i - 2)) != 0)
    b.backgroundColor = (white ? NSColor.white : NSColor.black).cgColor
  }
  CATransaction.commit()
  print(id, t)
  fflush(stdout)
}
window.orderFrontRegardless()
CGWarpMouseCursorPosition(middle)
mark()
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 0.1, repeating: .milliseconds(1), leeway: .microseconds(150))
timer.setEventHandler {
  guard let here = CGEvent(source: nil)?.location else { return }
  if hypot(here.x - last.x, here.y - last.y) >= 2 {
    last = here
    id = (id + 1) % 256
    mark()
  }
}
timer.resume()
let done = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
func finish() {
  timer.cancel()
  window.orderOut(nil)
  CGWarpMouseCursorPosition(start)
  app.terminate(nil)
}
done.setEventHandler { finish() }
done.resume()
DispatchQueue.main.asyncAfter(deadline: .now() + 150) { finish() }
app.run()
