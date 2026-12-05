import Foundation
import UniformTypeIdentifiers

/// What a file in a watched folder is asking for, read from its name.
///
/// The app and `forge watch` decide it here, so a name means the same thing in
/// both.
enum Arrival: Equatable {
  case leave
  case run(RulePreset)
  case ask(AskRequest)
  /// A word typed with a slip in it: asked about, or put right, before
  /// anything is done.
  case meant(NameReport)
  /// Words were typed and none of them is anything Forge can do to this
  /// file: nothing is done, and it is said why.
  case notUnderstood(NameReport)

  /// The preset made up for a file whose name, or folder, says what it wants.
  static let fromItsName = "From its name"

  /// - Parameter renamed: whether the file was there under another name. One that
  ///   comes with a tool in its name is only called that.
  /// - Parameter said: what its name says word by word, where it has just been
  ///   renamed: what was typed is all read, not only what stands at the end.
  /// - Parameter namesAsk: where not everything is converted, whether a
  ///   file's name asks. Off, only being put into a named subfolder does.
  /// - Parameter namedSubfoldersAsk: in a watched folder where only renames
  ///   count, whether being put into a subfolder whose name says what it
  ///   wants is asking enough. Nil where nothing is watched: a folder dropped
  ///   on Forge is converted once, to the bottom, and `_always` and `_once`
  ///   on the folders inside it are not heard.
  /// - Parameter folders: the folders it is in, from the one dropped or watched
  ///   down. What their names say is added under what the file's own name says.
  static func of(_ url: URL, folderPreset: RulePreset?, presets: [RulePreset], onlyWhenRenamed: Bool, renamed: Bool = true, said: NameReport? = nil, namesAsk: Bool = true, namedSubfoldersAsk: Bool? = nil, in folders: PathWords = PathWords()) -> Arrival {
    // One subfolder says for itself what the folder's menu says for all:
    // `_always` asks of whatever lands in it, `_once` of nothing that does.
    let lasting = namedSubfoldersAsk == nil ? nil : folders.lasting(presets: presets)
    let asks = lasting.map { $0 == .always } ?? namedSubfoldersAsk ?? true
    let placed = asks && folders.asksBelow(of: url, presets: presets)
    let waits = onlyWhenRenamed || lasting == .once
    // Names not asking, nothing in one is heard: not its words, not a
    // question, not a slip to be answered. Only where it was put counts.
    // In a folder that says `_once` they ask: that is what it says.
    if waits, !namesAsk, lasting != .once, !placed { return .leave }
    if let said {
      // Before anything else, and whatever the folder would have done with
      // it: somebody wrote to Forge, and is answered.
      if !said.close.isEmpty { return .meant(said) }
      if said.saysNothing { return .notUnderstood(said) }
    }
    var inherited = folders.read(for: UTType(filenameExtension: url.pathExtension), presets: presets)
    let found = plain(url, folderPreset: folders.preset(for: url, in: presets) ?? folderPreset, presets: presets,
                      onlyWhenRenamed: waits, renamed: renamed, inherits: !inherited.isEmpty, placed: placed, said: said?.read)
    let readsTools = renamed && !NameTokens.read(url.lastPathComponent).tools.isEmpty
    // Under the name as it is read from its end, which says the same or less.
    if let said { inherited = .resolving([inherited, said.read]) }
    switch found {
    case .leave, .meant, .notUnderstood: return found
    case .run(var preset):
      preset.readsTools = preset.readsTools || readsTools
      preset.inherited = inherited
      preset.said = said
      return .run(preset)
    case .ask(var request):
      request.preset.readsTools = request.preset.readsTools || readsTools
      request.preset.inherited = inherited
      request.preset.said = said
      return .ask(request)
    }
  }

  /// Whether a folder that turns up in a watched folder is converted whole, as
  /// if it had been dropped on Forge: its name says something, and where only
  /// renames count, it was renamed.
  static func takesWhole(_ url: URL, presets: [RulePreset], onlyWhenRenamed: Bool, renamed: Bool, namesAsk: Bool = true) -> Bool {
    guard FolderPlan.isFolder(url), says(folderNamed: url.lastPathComponent, presets: presets) else { return false }
    guard onlyWhenRenamed else { return true }
    // Given its words where names do not ask, it is a named subfolder from
    // then on, and what is in it already stays as it is: unless it says
    // `_once`, which is the asking to be converted the once.
    let once = PathWords(folders: ["", url.lastPathComponent]).lasting(presets: presets) == .once
    return renamed && (namesAsk || once)
  }

  /// `delivery_800px_privacy`, `clients_web`: words at the end of its name.
  static func says(folderNamed name: String, presets: [RulePreset]) -> Bool {
    !name.hasPrefix(".") && PathWords.plain(name, presets: presets) != name
  }

  /// What the watcher asks of a folder as it turns up: whether to wait for it
  /// whole rather than look inside it. One it passes over is learnt by its
  /// name, so that giving it words later counts as renaming it.
  /// ponytail: the presets are the ones there when watching began; a preset
  /// added since is known to the folder once watching restarts.
  static func wholeFolders(presets: [RulePreset], memory: RenameMemory?) -> @Sendable (URL) -> Bool {
    { url in
      let whole = says(folderNamed: url.lastPathComponent, presets: presets)
      if !whole { memory?.know(url) }
      return whole
    }
  }

  /// - Parameter placed: put into a subfolder whose name asks something of
  ///   a file of this kind.
  private static func plain(_ url: URL, folderPreset: RulePreset?, presets: [RulePreset], onlyWhenRenamed: Bool, renamed: Bool, inherits: Bool, placed: Bool, said: NameTokens.Read? = nil) -> Arrival {
    // A preset's own word first: the user made it up, so it beats Forge's.
    if let called = presets.first(where: { $0.isEnabled && $0.isTriggered(by: url) }) {
      guard called.accepts(url) else { return .leave }
      let questions = called.parameters.filter { $0.source == .prompt }
      return questions.isEmpty ? .run(called) : .ask(AskRequest(preset: called, questions: questions.map { .parameter($0) }))
    }

    var name = said ?? NameTokens.read(url.lastPathComponent)
    if !renamed { name.tools = [] }
    // The word in the name asks, wherever the name is. The bare word used to
    // be read only where Only when renamed was on, on the grounds that
    // `how_to_ask.pdf` is a title: but the same file in the next folder did
    // ask, and nobody could say why one did and the other did not. A question
    // costs a press of Esc; a rule nobody can guess costs more.
    if let word = name.ask {
      return .ask(AskRequest(word: word, over: folderPreset?.accepts(url) == true ? folderPreset : nil))
    }
    // Where only renames count, a file that only arrives asks nothing: a
    // screenshot on the Desktop is a screenshot. Put into `Trip_800px` it is
    // where somebody made a place for it, and the folder's name is the asking.
    if onlyWhenRenamed, name.isEmpty, !placed { return .leave }
    if let folderPreset, folderPreset.accepts(url) { return .run(folderPreset) }
    // A name that says what it wants needs no preset to say it again, and
    // neither does a folder's.
    return name.isEmpty && !inherits ? .leave : .run(RulePreset(name: fromItsName, description: "", category: .custom))
  }
}

/// A chain with something left to choose.
struct AskRequest: Equatable {
  enum Question: Hashable {
    case format, size, width, quality, privacy
    /// Something done to it, and several made into one.
    case tool, join
    /// Make it lighter, or one of the user's own presets.
    case forYou
    /// By hand, in a window.
    case cut
    /// What is spoken in it.
    case language
    /// One the preset asks, under its own key.
    case parameter(PresetParameter)

    /// Wanted now and then: kept under More, so that the rest is close at hand.
    var isSecondary: Bool { [.tool, .cut, .size, .privacy].contains(self) }

    /// What is being chosen, whoever asks.
    var kind: PresetParameter.Kind? {
      switch self {
      case .size: return .maxFileSize
      case .width: return .width
      case .quality: return .quality
      case .parameter(let parameter): return parameter.kind
      case .format, .privacy, .tool, .join, .cut, .language, .forYou: return nil
      }
    }

    var title: String {
      switch self {
      case .format: return "Comes out as"
      case .tool, .cut: return "Do this to it"
      case .join: return "All of them together"
      case .forYou: return "For you"
      case .language: return "Transcript"
      case .privacy: return "Remove location and camera details"
      case .parameter(let parameter) where !parameter.label.isEmpty: return parameter.label
      case .size, .width, .quality, .parameter:
        switch kind {
        case .maxFileSize: return "Stay under"
        case .width: return "How wide"
        default: return "How good"
        }
      }
    }
  }

  enum Answer: Hashable {
    case format(UTType)
    case bytes(Int)
    case number(Double)
    case flag(Bool)
    case tool(Tool)
    case join(Joiner.Kind)
    case cut
    case language(String)
    case preset(RulePreset)
  }

  var preset: RulePreset
  var questions: [Question]

  init(preset: RulePreset, questions: [Question]) {
    self.preset = preset
    self.questions = questions
  }

  /// A built-in word. One that asks about a single thing asks it over what the
  /// folder does anyway; `_ask` on its own starts from nothing.
  init(word: NameTokens.Ask, over folderPreset: RulePreset?) {
    var base = RulePreset(name: "Asked", description: "", category: .custom)
    if word != .everything, word != .format, let folderPreset {
      base = folderPreset.settled
      base.id = UUID()
      base.name = "Asked"
    }
    base.nameTrigger = word.rawValue
    preset = base
    switch word {
    case .everything: questions = [.forYou, .join, .format, .language, .tool, .cut, .size, .privacy]
    case .format: questions = [.format]
    case .size: questions = [.size]
    case .width: questions = [.width]
    case .quality: questions = [.quality]
    }
  }

  /// The chain with the answers in it, ready to run.
  func answered(with answers: [Question: Answer]) -> RulePreset {
    var run = preset
    var spent: [String: Double] = [:]
    for question in questions {
      switch (question, answers[question]) {
      case (.format, .format(let type)):
        run.actions.removeAll(where: \.isFormat)
        run.actions.insert(.convertFormat(to: type), at: 0)
      case (.language, .language(let tag)):
        run = run.replacing(.recognizeText(languages: [tag]))
      case (.forYou, .preset(let chosen)):
        // Its own identity, so that using it is remembered as using it.
        return chosen.settled
      case (.forYou, .tool(let tool)), (.tool, .tool(let tool)):
        run.actions = run.actions.adding(tool)
      case (.privacy, .flag(true)):
        run = run.replacing(.stripMetadata(policy: .stripAll))
      case (.parameter(let parameter), .number(let value)):
        spent[parameter.key] = value
      case (.parameter(let parameter), .bytes(let bytes)):
        spent[parameter.key] = Double(bytes) / 1_000_000
      case (_, .bytes(let bytes)):
        run = run.replacing(.limitSize(bytes: bytes))
      case (.width, .number(let value)):
        run.actions = run.actions.withoutShares
        run = run.replacing(.resize(width: Int(value), height: nil, fitMode: .proportional))
      case (.quality, .number(let value)):
        run = run.replacing(.quality(level: Int(value)))
      default: break
      }
    }
    return run.parameters.isEmpty ? run : run.answered(with: spent)
  }
}

/// The choices put in the menu. The sizes are the ones upload forms ask for;
/// what cannot help - a size above the file's, a width above the picture's -
/// is left out.
enum AskOptions {
  struct Choice: Identifiable, Equatable {
    let label: String
    let value: AskRequest.Answer
    var isDefault = false
    var id: String { label }
  }

  private static let imageSizes = [50_000, 100_000, 500_000, 1_000_000, 2_000_000]
  private static let filmSizes = [10_000_000, 25_000_000, 50_000_000, 100_000_000]
  private static let widths = [800, 1080, 1920, 2048]
  private static let qualities: [(String, Double)] = [("Small", 60), ("Balanced", 80), ("Best", 92)]

  static func choices(for question: AskRequest.Question, files: [ProcessableFile]) -> [Choice] {
    let kinds = Set(files.compactMap { ConvertKind(fileType: $0.fileType) })
    // Different kinds have nothing in common but what they make together.
    if question == .join { return Joiner.kinds(for: files).map { Choice(label: $0.title, value: .join($0)) } }
    guard kinds.count == 1, let kind = kinds.first else { return [] }
    var made = plain(question, kind: kind, files: files)

    // The default goes first, and says that it is one.
    if case .parameter(let parameter) = question {
      let value = answer(parameter.defaultValue, for: parameter.kind)
      made.removeAll { $0.value == value }
      made.insert(Choice(label: label(parameter.defaultValue, for: parameter.kind), value: value, isDefault: true), at: 0)
    }
    return made
  }

  private static func plain(_ question: AskRequest.Question, kind: ConvertKind, files: [ProcessableFile]) -> [Choice] {
    switch question {
    case .format:
      let own = Set(files.map(\.fileType))
      return kind.leading(of: kind.outputGroups(for: files).flatMap(\.formats))
        .filter { format in format.type.map { !own.contains($0) } ?? false }
        .compactMap { format in format.type.map { Choice(label: format.label, value: .format($0)) } }
    case .privacy:
      return [Choice(label: question.title, value: .flag(true))]
    case .tool:
      return Tool.handy(for: kind)
        .filter { tool in files.allSatisfy { tool.suits($0.fileType) } }
        .map { Choice(label: $0.title, value: .tool($0)) }
    case .language:
      guard kind == .video || kind == .audio else { return [] }
      return spoken.map { tag in Choice(label: Locale.current.localizedString(forLanguageCode: tag) ?? tag, value: .language(tag)) }
    case .cut:
      guard files.count == 1, [.image, .video, .audio].contains(kind) else { return [] }
      return [Choice(label: kind == .image ? "Crop…" : "Cut…", value: .cut)]
    case .join:
      return []
    case .forYou:
      let canBeLighter = files.allSatisfy { Tool.lighter.suits($0.fileType) }
      return canBeLighter ? [Choice(label: Tool.lighter.title, value: .tool(.lighter))] : []
    case .size, .width, .quality, .parameter:
      switch question.kind {
      case .maxFileSize:
        let offered = kind == .image ? imageSizes : kind == .video ? filmSizes : []
        let largest = files.map(\.fileSize).max() ?? 0
        return offered.filter { $0 < largest }.map { Choice(label: label(Double($0) / 1_000_000, for: .maxFileSize), value: .bytes($0)) }
      case .width:
        guard kind.supportsResize else { return [] }
        let widest = files.compactMap { $0.dimensions?.width }.max() ?? .max
        return widths.filter { $0 < widest }.map { Choice(label: "\($0) px", value: .number(Double($0))) }
      case .quality:
        guard kind.supportsQuality else { return [] }
        return qualities.map { Choice(label: $0.0, value: .number($0.1)) }
      case nil: return []
      }
    }
  }

  /// The languages of whoever this Mac belongs to, and English, as the
  /// recogniser knows them.
  static let spoken: [String] = {
    let known = Transcription.supportedLocales.map { $0.replacingOccurrences(of: "_", with: "-") }
    var found: [String] = []
    for wanted in Locale.preferredLanguages + ["en-US"] {
      let code = wanted.split(separator: "-").first.map(String.init) ?? wanted
      guard let tag = known.first(where: { $0 == wanted }) ?? known.first(where: { $0.hasPrefix(code + "-") }),
            !found.contains(where: { $0.hasPrefix(code + "-") }) else { continue }
      found.append(tag)
    }
    return found
  }()

  private static func answer(_ value: Double, for kind: PresetParameter.Kind) -> AskRequest.Answer {
    kind == .maxFileSize ? .bytes(Int(value * 1_000_000)) : .number(value)
  }

  static func label(_ value: Double, for kind: PresetParameter.Kind) -> String {
    switch kind {
    case .maxFileSize: return Int64(value * 1_000_000).formatted(.byteCount(style: .file))
    case .width: return String(format: "%g px", value)
    case .quality: return String(format: "%g %%", value)
    }
  }

  /// Something typed instead of picked. Nil when it is not an answer.
  static func typed(_ text: String, for question: AskRequest.Question) -> AskRequest.Answer? {
    guard let kind = question.kind else { return nil }
    let tidy = text.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
    if kind == .maxFileSize {
      let bytes = SizeInName.bytes(in: tidy) ?? SizeInName.bytes(in: tidy + "mb")
      return bytes.map(AskRequest.Answer.bytes)
    }
    let digits = tidy.trimmingCharacters(in: CharacterSet(charactersIn: "px%q"))
    guard let value = Double(digits), kind.range.contains(value) else { return nil }
    return .number(value)
  }
}
