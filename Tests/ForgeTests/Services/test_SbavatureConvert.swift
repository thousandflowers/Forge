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

  // MARK: - 23. A sound says how long it is

  func test_aSound_isMeasuredInMinutesAndSeconds() async throws {
    let song = try Fixture.audio(at: path("song.wav"), seconds: 3)
    let measured = await ProcessableFile.duration(url: song, type: .wav)
    let seconds = try XCTUnwrap(measured)
    XCTAssertEqual(seconds, 3, accuracy: 0.1)

    var file = try ProcessableFile(url: song)
    XCTAssertNil(file.measure)
    file.duration = 83
    XCTAssertEqual(file.measure, "1:23")
    file.dimensions = Dimensions(width: 640, height: 360)
    XCTAssertEqual(file.measure, "640 × 360", "where there are dimensions, they are the measure")
  }

  func test_theList_learnsHowLongASoundIs() async throws {
    let vm = BatchViewModel()
    vm.add([try Fixture.audio(at: path("song.wav"), seconds: 3)])
    for _ in 0..<50 where vm.files.first?.duration == nil { try await Task.sleep(nanoseconds: 100_000_000) }
    XCTAssertEqual(vm.files.first?.measure, "0:03")
  }
}
