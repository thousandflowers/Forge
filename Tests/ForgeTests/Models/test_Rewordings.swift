import XCTest
@testable import Forge

/// The presets Forge begins with, worded plainly for those who already have them.
@MainActor
final class RewordingTests: XCTestCase {
  func test_everyRewordingEndsAsANewCopyIsWorded() {
    let fresh = AppModel.defaultPresets.map { "\($0.name)|\($0.description)" }
    for rewording in AppModel.rewordings {
      XCTAssertTrue(fresh.contains("\(rewording.now.name)|\(rewording.now.description)"), rewording.now.name)
    }
  }

  func test_anUntouchedStarterIsReworded() {
    let old = RulePreset(name: "Instagram Square", description: "1080×1080 JPEG, center-cropped.", targetFormat: .jpeg, category: .image)
    let plain = AppModel.reworded(old)
    XCTAssertEqual(plain.name, "Instagram square")
    XCTAssertEqual(plain.description, "A 1080 × 1080 JPEG, cropped from the middle.")
    XCTAssertEqual(plain.id, old.id)
  }

  func test_aStarterSomebodyChangedIsLeftAlone() {
    let mine = RulePreset(name: "Instagram Square", description: "Mine now.", targetFormat: .jpeg, category: .image)
    XCTAssertEqual(AppModel.reworded(mine).description, "Mine now.")
    XCTAssertEqual(AppModel.reworded(mine).name, "Instagram Square")
  }
}
