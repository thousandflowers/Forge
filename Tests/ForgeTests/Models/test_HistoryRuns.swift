import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// History records no batch: files converted together are found from what it
/// does record. One run of the same folder, each file begun as the one before
/// it ended, or one dropped folder, is one row, and the row is one sentence.
final class HistoryRunsTests: XCTestCase {
  private let photos = URL(fileURLWithPath: "/tmp/Photos", isDirectory: true)
  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private let jpeg800: [Forge.Operation] = [.convertFormat(to: .jpeg), .resize(width: 800, height: nil, fitMode: .proportional)]

  override func tearDown() {
    WordMark.current = WordMark.usual
    super.tearDown()
  }

  /// A file ended `at` seconds after the start, having taken `took`.
  private func entry(
    _ name: String, at: TimeInterval, took: TimeInterval = 1, in folder: URL? = nil, status: ProcessingStatus = .completed,
    output: String? = nil, actions: [Forge.Operation]? = nil, words: [WordNote]? = nil, run: FolderRun? = nil,
    origin: HistoryOrigin? = .menu
  ) -> ProcessingHistory {
    let place = folder ?? photos
    let source = place.appendingPathComponent(name)
    let made = output.map { place.appendingPathComponent($0) } ?? source.deletingPathExtension().appendingPathExtension("jpeg")
    return ProcessingHistory(
      fileURL: source, timestamp: start.addingTimeInterval(at), status: status, duration: took,
      outputURL: status == .completed ? made : nil, destinationFolder: place, actions: actions ?? jpeg800, folder: run, words: words,
      origin: origin
    )
  }

  private func names(_ runs: [HistoryRun]) -> [[String]] { runs.map { $0.entries.map(\.fileURL.lastPathComponent) } }

  private func run(_ entries: ProcessingHistory...) -> HistoryRun {
    let runs = HistoryRun.runs(of: entries)
    XCTAssertEqual(runs.count, 1, "one run")
    return runs[0]
  }

  // MARK: - What goes together

  func test_filesBegunAsTheOneBeforeEnded_areOneRun_theNewestFirst() {
    let runs = HistoryRun.runs(of: [entry("vela.png", at: 1), entry("barca.png", at: 2), entry("sole.png", at: 3)])
    XCTAssertEqual(names(runs), [["sole.png", "barca.png", "vela.png"]])
    XCTAssertTrue(runs[0].isTogether)
  }

  func test_aRunKeepsItsName_asFilesJoinIt() {
    let first = entry("vela.png", at: 1)
    let before = HistoryRun.runs(of: [first, entry("barca.png", at: 2)])
    let after = HistoryRun.runs(of: [first, entry("barca.png", at: 2), entry("sole.png", at: 3)])
    XCTAssertEqual(before[0].id, after[0].id, "open, it stays open while the run goes on")
  }

  func test_aFileConvertedLater_isARowOfItsOwn() {
    let runs = HistoryRun.runs(of: [entry("vela.png", at: 1), entry("barca.png", at: 60)])
    XCTAssertEqual(names(runs), [["barca.png"], ["vela.png"]])
    XCTAssertFalse(runs[0].isTogether)
  }

  func test_filesConvertedSideBySide_areOneRun() {
    // Each took ten seconds, all three at once.
    let runs = HistoryRun.runs(of: [entry("a.png", at: 10, took: 10), entry("b.png", at: 10.5, took: 10), entry("c.png", at: 11, took: 10)])
    XCTAssertEqual(runs.count, 1)
  }

  func test_anotherFolder_isAnotherRun() {
    let other = URL(fileURLWithPath: "/tmp/Desktop", isDirectory: true)
    let runs = HistoryRun.runs(of: [entry("a.png", at: 1), entry("b.png", at: 2, in: other)])
    XCTAssertEqual(runs.count, 2)
  }

  func test_somebodyElse_isAnotherRun() {
    // The same folder at the same moment: one by hand, one by a watched folder.
    let runs = HistoryRun.runs(of: [entry("a.png", at: 1), entry("b.png", at: 2, origin: .folder(photos))])
    XCTAssertEqual(runs.count, 2)
  }

  /// Run again repeats one chain on every file of a row: files given
  /// different chains at the same moment are rows of their own.
  func test_anotherChain_isAnotherRun() {
    let png: [Forge.Operation] = [.convertFormat(to: .png)]
    let runs = HistoryRun.runs(of: [entry("a.png", at: 1), entry("b.heic", at: 2, output: "b.png", actions: png)])
    XCTAssertEqual(names(runs), [["b.heic"], ["a.png"]])
  }

  func test_oneDroppedFolder_isOneRun_fromWhicheverSubfolder() {
    let run = FolderRun(root: photos, presetId: nil)
    let trip = photos.appendingPathComponent("Trip", isDirectory: true)
    let runs = HistoryRun.runs(of: [entry("a.png", at: 1, run: run), entry("b.png", at: 2, in: trip, run: run)])
    XCTAssertEqual(runs.count, 1)
  }

  func test_aRunDoesNotCrossMidnight() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let midnight = calendar.startOfDay(for: start.addingTimeInterval(86_400))
    let late = entry("a.png", at: midnight.timeIntervalSince(start) - 1)
    let early = entry("b.png", at: midnight.timeIntervalSince(start) + 0.5)
    let days = HistoryDay.days(of: [late, early], now: midnight, calendar: calendar)
    XCTAssertEqual(days.map { $0.runs.count }, [1, 1])
  }

  func test_aCardClicked_findsItsRun() {
    let a = entry("a.png", at: 1), b = entry("b.png", at: 2)
    let runs = HistoryRun.runs(of: [a, b])
    XCTAssertEqual(HistoryRun.run(holding: a.id, in: runs)?.id, runs[0].id)
    XCTAssertNil(HistoryRun.run(holding: UUID(), in: runs))
  }

  // MARK: - The files under an open sentence

  func test_aFile_isCalledWhatItIsNow() {
    XCTAssertEqual(HistoryRun.name(of: entry("vela.png", at: 1)), "vela.jpeg")
    XCTAssertEqual(HistoryRun.name(of: entry("porto.png", at: 1, status: .failed)), "porto.png")
    var undone = entry("sole.png", at: 1)
    undone.undoneAt = start
    XCTAssertEqual(HistoryRun.name(of: undone), "sole.png", "undone, the result is gone")
  }

  func test_theDot_onlyWhereSomethingWasNotDone() {
    WordMark.current = "_"
    XCTAssertFalse(HistoryRun.hasProblem(entry("vela.png", at: 1)))
    XCTAssertFalse(HistoryRun.hasProblem(entry("vela.png", at: 1, status: .skipped)), "left alone on purpose: nothing went wrong")
    XCTAssertFalse(HistoryRun.hasProblem(entry("vela.png", at: 1, status: .cancelled)), "stopped by whoever started it")
    XCTAssertTrue(HistoryRun.hasProblem(entry("porto.png", at: 1, status: .failed)))
    XCTAssertTrue(HistoryRun.hasProblem(entry("barca_gray.png", at: 1, words: [WordNote(word: "gray", verdict: .unknown)])))
    XCTAssertFalse(HistoryRun.hasProblem(entry("barca_800px.png", at: 1, words: [WordNote(word: "800px", verdict: .done)])))
  }

  func test_aFilesWeight_beforeAndAfter() {
    XCTAssertEqual(HistoryRun.weight(before: 851_000, after: 21_000), "\(Int64(851_000).sizeText) → \(Int64(21_000).sizeText)")
    XCTAssertEqual(HistoryRun.weight(before: nil, after: 21_000), Int64(21_000).sizeText)
    XCTAssertNil(HistoryRun.weight(before: 851_000, after: nil))
  }

  // MARK: - The sentence

  func test_oneFile() {
    let said = run(entry("vela.png", at: 1)).sentence(before: 851_000, after: 25_000)
    XCTAssertEqual(said.subject, "vela.png")
    XCTAssertEqual(said.rest, " became JPEG, 800 px wide")
    XCTAssertEqual(said.line, "In Photos · \(Int64(851_000).sizeText) → \(Int64(25_000).sizeText) · by the menu over the file")
    XCTAssertEqual(said.problems, [])
  }

  func test_severalFiles_howManyOfWhatKind() {
    let three = run(entry("a.png", at: 1, origin: .convert), entry("b.png", at: 2, origin: .convert), entry("c.png", at: 3, origin: .convert))
    let said = three.sentence(before: 2_500_000, after: 71_000)
    XCTAssertEqual(said.subject, "3 images")
    XCTAssertEqual(said.rest, " became JPEG, 800 px wide")
    XCTAssertEqual(said.line, "In Photos · \(Int64(2_500_000).sizeText) → \(Int64(71_000).sizeText) · by Convert")
    let mixed = run(entry("a.png", at: 1), entry("b.mov", at: 2, output: "b.mp4"))
    XCTAssertEqual(mixed.sentence(before: nil, after: nil).subject, "2 files")
  }

  func test_aFailure() {
    var porto = entry("porto.png", at: 1, status: .failed, origin: .folder(URL(fileURLWithPath: "/tmp/cartella-scelte")))
    porto.errorMessage = "The file is damaged."
    let said = run(porto).sentence(before: nil, after: nil)
    XCTAssertEqual(said.subject + said.rest, "porto.png couldn’t be converted")
    XCTAssertEqual(said.problems, ["The file is damaged."], "the sentence says what; the line says why")
    XCTAssertEqual(said.line, "In Photos · by the folder cartella-scelte")
    var there = porto
    there.origin = .folder(photos)
    XCTAssertEqual(run(there).sentence(before: nil, after: nil).line, "by the folder Photos", "the folder is said once")
  }

  func test_wordsNotDone() {
    WordMark.current = "_"
    let barca = entry("barca_800px_gray.png", at: 1, words: [WordNote(word: "800px", verdict: .done), WordNote(word: "gray", verdict: .unknown)])
    let said = run(barca).sentence(before: nil, after: nil)
    XCTAssertEqual(said.subject + said.rest, "barca_800px_gray.png became JPEG, 800 px wide")
    XCTAssertEqual(said.problems, ["_gray wasn’t done: not a word Forge knows."])
  }

  func test_wordsDone_areInTheChain_asTheConversionTookThem() {
    WordMark.current = "_"
    // A watched folder's preset asked 1080 × 1080; the name said 800 px, and the name won.
    let square: [Forge.Operation] = [.convertFormat(to: .jpeg), .resize(width: 1080, height: 1080, fitMode: .proportional), .quality(level: 85)]
    let porto = entry("porto_800px.png", at: 1, actions: square, words: [WordNote(word: "800px", verdict: .done)])
    XCTAssertEqual(run(porto).sentence(before: nil, after: nil).rest, " became JPEG, 800 px wide")
    let unread = entry("porto_800px.png", at: 1, actions: square)
    XCTAssertEqual(run(unread).sentence(before: nil, after: nil).rest, " became JPEG, 1080 × 1080 px", "a name nobody read said nothing")
  }

  /// The quality number is the preset editor's alone: History says what it
  /// became, and a run that only set quality was converted.
  func test_qualityIsNotSaidInHistory() {
    WordMark.current = "_"
    let heic = entry("ritratto.heic", at: 1, actions: [.convertFormat(to: .jpeg), .quality(level: 90)])
    XCTAssertEqual(run(heic).sentence(before: nil, after: nil).rest, " became JPEG")
    let same = entry("ritratto.jpeg", at: 1, actions: [.quality(level: 70)])
    XCTAssertEqual(run(same).sentence(before: nil, after: nil).rest, " was converted")
  }

  func test_aGroupDoneDifferently_saysWhatTheyShare() {
    WordMark.current = "_"
    let vela = entry("vela.png", at: 1)
    let barca = entry("barca_1600px.png", at: 2, words: [WordNote(word: "1600px", verdict: .done)])
    XCTAssertEqual(run(vela, barca).sentence(before: nil, after: nil).rest, " became JPEG", "800 and 1600 wide: the format is what they share")
    // Only a folder dropped as its names say is done differently file by file.
    let named = FolderRun(root: photos, presetId: nil)
    let jpeg = entry("vela_jpeg.png", at: 1, run: named)
    let tiff = entry("sole_tiff.png", at: 3, output: "sole.tiff", actions: [.convertFormat(to: .tiff)], run: named)
    XCTAssertEqual(run(jpeg, tiff).sentence(before: nil, after: nil).rest, " were converted")
  }

  func test_undone_saysWhenAndWhatIsBack() {
    var sole = entry("sole.png", at: 1)
    sole.undoneAt = start.addingTimeInterval(120)
    let copy = run(sole).sentence(before: nil, after: nil)
    XCTAssertEqual(copy.subject + copy.rest, "sole.png became JPEG, 800 px wide", "what happened still happened")
    XCTAssertEqual(copy.line, "Undone at \(HistoryDay.time(of: start.addingTimeInterval(120))) · what it made is in the Trash")
    sole.backupURL = URL(fileURLWithPath: "/tmp/backup/sole.png")
    XCTAssertEqual(run(sole).sentence(before: nil, after: nil).line,
                   "Undone at \(HistoryDay.time(of: start.addingTimeInterval(120))) · the original is back")
    XCTAssertTrue(run(sole).isUndone)
    XCTAssertFalse(run(entry("vela.png", at: 1)).isUndone)
  }

  func test_aGroupWithAFailure_countsWhatWasDone_andNamesTheRest() {
    WordMark.current = "_"
    var porto = entry("porto.png", at: 2, status: .failed)
    porto.errorMessage = "The file is damaged"
    let barca = entry("barca_gray.png", at: 3, words: [WordNote(word: "gray", verdict: .unknown)])
    let said = run(entry("vela.png", at: 1), porto, barca).sentence(before: nil, after: nil)
    XCTAssertEqual(said.subject + said.rest, "2 images became JPEG, 800 px wide")
    XCTAssertEqual(said.problems, [
      "porto.png wasn’t converted: The file is damaged.",
      "_gray wasn’t done on barca_gray.jpeg: not a word Forge knows.",
    ])
  }

  func test_nothingDone_saysHowItEnded() {
    let failed = run(entry("a.png", at: 1, status: .failed), entry("b.png", at: 2, status: .failed))
    XCTAssertEqual(failed.sentence(before: nil, after: nil).subject + failed.sentence(before: nil, after: nil).rest, "2 images couldn’t be converted")
    let stopped = run(entry("a.png", at: 1, status: .cancelled)).sentence(before: nil, after: nil)
    XCTAssertEqual(stopped.subject + stopped.rest, "a.png was stopped before it finished")
    XCTAssertEqual(stopped.problems, [])
    var skipped = entry("a.png", at: 1, status: .skipped)
    skipped.errorMessage = "It would not come out smaller."
    let left = run(skipped).sentence(before: nil, after: nil)
    XCTAssertEqual(left.subject + left.rest, "a.png was left as it was")
    XCTAssertEqual(left.line, "It would not come out smaller. · by the menu over the file", "why, in grey: nothing went wrong")
    XCTAssertEqual(left.problems, [])
  }

  func test_aChainWithoutAFormat_andOneNotRecorded() {
    let smaller = run(entry("a.png", at: 1, output: "a small.png", actions: [.resize(width: 800, height: nil, fitMode: .proportional)]))
    XCTAssertEqual(smaller.sentence(before: nil, after: nil).rest, " was converted: 800 px wide")
    var old = entry("a.png", at: 1, origin: nil)
    old.actions = nil
    old.presetName = "Web"
    XCTAssertEqual(run(old).sentence(before: nil, after: nil).rest, " was converted with “Web”")
    old.presetName = nil
    XCTAssertEqual(run(old).sentence(before: nil, after: nil).rest, " was converted")
  }

  func test_noOrigin_saysNobody() {
    let said = run(entry("vela.png", at: 1, origin: nil)).sentence(before: nil, after: nil)
    XCTAssertEqual(said.line, "In Photos", "an entry from before is not guessed at")
  }

  func test_thePlace_isWhereTheResultIsNow() {
    let elsewhere = ProcessingHistory(
      fileURL: photos.appendingPathComponent("a.png"), timestamp: start, status: .completed, duration: 1,
      outputURL: URL(fileURLWithPath: "/tmp/Esportati/a.jpeg"), actions: jpeg800, origin: .convert
    )
    XCTAssertEqual(run(elsewhere).sentence(before: nil, after: nil).line, "In Esportati · by Convert")
  }
}
