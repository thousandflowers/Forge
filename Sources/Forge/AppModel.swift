import Combine
import SwiftUI
import os
import UniformTypeIdentifiers

/// Single source of truth for the app: presets, monitored folders, history,
/// settings, and the processing coordinator. Injected via `.environmentObject`.
@MainActor
final class AppModel: ObservableObject {
  @Published var presets: [RulePreset] = [] {
    didSet { hearNames(since: oldValue) }
  }
  @Published var folders: [MonitoredFolder] = []
  @Published var history: [ProcessingHistory] = [] { didSet { daysCache = nil; habitsCache = nil } }
  @Published var settings: AppSettings

  /// The questions files ask by their names, one at a time.
  let asks = AskCenter()
  /// What was done without being asked.
  let results: ResultCenter
  /// The list of words, for a file whose name asked for it.
  let help: HelpCenter
  private lazy var clipboard = ClipboardLighter(coordinator: coordinator)
  private let dragMenu = DragMenu()
  private let cuts = CutCenter()
  let dropZone = DropZone()
  let running = Running()
  let signs = WorkSigns()
  private lazy var notchSign = NotchSign(signs)
  private let notchZone = NotchZone()
  private var inHand: Set<String> = []
  /// Files kept in iCloud that are not here yet.
  private let cloud: Cloud
  /// What a file that is waited for is wanted for. A rename is heard and a
  /// file that came is seen by different parts, and each has its turn.
  private enum Wanted: Int, CaseIterable { case renamed, arrived, automatic }
  /// What is to be done with each file waited for, when it has come.
  private var awaited: [String: [Wanted: @MainActor () async -> Void]] = [:]
  /// The waiting itself, one for each file, to be stopped with its folder.
  private var waits: [String: Task<Void, Never>] = [:]
  /// When a card last said a file was waited for: a folder of them is one card.
  private var saidWaiting: ContinuousClock.Instant?
  private var watchedPlaces: [Automatic.Place: URL] = [:]
  private var automatic: [Automatic.Place: MonitoredFolderWatcher] = [:]

  /// Brings the window back, once there has been one.
  var showWindow: (() -> Void)?

  /// The last thing that went wrong, for the UI to show. Saving a preset or
  /// starting a watcher used to fail in silence, leaving the screen claiming
  /// everything had worked.
  @Published var lastError: String?

  /// Files put on the Convert screen by something other than a drop - a row in
  /// history asking to be run again. Cleared as soon as that screen takes them.
  @Published var pending: PendingConversion?
  /// Files opened from outside the window - the Dock icon, Open With. They are
  /// a drop that happened somewhere else, and the Convert screen takes them as
  /// one, adding to what is already there.
  @Published var opened: [URL] = []
  /// Folders dropped to be converted whole, waiting for their summary to be
  /// agreed to. The Convert screen shows them one at a time.
  @Published var droppedFolders: [DroppedFolder] = []
  /// The sidebar section on screen; the View menu's ⌘1…⌘7 set it.
  @Published var section: AppSection? = .process
  /// The preset being written, when the editor is up. It covers the whole
  /// window, so the window owns it rather than the Presets screen.
  @Published var presetEditor: PresetEditorRequest?
  /// What the window is called while the editor covers it: the preset's name.
  @Published var editorTitle: String?

  let coordinator: ProcessingCoordinator
  private let persistence: PersistenceManager
  private var watchers: [UUID: MonitoredFolderWatcher] = [:]
  private var memories: [UUID: RenameMemory] = [:]
  private let turns = Turns()
  private let handRenames = HandRenames()
  private let undoKey = UndoKey()
  private var keyWatch: Set<AnyCancellable> = []
  /// What was put back, and from what: done again, it is meant.
  private var putBack: [UInt64: String] = [:]

  /// Files Forge has just written. A watched folder that also receives the
  /// output would otherwise convert its own results forever.
  private var produced: Set<String> = []
  /// The same paths in the order they were written, so the oldest can go first.
  private var producedOrder: [String] = []
  private static let producedLimit = 512
  /// Folders Forge is filling: `name (Forge)`, written while a folder renamed
  /// in a watched one is converted. Whatever lands in them is Forge's own.
  private var producedFolders: Set<String> = []

  /// - Parameter persistence: where presets, folders and history live. Tests
  ///   pass a scratch store; anything else writing to the real one is a bug
  ///   that shows up as junk presets in somebody's app.
  /// - Parameter results: where the cards come up. Tests keep them off the
  ///   screen of whoever is running them.
  init(persistence: PersistenceManager = .shared, results: ResultCenter? = nil, help: HelpCenter? = nil, cloud: Cloud = .real) {
    defer {
      // The menu over a file changes its round controls in place: kept here.
      DoThisTo.keep = { [weak self] chosen in
        self?.settings.doThisTo = chosen
        self?.saveSettings()
      }
    }
    self.cloud = cloud
    self.results = results ?? ResultCenter()
    self.help = help ?? HelpCenter()
    let loaded = AppSettings.load()
    self.settings = loaded
    self.persistence = persistence
    let coordinator = ProcessingCoordinator(settings: loaded, persistence: persistence, cloud: cloud)
    self.coordinator = coordinator
    asks.preview = { file, preset, folder in try await coordinator.preview(file, with: preset, into: folder) }
    dragMenu.preview = asks.preview
    asks.cut = { [weak self] file in self?.cut(file) }
    running.ended = { [weak self] in Task { await self?.refreshHistory() } }
    running.heard = { [weak self] in self?.signs.hear($0) }
    let running = running
    Task { await running.listen(to: coordinator) }
    self.help.presets = { [weak self] in self?.presets ?? [] }
    self.help.choose = { [weak self] entry, file in self?.choose(entry, for: [file].compactMap { $0 }) ?? .copied }
    self.results.open = { [weak self] entry in self?.showHistory(at: entry) }
    self.results.isBeingUndone = { [weak self] in self?.undoing.contains($0) == true }
    self.results.style = loaded.resultStyle
    self.results.nearFileFallback = loaded.nearFileFallback
    self.results.whenNotchIsFree = { [weak self] then in self?.signs.whenNotchIsFree(then) ?? then() }
    self.results.$next.assign(to: &$nextUndo)
  }

  /// Load persisted state on launch; seed default presets on first run.
  private var readying: Task<Void, Never>?

  /// Asked for by the window and, with no window yet, by the lesson and by
  /// the menu bar's icon. Twice at once, the presets it begins with were
  /// written twice.
  func bootstrap() async {
    if let readying { return await readying.value }
    let task = Task { await getReady() }
    readying = task
    await task.value
    readying = nil
  }

  private func getReady() async {
    Claims.sweep(root: persistence.root)
    do {
      let loadedPresets = try await persistence.loadAllPresets()
      if loadedPresets.isEmpty {
        presets = Self.defaultPresets.enumerated().map { index, preset in
          var seeded = preset
          seeded.position = index
          return seeded
        }
        for preset in presets { try await persistence.savePreset(preset) }
      } else {
        let reworded = loadedPresets.map(Self.reworded).map(Self.narrowed)
        presets = Self.ordered(reworded)
        for (was, now) in zip(loadedPresets, reworded) where was.description != now.description || was.inputFormats != now.inputFormats {
          try await persistence.savePreset(now)
        }
      }
      let saved = try await persistence.loadMonitoredFolders()
      // The lesson's is not written down: read again, it was swept away.
      folders = saved + folders.filter { $0.id == Self.lessonID }
    } catch {
      report(error, doing: "loading your presets and folders")
    }

    await refreshHistory()
    for folder in folders where folder.isActive { startWatcher(folder) }
    startAutomatic()
    startDragMenu()
  }

  // MARK: - Presets

  func savePreset(_ preset: RulePreset) {
    if let index = presets.firstIndex(where: { $0.id == preset.id }) {
      presets[index] = preset
    } else {
      presets.append(preset)
    }
    presets = Self.ordered(presets)
    persist({ try await $0.savePreset(preset) }, doing: "saving “\(preset.name)”")
  }

  /// Add a preset from the gallery, under a new identity so installing the
  /// same one twice gives two, not a silent replacement of yours.
  func install(_ preset: RulePreset) {
    var copy = preset
    copy.id = UUID()
    copy.position = (presets.map(\.position).max() ?? 0) + 1
    savePreset(copy)
  }

  /// Turn a preset off without losing it.
  func setPreset(_ preset: RulePreset, enabled: Bool) {
    guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
    presets[index].isEnabled = enabled
    let updated = presets[index]
    persist({ try await $0.savePreset(updated) }, doing: "saving “\(preset.name)”")
  }

  /// The presets on offer anywhere a conversion is started.
  var usablePresets: [RulePreset] {
    presets.filter(\.isEnabled)
  }

  /// Move a preset one place, and write the new order down.
  func movePreset(_ preset: RulePreset, by offset: Int) {
    guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
    let target = index + offset
    guard presets.indices.contains(target) else { return }

    presets.swapAt(index, target)
    for (position, var preset) in presets.enumerated() {
      preset.position = position
      presets[position] = preset
      persist({ [preset] in try await $0.savePreset(preset) }, doing: "reordering your presets")
    }
  }

  /// By position, then by name for the ones that share one - which is every
  /// preset until somebody moves something.
  nonisolated static func ordered(_ presets: [RulePreset]) -> [RulePreset] {
    presets.sorted {
      $0.position == $1.position ? $0.name < $1.name : $0.position < $1.position
    }
  }

  func deletePreset(_ preset: RulePreset) {
    presets.removeAll { $0.id == preset.id }
    persist({ try await $0.deletePreset(id: preset.id) }, doing: "deleting “\(preset.name)”")

    // A folder watching with this preset would have gone on looking active and
    // done nothing at all with what landed in it, which is the worst of both.
    let orphaned = folders.filter { $0.ruleId == preset.id && $0.isActive }
    guard !orphaned.isEmpty else { return }

    for folder in orphaned {
      stopWatcher(folder)
      if let index = folders.firstIndex(where: { $0.id == folder.id }) {
        folders[index].isActive = false
      }
    }
    persistFolders()
    lastError = orphaned.count == 1
      ? "“\(orphaned[0].displayName)” was watching with “\(preset.name)”, so it has been switched off."
      : "\(orphaned.count) of your Folders were using “\(preset.name)”, so they have been switched off."
  }

  func duplicatePreset(_ preset: RulePreset) {
    savePreset(preset.duplicate())
  }

  /// Write presets to a file, so one of them — or the lot — can be kept or
  /// handed on. Sharing belongs to a preset rather than to the screen it sits
  /// on, so this takes whichever ones were asked for.
  func export(_ chosen: [RulePreset], to url: URL) {
    let doing = chosen.count == 1
      ? "exporting “\(chosen[0].name)”"
      : "exporting your presets"
    persist({ try await $0.export(chosen, to: url) }, doing: doing)
  }

  /// Read presets from a file, giving each a new identity so an import adds
  /// rather than silently replacing what is already there.
  func importPresets(from url: URL) {
    Task { [weak self] in
      do {
        let imported = (try await self?.persistence.importPresets(from: url) ?? []).map(\.withoutFilesOfItsOwn)
        guard let self else { return }
        // The same file imported twice used to leave two identical presets.
        for preset in imported where !Self.isAlreadyHere(preset, in: self.presets) {
          var copy = preset
          copy.id = UUID()
          self.savePreset(copy)
        }
      } catch {
        self?.report(error, doing: "importing presets")
      }
    }
  }

  /// A preset with this name that already does exactly the same.
  nonisolated static func isAlreadyHere(_ preset: RulePreset, in presets: [RulePreset]) -> Bool {
    presets.contains { $0.name == preset.name && $0.actions == preset.actions }
  }

  // MARK: - Folders

  func addFolder(
    url: URL, presetID: UUID, mode: DestinationMode, destination: URL?,
    subfolders: MonitoredFolder.Subfolders, converts: MonitoredFolder.Converts = .everything
  ) {
    var folder = MonitoredFolder(
      url: url,
      ruleId: presetID,
      destinationMode: mode,
      destinationURL: destination,
      isActive: true,
      subfolders: subfolders
    )
    folder.converts = converts
    if let why = whyNotWatch(folder) {
      lastError = why
      return
    }
    folders.append(folder)
    persistFolders()
    startWatcher(folder)
  }

  /// Why a folder cannot be added to those watched, before anything is made
  /// for it. Nil where nothing is in the way.
  func whyNotWatch(_ folder: MonitoredFolder) -> String? { inTheWay(of: folder)?.why }

  /// The watched folder in the way of watching this one, and why, in short
  /// sentences: nil where nothing is.
  func inTheWay(of folder: MonitoredFolder) -> (folder: MonitoredFolder, why: String)? {
    let url = folder.url
    // Two watchers on one folder convert everything twice, and the second copy
    // arrives named "photo 2.jpeg" with nothing to say where it came from.
    let path = url.standardizedFileURL.path
    if let same = folders.first(where: { $0.url.standardizedFileURL.path == path }) {
      return (same, "“\(url.lastPathComponent)” is already watched.")
    }
    let says = saysSomething
    if let covering = folders.first(where: { $0.hears(in: url, says: says) }) {
      return (covering, "“\(url.lastPathComponent)” is inside “\(covering.displayName)”, which watches its subfolders. "
        + "Everything in it would be converted twice.")
    }
    // And the other way round: one that is watched already, inside this one.
    return clashing(with: folder).map { ($0, clash(between: folder, and: $0)) }
  }

  func toggleFolder(_ folder: MonitoredFolder, active: Bool) {
    guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
    folders[index].isActive = active
    persistFolders()
    if active { startWatcher(folders[index]) } else { stopWatcher(folders[index]) }
  }

  /// The Desktop and the downloads, for the names that say what they want and
  /// for nothing else.
  func watchForNames() {
    for place in [FileManager.SearchPathDirectory.desktopDirectory, .downloadsDirectory] {
      guard let url = FileManager.default.urls(for: place, in: .userDomainMask).first,
            !folders.contains(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) else { continue }
      watchForNames(url)
    }
  }

  /// One folder watched for what names say, as Desktop and Downloads are: its
  /// settings are changed from there in the pane.
  /// - Returns: the folder, the one already watched there, or nil where it
  ///   could not be.
  @discardableResult
  func watchForNames(_ url: URL) -> MonitoredFolder? {
    let path = url.standardizedFileURL.path
    let same = { (folder: MonitoredFolder) in folder.url.standardizedFileURL.path == path }
    if let watched = folders.first(where: same) { return watched }
    addFolder(
      url: url, presetID: Self.noPreset, mode: Automatic.mode(for: settings),
      destination: settings.createBackupBeforeOverwrite ? nil : url, subfolders: MonitoredFolder.When.nameAsks.off, converts: .renamedOrPlaced
    )
    return folders.first(where: same)
  }

  /// A folder answering otherwise, from the pane. A watcher is told what to
  /// make and where when it begins: it begins again for those.
  func replaceFolder(_ folder: MonitoredFolder, with changed: MonitoredFolder) {
    let before = folders.first { $0.id == folder.id }
    change(folder) { $0 = changed }
    guard let before, let now = folders.first(where: { $0.id == folder.id }), now.isActive,
          now.ruleId != before.ruleId || now.destinationMode != before.destinationMode || now.destinationURL != before.destinationURL
    else { return }
    stopWatcher(now)
    startWatcher(now)
  }

  var watchesForNames: Bool {
    [FileManager.SearchPathDirectory.desktopDirectory, .downloadsDirectory].allSatisfy { place in
      guard let url = FileManager.default.urls(for: place, in: .userDomainMask).first else { return true }
      return folders.contains { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }
    }
  }

  /// A folder that does what names say and nothing of its own.
  nonisolated static let noPreset = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

  /// Whether a folder's name says what it wants, by the presets there are now.
  private var saysSomething: @Sendable (String) -> Bool {
    let presets = presets
    return { Arrival.says(folderNamed: $0, presets: presets) }
  }


  /// Why a folder may not be changed so, where it may not: watching other
  /// subfolders, it would take in another watched folder. The pane says it
  /// beside the question, before it is tried.
  func whyNot(_ folder: MonitoredFolder, becoming changed: MonitoredFolder) -> String? {
    changed.subfolders == folder.subfolders ? nil : clash(of: changed)
  }

  /// Why a folder cannot be watched as it is: another watched folder is
  /// inside it, and would be converted twice. Nil where nothing is in the way.
  func clash(of folder: MonitoredFolder) -> String? {
    clashing(with: folder).map { clash(between: folder, and: $0) }
  }

  private func clashing(with folder: MonitoredFolder) -> MonitoredFolder? {
    let says = saysSomething
    return folders.first { $0.id != folder.id && folder.hears(in: $0.url, says: says) }
  }

  private func clash(between folder: MonitoredFolder, and inside: MonitoredFolder) -> String {
    "“\(inside.displayName)” is watched too, inside “\(folder.displayName)”. "
      + "With those subfolders watched, everything in it would be converted twice."
  }

  /// A watcher is told which names say something when it begins. A preset's
  /// word made, changed or taken away since: the folders are watched again,
  /// or `Trip_web` would go unheard until Forge was opened the next time.
  private func hearNames(since before: [RulePreset]) {
    guard Set(before.compactMap(\.triggerWord)) != Set(presets.compactMap(\.triggerWord)) else { return }
    for folder in folders where folder.isActive && watchers[folder.id] != nil {
      stopWatcher(folder)
      startWatcher(folder)
    }
  }

  /// Written as changed, unless it would take in another folder. Which
  /// subfolders and when can each bring the other with them: only what is
  /// put into a named subfolder has the named ones watched. A watcher told
  /// other subfolders begins again; when is asked as each file arrives.
  private func change(_ folder: MonitoredFolder, _ edit: (inout MonitoredFolder) -> Void) {
    guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
    var changed = folders[index]
    edit(&changed)
    guard changed != folders[index] else { return }
    let watchesOthers = changed.subfolders != folders[index].subfolders
    if let why = whyNot(folders[index], becoming: changed) {
      lastError = why
      return
    }
    folders[index] = changed
    persistFolders()
    // The watcher was told which subfolders when it began: begun again.
    guard watchesOthers, changed.isActive else { return }
    stopWatcher(changed)
    startWatcher(changed)
  }

  func deleteFolders(at offsets: IndexSet) {
    for index in offsets { stopWatcher(folders[index]) }
    folders.remove(atOffsets: offsets)
    persistFolders()
  }

  /// Whether a preset targets something this machine cannot write - an
  /// "Audio to MP3" preset saved by an older version, for one, since
  /// AVFoundation has no MP3 encoder.
  func canDeliver(_ preset: RulePreset) -> Bool {
    guard let format = preset.targetFormat else { return true }
    return FormatCatalog.isWritableImage(format)
      || FormatCatalog.audioFormatID(for: format) != nil
      || FormatCatalog.isWritableVideo(format)
      || FormatCatalog.isWritableModel(format)
      || DocumentText.canWrite(format)
      // A tool the user installed writes it - the default Audio to MP3 preset
      // goes to ffmpeg, and warning that this Mac cannot write MP3 was false.
      || ExternalBridge.canWrite(format)
  }

  func presetName(for id: UUID) -> String {
    if id == Self.noPreset { return "What the name says" }
    return presets.first { $0.id == id }?.name ?? "Unknown preset"
  }

  // MARK: - Trying it out

  private static let lessonID = UUID(uuidString: "00000000-0000-0000-0000-00000000F0F0")!

  /// Where the folder to try things in is made. Nothing has to be allowed there.
  var lessonRoot: URL { persistence.root }

  /// Watched for as long as it lasts, and forgotten with it.
  func startLesson(in url: URL) {
    endLesson()
    var folder = MonitoredFolder(url: url, ruleId: Self.noPreset, destinationMode: Automatic.mode(for: settings), destinationURL: settings.createBackupBeforeOverwrite ? nil : url)
    folder.id = Self.lessonID
    folder.onlyWhenRenamed = true
    folders.append(folder)
    startWatcher(folder)
  }

  func endLesson() {
    guard let folder = folders.first(where: { $0.id == Self.lessonID }) else { return }
    stopWatcher(folder)
    folders.removeAll { $0.id == Self.lessonID }
  }

  private func persistFolders() {
    let snapshot = folders.filter { $0.id != Self.lessonID }
    persist({ try await $0.saveMonitoredFolders(snapshot) }, doing: "saving Folders")
  }

  /// Run a conversion started from the menu bar, where there is no progress to
  /// show, so the notification is the whole report.
  func convertFromMenuBar(_ urls: [URL], with preset: RulePreset, into folder: URL) {
    let files = urls.compactMap { try? ProcessableFile(url: $0) }
    guard !files.isEmpty else {
      lastError = "None of those files is one Forge can open."
      return
    }
    // Some of them, rather than none, used to disappear without a word.
    if files.count < urls.count {
      // Compared the way ProcessableFile stores its URL: absolute and
      // standardised, or a relative path that opened fine is listed as missed.
      let opened = Set(files.map(\.url))
      let missed = urls.filter { !opened.contains($0.absoluteURL.standardizedFileURL) }
      lastError = BatchViewModel.describe(missed)
    }

    Task { [weak self] in
      guard let self else { return }
      let limit = await self.coordinator.maxConcurrentNative
      let report = await Batch.run(
        files,
        preset: preset.from(.convert),
        mode: .copyTo,
        destination: folder,
        limit: limit,
        coordinator: self.coordinator
      ) { event in
        guard case .finished(_, let status, _, let outputs, let reason) = event else { return }
        Task { @MainActor in
          outputs.forEach(self.remember)
          // A conversion started from the menu bar that fails has no row to
          // turn red. It said nothing unless notifications were on.
          if status == .failed, let reason { self.lastError = reason }
        }
      }

      await self.refreshHistory()
      if self.settings.notifyWhenFinished {
        await Notifier.batchFinished(converted: report.converted, failed: report.failed)
      }
    }
  }

  // MARK: - Running something from history

  /// Keep a one-off conversion as a preset.
  ///
  /// Saved through the ordinary path, so what comes out is a preset like any
  /// other: editable, exportable, and eventually publishable to the Gallery.
  func savePreset(from entry: ProcessingHistory) {
    guard var preset = entry.savedPreset else {
      lastError = "That run was recorded before Forge kept the steps, so there is nothing to save."
      return
    }
    preset.position = (presets.map(\.position).max() ?? 0) + 1
    // A run that was not a saved preset - the command line, a batch set up by
    // hand - has no name worth keeping: "command line (from history)". It is
    // named for what it does: "PNG → JPEG, 400 × 300, Q70".
    if !presets.contains(where: { $0.id == entry.ruleId }) {
      preset.name = ProcessingHistory.describedName(for: entry.fileURL, actions: preset.actions)
    }
    savePreset(preset)
    // And shown: nothing on the History screen changed, so there was no way
    // to tell it had been saved.
    section = .presets
  }

  func open(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    opened += urls
    // A file handed over with the window closed has nowhere to be seen.
    let isShown = NSApp?.windows.contains { $0.isVisible && $0.identifier?.rawValue == MenuBarView.windowID } ?? true
    if !isShown { showWindow?() }
  }

  /// Run the same chain on the same files.
  ///
  /// The originals may have moved, been renamed or been converted in place
  /// since. What is still there is run; what is gone is named rather than
  /// skipped in silence.
  /// The folder a file was converted as part of, again, as it is now: new
  /// files and all, and the same summary to agree to first.
  func rerunFolder(_ entry: ProcessingHistory) {
    guard let run = entry.folder else { return }
    guard FileManager.default.fileExists(atPath: run.root.path) else {
      lastError = "\(run.root.lastPathComponent) is no longer where it was, so it cannot be converted again."
      return
    }
    droppedFolders.append(DroppedFolder(root: run.root, preset: run.presetId.flatMap { id in presets.first { $0.id == id } }))
  }

  func rerun(_ entry: ProcessingHistory) { rerun([entry]) }

  /// A row of History run again as it was run: a dropped folder as the
  /// folder, its subfolders kept and new files in; files as the same files.
  /// History's pill and its menu both ask this.
  func runAgain(_ entries: [ProcessingHistory]) {
    guard let newest = entries.first else { return }
    if newest.folder != nil { rerunFolder(newest) } else { rerun(entries) }
  }

  /// Files converted together, together again: the newest one's chain, on
  /// all of their originals.
  func rerun(_ entries: [ProcessingHistory]) {
    guard let entry = entries.first, let preset = entry.rerunPreset else {
      lastError = "That run was recorded before Forge kept the steps, so it cannot be repeated."
      return
    }

    let sources = Self.split(entries.map(\.fileURL))
    if let missing = Self.describeMissing(sources.missing) { lastError = missing }
    guard !sources.here.isEmpty else { return }

    // A conversion with no folder recorded replaced its original, so repeating
    // it means replacing again - which the Convert screen asks about. Where a
    // folder was recorded the copy is repeated, never the move: removing an
    // original a second time is not something to infer from a row.
    pending = PendingConversion(
      files: sources.here,
      preset: preset,
      destination: entry.destinationFolder,
      mode: entry.destinationFolder == nil ? .overwrite : .copyTo
    )
  }

  /// Run the same chain on files chosen now. Nothing stale can be in it, so
  /// there is nothing to check.
  func reapply(_ entry: ProcessingHistory, to urls: [URL]) {
    guard let preset = entry.rerunPreset else {
      lastError = "That run was recorded before Forge kept the steps, so it cannot be repeated."
      return
    }
    guard !urls.isEmpty else { return }
    pending = PendingConversion(
      files: urls,
      preset: preset,
      destination: entry.destinationFolder,
      mode: .copyTo
    )
  }

  /// Which of these files are still where they were.
  nonisolated static func split(_ urls: [URL]) -> (here: [URL], missing: [URL]) {
    var here: [URL] = []
    var missing: [URL] = []
    for url in urls {
      if FileManager.default.fileExists(atPath: url.path) { here.append(url) } else { missing.append(url) }
    }
    return (here, missing)
  }

  /// The ones that are gone, named. "Some files were skipped" is not something
  /// anybody can act on.
  nonisolated static func describeMissing(_ urls: [URL]) -> String? {
    guard !urls.isEmpty else { return nil }
    if urls.count == 1 {
      return "\(urls[0].lastPathComponent) is not where it was, so it was left out."
    }
    let names = urls.prefix(3).map(\.lastPathComponent).joined(separator: ", ")
    let rest = urls.count > 3 ? " and \(urls.count - 3) more" : ""
    return "\(names)\(rest) are not where they were, so they were left out."
  }

  // MARK: - History

  /// Where what an undo takes away goes. The Trash, but for tests: theirs is
  /// somebody's.
  var discard: Undo.Discard = Undo.trash
  /// The row that ⌘Z would put back next, for History and the menu bar to say.
  @Published private(set) var nextUndo: UUID?

  /// ⌘Z: the last thing done without being asked is put back, and at the next
  /// press the one before it. Only what was done since Forge was opened.
  @discardableResult
  func undoLast() -> Bool { results.undoLast() }

  /// The row of History a card that was clicked is about, for History to
  /// show and select. Nil where the card had none.
  @Published var historyFocus: UUID?

  /// From a card that was clicked: at its row, where it has one.
  func showHistory(at entry: UUID? = nil) {
    // The editor covers the window, and is not left without being asked: a
    // row asked for now would be shown, out of nowhere, much later.
    historyFocus = presetEditor == nil ? entry : nil
    if presetEditor == nil { section = .history }
    NSApp?.activate(ignoringOtherApps: true)
    showWindow?()
  }

  /// The card for something done without being asked. Its button and ⌘Z put
  /// it back the same way.
  private func card(for entry: ProcessingHistory, before: Int64) -> ResultCard? {
    guard let output = entry.outputURL else { return nil }
    return ResultCard(
      title: output.lastPathComponent, file: output, before: before, after: Self.size(of: output),
      isSomethingElse: entry.isSomethingElse == true, entry: entry.id, source: entry.fileURL,
      // Asked first: what is no longer there to put back is passed over by
      // the key, and not complained about.
      isPossible: { Undo.isPossible(for: entry) },
      undo: { [weak self] in
        guard let self else { return false }
        // Gone wrong, it is said on its card; with no card up, in the window.
        return self.undo(entry, discard: self.discard) { [weak self] error in
          guard let self, !self.results.undoFailed(entry: entry.id, reason: error.localizedDescription) else { return }
          self.report(error, doing: "undoing “\(entry.fileURL.lastPathComponent)”")
        }
      }
    )
  }

  /// Put a past conversion back the way it was before it.
  @discardableResult
  func undo(_ entry: ProcessingHistory, discard: Undo.Discard = Undo.trash) -> Bool {
    undo(entry, discard: discard) { [weak self] error in self?.report(error, doing: "undoing “\(entry.fileURL.lastPathComponent)”") }
  }

  /// - Parameter failed: told what went wrong, where something did.
  private func undo(_ entry: ProcessingHistory, discard: Undo.Discard, failed: (Error) -> Void) -> Bool {
    // Its row's Undo is putting it back: a second one would trash what that
    // one just put back.
    guard !undoing.contains(entry.id) else { return false }
    // Before it lands: to a watched folder an original put back is a file
    // arriving, whose name still asks for what was just undone. Only while it
    // lands: kept for good, the same name typed again was never heard (#87).
    rememberWhileItLands(entry.fileURL)
    let outcome: Undo.Outcome
    do {
      outcome = try Undo.run(entry, discard: discard)
      outcome.restored.map(rememberWhileItLands)
    } catch {
      failed(error)
      return false
    }
    results.wasUndone(entry: entry.id)
    Task { [weak self] in
      do { try await self?.persistence.markUndone(entry.id, record: outcome.record) } catch { self?.report(error, doing: "updating history") }
      await self?.refreshHistory()
    }
    return true
  }

  /// The rows of a row's Undo still being put back, for it to say so.
  @Published private(set) var undoing: Set<UUID> = []

  /// Undo on a row of History: every file of it put back away from the main
  /// thread, each remembered just before it lands; History written once when
  /// all are back. What cannot be put back is said, and the rest go.
  @discardableResult
  func undo(_ entries: [ProcessingHistory]) -> Task<Void, Never> {
    let entries = entries.filter { !undoing.contains($0.id) }
    undoing.formUnion(entries.map(\.id))
    let discard = self.discard
    return Task { [weak self] in
      var undone: [UUID] = [], records: [UUID: Undone] = [:]
      for entry in entries {
        self?.rememberWhileItLands(entry.fileURL)
        let outcome = await Task.detached(priority: .userInitiated) { Result { try Undo.run(entry, discard: discard) } }.value
        guard let self else { return }
        switch outcome {
        case .success(let done):
          done.restored.map(self.rememberWhileItLands)
          self.results.wasUndone(entry: entry.id)
          undone.append(entry.id)
          records[entry.id] = done.record
        case .failure(let error):
          self.report(error, doing: "undoing “\(entry.fileURL.lastPathComponent)”")
        }
      }
      guard let self else { return }
      do { try await self.persistence.markUndone(undone, records: records) } catch { self.report(error, doing: "updating history") }
      await self.refreshHistory()
      self.undoing.subtract(entries.map(\.id))
    }
  }

  /// Redo on an undone row: what its Undo took away, back where it was, away
  /// from the main thread. Not while the row is still being put back, and
  /// only for rows whose Undo said where everything went.
  /// - Returns: the rows done again.
  @discardableResult
  func redo(_ entries: [ProcessingHistory]) -> Task<[UUID], Never> {
    let entries = entries.filter { !undoing.contains($0.id) && $0.undoneTo != nil }
    undoing.formUnion(entries.map(\.id))
    let discard = self.discard
    return Task { [weak self] in
      var redone: [UUID] = []
      for entry in entries {
        // Back in a watched folder, what Forge made is not a file arriving.
        entry.undoneTo?.trashed.forEach { self?.rememberWhileItLands($0.from) }
        let outcome = await Task.detached(priority: .userInitiated) { Result { try Redo.run(entry, discard: discard) } }.value
        guard let self else { return redone }
        switch outcome {
        case .success: redone.append(entry.id)
        case .failure(let error): self.report(error, doing: "redoing “\(entry.fileURL.lastPathComponent)”")
        }
      }
      guard let self else { return redone }
      if !redone.isEmpty {
        do { try await self.persistence.markRedone(redone) } catch { self.report(error, doing: "updating history") }
      }
      await self.refreshHistory()
      self.undoing.subtract(entries.map(\.id))
      return redone
    }
  }

  /// History by day and by row: worked out once for each history, and again
  /// when the day changes, for its titles.
  var historyDays: [HistoryDay] {
    let today = Calendar.current.startOfDay(for: Date())
    if let cache = daysCache, cache.today == today { return cache.days }
    let days = HistoryDay.days(of: history)
    daysCache = (today, days)
    return days
  }
  private var daysCache: (today: Date, days: [HistoryDay])?
  /// What `habits()` last worked out, and from what.
  var habitsCache: (key: HabitsKey, habits: [Habit])?

  func refreshHistory() async {
    do {
      let loaded = try await persistence.loadHistory()
      let sorted = await Task.detached(priority: .userInitiated) { loaded.sorted { $0.timestamp > $1.timestamp } }.value
      // Set only when something is new: every day and row is worked out
      // and drawn again after it.
      if sorted != history { history = sorted }
    } catch {
      report(error, doing: "loading history")
    }
  }

  func clearHistory() {
    history.removeAll()
    persist({ try await $0.clearHistory() }, doing: "clearing history")
  }

  // MARK: - Settings

  func saveSettings() {
    do {
      try settings.save()
    } catch {
      report(error, doing: "saving settings")
    }
    // The coordinator holds its own copy, so it has to be told.
    let snapshot = settings
    Task { await coordinator.update(settings: snapshot) }
    DockIcon.show(hidden: settings.hidesDockIcon)
    results.style = settings.resultStyle
    results.nearFileFallback = settings.nearFileFallback
    startAutomatic()
    startDragMenu()
  }

  // MARK: - In hand

  private func startDragMenu() {
    dragMenu.suggest = { [weak self] in self?.suggestions(for: $0) ?? [] }
    asks.suggest = dragMenu.suggest
    ResultHand.more = { [weak self] in self?.dragMenu.present($0) }
    dropZone.take = { [weak self] in self?.dragMenu.present($0) }
    notchZone.take = { [weak self] in self?.dragMenu.present($0, outOf: self?.notchZone.here()) }
    dragMenu.notch = settings.notchZone ? notchZone : nil
    dragMenu.answersKeys = isDragMenuOn
    dragMenu.keys = settings.dragMenuKeys
    dragMenu.trigger = settings.dragMenuTrigger
    dragMenu.ignored = Set(settings.dragMenuIgnored)
    dragMenu.convert = { [weak self] file, preset in try await self?.convertInHand(file, with: preset) ?? [] }
    dragMenu.cut = { [weak self] file in self?.cut(file) }
    dragMenu.failed = { [weak self] url, reason in
      Task { await self?.failedOutOfSight(url, ProcessingError.conversionFailed(reason: reason)) }
    }
    dragMenu.join = { [weak self] files, kind in
      guard let self else { throw CancellationError() }
      let made = try await self.coordinator.join(files, as: kind, origin: .menu)
      self.remember(made)
      Task { await self.refreshHistory() }
      return made
    }
    signs.place = settings.workSign
    notchSign.follow()
    isDragMenuOn || settings.notchZone ? dragMenu.start() : dragMenu.stop()
  }

  /// Lent for the lesson: nothing is written down, and nothing is to be put back.
  private var isDragMenuLent = false
  var isDragMenuOn: Bool { settings.dragMenu || isDragMenuLent }

  func lendDragMenu(_ isLent: Bool) {
    guard isDragMenuLent != isLent else { return }
    isDragMenuLent = isLent
    startDragMenu()
  }

  func suggestions(for files: [ProcessableFile]) -> [RulePreset] {
    Suggestions.presets(for: files, from: presets, chosen: settings.menuPresets, history: history)
  }

  /// Open a window to cut this file in.
  func cut(_ file: ProcessableFile) {
    cuts.open(file) { [weak self] file, preset in try await self?.convertInHand(file, with: preset) ?? [] }
  }

  /// From the Finder's menu: as many windows as there are files to cut.
  func cut(_ urls: [URL]) {
    let files = urls.compactMap { try? ProcessableFile(url: $0) }.filter { CutModel(file: $0) != nil }
    if files.isEmpty { lastError = "Forge cannot cut any of these files." }
    files.prefix(Self.mostWindows).forEach(cut)
  }

  private static let mostWindows = 8

  /// Beside the original, which stays. From a menu over the file: the one
  /// that comes up in somebody's hand, or the Finder's, which opens a cut.
  private func convertInHand(_ file: ProcessableFile, with preset: RulePreset) async throws -> [URL] {
    defer { Task { await refreshHistory() } }
    let progress = AskSession.progress
    let entry = try await coordinator.processFile(
      file, with: preset.from(.menu), destinationMode: .copyTo, destinationURL: file.url.deletingLastPathComponent()
    ) { progress?($0) }
    entry.outputs.forEach(remember)
    return entry.outputs
  }

  // MARK: - Without being asked

  /// ⌘Z in the Finder is Forge's while a card that can be put back is up, and
  /// the Finder's again as soon as it is not. Anywhere else it is never taken:
  /// there it is somebody's typing.
  private func followUndoKey(front: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
    undoKey.follow(cardUp: results.hasCardToUndo, front: front)
  }

  private func startUndoKey() {
    guard keyWatch.isEmpty else { return }
    // From the Finder: the card it says it undoes, never one closed or never shown.
    undoKey.pressed = { [weak self] in self?.results.undoShown() }
    undoKey.changed = { [weak self] in self?.followUndoKey() }
    // Told before it changes: looked at once it has.
    results.objectWillChange.sink { [weak self] _ in Task { @MainActor in self?.followUndoKey() } }.store(in: &keyWatch)
    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
      .sink { [weak self] note in
        // The one named in the notice: asked of the system, it can still be the app before.
        let front = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        Task { @MainActor in self?.followUndoKey(front: front) }
      }.store(in: &keyWatch)
  }

  /// Start what is allowed and stop what is not.
  func startAutomatic() {
    startUndoKey()
    if settings.lighterClipboard {
      clipboard.start { [weak self] made in
        self?.results.show(ResultCard(
          title: "Copied picture", file: made.file, before: made.before, after: made.after,
          isPossible: { self?.clipboard.canUndo(made) ?? false },
          undo: { self?.clipboard.undo(made) ?? false },
          gone: { self?.clipboard.discard(made) }
        ))
      } failed: { [weak self] error in
        self?.results.show(ResultCard(
          title: "Copied picture", file: URL(fileURLWithPath: "/dev/null"), before: 0, after: 0,
          note: "Couldn't compress it", failure: error.localizedDescription, hasUndo: false, undo: { false }
        ))
      }
    } else {
      clipboard.stop()
    }

    if settings.convertsRenames {
      handRenames.start { [weak self] url, before in Task { await self?.renamedByHand(url, before: before) } }
    } else {
      handRenames.stop()
    }

    for place in Automatic.Place.allCases {
      guard place.isWanted(settings) else {
        automatic.removeValue(forKey: place)?.stop()
        continue
      }
      // Where captures go can be changed while Forge is open.
      if watchedPlaces[place] != place.folder { automatic.removeValue(forKey: place)?.stop() }
      guard automatic[place] == nil else { continue }
      watchedPlaces[place] = place.folder
      let watcher = MonitoredFolderWatcher()
      let folder = MonitoredFolder(url: place.folder, ruleId: UUID(), destinationMode: .copyTo)
      automatic[place] = watcher
      watcher.start(folder: folder, begun: { [weak self] error in
        guard let error else { return }
        Task { @MainActor in
          guard let self, self.automatic[place] === watcher else { return }
          self.automatic[place] = nil
          self.report(error, doing: "watching “\(folder.displayName)”")
        }
      }) { [weak self] url in await self?.takeAutomatically(url, in: place) }
    }
  }

  /// Given another extension in the Finder. In a watched folder that is the
  /// folder's to hear.
  func renamedByHand(_ url: URL, before: String) async {
    let says = saysSomething
    let isWatched = folders.contains { $0.isActive && $0.covers(url, says: says) }
    // Given that name by Forge a moment ago: no rename by hand to be heard.
    guard !wroteThis(url) else { return }
    guard isHere(url, for: .renamed, again: { [weak self] in await self?.renamedByHand(url, before: before) }) else { return }
    if !isWatched, NameTokens.asksHelp(url.lastPathComponent, before: before) { return showHelp(for: url, before: before) }
    guard let meaning = await Task.detached(operation: { Retype.meant(by: url, before: before) }).value else { return }
    let job: Retype
    switch meaning {
    case .stay(let stay): return keep(url, as: stay)
    // Spelt right, it is the folder's; a slip the folder would not have known.
    case .become(let become) where isWatched && become.to.lowercased() == url.pathExtension.lowercased(): return
    case .become(let become): job = become
    }
    let before = Self.size(of: url)
    do {
      let entry = try await turns.take(of: settings.maxConcurrentNative) { [weak self] in
        try await self?.becomes(url, job, origin: .automatic(.renames))
      }
      await refreshHistory()
      guard let entry, let card = card(for: entry, before: before) else { return }
      results.show(card)
    } catch is CancellationError {
      await refreshHistory()
    } catch {
      await failedOutOfSight(url, error)
    }
  }

  private static func size(of file: URL) -> Int64 {
    ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int64) ?? 0
  }

  /// Nothing that name could mean: the file is given back the one that was true.
  /// Whoever insists is left to it.
  private func keep(_ url: URL, as job: Retype) {
    let number = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? UInt64
    if let number, putBack[number] == job.to.lowercased() { return }
    do {
      let file = try job.putBack(url)
      if let number { putBack[number] = job.to.lowercased() }
      memories.values.forEach { $0.know(file) }
      remember(file)
      NSSound.beep()
      results.show(ResultCard(
        title: "Kept as \(file.lastPathComponent)", file: file, before: 0, after: 0, note: job.whyNot,
        isPossible: { FileManager.default.fileExists(atPath: file.path) && !FileManager.default.fileExists(atPath: url.path) },
        undo: { (try? FileManager.default.moveItem(at: file, to: url)) != nil }
      ))
    } catch {
      Task { await failedOutOfSight(url, error) }
    }
  }

  /// Where it is, as whoever renamed it there expects.
  private func becomes(_ url: URL, _ job: Retype, origin: HistoryOrigin, puttingBack: (URL) -> Void = { _ in }) async throws -> ProcessingHistory? {
    // Its turn may have been a while coming, and it may be called something else.
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let file = try job.putBack(url)
    puttingBack(file)
    remember(file)
    let snapshot = settings
    await coordinator.update(settings: snapshot)
    let entry = try await coordinator.processFile(
      try ProcessableFile(url: file), with: job.preset.from(origin),
      destinationMode: Automatic.mode(for: snapshot), destinationURL: file.deletingLastPathComponent()
    ) { _ in }
    entry.outputs.forEach(remember)
    return entry
  }

  /// Whether a file is on this Mac. One kept in iCloud that is not is asked
  /// for and left exactly as it is, name and all; a card says it is waited
  /// for, and it is taken up again when it has come.
  private func isHere(_ url: URL, for wanted: Wanted, again: @escaping @MainActor () async -> Void) -> Bool {
    guard cloud.isAway(url) else { return true }
    let path = url.standardizedFileURL.path
    // Each thing it is wanted for once, however often it is told of.
    awaited[path, default: [:]][wanted] = again
    guard waits[path] == nil else { return false }
    // ponytail: a look a second for each file waited for. One look for all
    // of them if a folder of thousands is ever felt.
    waits[path] = Task { [cloud] in
      let came = await cloud.whenHere(url) { [weak self] line in await self?.sayWaitedFor(url, line) }
      let turns = awaited.removeValue(forKey: path) ?? [:]
      waits[path] = nil
      guard came else { return }
      for wanted in Wanted.allCases { await turns[wanted]?() }
    }
    return false
  }

  /// A folder of files that are away is one card, with how many more there
  /// are: said again only after as long as a file is asked for again.
  private func sayWaitedFor(_ url: URL, _ line: String) {
    let now = ContinuousClock.now
    if let saidWaiting, now - saidWaiting < cloud.retry { return }
    saidWaiting = now
    let others = waits.count - 1
    results.show(unanswered(url, lines: others > 0 ? [line, Cloud.more(others)] : [line]))
  }

  /// A folder that is no longer watched no longer waits for what is in it.
  private func stopWaiting(under root: URL) {
    let root = root.standardizedFileURL.path + "/"
    for (path, wait) in waits where path.hasPrefix(root) {
      wait.cancel()
      waits[path] = nil
      awaited[path] = nil
    }
  }

  private func takeAutomatically(_ url: URL, in place: Automatic.Place) async {
    guard isHere(url, for: .automatic, again: { [weak self] in await self?.takeAutomatically(url, in: place) }) else { return }
    let path = url.standardizedFileURL.path
    guard inHand.insert(path).inserted else { return }
    defer { inHand.remove(path) }
    guard !wroteThis(url), !isSpokenFor(url), let file = try? ProcessableFile(url: url),
          let preset = await Automatic.preset(for: file, in: place, settings: settings) else { return }
    await convertWhereItIs(file, with: preset.from(.automatic(place.errand)))
  }

  /// Where it is, with a card that puts it back.
  private func convertWhereItIs(_ file: ProcessableFile, with preset: RulePreset) async {
    let url = file.url
    // The same answer about backups here and there, or an original could be
    // replaced by somebody who thinks it is kept.
    let snapshot = settings
    await coordinator.update(settings: snapshot)
    do {
      let entry = try await coordinator.processFile(
        file, with: preset, destinationMode: Automatic.mode(for: snapshot), destinationURL: url.deletingLastPathComponent()
      ) { _ in }
      entry.outputs.forEach(remember)
      await refreshHistory()
      guard let card = card(for: entry, before: file.fileSize) else { return }
      results.show(card)
    } catch ProcessingError.leftAlone {
      await refreshHistory()
    } catch is CancellationError {
      await refreshHistory()
    } catch {
      await failedOutOfSight(url, error)
    }
  }

  /// A folder somebody set up, or a word in the name, says what happens to it.
  func isSpokenFor(_ url: URL) -> Bool {
    let says = saysSomething
    return folders.contains { folder in
      guard folder.isActive, folder.covers(url, says: says) else { return false }
      return Arrival.of(
        url, folderPreset: presets.first { $0.id == folder.ruleId }, presets: presets, onlyWhenRenamed: folder.onlyWhenRenamed,
        namesAsk: folder.namesAsk, namedSubfoldersAsk: folder.namedSubfoldersAsk, in: PathWords(file: url, root: folder.url)
      ) != .leave
    }
  }

  // MARK: - Watchers

  private func startWatcher(_ folder: MonitoredFolder) {
    guard watchers[folder.id] == nil else { return }
    let watcher = MonitoredFolderWatcher()
    let memory = RenameMemory()
    watchers[folder.id] = watcher
    memories[folder.id] = memory
    // The names that say something are the ones there are presets for now:
    // when a preset's word changes, watching begins again (`hearNames`).
    let says = saysSomething
    watcher.start(
      folder: folder,
      onGone: { [weak self] in Task { @MainActor in self?.stoppedWatching(folder) } },
      takesWhole: Arrival.wholeFolders(presets: presets, memory: memory),
      says: says,
      begun: { [weak self] error in
        guard let error else { return memory.remember(folder, says: says) }
        Task { @MainActor in
          guard let self, self.watchers[folder.id] === watcher else { return }
          self.couldNotWatch(folder, error)
        }
      }
    ) { [weak self] url in
      await self?.processIncoming(url, folder: folder)
    }
  }

  /// A folder that shows as active but is not being watched is worse than an
  /// error message, so say so and turn it back off.
  private func couldNotWatch(_ folder: MonitoredFolder, _ error: Error) {
    stopWatcher(folder)
    report(error, doing: "watching “\(folder.displayName)”")
    if let index = folders.firstIndex(where: { $0.id == folder.id }) {
      folders[index].isActive = false
    }
  }

  /// The folder was moved or deleted. It went on showing as watched, and
  /// nothing said that nothing would arrive in it again.
  private func stoppedWatching(_ folder: MonitoredFolder) {
    stopWatcher(folder)
    if let index = folders.firstIndex(where: { $0.id == folder.id }) {
      folders[index].isActive = false
    }
    lastError = "“\(folder.displayName)” was moved or deleted, so Forge has stopped watching it."
  }

  private func stopWatcher(_ folder: MonitoredFolder) {
    watchers[folder.id]?.stop()
    watchers[folder.id] = nil
    memories[folder.id] = nil
    stopWaiting(under: folder.url)
  }

  private func processIncoming(_ url: URL, folder: MonitoredFolder) async {
    if FolderPlan.isFolder(url) { return await processIncomingFolder(url, folder: folder) }
    // Before anything is read of it or remembered about it: what it was
    // called before is asked once, and is for the time it is here.
    guard isHere(url, for: .arrived, again: { [weak self] in await self?.processIncoming(url, folder: folder) }) else { return }
    // Known from now on even where Forge wrote it: it may be renamed next.
    let before = memories[folder.id]?.nameBefore(url)
    if let before, NameTokens.asksHelp(url.lastPathComponent, before: before) { return showHelp(for: url, before: before, in: folder) }
    if let before, let job = await Task.detached(operation: { Retype.wanted(of: url, before: before) }).value {
      return await retype(url, job, in: folder)
    }
    guard !wroteThis(url) else { return }
    await arrive(url, said: before == nil ? nil : await said(by: url.lastPathComponent, before: before), before: before, in: folder)
  }

  /// `_help` typed onto a name: the file has the name it had, and the words
  /// for that kind of file are shown. Nothing is done to it.
  private func showHelp(for url: URL, before: String, in folder: MonitoredFolder? = nil) {
    let place = url.deletingLastPathComponent().appendingPathComponent(before)
    // Never over a file that is called that already: then it keeps the name
    // it was given, and is helped all the same.
    guard !FileManager.default.fileExists(atPath: place.path), (try? FileManager.default.moveItem(at: url, to: place)) != nil else {
      return help.show(for: url)
    }
    // Called that by Forge: not a file that came, nor one somebody renamed.
    remember(place)
    if let folder { memories[folder.id]?.know(place) }
    help.show(for: place)
  }

  /// Where a word goes when it is copied. Tests keep it off the clipboard of
  /// whoever is running them.
  var copyWord: (WordEntry) -> Void = { _ = WordList.copy($0) }

  /// A click on a word in the list: done to those of the files it can be
  /// done to, and copied where there is none.
  func choose(_ entry: WordEntry, for files: [URL]) -> WordList.Outcome {
    let able = files.filter { url in
      // The Finder selects folders and disks too.
      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        && Vocabulary.preset(doing: entry, to: UTType(filenameExtension: url.pathExtension), presets: presets) != nil
    }
    guard !able.isEmpty else {
      copyWord(entry)
      return .copied
    }
    Task { for url in able { await apply(entry, to: url) } }
    return .done
  }

  /// A word from the list, done to a file where it is: what typing it onto
  /// the name would have done.
  func apply(_ entry: WordEntry, to url: URL) async {
    // One thing at a time to one file: clicked twice in a hurry it is done
    // once, and what watches the place it is in leaves it alone meanwhile.
    let path = url.standardizedFileURL.path
    guard inHand.insert(path).inserted else { return }
    defer { inHand.remove(path) }
    guard let file = try? ProcessableFile(url: url),
          let preset = Vocabulary.preset(doing: entry, to: file.fileType, presets: presets) else { return }
    remember(url)
    // ponytail: no origin. A word clicked in the list is none of the four
    // History has a square for; add one when it is wanted there.
    await convertWhereItIs(file, with: preset)
  }

  /// What a name just typed says, word by word. Off the main thread: finding
  /// the word a slip was meant to be is done by trying hundreds.
  private func said(by name: String, before: String?) async -> NameReport {
    let presets = presets
    return await Task.detached { NameReport(name, before: before, presets: presets) }.value
  }

  /// What is done about a file that has turned up in a watched folder, or
  /// been renamed there.
  /// - Parameter said: what was typed, where it has just been renamed.
  private func arrive(_ url: URL, said: NameReport?, before: String?, in folder: MonitoredFolder) async {
    // Asked of the folder as it is now: the watcher was handed a copy, and the
    // settings may have changed since.
    guard let folder = folders.first(where: { $0.id == folder.id }), folder.isActive else { return }
    let arrival = Arrival.of(
      url,
      folderPreset: presets.first { $0.id == folder.ruleId },
      presets: presets,
      onlyWhenRenamed: folder.onlyWhenRenamed,
      renamed: before != nil,
      said: said,
      namesAsk: folder.namesAsk,
      namedSubfoldersAsk: folder.namedSubfoldersAsk,
      // The watched folder and the ones inside it say what a dropped one would.
      in: PathWords(file: url, root: folder.url)
    )
    switch arrival {
    case .meant(let said): return await ask(about: url, said, before: before, in: folder)
    case .notUnderstood(let said):
      var card = unanswered(url, lines: said.lines)
      card.words = said.notes
      return results.show(card)
    case .run(let preset):
      // A density its DPI cannot give: left as it is, and it is said what
      // to write instead.
      if let why = await Self.densityRefused(url, by: preset) { return results.show(unanswered(url, lines: [why])) }
    case .leave, .ask: break
    }
    guard arrival != .leave, let file = try? ProcessableFile(url: url) else {
      return // nothing asked for, or not something Forge converts
    }

    let preset: RulePreset
    switch arrival {
    case .leave, .meant, .notUnderstood: return
    case .run(let chosen): preset = chosen
    case .ask(let request):
      asks.ask(request, from: folder.id, about: file) { [weak self] file, preset in
        // Where it goes is asked when it goes: the question may have been up
        // for minutes, and the folder switched off or pointed elsewhere since.
        guard let self, let now = self.folders.first(where: { $0.id == folder.id }), now.isActive else { return [] }
        var preset = preset
        preset.isAnswered = true
        return try await self.convertArrival(file, with: preset, in: now)
      }
      return
    }

    do {
      try await turns.take(of: settings.maxConcurrentNative) { [weak self] in _ = try await self?.convertArrival(file, with: preset, in: folder) }
    } catch is CancellationError {
      // nothing to say
    } catch ProcessingError.unreadableFormat, ProcessingError.unsupportedConversion, ProcessingError.unknownType,
            ProcessingError.leftAlone {
      // A watched folder receives whatever is dropped in it. Files the preset
      // cannot convert are recorded in history; interrupting the user for each
      // one is not useful.
    } catch {
      await failedOutOfSight(url, error)
    }

    await refreshHistory()
  }

  /// Why the density a name or a preset asks for is not one this picture
  /// can be brought to. Nil where it can, or where none is asked.
  nonisolated static func densityRefused(_ url: URL, by preset: RulePreset) async -> String? {
    // Asked of pictures: for a film in a folder that says `_1x` the word is
    // passed over, as any word for another kind of file is.
    guard UTType(filenameExtension: url.pathExtension).map(Tool.density(1).suits) ?? false else { return nil }
    for case .density(let times) in preset.inherited.tools + preset.actions.tools {
      do { _ = try Density.factor(dpi: ImageProcessor.dpi(of: url), to: times) } catch { return error.localizedDescription }
    }
    return nil
  }

  /// A conversion nobody was watching went wrong: said in the corner, where
  /// the eye is, and not in the main window, which is usually closed. It is
  /// in History too, where the card leads, at its row where there is one.
  private func failedOutOfSight(_ url: URL, _ error: Error, couldNot: String = "Couldn't convert") async {
    await refreshHistory()
    let path = url.standardizedFileURL.path, recently = Date().addingTimeInterval(-Self.failureWindow)
    let row = history.first { $0.status == .failed && $0.timestamp > recently && $0.fileURL.standardizedFileURL.path == path }
    results.show(ResultCard(
      title: url.lastPathComponent, file: url, before: 0, after: 0, note: couldNot, failure: error.localizedDescription,
      entry: row?.id, hasUndo: false, undo: { false }
    ))
  }

  /// How far back the row of a failure just heard of is looked for.
  private static let failureWindow: TimeInterval = 60

  /// A card about a file nothing was done to: what it says, and no Undo.
  private func unanswered(_ url: URL, lines: [String], choices: [ResultCard.Choice] = []) -> ResultCard {
    ResultCard(title: url.lastPathComponent, file: url, before: 0, after: 0, lines: lines, choices: choices, hasUndo: false, undo: { false })
  }

  /// A word typed with a slip in it. A long one that could only be one thing
  /// is put right and said; anything else is asked about, and nothing is done
  /// until it is answered.
  private func ask(about url: URL, _ said: NameReport, before: String?, in folder: MonitoredFolder) async {
    guard let question = said.question else { return }
    // The question waits, and the file may not: it is answered about this
    // one, and not about whatever is called that by then.
    let file = Self.number(of: url)
    if said.corrected != nil, let meant = question.meant.first {
      return await reword(url, file, question.word, as: meant, said, before: before, in: folder)
    }
    let uses = question.meant.map { meant in
      ResultCard.Choice(title: "Use \(WordMark.word(meant))") { [weak self] in
        Task { await self?.reword(url, file, question.word, as: meant, said, before: before, in: folder) }
      }
    }
    let leaves = ResultCard.Choice(title: "Leave it") { [weak self] in
      // Meant as it was written. What else the name says is done; that
      // nobody knows the word has been said, and twice is once too many.
      let left = said.leavingSlips
      guard !left.saysNothing, let self, isStill(url, file, in: folder) else { return }
      Task { await self.arrive(url, said: left, before: before, in: folder) }
    }
    results.show(unanswered(url, lines: [question.line], choices: uses + [leaves]))
  }

  /// The file is given the name with the word put right, and what that name
  /// says is done.
  private func reword(_ url: URL, _ file: UInt64?, _ word: String, as meant: String, _ said: NameReport, before: String?, in folder: MonitoredFolder) async {
    guard isStill(url, file, in: folder) else { return }
    let place = url.deletingLastPathComponent().appendingPathComponent(said.name(putting: meant, for: word))
    do {
      // Never over a file that is called that already.
      guard !FileManager.default.fileExists(atPath: place.path) else { throw CocoaError(.fileWriteFileExists) }
      try FileManager.default.moveItem(at: url, to: place)
    } catch {
      return await failedOutOfSight(url, error, couldNot: "Couldn't rename")
    }
    // Called that by Forge: the watcher is not to take it for a file that
    // came, or for one somebody renamed.
    remember(place)
    memories[folder.id]?.know(place)
    let now = await self.said(by: place.lastPathComponent, before: before).reading(word, as: meant)
    await arrive(place, said: now, before: before, in: folder)
  }

  /// Whether the file that was asked about is still there under that name,
  /// in a folder that is still watched.
  private func isStill(_ url: URL, _ file: UInt64?, in folder: MonitoredFolder) -> Bool {
    guard folders.contains(where: { $0.id == folder.id && $0.isActive }), let file else { return false }
    return Self.number(of: url) == file
  }

  /// What a file is on its disk, whatever it is called.
  private static func number(of url: URL) -> UInt64? {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? NSNumber)?.uint64Value
  }

  /// A folder given words in a watched folder: converted whole, the way one
  /// dropped on Forge is, without asking, the way a file renamed there is.
  private func processIncomingFolder(_ url: URL, folder: MonitoredFolder) async {
    let renamed = memories[folder.id]?.nameBefore(url) != nil
    guard !wroteThis(url), let folder = folders.first(where: { $0.id == folder.id }), folder.isActive,
          Arrival.takesWhole(url, presets: presets, onlyWhenRenamed: folder.onlyWhenRenamed, renamed: renamed, namesAsk: folder.namesAsk) else { return }
    let preset = presets.first { $0.id == folder.ruleId }
    // Into the folder's destination, or beside it where the folder has none
    // or it is the folder itself: next to the folder dropped, wherever it was.
    let isBeside = folder.destinationMode == .copyTo && folder.shownDestination == nil
    let into = preset == nil || folder.destinationMode == .overwrite || isBeside ? nil : folder.destinationURL
    do {
      let plan = try FolderPlan.make(url, preset: preset, presets: presets, into: into, wordsFrom: folder.url)
      guard plan.toConvert > 0 else { return }
      producedFolders.insert(plan.output.standardizedFileURL.path)
      _ = await convert(plan, presetId: preset?.id, origin: .folder(folder.url), shouldContinue: { true }, onFinished: {})
      memories[folder.id]?.know(plan.output)
    } catch {
      await failedOutOfSight(url, error)
    }
  }

  /// Given another extension, and to become what it says: where it is, as
  /// whoever renamed it there expects.
  private func retype(_ url: URL, _ job: Retype, in folder: MonitoredFolder) async {
    do {
      try await turns.take(of: settings.maxConcurrentNative) { [weak self] in try await self?.retypeNow(url, job, in: folder) }
    } catch is CancellationError {
      // nothing to say
    } catch {
      await failedOutOfSight(url, error)
    }
    await refreshHistory()
  }

  private func retypeNow(_ url: URL, _ job: Retype, in folder: MonitoredFolder) async throws {
    guard let folder = folders.first(where: { $0.id == folder.id }), folder.isActive else { return }
    let memory = memories[folder.id]
    try await becomes(url, job, origin: .folder(folder.url)) { memory?.know($0) }?.outputs.forEach { memory?.know($0) }
  }

  private func convertArrival(_ file: ProcessableFile, with preset: RulePreset, in folder: MonitoredFolder) async throws -> [URL] {
    // The same answer about backups here and there, or an original could be
    // replaced by somebody who thinks it is kept.
    let snapshot = settings
    await coordinator.update(settings: snapshot)
    // A folder watched for names was never asked how: it does what is safe now.
    let isForNames = folder.ruleId == Self.noPreset
    // Next to it is next to the file, in whichever subfolder it came to.
    let isBeside = isForNames || (folder.destinationMode == .copyTo && folder.shownDestination == nil)
    let entry = try await coordinator.processFile(
      file,
      with: preset.from(.folder(folder.url)),
      destinationMode: isForNames ? Automatic.mode(for: snapshot) : folder.destinationMode,
      destinationURL: isBeside ? file.url.deletingLastPathComponent() : folder.destinationURL
    ) { [progress = AskSession.progress] in progress?($0) }
    // Every file it wrote, not only the first: the second one lands in the
    // same watched folder and would be converted again.
    entry.outputs.forEach(remember)
    // Known by its name at once: renamed in the second the watcher takes to
    // come by, it was a file nobody had seen, and its word meant nothing.
    memories[folder.id].map { memory in entry.outputs.forEach(memory.know) }
    if var card = card(for: entry, before: file.fileSize) {
      // Asked for by its name, it is answered where the eye is. A folder that
      // converts whatever arrives says nothing for each file, and a question
      // has its own panel: both are put back by the key all the same.
      let said = preset.said ?? NameReport(file.fileName)
      let wasNamed = !preset.isAnswered && (preset.isTriggered(by: file.url) || !said.notes.isEmpty)
      card.lines = said.lines
      card.words = said.notes
      wasNamed ? results.show(card) : results.remember(card)
    }
    Task { await refreshHistory() }
    return entry.outputs
  }

  /// Remember a file Forge wrote, keeping the set from growing without bound.
  ///
  /// The oldest are forgotten, not all of them: emptying the set meant a file
  /// written a moment earlier stopped being recognised as Forge's own, and a
  /// watched folder would convert it again.
  /// Whether this is a file Forge wrote, which is how a watched folder that
  /// also receives the output avoids converting its own results.
  func wroteThis(_ url: URL) -> Bool {
    let path = url.standardizedFileURL.path
    return produced.contains(path) || producedFolders.contains { path == $0 || path.hasPrefix($0 + "/") }
  }

  /// How long an original put back is taken for Forge's own: its arrival is
  /// heard within it. Tests shorten it.
  // ponytail: a fixed wait, not a match on the event; a rename typed again
  // within it is still passed over.
  var putBackLands: UInt64 = 5_000_000_000

  private func rememberWhileItLands(_ url: URL) {
    remember(url)
    let path = url.standardizedFileURL.path, wait = putBackLands
    Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: wait)
      self?.produced.remove(path)
      self?.producedOrder.removeAll { $0 == path }
    }
  }

  func remember(_ url: URL) {
    let path = url.standardizedFileURL.path
    guard !produced.contains(path) else { return }

    if producedOrder.count >= Self.producedLimit {
      let forget = producedOrder.removeFirst()
      produced.remove(forget)
    }
    produced.insert(path)
    producedOrder.append(path)
  }


  // MARK: - Errors

  private func persist(
    _ work: @escaping (PersistenceManager) async throws -> Void,
    doing action: String
  ) {
    let persistence = self.persistence
    Task { [weak self] in
      do {
        try await work(persistence)
      } catch {
        self?.report(error, doing: action)
      }
    }
  }

  func report(_ error: Error, doing action: String) {
    lastError = "Something went wrong \(action): \(error.localizedDescription)"
  }

  /// A conversion the Convert screen has been handed rather than dropped.
  /// A folder dropped whole, and the preset it was dropped on, if it was.
  struct DroppedFolder: Identifiable, Equatable {
    let id = UUID()
    let root: URL
    let preset: RulePreset?
  }

  /// Folders put aside to be planned whole; the rest are files.
  func takeFolders(from urls: [URL], preset: RulePreset? = nil) -> [URL] {
    let folders = urls.filter(FolderPlan.isFolder)
    droppedFolders += folders.map { DroppedFolder(root: $0, preset: preset) }
    return urls.filter { !folders.contains($0) }
  }

  /// A folder converted whole, its outputs kept out of the watched folders'
  /// way and its files in History.
  func convert(_ plan: FolderPlan, presetId: UUID?, origin: HistoryOrigin, shouldContinue: @escaping @Sendable () -> Bool,
               onFinished: @escaping @Sendable () -> Void) async -> FolderPlan.Outcome {
    let made = OSAllocatedUnfairLock(initialState: [URL]())
    let outcome = await plan.run(
      coordinator: coordinator, limit: settings.maxConcurrentNative, presetId: presetId, origin: origin, shouldContinue: shouldContinue
    ) { event in
      guard case .finished(_, _, _, let outputs, _) = event else { return }
      made.withLock { $0 += outputs }
      onFinished()
    }
    made.withLock { $0 }.forEach(remember)
    await refreshHistory()
    return outcome
  }

  struct PendingConversion: Equatable {
    let files: [URL]
    let preset: RulePreset
    let destination: URL?
    let mode: DestinationMode
    /// History's run-again replaces the list; files dropped on a preset join it.
    var replacesList = true
  }

  // MARK: - Default presets (first run)

  /// The presets Forge begins with once said things like "Re-encode video to
  /// 1280×720 H.264". One still worded exactly as it was is given the plain
  /// words new copies get; one somebody changed is left as they made it.
  static let rewordings: [(was: (name: String, description: String), now: (name: String, description: String))] = [
    (("Web JPEG", "Optimized JPEG for the web (quality 80)."), ("Web JPEG", "A smaller JPEG for websites.")),
    (("Instagram Square", "1080×1080 JPEG, center-cropped."), ("Instagram square", "A 1080 × 1080 JPEG, cropped from the middle.")),
    (("PNG → JPEG", "Convert PNG images to compact JPEG."), ("PNG → JPEG", "Turns PNG pictures into smaller JPEGs.")),
    (("Video 720p (MP4)", "Re-encode video to 1280×720 H.264."), ("Video 720p (MP4)", "An MP4 at 1280 × 720 that plays everywhere.")),
    (("Audio → M4A", "Convert audio tracks to AAC in an M4A container."), ("Audio → M4A", "Turns sound into an M4A that plays on any Apple device.")),
    (("PDF → JPEG", "Export every PDF page as a JPEG image."), ("PDF → JPEG", "Every page of a PDF as a JPEG picture.")),
  ]

  static func reworded(_ preset: RulePreset) -> RulePreset {
    guard let match = rewordings.first(where: { $0.was.name == preset.name && $0.was.description == preset.description }) else {
      return preset
    }
    var plain = preset
    plain.name = match.now.name
    plain.description = match.now.description
    return plain
  }

  /// A preset Forge began with, kept from before its first formats were
  /// said, takes what a new copy takes: "PNG → JPEG" was offered for a HEIC.
  /// Only where it does what it did then and takes everything; one somebody
  /// changed is left as they made it.
  static func narrowed(_ preset: RulePreset) -> RulePreset {
    guard preset.inputFormats == nil,
          let seed = defaultPresets.first(where: { $0.name == preset.name && $0.actions == preset.actions }),
          let formats = seed.inputFormats else { return preset }
    var taking = preset
    taking.inputFormats = formats
    return taking
  }

  /// The same preset, taking only these formats: the one its name is for.
  private static func taking(_ formats: [String], _ preset: RulePreset) -> RulePreset {
    var only = preset
    only.inputFormats = formats
    return only
  }

  static var defaultPresets: [RulePreset] {
    [
      RulePreset(name: "Web JPEG", description: "A smaller JPEG for websites.",
                 targetFormat: .jpeg, quality: 80, category: .image),
      RulePreset(name: "Instagram square", description: "A 1080 × 1080 JPEG, cropped from the middle.",
                 targetFormat: .jpeg, resize: ResizeSpec(width: 1080, height: 1080, fitMode: .cropCenter),
                 quality: 85, category: .image),
      taking(["png"], RulePreset(name: "PNG → JPEG", description: "Turns PNG pictures into smaller JPEGs.",
                                 targetFormat: .jpeg, quality: 75, category: .image)),
      RulePreset(name: "Video 720p (MP4)", description: "An MP4 at 1280 × 720 that plays everywhere.",
                 targetFormat: .mpeg4Movie, resize: ResizeSpec(width: 1280, height: 720, fitMode: .proportional),
                 category: .video),
      // AAC in an M4A container, not MP3: AVFoundation has no MP3 encoder, and
      // the old preset produced AAC in a file named `.mp3`.
      RulePreset(name: "Audio → M4A", description: "Turns sound into an M4A that plays on any Apple device.",
                 targetFormat: UTType("com.apple.m4a-audio") ?? .mpeg4Audio, category: .audio),
      taking(["pdf"], RulePreset(name: "PDF → JPEG", description: "Every page of a PDF as a JPEG picture.",
                                 targetFormat: .jpeg, category: .document)),
    ]
  }
}
