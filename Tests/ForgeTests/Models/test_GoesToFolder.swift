import XCTest
@testable import Forge

/// Goes to, in the Folders pane: a pick changes where copies go and what
/// becomes of the originals together, in one write. Set one after the other,
/// each from the folder as it was, the second undid the first.
final class GoesToFolderTests: XCTestCase {
  private typealias Place = DestinationPicker.Place
  private let root = URL(fileURLWithPath: "/tmp/in", isDirectory: true)
  private let other = URL(fileURLWithPath: "/tmp/Esportati", isDirectory: true)
  private let another = URL(fileURLWithPath: "/tmp/Sito", isDirectory: true)

  private func folder(_ mode: DestinationMode, into: URL? = nil) -> MonitoredFolder {
    MonitoredFolder(url: root, ruleId: UUID(), destinationMode: mode, destinationURL: into ?? root, subfolders: .none)
  }

  /// Next to it, into another folder keeping or removing the originals, and in their place.
  private var starts: [MonitoredFolder] {
    [folder(.copyTo), folder(.copyTo, into: other), folder(.moveTo, into: other), folder(.overwrite)]
  }

  /// As the pane does it: what the picker shows, the place picked, one write.
  private func pick(_ place: Place, on folder: MonitoredFolder) -> MonitoredFolder {
    let new = DestinationPicker.picked(place, from: folder.destination)
    return folder.going(new.mode, to: new.url)
  }

  private func shown(_ folder: MonitoredFolder) -> Place { DestinationPicker.place(of: folder.destination) }

  func test_nextToIt_fromEveryMode() {
    for start in starts {
      let now = pick(.beside, on: start)
      XCTAssertEqual(now.destinationMode, .copyTo, "from \(start.destinationMode)")
      XCTAssertEqual(shown(now), .beside, "from \(start.destinationMode)")
    }
  }

  func test_inTheirPlace_fromEveryMode() {
    for start in starts {
      let now = pick(.replace, on: start)
      XCTAssertEqual(now.destinationMode, .overwrite, "from \(start.destinationMode)")
      XCTAssertEqual(shown(now), .replace)
    }
  }

  func test_aFolder_fromEveryMode_keepsTheOriginalsAsTheyWereKept() {
    for start in starts {
      let now = pick(.folder(another), on: start)
      XCTAssertEqual(shown(now), .folder(another), "from \(start.destinationMode)")
      XCTAssertEqual(now.destinationMode, start.destinationMode == .moveTo ? .moveTo : .copyTo, "from \(start.destinationMode)")
    }
  }

  func test_theOriginals_keptOrRemoved_inTheSameFolder() {
    let into = folder(.copyTo, into: other)
    let removing = DestinationPicker.removing(true, from: into.destination)
    XCTAssertEqual(into.going(removing.mode, to: removing.url).destinationMode, .moveTo)
    XCTAssertEqual(into.going(removing.mode, to: removing.url).destinationURL, other)
    let keeping = DestinationPicker.removing(false, from: folder(.moveTo, into: other).destination)
    XCTAssertEqual(keeping.mode, .copyTo)
    XCTAssertEqual(keeping.url, other)
  }

  func test_movedIntoTheFolderItself_isNotShownAsNextToIt() {
    // The originals go: "next to it, the original stays" would be untrue.
    XCTAssertEqual(shown(folder(.moveTo, into: root)), .folder(root))
    XCTAssertEqual(shown(folder(.copyTo, into: root)), .beside)
  }
}

@MainActor
final class GoesToFolderInTheAppTests: BaseTestCase {
  func test_onePick_isOneWrite_whateverItWasBefore() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let place = try folder("in"), elsewhere = try folder("out")
    var added = try XCTUnwrap(model.watchForNames(place))
    added.destinationMode = .overwrite
    model.replaceFolder(added, with: added)
    let before = try XCTUnwrap(model.folders.first)
    let new = DestinationPicker.picked(.folder(elsewhere), from: before.destination)
    model.replaceFolder(before, with: before.going(new.mode, to: new.url))
    let now = try XCTUnwrap(model.folders.first)
    XCTAssertEqual(now.destinationMode, .copyTo, "a folder chosen on Replace is a folder, not Replace")
    XCTAssertEqual(now.destinationURL?.path, elsewhere.path)
  }
}
