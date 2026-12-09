import Foundation
import os

/// Runs a set of conversions with a bound on how many happen at once.
///
/// The window and the command line both need this, and they need it to behave
/// the same way, so the awkward part - starting a new file the moment a slot
/// frees up, and stopping cleanly when asked - lives here once.
enum Batch {

  /// What happened to one file, as it happens.
  enum Event: Sendable {
    case started(id: UUID)
    case progress(id: UUID, fraction: Double)
    /// `outputs` is every file the conversion wrote, not only the first: a
    /// preset asking for two formats writes two, and a watched folder that
    /// hears about one of them converts the other again.
    case finished(id: UUID, status: ProcessingStatus, output: URL?, outputs: [URL], error: String?)
  }

  struct Report: Sendable {
    var converted = 0
    var failed = 0
    var cancelled = 0
    var skipped = 0
    /// Files written: a PDF made into PNG is one converted and a file a page.
    var written = 0
    /// Where each original that was replaced is kept, by the name it had.
    var backups: [(file: String, to: URL)] = []
    /// What was done otherwise than asked, where it still worked, by file:
    /// a trim past the clip's end keeps what there is and says so.
    var notes: [(file: String, note: String)] = []
  }

  /// Convert `files`, reporting each step through `onEvent`.
  ///
  /// Every file is started at once and then waits its turn: how many actually
  /// run is `BatchEngine`'s business, per kind of work and per how the Mac is
  /// coping. A suspended task costs almost nothing, and the alternative - this
  /// counting its own slots - could only ever count one kind of thing.
  ///
  /// - Parameter shouldContinue: asked before each file starts, so a cancel
  ///   stops the queue instead of only the work already running.
  /// - Parameter limit: what the user asked for in Settings. A ceiling on the
  ///   engine's own answer, never a way to ask for more.
  static func run(
    _ files: [ProcessableFile],
    preset: RulePreset,
    mode: DestinationMode,
    destination: URL?,
    limit: Int,
    coordinator: ProcessingCoordinator,
    engine: BatchEngine = .shared,
    shouldContinue: @escaping @Sendable () -> Bool = { true },
    isCancelled: @escaping @Sendable (UUID) -> Bool = { _ in false },
    onEvent: @escaping @Sendable (Event) -> Void
  ) async -> Report {
    await run(files.map { Job(file: $0, preset: preset, destination: destination) }, mode: mode, limit: limit, coordinator: coordinator,
              engine: engine, shouldContinue: shouldContinue, isCancelled: isCancelled, onEvent: onEvent)
  }

  /// One file, what to do to it and where it goes: in a dropped folder each
  /// file has its own.
  struct Job: Sendable {
    let file: ProcessableFile
    let preset: RulePreset
    let destination: URL?
  }

  static func run(
    _ jobs: [Job],
    mode: DestinationMode,
    limit: Int,
    coordinator: ProcessingCoordinator,
    engine: BatchEngine = .shared,
    shouldContinue: @escaping @Sendable () -> Bool = { true },
    isCancelled: @escaping @Sendable (UUID) -> Bool = { _ in false },
    onEvent: @escaping @Sendable (Event) -> Void
  ) async -> Report {
    var report = Report()
    let ceiling = max(1, limit)

    let kept = OSAllocatedUnfairLock<[(file: String, to: URL)]>(initialState: [])
    let noted = OSAllocatedUnfairLock<[(file: String, note: String)]>(initialState: [])

    await withTaskGroup(of: Event?.self) { group in
      for (index, job) in jobs.enumerated() {
        let file = job.file, preset = job.preset, destination = job.destination
        let workload = BatchEngine.Workload.of(file, writing: preset.targetFormat)
        group.addTask {
          await engine.acquire(workload, ceiling: ceiling)
          defer { Task { await engine.release(workload) } }

          // Asked after waiting rather than before: a batch cancelled while
          // this was in the queue must not start now - and neither must a file
          // somebody stopped while it was still waiting its turn. Cancelling a
          // queued row used to mark it cancelled on screen and convert it
          // anyway, because there was no task yet to cancel.
          guard shouldContinue(), !isCancelled(file.id) else {
            return .finished(id: file.id, status: .cancelled, output: nil, outputs: [], error: nil)
          }

          onEvent(.started(id: file.id))
          do {
            let entry = try await coordinator.processFile(
              file,
              with: preset,
              destinationMode: mode,
              destinationURL: destination,
              // Its place in the batch, counting from one, for a name template
              // that numbers them.
              counter: index + 1
            ) { fraction in
              onEvent(.progress(id: file.id, fraction: fraction))
            }
            if let backup = entry.backupURL { kept.withLock { $0.append((file.fileName, backup)) } }
            if let note = entry.note { noted.withLock { $0.append((file.fileName, note)) } }
            return .finished(
              id: file.id,
              status: entry.status,
              output: entry.outputURL,
              outputs: entry.outputs,
              error: entry.errorMessage
            )
          } catch is CancellationError {
            return .finished(id: file.id, status: .cancelled, output: nil, outputs: [], error: nil)
          } catch ProcessingError.leftAlone(let reason) {
            return .finished(id: file.id, status: .skipped, output: nil, outputs: [], error: reason)
          } catch {
            return .finished(
              id: file.id, status: .failed, output: nil, outputs: [], error: error.localizedDescription
            )
          }
        }
      }

      for await event in group {
        guard let event else { continue }
        onEvent(event)
        if case .finished(_, let status, let output, let outputs, _) = event {
          switch status {
          case .completed:
            report.converted += 1
            report.written += Reporter.made(output, outputs).count
          case .cancelled: report.cancelled += 1
          case .skipped: report.skipped += 1
          default: report.failed += 1
          }
        }
      }
    }

    report.backups = kept.withLock { $0 }
    report.notes = noted.withLock { $0 }
    return report
  }
}
