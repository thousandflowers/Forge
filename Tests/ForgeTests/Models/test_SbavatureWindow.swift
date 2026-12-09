import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// What the window says, said the way it is done.
final class SbavatureWindowTests: XCTestCase {

  // MARK: - 18. A box it fits inside is not a square

  func test_aBoxItFitsInside_saysUpTo() {
    XCTAssertEqual(PresetChip.text(.resize(width: 1280, height: 1280, fitMode: .proportional)), "up to 1280 px")
    XCTAssertEqual(PresetChip.text(.resize(width: 1920, height: 1080, fitMode: .proportional)), "up to 1920 × 1080 px")
  }

  func test_aBoxItIsMadeInto_saysItsSize() {
    for mode in [ResizeFitMode.cropCenter, .stretch, .pad] {
      XCTAssertEqual(PresetChip.text(.resize(width: 1080, height: 1080, fitMode: mode)), "1080 × 1080 px", mode.rawValue)
    }
  }

  func test_theStoreCards_sayWhatTheirSummarySays() throws {
    let chips = Dictionary(uniqueKeysWithValues: ReadyWords.entries.map { ($0.preset.name, PresetChip.said($0.preset.actions)) })
    XCTAssertTrue(try XCTUnwrap(chips["WhatsApp video"]).contains("up to 1280 px"))
    XCTAssertTrue(try XCTUnwrap(chips["Email picture"]).contains("up to 1600 px"))
  }
}
