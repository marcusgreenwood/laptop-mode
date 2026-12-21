import CoreMedia
import ScreenCaptureKit

final class Capture: NSObject, SCStreamDelegate, SCStreamOutput {
  var excludesHost = false
  var onFailure: (() -> Void)?
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    Task { @MainActor in
      if self.stream === stream { self.onFailure?() }
    }
  }
  let peer: Peer
  var stream: SCStream?
  let highResolution: Bool
  let videoLimit: Int
  let localCursor: Bool
  private let sound: DesktopSound?
  init(_ peer: Peer, sound: Bool, highResolution: Bool, videoLimit: Int, localCursor: Bool) {
    self.sound = sound ? DesktopSound() : nil
    self.localCursor = localCursor
    self.highResolution = highResolution
    self.videoLimit = videoLimit
    self.peer = peer
  }
  private let countLock = NSLock()
  private var changes = 0
  private var source: (SCDisplay, Double)?
  @MainActor private var previous: Double?
  @MainActor var saveEnergy = false
  @MainActor private var appliedLow = false
  @MainActor private var idle = IdlePacing()
  @MainActor var zoomed = false
  @MainActor private var detailed = false
  @MainActor private var paced = false
  @MainActor func activity() {
    idle.activity()
    if paced { applyProfile() }
  }
  @MainActor private var policy = AdaptiveVideo()
  @MainActor private var switching = false
  #if ADAPTIVE_TEST
    @MainActor private var injected = 0
  #endif

  @MainActor func feedback(_ fps: Int) {
    guard stream != nil else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - (previous ?? now)
    previous = now
    let frames = countLock.withLock {
      defer { changes = 0 }
      return changes
    }
    guard !switching else { return }
    guard (0.65...2.5).contains(elapsed) else {
      policy.resetSamples()
      return
    }
    let captured = Int((Double(frames) / elapsed).rounded())
    var displayed = fps
    #if ADAPTIVE_TEST
      if injected < 2, captured >= 40 {
        displayed = 8
        injected += 1
      }
    #endif
    idle.sample(changes: captured)
    if highResolution { _ = policy.sample(captured: captured, displayed: displayed) }
    applyProfile()
  }

  @MainActor private func applyProfile() {
    guard !switching, let stream, let (display, scale) = source else { return }
    let low =
      !highResolution || policy.reduced || saveEnergy
      || ProcessInfo.processInfo.isLowPowerModeEnabled
    let slow = idle.idle
    let detail = zoomed && !low
    guard low != appliedLow || slow != paced || detail != detailed else { return }
    switching = true
    Task { @MainActor in
      defer { switching = false }
      do {
        let config = configuration(display, scale: scale, highResolution: !low, detail: detail)
        if slow { config.minimumFrameInterval = CMTime(value: 1, timescale: 15) }
        try await stream.updateConfiguration(config)
        guard self.stream === stream else { return }
        paced = slow
        detailed = detail
        guard low != appliedLow else { return }
        appliedLow = low
        peer.configureVideo(highResolution: !low)
        peer.send(Data((low ? "quality:low" : "quality:hd").utf8))
      } catch {
        // Next sample retries the desired configuration.
      }
    }
  }

  @MainActor func start() async throws {
    idle.activity()
    paced = false
    appliedLow = !highResolution || saveEnergy || ProcessInfo.processInfo.isLowPowerModeEnabled
    previous = nil
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    let requested = Input.displayID
    guard let display = content.displays.first(where: { $0.displayID == requested }) else {
      throw LinkError.noDisplay
    }
    let own = content.applications.filter {
      $0.processID == ProcessInfo.processInfo.processIdentifier
    }
    excludesHost = !own.isEmpty
    let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    let scale = Double(filter.pointPixelScale)
    source = (display, scale)
    let config = configuration(display, scale: scale, highResolution: !appliedLow)
    peer.configureVideo(highResolution: !appliedLow)
    let stream = SCStream(filter: filter, configuration: config, delegate: self)
    try stream.addStreamOutput(
      self, type: .screen,
      sampleHandlerQueue: DispatchQueue(label: "lab.capture", qos: .userInteractive))
    if sound != nil {
      try stream.addStreamOutput(
        self, type: .audio,
        sampleHandlerQueue: DispatchQueue(label: "lab.audio", qos: .userInitiated))
    }
    self.stream = stream
    try await stream.startCapture()
  }
  private func configuration(_ display: SCDisplay, scale: Double, highResolution: Bool, detail: Bool = false)
    -> SCStreamConfiguration
  {
    let config = SCStreamConfiguration()
    // SCDisplay dimensions are logical points. Capture both Retina axes
    // at the backing scale before applying a single aspect-preserving limit.
    let backing = highResolution ? max(1, scale) : 1
    let (width, height) = CaptureSize.dimensions(
      width: display.width, height: display.height,
      scale: backing, limit: CaptureSize.limit(requested: videoLimit, high: highResolution, detail: detail))
    config.width = width
    config.height = height
    config.showsCursor = !localCursor
    config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    config.queueDepth = 3
    // Leave headroom for small variations in vsync timing. The RTP sender
    // limits the output rate on displays faster than 60 Hz.
    config.minimumFrameInterval =
      highResolution && !detail && max(width, height) <= 2560
      ? CMTime(value: 9, timescale: 600) : CMTime(value: 1, timescale: 30)
    config.capturesAudio = sound != nil
    config.excludesCurrentProcessAudio = true
    config.sampleRate = 48000
    config.channelCount = 2
    return config
  }
  @MainActor func stop() async {
    let active = stream
    stream = nil
    try? await active?.stopCapture()
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    if type == .audio, sample.isValid {
      sound?.push(sample) { [weak peer] data in
        DispatchQueue.main.async { peer?.sendSound(data) }
      }
      return
    }
    guard type == .screen, sample.isValid, let buffer = sample.imageBuffer,
      let items = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]],
      let state = items.first?[.status] as? Int, state == SCFrameStatus.complete.rawValue
    else { return }
    countLock.withLock { changes += 1 }
    peer.push(buffer, at: Int64(DispatchTime.now().uptimeNanoseconds))
  }
}
