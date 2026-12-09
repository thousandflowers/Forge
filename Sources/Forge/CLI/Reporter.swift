import Foundation

/// Turns batch events into terminal output.
///
/// Progress goes to stderr and results to stdout, so `forge convert … > list.txt`
/// captures the files without the chatter.
final class Reporter: @unchecked Sendable {
  private let names: [UUID: String]
  private let quiet: Bool
  private let lock = NSLock()

  init(names files: [ProcessableFile], quiet: Bool) {
    self.names = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0.fileName) })
    self.quiet = quiet
  }

  func report(_ event: Batch.Event) {
    guard case .finished(let id, let status, let output, let outputs, let error) = event else { return }
    let name = names[id] ?? "?"

    lock.lock()
    defer { lock.unlock() }

    guard status == .completed else {
      if let line = Self.line(status: status, name: name, reason: error) { write(stderr: line) }
      return
    }
    guard !quiet else { return }
    let made = Self.made(output, outputs)
    print(made.isEmpty ? name : made.map(\.path).joined(separator: "\n"))
  }

  /// Every file a conversion wrote: a PDF made into PNG writes one a page,
  /// and only the first used to be printed.
  static func made(_ output: URL?, _ outputs: [URL]) -> [URL] {
    outputs.isEmpty ? output.map { [$0] } ?? [] : outputs
  }

  /// What became of a file that was not converted, one way for all of them:
  /// `photo.jpg skipped: It is 1x already.` The labels used to be padded
  /// into columns, `failed     photo.jpg`, which a sentence does not need.
  static func line(status: ProcessingStatus, name: String, reason: String?) -> String? {
    switch status {
    case .completed: return nil
    case .cancelled: return "\(name) canceled"
    case .skipped: return skipped(name, reason ?? "")
    case .failed, .pending, .processing: return failed(name, reason ?? "unknown error")
    }
  }

  static func failed(_ name: String, _ reason: String) -> String { "\(name) failed: \(reason)" }
  static func skipped(_ name: String, _ reason: String) -> String { "\(name) skipped: \(reason)" }
  static func note(_ text: String) -> String { "note: \(text)" }
  /// A file that worked, but otherwise than asked: `note: clip.mov: Kept 0:05–0:06…`.
  static func noted(_ said: (file: String, note: String)) -> String { note("\(said.file): \(said.note)") }

  /// Where a replaced original was kept: `--overwrite` used not to say.
  static func backedUp(_ backup: (file: String, to: URL)) -> String {
    "\(backup.file) was kept in Backups: \(backup.to.path)"
  }

  static func summary(_ report: Batch.Report) -> String {
    let into = report.written > report.converted ? " into \(report.written) files" : ""
    var parts = ["\(report.converted) converted\(into)"]
    if report.failed > 0 { parts.append("\(report.failed) failed") }
    if report.skipped > 0 { parts.append("\(report.skipped) skipped") }
    // In American English, as everything else Forge says.
    if report.cancelled > 0 { parts.append("\(report.cancelled) canceled") }
    return parts.joined(separator: ", ") + "."
  }

  private func write(stderr line: String) {
    FileHandle.standardError.write(Data((line + "\n").utf8))
  }
}
