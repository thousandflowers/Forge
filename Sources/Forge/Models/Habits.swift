import Foundation
import UniformTypeIdentifiers

/// The same chain, done by hand again and again: worth keeping as a preset.
///
/// Found in History and in nothing else, so clearing History is forgetting it.
struct Habit: Identifiable, Equatable {
  /// What was done, in order: the habit itself.
  let actions: [Operation]
  /// How many times this week. Files converted together are one time.
  let times: Int
  /// The chain in words: `PNG → JPEG, 800 wide`.
  let title: String
  /// The folder they all went into, if they did.
  let into: URL?
  /// The folder they all came from, if they did: the one to watch.
  let from: URL?
  /// The format they all came in, if they did, and the extensions it was
  /// written with: the preset takes those, as its name says.
  let format: String?
  let extensions: [String]?
  /// The shelf the preset lands on.
  let category: PresetCategory
  /// The newest original: what the menu over the file would be dragged with.
  let sample: URL

  var id: [Operation] { actions }

  /// `14 times this week, from Downloads into Photos, always by hand.`: the
  /// folder Watch names, said where they all came from it.
  var line: String {
    ["\(times) times this week", places, "always by hand"].compactMap { $0 }.joined(separator: ", ") + "."
  }

  private var places: String? {
    switch (from?.lastPathComponent, into?.lastPathComponent) {
    case let (from?, into?): return from == into ? "always in \(from)" : "from \(from) into \(into)"
    case let (from?, nil): return "always from \(from)"
    case let (nil, into?): return "always into \(into)"
    case (nil, nil): return nil
    }
  }

  /// Where it is once it is a preset: each place it is offered, by the name
  /// the app gives it; in Presets, where it is offered nowhere.
  func madeLine(in places: [String]) -> String {
    let said = places.map { "in \($0)" }
    let all = said.count < 2 ? said.first ?? "in Presets" : said.dropLast().joined(separator: ", ") + " and " + (said.last ?? "")
    return "Now a preset, “\(title)”: it’s \(all)."
  }

  /// What the folder does once it is watched.
  var watchedLine: String? {
    from.map { "\($0.lastPathComponent) is watched too: a \(format ?? "file") put there becomes this by itself." }
  }

  /// The preset to keep, named for what it does.
  var preset: RulePreset {
    var preset = RulePreset(name: title, description: "Done by hand \(times) times in a week.", category: category, actions: actions)
    preset.inputFormats = extensions
    return preset
  }
}

enum Habits {
  /// As many times as this in a week, and it is a habit.
  static let atLeast = 5
  /// The week.
  static let days = 7

  /// The habits in this history, the most done first. A chain a preset already
  /// does, or one set aside with Not now, is none.
  static func of(_ history: [ProcessingHistory], presets: [RulePreset], setAside: [[Operation]], now: Date = Date()) -> [Habit] {
    let since = now.addingTimeInterval(-Double(days) * 86_400)
    let kept = Set(presets.map(\.actions) + setAside)
    let byHand = history.filter { entry in
      guard entry.origin?.isByHand == true, entry.status == .completed, !entry.isUndone, entry.timestamp > since,
            let actions = entry.actions, !actions.isEmpty else { return false }
      return !kept.contains(actions)
    }
    return Dictionary(grouping: byHand) { $0.actions ?? [] }
      .compactMap { actions, entries in habit(actions, HistoryRun.runs(of: entries)) }
      .sorted { $0.times == $1.times ? $0.title < $1.title : $0.times > $1.times }
  }

  private static func habit(_ actions: [Operation], _ runs: [HistoryRun]) -> Habit? {
    guard runs.count >= atLeast else { return nil }
    let entries = runs.flatMap(\.entries)
    let formats = Set(entries.map { HistoryRun.format(of: $0.fileURL) })
    let format = formats.count == 1 ? formats.first : nil
    let from = shared(entries.map { $0.fileURL.deletingLastPathComponent() })
    let into = shared(entries.compactMap { $0.outputURL?.deletingLastPathComponent() })
    let newest = entries.max { $0.timestamp < $1.timestamp } ?? entries[0]
    // The format they came in, where they all came in one: otherwise the
    // chain alone, which is true of every one of them.
    let chain = ProcessingHistory.describedChain(actions)
    let title = format == nil && !chain.isEmpty ? chain : ProcessingHistory.describedName(for: newest.fileURL, actions: actions)
    return Habit(
      actions: actions, times: runs.count, title: title, into: into, from: from, format: format,
      extensions: format == nil ? nil : Set(entries.map { $0.fileURL.pathExtension.lowercased() }).sorted(),
      category: UTType(filenameExtension: newest.fileURL.pathExtension).flatMap(ConvertKind.init(fileType:))?.presetCategory ?? .custom,
      sample: newest.fileURL
    )
  }

  /// The one folder they all have, if there is one.
  private static func shared(_ folders: [URL]) -> URL? {
    let paths = Set(folders.map(\.standardizedFileURL.path))
    return paths.count == 1 ? folders.first : nil
  }
}

extension HistoryRun {
  /// `PNG`, `JPEG`: the format, through the type, so .jpg and .JPG read the same.
  static func format(of url: URL) -> String {
    UTType(filenameExtension: url.pathExtension).map { OutputFormat(type: $0).label } ?? FormatCatalog.name(ofExtension: url.pathExtension)
  }
}

/// What the habits were worked out from, history apart: it clears them itself.
struct HabitsKey: Equatable {
  let hour: Int
  let presets: [[Operation]]
  let setAside: [[Operation]]
}
