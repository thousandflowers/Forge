import Foundation
import UniformTypeIdentifiers

/// A watched folder as the Folders pane asks it: When, In subfolders too,
/// Makes and Goes to. Only how it is put: the folder itself is as it was, and
/// every folder there is reads as one answer to each and is written back by
/// them as it was.
extension MonitoredFolder {
  /// What has to happen to a file for it to be converted: anything that
  /// arrives, or a file whose name asks, by being renamed or by being put
  /// into a folder whose name asks.
  enum When: CaseIterable, Hashable {
    case anything, nameAsks

    var converts: Converts { self == .anything ? .everything : .renamedOrPlaced }

    /// A rename alone, or a subfolder alone, is a name asking too: what the
    /// pane offers before it had two choices.
    init(_ converts: Converts) { self = converts.isEmpty ? .anything : .nameAsks }

    /// In the pop-up, and in the list before the arrow.
    var title: String { self == .anything ? "Anything arrives" : "Its name asks" }

    /// Which subfolders are watched with the box off, and ticked. A name
    /// asking hears a file put into a subfolder that asks, box or no box.
    var off: Subfolders { self == .anything ? .none : .named }

    /// The line under it, the box as it is.
    func hint(inSubfolders: Bool) -> String {
      switch self {
      case .anything:
        return inSubfolders ? "Whatever lands here or in any folder inside it is converted." : "Whatever lands in the folder is converted."
      case .nameAsks:
        let line = "Rename a file to photo\(WordMark.word(Self.word)), or put it into a folder named \(Self.trip)"
        return line + (inSubfolders ? ", here or in any folder inside it." : ".")
      }
    }

    /// The word an example is written with where nothing has its own.
    static let word = "800px"
    static var trip: String { "Trip" + WordMark.word(word) }
  }

  /// The answers in the pane, all of one piece.
  struct Choice: Hashable {
    var when: When
    var inSubfolders: Bool
    var subfolders: Subfolders

    static func make(_ when: When, _ subfolders: Subfolders) -> Choice {
      Choice(when: when, inSubfolders: subfolders != when.off, subfolders: subfolders)
    }

    /// The box ticked or not: ticked is every subfolder.
    func ticking(_ on: Bool) -> Choice { .make(when, on ? .all : when.off) }

    /// Another When, the box as it was.
    func choosing(_ new: When) -> Choice { .make(new, inSubfolders ? .all : new.off) }

    /// The line under it. Anything arriving in the subfolders that ask, and
    /// only those, was a choice once: said as it is until the box is touched.
    var hint: String {
      guard when == .anything, subfolders == .named else { return when.hint(inSubfolders: subfolders == .all) }
      return "Whatever lands in the folder, or in a subfolder that asks like \(When.trip), is converted."
    }
  }

  var choice: Choice { .make(When(converts), subfolders) }

  /// The same folder answering as chosen.
  func with(_ choice: Choice) -> MonitoredFolder {
    var folder = self
    folder.converts = choice.when.converts
    folder.subfolders = choice.subfolders
    return folder
  }

  /// As the pane can say it: a name that asks is heard both ways, renamed or
  /// put into a subfolder that asks, and those subfolders are watched for
  /// it. Anything arriving is left as it was.
  var asTheyAskNow: MonitoredFolder {
    guard !converts.isEmpty else { return self }
    var folder = self
    folder.converts = .renamedOrPlaced
    if folder.subfolders == .none { folder.subfolders = .named }
    return folder
  }

  // MARK: - Goes to

  /// Where the pop-up says it goes: nowhere said is next to the file, and so
  /// is the folder itself.
  ///
  /// Moved into the folder itself is shown as that folder: the originals go,
  /// and "next to it" would say they stay.
  var shownDestination: URL? {
    guard let destinationURL,
          destinationMode == .moveTo || destinationURL.standardizedFileURL.path != url.standardizedFileURL.path else { return nil }
    return destinationURL
  }

  /// Where it goes, as Goes to shows it.
  var destination: DestinationPicker.Destination { .init(mode: destinationMode, url: shownDestination) }

  /// Where copies go and what becomes of the originals, both at once.
  func going(_ mode: DestinationMode, to place: URL?) -> MonitoredFolder {
    var folder = going(to: place)
    folder.destinationMode = mode
    return folder
  }

  /// Next to the file, for a preset, is into the folder itself: its copies
  /// need somewhere to go. A folder that does what names say writes beside
  /// the file whatever it is told.
  func going(to place: URL?) -> MonitoredFolder {
    var folder = self
    folder.destinationURL = place ?? (ruleId == AppModel.noPreset ? nil : url)
    return folder
  }

  /// Making what the preset with that id makes. A folder that did what names
  /// say replaced the original only because Backups kept it: given a preset it
  /// copies into itself. Nothing replaces an original Backups does not keep.
  func making(_ id: UUID, backsUp: Bool) -> MonitoredFolder {
    var folder = self
    folder.ruleId = id
    guard id != AppModel.noPreset else { return folder }
    let wasNames = ruleId == AppModel.noPreset
    if wasNames || (destinationMode == .overwrite && !backsUp) { return folder.going(.copyTo, to: nil) }
    return folder.lacksDestination ? folder.going(to: nil) : folder
  }

  /// As it acts. One that does what names say was never asked where: it does
  /// what is safe now, as `Automatic.mode` says, beside the file.
  func asItWorks(backsUp: Bool) -> MonitoredFolder {
    guard ruleId == AppModel.noPreset else { return self }
    var folder = self
    folder.destinationMode = Automatic.mode(backsUp: backsUp)
    folder.destinationURL = nil
    return folder
  }

  /// Where it goes, in a few words.
  private var whereItGoes: String {
    switch destinationMode {
    case .overwrite: return "in its place"
    case .copyTo: return shownDestination.map { "into \($0.lastPathComponent)" } ?? "next to it"
    case .moveTo: return shownDestination.map { "moved into \($0.lastPathComponent)" } ?? "next to it"
    }
  }

  // MARK: - In the list

  /// `Its name asks → as its name says → next to it`. Nil for what the name says.
  func summary(presetName: String?) -> String {
    [When(converts).title, presetName ?? "as its name says", whereItGoes].joined(separator: " → ")
  }

  // MARK: - For example

  /// No word in its name says anything yet: a file to give the example with.
  /// - Parameter words: the presets' own words, which are words too.
  static func asksNothing(_ name: String, words: Set<String> = []) -> Bool {
    let file = name as NSString
    let type = UTType(filenameExtension: file.pathExtension)
    // Any sign between words, not only the one in force: what Forge made
    // carries its own after them, `photo_800px-800`.
    let pieces = file.deletingPathExtension.components(separatedBy: CharacterSet.alphanumerics.inverted).dropFirst()
    if pieces.contains(where: { NameTokens.word($0, for: type) != nil || Tool(word: $0) != nil || words.contains($0.lowercased()) }) { return false }
    // A format after the sign reads as one asked for: `anD_mp4.png` given
    // a word would read as two.
    let signed = file.deletingPathExtension.split(separator: WordMark.current).dropFirst()
    return !signed.contains { UTType(filenameExtension: String($0)).map { !$0.isDynamic } ?? false }
  }

  /// The line under Makes: what the preset makes and, where a name has to
  /// ask, what it is for. A file whose name asks starts from the preset, and
  /// what the name says is done over it, a size in place of its size.
  func makesHint(for preset: RulePreset) -> String {
    let made = preset.description.isEmpty ? PresetChip.said(preset.actions).joined(separator: " · ") : preset.description
    guard When(converts) == .nameAsks else { return made }
    return made + " Each file whose name asks starts from this, and what the name says wins."
  }

  /// A file it might hear of, named as it would have to be, and what would
  /// come of it: worked out from what it is set to do.
  func example(for sample: String, preset: RulePreset?) -> (name: String, result: String) {
    let word = WordMark.word(preset?.triggerWord ?? When.word)
    let file = sample as NSString
    let typed = file.deletingPathExtension + word + (file.pathExtension.isEmpty ? "" : ".\(file.pathExtension)")
    let name: String
    switch When(converts) {
    // A preset takes it as it is; without one, it is the words that say.
    case .anything: name = preset == nil ? typed : sample
    case .nameAsks: name = typed
    }
    let base = preset?.actions ?? []
    let steps = name == sample ? base : NameTokens.applying(to: base, from: typed)
    let said = PresetChip.said(steps)
    let what = said.isEmpty ? "converted" : said.joined(separator: " · ")
    // The preset alone would not make that: the word in the name changed it.
    let because = preset != nil && steps != base ? ", because the name asks" : ""
    return (name, "\(what)\(because), \(whereItGoes)")
  }

  /// Made-up files to give the example with, one of each kind: the first the
  /// rule takes, where the folder holds none.
  private static let madeUp = ["photo.png", "clip.mov", "song.m4a", "letter.pdf", "table.csv"]

  /// The newest file in the folder that the rule above would take, that asks
  /// nothing yet and that Forge did not make; else a made-up one it would take.
  /// - Parameter words: the presets' own words, passed over like Forge's.
  static func exampleFile(in folder: URL, preset: RulePreset?, made: Set<String>, words: Set<String> = []) -> String {
    let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let dated = files.compactMap { url -> (URL, Date)? in
      guard asksNothing(url.lastPathComponent, words: words), takes(url, preset), !made.contains(url.standardizedFileURL.path),
            let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
      return (url, values.contentModificationDate ?? .distantPast)
    }
    return dated.max { $0.1 < $1.1 }?.0.lastPathComponent ?? madeUpName(for: preset)
  }

  /// What the preset takes; without one, anything Forge can convert.
  private static func takes(_ url: URL, _ preset: RulePreset?) -> Bool {
    guard let preset else { return kind(of: url.pathExtension) != nil }
    return preset.accepts(url)
  }

  private static func kind(of pathExtension: String) -> ConvertKind? {
    UTType(filenameExtension: pathExtension).flatMap { ConvertKind(fileType: $0) }
  }

  /// One named for what it is: a HEIC is `photo.heic`, a film `clip.mov`.
  private static func madeUpName(for preset: RulePreset?) -> String {
    let named = (preset?.inputFormats ?? []).map { format in
      let stem = madeUp.first { kind(of: ($0 as NSString).pathExtension) == kind(of: format) } ?? "photo"
      return "\((stem as NSString).deletingPathExtension).\(format)"
    }
    return (named + madeUp).first { takes(URL(fileURLWithPath: "/\($0)"), preset) } ?? "photo.png"
  }
}
