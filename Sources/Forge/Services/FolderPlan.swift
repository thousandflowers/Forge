import Foundation
import UniformTypeIdentifiers

/// A folder dropped to be converted: every file in it, what each is asked by
/// the folders it is in and by its own name, and where each comes out.
///
/// The app, `forge convert` and the MCP server all plan a folder here, so a
/// folder means the same thing wherever it is dropped. Each file is decided by
/// `Arrival.of`, the same as a file arriving in a watched folder: dropping a
/// folder is that work done once, watching one is the same work done again.
///
/// Nothing is written over. What comes out goes into a folder beside the one
/// dropped, `name (Forge)`, laid out as the original is, and a file nothing is
/// asked of - a PDF in a folder `_800px` - is copied into it as it is.
struct FolderPlan: Sendable {
  enum Action: Hashable, Sendable {
    case convert(RulePreset)
    /// Copied as it is: nothing it is asked is for its kind, or it is one
    /// Forge does not open, or it is a package such as an app.
    case copy
  }

  struct Item: Hashable, Sendable {
    let source: URL
    /// The folder it comes out in.
    let folder: URL
    let action: Action
    /// "image", "images", as it is counted in the summary.
    let kind: Noun
    /// What is done to it, as it is written: `web`, `_privacy`.
    let words: [String]

    /// The size it was asked to come out under, where it was asked one.
    var ceiling: Int?
    /// What the end of its own name says that is no word, where it does.
    var unread: String?
  }

  static let copied = "copied unchanged"
  /// A size was asked for, the file could not be given it, and what is in
  /// the folder is the file as it was: heavier than the folder's name says.
  static let overSize = "over the size asked for, copied unchanged"

  let root: URL
  /// `name (Forge)`, beside the folder dropped.
  let output: URL
  let items: [Item]

  /// - Parameter preset: the one it was dropped on, if it was. What the
  ///   folders and names say is added over it.
  /// - Parameter parent: where `name (Forge)` goes, if not beside it.
  /// - Parameter wordsFrom: the folder whose name the words start from, if
  ///   above this one: the watched folder a folder was renamed in.
  static func make(_ root: URL, preset: RulePreset? = nil, presets: [RulePreset], into parent: URL? = nil, wordsFrom top: URL? = nil) throws -> FolderPlan {
    let root = root.absoluteURL.standardizedFileURL
    let top = top?.absoluteURL.standardizedFileURL ?? root
    let base = PathWords.plain(root.lastPathComponent, presets: presets)
    let output = try ProcessingCoordinator.freeURL((parent ?? root.deletingLastPathComponent()).appendingPathComponent("\(base) (Forge)"))
    var mirror = Mirror(root: root, output: output, presets: presets)
    let items = try files(in: root).map { url in
      let arrival = Arrival.of(url, folderPreset: preset, presets: presets, onlyWhenRenamed: false, in: PathWords(file: url, root: top))
      var made = item(url, arrival: arrival, folder: mirror.folder(for: url.deletingLastPathComponent()), presets: presets)
      made.unread = NameReport.unread(url.lastPathComponent, presets: presets)
      return made
    }
    return FolderPlan(root: root, output: output, items: items)
  }

  /// A folder to plan, as opposed to a file: a package such as an app is a
  /// folder on disk and a file to whoever drops it.
  static func isFolder(_ url: URL) -> Bool {
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true
  }

  /// Every file to plan, in a steady order. Hidden files are left out, links
  /// are not followed, and a package - an app, a photo library - is one file.
  static func files(in root: URL) throws -> [URL] {
    let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isPackageKey, .isRegularFileKey]
    guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
      throw ProcessingError.fileNotFound
    }
    var found: [URL] = []
    for case let url as URL in walk {
      let values = try url.resourceValues(forKeys: Set(keys))
      if values.isSymbolicLink == true { continue }
      if values.isPackage == true || values.isRegularFile == true { found.append(url.standardizedFileURL) }
    }
    return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }

  private static func item(_ url: URL, arrival: Arrival, folder: URL, presets: [RulePreset]) -> Item {
    let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    let file = isPackage ? nil : try? ProcessableFile(url: url)
    let kind = file.flatMap { ConvertKind(fileType: $0.fileType) }.map { Noun(one: $0.title, many: $0.plural) }
      ?? (isPackage ? Noun(one: "package", many: "packages") : Noun(one: "other file", many: "other files"))
    // A file that asks is not asked here: one question per file of a folder
    // is not a question anybody wants. It is copied, and can be dropped alone.
    guard let file, case .run(let preset) = arrival else { return Item(source: url, folder: folder, action: .copy, kind: kind, words: []) }
    var own = NameTokens.read(file.fileName)
    if !preset.readsTools { own.tools = [] }
    let read = NameTokens.Read.resolving([preset.inherited, own])
    let said = read.words
    // A preset somebody saved goes by its name; one made of options for
    // this run by what it does: it was "→ command line".
    let saved = presets.contains { $0.id == preset.id }
    let named = preset.name == Arrival.fromItsName ? [] : saved ? [preset.triggerWord ?? preset.name] : PresetChip.said(preset.actions)
    // Asked by a word along the way, or by the preset itself.
    let ceiling = read.ceiling ?? ImageProcessor.sizeCeiling(from: preset.actions)
    return Item(source: url, folder: folder, action: .convert(preset), kind: kind, words: named + said, ceiling: ceiling)
  }

  /// "47 files: 32 images → _800px + _privacy · 12 videos → _privacy · 3 documents copied unchanged"
  var summary: String { Self.summary(of: lines) }

  /// The same summary once it has run, with what happened in place of the plan.
  static func summary(of lines: [(item: Item, outcome: String?)]) -> String {
    guard !lines.isEmpty else { return "No files in it." }
    let total = lines.count == 1 ? "1 file" : "\(lines.count) files"
    return total + ": " + groups(of: lines).map(\.text).joined(separator: " · ")
  }

  /// Files that went, or go, the same way: "32 images → _800px + _privacy".
  struct Group: Hashable, Sendable {
    let kind: Noun, what: String
    var count: Int
    var text: String { "\(count) \(count == 1 ? kind.one : kind.many) \(what)" }
  }

  static func groups(of lines: [(item: Item, outcome: String?)]) -> [Group] {
    var groups: [Group] = []
    for (item, outcome) in lines {
      let what = outcome ?? "→ " + item.words.joined(separator: " + ")
      if let at = groups.firstIndex(where: { $0.kind == item.kind && $0.what == what }) { groups[at].count += 1 } else { groups.append(Group(kind: item.kind, what: what, count: 1)) }
    }
    return groups
  }

  var lines: [(item: Item, outcome: String?)] { items.map { ($0, $0.action == .copy ? Self.copied : nil) } }

  var toConvert: Int { items.filter { $0.action != .copy }.count }

  /// A line for each file whose name ends in what is no word: it was copied
  /// in silence, or converted with nothing of its own name read.
  var unread: [String] {
    items.compactMap { item in
      item.unread.map {
        let name = item.source.path.dropFirst(root.path.count + 1)
        return "\(name): \($0) " + (item.action == .copy ? "It is copied as it is." : "Nothing in its own name was read.")
      }
    }
  }

  /// What happened to every file.
  struct Outcome: Sendable {
    var lines: [(item: Item, outcome: String?)] = []
    var converted: Int { lines.filter { $0.outcome == nil }.count }
    var failed: Int { lines.filter { $0.outcome == "failed" || $0.outcome == "could not be copied" || $0.outcome == FolderPlan.overSize }.count }
    var summary: String { FolderPlan.summary(of: lines) }
    /// Why, for each file a size was asked of and not kept.
    var reasons: [String] = []
    /// The summary, and under it the reasons.
    var said: String { ([summary] + reasons).joined(separator: "\n") }

    /// What the sheet says when it is done: what is missing, what is there
    /// and heavier than was asked, and where the rest is.
    func done(into folder: String) -> String {
      let over = lines.filter { $0.outcome == FolderPlan.overSize }.count
      let missing = failed - over
      return [
        missing > 0 ? "\(missing) could not be written." : nil,
        over == 1 ? "1 file is over the size asked for and was copied as it is." : nil,
        over > 1 ? "\(over) files are over the size asked for and were copied as they are." : nil,
        missing > 0 ? "The rest is in \(folder)." : "Everything is in \(folder), beside the original.",
      ].compactMap { $0 }.joined(separator: " ")
    }
  }

  /// Convert and copy everything planned.
  ///
  /// A file the words turn out not to suit - the processors refuse it - is
  /// copied as it is, like one that was never asked anything: a folder holds
  /// every kind of file, and none of them is an error for being there.
  func run(coordinator: ProcessingCoordinator, limit: Int, presetId: UUID? = nil, origin: HistoryOrigin? = nil,
           shouldContinue: @escaping @Sendable () -> Bool = { true },
           onEvent: @escaping @Sendable (Batch.Event) -> Void = { _ in }) async -> Outcome {
    let run = FolderRun(root: root, presetId: presetId)
    var jobs: [Batch.Job] = [], jobOf: [Int: UUID] = [:]
    for (index, item) in items.enumerated() {
      guard case .convert(var preset) = item.action, let file = try? ProcessableFile(url: item.source) else { continue }
      preset.folderRun = run
      preset.origin = origin
      jobs.append(Batch.Job(file: file, preset: preset, destination: item.folder))
      jobOf[index] = file.id
    }
    let finished = Finished()
    _ = await Batch.run(jobs, mode: .copyTo, limit: limit, coordinator: coordinator, shouldContinue: shouldContinue) { event in
      if case .finished(let id, let status, _, _, let error) = event { finished.add(id, status, error) }
      onEvent(event)
    }

    let results = finished.all
    var outcome = Outcome()
    for (index, item) in items.enumerated() {
      guard let id = jobOf[index], let (status, error) = results[id] else {
        outcome.lines.append((item, copy(item) ? Self.copied : "could not be copied"))
        continue
      }
      switch status {
      case .completed: outcome.lines.append((item, nil))
      case .cancelled, .pending, .processing: outcome.lines.append((item, "stopped"))
      case .failed, .skipped:
        guard copy(item) else {
          outcome.lines.append((item, "failed"))
          continue
        }
        // A size is a promise about what comes out, whatever stood in the
        // way of it: the copy is weighed, and one over the size is said.
        // One left alone was not asked to be that small: only to be lighter.
        if status == .failed, let ceiling = item.ceiling, Self.bytes(of: item.source) > ceiling {
          outcome.lines.append((item, Self.overSize))
          if let error { outcome.reasons.append(error) }
        } else {
          outcome.lines.append((item, Self.copied))
        }
      }
    }
    return outcome
  }

  private static func bytes(of url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

  /// Copied beside what was made, never over anything: a name taken is `name 2`.
  private func copy(_ item: Item) -> Bool {
    do {
      try FileManager.default.createDirectory(at: item.folder, withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: item.source, to: ProcessingCoordinator.freeURL(item.folder.appendingPathComponent(item.source.lastPathComponent)))
      return true
    } catch {
      NSLog("Forge: could not copy %@ into %@: %@", item.source.path, item.folder.path, error.localizedDescription)
      return false
    }
  }

  /// What the conversions said, gathered from wherever they finish.
  private final class Finished: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [UUID: (ProcessingStatus, String?)] = [:]
    func add(_ id: UUID, _ status: ProcessingStatus, _ error: String?) { lock.withLock { results[id] = (status, error) } }
    var all: [UUID: (ProcessingStatus, String?)] { lock.withLock { results } }
  }
}

/// A kind of file, as it is counted.
struct Noun: Hashable, Sendable {
  let one: String, many: String
}

/// Where each folder inside the one dropped comes out: with its words taken
/// out of its name, and where two come out with the same name, `name 2`.
private struct Mirror {
  let root: URL, output: URL, presets: [RulePreset]
  private var made: [String: URL] = [:]
  private var taken: Set<String> = []

  init(root: URL, output: URL, presets: [RulePreset]) {
    self.root = root
    self.output = output
    self.presets = presets
  }

  mutating func folder(for source: URL) -> URL {
    let source = source.standardizedFileURL
    if source.path == root.path { return output }
    if let known = made[source.path] { return known }
    let parent = folder(for: source.deletingLastPathComponent())
    let plain = PathWords.plain(source.lastPathComponent, presets: presets)
    var name = plain, suffix = 2
    while taken.contains(parent.appendingPathComponent(name).path.lowercased()) {
      name = "\(plain) \(suffix)"
      suffix += 1
    }
    let folder = parent.appendingPathComponent(name)
    taken.insert(folder.path.lowercased())
    made[source.path] = folder
    return folder
  }
}
