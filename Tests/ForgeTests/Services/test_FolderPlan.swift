import XCTest
import ImageIO
@testable import Forge

/// A dropped folder: what is planned for every file in it, and what comes out.
final class FolderPlanTests: BaseTestCase {

  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  private func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  private func picture(_ url: URL, width: Int = 64) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Fixture.image(at: url, width: width, height: width / 2)
  }

  func testHiddenFilesLinksAndTheInsideOfPackagesAreLeftOut() throws {
    let root = try folder("delivery_800px")
    try picture(root.appendingPathComponent("photo.png"))
    try write("x", to: root.appendingPathComponent(".DS_Store"))
    try write("x", to: root.appendingPathComponent(".hidden/inside.txt"))
    try write("x", to: root.appendingPathComponent("Tool.app/Contents/Info.plist"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.png"), withDestinationURL: root.appendingPathComponent("photo.png"))
    let outside = try folder("outside")
    try picture(outside.appendingPathComponent("far.png"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("away"), withDestinationURL: outside)

    let plan = try FolderPlan.make(root, presets: [])
    XCTAssertEqual(plan.items.map(\.source.lastPathComponent), ["photo.png", "Tool.app"])
    XCTAssertEqual(plan.items.last?.action, .copy, "a package is one file, and Forge does not convert it")
    XCTAssertEqual(plan.items.last?.kind.many, "packages")
  }

  func testWhatComesOutIsBesideItLaidOutTheSameWithoutTheWords() throws {
    let root = try folder("delivery_800px")
    try picture(root.appendingPathComponent("rossi_q80/photo.png"))

    let plan = try FolderPlan.make(root, presets: [])
    XCTAssertEqual(plan.output, path("delivery (Forge)").standardizedFileURL)
    XCTAssertEqual(plan.items.first?.folder, path("delivery (Forge)/rossi").standardizedFileURL)
    XCTAssertEqual(plan.items.first?.words, ["_800px", "_q80"])
  }

  func testNothingIsWrittenOverAFolderOrAFileAlreadyThere() throws {
    let root = try folder("delivery_800px")
    _ = try folder("delivery (Forge)")
    try picture(root.appendingPathComponent("rossi_800px/a.png"))
    try picture(root.appendingPathComponent("rossi_q80/b.png"))

    let plan = try FolderPlan.make(root, presets: [])
    XCTAssertEqual(plan.output.lastPathComponent, "delivery (Forge) 2")
    XCTAssertEqual(Set(plan.items.map(\.folder.lastPathComponent)), ["rossi", "rossi 2"], "two folders are not poured into one")
  }

  func testAFolderConvertsWhatItCanAndCopiesTheRest() async throws {
    let root = try folder("delivery_100px_privacy")
    try picture(root.appendingPathComponent("photo.png"), width: 400)
    try picture(root.appendingPathComponent("inside_q60/deep_50px.png"), width: 400)
    try write("{}", to: root.appendingPathComponent("notes.json"))

    let plan = try FolderPlan.make(root, presets: [])
    XCTAssertEqual(plan.summary, "3 files: 1 image → _50px + _q60 + _privacy · 1 data file copied unchanged · 1 image → _100px + _privacy")

    let outcome = await plan.run(coordinator: coordinator(), limit: 2)
    XCTAssertEqual(outcome.failed, 0)
    XCTAssertEqual(outcome.converted, 2)
    let out = plan.output
    // Named as one file resized alone is: with its width after it.
    XCTAssertEqual(contents(of: out), ["inside", "notes.json", "photo-100.png"])
    XCTAssertEqual(width(of: out.appendingPathComponent("photo-100.png")), 100)
    // The size its name already says is not said again after it.
    XCTAssertEqual(contents(of: out.appendingPathComponent("inside")), ["deep_50px.png"], "the file's own words stay, as they do for one file alone")
    XCTAssertEqual(width(of: out.appendingPathComponent("inside/deep_50px.png")), 50, "the file's own word beats the folder's")
    XCTAssertEqual(contents(of: root), ["inside_q60", "notes.json", "photo.png"], "the original is as it was")
    XCTAssertEqual(width(of: root.appendingPathComponent("photo.png")), 400)
  }

  func testAPresetDroppedOnTakesWhatItCanAndRecordsTheFolder() async throws {
    let root = try folder("shoot")
    try picture(root.appendingPathComponent("a.png"), width: 300)
    try write("{}", to: root.appendingPathComponent("b.json"))
    var small = RulePreset.make(format: .jpeg, category: .image)
    small.name = "Small"

    let plan = try FolderPlan.make(root, preset: small, presets: [small])
    XCTAssertEqual(plan.summary, "2 files: 1 image → Small · 1 data file copied unchanged")
    let outcome = await plan.run(coordinator: coordinator(), limit: 1, presetId: small.id)
    XCTAssertEqual(contents(of: plan.output), ["a.jpg", "b.json"])
    XCTAssertEqual(outcome.summary, "2 files: 1 image → Small · 1 data file copied unchanged")
    XCTAssertEqual(outcome.done(into: "“x”"), "Everything is in “x”, beside the original.")

    let history = try await store.loadHistory()
    XCTAssertEqual(history.first?.folder, FolderRun(root: root.standardizedFileURL, presetId: small.id), "so the whole folder can be run again")
  }

  func testAFileTheProcessorsRefuseIsCopiedNotAnError() async throws {
    let root = try folder("clips_mute")
    try write("not a film", to: root.appendingPathComponent("broken.mov"))

    let plan = try FolderPlan.make(root, presets: [])
    let outcome = await plan.run(coordinator: coordinator(), limit: 1)
    XCTAssertEqual(outcome.failed, 0)
    XCTAssertEqual(contents(of: plan.output), ["broken.mov"])
  }

  /// A size is a promise about what comes out. A file that cannot be made
  /// that small is still copied, so that the folder is whole, and it is said:
  /// what is in the folder is over the size its name asks for.
  func testAFileThatCannotBeMadeThatSmallIsCopiedAndSaid() async throws {
    let root = try folder("upload_2KB")
    try Fixture.noise(at: root.appendingPathComponent("photo.png"), width: 400, height: 300)

    let plan = try FolderPlan.make(root, presets: [])
    let outcome = await plan.run(coordinator: coordinator(), limit: 1)
    XCTAssertEqual(contents(of: plan.output), ["photo.png"])
    XCTAssertEqual(outcome.failed, 1, "the size was not kept")
    XCTAssertEqual(outcome.summary, "1 file: 1 image over the size asked for, copied unchanged")
    XCTAssertEqual(outcome.reasons.count, 1)
    XCTAssertTrue(outcome.reasons.first?.contains("photo.png under") ?? false, "\(outcome.reasons)")
    XCTAssertEqual(outcome.said.components(separatedBy: "\n").count, 2, "the summary, and why")
    XCTAssertEqual(
      outcome.done(into: "“upload (Forge)”"),
      "1 file is over the size asked for and was copied as it is. Everything is in “upload (Forge)”, beside the original.",
      "it was written, so it is not said to be missing"
    )
  }

  /// As light as it goes, with a size to aim for: the size is an aim there
  /// and not a promise, and a file left as it was is not one that failed.
  func testAFileLeftAloneIsNotOverAnything() async throws {
    let root = try folder("upload")
    try Fixture.noise(at: root.appendingPathComponent("photo.png"), width: 400, height: 300)
    var lighter = RulePreset(name: "Lighter", description: "", category: .image, actions: [.limitSize(bytes: 2000)])
    lighter.onlyIfLighter = true

    let outcome = await (try FolderPlan.make(root, preset: lighter, presets: [lighter])).run(coordinator: coordinator(), limit: 1)
    XCTAssertEqual(outcome.failed, 0)
    XCTAssertEqual(outcome.reasons, [])
    XCTAssertEqual(outcome.summary, "1 file: 1 image copied unchanged")
  }

  /// One that fails and is under the size as it is breaks no promise.
  func testAFileUnderTheSizeAlreadyThatCannotBeReadIsOnlyCopied() async throws {
    let root = try folder("upload_2MB")
    try write("not a picture", to: root.appendingPathComponent("broken.png"))

    let outcome = await (try FolderPlan.make(root, presets: [])).run(coordinator: coordinator(), limit: 1)
    XCTAssertEqual(outcome.failed, 0)
    XCTAssertEqual(outcome.reasons, [])
    XCTAssertEqual(outcome.summary, "1 file: 1 image copied unchanged")
  }

  func testAPlainFolderAsksNothing() throws {
    let root = try folder("photos")
    try picture(root.appendingPathComponent("a.png"))
    let plan = try FolderPlan.make(root, presets: [])
    XCTAssertEqual(plan.toConvert, 0)
    XCTAssertEqual(plan.summary, "1 file: 1 image copied unchanged")
  }
}
