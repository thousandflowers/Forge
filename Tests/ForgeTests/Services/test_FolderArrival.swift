import XCTest
@testable import Forge

/// A folder given words in a watched folder is converted whole, as if it had
/// been dropped on Forge, and without being dropped.
final class FolderArrivalTests: BaseTestCase {

  private func picture(_ url: URL, width: Int = 400) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Fixture.image(at: url, width: width, height: width / 2)
  }

  // MARK: - The one place it is decided

  func testAFolderIsTakenWholeWhenItsNameSaysSomething() throws {
    let worded = try folder("delivery_800px_privacy"), plain = try folder("delivery")
    XCTAssertTrue(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: false, renamed: false))
    XCTAssertFalse(Arrival.takesWhole(plain, presets: [], onlyWhenRenamed: false, renamed: true), "a folder that says nothing is looked inside, as before")
  }

  func testWhereOnlyRenamesCountItHasToHaveBeenRenamed() throws {
    let worded = try folder("delivery_privacy")
    XCTAssertFalse(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: true, renamed: false), "it came with that name")
    XCTAssertTrue(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: true, renamed: true))
  }

  func testAPresetsWordIsAWordForAFolderToo() throws {
    var web = RulePreset(name: "Web", description: "", category: .image)
    web.nameTrigger = "web"
    let named = try folder("clients_web")
    XCTAssertTrue(Arrival.takesWhole(named, presets: [web], onlyWhenRenamed: false, renamed: true))
    XCTAssertFalse(Arrival.takesWhole(named, presets: [], onlyWhenRenamed: false, renamed: true), "without the preset, web is a name")
  }

  func testAFileOrAnAppIsNotAFolderToTakeWhole() throws {
    let app = try folder("Tool_privacy.app")
    XCTAssertFalse(Arrival.takesWhole(app, presets: [], onlyWhenRenamed: false, renamed: true))
    let file = path("photo_privacy.png")
    try picture(file)
    XCTAssertFalse(Arrival.takesWhole(file, presets: [], onlyWhenRenamed: false, renamed: true))
  }

  func testTheWatchedFoldersOwnWordsCountForAFolderRenamedInIt() throws {
    let watched = try folder("inbox_privacy")
    try picture(watched.appendingPathComponent("set_100px/photo.png"))
    let plan = try FolderPlan.make(watched.appendingPathComponent("set_100px"), presets: [], wordsFrom: watched)
    XCTAssertEqual(plan.items.first?.words, ["_100px", "_privacy"])
    XCTAssertEqual(plan.output.lastPathComponent, "set (Forge)")
  }

  // MARK: - The watcher

  private func watch(_ watched: URL, subfolders: Bool = false) async throws -> (MonitoredFolderWatcher, Seen) {
    let seen = Seen(), watcher = MonitoredFolderWatcher()
    try await watcher.startWatching(
      folder: MonitoredFolder(url: watched, ruleId: UUID(), destinationMode: .copyTo, subfolders: subfolders ? .all : .none),
      takesWhole: Arrival.wholeFolders(presets: [], memory: nil)
    ) { url in await seen.add(url) }
    return (watcher, seen)
  }

  func testAFolderWithWordsMovedInIsHandedOverWholeNotFileByFile() async throws {
    let watched = try folder("watched"), outside = try folder("album_privacy")
    try picture(outside.appendingPathComponent("one.png"))
    try picture(outside.appendingPathComponent("two.png"))
    let (watcher, seen) = try await watch(watched, subfolders: true)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try FileManager.default.moveItem(at: outside, to: watched.appendingPathComponent("album_privacy"))

    let got = try await seen.wait(for: 1, timeout: 10)
    try await Task.sleep(nanoseconds: 2_000_000_000)
    let all = await seen.all()
    XCTAssertEqual(all.map(\.lastPathComponent), ["album_privacy"], "\(got)")
  }

  func testAFolderRenamedToSaySomethingIsHandedOver() async throws {
    let watched = try folder("watched")
    try picture(watched.appendingPathComponent("set/photo.png"))
    let (watcher, seen) = try await watch(watched)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try FileManager.default.moveItem(at: watched.appendingPathComponent("set"), to: watched.appendingPathComponent("set_800px"))

    let got = try await seen.wait(for: 1, timeout: 10)
    XCTAssertEqual(got.map(\.lastPathComponent), ["set_800px"])
  }

  func testAFolderThatSaysNothingIsStillLookedInside() async throws {
    let watched = try folder("watched"), outside = try folder("album")
    try picture(outside.appendingPathComponent("one.png"))
    let (watcher, seen) = try await watch(watched, subfolders: true)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try FileManager.default.moveItem(at: outside, to: watched.appendingPathComponent("album"))

    let got = try await seen.wait(for: 1, timeout: 10)
    XCTAssertEqual(got.map(\.lastPathComponent), ["one.png"])
  }

  // MARK: - forge watch, the whole way

  func testRenamingAFolderInAWatchedOneConvertsItBesideIt() async throws {
    let watched = try folder("watched")
    try picture(watched.appendingPathComponent("set/photo.png"))
    try Data("{}".utf8).write(to: watched.appendingPathComponent("set/notes.json"))
    let runner = WatchRunner(preset: RulePreset.make(format: .png, category: .image), mode: .copyTo, destination: nil,
                             settings: AppSettings(), onlyWhenRenamed: true, persistence: store)
    let running = Task { try await runner.run(folder: MonitoredFolder(url: watched, ruleId: UUID(), destinationMode: .copyTo, onlyWhenRenamed: true)) }
    defer { running.cancel() }

    try await Task.sleep(nanoseconds: 1_200_000_000)
    try FileManager.default.moveItem(at: watched.appendingPathComponent("set"), to: watched.appendingPathComponent("set_100px"))

    let out = watched.appendingPathComponent("set (Forge)")
    let deadline = Date().addingTimeInterval(20)
    while contents(of: out) != ["notes.json", "photo-100.png"], Date() < deadline {
      try await Task.sleep(nanoseconds: 300_000_000)
    }
    XCTAssertEqual(contents(of: out), ["notes.json", "photo-100.png"])
    XCTAssertEqual(contents(of: watched.appendingPathComponent("set_100px")), ["notes.json", "photo.png"], "the original is as it was")
    XCTAssertEqual(contents(of: watched), ["set (Forge)", "set_100px"], "and nothing came out of what Forge wrote")
  }
}

private actor Seen {
  private var urls: [URL] = []
  func add(_ url: URL) { urls.append(url) }
  func all() -> [URL] { urls }
  func wait(for count: Int, timeout: TimeInterval) async throws -> [URL] {
    let deadline = Date().addingTimeInterval(timeout)
    while urls.count < count, Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
    return urls
  }
}
