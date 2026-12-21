import Foundation
import WebRTC

// Exercise the actual encoder and decoder. A connected data channel can mask
// a VideoToolbox rejection of every single frame for an unsupported H.264 level.
@main enum HDTests {
  @MainActor static func main() async throws {
    for (width, height) in [(1080, 724), (1620, 1086), (1920, 1080), (1920, 1288), (2160, 1448)] {
      let receiver = try Peer(route: .loopback)
      let sender = try Peer(route: .loopback)
      defer {
        receiver.close()
        sender.close()
      }
      // A valid-length pointer packet must still be routed as audio when
      // it arrives on the audio channel. Also exercise a muted offer.
      let audioProbe = Data(repeating: 17, count: 8)
      let muted = width == 1080
      var sound = [Data]()
      var misrouted = false
      if !muted { receiver.onSound = { sound.append($0) } }
      receiver.onPoint = { _ in misrouted = true }
      var points = Set<UInt32>()
      sender.onPoint = { points.insert($0.sequence) }
      let offer = try await receiver.offer(label: "laptop.v1")
      try await receiver.accept(sender.answer(offer, highResolution: true))
      var buffer: CVPixelBuffer?
      let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
      let status = CVPixelBufferCreate(
        nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &buffer)
      guard status == kCVReturnSuccess, let buffer else { throw LinkError.noVideo }
      let start = DispatchTime.now().uptimeNanoseconds
      for index in 0..<120 {
        let target = start + UInt64(index) * 1_000_000_000 / 60
        let now = DispatchTime.now().uptimeNanoseconds
        if now < target { try await Task.sleep(nanoseconds: target - now) }
        if index == 60 {
          sender.sendSound(audioProbe)
          guard receiver.hoverReady,
            receiver.sendPoint(PointerPacket(1, position: .zero), reliable: false),
            receiver.sendPoint(PointerPacket(2, position: .zero), reliable: true)
          else { throw LinkError.noRoute }
        }
        sender.push(buffer, at: Int64(DispatchTime.now().uptimeNanoseconds))

      }
      let stats = await receiver.connection.statistics()
      guard
        let inbound = stats.statistics.values.first(where: {
          $0.type == "inbound-rtp" && $0.values["kind"] as? String == "video"
        }),
        (inbound.values["frameWidth"] as? NSNumber)?.intValue == width,
        (inbound.values["frameHeight"] as? NSNumber)?.intValue == height,
        let frames = inbound.values["framesDecoded"] as? NSNumber, frames.intValue >= 90
      else {
        throw LinkError.noVideo
      }
      let outbound = await sender.connection.statistics().statistics.values.first {
        $0.type == "outbound-rtp"
      }
      let encoder = outbound?.values["encoderImplementation"] as? String ?? "unknown"
      guard !misrouted, sound == (muted ? [] : [audioProbe]) else { throw LinkError.noRoute }
      guard points == [1, 2] else { throw LinkError.timedOut }
      print(width, height, "decoded", frames, encoder)
    }
  }
}
