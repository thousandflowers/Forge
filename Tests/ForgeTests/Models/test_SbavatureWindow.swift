import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// What the window says, said the way it is done.
final class SbavatureWindowTests: XCTestCase {

  // MARK: - 18. A box it fits inside is not a square

  func test_aBoxItFitsInside_saysUpTo() {
    XCTAssertEqual(PresetChip.text(.resize(width: 1280, height: 1280, fitMode: .proportional)), "up to 1280 px")
    XCTAssertEqual(PresetChip.text(.resize(width: 1920, height: 1080, fitMode: .proportional)), "up to 1920 × 1080 px")
  }

  func test_aBoxItIsMadeInto_saysItsSize() {
    for mode in [ResizeFitMode.cropCenter, .stretch, .pad] {
      XCTAssertEqual(PresetChip.text(.resize(width: 1080, height: 1080, fitMode: mode)), "1080 × 1080 px", mode.rawValue)
    }
  }

  func test_theStoreCards_sayWhatTheirSummarySays() throws {
    let chips = Dictionary(uniqueKeysWithValues: ReadyWords.entries.map { ($0.preset.name, PresetChip.said($0.preset.actions)) })
    XCTAssertTrue(try XCTUnwrap(chips["WhatsApp video"]).contains("up to 1280 px"))
    XCTAssertTrue(try XCTUnwrap(chips["Email picture"]).contains("up to 1600 px"))
  }

  // MARK: - 19. The example starts from a name with no word in it

  private func folder(_ converts: MonitoredFolder.Converts) -> MonitoredFolder {
    var folder = MonitoredFolder(url: URL(fileURLWithPath: "/tmp/w"), ruleId: AppModel.noPreset, destinationMode: .copyTo, destinationURL: nil, subfolders: .named)
    folder.converts = converts
    return folder
  }

  func test_aNameThatCarriesAFormatOrAPresetsWord_isNotTheExample() {
    WordMark.current = "_"
    XCTAssertFalse(MonitoredFolder.asksNothing("anD_mp4.png"), "a format named after the sign reads as a word")
    XCTAssertFalse(MonitoredFolder.asksNothing("trip_web.png", words: ["web"]), "a preset's own word is a word")
    XCTAssertTrue(MonitoredFolder.asksNothing("IMG_1234.JPG"))
    XCTAssertTrue(MonitoredFolder.asksNothing("my_holiday.png"))
    XCTAssertTrue(MonitoredFolder.asksNothing("Screenshot 2026-12-08 at 10.00.png"))
  }

  func test_theExampleFile_passesOverNamesWithWords() throws {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    try Data("x".utf8).write(to: place.appendingPathComponent("anD_mp4.png"))
    XCTAssertEqual(MonitoredFolder.exampleFile(in: place, preset: nil, made: []), "photo.png")
  }

  /// Where a name has to ask, the preset is what a file that asks is made
  /// into, and what its name says wins: the line under Makes says so.
  func test_makes_saysWhatThePresetIsFor_whenANameHasToAsk() {
    let square = RulePreset(name: "Instagram square", description: "A 1080 × 1080 JPEG, cropped from the middle.", category: .image,
                            actions: [.convertFormat(to: .jpeg), .resize(width: 1080, height: 1080, fitMode: .cropCenter)])
    let asks = folder(.renamedOrPlaced).makesHint(for: square)
    XCTAssertTrue(asks.hasPrefix("A 1080 × 1080 JPEG, cropped from the middle."), asks)
    XCTAssertTrue(asks.contains("whose name asks"), asks)
    XCTAssertEqual(folder(.everything).makesHint(for: square), "A 1080 × 1080 JPEG, cropped from the middle.")
  }

  // MARK: - 20. Bigger is said as the menu says it

  private func written(_ bytes: Int, from before: Int) throws -> String? {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    let output = place.appendingPathComponent("out.pdf")
    try Data(repeating: 0, count: bytes).write(to: output)
    let source = ProcessableFile(url: place.appendingPathComponent("in.rtf"), fileType: .rtf, fileName: "in.rtf", fileSize: Int64(before), dimensions: nil)
    return BatchViewModel.saving(from: [output], sources: [source])
  }

  func test_aResultFarBigger_saysBigger_withoutAPercentage() throws {
    let said = try XCTUnwrap(written(14_000, from: 43))
    XCTAssertEqual(said, "14 kB written, bigger")
  }

  func test_aResultSmaller_stillSaysHowMuch() throws {
    XCTAssertEqual(try written(250, from: 1000), "250 bytes written, 75% smaller")
  }

  // MARK: - 21. Compress is called _compress, and _lighter is still read

  func test_compress_isTheWord_andLighterIsStillRead() throws {
    XCTAssertEqual(Tool.lighter.word, "compress")
    XCTAssertEqual(Tool(word: "compress"), .lighter)
    XCTAssertEqual(Tool(word: "lighter"), .lighter, "a name or a preset written before is still read")
    XCTAssertEqual(NameTokens.read("photo_lighter.jpg").tools, [.lighter])
    XCTAssertTrue(Vocabulary.tools.contains { $0.word == "compress" })
    XCTAssertFalse(Vocabulary.tools.contains { $0.word == "lighter" })
  }

  func test_aPresetSavedWithLighter_stillOpens() throws {
    let saved = Data(#"{"kind":"tool","word":"lighter"}"#.utf8)
    XCTAssertEqual(try JSONDecoder().decode(Forge.Operation.self, from: saved), .tool(.lighter))
  }

  // MARK: - 25. A preset named for a format takes that format

  @MainActor func test_aSeedNamedForAFormat_takesOnlyThatFormat() throws {
    let png = try XCTUnwrap(AppModel.defaultPresets.first { $0.name == "PNG → JPEG" })
    XCTAssertTrue(png.accepts(URL(fileURLWithPath: "/tmp/a.png")))
    XCTAssertFalse(png.accepts(URL(fileURLWithPath: "/tmp/a.heic")))
    let pdf = try XCTUnwrap(AppModel.defaultPresets.first { $0.name == "PDF → JPEG" })
    XCTAssertFalse(pdf.accepts(URL(fileURLWithPath: "/tmp/a.rtf")))
  }

  /// One kept from before takes what new copies take, where it is as it was;
  /// one somebody changed is left as they made it.
  @MainActor func test_aStoredSeed_asItWas_isNarrowed_andAChangedOneIsNot() throws {
    var stored = try XCTUnwrap(AppModel.defaultPresets.first { $0.name == "PNG → JPEG" })
    stored.inputFormats = nil
    XCTAssertEqual(AppModel.narrowed(stored).inputFormats, ["png"])

    var changed = stored
    changed.actions.append(.tool(.gray))
    XCTAssertNil(AppModel.narrowed(changed).inputFormats)

    var chosen = stored
    chosen.inputFormats = ["png", "heic"]
    XCTAssertEqual(AppModel.narrowed(chosen).inputFormats, ["png", "heic"])
  }

  // MARK: - 28. Camera RAW lists each raw type once, with commas

  func test_cameraRAW_listsEachRawTypeOnce_withCommas() {
    let names = Capabilities.rawFormats
    XCTAssertEqual(names.count, Set(names).count, "\(names)")
    XCTAssertFalse(names.contains("TIF") || names.contains("TIFF"), "a TIFF is not a raw file: \(names)")
    let raw = Capabilities.all.first { $0.id == "raw" }
    guard case .available(let detail)? = raw?.status, names.count > 1 else { return }
    XCTAssertEqual(detail, names.joined(separator: ", "))
  }

  // MARK: - 31. One case for every kind of file

  func test_theTypeColumn_isInSentenceCase_withItsAcronymsKept() {
    let said = [
      "HEIF Image": "HEIF image", "WebP Image": "WebP image", "AIFF audio": "AIFF audio", "rich text (RTF)": "Rich text (RTF)",
      "Pages Document": "Pages document", "ICS File": "ICS file", "text": "Text", "Microsoft Word 97-2004 document": "Microsoft Word 97-2004 document",
      "QuickTime movie": "QuickTime movie", "Apple MPEG-4 audio": "Apple MPEG-4 audio", "JSON": "JSON",
    ]
    for (macOS, shown) in said { XCTAssertEqual(ProcessableFile.sentenceCase(macOS), shown, macOS) }
  }

  // MARK: - 33. The Store says it in US English, and says it truly

  func test_theStoreCards_sayAround_andDoNotCallBase64AFingerprint() {
    XCTAssertEqual(Tool.Kind.border.summary, "A frame around it, in white or black")
    XCTAssertFalse(Tool.Kind.digest.title == "Fingerprint", "Base64 is not a fingerprint")
    XCTAssertTrue(Tool.Kind.digest.title.contains("Base64"), Tool.Kind.digest.title)
    XCTAssertTrue(Tool.Kind.digest.summary.contains("fingerprint"), Tool.Kind.digest.summary)
  }
}
