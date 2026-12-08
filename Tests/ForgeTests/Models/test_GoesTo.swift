import XCTest
@testable import Forge

/// "Goes to" as one pop-up: what its places are called, and the folders it
/// remembers.
final class GoesToTests: BaseTestCase {
  // MARK: - What the places are called

  func test_oneFile_isNamed() {
    XCTAssertEqual(DestinationPicker.besideTitle(count: 1, sample: "holiday.png"), "Next to holiday.png")
    XCTAssertEqual(DestinationPicker.replaceTitle(count: 1, sample: "holiday.png"), "Replace holiday.png")
  }

  func test_manyFiles_orNoName_areTheOriginals() {
    XCTAssertEqual(DestinationPicker.besideTitle(count: 3, sample: "holiday.png"), "Next to the originals")
    XCTAssertEqual(DestinationPicker.replaceTitle(count: 3, sample: "holiday.png"), "Replace the originals")
    XCTAssertEqual(DestinationPicker.besideTitle(count: 1, sample: nil), "Next to the original")
    XCTAssertEqual(DestinationPicker.replaceTitle(count: 1, sample: nil), "Replace the original")
  }

  // MARK: - What it means for the originals

  /// Asked once, a replace is confirmed. In a watched folder nobody is asked:
  /// the line says where the original goes, or that it is not kept.
  func test_theLineBeside_saysWhatBecomesOfTheOriginal() {
    typealias Picker = DestinationPicker
    XCTAssertEqual(Picker.consequence(of: .replace, count: 1, watchedWithBackups: nil), "You're asked before anything is replaced.")
    XCTAssertEqual(Picker.consequence(of: .replace, count: 1, watchedWithBackups: true), "Replaced as files arrive; the original goes to Backups.")
    XCTAssertEqual(Picker.consequence(of: .replace, count: 1, watchedWithBackups: false), "Replaced as files arrive; the original is not kept.")
    XCTAssertEqual(Picker.consequence(of: .beside, count: 1, watchedWithBackups: true), "The original stays as it is.")
    XCTAssertEqual(Picker.consequence(of: .beside, count: 3, watchedWithBackups: nil), "The originals stay as they are.")
  }

  // MARK: - The folders it remembers

  func test_aChosenFolder_comesFirst_andOnlyOnce() throws {
    let a = try folder("a"), b = try folder("b")
    let recent = RecentFolders().adding(a).adding(b).adding(a)
    XCTAssertEqual(recent.urls.map(\.path), [a, b].map(\.path))
  }

  func test_noMoreThanThree_theOldestGoes() throws {
    let folders = try (1...4).map { try folder("f\($0)") }
    let recent = folders.reduce(RecentFolders()) { $0.adding($1) }
    XCTAssertEqual(recent.urls.map(\.path), folders.reversed().prefix(3).map(\.path))
  }

  func test_aFolderThatIsGone_isNotOffered() throws {
    let kept = try folder("kept"), gone = try folder("gone")
    let recent = RecentFolders().adding(gone).adding(kept)
    try FileManager.default.removeItem(at: gone)
    XCTAssertEqual(recent.existing.map(\.path), [kept.path])
  }

  func test_theyAreKept_betweenLaunches() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "forge-tests-\(UUID().uuidString)"))
    let a = try folder("a")
    RecentFolders().adding(a).save(to: defaults)
    XCTAssertEqual(RecentFolders.load(from: defaults).urls.map(\.path), [a.path])
    XCTAssertEqual(RecentFolders.load(from: try XCTUnwrap(UserDefaults(suiteName: "forge-tests-empty-\(UUID().uuidString)"))).urls, [])
  }
}
