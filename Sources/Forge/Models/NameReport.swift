import Foundation
import UniformTypeIdentifiers

/// What was done about one word of a name.
struct WordNote: Codable, Hashable, Sendable {
  enum Verdict: Codable, Hashable, Sendable {
    case done
    /// A word, for other kinds of file than this one. Empty where it is a
    /// preset's own word and the preset does not take this file.
    case notForThis([ConvertKind])
    case unknown
    /// Written with a slip in it, and taken as what it was meant to be.
    case readAs(String)
  }

  /// As it was written, without what joins it to the name.
  var word: String
  var verdict: Verdict

  var isDone: Bool {
    switch verdict {
    case .done, .readAs: return true
    case .notForThis, .unknown: return false
    }
  }

  /// `_1080p skipped: only for videos`
  var line: String {
    switch verdict {
    case .done: return "_\(word)"
    case .readAs(let meant): return "_\(word) read as _\(meant)"
    case .unknown: return "_\(word) skipped: not a word Forge knows"
    case .notForThis(let kinds) where kinds.isEmpty: return "_\(word) skipped: not for this kind of file"
    case .notForThis(let kinds): return "_\(word) skipped: only for \(Self.list(kinds.map(\.plural)))"
    }
  }

  /// For a card or a row of History: the words that were done on one line,
  /// and each of the others on its own, with what became of it.
  static func lines(_ notes: [WordNote]) -> [String] {
    let done = notes.filter { $0.verdict == .done }.map(\.line).joined(separator: " ")
    return (done.isEmpty ? [] : [done]) + notes.filter { $0.verdict != .done }.map(\.line)
  }

  /// `images, videos and documents`
  private static func list(_ names: [String]) -> String {
    names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
  }
}

/// What a name said, word by word: what was done, what was passed over, why.
///
/// A name that came as it is is read as `NameTokens` reads it: from the end,
/// up to the first piece that is not a word, because `holidays_sea.jpg` is a
/// photograph of the sea. What somebody has just typed in a rename is another
/// matter: every piece of it was meant for Forge, so each is either done or
/// said to have been passed over, and the words among them are done whatever
/// stands between.
struct NameReport: Hashable, Sendable {
  /// In the order they are written.
  private(set) var notes: [WordNote] = []
  /// What the ones that were done add up to.
  private(set) var read = NameTokens.Read()
  /// How many of them, at the end, were typed in this rename.
  private(set) var typed = 0
  /// What a word nobody knows may have been meant to be.
  private(set) var close: [String: [String]] = [:]
  private let fileName: String

  /// - Parameter before: what the file was called, where it has just been renamed.
  init(_ fileName: String, before: String? = nil, presets: [RulePreset] = []) {
    self.fileName = fileName
    let pieces = Self.pieces(fileName)
    guard pieces.count > 1 else { return }
    let type = UTType(filenameExtension: (fileName as NSString).pathExtension)
    let words = pieces.dropFirst().map { Self.note($0, in: fileName, type: type, presets: presets) }

    // The first piece is never a word, so it is not asked whether it changed.
    let old = before.map { Self.pieces($0).dropFirst().map { $0.lowercased() } }
    let kept = old.map { old in zip(words, old).prefix { $0.note.word.lowercased() == $1 }.count } ?? words.count
    // Before what was typed, as it always was: a word, or the name begins.
    let read = words[..<kept].reversed().prefix { $0.note.verdict == .done }.count
    // A number typed after a name is a date or a count, and part of the name.
    let fresh = words[kept...].filter { $0.note.verdict != .unknown || $0.note.word.contains(where: \.isLetter) }
    let said = words[(kept - read)..<kept] + fresh
    notes = said.map(\.note)
    typed = fresh.count
    self.read = .resolving(said.filter { $0.note.isDone }.map(\.read))
    for word in notes.suffix(typed) where word.verdict == .unknown {
      let meant = Self.slips(of: word.word) { Self.note($0, in: fileName, type: type, presets: presets).note.verdict == .done }
      if !meant.isEmpty { close[word.word] = meant }
    }
  }

  /// Asked, and it was meant as it was written: it is a word nobody knows.
  var leavingSlips: NameReport {
    var left = self
    left.close = [:]
    return left
  }

  /// The name was put right, and this says what was written before it was.
  func reading(_ written: String, as meant: String) -> NameReport {
    var read = self
    if let place = notes.lastIndex(where: { $0.word.lowercased() == meant.lowercased() && $0.verdict == .done }) {
      read.notes[place] = WordNote(word: written, verdict: .readAs(meant))
    }
    return read
  }

  var lines: [String] { WordNote.lines(notes) }

  /// What is asked about the first word with a slip in it.
  var question: (word: String, meant: [String], line: String)? {
    guard let (word, meant) = close.min(by: { $0.key < $1.key }) else { return nil }
    let offered = meant.prefix(Self.mostOffered).map { "_" + $0 }.joined(separator: " or ")
    return (word, Array(meant.prefix(Self.mostOffered)), "_\(word) is not a word Forge knows. Did you mean \(offered)?")
  }

  /// More than this is a list to read, and not a question.
  private static let mostOffered = 2

  /// Something was typed for Forge, and none of it is anything it can do.
  var saysNothing: Bool { typed > 0 && !notes.suffix(typed).contains(where: \.isDone) }

  /// The name with the one slip in it put right, where that can be done
  /// without asking: one word it could be, long enough that no name looks
  /// like it by chance, and no number in it.
  var corrected: String? {
    guard close.count == 1, let (word, meant) = close.first, meant.count == 1,
          word.count >= Self.longEnough, !word.contains(where: \.isNumber) else { return nil }
    return name(putting: meant[0], for: word)
  }

  /// Gary is a name, and `_gary` is one letter from `_gray`.
  private static let longEnough = 6

  func name(putting meant: String, for word: String) -> String {
    var pieces = Self.pieces(fileName)
    guard let place = pieces.indices.dropFirst().last(where: { pieces[$0].lowercased() == word.lowercased() }) else { return fileName }
    pieces[place] = meant
    let ext = (fileName as NSString).pathExtension
    return pieces.joined(separator: "_") + (ext.isEmpty ? "" : "." + ext)
  }

  private static func pieces(_ fileName: String) -> [String] {
    (fileName as NSString).deletingPathExtension.split(separator: "_").map(String.init)
  }

  /// What one piece is, and what it adds where it is done.
  private static func note(_ piece: String, in fileName: String, type: UTType?, presets: [RulePreset]) -> (note: WordNote, read: NameTokens.Read) {
    func note(_ verdict: WordNote.Verdict, _ read: NameTokens.Read = .init()) -> (WordNote, NameTokens.Read) {
      (WordNote(word: piece, verdict: verdict), read)
    }
    let kind = type.flatMap(ConvertKind.init(fileType:))
    func only(_ takes: (ConvertKind) -> Bool) -> WordNote.Verdict? {
      guard let kind, !takes(kind) else { return nil }
      return .notForThis(ConvertKind.allCases.filter(takes))
    }
    if let read = NameTokens.word(piece, for: type) {
      // A width over a recording is a word, and not one for a recording.
      let other = read.width != nil ? only(\.supportsResize) : read.quality != nil ? only(\.supportsQuality) : read.privacy != nil ? only(\.supportsPrivacy) : nil
      return note(other ?? .done, other == nil ? read : .init())
    }
    if let called = presets.first(where: { $0.isEnabled && $0.triggerWord == piece.lowercased() }) {
      return note(called.accepts(URL(fileURLWithPath: fileName)) ? .done : .notForThis([]))
    }
    if let tool = Tool(word: piece) {
      return note(.notForThis(ConvertKind.allCases.filter(tool.kind.kinds.contains)))
    }
    return note(.unknown)
  }

  /// The words one slip away from this: a letter more, fewer or other, or two
  /// that changed places. Found by trying them, so that whatever is a word is
  /// one here too.
  ///
  /// A number is a date or a count and is left as it is, and so is one letter
  /// beside a number: `_v20` is a version, not `_q20` mistyped.
  private static func slips(of word: String, isWord: (String) -> Bool) -> [String] {
    let typed = Array(word.lowercased())
    guard typed.filter(\.isLetter).count >= 2, typed.count <= longest else { return [] }
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    var tried: Set<String> = [String(typed)], found: [String] = []
    func attempt(_ candidate: [Character]) {
      let text = String(candidate)
      if tried.insert(text).inserted, isWord(text) { found.append(text) }
    }
    for place in 0...typed.count {
      let start = Array(typed[..<place])
      for letter in letters {
        attempt(start + [letter] + Array(typed[place...]))
        if place < typed.count, typed[place].isLetter { attempt(start + [letter] + Array(typed[(place + 1)...])) }
      }
      guard place < typed.count else { continue }
      if typed[place].isLetter { attempt(start + Array(typed[(place + 1)...])) }
      // Two figures that changed places are another number, and no slip.
      if place + 1 < typed.count, typed[place].isLetter || typed[place + 1].isLetter {
        var swapped = typed
        swapped.swapAt(place, place + 1)
        attempt(swapped)
      }
    }
    return found.sorted()
  }

  /// Longer than any word, and not worth the trying.
  private static let longest = 24
}
