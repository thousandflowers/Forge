import XCTest
import AVFoundation
@testable import Forge

/// A part asked for past the end: what there is, said; or nothing, said.
final class SbavatureTrimTests: BaseTestCase {

  private func trim(_ span: Span, of source: URL) async throws -> ProcessingHistory {
    let preset = RulePreset(name: "Trim", description: "", category: .video, actions: [.tool(.trim(span))])
    return try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
  }

  func test_anEndPastTheEnd_keepsWhatThereIs_andSaysSo() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 2)
    let entry = try await trim(Span(from: 1, to: 5), of: source)

    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    let length = try await AVURLAsset(url: try XCTUnwrap(entry.outputURL)).load(.duration).seconds
    XCTAssertEqual(length, 1, accuracy: 0.1)
    XCTAssertEqual(entry.note, "Kept 0:01–0:02, the clip ends at 0:02.")
  }

  func test_aStartPastTheEnd_failsAndSaysWhy() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 2)
    do {
      _ = try await trim(Span(from: 3, to: 5), of: source)
      XCTFail("a part with nothing in it is refused")
    } catch {
      XCTAssertEqual(error.localizedDescription, "clip.mp4 is 0:02 long: the part asked for starts at 0:03, after its end.")
    }
  }

  func test_aBatchCarriesTheNote_soTheCommandLineCanSayIt() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 2)
    let preset = RulePreset(name: "Trim", description: "", category: .video, actions: [.tool(.trim(Span(from: 1, to: 5)))])
    let report = await Batch.run(
      [try ProcessableFile(url: source)], preset: preset, mode: .copyTo, destination: try folder("out-batch"),
      limit: 1, coordinator: coordinator()
    ) { _ in }
    XCTAssertEqual(report.notes.map(\.note), ["Kept 0:01–0:02, the clip ends at 0:02."])
    XCTAssertEqual(Reporter.noted(report.notes[0]), "note: clip.mp4: Kept 0:01–0:02, the clip ends at 0:02.")
  }

  func test_aPartWithinTheClip_saysNothing() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 2)
    let entry = try await trim(Span(from: 0.5, to: 1.5), of: source)
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertNil(entry.note)
  }
}
