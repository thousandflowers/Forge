import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// The original is the one thing a conversion must never cost. These run the
/// coordinator against a disk that is really full, a folder that really cannot
/// be written to, and a name that really is too long, and look at what is left.
final class DataLossTests: BaseTestCase {

  private var volume: SmallVolume?

  override func tearDownWithError() throws {
    volume?.detach()
    volume = nil
    try super.tearDownWithError()
  }

  /// A disk image of `megabytes`, mounted inside this test's workspace.
  private func smallDisk(megabytes: Int) throws -> URL {
    let made = try SmallVolume(in: workspace, megabytes: megabytes)
    volume = made
    return made.mountPoint
  }

  /// What a test can see in a folder, without the volume's own bookkeeping.
  private func visible(in folder: URL) -> [String] {
    contents(of: folder).filter { !$0.hasPrefix(".") || $0.hasPrefix(".forge-") }
  }

  /// What came of a conversion: the file it made, or why it did not.
  private struct Outcome {
    var output: URL?
    var failure: String?
    var converted: Bool { failure == nil }
  }

  private func convert(
    _ source: URL, to format: UTType, quality: Int? = nil, category: PresetCategory = .image,
    _ mode: DestinationMode, into folder: URL?
  ) async -> Outcome {
    do {
      let entry = try await coordinator().processFile(
        try ProcessableFile(url: source),
        with: .make(format: format, quality: quality, category: category),
        destinationMode: mode,
        destinationURL: folder
      ) { _ in }
      return Outcome(output: entry.outputURL, failure: entry.status == .completed ? nil : (entry.errorMessage ?? "\(entry.status)"))
    } catch {
      return Outcome(output: nil, failure: error.localizedDescription)
    }
  }

  // MARK: - A full disk

  /// The bug the launch audit found: moving a big picture onto a disk with too
  /// little room wrote an empty or cut-short file, reported it converted, and
  /// deleted the original.
  func test_movingOntoAFullDisk_keepsTheOriginal() async throws {
    let disk = try smallDisk(megabytes: 20)
    let source = try Fixture.noise(at: path("big.png"), width: 4500, height: 4500)
    let before = try Data(contentsOf: source)

    // At full quality the JPEG of this noise is well over the disk's 20 MB.
    // At the usual quality it is 13 MB and fits, which the first version of
    // this test never noticed: Forge was refusing it for the original's size.
    let entry = await convert(source, to: .jpeg, quality: 100, .moveTo, into: disk)

    XCTAssertFalse(entry.converted, "a file that did not fit was reported as converted")
    XCTAssertTrue(exists(source), "the original was deleted although its copy never arrived")
    XCTAssertEqual(try? Data(contentsOf: source), before)
    XCTAssertEqual(visible(in: disk), [], "a partial output was left on the disk")
    let message = entry.failure ?? ""
    XCTAssertTrue(message.localizedCaseInsensitiveContains("space"), "the message does not say the disk is full: \(message)")
  }

  /// Copying onto a full disk loses nothing, but must not claim success either.
  func test_copyingOntoAFullDisk_isAFailure() async throws {
    let disk = try smallDisk(megabytes: 20)
    let source = try Fixture.noise(at: path("big.png"), width: 4500, height: 4500)

    let entry = await convert(source, to: .jpeg, quality: 100, .copyTo, into: disk)

    XCTAssertFalse(entry.converted)
    XCTAssertEqual(visible(in: disk), [], "a cut-short JPEG was handed over")
  }

  /// The same picture at the usual quality is 13 MB, fits, and is moved: the
  /// check that keeps an original safe must not be what stops a conversion.
  func test_movingOntoADiskWithJustEnoughRoom_moves() async throws {
    let disk = try smallDisk(megabytes: 20)
    let source = try Fixture.noise(at: path("big.png"), width: 4500, height: 4500)

    let entry = await convert(source, to: .jpeg, .moveTo, into: disk)

    XCTAssertTrue(entry.converted, entry.failure ?? "")
    let output = try XCTUnwrap(entry.output)
    XCTAssertNil(OutputCheck.problem(with: output, named: output.lastPathComponent))
    XCTAssertFalse(exists(source), "a move that worked left the original behind")
  }

  /// A small file that grows - a gradient PNG of a megabyte into a hundred
  /// megabytes of BMP - finds out there is no room only by being written.
  /// What was written is looked at before the original goes.
  func test_anOutputThatOutgrowsTheDisk_keepsTheOriginal() async throws {
    let disk = try smallDisk(megabytes: 40)
    let source = try Fixture.image(at: path("small.png"), width: 6000, height: 6000)
    XCTAssertLessThan(size(of: source), 4_000_000, "the fixture has to be small enough to pass the estimate")
    let before = try Data(contentsOf: source)

    let entry = await convert(source, to: .bmp, .moveTo, into: disk)

    XCTAssertFalse(entry.converted, "144 MB of BMP was reported as written to a 40 MB disk")
    XCTAssertTrue(exists(source), "the original was deleted although its copy never arrived")
    XCTAssertEqual(try? Data(contentsOf: source), before)
    XCTAssertEqual(visible(in: disk), [], "a partial output was left on the disk")
    let said = entry.failure ?? ""
    XCTAssertTrue(said.localizedCaseInsensitiveContains("ran out of space"), said)
  }

  /// A disk that is as good as full is refused before a byte is written, in
  /// a sentence about space.
  func test_aDiskWithNoRoom_isRefusedBeforeWriting() async throws {
    let disk = try smallDisk(megabytes: 20)
    try SmallVolume.fill(disk.appendingPathComponent("filler"), leaving: 1_000_000)
    let source = try Fixture.noise(at: path("photo.png"), width: 1500, height: 1500)

    let entry = await convert(source, to: .tiff, .moveTo, into: disk)

    XCTAssertFalse(entry.converted)
    XCTAssertTrue(exists(source))
    XCTAssertTrue(entry.failure?.localizedCaseInsensitiveContains("not enough space") == true, entry.failure ?? "")
  }

  /// And a disk with room for the result is not refused because the original
  /// would not have fitted. Forge asked for room the size of the original:
  /// a film of five gigabytes could not become a song of fifty megabytes on a
  /// disk with four free.
  func test_aBigFileThatBecomesASmallOne_isNotRefusedForItsOwnSize() async throws {
    let disk = try smallDisk(megabytes: 40)
    let source = try Fixture.noise(at: path("big.png"), width: 4500, height: 4500)   // about 60 MB
    XCTAssertGreaterThan(size(of: source), 45_000_000, "the fixture has to be bigger than the disk")

    do {
      let entry = try await coordinator().processFile(
        try ProcessableFile(url: source),
        with: .make(format: .jpeg, resize: ResizeSpec(width: 400, height: nil), category: .image),
        destinationMode: .copyTo,
        destinationURL: disk
      ) { _ in }
      XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
      let output = try XCTUnwrap(entry.outputURL)
      XCTAssertNil(OutputCheck.problem(with: output, named: output.lastPathComponent))
      XCTAssertLessThan(size(of: output), 2_000_000)
    } catch {
      XCTFail("a 60 MB picture headed for a small JPEG was turned down on a 40 MB disk: \(error.localizedDescription)")
    }
  }

  // MARK: - What the output is checked for

  func test_anEmptyOutput_isNotAFile() throws {
    let empty = path("empty.jpeg")
    FileManager.default.createFile(atPath: empty.path, contents: Data())
    XCTAssertNotNil(OutputCheck.problem(with: empty, named: "photo.jpeg"))
  }

  func test_aCutShortPicture_isNotAFile() throws {
    let whole = try Fixture.noise(at: path("whole.png"), width: 300, height: 300)
    let data = try Data(contentsOf: whole)
    let cut = path("cut.png")
    try data.prefix(data.count / 2).write(to: cut)
    XCTAssertNotNil(OutputCheck.problem(with: cut, named: "cut.png"))
  }

  func test_aWholePicture_passes() throws {
    let whole = try Fixture.noise(at: path("whole.png"), width: 300, height: 300)
    XCTAssertNil(OutputCheck.problem(with: whole, named: "whole.png"))
  }

  /// What a file is called counts as well as how it begins. A letter that
  /// opens "FORM 1040" was taken for a sound file with the wrong length, and
  /// a perfectly good conversion was refused.
  func test_textThatBeginsLikeAnotherFormat_passes() throws {
    for (name, opening) in ["form.txt": "FORM 1040, page one of two.", "notes.md": "GIF89a is how a GIF begins.", "about.csv": "%PDF-1.7,is,a,header"] {
      let url = path(name)
      try Data(opening.utf8).write(to: url)
      XCTAssertNil(OutputCheck.problem(with: url, named: name), name)
    }
  }

  /// A page with no words on it is an empty text file, and that is an answer.
  func test_anEmptyTextFile_passes_andAnEmptyPictureDoesNot() {
    let cases = [
      "nothing.txt": true, "nothing.csv": true, "nothing.json": true, "nothing.kindnobodyknows": true,
      "nothing.png": false, "nothing.mp4": false, "nothing.pdf": false, "nothing.docx": false,
    ]
    for (name, isFine) in cases {
      let url = path(name)
      FileManager.default.createFile(atPath: url.path, contents: Data())
      XCTAssertEqual(OutputCheck.problem(with: url, named: name) == nil, isFine, name)
    }
  }

  /// A film whose first box claims more than a disk can hold is not whole,
  /// and saying so must not close Forge.
  func test_aBoxWithAnImpossibleSize_isNotAFile() throws {
    let url = path("broken.mp4")
    var bytes = Data([0, 0, 0, 1]) + Data("ftyp".utf8)
    bytes += Data(repeating: 0xFF, count: 8)          // a 64-bit size with every bit set
    bytes += Data(count: 64)
    try bytes.write(to: url)
    XCTAssertNotNil(OutputCheck.problem(with: url, named: "broken.mp4"))
  }

  /// A film that is whole passes: the check that keeps an original safe must
  /// not be what stops a conversion.
  func test_aWholeFilmAndAWholeSound_pass() async throws {
    let film = try await Fixture.video(at: path("clip.mp4"), seconds: 1)
    XCTAssertNil(OutputCheck.problem(with: film, named: "clip.mp4"))
    let sound = try Fixture.audio(at: path("tone.aiff"), seconds: 1)
    XCTAssertNil(OutputCheck.problem(with: sound, named: "tone.aiff"))
    let cut = path("cut.mp4")
    let data = try Data(contentsOf: film)
    try data.prefix(data.count / 2).write(to: cut)
    XCTAssertNotNil(OutputCheck.problem(with: cut, named: "cut.mp4"))
  }

  func test_aMissingOutput_isNotAFile() {
    XCTAssertNotNil(OutputCheck.problem(with: path("never-written.pdf"), named: "never-written.pdf"))
  }

  // MARK: - Said as it is

  /// Noise called .png is not a picture that is still arriving. It was told
  /// it was "incomplete" and to try again once the rest had come.
  func test_whatIsNotAPictureAtAll_isNotCalledIncomplete() async throws {
    var seed: UInt32 = 3
    let noise = Data((0..<50_000).map { _ -> UInt8 in seed = seed &* 1_664_525 &+ 1_013_904_223; return UInt8(truncatingIfNeeded: seed >> 24) })
    for name in ["x.png", "x.jpg"] {
      let url = path(name)
      try noise.write(to: url)
      XCTAssertNil(Completeness.whatIsMissing(url), "\(name) is noise, not a file cut short")
    }
    let entry = await convert(path("x.png"), to: .jpeg, .copyTo, into: try folder("out"))
    XCTAssertFalse(entry.converted)
    XCTAssertFalse(entry.failure?.contains("incomplete") == true, entry.failure ?? "")
  }

  /// And a picture that really was cut short still is.
  func test_aPictureCutShort_isStillCalledIncomplete() throws {
    let whole = try Fixture.noise(at: path("whole.png"), width: 300, height: 300)
    let data = try Data(contentsOf: whole)
    try data.prefix(data.count / 2).write(to: path("half.png"))
    XCTAssertNotNil(Completeness.whatIsMissing(path("half.png")))
  }

  /// `kill` and Ctrl-C are told apart by what the shell is given back.
  func test_aStoppedCommandSaysWhatStoppedIt() {
    XCTAssertEqual(CLI.status(stoppedBy: SIGINT), 130)
    XCTAssertEqual(CLI.status(stoppedBy: SIGTERM), 143)
  }

  // MARK: - Folders and names

  /// A small picture under a name the test chooses. ImageIO writes through a
  /// temporary with a longer name, so a name at the limit is given after.
  private func named(_ name: String) throws -> URL {
    let made = try Fixture.image(at: path("short.png"), width: 64, height: 64)
    let renamed = path(name)
    try FileManager.default.moveItem(at: made, to: renamed)
    return renamed
  }

  /// A read-only folder used to be tried ten thousand times, and the answer
  /// was "Cannot claim a name".
  func test_aReadOnlyFolder_saysSo() async throws {
    let locked = try folder("locked")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)

    let entry = await convert(source, to: .jpeg, .moveTo, into: locked)

    XCTAssertFalse(entry.converted)
    XCTAssertTrue(exists(source))
    let message = entry.failure ?? ""
    XCTAssertFalse(message.contains("Cannot claim a name"), message)
    XCTAssertTrue(message.localizedCaseInsensitiveContains("read-only"), message)
  }

  /// A name already at the 255-byte limit cannot take a longer extension; it
  /// is shortened rather than refused.
  func test_aNameAtTheLimit_isShortened() async throws {
    let long = String(repeating: "a", count: 251) + ".png"
    let source = try named(long)
    let destination = try folder("out")

    let entry = await convert(source, to: .jpeg, .copyTo, into: destination)

    XCTAssertTrue(entry.converted, entry.failure ?? "")
    let output = try XCTUnwrap(entry.output)
    XCTAssertEqual(output.pathExtension, "jpeg")
    XCTAssertLessThanOrEqual(output.lastPathComponent.utf16.count, FileName.limit)
    XCTAssertTrue(output.lastPathComponent.hasPrefix("aaaa"))
  }

  /// A name of accented letters is cut on a letter, and counted the way the
  /// disk counts it: an "é" handed over decomposed is two units, not one.
  func test_aLongAccentedName_isCutOnACharacter() throws {
    let name = FileName.fitted(String(repeating: "é", count: 200), suffix: " 2", ext: "jpeg")
    XCTAssertLessThanOrEqual(name.decomposedStringWithCanonicalMapping.utf16.count, FileName.limit)
    XCTAssertTrue(name.hasSuffix(" 2.jpeg"))
    XCTAssertTrue(name.dropLast(" 2.jpeg".count).allSatisfy { $0 == "é" }, name)
    XCTAssertGreaterThan(name.count, 100, "cut far shorter than it had to be")
    // And the disk agrees.
    XCTAssertTrue(FileManager.default.createFile(atPath: path(name).path, contents: Data()))
  }

  // MARK: - Killed

  /// A process that has certainly ended: its number is nobody's now.
  private func aProcessThatIsGone() throws -> pid_t {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try process.run()
    process.waitUntilExit()
    return process.processIdentifier
  }

  /// `kill -9` cannot be answered. What it leaves - the empty file holding the
  /// output's name, the hidden one behind it - is taken away by the next
  /// Forge to start work, the command line as much as the app.
  func test_whatAKilledForgeLeft_isTakenAwayByTheNextOne() throws {
    let out = try folder("out")
    let reservation = out.appendingPathComponent("long.mp4")
    let scratch = out.appendingPathComponent(".forge-0F1E2D3C.mp4")
    let somebodys = out.appendingPathComponent("holiday.mp4")
    FileManager.default.createFile(atPath: reservation.path, contents: Data())
    try Data(count: 4096).write(to: scratch)
    try Data(count: 4096).write(to: somebodys)

    let notes = store.root.appendingPathComponent("Writing", isDirectory: true)
    try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
    let note = notes.appendingPathComponent("\(try aProcessThatIsGone())-\(UUID().uuidString).json")
    // The third is a lie a damaged note could tell: a file with something in
    // it, under a name that is not one of Forge's.
    try JSONEncoder().encode([reservation.path, scratch.path, somebodys.path]).write(to: note)

    _ = coordinator()

    XCTAssertFalse(exists(reservation), "the empty file holding the name was left")
    XCTAssertFalse(exists(scratch), "the half-written file was left")
    XCTAssertTrue(exists(somebodys), "a file with something in it, not named by Forge, was taken")
    XCTAssertFalse(exists(note), "the note was left to be read again")
  }

  /// What a Forge that is still running is writing is not anybody's to tidy.
  func test_whatARunningForgeIsWriting_isLeftAlone() throws {
    let out = try folder("out")
    let scratch = out.appendingPathComponent(".forge-A1B2C3D4.mp4")
    try Data(count: 4096).write(to: scratch)
    let notes = store.root.appendingPathComponent("Writing", isDirectory: true)
    try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
    let note = notes.appendingPathComponent("\(getpid())-\(UUID().uuidString).json")
    try JSONEncoder().encode([scratch.path]).write(to: note)

    _ = coordinator()

    XCTAssertTrue(exists(scratch), "a file a running Forge is writing was taken from under it")
  }

  // MARK: - Stopped half-way

  /// A move cancelled half-way leaves the original where it was and nothing
  /// half-written in the destination.
  func test_aMoveCancelledHalfWay_keepsTheOriginal() async throws {
    let source = try await Fixture.video(at: path("long.mov"), seconds: 4, size: CGSize(width: 1280, height: 720))
    let before = try Data(contentsOf: source)
    let destination = try folder("out")
    let coordinator = coordinator()

    let work = Task {
      try await coordinator.processFile(
        try ProcessableFile(url: source),
        with: .make(format: .mpeg4Movie, category: .video),
        destinationMode: .moveTo,
        destinationURL: destination
      ) { _ in }
    }
    try await Task.sleep(nanoseconds: 150_000_000)
    await coordinator.cancelAll()
    let entry = try? await work.value

    if entry?.status == .completed {
      // It finished first: then the copy has to be whole.
      let output = try XCTUnwrap(entry?.outputURL)
      XCTAssertNil(OutputCheck.problem(with: output, named: output.lastPathComponent))
    } else {
      XCTAssertTrue(exists(source), "a cancelled move cost the original")
      XCTAssertEqual(try? Data(contentsOf: source), before)
      XCTAssertEqual(visible(in: destination), [], "a cancelled move left something behind")
    }
  }
}

/// A real, small disk: an APFS image made with hdiutil and mounted for the
/// length of one test.
final class SmallVolume {
  let image: URL
  let mountPoint: URL
  private var isAttached = true

  init(in folder: URL, megabytes: Int) throws {
    image = folder.appendingPathComponent("small-\(UUID().uuidString).dmg")
    mountPoint = folder.appendingPathComponent("disk-\(UUID().uuidString)", isDirectory: true)
    try Self.hdiutil(["create", "-size", "\(megabytes)m", "-fs", "APFS", "-volname", "ForgeTest", image.path])
    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    try Self.hdiutil(["attach", "-nobrowse", "-mountpoint", mountPoint.path, image.path])
  }

  func detach() {
    guard isAttached else { return }
    isAttached = false
    try? Self.hdiutil(["detach", "-force", mountPoint.path])
  }

  deinit { detach() }

  /// Write zeros until the volume has about `leaving` bytes free.
  static func fill(_ url: URL, leaving: Int64) throws {
    let folder = url.deletingLastPathComponent()
    let free = Int64(try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0)
    let size = max(0, free - leaving)
    FileManager.default.createFile(atPath: url.path, contents: nil)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    let chunk = Data(count: 1 << 20)
    var written: Int64 = 0
    while written + Int64(chunk.count) <= size {
      try handle.write(contentsOf: chunk)
      written += Int64(chunk.count)
    }
  }

  private static func hdiutil(_ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw XCTSkip("hdiutil \(arguments.first ?? "") failed (\(process.terminationStatus)); no disk image on this machine")
    }
  }
}
