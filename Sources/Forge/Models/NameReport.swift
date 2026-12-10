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

  /// What became of it, without the word: `only for videos`. Nil where it was done.
  var reason: String? {
    switch verdict {
    case .done: return nil
    case .readAs(let meant): return "read as \(WordMark.word(meant))"
    case .unknown: return "not a word Forge knows"
    case .notForThis(let kinds) where kinds.isEmpty: return "not for this kind of file"
    case .notForThis(let kinds): return "only for \(Self.list(kinds.map(\.plural)))"
    }
  }

  /// `_1080p skipped: only for videos`
  var line: String {
    switch verdict {
    case .done: return WordMark.word(word)
    case .readAs(let meant): return "\(WordMark.word(word)) read as \(WordMark.word(meant))"
    case .unknown: return "\(WordMark.word(word)) skipped: not a word Forge knows"
    case .notForThis(let kinds) where kinds.isEmpty: return "\(WordMark.word(word)) skipped: not for this kind of file"
    case .notForThis(let kinds): return "\(WordMark.word(word)) skipped: only for \(Self.list(kinds.map(\.plural)))"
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

    // Words are what is added to a name. Given another name altogether, a
    // file was named and not told anything: a download sheds the name it
    // came under, a photograph is called after where it was taken. It is
    // read as one that came.
    let old = before.map { Self.pieces($0).map { $0.lowercased() } }
    let kept: Int
    if let old, old.first == pieces[0].lowercased() {
      kept = zip(words, old.dropFirst()).prefix { $0.note.word.lowercased() == $1 }.count
    } else {
      kept = words.count
    }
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

  /// Where the last piece of a name that came as it is is no word: what
  /// was not understood, and what it may have been meant to be. A name is
  /// read from its end and stops there, so nothing else in it was read
  /// either. Nil where it is a word, a word for other files, or a number:
  /// a date or a count.
  static func unread(_ fileName: String, presets: [RulePreset] = []) -> String? {
    let pieces = pieces(fileName)
    guard pieces.count > 1, let last = pieces.last, last.contains(where: \.isLetter),
          last.lowercased() != NameTokens.help else { return nil }
    let ext = (fileName as NSString).pathExtension
    // Read as if that last word had just been typed onto the name before it.
    let before = pieces.dropLast().joined(separator: String(WordMark.current)) + (ext.isEmpty ? "" : ".\(ext)")
    let report = NameReport(fileName, before: before, presets: presets)
    guard report.notes.last?.verdict == .unknown else { return nil }
    return report.question?.line ?? "\(WordMark.word(last)) is not a word Forge knows."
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
    let offered = meant.prefix(Self.mostOffered).map(WordMark.word).joined(separator: " or ")
    return (word, Array(meant.prefix(Self.mostOffered)), "\(WordMark.word(word)) is not a word Forge knows. Did you mean \(offered)?")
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

  /// The name with that word, where it stands last, written as it was
  /// meant. Nothing else of the name is touched.
  func name(putting meant: String, for word: String) -> String {
    let ext = (fileName as NSString).pathExtension
    let stem = fileName.index(fileName.endIndex, offsetBy: ext.isEmpty ? 0 : -(ext.count + 1))
    var end = stem
    while let found = fileName.range(of: WordMark.word(word), options: [.backwards, .caseInsensitive], range: fileName.startIndex..<end) {
      // The whole of a piece, and not the beginning of a longer one.
      if found.upperBound == stem || fileName[found.upperBound] == WordMark.current {
        return fileName.replacingCharacters(in: found, with: WordMark.word(meant))
      }
      end = fileName.index(before: found.upperBound)
    }
    return fileName
  }

  private static func pieces(_ fileName: String) -> [String] {
    (fileName as NSString).deletingPathExtension.split(separator: WordMark.current).map(String.init)
  }

  /// What one piece is, and what it adds where it is done.
  private static func note(_ piece: String, in fileName: String, type: UTType?, presets: [RulePreset]) -> (note: WordNote, read: NameTokens.Read) {
    func note(_ verdict: WordNote.Verdict, _ read: NameTokens.Read = .init()) -> (WordNote, NameTokens.Read) {
      (WordNote(word: piece, verdict: verdict), read)
    }
    func only(_ takes: (ConvertKind) -> Bool) -> WordNote.Verdict? {
      // Asked only for a word that is one: every slip of a word nobody knows
      // comes through here, and finding the kind was most of reading a name.
      guard let kind = type.flatMap(ConvertKind.init(fileType:)), !takes(kind) else { return nil }
      return .notForThis(ConvertKind.allCases.filter(takes))
    }
    if let read = NameTokens.word(piece, for: type) {
      let other = read.takes.flatMap(only)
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
  static func slips(of word: String, isWord: (String) -> Bool) -> [String] {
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
