import UIKit
import MetalKit
import WebRTC

// Decoded NV12 planes are sampled directly. Draw once per incoming frame,
// with no polling timer and no backlog of stale frames after a main-thread stall.
@MainActor final class DesktopSurface: UIView {
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct DesktopVertex {
        float4 position [[position]];
        float2 uv;
    };

    vertex DesktopVertex desktopQuad(uint i [[vertex_id]]) {
        // One oversized triangle. Pixel buffers start at the top left.
        float2 uv = float2((i << 1) & 2, i & 2);
        return {float4(uv.x*2-1, 1-uv.y*2, 0, 1), uv};
    }

    fragment float4 desktopColor(DesktopVertex in [[stage_in]],
                                 texture2d<float> luma [[texture(0)]],
                                 texture2d<float> chroma [[texture(1)]],
                                 constant float2 &format [[buffer(0)]]) {
        constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        float y = luma.sample(linearSampler, in.uv).r;
        float2 uv = chroma.sample(linearSampler, in.uv).rg - 128.0/255.0;
        if (format.x > 0) {
            y = (y - 16.0/255.0) * (255.0/219.0);
            uv *= 255.0/224.0;
        }
        float3 rgb = format.y > 0
            ? float3(1.402*uv.y, -0.344136*uv.x-0.714136*uv.y, 1.772*uv.x)
            : float3(1.5748*uv.y, -0.187324*uv.x-0.468124*uv.y, 1.8556*uv.x);
        return float4(saturate(y+rgb), 1);
    }
    """
    // Immutable references retained only to keep both planes alive until the
    // GPU completes its reads. The completion handler never accesses pixels.
    private struct Planes: @unchecked Sendable {
        let y, uv: CVMetalTexture
    }
    private let display = CAMetalLayer()
    private let queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var cache: CVMetalTextureCache?
    private var fallback: RTCMTLVideoView?
    private var watchBuffer:CVPixelBuffer?
    func clearWatchSnapshot(){watchBuffer=nil}
    func watchSnapshot()->Data? {
        guard let buffer=watchBuffer else {return nil}
        let image=CIImage(cvPixelBuffer:buffer)
        let ratio=460/max(image.extent.width,image.extent.height)
        let thumb=image.transformed(by:CGAffineTransform(scaleX:ratio,y:ratio))
        guard let cg=CIContext().createCGImage(thumb,from:thumb.extent) else {return nil}
        return UIImage(cgImage:cg).jpegData(compressionQuality:0.55)
    }
    private var sourceSize = CGSize.zero

    init() {
        let device = MTLCreateSystemDefaultDevice()
        queue = device?.makeCommandQueue()
        super.init(frame: .zero)
        backgroundColor = .black
        pointer.zPosition = 2
        pointer.isHidden = true
        pointer.anchorPoint = .zero
        pointer.fillColor = UIColor.black.cgColor
        pointer.strokeColor = UIColor.white.cgColor
        pointer.lineJoin = .round
        pointer.lineWidth = 1
        let path = UIBezierPath()
        path.move(to: .zero)
        for (x,y) in [(0,14),(4,10),(7,17),(10,16),(7,9),(13,9)] {
            path.addLine(to: CGPoint(x:x,y:y))
        }
        path.close()
        pointer.path = path.cgPath
        layer.addSublayer(pointer)
        display.maximumDrawableCount = 3
        display.presentsWithTransaction = true
        guard let device, let library = try? device.makeLibrary(source:Self.shader,options:nil) else { return }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "desktopQuad")
        descriptor.fragmentFunction = library.makeFunction(name: "desktopColor")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        display.device = device
        display.pixelFormat = .bgra8Unorm
        display.isOpaque = true
        layer.addSublayer(display)
    }

    required init?(coder: NSCoder) { fatalError() }

    private(set) var viewport = DesktopViewport()
    var workspaceZoom:CGFloat {viewport.zoom}
    var workspaceCenter:CGPoint {viewport.center}
    func focus(on point:CGPoint, zoom:CGFloat) {
        viewport.setFocus(point,zoom:zoom)
        setNeedsLayout()
    }
    var displayedHeight: CGFloat { display.frame.height }
    var zoomed: Bool { viewport.zoom > 1 }

    func finishPinch() {
        viewport.finishPinch()
        setNeedsLayout()
        layoutIfNeeded()
    }

    func pinch(from start: CGPoint, to end: CGPoint, scale: CGFloat) {
        viewport.pinch(from: start, to: end, scale: scale, frame: display.frame, bounds: bounds)
        // Commit the bounded center for gestures, including inertial pointer panning.
        if !bounds.isEmpty, sourceSize.width > 0 { _ = viewport.frame(in: bounds, source: sourceSize) }
        setNeedsLayout()
        layoutIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard sourceSize.width > 0, !bounds.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // A temporary keyboard or fold layout must not erase the saved focal point.
        var visible = viewport
        display.frame = visible.frame(in: bounds, source: sourceSize)
        fallback?.frame = display.frame
        display.drawableSize = sourceSize
        setPointer(location)
        CATransaction.commit()
    }

    private let pointer = CAShapeLayer()
    private var location: CGPoint?
    var desktopWidth: CGFloat = 1080
    var pointerScale = 2.0 { didSet { setPointer(location) } }

    // Follow local movement only. Periodic Mac cursor updates must never undo a pinch.
    func movePointer(_ point: CGPoint) {
        setPointer(point)
        guard zoomed, !pointer.isHidden, bounds.width > 48, bounds.height > 48 else { return }
        let p = pointer.position
        let visible = bounds.insetBy(dx: 24, dy: 24)
        let target = CGPoint(x: max(visible.minX, min(p.x, visible.maxX)),
                             y: max(visible.minY, min(p.y, visible.maxY)))
        if target != p { pinch(from: p, to: target, scale: 1) }
    }

    func setPointer(_ point: CGPoint?) {
        location = point
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let point, (0...1).contains(point.x), (0...1).contains(point.y),
              !display.frame.isEmpty else { pointer.isHidden = true; return }
        pointer.isHidden = false
        pointer.position = CGPoint(x: display.frame.minX + point.x * display.frame.width,
                                   y: display.frame.minY + point.y * display.frame.height)
        // The Mac arrow is measured in desktop points. Fit those to the phone,
        // retaining a usable minimum on a narrow portrait viewport.
        let factor = pointerScale * max(0.36,min(0.58,display.frame.width / desktopWidth))
        pointer.setAffineTransform(CGAffineTransform(scaleX:factor,y:factor))
    }

    private var refresh: CADisplayLink?
    private var lastSubmit = 0.0
    @objc private func tick() {
        if CACurrentMediaTime() - lastSubmit > 0.25 { refresh?.isPaused = true }
    }
    func stopRefresh() {
        refresh?.invalidate()
        refresh = nil
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopRefresh() }
    }

    private func plane(_ pixel: CVPixelBuffer, _ index: Int, _ format: MTLPixelFormat) -> CVMetalTexture? {
        guard let cache else { return nil }
        var ref: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pixel, nil, format,
            CVPixelBufferGetWidthOfPlane(pixel,index), CVPixelBufferGetHeightOfPlane(pixel,index), index, &ref)
        return ref
    }

    func submit(_ frame: RTCVideoFrame, arrived: Double, presented: @escaping () -> Void) -> Bool {
        watchBuffer = UserDefaults.standard.bool(forKey:"watchControl") ? (frame.buffer as? RTCCVPixelBuffer)?.pixelBuffer : nil
        let size = CGSize(width: Int(frame.width), height: Int(frame.height))
        if sourceSize != size { sourceSize = size; setNeedsLayout(); layoutIfNeeded() }
        guard fallback == nil, let pipeline, let cv = frame.buffer as? RTCCVPixelBuffer,
              frame.rotation.rawValue == 0, !cv.requiresCropping(),
              CVPixelBufferGetPlaneCount(cv.pixelBuffer) == 2,
              let yRef = plane(cv.pixelBuffer,0,.r8Unorm), let y = CVMetalTextureGetTexture(yRef),
              let uvRef = plane(cv.pixelBuffer,1,.rg8Unorm), let uv = CVMetalTextureGetTexture(uvRef)
        else {
            if fallback == nil {
                let video = RTCMTLVideoView(frame:display.frame)
                video.videoContentMode = .scaleAspectFit
                video.subviews.compactMap { $0 as? MTKView }.first?.preferredFramesPerSecond = 60
                addSubview(video)
                fallback = video
                display.isHidden = true
            }
            fallback?.setSize(size)
            fallback?.renderFrame(frame)
            return false
        }
        guard window != nil, !bounds.isEmpty, let command = queue?.makeCommandBuffer(),
              let drawable = display.nextDrawable() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
        let videoRange = CVPixelBufferGetPixelFormatType(cv.pixelBuffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let matrix = CVBufferCopyAttachment(cv.pixelBuffer,kCVImageBufferYCbCrMatrixKey,nil) as? String
        var format = SIMD2<Float>(videoRange ? 1 : 0, matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String ? 1 : 0)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(y,index:0)
        encoder.setFragmentTexture(uv,index:1)
        encoder.setFragmentBytes(&format,length:MemoryLayout.size(ofValue:format),index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.endEncoding()
        #if targetEnvironment(simulator)
        command.addCompletedHandler { buffer in if buffer.status == .completed { presented() } }
        #else
        drawable.addPresentedHandler { drawable in
            if drawable.presentedTime > 0 { presented() }
        }
        #endif
        let planes = Planes(y:yRef, uv:uvRef)
        command.addCompletedHandler { [planes] _ in withExtendedLifetime(planes) {} }
        lastSubmit = CACurrentMediaTime()
        if refresh == nil, let screen = window?.windowScene?.screen, screen.maximumFramesPerSecond > 60 {
            let link = CADisplayLink(target:self, selector:#selector(tick))
            let rate = Float(screen.maximumFramesPerSecond)
            link.preferredFrameRateRange = CAFrameRateRange(minimum:rate, maximum:rate, preferred:rate)
            link.add(to:.main, forMode:.common)
            refresh = link
        }
        refresh?.isPaused = false
        // Hand the scheduled drawable to this transaction instead of waiting
        // for the next display-link callback to begin rendering.
        command.commit()
        command.waitUntilScheduled()
        drawable.present()
        CATransaction.flush()
        return true
    }
}
