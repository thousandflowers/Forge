import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// The button under the list of files: one place, and the words say whether
/// these files have been converted yet.
@MainActor
final class ConvertBarTests: BaseTestCase {

  /// Notifications need a bundled app; a test run is not one.
  private func quietModel() -> AppModel {
    let model = AppModel(persistence: store)
    model.settings.notifyWhenFinished = false
    return model
  }

  func test_theButtonSaysAgainOnlyAfterARun() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let model = quietModel()
    let vm = BatchViewModel()
    vm.add([source])
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image…", "by kind, as the sheet it opens says")
    XCTAssertTrue(vm.statusMap.isEmpty, "nothing is said about a file nobody has converted")

    await vm.convert(
      model: model,
      preset: RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)]),
      mode: .copyTo,
      destination: try folder("out")
    )
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image again…")

    // A batch with a new file in it is one that has not been converted: the
    // new one is what is left.
    vm.add([try Fixture.image(at: path("b.png"))])
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image…")
  }

  /// Dropping what is already listed changes nothing, so it is still "again".
  func test_droppingTheSameFileAgainIsNotANewBatch() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let vm = BatchViewModel()
    vm.add([source])
    await vm.convert(
      model: quietModel(),
      preset: RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)]),
      mode: .copyTo,
      destination: try folder("out")
    )
    vm.add([source])
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image again…")
  }

  func test_clearingStartsOver() async throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png"))])
    await vm.convert(
      model: quietModel(),
      preset: RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)]),
      mode: .copyTo,
      destination: try folder("out")
    )
    vm.clear()
    XCTAssertEqual(vm.convertTitle(), "Convert 0 files…")
  }

  /// Some rows selected: the button says how many, not how many there are.
  func test_theButtonSaysHowManyAreSelected() throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))])
    XCTAssertEqual(vm.convertTitle(selected: 1), "Convert 1 selected…")
    XCTAssertEqual(vm.convertTitle(selected: 2), "Convert 2 images…", "all of them selected is all of them")
  }

  /// One row comes off the list; the file itself stays where it is.
  func test_removingARowLeavesTheFile() throws {
    let a = try Fixture.image(at: path("a.png")), b = try Fixture.image(at: path("b.png"))
    let vm = BatchViewModel()
    vm.add([a, b])
    let first = try XCTUnwrap(vm.files.first)
    vm.statusMap[first.id] = .failed
    vm.failures[first.id] = "no"

    vm.remove([first.id], model: quietModel())

    XCTAssertEqual(vm.files.map(\.url), [b])
    XCTAssertNil(vm.statusMap[first.id])
    XCTAssertNil(vm.failures[first.id])
    XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
  }

  /// Converting the selected rows converts those and leaves the rest as they were.
  func test_convertingSomeRowsLeavesTheOthers() async throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))])
    let first = try XCTUnwrap(vm.files.first), second = try XCTUnwrap(vm.files.last)

    await vm.convert(
      model: quietModel(),
      preset: RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)]),
      mode: .copyTo,
      destination: try folder("out"),
      only: [first.id]
    )

    XCTAssertEqual(vm.statusMap[first.id], .completed)
    XCTAssertNil(vm.statusMap[second.id], "a row nobody asked about is not converted")
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image…", "the one not through yet")
    XCTAssertEqual(vm.finished, 1)
    XCTAssertEqual(vm.total, 1)
  }

  /// "3 of these files need", "a.doc needs".
  func test_theToolOfferAgreesInNumber() {
    let tool = ExternalTool.blender
    let one = BatchViewModel.Opener(tool: tool, urls: [URL(fileURLWithPath: "/tmp/a.doc")])
    let three = BatchViewModel.Opener(tool: tool, urls: ["a", "b", "c"].map { URL(fileURLWithPath: "/tmp/\($0).doc") })
    XCTAssertEqual(one.needs, "a.doc needs")
    XCTAssertEqual(three.needs, "3 of these files need")
  }

  func test_aMixedListIsCountedKindByKind() throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))])
    XCTAssertEqual(Counting.kinds(of: vm.files), "2 images")
    XCTAssertEqual(ConvertKind.audio.counted(1), "1 audio file")
  }
}
