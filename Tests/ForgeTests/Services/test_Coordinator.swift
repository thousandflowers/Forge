import XCTest
import AVFoundation
import UniformTypeIdentifiers
@testable import Forge

/// Cancelling, and the bookkeeping around a conversion.
final class CoordinatorTests: BaseTestCase {

  /// Cancelling has to reach the work in flight, and whatever it was writing
  /// must not be left lying in the destination.
  func test_cancel_leavesNoScratchBehind() async throws {
    let source = try await Fixture.video(
      at: path("long.mp4"),
      seconds: 4,
      size: CGSize(width: 1280, height: 720)
    )
    let destination = try folder("out")
    let coordinator = coordinator()

    let work = Task {
      try await coordinator.processFile(
        try ProcessableFile(url: source),
        with: .make(format: .mov, category: .video),
        destinationMode: .copyTo,
        destinationURL: destination
      ) { _ in }
    }

    try await Task.sleep(nanoseconds: 150_000_000)
    await coordinator.cancelAll()

    // Either outcome is fair - it may have finished first - but the folder must
    // never be left holding a half-written scratch file.
    _ = try? await work.value

    let leftovers = contents(of: destination)
    XCTAssertTrue(
      leftovers.allSatisfy { !$0.hasPrefix(".forge-") },
      "scratch files survived the cancel: \(leftovers)"
    )
    XCTAssertTrue(exists(source), "the source must survive a cancel")
  }

  /// An export session started after it was cancelled raises an exception
  /// that closes the program. Stop pressed in the instant a film began did
  /// that. Stopped first, the export is not begun, and nothing is raised.
  func test_anExportStoppedBeforeItBegins_isNotBegun() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 1)
    let session = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetPassthrough))
    session.outputURL = path("out.mov")
    session.outputFileType = .mov
    let run = ExportRun(session)

    run.stop()
    await run.export()

    XCTAssertTrue(run.wasStopped)
    XCTAssertEqual(session.status, .unknown, "it was begun all the same")
    XCTAssertFalse(exists(path("out.mov")))
  }

  /// And stopped at every moment around its beginning, it ends one way or the
  /// other and Forge is still here. A crash ends the test run, which is how
  /// this fails.
  func test_stoppingAFilmAtAnyMoment_neverClosesForge() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), seconds: 2, size: CGSize(width: 640, height: 360))
    let destination = try folder("out")
    for delay in stride(from: UInt64(0), through: 60_000_000, by: 3_000_000) {
      let coordinator = coordinator()
      let work = Task {
        try await coordinator.processFile(
          try ProcessableFile(url: source),
          with: .make(format: .mov, category: .video),
          destinationMode: .copyTo,
          destinationURL: destination
        ) { _ in }
      }
      try await Task.sleep(nanoseconds: delay)
      work.cancel()
      await coordinator.cancelAll()
      _ = try? await work.value
    }
    XCTAssertTrue(exists(source))
    XCTAssertTrue(contents(of: destination).allSatisfy { !$0.hasPrefix(".forge-") }, "\(contents(of: destination))")
  }

  // MARK: - Beside the original

  /// With nowhere said, the copy lands beside its original under a name that
  /// is free, and the original is as it was.
  func test_aCopyWithNowhereSaid_landsBesideItsOriginal() async throws {
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)
    let before = try Data(contentsOf: source)

    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: .make(format: .jpeg, category: .image),
      destinationMode: .copyTo,
      destinationURL: nil
    ) { _ in }

    let output = try XCTUnwrap(entry.outputURL)
    XCTAssertEqual(output.deletingLastPathComponent().standardizedFileURL, source.deletingLastPathComponent().standardizedFileURL)
    XCTAssertEqual(output.lastPathComponent, "photo.jpeg")
    XCTAssertEqual(try Data(contentsOf: source), before)
  }

  /// The same format beside the original is a second file, never the first
  /// one written over; and a third time is a third file.
  func test_theSameFormatBesideTheOriginal_neverWritesOverAnything() async throws {
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)
    let before = try Data(contentsOf: source)
    let coordinator = coordinator()
    var names: [String] = []
    for _ in 0..<2 {
      let entry = try await coordinator.processFile(
        try ProcessableFile(url: source),
        with: .make(format: .png, resize: ResizeSpec(width: 32, height: nil), category: .image),
        destinationMode: .copyTo,
        destinationURL: nil
      ) { _ in }
      names.append(try XCTUnwrap(entry.outputURL).lastPathComponent)
    }
    XCTAssertEqual(try Data(contentsOf: source), before, "the original was written over")
    XCTAssertEqual(Set(names).count, 2, "the second copy was written over the first: \(names)")
    XCTAssertFalse(names.contains("photo.png"))
  }

  /// A file already holding the name the copy would take is somebody's.
  func test_aFileAlreadyBesideTheOriginal_isLeftAlone() async throws {
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)
    let bystander = try Fixture.image(at: path("photo.jpeg"), width: 300, height: 200)
    let before = try Data(contentsOf: bystander)

    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: .make(format: .jpeg, category: .image),
      destinationMode: .copyTo,
      destinationURL: nil
    ) { _ in }

    XCTAssertEqual(try Data(contentsOf: bystander), before)
    XCTAssertNotEqual(entry.outputURL?.lastPathComponent, "photo.jpeg")
  }

  /// A move still has to be told where.
  func test_aMoveWithNowhereSaid_isRefused() async throws {
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)
    do {
      _ = try await coordinator().processFile(
        try ProcessableFile(url: source), with: .make(format: .jpeg, category: .image),
        destinationMode: .moveTo, destinationURL: nil
      ) { _ in }
      XCTFail("moved to nowhere")
    } catch {
      XCTAssertTrue(exists(source))
    }
  }

  /// The sheet lets Convert be pressed without a folder for a copy, and not
  /// for a move.
  func test_onlyAMoveWaitsForAFolder() {
    var choice = ConvertChoice().choosing(.jpeg)
    XCTAssertTrue(choice.hasDestination, "Convert stayed grey until a folder was chosen")
    choice.destinationMode = .moveTo
    XCTAssertFalse(choice.hasDestination)
    choice.destinationMode = .overwrite
    XCTAssertTrue(choice.hasDestination)
  }

  /// Overwrite replaces the file it was handed. Another file that happens to
  /// hold the converted name is not part of that promise: it used to be
  /// replaced without a word, and without a backup, since the backup is taken
  /// of the source.
  func test_overwrite_leavesADifferentFileHoldingTheTargetNameAlone() async throws {
    let source = try Fixture.image(at: path("doc.png"), width: 64, height: 64)
    let bystander = try Fixture.image(at: path("doc.jpeg"), width: 400, height: 250)
    let before = try Data(contentsOf: bystander)

    let result = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: .make(format: .jpeg, category: .image),
      destinationMode: .overwrite,
      destinationURL: nil
    ) { _ in }

    XCTAssertEqual(
      try Data(contentsOf: bystander), before,
      "a file nobody asked about was overwritten"
    )
    let output = try XCTUnwrap(result.outputURL)
    XCTAssertNotEqual(output, bystander)
    XCTAssertTrue(exists(output), "the conversion still has to land somewhere")
  }

  /// History is held in memory now; a reload has to agree with what was written.
  func test_history_survivesAppendAndReload() async throws {
    let source = try Fixture.image(at: path("photo.png"), width: 64, height: 64)
    let destination = try folder("out")
    let coordinator = coordinator()

    for _ in 0..<3 {
      _ = try await coordinator.processFile(
        try ProcessableFile(url: source),
        with: .make(format: .jpeg, quality: 80, category: .image),
        destinationMode: .copyTo,
        destinationURL: destination
      ) { _ in }
    }

    let cached = try await store.loadHistory()
    XCTAssertEqual(cached.count, 3)

    // A separate store reading the same directory must see the same log, which
    // is what proves the cache was written out and not just kept in memory.
    let reopened = PersistenceManager(root: store.root)
    let reloaded = try await reopened.loadHistory()
    XCTAssertEqual(reloaded.count, 3)
    XCTAssertEqual(reloaded.map(\.id), cached.map(\.id))
  }

  /// A watched folder receives whatever is dropped in it, so the message for a
  /// file the preset cannot handle has to name both ends of the conversion.
  func test_mismatchedConversion_saysWhatItCouldNotDo() async throws {
    let source = try Fixture.audio(at: path("tone.wav"), seconds: 1)
    let destination = try folder("out")

    do {
      _ = try await coordinator().processFile(
        try ProcessableFile(url: source),
        with: .make(format: .jpeg, category: .image),
        destinationMode: .copyTo,
        destinationURL: destination
      ) { _ in }
      XCTFail("an audio file cannot become a JPEG")
    } catch {
      XCTAssertEqual(error.localizedDescription, "Forge cannot convert WAV to JPEG.")
    }
  }

  /// One unreadable file in the presets folder used to take every preset with
  /// it, leaving the app looking freshly installed.
  func test_presets_surviveAStrayFile() async throws {
    let preset = RulePreset.make(format: .jpeg, quality: 70, category: .image)
    try await store.savePreset(preset)
    try "not json".write(
      to: store.root.appendingPathComponent("Presets/broken.json"),
      atomically: true,
      encoding: .utf8
    )
    try Data("binary".utf8).write(to: store.root.appendingPathComponent("Presets/stray.txt"))

    let loaded = try await store.loadAllPresets()
    XCTAssertEqual(loaded.map(\.id), [preset.id])
  }
}

/// What the preset editor is allowed to offer.
final class OutputFormatTests: BaseTestCase {

  /// The picker used to offer MP3, which AVFoundation cannot encode, so saving
  /// that preset produced one that could never run.
  func test_neverOffersAFormatTheMachineCannotWrite() throws {
    let offered = OutputFormat.images + OutputFormat.audio + OutputFormat.video
    XCTAssertFalse(offered.isEmpty)

    for format in offered {
      let type = try XCTUnwrap(format.type)
      let writable = FormatCatalog.isWritableImage(type)
        || FormatCatalog.audioFormatID(for: type) != nil
        || FormatCatalog.isWritableVideo(type)
      XCTAssertTrue(writable, "\(format.label) is offered but cannot be written")
    }

    let mp3 = try XCTUnwrap(UTType(filenameExtension: "mp3"))
    XCTAssertFalse(offered.contains { $0.type == mp3 }, "MP3 is still on offer")
  }

  func test_offersTheObviousTargets() throws {
    XCTAssertTrue(OutputFormat.images.contains { $0.type == .jpeg })
    XCTAssertTrue(OutputFormat.audio.contains { $0.type == UTType("com.apple.m4a-audio") })
    XCTAssertTrue(OutputFormat.video.contains { $0.type == .mpeg4Movie })
  }
}

/// Reading a file's size must not be expensive at the moment it is added.
final class ProcessableFileTests: BaseTestCase {

  func test_imageDimensionsAreReadImmediately() throws {
    let url = try Fixture.image(at: path("photo.png"), width: 321, height: 123)
    let file = try ProcessableFile(url: url)
    XCTAssertEqual(file.dimensions, Dimensions(width: 321, height: 123))
  }

  /// Video sizes need the asset opened, so they arrive after the fact rather
  /// than freezing the window while a large batch is dropped in.
  func test_videoDimensionsArriveAsynchronously() async throws {
    let url = try await Fixture.video(
      at: path("clip.mp4"),
      seconds: 1,
      size: CGSize(width: 640, height: 360),
      withAudio: false
    )
    let file = try ProcessableFile(url: url)
    XCTAssertNil(file.dimensions, "opening the asset during init is what froze the window")

    let size = await ProcessableFile.videoDimensions(url: url, type: file.fileType)
    XCTAssertEqual(size, Dimensions(width: 640, height: 360))
  }

  func test_rejectsUnknownExtensions() throws {
    let url = path("mystery.zzzz")
    try Data("x".utf8).write(to: url)
    XCTAssertThrowsError(try ProcessableFile(url: url))
  }

  /// A picture saved from the web often has no extension at all. ImageIO
  /// reads what it is from the first bytes, so Forge should too.
  func test_aPictureWithNoExtensionIsKnownByItsContents() async throws {
    let png = try Fixture.image(at: path("photo.png"), width: 64, height: 48)
    let bare = path("photo")
    try FileManager.default.moveItem(at: png, to: bare)

    let file = try ProcessableFile(url: bare)
    XCTAssertTrue(file.fileType.conforms(to: .png), file.fileType.identifier)
    XCTAssertEqual(file.dimensions, Dimensions(width: 64, height: 48))

    let entry = try await coordinator().processFile(
      file,
      with: .make(format: .jpeg, category: .image),
      destinationMode: .copyTo,
      destinationURL: try folder("out")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "photo.jpeg")
  }

  /// A picture whose name says otherwise - a PNG called .mp4 - failed with
  /// AVFoundation's "Cannot Open". What it is wins over what it is called.
  func test_aPictureNamedAsSomethingElseIsKnownByItsContents() throws {
    let png = try Fixture.image(at: path("shot.png"), width: 32, height: 32)
    let lying = path("shot.mp4")
    try FileManager.default.moveItem(at: png, to: lying)

    XCTAssertTrue(try ProcessableFile(url: lying).fileType.conforms(to: .png))
  }

  /// Only pictures are recognised this way. A PDF with no extension stays
  /// unknown rather than being half recognised.
  func test_aPDFWithNoExtensionIsStillRefused() throws {
    let pdf = try Fixture.pdf(at: path("doc.pdf"), pages: 1)
    let bare = path("doc")
    try FileManager.default.moveItem(at: pdf, to: bare)
    XCTAssertThrowsError(try ProcessableFile(url: bare))
  }

  /// Real files keep the type their extension gives: a PDF stays a PDF.
  func test_aFileThatIsWhatItSaysKeepsItsType() throws {
    let pdf = try Fixture.pdf(at: path("doc.pdf"), pages: 1)
    XCTAssertEqual(try ProcessableFile(url: pdf).fileType, .pdf)
  }

  func test_rejectsMissingFiles() {
    XCTAssertThrowsError(try ProcessableFile(url: path("nope.png")))
  }
}
