import Foundation
import UniformTypeIdentifiers

/// What the folders between a dropped or watched folder and a file say.
///
/// `clients_privacy/rossi_800px/photo.heic` is taken out of its metadata and
/// made 800 pixels wide: every folder from the one dropped down is read like a
/// file's name, and the file's own name is read over them. The folders above
/// the one dropped never count - the way to the Desktop is not an instruction.
struct PathWords: Hashable, Sendable {
  /// Folder names, the dropped or watched one first, down to the file's own.
  let folders: [String]

  init(folders: [String] = []) { self.folders = folders }

  /// - Returns: no folders when the file is not inside `root`.
  init(file: URL, root: URL) { self.init(folder: file.deletingLastPathComponent(), root: root) }

  /// The same for the folder a file is in, or would be in: the folder is
  /// there to be asked where it is, when the file is not yet, or no longer.
  /// A path under /private/var and the same one under /var were two places
  /// for a file that did not exist, and one for a file that did.
  init(folder: URL, root: URL) {
    let top = root.standardizedFileURL.pathComponents
    let parts = folder.standardizedFileURL.pathComponents
    guard parts.count >= top.count, Array(parts.prefix(top.count)) == top, let name = top.last else {
      self.folders = []
      return
    }
    self.folders = [name] + parts.dropFirst(top.count)
  }

  /// What the folders ask of a file of that type, the nearest winning.
  ///
  /// A word that is for another kind of file is passed over for this one: a
  /// folder `_mute` mutes its films and leaves its photographs as they are.
  func read(for type: UTType?, presets: [RulePreset] = []) -> NameTokens.Read {
    let words = Set(presets.compactMap(\.triggerWord))
    var read = NameTokens.Read.resolving(folders.map { NameTokens.read(folder: $0, for: type, skipping: words) })
    // ponytail: a folder that asks would ask once per file inside it; until
    // there is one question for a whole folder, the word does nothing there.
    read.ask = nil
    return read.suited(to: type.flatMap(ConvertKind.init(fileType:)))
  }

  /// How long a subfolder's name goes on asking, said in the name itself:
  /// `Trip_800px_always` converts whatever lands in it; `Trip_800px_once`
  /// what was in it when it was called that, and nothing that comes after.
  /// Words for a folder in a watched one: in a file's name they are a name.
  enum Lasting: String, CaseIterable, Sendable {
    case always, once

    init?(word: String) { self.init(rawValue: word.lowercased()) }
  }

  /// What the nearest folder under the watched one says of itself. The
  /// watched one's own name is passed over, as for what it asks.
  func lasting(presets: [RulePreset] = []) -> Lasting? {
    for folder in folders.dropFirst().reversed() {
      if let said = Self.pieces(of: folder, presets: presets).words.reversed().compactMap(Lasting.init(word:)).first { return said }
    }
    return nil
  }

  /// Whether a folder under the watched one asks something of this file: a
  /// word for its kind, or a preset's own word. The watched one's own name is
  /// passed over: it is where things arrive, not what is asked.
  func asksBelow(of url: URL, presets: [RulePreset]) -> Bool {
    let below = PathWords(folders: Array(folders.dropFirst()))
    return below.preset(for: url, in: presets) != nil
      || !below.read(for: UTType(filenameExtension: url.pathExtension), presets: presets).isEmpty
  }

  /// The preset named by the nearest folder that takes the file.
  func preset(for url: URL, in presets: [RulePreset]) -> RulePreset? {
    for folder in folders.reversed() {
      if let named = presets.first(where: { $0.isEnabled && $0.isTriggered(stem: folder) && $0.accepts(url) }) { return named }
    }
    return nil
  }

  /// The folder's name once what it says has been taken out: `rossi_800px`
  /// comes out as `rossi`.
  static func plain(_ folder: String, presets: [RulePreset] = []) -> String {
    pieces(of: folder, presets: presets).name.joined(separator: String(WordMark.current))
  }

  /// A folder's name in two: what it is called, and the words after it.
  private static func pieces(of folder: String, presets: [RulePreset]) -> (name: ArraySlice<String>, words: ArraySlice<String>) {
    let pieces = folder.split(separator: WordMark.current, omittingEmptySubsequences: false).map(String.init)
    let words = Set(presets.compactMap(\.triggerWord))
    var kept = pieces.count
    // From the end, as it is read: only the run of words at the end is words.
    while kept > 1, isWord(pieces[kept - 1], presetWords: words) { kept -= 1 }
    return (pieces[..<kept], pieces[kept...])
  }

  private static func isWord(_ piece: String, presetWords: Set<String>) -> Bool {
    if presetWords.contains(piece.lowercased()) || Tool(word: piece) != nil || Lasting(word: piece) != nil { return true }
    // Whatever kind of file, a word for one of them is a word.
    return !NameTokens.read(folder: "x" + WordMark.word(piece), for: nil).isEmpty
  }
}

extension NameTokens.Read {
  /// Only what that kind of file can be asked: a folder `_10MB` makes its
  /// photographs lighter, and has nothing to say to its films.
  func suited(to kind: ConvertKind?) -> NameTokens.Read {
    guard let kind else { return NameTokens.Read() }
    var read = self
    if !kind.supportsSizeLimit { read.ceiling = nil }
    if !kind.supportsResize { read.width = nil }
    if !kind.supportsQuality { read.quality = nil }
    if !kind.supportsPrivacy { read.privacy = nil }
    return read
  }
}
