import Foundation

/// Puts a conversion back: what it wrote goes to the Trash, and an original it
/// replaced comes back from its backup.
enum Undo {
  struct NotPossible: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
  }

  /// Where what it takes away goes, and where that is now: the Trash says,
  /// a test that deletes says nil.
  typealias Discard = (URL) throws -> URL?

  /// What came of it: the original where it was put back, and what Redo
  /// needs, where everything taken away can be found again.
  struct Outcome {
    let restored: URL?
    let record: Undone?
  }

  /// Offered only while nothing would be lost by it: there is something of
  /// Forge's to take away, and the original is here or can be put back.
  static func isPossible(for entry: ProcessingHistory) -> Bool {
    guard entry.status == .completed, !entry.isUndone, !written(by: entry).isEmpty else { return false }
    return backup(of: entry) != nil || originalRemains(entry)
  }

  @discardableResult
  static func run(_ entry: ProcessingHistory, discard: Discard = trash) throws -> Outcome {
    guard isPossible(for: entry) else {
      throw NotPossible(reason: "\(entry.fileURL.lastPathComponent) cannot be put back: the original was not kept.")
    }
    guard !originalRemains(entry) || isOutput(entry.fileURL, of: entry), let backup = backup(of: entry) else {
      let moved = try written(by: entry).map { ($0, try discard($0)) }
      return Outcome(restored: nil, record: Undone.of(moved, restored: nil))
    }

    // Beside its place first, so that the last step is a rename: a copy that
    // fails half way leaves what was written where it is.
    let fileManager = FileManager.default
    let folder = entry.fileURL.deletingLastPathComponent()
    let waiting = folder.appendingPathComponent(".forge-\(UUID().uuidString).\(entry.fileURL.pathExtension)")
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    try fileManager.copyItem(at: backup, to: waiting)
    do {
      let moved = try written(by: entry).map { ($0, try discard($0)) }
      let place = free(entry.fileURL)
      try fileManager.moveItem(at: waiting, to: place)
      return Outcome(restored: place, record: Undone.of(moved, restored: place))
    } catch {
      try? fileManager.removeItem(at: waiting)
      throw error
    }
  }

  static func trash(_ url: URL) throws -> URL? {
    var kept: NSURL?
    try FileManager.default.trashItem(at: url, resultingItemURL: &kept)
    return kept as URL?
  }

  private static func written(by entry: ProcessingHistory) -> [URL] {
    entry.outputs.filter { FileManager.default.fileExists(atPath: $0.path) }
  }

  private static func backup(of entry: ProcessingHistory) -> URL? {
    entry.backupURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
  }

  private static func isOutput(_ url: URL, of entry: ProcessingHistory) -> Bool {
    entry.outputs.contains { $0.standardizedFileURL == url.standardizedFileURL }
  }

  /// The original itself, not something that has its name now: one that was
  /// replaced has a backup, and is not here whatever is in its place.
  private static func originalRemains(_ entry: ProcessingHistory) -> Bool {
    entry.backupURL == nil && entry.destinationFolder != nil
      && FileManager.default.fileExists(atPath: entry.fileURL.path) && !isOutput(entry.fileURL, of: entry)
  }

  private static func free(_ url: URL) -> URL {
    let stem = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
    let folder = url.deletingLastPathComponent()
    var candidate = url, number = 2
    while FileManager.default.fileExists(atPath: candidate.path) {
      candidate = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
      number += 1
    }
    return candidate
  }
}

/// What an Undo took away and where it went, kept on the row so Redo can
/// bring it back. Only whole: a file whose place in the Trash is not known
/// makes no record at all, and no Redo.
struct Undone: Codable, Equatable, Sendable {
  struct Moved: Codable, Equatable, Sendable {
    /// Where Forge had written it.
    let from: URL
    /// Where the Trash keeps it.
    let to: URL
  }

  var trashed: [Moved]
  /// The original, where it was put back from its backup.
  var restored: URL?

  static func of(_ moved: [(from: URL, to: URL?)], restored: URL?) -> Undone? {
    let known = moved.compactMap { pair in pair.to.map { Moved(from: pair.from, to: $0) } }
    return known.isEmpty || known.count < moved.count ? nil : Undone(trashed: known, restored: restored)
  }
}

/// Brings back what an Undo took away, in place: each file it wrote from the
/// Trash to where it was, and an original put back from its backup goes the
/// way the conversion sent it, its backup still in Backups.
enum Redo {
  /// Offered while all of it can come back: every file still in the Trash,
  /// its place free (or the original's, which goes first), the backup there.
  static func isPossible(for entry: ProcessingHistory) -> Bool {
    guard entry.isUndone, let record = entry.undoneTo else { return false }
    let files = FileManager.default
    guard record.trashed.allSatisfy({ files.fileExists(atPath: $0.to.path) }) else { return false }
    if let restored = record.restored {
      guard files.fileExists(atPath: restored.path), entry.backupURL.map({ files.fileExists(atPath: $0.path) }) == true else { return false }
    }
    let original = record.restored?.standardizedFileURL
    return record.trashed.allSatisfy { !files.fileExists(atPath: $0.from.path) || $0.from.standardizedFileURL == original }
  }

  /// - Returns: the places brought back.
  @discardableResult
  static func run(_ entry: ProcessingHistory, discard: Undo.Discard = Undo.trash) throws -> [URL] {
    guard isPossible(for: entry), let record = entry.undoneTo else {
      throw Undo.NotPossible(reason: "\(entry.fileURL.lastPathComponent) cannot be done again: what Undo took away is not in the Trash any more.")
    }
    let files = FileManager.default
    var away: URL?
    var back: [Undone.Moved] = []
    do {
      // A copy of its backup, which stays where it is.
      if let restored = record.restored { away = try discard(restored) }
      for moved in record.trashed {
        try files.createDirectory(at: moved.from.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: moved.to, to: moved.from)
        back.append(moved)
      }
    } catch {
      // Half done is neither: what came back goes where Undo left it, and
      // the original where Undo put it, so that the row can be tried again.
      for moved in back.reversed() { try? files.moveItem(at: moved.from, to: moved.to) }
      if let away, let restored = record.restored { try? files.moveItem(at: away, to: restored) }
      throw error
    }
    return record.trashed.map(\.from)
  }
}
