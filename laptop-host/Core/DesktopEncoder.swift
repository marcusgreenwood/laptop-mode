#if os(macOS)
  import Foundation
  import VideoToolbox
  import WebRTC

  final class EncoderMeter: @unchecked Sendable {
    static let shared = EncoderMeter()
    private let lock = NSLock()
    private var average: Double?
    private var last = 0.0
    func record(_ ms: Int64) {
      lock.withLock {
        last = ProcessInfo.processInfo.systemUptime
        average = (average ?? Double(ms)) * 0.9 + Double(ms) * 0.1
      }
    }
    func report() -> String {
      lock.withLock {
        guard let average, ProcessInfo.processInfo.systemUptime - last < 5 else {
          return "Hardware encoder idle or unavailable"
        }
        return String(format: "H.264 encode %.1f ms", average)
      }
    }
  }

  // WebRTC still handles congestion control, RTP, feedback, DTLS and SRTP.
  // Supply H.264 access units directly from a realtime hardware encoder.
  final class DesktopEncoder: NSObject, RTCVideoEncoder {
    private let info: RTCVideoCodecInfo
    private var session: VTCompressionSession?
    private var fallback: RTCVideoEncoderH264?
    private var callback: RTCVideoEncoderCallback?
    private var bps = 0
    private var fps = 0
    private var first = true
    private var settings: RTCVideoEncoderSettings?
    private var cores: Int32 = 1
    init(_ info: RTCVideoCodecInfo) { self.info = info }
    var resolutionAlignment: Int { 2 }
    var applyAlignmentToAllSimulcastLayers: Bool { false }
    var supportsNativeHandle: Bool { true }
    func implementationName() -> String { fallback?.implementationName() ?? "LaptopVT" }
    func scalingSettings() -> RTCVideoEncoderQpThresholds? { nil }
    func setCallback(_ callback: RTCVideoEncoderCallback?) {
      self.callback = callback
      fallback?.setCallback(callback)
    }
    func release() -> Int {
      if let session {
        VTCompressionSessionInvalidate(session)
        self.session = nil
      }
      _ = fallback?.release()
      fallback = nil
      return 0
    }
    func startEncode(with settings: RTCVideoEncoderSettings, numberOfCores: Int32) -> Int {
      _ = release()
      self.settings = settings
      cores = numberOfCores
      first = true
      bps = 0
      fps = 0
      let spec: [CFString: Any] = [
        kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true,
        kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true,
      ]
      let attrs: [CFString: Any] = [
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
      ]
      var result: VTCompressionSession?
      let status = VTCompressionSessionCreate(
        allocator: nil, width: Int32(settings.width),
        height: Int32(settings.height), codecType: kCMVideoCodecType_H264,
        encoderSpecification: spec as CFDictionary, imageBufferAttributes: attrs as CFDictionary,
        compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
        compressionSessionOut: &result)
      func useStock() -> Int {
        _ = release()
        let encoder = RTCVideoEncoderH264(codecInfo: info)
        fallback = encoder
        encoder.setCallback(callback)
        return encoder.startEncode(with: settings, numberOfCores: numberOfCores)
      }
      guard status == noErr, let result else { return useStock() }
      session = result
      let properties: [CFString: Any] = [
        kVTCompressionPropertyKey_RealTime: true,
        kVTCompressionPropertyKey_AllowFrameReordering: false,
        kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
        kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 3,
      ]
      guard VTSessionSetProperties(result, propertyDictionary: properties as CFDictionary) == noErr
      else { return useStock() }
      VTSessionSetProperty(
        result, key: kVTCompressionPropertyKey_MaxFrameDelayCount, value: 0 as CFNumber)
      VTSessionSetProperty(
        result, key: kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality,
        value: kCFBooleanTrue)
      _ = setBitrate(settings.startBitrate, framerate: settings.maxFramerate)
      guard VTCompressionSessionPrepareToEncodeFrames(result) == noErr else { return useStock() }
      return 0
    }
    func setBitrate(_ bitrateKbit: UInt32, framerate: UInt32) -> Int32 {
      if let fallback { return fallback.setBitrate(bitrateKbit, framerate: framerate) }
      guard let session else { return -1 }
      let rate = max(100, Int(bitrateKbit)) * 1000
      let frames = min(60, max(1, Int(framerate)))
      if bps != rate {
        bps = rate
        VTSessionSetProperty(
          session, key: kVTCompressionPropertyKey_AverageBitRate, value: rate as CFNumber)
      }
      if fps != frames {
        fps = frames
        VTSessionSetProperty(
          session, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: frames as CFNumber)
      }
      return 0
    }
    func encode(
      _ frame: RTCVideoFrame, codecSpecificInfo: RTCCodecSpecificInfo?, frameTypes: [NSNumber]
    ) -> Int {
      if let fallback {
        return fallback.encode(frame, codecSpecificInfo: codecSpecificInfo, frameTypes: frameTypes)
      }
      guard let session, let callback, let cv = frame.buffer as? RTCCVPixelBuffer else { return -1 }
      let force =
        first || frameTypes.contains { $0.uintValue == RTCFrameType.videoFrameKey.rawValue }
      let props: [CFString: Any] = [kVTEncodeFrameOptionKey_ForceKeyFrame: true]
      let stamp = frame.timeStampNs
      let rtp = UInt32(bitPattern: frame.timeStamp)
      let width = frame.width
      let height = frame.height
      let start = Int64(ProcessInfo.processInfo.systemUptime * 1000)
      let status = VTCompressionSessionEncodeFrame(
        session, imageBuffer: cv.pixelBuffer,
        presentationTimeStamp: CMTime(value: stamp, timescale: 1_000_000_000),
        duration: CMTime(value: 1, timescale: Int32(fps)),
        frameProperties: force ? props as CFDictionary : nil,
        infoFlagsOut: nil
      ) { code, flags, sample in
        guard code == noErr, !flags.contains(.frameDropped), let sample,
          let (data, key) = Self.accessUnit(sample)
        else { return }
        let image = RTCEncodedImage()
        image.buffer = data
        image.encodedWidth = width
        image.encodedHeight = height
        image.timeStamp = rtp
        image.captureTimeMs = stamp / 1_000_000
        image.encodeStartMs = start
        image.encodeFinishMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
        EncoderMeter.shared.record(image.encodeFinishMs - start)
        image.frameType = key ? .videoFrameKey : .videoFrameDelta
        image.contentType = .screenshare
        image.qp = -1
        let codec = RTCCodecSpecificInfoH264()
        codec.packetizationMode = .nonInterleaved
        _ = callback(image, codec)
      }
      first = status != noErr
      if status != noErr, let settings {
        // Keep the sender and input channel alive if VideoToolbox invalidates this session.
        _ = release()
        let encoder = RTCVideoEncoderH264(codecInfo: info)
        encoder.setCallback(callback)
        guard encoder.startEncode(with: settings, numberOfCores: cores) == 0 else { return -1 }
        fallback = encoder
        return encoder.encode(
          frame, codecSpecificInfo: codecSpecificInfo,
          frameTypes: [NSNumber(value: RTCFrameType.videoFrameKey.rawValue)])
      }
      return status == noErr ? 0 : -1
    }

    // VideoToolbox produces length-prefixed NAL units. WebRTC takes Annex B,
    // including the current parameter sets on every random-access frame.
    private static func accessUnit(_ sample: CMSampleBuffer) -> (Data, Bool)? {
      guard let block = sample.dataBuffer, let format = sample.formatDescription else { return nil }
      let attachments =
        CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[CFString: Any]]
      let key = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
      var out = Data()
      let length = CMBlockBufferGetDataLength(block)
      out.reserveCapacity(length + 128)
      let prefix: [UInt8] = [0, 0, 0, 1]
      if key {
        var count = 0
        var header: Int32 = 0
        guard
          CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0,
            parameterSetPointerOut: nil, parameterSetSizeOut: nil, parameterSetCountOut: &count,
            nalUnitHeaderLengthOut: &header) == noErr, header == 4
        else { return nil }
        for index in 0..<count {
          var ptr: UnsafePointer<UInt8>?
          var size = 0
          guard
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
              format, parameterSetIndex: index,
              parameterSetPointerOut: &ptr, parameterSetSizeOut: &size, parameterSetCountOut: nil,
              nalUnitHeaderLengthOut: nil) == noErr,
            let ptr
          else { return nil }
          out.append(contentsOf: prefix)
          out.append(ptr, count: size)
        }
      }
      let start = out.count
      out.count += length
      let valid = out.withUnsafeMutableBytes { bytes -> Bool in
        guard let base = bytes.baseAddress,
          CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: length, destination: base.advanced(by: start)) == noErr
        else { return false }
        var i = start
        while i + 4 <= bytes.count {
          let size = Int(UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self)))
          guard size > 0, size <= bytes.count - i - 4 else { return false }
          bytes.storeBytes(of: UInt32(1).bigEndian, toByteOffset: i, as: UInt32.self)
          i += 4 + size
        }
        return i == bytes.count
      }
      return valid ? (out, key) : nil
    }
  }
#endif
