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
  var subfolders: Subfolders = .none
  /// Leave everything alone but the files whose names say what they want:
  /// what lets a whole desk be watched without every screenshot on it being
  /// converted.
  var onlyWhenRenamed = false
  /// Where only renames count: whether a file put into a subfolder whose name
  /// says what it wants is converted as it lands, the name being the asking.
  var namedSubfoldersAsk = true

  var displayName: String {
    url.lastPathComponent
  }

  /// The folder as a sentence, the way Shortcuts lists an automation.
  var arrivalSentence: String { "When files \(onlyWhenRenamed ? "are renamed" : "arrive") in \(Self.abbreviated(url))" }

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
    case id, url, ruleId, destinationMode, destinationURL, isActive, includeSubfolders, subfolders, onlyWhenRenamed, namedSubfoldersAsk
  }

  /// A folder saved before a setting existed is a folder without it.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // Saved before there were three: subfolders, yes or no. And a choice
    // from a later version that this one has not heard of is read the same
    // way, and does not cost the folder.
    let before: Subfolders = (try c.decodeIfPresent(Bool.self, forKey: .includeSubfolders) ?? false) ? .all : .none
    let chosen = (try? c.decodeIfPresent(String.self, forKey: .subfolders)).flatMap { $0 }.flatMap(Subfolders.init(rawValue:))
    self.init(
      id: try c.decode(UUID.self, forKey: .id),
      url: try c.decode(URL.self, forKey: .url),
      ruleId: try c.decode(UUID.self, forKey: .ruleId),
      destinationMode: try c.decode(DestinationMode.self, forKey: .destinationMode),
      destinationURL: try c.decodeIfPresent(URL.self, forKey: .destinationURL),
      isActive: try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true,
      subfolders: chosen ?? before,
      onlyWhenRenamed: try c.decodeIfPresent(Bool.self, forKey: .onlyWhenRenamed) ?? false,
      namedSubfoldersAsk: try c.decodeIfPresent(Bool.self, forKey: .namedSubfoldersAsk) ?? (chosen ?? before).namesAskedBefore
    )
  }
}

extension MonitoredFolder {
  /// When a file in the folder is converted: the three there are to choose
  /// from, for what a folder is asked in two parts.
  enum Converts: String, CaseIterable, Sendable {
    case arrivals, renamedOrPlaced, renamed

    var title: String {
      switch self {
      case .arrivals: return "Every file that arrives"
      case .renamedOrPlaced: return "Renamed files, and files put in a named subfolder"
      case .renamed: return "Renamed files only"
      }
    }

    var explanation: String {
      switch self {
      case .arrivals: return "Whatever lands in the folder is converted."
      case .renamedOrPlaced:
        return "A file is left alone until its name says what it wants: photo_max2MB, photo_privacy, or a preset’s own word. "
          + "One put into a subfolder like Trip_800px is converted as it lands, unless the subfolder says \(WordMark.word(PathWords.Lasting.once.rawValue))."
      case .renamed:
        return "A file is left alone until its name says what it wants, in a subfolder like Trip_800px too, "
          + "unless the subfolder says \(WordMark.word(PathWords.Lasting.always.rawValue))."
      }
    }
  }

  var converts: Converts {
    get { !onlyWhenRenamed ? .arrivals : namedSubfoldersAsk ? .renamedOrPlaced : .renamed }
    set {
      onlyWhenRenamed = newValue != .arrivals
      namedSubfoldersAsk = newValue != .renamed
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
