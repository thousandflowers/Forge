import Foundation

/// `--dry-run`, told truly: the real work, done on clones of the files in a
/// scratch folder that is thrown away after, with a History, a Trash and
/// Backups of its own. Saying the recipe's words instead announced "→ _1x"
/// for a file a run then copied as it was, "PNG" for a recording that then
/// failed, and never where anything goes.
enum DryRun {
  struct Said {
    /// `photo.jpg → /where/it/goes/photo.png`, one for each file made.
    var made: [String] = []
    /// Skipped and failed, in the words a run uses.
    var problems: [String] = []
    var failed = 0
  }

  static func files(_ jobs: [Batch.Job], mode: DestinationMode, settings: AppSettings) async throws -> Said {
    try await scratch(settings: settings) { folder, coordinator in
      var clones: [Batch.Job] = []
      var original: [UUID: Batch.Job] = [:]
      for (index, job) in jobs.enumerated() {
        let place = folder.appendingPathComponent("\(index)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let clone = place.appendingPathComponent(job.file.url.lastPathComponent)
        try FileManager.default.copyItem(at: job.file.url, to: clone)
        let file = try ProcessableFile(url: clone)
        clones.append(Batch.Job(file: file, preset: job.preset, destination: job.destination.map { _ in folder.appendingPathComponent("out") }))
        original[file.id] = job
      }
      let heard = Heard()
      _ = await Batch.run(clones, mode: mode, limit: settings.maxConcurrentNative, coordinator: coordinator) { heard.add($0) }

      var said = Said()
      for clone in clones {
        guard let job = original[clone.file.id], let (status, made, reason) = heard.all[clone.file.id] else { continue }
        let name = job.file.fileName
        if let line = Reporter.line(status: status, name: name, reason: reason) {
          said.problems.append(line)
          if status != .skipped { said.failed += 1 }
          continue
        }
        for url in made { said.made.append("\(name) → \(try real(url, of: job, clone: clone.file.url, mode: mode).path)") }
      }
      return said
    }
  }

  /// What a run would leave of a folder: the plan run into a scratch folder.
  static func folder(_ root: URL, preset: RulePreset?, presets: [RulePreset], settings: AppSettings,
                     presetId: UUID? = nil) async throws -> FolderPlan.Outcome {
    try await scratch(settings: settings) { folder, coordinator in
      let plan = try FolderPlan.make(root, preset: preset, presets: presets, into: folder)
      return await plan.run(coordinator: coordinator, limit: settings.maxConcurrentNative, presetId: presetId)
    }
  }

  /// Where a file made from a clone would be written by a run.
  // ponytail: a name taken in the real folder is bumped by freeURL alone, so
  // "photo 2.jpg" made in scratch, where "photo 2.jpg" is taken for real, is
  // said as "photo 2 2.jpg" where a run writes "photo 3.jpg". Rare; exact
  // would mean cloning the whole destination folder.
  private static func real(_ made: URL, of job: Batch.Job, clone: URL, mode: DestinationMode) throws -> URL {
    if mode == .overwrite, made.lastPathComponent == clone.lastPathComponent { return job.file.url }
    let folder = job.destination ?? job.file.url.deletingLastPathComponent()
    return try ProcessingCoordinator.freeURL(folder.appendingPathComponent(made.lastPathComponent))
  }

  private static func scratch<T>(settings: AppSettings, _ body: (URL, ProcessingCoordinator) async throws -> T) async throws -> T {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Forge dry run \(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = PersistenceManager(root: folder.appendingPathComponent("store"))
    return try await body(folder, ProcessingCoordinator(settings: settings, persistence: store))
  }

  /// Each file's end, as the batch reports it from many tasks at once.
  private final class Heard: @unchecked Sendable {
    private var ends: [UUID: (ProcessingStatus, [URL], String?)] = [:]
    private let lock = NSLock()

    func add(_ event: Batch.Event) {
      guard case .finished(let id, let status, let output, let outputs, let error) = event else { return }
      lock.withLock { ends[id] = (status, Reporter.made(output, outputs), error) }
    }

    var all: [UUID: (ProcessingStatus, [URL], String?)] { lock.withLock { ends } }
  }
}
