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

  // MARK: - 24. The sheet weighs the formats for one picture

  func test_onePicture_isWeighed_andNothingElse() throws {
    let picture = try ProcessableFile(url: try Fixture.image(at: path("a.png")))
    let other = try ProcessableFile(url: try Fixture.image(at: path("b.png")))
    let song = try ProcessableFile(url: try Fixture.audio(at: path("s.wav")))
    XCTAssertEqual(FormatWeights.file(among: [picture])?.url, picture.url)
    XCTAssertNil(FormatWeights.file(among: [picture, other]), "a batch would take as long to weigh as to convert")
    XCTAssertNil(FormatWeights.file(among: [song]))
  }

  func test_eachFormat_isWeighedByMakingIt() async throws {
    let picture = try ProcessableFile(url: try Fixture.image(at: path("a.png"), width: 200, height: 100))
    let coordinator = coordinator()
    let weights = await FormatWeights.measure([.jpeg, .png, .tiff], with: [], of: picture) { file, preset, folder in
      try await coordinator.preview(file, with: preset, into: folder)
    }
    XCTAssertEqual(Set(weights.keys), [.jpeg, .png, .tiff])
    XCTAssertTrue(weights.values.allSatisfy { $0 > 0 }, "\(weights)")
    XCTAssertTrue(contents(of: path("")).filter { $0.hasSuffix(".jpeg") }.isEmpty, "nothing is left beside the picture")
  }

  // MARK: - 29. What is offered to do suits the file in hand

  func test_aShortClip_isNotOfferedATrimLongerThanItself_andOneSpeed() throws {
    var clip = try ProcessableFile(url: try Fixture.audio(at: path("clip.wav"), seconds: 3))
    clip.duration = 3
    let offered = Tool.all(for: [clip])
    XCTAssertFalse(offered.contains { $0.kind == .trim }, "\(offered.map(\.title))")
    XCTAssertFalse(offered.contains { $0.kind == .still || $0.kind == .frames }, "\(offered.map(\.title))")
    XCTAssertEqual(offered.filter { $0.kind == .speed }.count, 1, "\(offered.map(\.title))")
    XCTAssertEqual(offered.count, Set(offered.map(\.kind)).count, "one chip for each kind of tool")
  }

  func test_aLongerClip_isStillOfferedATrim() throws {
    var clip = try ProcessableFile(url: try Fixture.audio(at: path("clip.wav"), seconds: 1))
    clip.duration = 120
    XCTAssertTrue(Tool.all(for: [clip]).contains { $0.kind == .trim })
  }

  /// One of each kind, but each crop shape is its own: a square and an
  /// upright frame are two results.
  func test_theMenuOverAFilm_offersOneOfEachKind() throws {
    let film = ProcessableFile(url: path("a.mov"), fileType: .quickTimeMovie, fileName: "a.mov", fileSize: 1, dimensions: nil)
    let tools = AskOptions.choices(for: .tool, files: [film]).compactMap { choice -> Tool? in
      if case .tool(let tool) = choice.value { return tool } else { return nil }
    }
    let others = tools.filter { $0.kind != .crop }
    XCTAssertEqual(others.count, Set(others.map(\.kind)).count, "\(tools.map(\.title))")
    XCTAssertEqual(Set(tools.filter { $0.kind == .crop }.map(\.word)), ["crop1x1", "crop9x16"])
  }

  // MARK: - 30. The File menu says what the bar under the list says

  func test_whenToStart_isSaidTheSameInTheMenuAndInTheBar() {
    XCTAssertEqual(StartChoices.label(for: nil), "Start now")
    let later = Date(timeIntervalSince1970: 1_800_000_000)
    XCTAssertEqual(StartChoices.label(for: later), "Starts at \(later.formatted(date: .omitted, time: .shortened))")
    XCTAssertEqual(StartChoices.title(15), "Start in 15 minutes")
    XCTAssertEqual(StartChoices.title(60), "Start in 1 hour")
    XCTAssertEqual(StartChoices.title(180), "Start in 3 hours")
  }
}
