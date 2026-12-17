import SceneKit
import SwiftUI

struct FlyingToasters: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        let sky = NightFlight()
        view.scene = sky
        view.pointOfView = sky.cameraNode
        view.preferredFramesPerSecond = 30
        view.antialiasingMode = .multisampling2X
        view.backgroundColor = .black
        view.isPlaying = true
        return view
    }
    func updateUIView(_ view: SCNView, context: Context) {}
    static func dismantleUIView(_ view: SCNView, coordinator: ()) {
        view.isPlaying = false
        view.scene = nil
    }
}

private final class NightFlight: SCNScene {
    let cameraNode = SCNNode()

    override init() {
        super.init()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.projectionDirection = .vertical
        cameraNode.camera?.fieldOfView = 50
        cameraNode.position.z = 16
        rootNode.addChildNode(cameraNode)
        background.contents = UIColor(red: 0.008, green: 0.014, blue: 0.048, alpha: 1)
        light(.ambient, 0xadb9ee, 430, 0, 0)
        light(.directional, 0xffedd4, 1050, -0.74, -0.58)
        light(.directional, 0x79caff, 1250, 0.45, 2.4)
        light(.directional, 0xff9b60, 330, 0.6, -0.4)

        // A repeating field of stars, staggered in depth behind the flight paths.
        let stars = SCNNode()
        for i in 0..<470 {
            let x = Float((i * 163) % 471) / 471 * 70 - 35
            let y = Float((i * i * 31 + 79 * i) % 967) / 967 * 23 - 11.5
            let r: CGFloat = i % 13 == 0 ? 0.029 : 0.013
            let star = SCNBox(width: r, height: r, length: r, chamferRadius: 0)
            star.firstMaterial?.lightingModel = .constant
            star.firstMaterial?.diffuse.contents = color([0x4769ab, 0xaad9ff, 0x7679b1, 0xffddaa][i % 4])
            let dot = SCNNode(geometry: star)
            dot.position = SCNVector3(x, y, -6)
            stars.addChildNode(dot)
        }
        rootNode.addChildNode(stars.flattenedClone())

        let colors = [0x2fc9bd, 0xf15d43, 0xffb337, 0x609afa, 0x94d4fa]
        for row in 0..<5 {
            let craft = toaster(colors[row])
            let slice = toast()
            let offset = [0.25, 0.83, 0.51, 0.12, 0.69][row]
            for column in 0..<5 {
                let start = CGFloat(column) + offset
                fly(craft.clone(), row, start, bread: false)
                fly(slice.clone(), row, start + 0.51, bread: true)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func fly(_ node: SCNNode, _ row: Int, _ offset: CGFloat, bread: Bool) {
        let speed: CGFloat = [1.12, 1.5, 1.28, 1.65, 1.04][row]
        let depth: Float = [-1, 0.6, 0, 0.8, -1.5][row]
        let phase = offset * 4.3 + CGFloat(row)
        let size: Float = bread ? 0.62 : 0.92
        node.scale = SCNVector3(size, size, size)
        let left = node.childNode(withName: "left", recursively: false)
        let right = node.childNode(withName: "right", recursively: false)
        // Complete whole oscillations per circuit so looping never snaps a wing.
        let period = 50 / speed
        let cycle = 2 * CGFloat.pi / period
        let flight = SCNAction.customAction(duration: period) { craft, time in
            func angle(_ rate: CGFloat) -> CGFloat { (rate / cycle).rounded() * cycle * time + phase }
            let x = (offset * 10 - time * speed + 75).truncatingRemainder(dividingBy: 50) - 25
            let y = CGFloat(2 - row) * 3.3 + 0.29 * sin(angle(1.7)) + 0.58 * sin(x * 0.33)
            craft.position = SCNVector3(Float(x), Float(y), depth)
            if bread {
                craft.eulerAngles = SCNVector3(0.35, Float(angle(0.9)), Float(angle(0.47)))
            } else {
                let beat = Float(sin(angle(5.4)))
                craft.eulerAngles = SCNVector3(0.36 + 0.05 * beat, -0.52, Float(0.09 * sin(angle(1))))
                left?.eulerAngles.z = -0.28 - 0.65 * beat
                right?.eulerAngles.z = 0.28 + 0.65 * beat
            }
        }
        rootNode.addChildNode(node)
        node.runAction(.repeatForever(flight))
    }

    private func color(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    private func light(_ type: SCNLight.LightType, _ tint: Int, _ power: CGFloat, _ x: Float, _ y: Float) {
        let node = SCNNode()
        node.light = SCNLight()
        node.light?.type = type
        node.light?.color = color(tint)
        node.light?.intensity = power
        node.eulerAngles = SCNVector3(x, y, 0)
        rootNode.addChildNode(node)
    }

    @discardableResult
    private func part(_ parent: SCNNode, _ geometry: SCNGeometry, _ tint: Int,
                      _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = color(tint)
        material.specular.contents = UIColor(white: 0.65, alpha: 1)
        material.shininess = 0.6
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(x, y, z)
        parent.addChildNode(node)
        return node
    }

    private func box(_ width: CGFloat, _ height: CGFloat, _ depth: CGFloat, _ radius: CGFloat) -> SCNBox {
        let shape = SCNBox(width: width, height: height, length: depth, chamferRadius: radius)
        shape.chamferSegmentCount = 5
        return shape
    }

    private func toast() -> SCNNode {
        let slice = SCNNode()
        for (depth, tint, inset) in [(0.14, 0x974117, 0.0), (0.16, 0xffb552, 0.07)] {
            part(slice, box(0.77 - inset * 2, 0.82 - inset * 2, depth, 0.065), tint, 0, 0, 0)
            let crown = part(slice, SCNSphere(radius: 0.46 - inset), tint, 0, 0.32, 0)
            crown.scale = SCNVector3(1, 0.55, Float(depth / (0.92 - inset * 2)))
        }
        return slice.flattenedClone()
    }

    private func toaster(_ tint: Int) -> SCNNode {
        let craft = SCNNode()
        let shell = SCNNode()
        let steel = 0xc8e2fa, dark = 0x172237
        part(shell, box(1.9, 1.22, 1.15, 0.26), tint, 0, 0, 0)
        part(shell, box(1.94, 0.16, 1.17, 0.075), steel, 0, -0.48, 0)
        part(shell, box(1.79, 0.13, 1.06, 0.06), dark, 0, -0.59, 0)
        part(shell, box(1.71, 0.16, 0.96, 0.075), steel, 0, 0.55, 0)
        for z: Float in [-0.21, 0.21] {
            part(shell, box(1.31, 0.05, 0.24, 0.02), dark, 0, 0.63, z)
            part(shell, box(1.2, 0.02, 0.13, 0.01), 0xff7137, 0, 0.66, z)
        }
        let bread = toast()
        bread.position = SCNVector3(0, 0.59, -0.21)
        shell.addChildNode(bread)
        // Side lever, enamel badge, and a pair of running lights.
        part(shell, box(0.04, 0.62, 0.1, 0.02), dark, 0.95, 0, 0.18)
        part(shell, box(0.32, 0.12, 0.26, 0.055), 0xff6039, 1.07, 0.21, 0.18)
        part(shell, box(0.77, 0.34, 0.09, 0.04), steel, 0, 0.04, 0.57)
        part(shell, box(0.68, 0.26, 0.07, 0.03), dark, 0, 0.04, 0.6)
        for side: Float in [-1, 1] {
            part(shell, box(0.085, 0.15, 0.045, 0.022), 0xffe186, side * 0.14, 0.04, 0.64)
            part(shell, box(0.25, 0.15, 0.75, 0.07), dark, side * 0.55, -0.69, 0)
        }
        craft.addChildNode(shell.flattenedClone())
        for side: Float in [-1, 1] {
            let feathers = SCNNode()
            for i in 0..<4 {
                let n = Float(i)
                let plume = part(feathers, SCNSphere(radius: 1), [0xfff9e6,0xe0f5ff,0xc0ddff,0x96bbf2][i],
                                 side * (0.72 - n * 0.09), 0.45 - n * 0.19, n * 0.09)
                plume.scale = SCNVector3(0.91 - n * 0.09, 0.18, 0.15)
                plume.eulerAngles.z = side * (0.52 - n * 0.16)
            }
            let wing = feathers.flattenedClone()
            wing.name = side < 0 ? "left" : "right"
            wing.position = SCNVector3(side * 0.81, 0.16, -0.24)
            craft.addChildNode(wing)
        }
        return craft
    }
}
