import SceneKit
import SwiftUI

struct FlyingToasters: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        let sky = NightFlight()
        view.scene = sky
        view.pointOfView = sky.cameraNode
        view.preferredFramesPerSecond = 60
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
        background.contents = UIColor.black
        light(.ambient, 0xadb9ee, 430, 0, 0)
        light(.directional, 0xffedd4, 1050, -0.74, -0.58)
        light(.directional, 0x79caff, 1250, 0.45, 2.4)
        light(.directional, 0xff9b60, 330, 0.6, -0.4)

        // Flat, cross-shaped pinpricks like a low-colour desktop star field.
        let stars = SCNNode()
        for i in 0..<360 {
            let x = Float((i * 163) % 471) / 471 * 70 - 35
            let y = Float((i * i * 31 + 79 * i) % 967) / 967 * 23 - 11.5
            let bright = i % 11 == 0
            let r: CGFloat = bright ? 0.052 : 0.027
            let tint = bright ? 0xe3eeff : [0x54629c, 0xabbdef, 0x897896, 0xf5c48d][i % 4]
            func pixel(_ w: CGFloat, _ h: CGFloat) {
                let star = SCNPlane(width: w, height: h)
                star.firstMaterial?.lightingModel = .constant
                star.firstMaterial?.diffuse.contents = color(tint)
                let dot = SCNNode(geometry: star)
                dot.position = SCNVector3(x, y, -6)
                stars.addChildNode(dot)
            }
            if bright {
                pixel(r * 4, r)
                pixel(r, r * 5)
            } else {
                pixel(r, r)
            }
        }
        rootNode.addChildNode(stars.flattenedClone())
        addMoon()

        let fleet = [0xf44039, 0x18cbb2, 0xffb524, 0x588aff, 0xf267a1, 0x9b73ef].map(toaster)
        let slice = toast()
        let columns = 4
        let spacing = 60 / CGFloat(columns)
        for row in 0..<6 {
            let offset = [0.25, 0.83, 0.51, 0.12, 0.69, 0.36][row]
            for column in 0..<columns {
                let start = (CGFloat(column) + offset) * spacing
                let craft = fleet[(row + 2 * column) % fleet.count]
                fly(craft.clone(), row, start, bread: false)
                fly(slice.clone(), row, start + spacing / 2, bread: true)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func addMoon() {
        let sphere = SCNSphere(radius: 1)
        sphere.segmentCount = 192
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = Self.lunarMap
        material.diffuse.wrapS = .repeat
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.mipFilter = .linear
        // Give just the moon a distant, orthographic view. Derive its radius
        // from the chord across the screen, including during a live resize.
        material.shaderModifiers = [
            .geometry: """
            #pragma body
            float4x4 projection = scn_frame.projectionTransform;
            float aspect = projection[1][1] / projection[0][0];
            float rise = 0.30;
            float radius = (aspect * aspect + rise * rise) / (2.0 * rise);
            float3 n = (scn_node.modelViewTransform * float4(_geometry.position.xyz, 0.0)).xyz;
            float2 xy = float2(radius * n.x, -0.59 + radius * (n.y - 1.0));
            float depth = 21.0 - n.z;
            float4 eye = float4(xy * depth / projection[1][1], -depth, 1.0);
            _geometry.position = scn_node.inverseModelViewTransform * eye;
            """,
            .fragment: """
            #pragma body
            float3 n = normalize(_surface.normal);
            float light = saturate(dot(n, normalize(float3(-0.72, 0.72, 0.14))));
            float rim = pow(1.0 - saturate(n.z), 6.0);
            float3 tint = mix(float3(0.065, 0.09, 0.23), float3(0.88, 0.92, 1.0), light);
            _output.color.rgb = _surface.diffuse.rgb * tint + rim * float3(0.42, 0.55, 0.84);
            """
        ]
        sphere.materials = [material]
        let moon = SCNNode(geometry: sphere)
        moon.position = SCNVector3(0, -7, -5)
        // Tilt the polar axis away from the viewer so craters cross the horizon.
        moon.eulerAngles.x = -0.92
        rootNode.addChildNode(moon)
        let spin = SCNAction.rotate(by: .pi * 2, around: SCNVector3(0, 1, 0), duration: 180)
        moon.runAction(.repeatForever(spin))
    }

    // A single, seamless, low-resolution map. All frames reuse the same texture.
    private static let lunarMap: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 512), format: format).image { image in
            let ctx = image.cgContext
            ctx.setAllowsAntialiasing(false)
            ctx.setFillColor(red: 0.91, green: 0.92, blue: 0.95, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
            var seed: UInt32 = 1927
            func random() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed) / CGFloat(UInt32.max)
            }
            for i in 0..<720 {
                let x = random() * 1024
                let latitude = asin((random() - 0.5) * 1.94)
                let y = 256 + 512 * latitude / .pi
                let radius = (i < 52 ? 11 : 1) + random() * (i < 52 ? 16 : 6)
                let stretch = min(3, 1 / cos(latitude))
                for shift: CGFloat in [-1024, 0, 1024] {
                    guard x + shift + radius * stretch * 1.2 >= 0,
                          x + shift - radius * stretch * 1.2 <= 1024 else { continue }
                    ctx.saveGState()
                    ctx.translateBy(x: x + shift, y: y)
                    ctx.scaleBy(x: radius * stretch, y: radius)
                    func oval(_ gray: CGFloat, _ r: CGFloat, _ offset: CGFloat) {
                        ctx.setFillColor(gray: gray, alpha: 1)
                        ctx.fillEllipse(in: CGRect(x: offset - r, y: offset - r, width: r * 2, height: r * 2))
                    }
                    oval(0.78, 1.10, 0.06)
                    oval(1, 1.06, -0.05)
                    oval(0.56, 0.93, 0)
                    oval(0.72, 0.8, 0.11)
                    oval(0.83, 0.61, 0.20)
                    ctx.restoreGState()
                }
            }
        }
    }()

    private func fly(_ node: SCNNode, _ row: Int, _ offset: CGFloat, bread: Bool) {
        let speed: CGFloat = [1.12, 1.5, 1.28, 1.65, 1.04, 1.42][row] * 1.6
        let depth: Float = [-1, 0.6, 0, 0.8, -1.5, 0.2][row]
        let phase = offset * 0.43 + CGFloat(row)
        let size: Float = bread ? 0.57 : 0.60
        node.scale = SCNVector3(size, size, size)
        let left = node.childNode(withName: "left", recursively: false)
        let right = node.childNode(withName: "right", recursively: false)
        // Complete whole oscillations per circuit so looping never snaps a wing.
        let period = 60 / speed
        let cycle = 2 * CGFloat.pi / period
        let flight = SCNAction.customAction(duration: period) { craft, time in
            func angle(_ rate: CGFloat) -> CGFloat { (rate / cycle).rounded() * cycle * time + phase }
            let x = (offset - time * speed + 90).truncatingRemainder(dividingBy: 60) - 30
            // One 60-unit horizontal circuit descends exactly six lanes.
            let lane = CGFloat(row) * 3.5 + x * 0.35 + 21
            let y = lane.truncatingRemainder(dividingBy: 21) - 10.5 + 0.16 * sin(angle(2))
            craft.position = SCNVector3(Float(x), Float(y), depth)
            if bread {
                craft.eulerAngles = SCNVector3(0.24, Float(0.54 * sin(angle(1.2))), Float(angle(0.63)))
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
        let butter = part(slice, box(0.29, 0.23, 0.05, 0.024), 0xffe778, 0, 0.1, 0.09)
        butter.eulerAngles.z = 0.34
        return slice.flattenedClone()
    }

    private func toaster(_ enamel: Int) -> SCNNode {
        let craft = SCNNode()
        let shell = SCNNode()
        let steel = 0xc8e2fa, dark = 0x172237
        // Quantised sky and ground reflections track the shell as it banks.
        let body = part(shell, box(1.9, 1.22, 1.15, 0.33), enamel, 0, 0, 0)
        body.geometry?.firstMaterial?.shaderModifiers = [.fragment: """
            #pragma body
            float h = reflect(-_surface.view, _surface.normal).y + 0.67
                    + (0.5 - _surface.diffuseTexcoord.y) * 0.72;
            float3 silver = float3(0.12, 0.14, 0.21);
            if (h > -0.30) silver = float3(0.34, 0.38, 0.48);
            if (h > -0.18) silver = float3(0.64, 0.67, 0.78);
            if (h > -0.08) silver = float3(0.22, 0.24, 0.32);
            if (h >  0.02) silver = float3(0.48, 0.58, 0.76);
            if (h >  0.19) silver = float3(0.73, 0.81, 0.93);
            if (h >  0.36) silver = float3(1.0);
            if (h >  0.65) silver = float3(0.62, 0.69, 0.82);
            float3 paint = _surface.diffuse.rgb;
            _output.color.rgb = paint * (0.32 + silver * silver) + 0.14 * pow(silver, float3(8.0));
            """]
        part(shell, box(1.94, 0.16, 1.17, 0.075), steel, 0, -0.48, 0)
        part(shell, box(1.79, 0.13, 1.06, 0.06), dark, 0, -0.59, 0)
        part(shell, box(1.71, 0.16, 0.96, 0.075), steel, 0, 0.55, 0)
        for z: Float in [-0.21, 0.21] {
            part(shell, box(1.31, 0.05, 0.24, 0.02), dark, 0, 0.63, z)
            part(shell, box(1.2, 0.02, 0.13, 0.01), 0xff7137, 0, 0.66, z)
        }
        // Bakelite lever and a striped enamel medallion.
        part(shell, box(0.04, 0.62, 0.1, 0.02), dark, 0.95, 0, 0.08)
        part(shell, box(0.34, 0.15, 0.28, 0.06), 0xe52415, 1.07, 0.19, 0.08)
        part(shell, box(0.67, 0.32, 0.06, 0.03), dark, 0, -0.03, 0.58)
        for (i, tint) in [0xff342c, 0xff9324, 0xffdf58].enumerated() {
            part(shell, box(0.5, 0.056, 0.03, 0.01), tint, Float(i-1) * 0.03, Float(i-1) * 0.07 - 0.03, 0.62)
        }
        for side: Float in [-1, 1] {
            part(shell, box(0.25, 0.15, 0.75, 0.07), dark, side * 0.55, -0.69, 0)
        }
        let housing = shell.flattenedClone()
        let widthScale: Float = 0.84 * 0.60
        housing.scale = SCNVector3(widthScale, 0.74, 0.64)
        craft.addChildNode(housing)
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
            wing.position = SCNVector3(side * 0.81 * widthScale, 0.12, -0.15)
            craft.addChildNode(wing)
        }
        return craft
    }
}
