import ImageIO
import XCTest
import ArgumentParser
@testable import Forge

/// What the command line said or did that a person could not rely on, found by
/// using it as one would (sbavature, 2026-12-09).
final class SbavatureCLITests: BaseTestCase {

  private func command(_ arguments: [String]) throws -> ForgeCommand.Convert {
    try ForgeCommand.Convert.parse(arguments)
  }

  private func run(_ arguments: [String], files: [String]) async throws -> Int {
    try await command(arguments).convert(files: files, saved: [], persistence: store)
  }

  // MARK: - 1: an original a move takes away goes to the Trash

  /// `--move` deleted the original outright: not in the folder, not in the
  /// Trash, not in Backups.
  func test_aMovedOriginalGoesToTheTrash() async throws {
    let source = try Fixture.image(at: path("c.jpg"), width: 40, height: 30)
    let out = path("dir")
    let failed = try await run([source.path, "--to", "png", "--move", "--out", out.path], files: [source.path])
    XCTAssertEqual(failed, 0)
    XCTAssertFalse(exists(source), "it is moved")
    XCTAssertEqual(contents(of: out), ["c.png"])
    XCTAssertEqual(contents(of: try XCTUnwrap(store.trashFolder)), ["c.jpg"], "and the original can be found again")
  }

  func test_theHelpSaysWhereAMovedOriginalGoes() {
    XCTAssertTrue(help.contains("Remove the originals after converting (they go to the Trash)"), help)
  }

  // MARK: - 5: the words in a file's name are an instruction on their own

  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  /// `forge convert holiday_800px.jpg` said there was nothing to do, unless
  /// some `--to` was added beside it.
  func test_aNameThatSaysSomethingIsEnough() async throws {
    let source = try Fixture.image(at: path("holiday_800px.jpg"), width: 1600, height: 1200)
    let out = path("out")
    let failed = try await run([source.path, "--out", out.path], files: [source.path])
    XCTAssertEqual(failed, 0)
    let made = try XCTUnwrap(contents(of: out).first)
    XCTAssertEqual(width(of: out.appendingPathComponent(made)), 800)
  }

  /// Among files whose names say something, one whose name says nothing is
  /// passed over and said, not a reason to refuse them all.
  func test_aFileWhoseNameSaysNothingIsPassedOverAmongOthers() async throws {
    let named = try Fixture.image(at: path("holiday_800px.jpg"), width: 1600, height: 1200)
    let plain = try Fixture.image(at: path("plain.jpg"), width: 1600, height: 1200)
    let out = path("out")
    let failed = try await run([named.path, plain.path, "--out", out.path], files: [named.path, plain.path])
    XCTAssertEqual(failed, 0)
    XCTAssertEqual(contents(of: out).count, 1)
  }

  /// With neither options nor words, the error says a name would do too.
  func test_nothingAskedSaysTheNameCanAsk() async throws {
    let plain = try Fixture.image(at: path("plain.jpg"), width: 64, height: 64)
    do {
      _ = try await run([plain.path], files: [plain.path])
      XCTFail("nothing was asked")
    } catch {
      XCTAssertTrue("\(error)".contains("or put a word in the file's name, like photo_800px.jpg"), "\(error)")
    }
  }

  // MARK: - 6: --do takes every word a name takes

  private func recipe(_ arguments: [String]) throws -> RulePreset {
    try command(["a.jpg"] + arguments).recipe.resolve(saved: [])
  }

  /// `--do privacy`, `--do max2MB`, `--do q80` and `--do 800px` were refused
  /// as invalid, though the help said a name's words work there too.
  func test_doTakesTheWordsThatAreNotTools() throws {
    XCTAssertEqual(try recipe(["--do", "privacy"]).actions, [.stripMetadata(policy: .stripAll)])
    XCTAssertEqual(try recipe(["--do", "max2MB"]).actions, [.limitSize(bytes: try XCTUnwrap(SizeInName.bytes(in: "max2mb")))])
    XCTAssertEqual(try recipe(["--do", "q80"]).actions, [.quality(level: 80)])
    XCTAssertEqual(try recipe(["--do", "800px"]).actions, [.resize(width: 800, height: nil, fitMode: .proportional)])
    XCTAssertEqual(try recipe(["--do", "800px", "--do", "mute"]).actions.count, 2)
  }

  /// Every word the list of words shows is a word `--do` takes, but the ones
  /// that open a menu, which only the app has.
  func test_doTakesEveryWordInTheList() throws {
    for entry in Vocabulary.all() where NameTokens.Ask(rawValue: entry.word) == nil && entry.word != NameTokens.help {
      XCTAssertNoThrow(try recipe(["--do", entry.word]), entry.word)
    }
  }

  /// A word it does not know is said, with where the words are, and what it
  /// may have been meant to be.
  func test_anUnknownWordSaysWhereTheWordsAreAndWhatWasMeant() throws {
    XCTAssertThrowsError(try recipe(["--do", "privcy"])) { error in
      XCTAssertTrue("\(error)".contains("Did you mean privacy?"), "\(error)")
      XCTAssertTrue("\(error)".contains("Words"), "\(error)")
    }
    XCTAssertThrowsError(try recipe(["--do", "ask"])) { error in
      XCTAssertTrue("\(error)".contains("menu"), "\(error)")
    }
  }

  // MARK: - 39: nothing to do for a file is a skip

  /// `--do 1x` on a picture at 72 DPI failed, and the run exited 1, where
  /// `--do lighter` that could not help was a skip: both are a file left as
  /// it is, as WORDS.md says.
  func test_aPictureAt1xAlreadyIsLeftAsItIs() async throws {
    let photo = try Fixture.image(at: path("photo.jpg"), width: 64, height: 64,
                                  metadata: [kCGImagePropertyDPIWidth: 72, kCGImagePropertyDPIHeight: 72])
    let entry = try? await coordinator().processFile(
      try ProcessableFile(url: photo), with: try recipe(["--do", "1x"]), destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    XCTAssertNil(entry, "nothing is made")
    let written = try await store.loadHistory()
    XCTAssertEqual(written.map(\.status), [.skipped])
    XCTAssertEqual(written.first?.errorMessage, "It is 1x already.")
    let failed = try await run([photo.path, "--do", "1x", "--out", path("cli").path], files: [photo.path])
    XCTAssertEqual(failed, 0, "and the run did not fail")
  }

  // MARK: - 40: 100% is the size it has

  /// `--resize 100%` was refused as outside "1 to 400", which it is not.
  func test_aHundredPercentIsSaidToKeepTheSize() throws {
    XCTAssertThrowsError(try recipe(["--resize", "100%"])) { error in
      XCTAssertTrue("\(error)".contains("100% is the size it has"), "\(error)")
      XCTAssertFalse("\(error)".contains("from 1 to"), "\(error)")
    }
    XCTAssertNoThrow(try recipe(["--resize", "50%"]))
  }

  // MARK: - 42: where the backup went, by the clock on the wall

  /// `--overwrite` did not say where the original was kept, and the backup's
  /// name was written in UTC: a-20261209-023352 at 03:33 in Venice.
  func test_anOverwriteSaysWhereTheBackupIsAndNamesItInLocalTime() async throws {
    let source = try Fixture.image(at: path("a.png"), width: 40, height: 30)
    let hour = DateFormatter()
    hour.timeZone = .current
    hour.dateFormat = "yyyyMMdd-HH"
    let before = hour.string(from: Date())
    var settings = AppSettings()
    settings.createBackupBeforeOverwrite = true
    let report = await Batch.run([try ProcessableFile(url: source)], preset: try recipe(["--to", "jpeg"]), mode: .overwrite,
                                 destination: nil, limit: 1, coordinator: coordinator(settings: settings)) { _ in }
    let backup = try XCTUnwrap(report.backups.first)
    XCTAssertEqual(backup.file, "a.png")
    XCTAssertTrue(exists(backup.to))
    XCTAssertEqual(backup.to.deletingLastPathComponent().standardizedFileURL, store.backupsDirectory.standardizedFileURL)
    let stamps = [before, hour.string(from: Date())]
    XCTAssertTrue(stamps.contains { backup.to.lastPathComponent.hasPrefix("a-\($0)") }, backup.to.lastPathComponent)
    XCTAssertEqual(Reporter.backedUp(backup), "a.png was kept in Backups: \(backup.to.path)")
  }

  // MARK: - 43: the help says what is taken, from what takes it

  /// `--codec` listed seven encoders of nine, `--as` three kinds of seven:
  /// the values are listed once, from the enums that read them.
  func test_theHelpListsEachValueOnceFromTheEnum() {
    for value in [Codec.h264.rawValue, ResizeFitMode.proportional.rawValue, FilterType.grayscale.rawValue] {
      XCTAssertEqual(help.components(separatedBy: value).count - 1, 1, value)
    }
    let join = ForgeCommand.Join.helpMessage(columns: 10_000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    XCTAssertFalse(join.contains("What to make: pdf, film, sound."), join)
    XCTAssertTrue(Joiner.Kind.allCases.allSatisfy { join.contains($0.rawValue) }, join)
  }

  /// The presets list said `cropCenter`, which is the code's word for it.
  func test_thePresetListSaysHowItFitsInWords() {
    let said = ForgeCommand.Presets.describe(.resize(width: 1080, height: 1080, fitMode: .cropCenter))
    XCTAssertEqual(said, "1080×1080 \(ResizeFitMode.cropCenter.title.lowercased())")
  }

  /// "Nothing to do" left out two of the options that are something to do.
  func test_nothingToDoNamesEveryOptionThatIsSomething() {
    for option in ["--codec", "--ocr-language"] { XCTAssertTrue(RecipeOptions.nothingToDo.contains(option), option) }
  }

  // MARK: - 44: a problem met while working is not a wrong option

  /// Said plainly, exit 1, and without the usage line that says the command
  /// was typed wrong.
  private func assertWorkProblem(_ error: Error, says text: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(ForgeCommand.exitCode(for: error), .failure, "\(error)", file: file, line: line)
    let message = ForgeCommand.fullMessage(for: error)
    XCTAssertFalse(message.contains("Usage"), message, file: file, line: line)
    XCTAssertTrue(message.contains(text), message, file: file, line: line)
  }

  /// A read-only folder and an --out that is a file were exit 64, with a
  /// usage line and Cocoa's own sentence.
  func test_anOutThatCannotBeWrittenIsAProblemNotAUsage() async throws {
    let source = try Fixture.image(at: path("a.png"), width: 40, height: 30)
    let file = path("notes.txt")
    try Data("x".utf8).write(to: file)
    do {
      _ = try await run([source.path, "--to", "jpeg", "--out", file.path], files: [source.path])
      XCTFail("a file is not a folder")
    } catch {
      assertWorkProblem(error, says: "--out must be a folder")
    }

    let locked = try folder("locked")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    do {
      _ = try await run([source.path, "--to", "jpeg", "--out", locked.path], files: [source.path])
      XCTFail("nothing can be written there")
    } catch {
      assertWorkProblem(error, says: "Cannot write to \(locked.path): the folder is read-only")
    }
  }

  /// A folder to watch that is not there was "not a folder".
  func test_watchingWhatIsNotThereSaysSo() async throws {
    let missing = path("gone")
    do {
      var watch = try ForgeCommand.Watch.parse([missing.path, "--to", "png", "--out", path("out").path])
      try await watch.run()
      XCTFail("there is nothing to watch")
    } catch {
      assertWorkProblem(error, says: "\(missing.path) does not exist")
    }
  }

  // MARK: - 45: what went wrong, said of the file

  private func failure(of source: URL) async throws -> String? {
    _ = try? await coordinator().processFile(
      try ProcessableFile(url: source), with: try recipe(["--to", "png"]), destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    return try await store.loadHistory().last?.errorMessage
  }

  /// "Cannot read empty.jpg" did not say the file was empty.
  func test_anEmptyFileIsSaidToBeEmpty() async throws {
    let empty = path("empty.jpg")
    try Data().write(to: empty)
    let said = try await failure(of: empty)
    XCTAssertEqual(said, "empty.jpg is empty: 0 bytes, with nothing in it to convert.")
  }

  /// "Cannot decode notreally.png" did not say it was text under a picture's name.
  func test_textUnderAPicturesNameIsSaidToBeText() async throws {
    let text = path("notreally.png")
    try Data("This is not a picture at all.\n".utf8).write(to: text)
    let said = try await failure(of: text)
    XCTAssertEqual(said, "notreally.png holds text, and not the PNG its name says.")
  }

  /// One way of quoting, one spelling of canceled, and no labels padded
  /// into columns.
  func test_theLinesAreWrittenOneWay() {
    XCTAssertEqual(Reporter.line(status: .failed, name: "a.jpg", reason: "It broke."), "a.jpg failed: It broke.")
    XCTAssertEqual(Reporter.line(status: .skipped, name: "a.jpg", reason: "It is 1x already."), "a.jpg skipped: It is 1x already.")
    XCTAssertEqual(Reporter.line(status: .cancelled, name: "a.jpg", reason: nil), "a.jpg canceled")
    var report = Batch.Report()
    report.cancelled = 2
    XCTAssertEqual(Reporter.summary(report), "0 converted, 2 canceled.")
    XCTAssertEqual(CLI.curled("Error: The value 'privacy' is invalid for '--fit <fit>'"), "Error: The value “privacy” is invalid for “--fit <fit>”")
    XCTAssertEqual(CLI.curled("Missing expected argument '<files> ...'"), "Missing expected argument “<files> ...”")
    XCTAssertEqual(CLI.curled("See '\(LaunchMode.toolName) convert --help' for more."), "See “\(LaunchMode.toolName) convert --help” for more.")
    XCTAssertEqual(CLI.curled("The same words work in a file's name, and a preset's."), "The same words work in a file's name, and a preset's.")
  }

  // MARK: - 15: a folder's plan says what was asked

  /// `--to png` on a folder said "1 image → command line", the name the
  /// options are given inside.
  func test_aFolderGivenOptionsSaysWhatTheyDo() throws {
    let root = try folder("shoot")
    try Fixture.image(at: root.appendingPathComponent("a.jpg"), width: 40, height: 30)
    let plan = try FolderPlan.make(root, preset: try recipe(["--to", "png"]), presets: [])
    XCTAssertEqual(plan.summary, "1 file: 1 image → PNG")
    let saved = RulePreset(name: "Web JPEG", description: "", targetFormat: .jpeg, category: .image)
    XCTAssertEqual(try FolderPlan.make(root, preset: saved, presets: [saved]).summary, "1 file: 1 image → Web JPEG", "a saved one goes by its name")
  }

  // MARK: - 12: a word in a folder's file that is no word is said

  /// `_foo`, `_gary`, `_privcy` were copied in silence, though a word one
  /// slip from a real one is asked about everywhere else. A number is a date
  /// or a count, and part of the name.
  func test_aWordInAFolderThatIsNoWordIsSaid() throws {
    let root = try folder("shoot_100px")
    for name in ["a_foo.png", "b_gary.png", "c_privcy.png", "d_2024.png", "e.png", "f_help.png"] {
      try Fixture.image(at: root.appendingPathComponent(name), width: 40, height: 30)
    }
    try Data("{}".utf8).write(to: root.appendingPathComponent("notes_foo.json"))
    let lines = try FolderPlan.make(root, presets: []).unread
    XCTAssertEqual(lines, [
      "a_foo.png: _foo is not a word Forge knows. Nothing in its own name was read.",
      "b_gary.png: _gary is not a word Forge knows. Did you mean _gray? Nothing in its own name was read.",
      "c_privcy.png: _privcy is not a word Forge knows. Did you mean _privacy? Nothing in its own name was read.",
      "notes_foo.json: _foo is not a word Forge knows. It is copied as it is.",
    ])
  }

  // MARK: - 11: every file written is said, and counted

  /// A PDF of three pages made into PNG wrote three files, printed one path
  /// and said "1 converted".
  func test_everyFileAConversionWritesIsSaidAndCounted() async throws {
    let pdf = try Fixture.pdf(at: path("three.pdf"), pages: 3)
    let out = try folder("out")
    var printed: [String] = []
    let lock = NSLock()
    let report = await Batch.run([try ProcessableFile(url: pdf)], preset: try recipe(["--to", "png"]), mode: .copyTo,
                                 destination: out, limit: 1, coordinator: coordinator()) { event in
      guard case .finished(_, _, let output, let outputs, _) = event else { return }
      lock.withLock { printed += Reporter.made(output, outputs).map(\.path) }
    }
    XCTAssertEqual(contents(of: out).count, 3)
    XCTAssertEqual(printed.count, 3, "\(printed)")
    XCTAssertEqual(report.written, 3)
    XCTAssertEqual(Reporter.summary(report), "1 converted into 3 files.")
  }

  // MARK: - 10: a dry run says what a run would do

  /// `--dry-run` said "→ _1x" for a file then copied as it was, said "PNG"
  /// for a recording that then failed, and never said where a file goes.
  func test_aDryRunSaysWhatARunWouldDoAndWhere() async throws {
    let photo = try Fixture.image(at: path("photo.jpg"), width: 64, height: 64,
                                  metadata: [kCGImagePropertyDPIWidth: 72, kCGImagePropertyDPIHeight: 72])
    let speech = try Fixture.audio(at: path("speech.wav"))
    let out = path("out")
    let job = { (file: URL, args: [String]) in
      Batch.Job(file: try ProcessableFile(url: file), preset: try self.recipe(args), destination: out)
    }
    let said = try await DryRun.files(
      [try job(photo, ["--to", "png"]), try job(photo, ["--do", "1x"]), try job(speech, ["--to", "png"])],
      mode: .copyTo, settings: AppSettings()
    )
    XCTAssertEqual(said.made, ["photo.jpg → \(out.appendingPathComponent("photo.png").path)"])
    XCTAssertEqual(said.problems.first, "photo.jpg skipped: It is 1x already.")
    XCTAssertEqual(said.problems.count, 2, "\(said)")
    XCTAssertTrue(said.problems.last?.hasPrefix("speech.wav failed: ") == true, "\(said.problems)")
    XCTAssertEqual(said.failed, 1)
    XCTAssertFalse(exists(out), "and nothing is written")
    XCTAssertEqual(contents(of: workspace), ["photo.jpg", "speech.wav"])
    let written = try await store.loadHistory()
    XCTAssertTrue(written.isEmpty, "nor kept in History")
  }

  /// A folder's dry run said "→ _1x" for a file a run copies as it is.
  func test_aFoldersDryRunSaysWhatARunWouldDo() async throws {
    let shoot = try folder("shoot_1x")
    _ = try Fixture.image(at: shoot.appendingPathComponent("a.jpg"), width: 64, height: 64,
                          metadata: [kCGImagePropertyDPIWidth: 72, kCGImagePropertyDPIHeight: 72])
    let outcome = try await DryRun.folder(shoot, preset: nil, presets: [], settings: AppSettings())
    XCTAssertEqual(outcome.summary, "1 file: 1 image copied unchanged")
    XCTAssertEqual(contents(of: workspace), ["shoot_1x"], "and nothing is written")
  }

  // MARK: - 46: formats, jobs, a file given twice

  /// `formats` left MP3 out of what it writes, and `--to mp3` works: ffmpeg
  /// writes it, and what a tool writes was only a line about the tool.
  func test_formatsListsWhatAToolWritesUnderItsKind() throws {
    try XCTSkipIf(ExternalTools.locate("ffmpeg") == nil, "ffmpeg writes MP3")
    let audio = try XCTUnwrap(ForgeCommand.Formats.written.first { $0.title == ConvertKind.audio.plural })
    XCTAssertTrue(audio.extensions.contains("mp3"), "\(audio.extensions)")
  }

  /// `--jobs 0` was taken, and quietly made 1; more than the app offers,
  /// quietly 8.
  func test_jobsOutsideWhatTheAppOffersIsRefused() throws {
    for refused in ["0", "-1", "9"] {
      XCTAssertThrowsError(try command(["a.jpg", "--jobs=\(refused)"]), refused) { error in
        XCTAssertTrue(ForgeCommand.Convert.message(for: error).contains("1 to 8"), ForgeCommand.Convert.message(for: error))
      }
    }
    XCTAssertEqual(try command(["a.jpg", "--jobs", "8"]).jobs, 8)
  }

  /// The same file given twice was converted twice.
  func test_aFileGivenTwiceIsConvertedOnce() async throws {
    let source = try Fixture.image(at: path("c.jpg"), width: 40, height: 30)
    let out = path("out")
    let twice = [source.path, path("./c.jpg").path]
    let failed = try await run(twice + ["--to", "png", "--out", out.path], files: twice)
    XCTAssertEqual(failed, 0)
    XCTAssertEqual(contents(of: out), ["c.png"])
  }

  /// The help as one line: it is wrapped to the width of a terminal.
  private var help: String {
    ForgeCommand.Convert.helpMessage(columns: 10_000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
