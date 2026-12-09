import Foundation
import UniformTypeIdentifiers

/// A watched folder as the Folders pane asks it: When, In subfolders too,
/// Makes and Goes to. Only how it is put: the folder itself is as it was, and
/// every folder there is reads as one answer to each and is written back by
/// them as it was.
extension MonitoredFolder {
  /// What has to happen to a file for it to be converted.
  enum When: CaseIterable, Hashable {
    case anything, renamed, lands, renamedOrLands

    var converts: Converts {
      switch self {
      case .anything: return .everything
      case .renamed: return .renamed
      case .lands: return .placed
      case .renamedOrLands: return .renamedOrPlaced
      }
    }

    init(_ converts: Converts) { self = Self.allCases.first { $0.converts == converts } ?? .renamedOrLands }

    var title: String {
      switch self {
      case .anything: return "Anything arrives"
      case .renamed: return "A file is renamed"
      case .lands: return "A file lands in a subfolder that asks, like \(Self.trip)"
      case .renamedOrLands: return "A file is renamed, or lands in a subfolder that asks"
      }
    }

    /// The one line under it.
    var hint: String {
      switch self {
      case .anything: return "Whatever lands in the folder is converted."
      case .renamed: return "A file is left alone until its name says what it wants, like photo\(WordMark.word(Self.word))."
      case .lands: return "A file put into \(Self.trip) is converted as it lands. Renaming one does nothing."
      case .renamedOrLands: return "Rename a file to photo\(WordMark.word(Self.word)), or put it into \(Self.trip)."
      }
    }

    /// In the list, before the arrow.
    var short: String {
      switch self {
      case .anything: return "Anything arrives"
      case .renamed: return "Renamed"
      case .lands: return "Lands in a subfolder that asks"
      case .renamedOrLands: return "Renamed, or lands in a subfolder that asks"
      }
    }

    /// Which subfolders are watched with the box off, and ticked. A file put
    /// into a named subfolder needs those watched, box or no box.
    var off: Subfolders { self == .lands ? .named : .none }
    var on: Subfolders { self == .anything || self == .lands ? .all : .named }
    /// Ticked, whether it is all of them or only those that ask. Where only
    /// those that ask count, ticked is all of them.
    var choosesWhichSubfolders: Bool { self != .lands }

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

    /// The box ticked or not.
    func ticking(_ on: Bool) -> Choice { .make(when, on ? when.on : when.off) }

    /// Another When, the box as it was: what was watched stays watched.
    func choosing(_ new: When) -> Choice { .make(new, inSubfolders ? subfolders : new.off) }

    /// All of them, or only those that ask.
    func picking(_ which: Subfolders) -> Choice { .make(when, which) }

    /// The line under it. With no subfolder watched, one that asks is not
    /// heard: what it would take is said instead of promised.
    var hint: String {
      guard when == .renamedOrLands, subfolders == .none else { return when.hint }
      return "Rename a file to photo\(WordMark.word(When.word)). Tick In subfolders too and one put into \(When.trip) counts as well."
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

  /// With nothing put into a subfolder heard, only a rename asks.
  private var heardWhen: When {
    let when = When(converts)
    return when == .renamedOrLands && subfolders == .none ? .renamed : when
  }

  // MARK: - In the list

  /// `Renamed → as its name says → next to it`. Nil for what the name says.
  func summary(presetName: String?) -> String {
    [heardWhen.short, presetName ?? "as its name says", whereItGoes].joined(separator: " → ")
  }

  // MARK: - For example

  /// No word in its name says anything yet: a file to give the example with.
  static func asksNothing(_ name: String) -> Bool {
    let file = name as NSString
    let type = UTType(filenameExtension: file.pathExtension)
    // Any sign between words, not only the one in force: what Forge made
    // carries its own after them, `photo_800px-800`.
    let pieces = file.deletingPathExtension.components(separatedBy: CharacterSet.alphanumerics.inverted).dropFirst()
    return !pieces.contains { NameTokens.word($0, for: type) != nil || Tool(word: $0) != nil }
  }

  /// A file it might hear of, named as it would have to be, and what would
  /// come of it: worked out from what it is set to do.
  func example(for sample: String, preset: RulePreset?) -> (name: String, result: String) {
    let word = WordMark.word(preset?.triggerWord ?? When.word)
    let file = sample as NSString
    let typed = file.deletingPathExtension + word + (file.pathExtension.isEmpty ? "" : ".\(file.pathExtension)")
    let name: String
    switch heardWhen {
    // A preset takes it as it is; without one, it is the words that say.
    case .anything: name = preset == nil ? typed : sample
    case .renamed, .renamedOrLands: name = typed
    case .lands: name = "Trip\(word)/\(sample)"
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
  static func exampleFile(in folder: URL, preset: RulePreset?, made: Set<String>) -> String {
    let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let dated = files.compactMap { url -> (URL, Date)? in
      guard asksNothing(url.lastPathComponent), takes(url, preset), !made.contains(url.standardizedFileURL.path),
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
