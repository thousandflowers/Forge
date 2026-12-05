import Foundation

/// A folder that is watched for new files and automatically processes them
struct MonitoredFolder: Identifiable, Codable, Hashable, Sendable {
  var id = UUID()
  var url: URL
  var ruleId: UUID
  var destinationMode: DestinationMode
  var destinationURL: URL?
  var isActive = true
  /// Which of the folders inside it are watched with it.
  var subfolders: Subfolders = .none {
    didSet {
      let asked = subfolders.converts(from: converts)
      if asked != converts { converts = asked }
    }
  }
  /// Leave everything alone but the files whose names say what they want:
  /// what lets a whole desk be watched without every screenshot on it being
  /// converted.
  var onlyWhenRenamed = false
  /// Where only renames count: whether a file put into a subfolder whose name
  /// says what it wants is converted as it lands, the name being the asking.
  var namedSubfoldersAsk = true
  /// Where not everything is converted: whether a file's name asks. Off, a
  /// rename asks nothing, and only what is put into a named subfolder counts.
  var namesAsk = true

  var displayName: String {
    url.lastPathComponent
  }

  /// The folder as a sentence, the way Shortcuts lists an automation.
  var arrivalSentence: String {
    let place = Self.abbreviated(url)
    guard onlyWhenRenamed else { return "When files arrive in \(place)" }
    return namesAsk ? "When files are renamed in \(place)" : "When files are put in a named subfolder of \(place)"
  }

  /// What happens to them, in the same words: which preset, where the copies
  /// go, whether subfolders count.
  func detail(presetName: String) -> String {
    let destination: String
    switch destinationMode {
    case .overwrite: destination = "replaces the originals"
    case .copyTo: destination = destinationURL.map { "copies into \(Self.abbreviated($0))" } ?? "copies, but no folder is chosen"
    case .moveTo: destination = destinationURL.map { "moves into \(Self.abbreviated($0))" } ?? "moves, but no folder is chosen"
    }
    return [presetName, destination, subfolders.detail]
      .joined(separator: " · ")
  }

  /// `~/Downloads` rather than `/Users/somebody/Downloads`.
  static func abbreviated(_ url: URL) -> String {
    (url.standardizedFileURL.path as NSString).abbreviatingWithTildeInPath
  }
}

extension MonitoredFolder {
  private enum CodingKeys: String, CodingKey {
    case id, url, ruleId, destinationMode, destinationURL, isActive, includeSubfolders, subfolders, onlyWhenRenamed, namedSubfoldersAsk, namesAsk
  }

  /// A folder saved before a setting existed is a folder without it.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // Saved before there were three: subfolders, yes or no. And a choice
    // from a later version that this one has not heard of is read the same
    // way, and does not cost the folder.
    let before: Subfolders = (try c.decodeIfPresent(Bool.self, forKey: .includeSubfolders) ?? false) ? .all : .none
    let chosen = (try? c.decodeIfPresent(String.self, forKey: .subfolders)).flatMap { $0 }.flatMap(Subfolders.init(rawValue:))
    let namedSubfoldersAsk = try c.decodeIfPresent(Bool.self, forKey: .namedSubfoldersAsk) ?? (chosen ?? before).namesAskedBefore
    self.init(
      id: try c.decode(UUID.self, forKey: .id),
      url: try c.decode(URL.self, forKey: .url),
      ruleId: try c.decode(UUID.self, forKey: .ruleId),
      destinationMode: try c.decode(DestinationMode.self, forKey: .destinationMode),
      destinationURL: try c.decodeIfPresent(URL.self, forKey: .destinationURL),
      isActive: try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true,
      subfolders: chosen ?? before,
      onlyWhenRenamed: try c.decodeIfPresent(Bool.self, forKey: .onlyWhenRenamed) ?? false,
      namedSubfoldersAsk: namedSubfoldersAsk,
      // Something has to ask: a file saying neither does is read as names asking.
      namesAsk: try c.decodeIfPresent(Bool.self, forKey: .namesAsk) ?? true || !namedSubfoldersAsk
    )
    // And something to ask it of: see `Subfolders.converts(from:)`.
    let asked = subfolders.converts(from: converts)
    if asked != converts { converts = asked }
  }
}

extension MonitoredFolder {
  /// What has to ask before a file in the folder is converted. Two things
  /// can, each ticked by itself; with neither there is nothing to wait for,
  /// and whatever arrives is converted.
  struct Converts: OptionSet, Hashable, Sendable {
    let rawValue: Int

    /// A file whose name says what it wants.
    static let renamed = Converts(rawValue: 1 << 0)
    /// A file put into a subfolder whose name says what it wants.
    static let placed = Converts(rawValue: 1 << 1)
    static let everything: Converts = []
    static let renamedOrPlaced: Converts = [.renamed, .placed]

    /// The ticks, in the order they are offered under Everything.
    static let choices: [Converts] = [.renamed, .placed]

    /// What a tick is called. Everything is the one for none of them.
    var title: String {
      switch self {
      case .renamed: return "Renamed files"
      case .placed: return "Files put in a named subfolder"
      default: return "Everything"
      }
    }

    var explanation: String {
      let once = WordMark.word(PathWords.Lasting.once.rawValue), always = WordMark.word(PathWords.Lasting.always.rawValue)
      switch self {
      case .renamedOrPlaced:
        return "A file is left alone until its name says what it wants: photo_max2MB, photo_privacy, or a preset’s own word. "
          + "One put into a subfolder like Trip_800px is converted as it lands, unless the subfolder says \(once)."
      case .renamed:
        return "A file is left alone until its name says what it wants, in a subfolder like Trip_800px too, unless the subfolder says \(always)."
      case .placed:
        return "A file put into a subfolder like Trip_800px is converted as it lands, unless the subfolder says \(once). "
          + "Anywhere else it is left alone, whatever it is called."
      default: return "Whatever lands in the folder is converted."
      }
    }

    /// A tick put on, or taken off: the last one off leaves Everything.
    func toggled(_ choice: Converts) -> Converts { symmetricDifference(choice) }

    /// Everything ticked takes the others off. Taken off, there has to be
    /// something that asks: both do.
    func settingEverything(_ on: Bool) -> Converts { on ? .everything : isEmpty ? .renamedOrPlaced : self }

    /// Which subfolders are watched once this is chosen. Only what is put
    /// into a named subfolder, with none watched, would convert nothing:
    /// the named ones are watched with it.
    func subfolders(from now: Subfolders) -> Subfolders { self == .placed && now == .none ? .named : now }
  }

  var converts: Converts {
    get {
      guard onlyWhenRenamed else { return .everything }
      return (namesAsk ? Converts.renamed : []).union(namedSubfoldersAsk ? .placed : [])
    }
    set {
      onlyWhenRenamed = !newValue.isEmpty
      // With everything converted neither is asked: left as they begin.
      namesAsk = newValue.isEmpty || newValue.contains(.renamed)
      namedSubfoldersAsk = newValue.isEmpty || newValue.contains(.placed)
      let watched = newValue.subfolders(from: subfolders)
      if watched != subfolders { subfolders = watched }
    }
  }
}

extension MonitoredFolder {
  /// Which of the folders inside a watched folder are watched with it.
  enum Subfolders: String, Codable, CaseIterable, Sendable {
    case none, named, all

    var title: String {
      switch self {
      case .none: return "None"
      case .named: return "Named only"
      case .all: return "All"
      }
    }

    /// What that comes to, under the choice.
    var explanation: String {
      switch self {
      case .none: return "Only what lands in the folder itself."
      case .named: return "Also what lands in a subfolder whose name says what it wants, like Trip_800px."
      case .all: return "Also what lands in any subfolder."
      }
    }

    /// Before a folder said whether its named subfolders ask: one that
    /// watched all of them for renames left a file put into `Trip_800px`
    /// alone, and goes on doing so. `forge watch --recursive` is the same.
    var namesAskedBefore: Bool { self != .all }

    /// What converts a file once these are the ones watched. The other way
    /// round: with none watched, a file put into one asks nothing by itself,
    /// and a name asks again.
    func converts(from now: Converts) -> Converts { self == .none && now == .placed ? .renamedOrPlaced : now }

    /// As it is said in a folder's line.
    var detail: String {
      switch self {
      case .none: return "subfolders ignored"
      case .named: return "named subfolders too"
      case .all: return "subfolders too"
      }
    }

    /// - Parameter below: the folders between the watched one and the file,
    ///   the nearest to the watched one first.
    /// - Parameter says: whether a folder's name says what it wants.
    func covers(below: [String], says: (String) -> Bool) -> Bool {
      guard let first = below.first else { return true }
      switch self {
      case .none: return false
      case .all: return true
      // The one inside the watched folder has to say it: found by looking
      // at one name, and not by reading every folder on the disk below.
      case .named: return says(first)
      }
    }
  }

  /// Whether what is at `url`, a file or a folder, is this folder's to hear
  /// of. The app, the watcher and `forge watch` all ask it here.
  func covers(_ url: URL, says: (String) -> Bool) -> Bool { hears(in: url.deletingLastPathComponent(), says: says) }

  /// Whether what lands in `place` is heard of: the folder itself, or one
  /// of the subfolders watched with it.
  func hears(in place: URL, says: (String) -> Bool) -> Bool {
    let folders = PathWords(folder: place, root: url).folders
    guard !folders.isEmpty else { return false }
    return subfolders.covers(below: Array(folders.dropFirst()), says: says)
  }

  /// Both are written: what is chosen now, and the yes or no the version
  /// before this one reads, so that going back to it loses no folder.
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(url, forKey: .url)
    try c.encode(ruleId, forKey: .ruleId)
    try c.encode(destinationMode, forKey: .destinationMode)
    try c.encodeIfPresent(destinationURL, forKey: .destinationURL)
    try c.encode(isActive, forKey: .isActive)
    try c.encode(subfolders == .all, forKey: .includeSubfolders)
    try c.encode(subfolders, forKey: .subfolders)
    try c.encode(onlyWhenRenamed, forKey: .onlyWhenRenamed)
    try c.encode(namedSubfoldersAsk, forKey: .namedSubfoldersAsk)
    try c.encode(namesAsk, forKey: .namesAsk)
  }
}

enum DestinationMode: String, Codable, CaseIterable, Sendable {
  case copyTo = "copy_to"
  case moveTo = "move_to"
  case overwrite = "overwrite"

  var displayName: String {
    switch self {
    case .overwrite: return "Replace the original"
    case .copyTo: return "Copy to…"
    case .moveTo: return "Move to…"
    }
  }
}
