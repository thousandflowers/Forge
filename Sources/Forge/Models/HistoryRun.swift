import Foundation
import UniformTypeIdentifiers

/// Files converted together, or one by itself: a moment in History.
///
/// History records no batch. What goes together is found from what it does
/// record: one dropped folder, or files from the same folder, sent to the same
/// place by the same someone, each begun as the one before it ended.
struct HistoryRun: Identifiable {
  /// The newest first, never empty.
  let entries: [ProcessingHistory]

  /// The first file's: a run that goes on keeps its name, and stays open.
  var id: UUID { entries[entries.count - 1].id }
  var isTogether: Bool { entries.count > 1 }
  var newest: ProcessingHistory { entries[0] }

  /// Longer than this between one ending and the next beginning, and the next
  /// was converted by itself.
  static let pause: TimeInterval = 3

  /// The runs in these, the newest first.
  static func runs(of history: [ProcessingHistory]) -> [HistoryRun] {
    let oldestFirst = history.sorted { $0.timestamp < $1.timestamp }
    let groups = oldestFirst.reduce(into: [[ProcessingHistory]]()) { groups, entry in
      if let last = groups.last?.last, belongs(entry, after: last) {
        groups[groups.count - 1].append(entry)
      } else {
        groups.append([entry])
      }
    }
    return groups.reversed().map { HistoryRun(entries: $0.reversed()) }
  }

  /// Whether `next` was converted with `previous`: begun before it, or as it ended.
  /// Files go together by the same chain, which Run again repeats on all of
  /// them; a dropped folder is run again as a folder, each file as its name says.
  static func belongs(_ next: ProcessingHistory, after previous: ProcessingHistory) -> Bool {
    let began = next.timestamp.addingTimeInterval(-next.duration)
    guard began.timeIntervalSince(previous.timestamp) <= pause, next.origin == previous.origin else { return false }
    if let folder = next.folder { return folder == previous.folder }
    return previous.folder == nil
      && next.actions == previous.actions
      && next.fileURL.deletingLastPathComponent().path == previous.fileURL.deletingLastPathComponent().path
      && next.destinationFolder?.path == previous.destinationFolder?.path
  }

  /// The run a file is in.
  static func run(holding id: UUID, in runs: [HistoryRun]) -> HistoryRun? {
    runs.first { $0.entries.contains { $0.id == id } }
  }

  /// A folder is run again from its folders' names, steps or none; files
  /// need the steps.
  var canRunAgain: Bool { newest.folder != nil || newest.isRepeatable }

  /// Every file that was converted has been put back.
  var isUndone: Bool {
    let done = entries.filter { $0.status == .completed }
    return !done.isEmpty && done.allSatisfy(\.isUndone)
  }

  // MARK: - The files under an open sentence

  /// What it is called now: what was made, or the original where nothing
  /// made is left.
  static func name(of entry: ProcessingHistory) -> String {
    (entry.status == .completed && !entry.isUndone ? entry.outputURL : nil)?.lastPathComponent ?? entry.fileURL.lastPathComponent
  }

  /// Something asked was not done: a word of its name, or the file itself.
  /// Left alone on purpose, or stopped by whoever started it, is not one.
  static func hasProblem(_ entry: ProcessingHistory) -> Bool { !problems(of: entry, naming: false).isEmpty }

  /// `851 kB → 21 kB`, or what it weighs now where there is no before.
  static func weight(before: Int64?, after: Int64?) -> String? {
    guard let after else { return nil }
    return before.map { "\($0.sizeText) → \(after.sizeText)" } ?? after.sizeText
  }

  private static func problems(of entry: ProcessingHistory, naming: Bool) -> [String] {
    switch entry.status {
    case .failed:
      return [naming ? sentence("\(entry.fileURL.lastPathComponent) wasn’t converted", entry.errorMessage) : sentence(nil, entry.errorMessage)]
    case .completed:
      let on = naming ? " on \(name(of: entry))" : ""
      return (entry.words ?? []).filter { !$0.isDone }.map { sentence("\(WordMark.word($0.word)) wasn’t done\(on)", $0.reason) }
    default:
      return []
    }
  }

  /// `What: why.`, with one full stop however the reason ends.
  private static func sentence(_ what: String?, _ why: String?) -> String {
    let reason = why.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }
    switch (what, reason) {
    case let (what?, reason?): return "\(what): \(reason)."
    case let (what?, nil): return "\(what)."
    case let (nil, reason?): return "\(reason)."
    case (nil, nil): return "Forge didn’t say why."
    }
  }
}

/// A row of History, said once: who or what, what became of it, and a grey
/// line with where it is, what it weighs and who did it.
struct HistorySentence: Equatable {
  /// In bold: `3 images`, `porto.png`.
  let subject: String
  /// The rest of the sentence, starting with its space: ` became JPEG`.
  let rest: String
  let line: String
  /// The line without what it weighed, and what it weighed, for a row wide
  /// enough to say them apart: the weight at the far end, where the eye
  /// compares one row with the next.
  var about = ""
  var weight: String?
  /// One sentence for each thing not done, each beside an orange dot.
  let problems: [String]
}

extension HistoryRun {
  /// The row's sentence. What the files weigh is a look at the disk, so it is
  /// weighed by whoever shows it.
  func sentence(before: Int64?, after: Int64?) -> HistorySentence {
    let done = entries.filter { $0.status == .completed }
    let told = done.isEmpty ? entries : done
    let subject = told.count == 1 ? told[0].fileURL.lastPathComponent : "\(told.count) \(Self.noun(for: told))"
    let rest = done.isEmpty ? Self.ending(of: entries) : Self.becoming(done)
    let weight = isUndone ? nil : Self.weight(before: before, after: after)
    return HistorySentence(
      subject: subject, rest: rest, line: line(done: done, before: before, after: after),
      about: line(done: done, before: nil, after: nil), weight: weight, problems: problems
    )
  }

  /// One for each thing not done; in a group, each says which file.
  var problems: [String] { entries.reversed().flatMap { Self.problems(of: $0, naming: isTogether) } }

  /// `images`, or `files` where they are not all of one kind.
  private static func noun(for entries: [ProcessingHistory]) -> String {
    let kinds = Set(entries.map { UTType(filenameExtension: $0.fileURL.pathExtension).flatMap(ConvertKind.init(fileType:)) })
    return kinds.count == 1 ? kinds.first.flatMap { $0 }?.plural ?? "files" : "files"
  }

  /// ` became JPEG, 800 wide`: the chain in the words its blocks use.
  private static func becoming(_ done: [ProcessingHistory]) -> String {
    let isOne = done.count == 1
    let chains = Set(done.map(chain))
    // Done differently, each by its own name: what they all became is what is said.
    let formats = Set(chains.map { $0.filter(\.isFormat) })
    if chains.count > 1, formats.count == 1, let shared = formats.first, !shared.isEmpty {
      return " became \(ProcessingHistory.describedChain(shared))"
    }
    guard chains.count == 1, let chain = chains.first, !chain.isEmpty else {
      let names = Set(done.map(\.presetName))
      let with = names.count == 1 ? names.first.flatMap { $0 }.map { " with “\($0)”" } ?? "" : ""
      return " \(isOne ? "was" : "were") converted\(with)"
    }
    let words = ProcessingHistory.describedChain(chain)
    if words.isEmpty { return " \(isOne ? "was" : "were") converted" }
    return chain.contains(where: \.isFormat) ? " became \(words)" : " \(isOne ? "was" : "were") converted: \(words)"
  }

  /// What was done to it: the chain recorded, with the words of its name
  /// that were done, as the conversion took them. A chain recorded since
  /// carries its folders' words and its name's already; History from before
  /// has only the name's.
  private static func chain(_ entry: ProcessingHistory) -> [Operation] {
    let actions = entry.actions ?? []
    let done = (entry.words ?? []).compactMap { note -> String? in
      switch note.verdict {
      case .done: return note.word
      case .readAs(let meant): return meant
      case .notForThis, .unknown: return nil
      }
    }
    guard !done.isEmpty, !actions.isEmpty else { return actions }
    // Only those words, read the way the name was: what was passed over stays out.
    let said = "said" + done.map(WordMark.word).joined() + "." + entry.fileURL.pathExtension
    return NameTokens.applying(to: actions, from: said, width: NameTokens.widths(said).count < 2)
  }

  /// How a run that made nothing ended.
  private static func ending(of entries: [ProcessingHistory]) -> String {
    let isOne = entries.count == 1
    let statuses = Set(entries.map(\.status))
    if statuses.contains(.failed) { return " couldn’t be converted" }
    if statuses.contains(.cancelled) { return isOne ? " was stopped before it finished" : " were stopped before they finished" }
    return isOne ? " was left as it was" : " were left as they were"
  }

  /// `In Photos · 2.5 MB → 71 kB · Menu over the file`, or when it was undone.
  private func line(done: [ProcessingHistory], before: Int64?, after: Int64?) -> String {
    if isUndone {
      let at = done.compactMap(\.undoneAt).max().map(HistoryDay.time(of:)) ?? ""
      let back = done.allSatisfy { $0.backupURL != nil }
        ? (done.count == 1 ? "the original is back" : "the originals are back")
        : (done.count == 1 ? "what it made is in the Trash" : "what they made is in the Trash")
      return "Undone at \(at) · \(back)"
    }
    // Left alone on purpose: why, where the place would be.
    let why = done.isEmpty && entries.allSatisfy { $0.status == .skipped } ? newest.errorMessage : nil
    let place = (done.first?.outputURL ?? newest.fileURL).deletingLastPathComponent().lastPathComponent
    // `In cartella-scelte · by the folder cartella-scelte` says the folder twice.
    let isSaid: Bool = { if case .folder(let root)? = newest.origin { return root.lastPathComponent == place } else { return false } }()
    let at = isSaid ? nil : "In \(place)"
    return [why ?? at, Self.weight(before: before, after: after), newest.origin?.said].compactMap { $0 }.joined(separator: " · ")
  }
}

