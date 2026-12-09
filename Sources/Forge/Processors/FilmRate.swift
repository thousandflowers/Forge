import AVFoundation

/// The most a film may weigh when it is made no larger than it was.
///
/// The system's top preset writes about 6 Mbps for 720p whatever it is given:
/// a 2.4 MB 720p clip came out 4.6 MB, and HEVC at 640 x 360 was barely
/// lighter than H.264 at 720p. Not made larger, a film is now given no more
/// than its own bit rate, scaled by the pixels kept and by how much less the
/// codec it is written in needs.
enum FilmRate {
  /// The bits each codec needs for the same picture, H.264 being 1.
  // ponytail: the usual rule of thumb; measure per codec if it ever matters.
  private static let cost: [FourCharCode: Double] = [kCMVideoCodecType_H264: 1, kCMVideoCodecType_HEVC: 0.6]

  /// - Parameters:
  ///   - size: the frame written, where it is not the source's.
  ///   - seconds: how long what is written lasts.
  /// - Returns: nothing where the film is made larger, or a codec is not one
  ///   whose cost is known: ProRes, a copy as it is.
  static func ceiling(of source: AVAsset, writtenBy preset: String, at size: CGSize?, seconds: Double) async -> Int64? {
    guard let written = codec(of: preset), seconds > 0,
          let track = try? await source.loadTracks(withMediaType: .video).first,
          let natural = try? await track.load(.naturalSize), natural.width > 0, natural.height > 0,
          let read = try? await track.load(.formatDescriptions).first.map(CMFormatDescriptionGetMediaSubType),
          let from = cost[read], let to = cost[written],
          let rate = try? await track.load(.estimatedDataRate), rate > 0 else { return nil }
    let kept = size.map { $0.width * $0.height / (natural.width * natural.height) } ?? 1
    guard kept <= 1 else { return nil }
    var sound: Float = 0
    for audio in (try? await source.loadTracks(withMediaType: .audio)) ?? [] { sound += (try? await audio.load(.estimatedDataRate)) ?? 0 }
    return Int64((Double(rate) * kept * to / from + Double(sound)) * seconds / 8)
  }

  /// What a preset writes: HEVC where it says so, H.264 for the rest that
  /// encode, and nothing known for a copy, ProRes or a picture with alpha.
  private static func codec(of preset: String) -> FourCharCode? {
    if preset == AVAssetExportPresetPassthrough || preset.contains("ProRes") || preset.contains("Alpha") { return nil }
    return preset.contains("HEVC") ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
  }
}
