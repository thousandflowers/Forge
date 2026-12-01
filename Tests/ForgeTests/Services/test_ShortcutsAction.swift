import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// The action Shortcuts lists, run where there is no Shortcuts. It was in the
/// code for months without Shortcuts ever listing it, and without one test of
/// what it does.
final class ShortcutsActionTests: BaseTestCase {

  private func aPreset(named name: String, to format: UTType) async throws {
    var preset = RulePreset.make(format: format, category: .image)
    preset.name = name
    try await store.savePreset(preset)
  }

  func test_filesAreConvertedWithThePresetNamed_andHandedBack() async throws {
    try await aPreset(named: "Web JPEG", to: .jpeg)
    let one = try Fixture.image(at: path("one.png"), width: 80, height: 60)
    let two = try Fixture.image(at: path("two.png"), width: 80, height: 60)
    let out = try folder("out")

    let written = try await ConvertFilesIntent.convert(
      [(url: one, name: "one.png"), (url: two, name: "two.png")], with: "web jpeg", into: out, persistence: store
    )

    XCTAssertEqual(Set(written.map(\.lastPathComponent)), ["one.jpeg", "two.jpeg"])
    XCTAssertTrue(written.allSatisfy { OutputCheck.problem(with: $0, named: $0.lastPathComponent) == nil })
    XCTAssertTrue(exists(one) && exists(two), "the action works on copies")
  }

  func test_aPresetThatDoesNotExist_isSaidWithTheOnesThatDo() async throws {
    try await aPreset(named: "Web JPEG", to: .jpeg)
    let one = try Fixture.image(at: path("one.png"), width: 80, height: 60)
    do {
      _ = try await ConvertFilesIntent.convert([(url: one, name: "one.png")], with: "Nope", into: try folder("out"), persistence: store)
      XCTFail("a preset nobody made was run")
    } catch let error as ConversionIntentError {
      guard case .noSuchPreset(let asked, let available) = error else { return XCTFail("\(error)") }
      XCTAssertEqual(asked, "Nope")
      XCTAssertTrue(available.contains("Web JPEG"), available)
    }
  }

  func test_noFolder_isAsked() async throws {
    try await aPreset(named: "Web JPEG", to: .jpeg)
    let one = try Fixture.image(at: path("one.png"), width: 80, height: 60)
    do {
      _ = try await ConvertFilesIntent.convert([(url: one, name: "one.png")], with: "Web JPEG", into: nil, persistence: store)
      XCTFail("converted into nowhere")
    } catch let error as ConversionIntentError {
      guard case .noDestination = error else { return XCTFail("\(error)") }
    }
  }

  /// Seven of ten converted without a word is worse than none: nobody is
  /// watching an automation.
  func test_oneFileForgeCannotOpen_stopsTheLot() async throws {
    try await aPreset(named: "Web JPEG", to: .jpeg)
    let one = try Fixture.image(at: path("one.png"), width: 80, height: 60)
    let out = try folder("out")
    do {
      _ = try await ConvertFilesIntent.convert(
        [(url: one, name: "one.png"), (url: path("gone.png"), name: "gone.png")], with: "Web JPEG", into: out, persistence: store
      )
      XCTFail("part of the list was converted")
    } catch let error as ConversionIntentError {
      guard case .someRefused(let names) = error else { return XCTFail("\(error)") }
      XCTAssertEqual(names, "gone.png")
      XCTAssertEqual(contents(of: out), [], "something was written before the refusal")
    }
  }

  /// What Shortcuts reads to list the action is written by the build, and the
  /// build stops when it is not. Said here so that nobody takes the step out.
  func test_theBuildWritesWhatShortcutsReads() throws {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let script = try String(contentsOf: root.appendingPathComponent("Scripts/build_app.sh"), encoding: .utf8)
    XCTAssertTrue(script.contains("appintentsmetadataprocessor"))
    XCTAssertTrue(script.contains("ConvertFilesIntent"))
    let protocols = try String(contentsOf: root.appendingPathComponent("Resources/intents/protocols.json"), encoding: .utf8)
    XCTAssertTrue(protocols.contains("AppShortcutsProvider"))
  }
}
