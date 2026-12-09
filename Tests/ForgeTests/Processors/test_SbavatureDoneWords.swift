import XCTest
@testable import Forge

/// A copy says what was done to it: `photo_rotate.jpg` comes out as
/// `photo-rotate.jpg`, not as one more `photo 2.jpg`. The sign is not the word
/// mark, so the copy is not taken for an order the next time.
final class SbavatureDoneWordsTests: ToolTestCase {

  func test_theToolsDoneAreSaidWithAnotherSign() {
    XCTAssertEqual(NameTokens.done("video_mute_speed2x.mp4"), "-mute-speed2x")
    XCTAssertEqual(NameTokens.done("video_mute_2MB.mp4"), "-mute")
    XCTAssertEqual(NameTokens.done("holiday_2MB.jpg"), "", "a size is said as a size")
    XCTAssertEqual(NameTokens.done("my_reverse_notes.mp4"), "", "a word inside the name is the name")
    XCTAssertEqual(NameTokens.done("contract_askpassword.pdf"), "", "a question is not something done")
  }

  func test_withADashForAMark_theOtherSign() {
    let before = WordMark.current
    defer { WordMark.current = before }
    WordMark.current = "-"
    XCTAssertEqual(NameTokens.done("clip-mute.mov"), "_mute")
  }

  func test_aCopySaysWhatWasDone() async throws {
    let source = try await Fixture.video(at: path("clip_mute.mp4"), seconds: 1)
    let made = try await run([], on: source)[0]
    XCTAssertEqual(made.lastPathComponent, "clip-mute.mp4")
    XCTAssertTrue(NameTokens.read(made.lastPathComponent).tools.isEmpty, "not an order any more")
  }

  /// Renamed in place to ask, it is still called what it was.
  func test_replacedInPlace_itKeepsTheNameItHad() async throws {
    let source = try await Fixture.video(at: path("clip_mute.mp4"), seconds: 1)
    let made = try await run([], on: source, mode: .overwrite)[0]
    XCTAssertEqual(made.lastPathComponent, "clip.mp4")
  }
}
