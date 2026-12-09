import Foundation
import UniformTypeIdentifiers

struct ProcessingHistory: Identifiable, Codable, Sendable, Equatable {
  var id = UUID()
  var fileURL: URL
  var ruleId: UUID?
  var timestamp = Date()
  var status: ProcessingStatus
  var errorMessage: String?
  var duration: TimeInterval
  var outputURL: URL?
  /// The rest of what this conversion wrote. A preset asking for two formats
  /// writes two files, and history used to keep the first and forget the
  /// other - both were on disk and only one was accounted for.
  ///
  /// Optional so that a history written before this existed still decodes.
  var additionalOutputs: [URL]?
  /// Where the output was asked to go, so a row can be run again. Nil for a
  /// conversion in place, which has no folder to send anything to.
  var destinationFolder: URL?
  /// What was actually run, in order.
  ///
  /// The preset's id alone was not enough to run anything again: a preset can
  /// be edited or deleted, and then the row in history describes a conversion
  /// nothing can reproduce. The chain is what happened, so the chain is what is
  /// kept. Optional, so history written before this still decodes.
  var actions: [Operation]?
  /// What the preset was called at the time, for naming a preset made from it.
  var presetName: String?

  /// The copy of the original taken before it was replaced, which is what
  /// Undo puts back. Optional, so history written before this still decodes.
  var backupURL: URL?
  /// What was made is about the file, and not the file in another form: the
  /// tables in it, a picture of it. Optional, so history written before this
  /// still decodes.
  var isSomethingElse: Bool?
  /// When this was undone, if it was.
  var undoneAt: Date?
  /// The folder this file was converted as part of, so the whole folder can be
  /// run again. Optional, so history written before this still decodes.
  var folder: FolderRun?
  /// What the file's name said, word by word, and what became of each.
  /// Optional, so history written before this still decodes.
  var words: [WordNote]?
  /// Who started it. Nil where it was recorded before this was, and where no
  /// one History shows did: the command line, Shortcuts. Read leniently, so a
  /// later Forge's answer does not cost the whole History.
  @Lenient var origin: HistoryOrigin? = nil
  /// What its Undo took away and where it went, for Redo. Nil before Forge
  /// kept it, and once done again.
  @Lenient var undoneTo: Undone? = nil
  /// What was done otherwise than asked, where it still worked: `Kept
  /// 0:05–0:06, the clip ends at 0:06.` Optional, so older history decodes.
  var note: String? = nil

  var isUndone: Bool { undoneAt != nil }

  /// Every file this conversion produced.
  var outputs: [URL] { [outputURL].compactMap { $0 } + (additionalOutputs ?? []) }

  /// Words from something seen or heard: there is no more or less of it.
  static func isSomethingElse(_ output: URL?, than source: UTType) -> Bool {
    guard let output, let made = UTType(filenameExtension: output.pathExtension), let from = ConvertKind(fileType: source), let to = ConvertKind(fileType: made) else {
      return false
    }
    return [.audio, .video, .image].contains(from) && (to == .subtitle || made.conforms(to: .text) && !made.conforms(to: .svg))
  }

  /// How long it took, in words. A conversion that takes 40 milliseconds is
  /// not "0.0s" - that reads like nothing happened.
  var durationText: String? {
    guard duration > 0 else { return nil }
    if duration < 1 { return "\(Int((duration * 1000).rounded())) ms" }
    return String(format: "%.1f s", duration)
  }
}

extension ProcessingHistory {
  /// Whether there is enough here to run it again.
  ///
  /// History written before the chain was recorded says which preset ran but
  /// not what it did, and a row that offers to repeat a conversion it cannot
  /// describe is worse than a row that offers nothing.
  var isRepeatable: Bool { !(actions ?? []).isEmpty }

  /// The chain as a preset, under a name of the caller's choosing.
  ///
  /// A pure mapping: a history entry and a preset are the same thing said
  /// twice - a name and a list of actions Forge already knows how to run - so
  /// this is a rename, not a translation.
  func preset(named name: String, description: String = "") -> RulePreset? {
    guard let actions, !actions.isEmpty else { return nil }
    return RulePreset(
      name: name,
      description: description,
      // The shelf it lands on comes from what was converted, since that is what
      // the preset will be offered for.
      category: UTType(filenameExtension: fileURL.pathExtension)
        .flatMap(ConvertKind.init(fileType:))?
        .presetCategory ?? .custom,
      actions: actions
    )
  }

  /// What a chain does, as a name: what came in, what it became, then the
  /// rest in the order it runs.
  static func describedName(for source: URL, actions: [Operation]) -> String {
    // Through the type, so .jpg and .JPG both read JPEG.
    let from = UTType(filenameExtension: source.pathExtension)
      .map { OutputFormat(type: $0).label } ?? FormatCatalog.name(ofExtension: source.pathExtension)
    let formats = actions.compactMap { if case .convertFormat(let to) = $0 { return OutputFormat(type: to).label } else { return nil } }
    let others = PresetChip.said(actions.filter { !$0.isFormat })

    let into = formats.isEmpty ? "" : "→ " + formats.joined(separator: " + ")
    let head = [from, into].filter { !$0.isEmpty }.joined(separator: " ")
    let name = ([head] + others).filter { !$0.isEmpty }.joined(separator: ", ")
    return name.isEmpty ? "Untitled" : name
  }

  /// What a chain does, without what came in: `JPEG, 800 wide`.
  static func describedChain(_ actions: [Operation]) -> String {
    let formats = actions.compactMap { if case .convertFormat(let to) = $0 { return OutputFormat(type: to).label } else { return nil } }
    let into = formats.isEmpty ? [] : [formats.joined(separator: " + ")]
    return (into + PresetChip.said(actions.filter { !$0.isFormat })).joined(separator: ", ")
  }

  /// The preset to keep: a one-off conversion, graduated.
  var savedPreset: RulePreset? {
    preset(
      named: presetName.map { "\($0) (from history)" } ?? Self.describedName(for: fileURL, actions: actions ?? []),
      description: "Saved from a conversion run on "
        + timestamp.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "en_US"))) + "."
    )
  }

  /// The preset for doing exactly this again, which is not saved anywhere.
  var rerunPreset: RulePreset? {
    preset(named: presetName ?? "Again", description: "")
  }
}

/// A folder dropped to be converted, as it is run again.
struct FolderRun: Codable, Hashable, Sendable {
  /// The folder that was dropped.
  var root: URL
  /// The preset it was dropped on, if it was.
  var presetId: UUID?
}

/// Where a file has got to. The first two are only ever shown on screen; the
/// rest are what gets written to history.
enum ProcessingStatus: String, Codable, Sendable, CaseIterable {
  case pending
  case processing
  case completed
  case failed
  case cancelled
  /// Left as it was because the preset's "Only if" did not hold. Counted
  /// apart from failures: nothing went wrong.
  case skipped

  /// Said in American English: `rawValue.capitalized` made "Cancelled".
  var displayName: String {
    switch self {
    case .pending: return "Pending"
    case .processing: return "Converting"
    case .completed: return "Completed"
    case .failed: return "Failed"
    case .cancelled: return "Canceled"
    case .skipped: return "Skipped"
    }
  }
}
