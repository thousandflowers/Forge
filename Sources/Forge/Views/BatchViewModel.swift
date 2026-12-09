import SwiftUI
import os
import UniformTypeIdentifiers

@MainActor
final class BatchViewModel: ObservableObject {
  @Published var files: [ProcessableFile] = []
  /// Put here, and nothing done about them yet.
  var waiting: Int { files.filter { statusMap[$0.id] == nil }.count }
  /// What they should become, kept with them.
  @Published var choice = ConvertChoice()
  /// A chain handed to the screen rather than chosen on it - a row in history
  /// asking to be run again. It is not one of the saved presets, so it cannot
  /// be looked up by id, and it stands until the user opens the sheet and says
  /// something else.
  @Published var adhoc: RulePreset?
  @Published var statusMap: [UUID: ProcessingStatus] = [:]
  /// Why a file failed, as the engine said it. The row used to say "Failed"
  /// and nothing else, with the reason thrown away.
  @Published var failures: [UUID: String] = [:]
  @Published var fileProgress: [UUID: Double] = [:]
  @Published var isProcessing = false
  /// When to begin, where that is not now.
  @Published var startsAt: Date?
  @Published var progress: Double = 0
  /// How many of the running batch are done, and of how many: "4 of 12".
  @Published private(set) var finished = 0
  @Published private(set) var total = 0
  /// What the last batch actually cost, once it is known. Guessing beforehand
  /// would be a guess; this is measured.
  @Published var lastSaving: String?
  /// Whether the files on screen have been through a batch.
  @Published private var hasConverted = false

  /// What the button under the list does, in its own words: how many, and
  /// whether they have been through once already.
  /// - Parameter selected: how many rows are selected; fewer than all is said.
  func convertTitle(selected: Int = 0) -> String {
    if selected > 0, selected < files.count { return "Convert \(selected) selected…" }
    // All of them selected is asking for all of them.
    let about = selected > 0 ? files : pending
    // By kind, as the sheet it opens says: "Convert 1 image".
    let noun = Counting.noun(for: about)
    return hasConverted && about.count == files.count ? "Convert \(noun) again…" : "Convert \(noun)…"
  }

  /// What the button converts with nothing selected: what has not been
  /// converted yet, and once every file has been, all of them again.
  var pending: [ProcessableFile] {
    let left = files.filter { statusMap[$0.id] != .completed }
    return left.isEmpty ? files : left
  }

  /// The rows the sheet is about with nothing selected, where that is not
  /// all of them: an image done already is not offered a second time.
  var pendingScope: Set<UUID>? {
    let left = pending
    return left.count == files.count ? nil : Set(left.map(\.id))
  }

  /// What was dropped and not taken, and why. Files Forge cannot open used to
  /// be discarded without a word: drop ten and see seven, with nothing to say
  /// which three were missing or what was wrong with them.
  @Published var skipped: String?

  /// Whether the queue is holding back new files.
  @Published var isPaused = false
  /// Why the engine has backed off, when it has, in the user's words.
  @Published var throttle: String?

  private let cancellation = OSAllocatedUnfairLock(initialState: false)
  /// Rows somebody stopped by hand. A row waiting its turn has no task to
  /// cancel yet, so the batch asks this before starting it.
  private let stopped = OSAllocatedUnfairLock(initialState: Set<UUID>())
  /// The files the running batch is about, where that is not all of them.
  private var running: Set<UUID>?
  /// Rows taken off the list while the batch ran: what is still said about
  /// them is not news to anybody.
  private var gone: Set<UUID> = []

  func add(_ urls: [URL]) {
    // What the last batch cost describes files that are no longer the ones on
    // screen, so it stops being shown the moment the batch changes.
    lastSaving = nil
    skipped = nil

    var known = Set(files.map(\.url))
    var added: [ProcessableFile] = []
    var unreadable: [URL] = []

    for url in urls {
      guard let file = try? ProcessableFile(url: url) else {
        unreadable.append(url)
        continue
      }
      // Looked up, not looked for: five thousand of them held the window still
      // for seconds.
      guard known.insert(file.url).inserted else { continue }
      added.append(file)
    }

    files.append(contentsOf: added)
    if !added.isEmpty { hasConverted = false }
    loadVideoDimensions(for: added)
    skipped = Self.describe(unreadable)
    // Turned away, or taken in with nothing that can read it - an old Word
    // file is a file macOS can name and Forge cannot open.
    let unopened = added.filter { file in !Conversions.processors.contains { $0.canProcess(file) } }.map(\.url)
    turnedAway = unreadable + unopened
  }

  /// Take some rows off the list. The files themselves stay where they are;
  /// one still converting is stopped first, so nothing is written for a row
  /// that is no longer there.
  func remove(_ ids: Set<UUID>, model: AppModel) {
    let leaving = files.filter { ids.contains($0.id) }
    guard !leaving.isEmpty else { return }
    for file in leaving where isProcessing && isInFlight(file.id) { cancel(file, model: model) }
    if isProcessing { gone.formUnion(ids) }
    files.removeAll { ids.contains($0.id) }
    for id in ids {
      statusMap[id] = nil
      failures[id] = nil
      fileProgress[id] = nil
    }
    let urls = Set(leaving.map(\.url))
    turnedAway.removeAll { urls.contains($0) }
    lastSaving = nil
    if files.isEmpty, !isProcessing { clear() }
  }

  func isInFlight(_ id: UUID) -> Bool {
    let status = statusMap[id]
    return (status == .processing || status == nil) && (running?.contains(id) ?? true)
  }

  /// What was turned away, kept so it can be tried again once a tool is in.
  @Published private(set) var turnedAway: [URL] = []

  struct Opener {
    let tool: ExternalTool
    let urls: [URL]
    /// Who needs the tool, with the verb that agrees with it: "logo.doc
    /// needs", "3 of these files need".
    var needs: String {
      urls.count == 1 ? "\(urls[0].lastPathComponent) needs" : "\(urls.count) of these files need"
    }
  }

  /// For each tool that would open something turned away, which files.
  var openers: [Opener] {
    var grouped: [String: (tool: ExternalTool, urls: [URL])] = [:]
    for url in turnedAway {
      guard let tool = ToolOffers.opener(for: url) else { continue }
      grouped[tool.binary, default: (tool, [])].urls.append(url)
    }
    return grouped.values.map { Opener(tool: $0.tool, urls: $0.urls) }.sorted { $0.tool.name < $1.tool.name }
  }

  /// Once a tool is in, the files it opens are taken in again.
  func retry(_ urls: [URL]) {
    files.removeAll { file in urls.contains(file.url) }
    add(urls)
  }

  /// The files that were turned away, named by what they are rather than
  /// counted: "Forge cannot open .zzz" is something to act on.
  static func describe(_ unreadable: [URL]) -> String? {
    guard !unreadable.isEmpty else { return nil }

    let kinds = Set(unreadable.map { $0.pathExtension.lowercased() })
      .filter { !$0.isEmpty }
      .sorted()
      .map { ".\($0)" }

    let what = kinds.isEmpty ? "those files" : kinds.joined(separator: ", ")
    return unreadable.count == 1
      ? "\(unreadable[0].lastPathComponent) was not added: Forge cannot open \(what)."
      : "\(unreadable.count) files were not added: Forge cannot open \(what)."
  }

  /// Video sizes need the asset opened, which is far too slow to do for every
  /// file while the drop is being handled. They fill in as they arrive.
  private func loadVideoDimensions(for added: [ProcessableFile]) {
    for file in added where file.dimensions == nil {
      Task { [weak self] in
        async let size = ProcessableFile.videoDimensions(url: file.url, type: file.fileType)
        async let length = ProcessableFile.duration(url: file.url, type: file.fileType)
        let (dimensions, duration) = await (size, length)
        guard dimensions != nil || duration != nil else { return }
        guard let self, let index = self.files.firstIndex(where: { $0.id == file.id }) else { return }
        if let dimensions { self.files[index].dimensions = dimensions }
        self.files[index].duration = duration
      }
    }
  }

  func clear() {
    files.removeAll()
    statusMap.removeAll()
    failures.removeAll()
    fileProgress.removeAll()
    turnedAway.removeAll()
    progress = 0
    lastSaving = nil
    hasConverted = false
  }

  /// Stop starting new files. The ones already converting finish: a native
  /// encode cannot be frozen halfway, and a button that claimed to would be
  /// lying about what happened to the file.
  func pause() {
    isPaused = true
    Task { await BatchEngine.shared.pause() }
  }

  func resume() {
    isPaused = false
    Task { await BatchEngine.shared.resume() }
  }

  /// Stop one file. The rest of the batch carries on.
  func cancel(_ file: ProcessableFile, model: AppModel) {
    statusMap[file.id] = .cancelled
    fileProgress.removeValue(forKey: file.id)
    stopped.withLock { _ = $0.insert(file.id) }
    let coordinator = model.coordinator
    Task { await coordinator.cancel(file.id) }
  }

  func cancel(model: AppModel) {
    // The flag stops new files from being started; cancelling the coordinator
    // stops the ones already running. Doing only the second let the loop keep
    // queueing work after the user asked it to stop.
    cancellation.withLock { $0 = true }
    let coordinator = model.coordinator
    Task { await coordinator.cancelAll() }
  }

  /// Convert the files on the list.
  /// - Parameter only: the rows to convert, where it is not all of them. What
  ///   the others said after an earlier batch is left as it was.
  /// - Parameter each: a preset of its own for each file, where the batch is
  ///   several kinds run each its own way; nil runs `preset` on all of them.
  func convert(model: AppModel, preset: RulePreset, mode: DestinationMode, destination: URL?, only: Set<UUID>? = nil,
               each: ((ProcessableFile) -> RulePreset?)? = nil) async {
    // Two batches over one list would race for the same output names, and the
    // second would report files the first is still writing.
    guard !files.isEmpty, !isProcessing else { return }

    let cancellation = self.cancellation
    cancellation.withLock { $0 = false }
    let stopped = self.stopped
    stopped.withLock { $0.removeAll() }
    isPaused = false
    await BatchEngine.shared.resume()
    isProcessing = true
    running = only
    gone = []
    progress = 0
    finished = 0
    total = only?.count ?? files.count
    forget(only)
    lastSaving = nil
    defer {
      isProcessing = false
      running = nil
    }

    // Not yet, where it was asked for later. Stopped in the meantime it is not
    // begun at all.
    while let startsAt, startsAt > Date(), !cancellation.withLock({ $0 }) { try? await Task.sleep(nanoseconds: 500_000_000) }
    self.startsAt = nil
    guard !cancellation.withLock({ $0 }) else { return }

    let outputs = await run(model: model, preset: preset, mode: mode, destination: destination, each: each)

    throttle = nil
    hasConverted = files.allSatisfy { statusMap[$0.id] != nil }
    // Against the files that were converted. Counting the ones that were
    // stopped or failed as "before" made two finished films out of four read
    // as 94% smaller.
    lastSaving = Self.saving(
      from: outputs,
      sources: files.filter { isRunning($0.id) && statusMap[$0.id] == .completed },
      isSomethingElse: files.contains { isRunning($0.id) && preset.tools(for: $0).contains(where: \.makesSomethingElse) }
    )
    await model.refreshHistory()

    if model.settings.notifyWhenFinished, !cancellation.withLock({ $0 }) {
      let ended = statusMap.filter { isRunning($0.key) }.values
      let converted = ended.filter { $0 == .completed }.count
      let failed = ended.filter { $0 == .failed }.count
      // Not waited for: the first time macOS asks whether Forge may notify,
      // and the batch is not left looking unfinished until that is answered.
      Task { await Notifier.batchFinished(converted: converted, failed: failed) }
    }
    // Stopped by hand is not finished.
    if !cancellation.withLock({ $0 }) { model.settings.whenFinished.run(outputs) }
  }

  /// Whether a row belongs to the batch that is running, or ran last.
  private func isRunning(_ id: UUID) -> Bool { running?.contains(id) ?? true }

  /// What was said about the files about to be converted again.
  private func forget(_ only: Set<UUID>?) {
    guard let only else {
      fileProgress.removeAll()
      statusMap.removeAll()
      failures.removeAll()
      return
    }
    for id in only {
      fileProgress[id] = nil
      statusMap[id] = nil
      failures[id] = nil
    }
  }

  /// The batch itself: every file, and what is added while it works.
  /// - Returns: every file written.
  private func run(model: AppModel, preset: RulePreset, mode: DestinationMode, destination: URL?,
                   each: ((ProcessableFile) -> RulePreset?)?) async -> [URL] {
    let cancellation = self.cancellation
    let stopped = self.stopped
    let coordinator = model.coordinator
    let limit = await coordinator.maxConcurrentNative

    // Progress arrives far more often than the screen can use, so it is
    // coalesced before hopping to the main actor rather than after.
    let gates = OSAllocatedUnfairLock(initialState: [UUID: Double]())
    let outputs = OSAllocatedUnfairLock(initialState: [URL]())

    // What the engine is doing about the state of the Mac, asked for rather
    // than pushed: it changes on the order of seconds, and a batch that
    // redrew the screen every time the temperature moved would be worse than
    // one that noticed a moment late.
    let watching = Task { [weak self] in
      while !Task.isCancelled {
        let pressure = await BatchEngine.shared.currentPressure
        await MainActor.run { self?.throttle = pressure == .none ? nil : pressure.reason }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
    defer { watching.cancel() }

    // What is added while it works is worked on as well, the same way -
    // unless the batch is only some of the rows.
    var begun: Set<UUID> = []
    while !cancellation.withLock({ $0 }) {
      let next = files.filter { isRunning($0.id) && !begun.contains($0.id) }
      guard !next.isEmpty else { break }
      begun.formUnion(next.map(\.id))
      _ = await Batch.run(
        next.map { Batch.Job(file: $0, preset: (each?($0) ?? preset).from(.convert), destination: destination) },
        mode: mode,
        limit: limit,
        coordinator: coordinator,
        shouldContinue: { !cancellation.withLock { $0 } },
        isCancelled: { id in stopped.withLock { $0.contains(id) } }
      ) { [weak self] event in
        if case .progress(let id, let fraction) = event {
          let rounded = (fraction * 100).rounded() / 100
          // Only a value that moved gets through, per file.
          guard gates.withLock({ last in
            if last[id] == rounded { return false }
            last[id] = rounded
            return true
          }) else { return }
        }
        // Every file written, not the first one: the measured saving at the end
        // of a batch counted one output of a two-format conversion and called it
        // the total.
        if case .finished(_, _, _, let written, _) = event, !written.isEmpty {
          outputs.withLock { $0.append(contentsOf: written) }
        }
        Task { @MainActor [weak self] in self?.apply(event, in: model) }
      }
    }
    return outputs.withLock { $0 }
  }

  /// What the batch cost, compared with what went in. A pure reading of file
  /// sizes, so it belongs to nobody's actor.
  /// - Parameter isSomethingElse: what was made is not the files in another form.
  nonisolated static func saving(from outputs: [URL], sources: [ProcessableFile], isSomethingElse: Bool = false) -> String? {
    guard !outputs.isEmpty else { return nil }
    let before = sources.reduce(Int64(0)) { $0 + $1.fileSize }
    let after = outputs.reduce(Int64(0)) { total, url in
      let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int64
      return total + (size ?? 0)
    }
    guard before > 0, after > 0 else { return nil }

    let written = "\(after.sizeText) written"
    if isSomethingElse { return written }
    // Heavier is said as the menu over a file says it: a tiny RTF made a PDF
    // read "32412% larger", a number nobody can do anything with.
    if Foresight.isBigger(after, than: before) { return SizeWords.said(written, isBigger: true) }
    return ResultCard.smaller(from: before, to: after).map { "\(written), \($0)" } ?? written
  }

  private func apply(_ event: Batch.Event, in model: AppModel) {
    switch event {
    case .started(let id):
      guard !gone.contains(id) else { return }
      statusMap[id] = .processing

    case .progress(let id, let fraction):
      guard !gone.contains(id) else { return }
      fileProgress[id] = fraction

    case .finished(let id, let status, let output, _, let error):
      if let output { model.remember(output) }
      guard !gone.contains(id) else { return }
      statusMap[id] = status
      failures[id] = status == .failed || status == .skipped ? error : nil
      fileProgress[id] = status == .completed ? 1 : 0
      // Counted live: rows added while it runs join it, rows taken off leave it.
      total = running.map { $0.subtracting(gone).count } ?? files.count
      finished = statusMap.filter { isRunning($0.key) && $0.value != .pending && $0.value != .processing }.count
      progress = total > 0 ? Double(finished) / Double(total) : 0
    }
  }
}

extension ProcessableFile {
  /// What the Type column shows and sorts by.
  var kindName: String { fileType.localizedDescription.map(Self.sentenceCase) ?? fileType.preferredFilenameExtension ?? "—" }

  /// macOS's words for a type, in one case: "HEIF Image" beside "AIFF audio"
  /// and "rich text (RTF)" read as three hands. The first letter is a capital,
  /// the noun at the end is not, and what is written in capitals inside a
  /// word (HEIF, WebP, QuickTime) is kept. Names before the noun, Microsoft
  /// Word, are left as macOS wrote them.
  static func sentenceCase(_ description: String) -> String {
    var words = description.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    guard let first = words.first?.first else { return description }
    words[0] = first.uppercased() + words[0].dropFirst()
    if words.count > 1, let last = words.last, last.first?.isUppercase == true, last.dropFirst().allSatisfy(\.isLowercase) {
      words[words.count - 1] = last.lowercased()
    }
    return words.joined(separator: " ")
  }

  /// What Forge files it as, where it knows.
  var convertKind: ConvertKind? { ConvertKind(fileType: fileType) }
}

/// Counting things in words, the same way everywhere on the Convert screen.
enum Counting {
  /// "1 file", "4 files".
  static func counted(_ count: Int, _ one: String, _ many: String) -> String {
    "\(count) \(count == 1 ? one : many)"
  }

  /// "2 images", "1 audio file", "4 files": what these are called, the same at
  /// the top of the Convert sheet, on its button and on the menu's.
  static func noun(for files: [ProcessableFile]) -> String {
    let kinds = Set(files.map(\.convertKind))
    if kinds.count == 1, let kind = kinds.first ?? nil { return kind.counted(files.count) }
    return counted(files.count, "file", "files")
  }

  /// What a set of files is made of, kind by kind: "2 images · 1 audio file".
  static func kinds(of files: [ProcessableFile]) -> String {
    let byKind = Dictionary(grouping: files) { $0.convertKind }
    let known = ConvertKind.allCases.compactMap { kind in byKind[kind].map { kind.counted($0.count) } }
    let other = byKind[nil].map { [counted($0.count, "other file", "other files")] } ?? []
    return (known + other).joined(separator: " · ")
  }
}

extension ConvertKind {
  /// "1 image", "2 images".
  func counted(_ count: Int) -> String { Counting.counted(count, title, plural) }
}

/// When the next conversion starts.
struct StartChoices: View {
  @ObservedObject var batch: BatchViewModel

  /// The waits offered, in minutes.
  private static let waits = [15, 60, 180, 480]

  var body: some View {
    // A toggle, so the check is the menu's own and lines up with the others.
    Toggle(Self.label(for: nil), isOn: Binding(get: { batch.startsAt == nil }, set: { if $0 { batch.startsAt = nil } }))
    ForEach(Self.waits, id: \.self) { minutes in
      Button(Self.title(minutes)) {
        batch.startsAt = Date().addingTimeInterval(Double(minutes) * 60)
      }
    }
  }

  /// What the control says, in the bar under the list and as the File
  /// menu's item, the same words in both: "Start now", "Starts at 10:30".
  static func label(for startsAt: Date?) -> String {
    startsAt.map { "Starts at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Start now"
  }

  /// A wait, said as one: "In 1 hour" under "Start Next Conversion" did not
  /// read as a time to start.
  static func title(_ minutes: Int) -> String {
    "Start in " + (minutes < 60 ? "\(minutes) minutes" : Counting.counted(minutes / 60, "hour", "hours"))
  }
}
