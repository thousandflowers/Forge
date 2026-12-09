import XCTest
import AVFoundation
import UniformTypeIdentifiers
@testable import Forge

/// A higher quality is a higher bit rate, all the way up, and saying nothing
/// is the middle of the scale.
final class SbavatureSoundQualityTests: BaseTestCase {

  private func rate(_ source: URL, quality: Int?) async throws -> Float {
    let m4a = try XCTUnwrap(UTType(filenameExtension: "m4a"))
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: .make(format: m4a, quality: quality, category: .custom),
      destinationMode: .copyTo, destinationURL: try folder("q\(quality ?? 0)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    let track = try await XCTUnwrapAsync(try await AVURLAsset(url: try XCTUnwrap(entry.outputURL)).loadTracks(withMediaType: .audio).first)
    return try await track.load(.estimatedDataRate)
  }

  private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }

  func test_qualityRisesWithTheNumber_andTheDefaultIsInTheMiddle() async throws {
    let source = try Fixture.audio(at: path("tone.wav"), seconds: 3, sampleRate: 44_100)
    var rates: [Int: Float] = [:]
    for quality in [1, 25, 50, 75, 100] { rates[quality] = try await rate(source, quality: quality) }
    let unsaid = try await rate(source, quality: nil)

    let ordered = [1, 25, 50, 75, 100].compactMap { rates[$0] }
    XCTAssertEqual(ordered, ordered.sorted(), "\(ordered)")
    XCTAssertLessThan(rates[1]!, rates[50]!)
    XCTAssertLessThan(rates[50]!, rates[100]!, "50 and 100 are not the same")
    XCTAssertGreaterThan(unsaid, rates[1]!, "saying nothing is above the lowest quality")
    XCTAssertLessThan(unsaid, rates[100]!)
    XCTAssertEqual(unsaid, rates[50]!, accuracy: rates[50]! * 0.05, "saying nothing is the middle")
  }
}
