import Foundation

/// One word a name can hold, and what it does.
struct WordEntry: Identifiable, Hashable, Sendable {
  /// Without the sign that joins it to a name: `800px`.
  let word: String
  let does: String
  /// The kinds of file it is for. None: any file.
  let kinds: Set<ConvertKind>

  var id: String { word }
  /// As it is typed, with the sign that is chosen.
  var written: String { WordMark.word(word) }
  /// Its number is an example: `_800px` as it stands is seldom the width
  /// that is wanted.
  var hasNumber: Bool { word.contains(where: \.isNumber) }

  func suits(_ kind: ConvertKind?) -> Bool { kind.map { kinds.isEmpty || kinds.contains($0) } ?? true }
}

/// Every word there is, for `_help`, the menu bar and the README to show.
///
/// Nothing here decides what a word means: the tools come from the table the
/// parser reads them with, and which files a width or a quality is for is
/// asked of the parser too. A test holds every entry to being read.
enum Vocabulary {
  /// The words that are not tools, each as an example of itself.
  private static let plain: [(word: String, does: String)] = [
    ("800px", "That many pixels wide"),
    ("2MB", "Under that size"),
    ("q80", "At that quality, from 10 to 100"),
    ("privacy", "Without the place, the date, the camera and the author"),
    (NameTokens.Ask.everything.rawValue, "A menu beside the pointer asks what you want"),
    (NameTokens.help, "This list, for the file in hand"),
  ]

  static let general: [WordEntry] = plain.map { word, does in
    let takes = NameTokens.word(word, for: nil)?.takes
    return WordEntry(word: word, does: does, kinds: takes.map { Set(ConvertKind.allCases.filter($0)) } ?? [])
  }

  static let tools: [WordEntry] = Tool.Kind.allCases.flatMap { kind in
    kind.shown.map { WordEntry(word: $0.word, does: $0.title, kinds: kind.kinds) }
  }

  /// The words somebody gave their own presets.
  static func presets(_ presets: [RulePreset]) -> [WordEntry] {
    presets.filter(\.isEnabled).compactMap { preset in
      preset.triggerWord.map { WordEntry(word: $0, does: preset.name, kinds: Set(ConvertKind.allCases.filter { preset.suits([$0]) })) }
    }
  }

  static func all(presets: [RulePreset] = []) -> [WordEntry] {
    var seen: Set<String> = []
    return (general + self.presets(presets) + tools).filter { seen.insert($0.word).inserted }
  }

  /// The words for one kind of file, or all of them.
  static func words(for kind: ConvertKind?, presets: [RulePreset] = []) -> [WordEntry] {
    all(presets: presets).filter { $0.suits(kind) }
  }

  /// What an answer in the `_ask` menu is called, where it has a word: next
  /// time it can be typed.
  static func word(for answer: AskRequest.Answer, to question: AskRequest.Question) -> String? {
    switch (answer, question) {
    case (.bytes(let bytes), .size): return SizeInName.word(for: bytes)
    case (.number(let value), .width): return "\(Int(value))px"
    case (.number(let value), .quality): return "q\(Int(value))"
    case (.tool(let tool), _): return tool.readable?.word
    case (.preset(let preset), _): return preset.triggerWord
    default: return nil
    }
  }
}

extension Tool.Kind {
  /// The words it is shown by: one, or each of the few it has.
  var shown: [Tool] {
    switch self {
    case .turn: return Tool.Turn.allCases.map(Tool.turn)
    case .density: return Tool.densities.map(Tool.density)
    case .digest: return Tool.Digest.allCases.map(Tool.digest)
    case .tidy: return Tool.Tidying.allCases.map(Tool.tidy)
    default: return [blank]
    }
  }
}
