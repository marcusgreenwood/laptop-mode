import AppKit

// Deterministic moving content. No screenshots, global input, or disk writes.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let bounds = NSScreen.screens[0].visibleFrame
let width = min(bounds.width * 0.74, 860)
let height = min(bounds.height * 0.68, 520)
let window = NSWindow(
  contentRect: NSRect(
    x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height),
  styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Laptop Lab  •  Moving video target  •  Closes automatically"
window.isReleasedWhenClosed = false
let view = window.contentView!
view.wantsLayer = true
let canvas = view.layer!
canvas.backgroundColor = NSColor(calibratedRed: 0.1, green: 0.08, blue: 0.22, alpha: 1).cgColor
canvas.masksToBounds = true
for i in 0..<16 {
  let hue = CGFloat(i) / 42 + 0.52
  let stripe = CAGradientLayer()
  stripe.colors = [
    NSColor(calibratedHue: hue, saturation: 0.7, brightness: 1, alpha: 1).cgColor,
    NSColor.systemPink.cgColor,
  ]
  stripe.startPoint = CGPoint(x: 0, y: 0.5)
  stripe.endPoint = CGPoint(x: 1, y: 0.5)
  stripe.frame = CGRect(
    x: 0, y: height * CGFloat(i) / 16 + 2, width: width * 0.45, height: height / 16 - 4)
  stripe.cornerRadius = height / 40
  canvas.addSublayer(stripe)
  let wave = CABasicAnimation(keyPath: "position.x")
  wave.fromValue = width * 0.24
  wave.toValue = width * 0.76
  wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
  wave.autoreverses = true
  wave.duration = 1
  wave.repeatCount = .infinity
  wave.timeOffset = Double(i) * 0.09
  stripe.add(wave, forKey: "move")
}
if CommandLine.arguments.contains("--scroll") {
  let page = CALayer()
  page.frame = CGRect(x: 0,y:0,width:width,height:height*4)
  for i in 0..<Int(height*4/26) {
    let label = CATextLayer()
    label.frame = CGRect(x: 12, y: CGFloat(i*26), width: width-20,height:24)
    label.fontSize = 16
    label.contentsScale = 2
    label.string = "    \(i)    Laptop Mode      Capture → H.264 → Tailscale → Decode      \(i * 17)     Retina desktop"
    page.addSublayer(label)
  }
  let scroll = CABasicAnimation(keyPath:"position.y")
  scroll.fromValue = height*2
  scroll.toValue = -height
  scroll.duration = 2.8
  scroll.repeatCount = .infinity
  scroll.autoreverses = true
  page.add(scroll,forKey:"scroll")
  canvas.addSublayer(page)
}
window.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + 115) { app.terminate(nil) }
app.run()
