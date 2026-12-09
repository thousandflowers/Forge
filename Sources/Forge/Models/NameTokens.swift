import Foundation
import os
import UniformTypeIdentifiers

/// The instructions somebody wrote into a file's own name.
///
/// `holiday_10MB.jpg` says come out under ten megabytes. `contract_privacy.pdf`
/// says take the author details out. `holiday_10MB_privacy.jpg` says both, and
/// that is the reason this exists: reading only the last piece of the name
/// meant the second instruction hid the first.
///
/// Tokens are read from the end and stop at the first piece that is not one.
/// `10MB_notes.jpg` is a file about ten megabytes, not a file to be squeezed
/// into ten - the size has to be the instruction, and an instruction comes at
/// the end.
enum NameTokens {

  /// The words that open a menu instead of deciding: `goose_asksize.jpg`.
  enum Ask: String, CaseIterable, Sendable {
    case everything = "ask"
    case size = "asksize"
    case width = "askwidth"
    case quality = "askquality"
    case format = "askformat"
  }

  /// The word that asks which words there are: `photo_help.jpg`.
  static let help = "help"

  /// Whether a name just typed asks for the words: `_help` is the last
  /// thing on it, was not there before, and was typed onto the name the
  /// file had. A download given its name, or a file called something else
  /// altogether, asks nothing: what it was called is not to be put back.
  static func asksHelp(_ name: String, before: String) -> Bool {
    func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }
    func last(_ name: String) -> String? {
      let pieces = stem(name).split(separator: WordMark.current)
      return pieces.count > 1 ? pieces.last?.lowercased() : nil
    }
    guard last(name) == help, last(before) != help else { return false }
    return (name as NSString).pathExtension.lowercased() == (before as NSString).pathExtension.lowercased()
      && stem(name).hasPrefix(stem(before) + String(WordMark.current))
  }

  struct Read: Hashable, Sendable {
    /// A ceiling on the finished file, in bytes.
    var ceiling: Int?
    /// How much metadata to leave behind.
    var privacy: PrivacyPolicy?
    /// `_1920px` — how wide it should come out.
    var width: Int?
    /// `_q80` — the quality to write at.
    var quality: Int?
    /// `_asksize` — put the question to whoever renamed it.
    var ask: Ask?
    /// `_mute`, `_speed2x` — in the order they are written.
    var tools: [Tool] = []

    var isEmpty: Bool { ceiling == nil && privacy == nil && width == nil && quality == nil && ask == nil && tools.isEmpty }

    /// The kinds of file a word of this sort is for: a width over a
    /// recording is a word, and not one for a recording. Nil where it is
    /// for any file.
    var takes: ((ConvertKind) -> Bool)? {
      width != nil ? \.supportsResize : quality != nil ? \.supportsQuality : privacy != nil ? \.supportsPrivacy : nil
    }

    /// The one place where two words for the same thing are settled: the
    /// nearer one wins. Layers run from the farthest to the nearest - the
    /// dropped folder, the folders inside it, then the file's own name read
    /// left to right - so `trip_q80/photo_q60.jpg` and `photo_q80_q60.jpg` are
    /// both written at sixty.
    static func resolving(_ layers: [Read]) -> Read {
      layers.reduce(into: Read()) { result, nearer in
        result.ceiling = nearer.ceiling ?? result.ceiling
        result.privacy = nearer.privacy ?? result.privacy
        result.width = nearer.width ?? result.width
        result.quality = nearer.quality ?? result.quality
        result.ask = nearer.ask ?? result.ask
        // A turn one way is instead of a turn another way, and not instead of
        // a mirror: the slot says which tool a nearer one replaces.
        for tool in nearer.tools {
          result.tools.removeAll { $0.slot == tool.slot }
          result.tools.append(tool)
        }
      }
    }

    /// The words as they would be written: `_10MB`, `_800px`, `_mute`.
    var words: [String] {
      var said: [String] = []
      if let ceiling { said.append(SizeInName.word(for: ceiling)) }
      if let width { said.append("\(width)px") }
      if let quality { said.append("q\(quality)") }
      if privacy != nil { said.append("privacy") }
      said += tools.map(\.word)
      if let ask { said.append(ask.rawValue) }
      return said.map(WordMark.word)
    }
  }

  /// The name once its tools have been used. Run a second time a size is the
  /// same size, but a rotation is another rotation.
  static func spent(_ fileName: String) -> String {
    let stem = (fileName as NSString).deletingPathExtension
    let (said, instructions) = parse(fileName)
    guard !said.tools.isEmpty else { return stem }
    let type = UTType(filenameExtension: (fileName as NSString).pathExtension)
    var pieces = stem.split(separator: WordMark.current).map(String.init)
    let last = pieces.count - instructions
    pieces = Array(pieces[..<last]) + pieces[last...].filter { tool($0, for: type) == nil }
    return pieces.joined(separator: String(WordMark.current))
  }

  /// The tools a name asked for, said after a copy's name with a sign that is
  /// not the word mark: `photo_rotate.jpg` makes `photo-rotate.jpg`. The copy
  /// says what was done, and is not taken for an order the next time.
  static func done(_ fileName: String) -> String {
    let (said, instructions) = parse(fileName)
    guard !said.tools.isEmpty else { return "" }
    let type = UTType(filenameExtension: (fileName as NSString).pathExtension)
    let sign = WordMark.current == "-" ? "_" : "-"
    let pieces = (fileName as NSString).deletingPathExtension.split(separator: WordMark.current).map(String.init)
    // A word that asks (`askpassword`) said what it wanted, not what was done.
    let asks = Ask.everything.rawValue
    return pieces.suffix(instructions)
      .filter { tool($0, for: type) != nil && !$0.lowercased().hasPrefix(asks) }
      .map { sign + $0 }.joined()
  }

  /// The name once it has asked, and been answered.
  static func answered(_ stem: String, ext: String) -> String {
    let (said, instructions) = parse("\(stem).\(ext)")
    guard said.ask != nil else { return stem }
    let pieces = stem.split(separator: WordMark.current).map(String.init), last = pieces.count - instructions
    return (Array(pieces[..<last]) + pieces[last...].filter { Ask(rawValue: $0.lowercased()) == nil }).joined(separator: String(WordMark.current))
  }

  /// Every width asked for, in the order it is written. Only those at the end:
  /// anywhere else a number of pixels is part of the name.
  static func widths(_ fileName: String) -> [Int] {
    let pieces = (fileName as NSString).deletingPathExtension.split(separator: WordMark.current).map(String.init)
    let instructions = parse(fileName).pieces
    guard instructions > 0 else { return [] }
    var seen: [Int] = []
    for width in pieces.suffix(instructions).compactMap(width) where !seen.contains(width) { seen.append(width) }
    return seen
  }

  /// Where one name asks for several, each is called by its own.
  static func withoutWidths(_ stem: String) -> String {
    guard widths(stem + ".x").count > 1 else { return stem }
    let pieces = stem.split(separator: WordMark.current).map(String.init)
    return pieces.enumerated().filter { $0.offset == 0 || width(of: $0.element) == nil }.map(\.element).joined(separator: String(WordMark.current))
  }

  private static func width(of piece: String) -> Int? {
    let token = piece.lowercased()
    guard token.hasSuffix("px"), let width = Int(token.dropLast(2)), width > 0 else { return nil }
    return width
  }

  /// A word that means nothing for that kind of file is part of its name.
  private static func tool(_ piece: String, for type: UTType?) -> Tool? {
    guard let tool = Tool(word: piece), let type, tool.suits(type) else { return nil }
    return tool
  }

  /// What the name asks for.
  static func read(_ fileName: String) -> Read { parse(fileName).read }

  /// - Returns: and how many pieces, from the end, are instructions.
  private static func parse(_ fileName: String) -> (read: Read, pieces: Int) {
    parse(stem: (fileName as NSString).deletingPathExtension, type: UTType(filenameExtension: (fileName as NSString).pathExtension))
  }

  /// What a folder's name asks of a file of that type inside it.
  ///
  /// Read like a file's name, from the end, with two differences. A folder
  /// holds files of every kind, so a word that is for another kind - `_mute`
  /// over a photo - is still a word, and only passed over for that file.
  /// And a preset's own word is a word too: `clients_web_privacy` is read to
  /// its start.
  static func read(folder name: String, for type: UTType?, skipping presetWords: Set<String> = []) -> Read {
    parse(stem: name, type: type, folder: presetWords).read
  }

  /// - Parameter folder: the preset words, where the name is a folder's; nil for a file's.
  private static func parse(stem: String, type: UTType?, folder presetWords: Set<String>? = nil) -> (read: Read, pieces: Int) {
    let pieces = stem.split(separator: WordMark.current).map(String.init)
    // No underscore means no instruction: the whole name is the name.
    guard pieces.count > 1 else { return (Read(), 0) }

    var layers: [Read] = []
    // Never the first piece: a name made only of instructions is a name, and
    // `10MB.jpg` is a file about ten megabytes.
    for piece in pieces.reversed().dropLast() {
      if let said = word(piece, for: type) {
        layers.insert(said, at: 0)
      } else if let presetWords, presetWords.contains(piece.lowercased()) || Tool(word: piece) != nil || PathWords.Lasting(word: piece) != nil {
        // A word, for another kind of file, naming a preset, or about the folder.
        layers.insert(Read(), at: 0)
      } else {
        // Anything else ends the run. Without this, a date or a word in the
        // middle of a name would be stepped over and whatever came before it
        // read as an instruction.
        break
      }
    }
    return (Read.resolving(layers), layers.count)
  }

  /// What one piece of a name says, or nil when it is not an instruction.
  static func word(_ piece: String, for type: UTType?) -> Read? {
    let token = piece.lowercased()
    var read = Read()
    if token == "privacy" || token == "nometa" {
      // Typed by hand, about this one file: the most thorough level, since
      // "privacy" is not a request for half of it.
      read.privacy = .stripAll
    } else if let ask = Ask(rawValue: token) {
      read.ask = ask
    } else if let bytes = SizeInName.bytes(in: token) {
      read.ceiling = bytes
    } else if let width = width(of: token) {
      read.width = width
    } else if token.hasPrefix("q"), token.count >= 3, let quality = Int(token.dropFirst()), (10...100).contains(quality) {
      // Two digits at least: `report_q3.pdf` is a quarter, not a request
      // to write it at quality three.
      read.quality = quality
    } else if let tool = tool(piece, for: type) {
      read.tools = [tool]
    } else {
      return nil
    }
    return read
  }

  /// What a word says before there is a file to ask: `--do` is given one on
  /// its own. A name's own reading, with a tool taken whatever it is for.
  static func word(_ piece: String) -> Read? {
    word(piece, for: nil) ?? Tool(word: piece).map { Read(tools: [$0]) }
  }

  /// The chain with the name's instructions in it.
  ///
  /// They beat what the preset says, because they were typed onto that one file
  /// for this one conversion.
  /// - Parameter tools: whether the tools in it are orders too.
  static func applying(to operations: [Operation], from fileName: String, tools: Bool = true, width takesWidth: Bool = true) -> [Operation] {
    var read = read(fileName)
    if !tools { read.tools = [] }
    if !takesWidth { read.width = nil }
    return applying(read, to: operations, of: UTType(filenameExtension: (fileName as NSString).pathExtension))
  }

  /// The chain with those instructions in it, each in place of the step of its kind.
  static func applying(_ read: Read, to operations: [Operation], of type: UTType?) -> [Operation] {
    guard !read.isEmpty else { return operations }

    var result = operations
    if let ceiling = read.ceiling {
      result.removeAll { if case .limitSize = $0 { return true } else { return false } }
      result.append(.limitSize(bytes: ceiling))
    }
    if let privacy = read.privacy {
      result.removeAll { if case .stripMetadata = $0 { return true } else { return false } }
      result.append(.stripMetadata(policy: privacy))
    }
    if let width = read.width {
      result = result.unsized
      result.append(.resize(width: width, height: nil, fitMode: .proportional))
    }
    if let quality = read.quality {
      result.removeAll { if case .quality = $0 { return true } else { return false } }
      result.append(.quality(level: quality))
    }
    for tool in read.tools { result = result.adding(tool) }
    return read.tools.isEmpty ? result : result.settlingFormat(overriding: true, of: type)
  }
}

extension RulePreset {
  /// Everything it would do to that file, with what the file's name says where
  /// the name is listened to.
  func tools(for file: ProcessableFile) -> [Tool] {
    (actions + named(file)).everyTool
  }

  /// What it does to that file, in a few words: what its name says, or else what
  /// the preset does, or else what it becomes.
  func words(for file: ProcessableFile) -> String {
    func steps(_ chain: [Operation]) -> [String] { PresetChip.said(chain.flatMap(\.leaves).filter { !$0.isFormat }) }
    let named = steps(named(file))
    let all = named.isEmpty ? steps(actions) : named
    guard all.isEmpty else {
      return all.prefix(Self.mostWords).joined(separator: ", ") + (all.count > Self.mostWords ? "…" : "")
    }
    let formats = actions.flatMap(\.leaves).compactMap { if case .convertFormat(let to) = $0 { return OutputFormat(type: to).label } else { return nil } }
    return formats.isEmpty ? name : formats.joined(separator: ", ")
  }

  private static let mostWords = 2

  /// One of its chains with what the folders the file is in and the file's
  /// own name say put in, the name over the folders.
  /// - Parameter widths: how many widths the name asks for. More than one is
  ///   a chain for each, with the width already in it.
  func withWords(_ chain: [Operation], for file: ProcessableFile, widths: Int = 1) -> [Operation] {
    var folders = inherited
    if widths > 1 { folders.width = nil }
    let read = NameTokens.applying(folders, to: chain, of: file.fileType)
    return NameTokens.applying(to: read, from: file.fileName, tools: readsTools, width: widths < 2).settlingFormat(of: file.fileType)
  }

  /// What was done to that file, for History and for running it again: where
  /// it runs as one chain and words changed it, the chain as the words left
  /// it. Otherwise the preset's own chain, `if`s and copies and all.
  func done(to file: ProcessableFile) -> [Operation] {
    let resolution = actions.resolved(for: file)
    guard resolution.merge == nil, resolution.chains.count == 1, let only = resolution.chains.first, only.branch == nil,
          NameTokens.widths(file.fileName).count < 2 else { return actions }
    let done = withWords(only.actions, for: file)
    return done == only.actions.settlingFormat(of: file.fileType) ? actions : done
  }

  /// What the folders it is in and its own name add, the name over the folders.
  private func named(_ file: ProcessableFile) -> [Operation] {
    NameTokens.applying(to: NameTokens.applying(inherited, to: [], of: file.fileType), from: file.fileName, tools: readsTools)
  }
}

/// The sign that joins a word to a name: `photo_800px`, or `photo@800px`
/// where somebody would rather.
enum WordMark {
  static let usual: Character = "_"

  // ponytail: one for the whole process, read wherever a name is read. A
  // parameter through every reader, if two folders ever want two.
  private static let held = OSAllocatedUnfairLock(initialState: usual)

  static var current: Character {
    get { held.withLock { $0 } }
    set { held.withLock { $0 = newValue } }
  }

  /// A word written with the usual sign, as it is typed now: `_scan` is
  /// `@scan` when the sign is @. What does not begin with the sign is left.
  static func typed(_ word: String) -> String {
    guard word.first == usual else { return word }
    return String(current) + word.dropFirst()
  }

  /// One sign, and one a name can hold without being taken for something
  /// else: no letter or number, no space, and nothing a path or an extension
  /// is made with.
  static func from(_ text: String) -> Character? {
    refusal(of: text) == nil ? text.first : nil
  }

  /// Why a sign cannot start a word, said by the rule that refuses it: nil
  /// where it can.
  static func whyNot(_ text: String) -> String? {
    switch refusal(of: text) {
    case nil: return nil
    case .notOne: return "One sign starts a word."
    case .letterOrNumber: return "Letters and numbers can’t start a word."
    case .space: return "A space can’t start a word."
    case .inPaths: return "“\(text)” is part of names and paths."
    case .notTyped: return "That key doesn’t type a sign."
    }
  }

  private enum Refusal { case notOne, letterOrNumber, space, inPaths, notTyped }

  /// The one rule: what `from` takes, and what `whyNot` says of the rest.
  private static func refusal(of text: String) -> Refusal? {
    guard text.count == 1, let sign = text.first else { return .notOne }
    if sign.isLetter || sign.isNumber { return .letterOrNumber }
    if sign.isWhitespace { return .space }
    if "./:{}".contains(sign) { return .inPaths }
    if sign.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) { return .notTyped }
    return nil
  }

  /// The sign just typed, where one sign was: a second takes the place of
  /// the first, before or after it.
  static func typed(_ text: String, over old: String) -> String {
    guard text.count > 1 else { return text }
    return (text.first { String($0) != old } ?? text.last).map(String.init) ?? text
  }

  /// `_800px`
  static func word(_ word: String) -> String { String(current) + word }
}
