import XCTest
import AVFoundation
@testable import Forge

/// A film made no larger is no heavier: its bit rate is the source's, scaled
/// by the pixels kept and by how much less HEVC needs.
final class SbavatureFilmRateTests: BaseTestCase {

  /// A real-looking 720p H.264 film, at a bit rate like a phone's.
  private func film() throws -> URL {
    let ffmpeg = try XCTUnwrap(ExternalTools.locate("ffmpeg"))
    let url = path("clip.mp4")
    try ExternalTools.run(ffmpeg, [
      "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=4",
      "-c:v", "libx264", "-b:v", "2500k", "-pix_fmt", "yuv420p", url.path,
    ])
    return url
  }

  private func videoRate(_ url: URL) async throws -> (rate: Float, seconds: Double) {
    let asset = AVURLAsset(url: url)
    let track = try await asset.loadTracks(withMediaType: .video)[0]
    return (try await track.load(.estimatedDataRate), try await asset.load(.duration).seconds)
  }

  private func convert(_ source: URL, _ preset: RulePreset) async throws -> URL {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return try XCTUnwrap(entry.outputURL)
  }

  func test_a720pFilmMade720p_isNoHeavier() async throws {
    try XCTSkipUnless(ExternalTools.locate("ffmpeg") != nil, "ffmpeg is not installed here")
    let source = try film()
    let before = try await videoRate(source)
    let made = try await convert(source, .make(format: .mpeg4Movie, resize: ResizeSpec(width: 1280, height: 720, fitMode: .proportional), category: .video))
    let after = try await videoRate(made)

    XCTAssertLessThanOrEqual(after.rate, before.rate * 1.05, "\(after.rate) bps from \(before.rate)")
    XCTAssertEqual(after.seconds, before.seconds, accuracy: 0.1, "the whole film is there")
  }

  func test_aSmallerHEVCFilm_isLighterByItsPixelsAndItsCodec() async throws {
    try XCTSkipUnless(ExternalTools.locate("ffmpeg") != nil, "ffmpeg is not installed here")
    let source = try film()
    let before = try await videoRate(source)
    var preset = RulePreset.make(format: .mpeg4Movie, resize: ResizeSpec(width: 640, height: 360, fitMode: .proportional), category: .video)
    preset.actions.append(.encode(codec: .hevc))
    let made = try await convert(source, preset)
    let after = try await videoRate(made)

    // A quarter of the pixels, and HEVC: well under a quarter of the rate.
    XCTAssertLessThanOrEqual(after.rate, before.rate / 4 * 1.05, "\(after.rate) bps from \(before.rate)")
    XCTAssertEqual(after.seconds, before.seconds, accuracy: 0.1)
  }
}
