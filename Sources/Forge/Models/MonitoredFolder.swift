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

  /// `~/Downloads` rather than `/Users/somebody/Downloads`: from the home the
  /// account has, and the one Forge was given, where it was given another.
  static func abbreviated(_ url: URL) -> String {
    let path = url.standardizedFileURL.path
    guard let home = accountHome, path.hasPrefix(home + "/") else { return (path as NSString).abbreviatingWithTildeInPath }
    return "~" + path.dropFirst(home.count)
  }

  private static let accountHome: String? = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }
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
    // Saved when When had four answers: as the two it has now say it.
    self = asTheyAskNow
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

    /// Before a folder said whether its named subfolders ask: one that
    /// watched all of them for renames left a file put into `Trip_800px`
    /// alone, and goes on doing so. `forge watch --recursive` is the same.
    var namesAskedBefore: Bool { self != .all }

    /// What converts a file once these are the ones watched. The other way
    /// round: with none watched, a file put into one asks nothing by itself,
    /// and a name asks again.
    func converts(from now: Converts) -> Converts { self == .none && now == .placed ? .renamedOrPlaced : now }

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
