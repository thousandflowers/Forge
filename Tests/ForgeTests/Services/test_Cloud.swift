import UniformTypeIdentifiers
import XCTest
@testable import Forge

/// A stand-in for iCloud: a file is away until it is said to have come, and
/// what goes wrong is whatever the test says went wrong.
final class FakeCloud: @unchecked Sendable {
  private let lock = NSLock()
  private var away: Set<String> = []
  private var requests: [String] = []
  private var reason: String?

  private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

  func keepAway(_ url: URL) { lock.withLock { _ = away.insert(Self.key(url)) } }
  func arrive(_ url: URL) { lock.withLock { _ = away.remove(Self.key(url)) } }
  func fail(saying reason: String?) { lock.withLock { self.reason = reason } }
  /// What was asked for, in order.
  var asked: [String] { lock.withLock { requests.map { ($0 as NSString).lastPathComponent } } }

  /// With waits short enough for a test: a tenth of a second where the real
  /// one is ten.
  var cloud: Cloud {
    Cloud(
      isAway: { url in self.lock.withLock { self.away.contains(Self.key(url)) } },
      fetch: { url in self.lock.withLock { self.requests.append(Self.key(url)) } },
      failure: { _ in self.lock.withLock { self.reason } },
      step: .milliseconds(20), quiet: .milliseconds(150), patience: .milliseconds(300), retry: .milliseconds(150)
    )
  }
}

/// What was said while a file was waited for.
actor Said {
  private(set) var lines: [String] = []
  func add(_ line: String) { lines.append(line) }
}

/// A file kept in iCloud whose bytes are not on this Mac yet.
final class CloudTests: BaseTestCase {
  func test_aFileThatIsHere_isNotWaitedFor() async throws {
    let file = try Fixture.image(at: path("a.png"))
    XCTAssertFalse(Cloud.real.isAway(file), "a file in a temporary folder is not in iCloud")
    let outcome = await Cloud.real.bring(file, within: .seconds(5))
    XCTAssertEqual(outcome, .here)
  }

  func test_aFileThatIsAway_isAskedForOnceAndWaitedFor() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    Task {
      try? await Task.sleep(nanoseconds: 80_000_000)
      fake.arrive(file)
    }
    let outcome = await fake.cloud.bring(file, within: .seconds(5))
    XCTAssertEqual(outcome, .here)
    XCTAssertEqual(fake.asked, ["a.png"])
  }

  /// Not waited for longer than it was said to be: nothing hangs on iCloud.
  func test_aFileThatDoesNotCome_isGivenUpOnInTime() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    let started = Date()
    let outcome = await fake.cloud.bring(file, within: .milliseconds(200))
    XCTAssertEqual(outcome, .away(nil))
    XCTAssertLessThan(Date().timeIntervalSince(started), 2)
  }

  func test_whatICloudSaysWentWrong_isSaid() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    fake.fail(saying: "The Internet connection appears to be offline.")
    let outcome = await fake.cloud.bring(file, within: .milliseconds(200))
    XCTAssertEqual(outcome, .away("The Internet connection appears to be offline."))
  }

  func test_aFileTakenAwayWhileItIsWaitedFor_isLeft() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    try FileManager.default.removeItem(at: file)
    let outcome = await fake.cloud.bring(file, within: .seconds(5))
    XCTAssertEqual(outcome, .gone)
  }

  func test_theSentences() {
    XCTAssertEqual(Cloud.waiting, "Waiting for iCloud. It will be converted when it is downloaded.")
    XCTAssertEqual(Cloud.couldNot("a.png", nil), "Could not download “a.png” from iCloud.")
    XCTAssertEqual(
      Cloud.couldNot("a.png", "The Internet connection appears to be offline."),
      "Could not download “a.png” from iCloud. The Internet connection appears to be offline."
    )
  }

  /// A day is the longest a file is waited for, and that it was given up on
  /// is said too.
  func test_aFileNeverComing_isGivenUpOn_andThatIsSaid() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    var cloud = fake.cloud
    cloud.longest = .milliseconds(500)
    let said = Said()
    let came = await cloud.whenHere(file) { await said.add($0) }
    XCTAssertFalse(came)
    let lines = await said.lines
    XCTAssertEqual(lines, [Cloud.waiting, Cloud.gaveUp("a.png")])
  }

  /// Stopped while it waits, it says nothing more and is not a failure.
  func test_aWaitThatIsStopped_saysNothing() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud()
    fake.keepAway(file)
    var cloud = fake.cloud
    cloud.quiet = .seconds(5)
    let said = Said()
    let waiting = Task { [cloud] in await cloud.whenHere(file) { await said.add($0) } }
    try await Task.sleep(nanoseconds: 150_000_000)
    waiting.cancel()
    let came = await waiting.value
    XCTAssertFalse(came)
    let lines = await said.lines
    XCTAssertEqual(lines, [])
  }

  // MARK: - Opening a file that is away

  /// Opening a file reads its first bytes, to know a picture by what is in it
  /// and how large it is. A file that is away is not read: that would wait on
  /// its download, with no end where there is no connection.
  func test_aFileThatIsAway_isOpenedWithoutBeingRead() throws {
    let fake = FakeCloud()
    let picture = try Fixture.image(at: path("a.png"), width: 400, height: 300)
    let misnamed = path("notes.txt")
    try FileManager.default.copyItem(at: picture, to: misnamed)

    XCTAssertEqual(try ProcessableFile(url: picture, cloud: fake.cloud).dimensions, Dimensions(width: 400, height: 300))
    XCTAssertTrue(try ProcessableFile(url: misnamed, cloud: fake.cloud).fileType.conforms(to: .image), "known by its first bytes")

    fake.keepAway(picture)
    fake.keepAway(misnamed)
    let away = try ProcessableFile(url: picture, cloud: fake.cloud)
    XCTAssertNil(away.dimensions)
    XCTAssertEqual(away.fileType, .png, "by its name, which is all there is of it here")
    XCTAssertFalse(try ProcessableFile(url: misnamed, cloud: fake.cloud).fileType.conforms(to: .image))
  }

  /// And when it has come it is read, so what is done to it is what would
  /// have been done had it been here: a width is of the picture it is.
  func test_aFileOpenedWhileAway_isReadWhenItHasCome() async throws {
    let file = try Fixture.image(at: path("a.png"), width: 400, height: 300), fake = FakeCloud(), out = try folder("out")
    fake.keepAway(file)
    let opened = try ProcessableFile(url: file, cloud: fake.cloud)
    XCTAssertNil(opened.dimensions)
    Task {
      try? await Task.sleep(nanoseconds: 100_000_000)
      fake.arrive(file)
    }
    let entry = try await coordinator(fake).processFile(
      opened, with: .make(format: .jpeg, resize: ResizeSpec(width: 100), category: .image), destinationMode: .copyTo, destinationURL: out
    ) { _ in }
    let output = try XCTUnwrap(entry.outputURL)
    let made = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    XCTAssertEqual([made.width, made.height], [100, 75])
  }

  /// Stopped by whoever asked, it was stopped: not a download that failed.
  func test_aConversionStoppedWhileItWaits_wasStopped_notFailed() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud(), out = try folder("out")
    fake.keepAway(file)
    var cloud = fake.cloud
    cloud.patience = .seconds(10)
    let coordinator = ProcessingCoordinator(settings: AppSettings(), persistence: store, cloud: cloud)
    let opened = try ProcessableFile(url: file, cloud: cloud)
    let converting = Task { try await coordinator.processFile(opened, with: .make(format: .jpeg, category: .image), destinationMode: .copyTo, destinationURL: out) { _ in } }
    try await Task.sleep(nanoseconds: 200_000_000)
    converting.cancel()
    do {
      _ = try await converting.value
      XCTFail("converted a file that is not here")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), [])
  }

  // MARK: - Converted by hand, and from the command line

  private func coordinator(_ fake: FakeCloud) -> ProcessingCoordinator {
    ProcessingCoordinator(settings: AppSettings(), persistence: store, cloud: fake.cloud)
  }

  /// What `forge convert` and a drop on the window come to: a sentence, in
  /// time, with nothing written and the original as it was.
  func test_aConversionOfAFileThatDoesNotCome_failsWithASentence() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud(), out = try folder("out")
    let before = try Data(contentsOf: file)
    fake.keepAway(file)
    do {
      _ = try await coordinator(fake).processFile(
        try ProcessableFile(url: file), with: .make(format: .jpeg, category: .image), destinationMode: .copyTo, destinationURL: out
      ) { _ in }
      XCTFail("converted a file that is not here")
    } catch {
      XCTAssertEqual(error.localizedDescription, "Could not download “a.png” from iCloud.")
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), [])
    XCTAssertEqual(try Data(contentsOf: file), before)
    XCTAssertEqual(fake.asked, ["a.png"])
  }

  func test_aConversionWaitsForAFileThatComes() async throws {
    let file = try Fixture.image(at: path("a.png")), fake = FakeCloud(), out = try folder("out")
    fake.keepAway(file)
    Task {
      try? await Task.sleep(nanoseconds: 100_000_000)
      fake.arrive(file)
    }
    let entry = try await coordinator(fake).processFile(
      try ProcessableFile(url: file), with: .make(format: .jpeg, category: .image), destinationMode: .copyTo, destinationURL: out
    ) { _ in }
    XCTAssertEqual(entry.status, .completed)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["a.jpeg"])
  }
}

/// `forge watch`: the same file, left the same way, with the same sentence.
final class CloudInForgeWatchTests: BaseTestCase {
  func test_forgeWatch_leavesAFileThatIsAway_andConvertsItWhenItComes() async throws {
    let watched = try folder("watched"), fake = FakeCloud()
    let source = try Fixture.image(at: watched.appendingPathComponent("a.png"), width: 400, height: 300)
    let before = try Data(contentsOf: source)
    let runner = WatchRunner(preset: RulePreset.make(format: .png, category: .image), mode: .copyTo, destination: nil,
                             settings: AppSettings(), onlyWhenRenamed: true, persistence: store, cloud: fake.cloud)
    let running = Task { try await runner.run(folder: MonitoredFolder(url: watched, ruleId: UUID(), destinationMode: .copyTo, onlyWhenRenamed: true)) }
    defer { running.cancel() }

    try await Task.sleep(nanoseconds: 1_200_000_000)
    let named = watched.appendingPathComponent("a_100px.png")
    fake.keepAway(named)
    try FileManager.default.moveItem(at: source, to: named)

    try await Task.sleep(nanoseconds: 3_000_000_000)
    XCTAssertEqual(contents(of: watched), ["a_100px.png"], "nothing made of a file that is not here")
    XCTAssertEqual(try Data(contentsOf: named), before)
    XCTAssertEqual(fake.asked.first, "a_100px.png")

    fake.arrive(named)
    let deadline = Date().addingTimeInterval(20)
    func widths() -> [Int] {
      contents(of: watched).compactMap { name in
        CGImageSourceCreateWithURL(watched.appendingPathComponent(name) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }?.width
      }
    }
    while !widths().contains(100), Date() < deadline { try await Task.sleep(nanoseconds: 300_000_000) }
    XCTAssertTrue(widths().contains(100), "converted once it had come: \(contents(of: watched))")
  }
}

/// The same, where Forge converts on its own: nothing is done to a file that
/// is not here, a card says it is waited for, and it is converted when it
/// comes.
@MainActor
final class CloudInAWatchedFolderTests: BaseTestCase {
  private var model: AppModel!
  private var home: URL!
  private let fake = FakeCloud()

  private func watch(_ tune: (inout Cloud) -> Void = { _ in }) throws {
    var cloud = fake.cloud
    tune(&cloud)
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false), cloud: cloud)
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    home = try folder("watched")
    model.addFolder(url: home, presetID: AppModel.noPreset, mode: .copyTo, destination: home, subfolders: .none, converts: .renamedOrPlaced)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    self.model = model
  }

  private func waitFor(_ seconds: Double = 12, _ done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
  }

  private func contents() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
  }

  /// A placeholder renamed with a word: left exactly as it was named, said to
  /// be waited for, and done when it has come.
  func test_aRenamedFileThatIsAway_isWaitedFor_thenConverted() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    let named = home.appendingPathComponent("a_gray.png")
    fake.keepAway(named)
    try FileManager.default.moveItem(at: source, to: named)

    try await waitFor { !self.model.results.cards.isEmpty }
    XCTAssertEqual(model.results.cards.first?.lines, [Cloud.waiting])
    XCTAssertEqual(contents(), ["a_gray.png"], "nothing made, and the name as it was typed")
    XCTAssertEqual(model.history.count, 0)
    XCTAssertEqual(fake.asked.first, "a_gray.png")

    fake.arrive(named)
    try await waitFor { self.model.history.count == 1 }
    XCTAssertEqual(model.history.first?.status, .completed)
    XCTAssertEqual(contents(), ["a.png"], "what was made, under the name without the word")
  }

  /// Renamed to another kind of file, which is a rename Forge finishes
  /// itself: not begun on a file that is not here.
  func test_aFileThatIsAway_renamedToAnotherKind_isNotHalfRenamed() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    let before = try Data(contentsOf: source)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    let named = home.appendingPathComponent("a.jpg")
    fake.keepAway(named)
    try FileManager.default.moveItem(at: source, to: named)

    try await waitFor { !self.model.results.cards.isEmpty }
    try await Task.sleep(nanoseconds: 600_000_000)
    XCTAssertEqual(contents(), ["a.jpg"])
    XCTAssertEqual(try Data(contentsOf: named), before, "not a byte of it touched")
    XCTAssertEqual(model.results.cards.first?.lines, [Cloud.waiting])
  }

  /// iCloud says why: the card says that, once, and the file is still waited
  /// for.
  func test_whatWentWrongIsSaid_andTheFileIsStillWaitedFor() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    let named = home.appendingPathComponent("a_gray.png")
    fake.keepAway(named)
    fake.fail(saying: "The Internet connection appears to be offline.")
    try FileManager.default.moveItem(at: source, to: named)

    try await waitFor { !self.model.results.cards.isEmpty }
    XCTAssertEqual(model.results.cards.first?.lines, [Cloud.couldNot("a_gray.png", "The Internet connection appears to be offline.")])
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertEqual(model.results.cards.count, 1, "said once, however long it takes")

    fake.fail(saying: nil)
    fake.arrive(named)
    try await waitFor { self.model.history.count == 1 }
    XCTAssertEqual(model.history.first?.status, .completed)
  }

  /// A folder of them is one card, and not one for each.
  func test_manyFilesWaitedFor_areOneCard() async throws {
    let names = ["a", "b", "c"]
    let sources = try names.map { try Fixture.image(at: try folder("watched").appendingPathComponent("\($0).png"), width: 400, height: 300) }
    // Quiet for long enough that all three are heard before the first is
    // spoken of, however late a busy Mac says a file was renamed; and no
    // second asking while the test looks.
    try watch { $0.quiet = .milliseconds(1500); $0.retry = .seconds(20) }
    try await Task.sleep(nanoseconds: 800_000_000)
    for (name, source) in zip(names, sources) {
      let named = home.appendingPathComponent("\(name)_gray.png")
      fake.keepAway(named)
      try FileManager.default.moveItem(at: source, to: named)
    }
    try await waitFor { !self.model.results.cards.isEmpty }
    try await Task.sleep(nanoseconds: 1_000_000_000)
    XCTAssertEqual(model.results.cards.count, 1)
    XCTAssertEqual(model.results.cards.first?.lines, [Cloud.waiting, Cloud.more(2)])

    for name in names { fake.arrive(home.appendingPathComponent("\(name)_gray.png")) }
    try await waitFor { self.model.history.count == 3 }
    XCTAssertEqual(model.history.count, 3, "each of them converted when it came")
  }

  /// Wanted twice over, as a rename heard and as a file that came: both are
  /// answered when it is here, and neither is dropped for the other.
  func test_aFileWantedTwice_isTakenUpByBoth() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    let named = home.appendingPathComponent("a_gray.png")
    fake.keepAway(named)
    try FileManager.default.moveItem(at: source, to: named)
    // The rename as the Finder tells it, before the folder has seen the file.
    await model.renamedByHand(named, before: "a.png")

    try await waitFor { !self.model.results.cards.isEmpty }
    try await Task.sleep(nanoseconds: 1_500_000_000)
    fake.arrive(named)
    try await waitFor { self.model.history.count == 1 }
    XCTAssertEqual(model.history.first?.status, .completed, "the folder's turn was not lost to the rename's")
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertEqual(model.history.count, 1, "and it is done once")
  }

  /// A folder that is switched off no longer waits for what was in it.
  func test_aFolderSwitchedOff_stopsWaiting() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    let named = home.appendingPathComponent("a_gray.png")
    fake.keepAway(named)
    try FileManager.default.moveItem(at: source, to: named)
    try await waitFor { !self.model.results.cards.isEmpty }

    model.folders.forEach { model.toggleFolder($0, active: false) }
    try await Task.sleep(nanoseconds: 400_000_000)
    let asked = fake.asked.count
    fake.arrive(named)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertEqual(model.history.count, 0)
    XCTAssertEqual(contents(), ["a_gray.png"])
    XCTAssertEqual(fake.asked.count, asked, "and it is not asked for again")
  }

}
