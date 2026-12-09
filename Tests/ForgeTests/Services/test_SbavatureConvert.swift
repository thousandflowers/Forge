import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// After part of a list is converted, the button and the sheet are about what
/// is left, until every file has been through and "again" is what is asked.
@MainActor
final class SbavatureConvertTests: BaseTestCase {
  private func quietModel() -> AppModel {
    let model = AppModel(persistence: store)
    model.settings.notifyWhenFinished = false
    return model
  }

  private let toJPEG = RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])

  func test_onceSomeAreDone_theButtonCountsWhatIsLeft() async throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png")), try Fixture.image(at: path("c.png"))])
    let first = try XCTUnwrap(vm.files.first)
    await vm.convert(model: quietModel(), preset: toJPEG, mode: .copyTo, destination: try folder("out"), only: [first.id])

    XCTAssertEqual(vm.convertTitle(), "Convert 2 images…")
    XCTAssertEqual(vm.pending.map(\.id), Array(vm.files.dropFirst()).map(\.id))
    XCTAssertEqual(vm.pendingScope, Set(vm.files.dropFirst().map(\.id)), "the sheet is about the two left")
    XCTAssertEqual(vm.convertTitle(selected: 3), "Convert 3 images…", "all of them selected is all of them")
  }

  func test_onceAllAreDone_itIsAgain_forAllOfThem() async throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))])
    await vm.convert(model: quietModel(), preset: toJPEG, mode: .copyTo, destination: try folder("out"))

    XCTAssertEqual(vm.convertTitle(), "Convert 2 images again…")
    XCTAssertEqual(vm.pending.count, 2)
    XCTAssertNil(vm.pendingScope)
  }

  /// One that failed is not done: it is what is left.
  func test_aFailedOne_isStillLeft() throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))])
    vm.statusMap[vm.files[0].id] = .completed
    vm.statusMap[vm.files[1].id] = .failed
    XCTAssertEqual(vm.convertTitle(), "Convert 1 image…")
    XCTAssertEqual(vm.pendingScope, [vm.files[1].id])
  }
}
