import Foundation

/// Runs a watched folder in the foreground until interrupted.
///
/// The app does this with a window attached; here there is nowhere to show an
/// error, so every outcome is printed as it happens.
actor WatchRunner {
  private let preset: RulePreset
  private let mode: DestinationMode
  private let destination: URL?
  private let coordinator: ProcessingCoordinator
  private let cloud: Cloud
  /// The files kept in iCloud that are waited for.
  private var awaiting: Set<String> = []

  /// Files this run has written, so a destination inside the watched folder
  /// does not feed itself.
  private var produced: Set<String> = []
  /// Folders this run is filling, `name (Forge)`: everything in them is its own.
  private var producedFolders: Set<String> = []
  /// The other saved presets: a file renamed to carry one's trigger word asks
  /// for that preset, here as in the app.
  private let others: [RulePreset]
  private let onlyWhenRenamed: Bool
  private let namedSubfoldersAsk: Bool
  private var running: [UUID: Task<Void, Never>] = [:]
  private var folderIsGone = false
  /// The folder watched, which its files' folders are read from.
  private var root: URL?
  private let settings: AppSettings

  init(
    preset: RulePreset, mode: DestinationMode, destination: URL?, settings: AppSettings,
    others: [RulePreset] = [], onlyWhenRenamed: Bool = false, namedSubfoldersAsk: Bool = true,
    persistence: PersistenceManager = .shared,
    cloud: Cloud = .real
  ) {
    self.cloud = cloud
    self.others = others
    self.onlyWhenRenamed = onlyWhenRenamed
    self.namedSubfoldersAsk = namedSubfoldersAsk
    self.preset = preset
    self.mode = mode
    self.destination = destination
    self.settings = settings
    // Said, and not assumed: the test of this wrote a line into the History
    // of whoever ran the tests, every time.
    self.coordinator = ProcessingCoordinator(settings: settings, persistence: persistence, cloud: cloud)
  }

  func run(folder: MonitoredFolder) async throws {
    let watcher = MonitoredFolderWatcher()
    root = folder.url
    let presets = others
    let says: @Sendable (String) -> Bool = { Arrival.says(folderNamed: $0, presets: presets) }
    memory.remember(folder, says: says)
    try await watcher.startWatching(
      folder: folder,
      onGone: { [weak self] in Task { await self?.folderWentAway() } },
      takesWhole: Arrival.wholeFolders(presets: others, memory: memory),
      says: says
    ) { [weak self] url in
      await self?.handle(url)
    }
    defer { watcher.stop() }

    let target = folder.url.lastPathComponent
    FileHandle.standardError.write(Data("Watching \(target). Press Ctrl-C to stop.\n".utf8))

    // Nothing else drives this process, so hold it open until interrupted, or
    // until there is nothing left to watch.
    while !Task.isCancelled, !folderIsGone {
      try? await Task.sleep(nanoseconds: 1_000_000_000)
    }

    // Whatever is still converting is stopped and waited for, so that it
    // clears up after itself: leaving at once left the scratch files of a
    // long PDF behind, seventy-six of them in one measurement.
    let unfinished = Array(running.values)
    unfinished.forEach { $0.cancel() }
    for task in unfinished { await task.value }

    if folderIsGone {
      throw CLIError("\(target) was moved or deleted, so nothing more can arrive in it. Stopped.")
    }
  }

  private let memory = RenameMemory()
  private let turns = Turns()

  private func folderWentAway() { folderIsGone = true }

  private func handle(_ url: URL) async {
    let id = UUID()
    let task = Task { await convert(url) }
    running[id] = task
    await task.value
    running[id] = nil
  }

  /// A folder given words here: converted whole into `name (Forge)`, as the
  /// app does, and as `forge convert` does with a folder.
  private func convertFolder(_ url: URL) async {
    let renamed = memory.nameBefore(url) != nil
    guard Arrival.takesWhole(url, presets: others, onlyWhenRenamed: onlyWhenRenamed, renamed: renamed) else { return }
    do {
      let plan = try FolderPlan.make(url, preset: preset, presets: others, into: mode == .overwrite ? nil : destination, wordsFrom: root)
      guard plan.toConvert > 0 else { return }
      producedFolders.insert(plan.output.standardizedFileURL.path)
      let outcome = await plan.run(coordinator: coordinator, limit: settings.maxConcurrentNative, origin: root.map(HistoryOrigin.folder))
      memory.know(plan.output)
      print(plan.output.path)
      FileHandle.standardError.write(Data((outcome.said + "\n").utf8))
    } catch {
      FileHandle.standardError.write(Data((Reporter.failed(url.lastPathComponent, error.localizedDescription) + "\n").utf8))
    }
  }

  /// Given another extension, and to become what it says, where it is.
  private func retype(_ url: URL, _ job: Retype) async {
    do {
      try await turns.take(of: settings.maxConcurrentNative) { try await self.retypeNow(url, job) }
    } catch is CancellationError {
      // Stopped on the way out; it has cleared up after itself.
    } catch {
      FileHandle.standardError.write(Data((Reporter.failed(url.lastPathComponent, error.localizedDescription) + "\n").utf8))
    }
  }

  private func retypeNow(_ url: URL, _ job: Retype) async throws {
    // Its turn may have been a while coming, and it may be called something else.
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    let file = try job.putBack(url)
    memory.know(file)
    produced.insert(file.standardizedFileURL.path)
    let entry = try await coordinator.processFile(
      try ProcessableFile(url: file), with: job.preset.from(root.map(HistoryOrigin.folder)),
      destinationMode: Automatic.mode(for: settings), destinationURL: file.deletingLastPathComponent()
    ) { _ in }
    for output in entry.outputs {
      memory.know(output)
      produced.insert(output.standardizedFileURL.path)
      print(output.path)
    }
  }

  private func convert(_ url: URL) async {
    let path = url.standardizedFileURL.path
    guard !producedFolders.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { return }
    if FolderPlan.isFolder(url) { return await convertFolder(url) }
    // Kept in iCloud and not here yet: left as it is and waited for, before
    // anything is read of it or remembered about it.
    if cloud.isAway(url) {
      // Told of the same file again while it is waited for: once is enough.
      guard awaiting.insert(path).inserted else { return }
      let came = await cloud.whenHere(url) { line in
        FileHandle.standardError.write(Data("waiting    \(url.lastPathComponent): \(line)\n".utf8))
      }
      awaiting.remove(path)
      guard came else { return }
    }
    let before = memory.nameBefore(url)
    if let before, let job = Retype.wanted(of: url, before: before) { return await retype(url, job) }
    let renamed = before != nil
    guard !produced.contains(path) else { return }

    let preset: RulePreset
    let said = before.map { NameReport(url.lastPathComponent, before: $0, presets: others) }
    switch Arrival.of(url, folderPreset: self.preset, presets: others, onlyWhenRenamed: onlyWhenRenamed, renamed: renamed, said: said, namedSubfoldersAsk: namedSubfoldersAsk,
                       in: root.map { PathWords(file: url, root: $0) } ?? PathWords()) {
    case .leave: return
    case .meant(let said), .notUnderstood(let said):
      // There is nobody here to ask, and a name is not put right behind
      // somebody's back: it is left, and it is said why.
      let why = said.question?.line ?? said.lines.joined(separator: "; ")
      FileHandle.standardError.write(Data("left       \(url.lastPathComponent): \(why)\n".utf8))
      return
    case .run(let chosen): preset = chosen
    case .ask(let request):
      // There is no window here to ask in. A preset's questions have defaults
      // to fall back on; a bare `_asksize` has nothing to go on.
      guard !request.preset.parameters.isEmpty else {
        FileHandle.standardError.write(
          Data("left       \(url.lastPathComponent): it asks, and only the app can put the question\n".utf8)
        )
        return
      }
      preset = request.preset
    }
    guard let file = try? ProcessableFile(url: url) else { return }

    do {
      let entry = try await turns.take(of: settings.maxConcurrentNative) { [coordinator, mode, destination] in
        try await coordinator.processFile(file, with: preset.from(root.map(HistoryOrigin.folder)), destinationMode: mode, destinationURL: destination) { _ in }
      }
      // Every file it wrote, not only the first: a preset that splits, or a
      // PDF with several pages, writes several, and the ones not remembered
      // were picked up as new arrivals and converted again, without end.
      for output in entry.outputs {
        produced.insert(output.standardizedFileURL.path)
        print(output.path)
      }
    } catch ProcessingError.unreadableFormat, ProcessingError.unsupportedConversion, ProcessingError.unknownType {
      // A watched folder receives whatever is dropped in it.
    } catch is CancellationError {
      // Stopped on the way out; it has cleared up after itself.
    } catch {
      FileHandle.standardError.write(
        Data((Reporter.failed(url.lastPathComponent, error.localizedDescription) + "\n").utf8)
      )
    }
  }
}
