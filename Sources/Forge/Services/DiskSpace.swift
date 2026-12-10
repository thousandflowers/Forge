import Foundation

/// Room on the disk a conversion is headed for.
///
/// Asked before anything is written, so a disk with no room is a sentence and
/// not a file cut off half-way; and asked again when a write fails, because
/// "macOS refused this image in that format" is what ImageIO says about a
/// full disk, and it is not true.
enum DiskSpace {

  /// Less than this free, and nothing is begun: the file system, the scratch
  /// file's neighbours and the rest of the Mac need a little room themselves.
  ///
  /// There is no guess at how big the result will be, on purpose. Forge used
  /// to ask for room the size of the original, and a five-gigabyte film could
  /// not become a fifty-megabyte song on a disk with four free: any guess
  /// turns a conversion down that would have fitted, and whoever is turned
  /// down has no way round it. Whether there was room is found out by
  /// writing, which says so (`explained`), and nothing is moved or deleted
  /// until what was written has been looked at.
  static let margin: Int64 = 16 << 20

  /// Bytes free on the volume holding `folder`, or nil where it cannot be told.
  /// Exact below the margin, where it is said to somebody; no less than what
  /// is plainly free above it.
  static func free(at folder: URL) -> Int64? {
    var existing = folder
    while !FileManager.default.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
      existing = existing.deletingLastPathComponent()
    }
    guard let values = try? existing.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey]) else { return nil }
    // A disk that does not say how big it is does not say how full it is
    // either: some network disks answer nought to both, and nought free was
    // taken at its word, so nothing could be converted onto them at all.
    guard let total = values.volumeTotalCapacity, total > 0 else { return nil }
    let plain = values.volumeAvailableCapacity.map(Int64.init)
    // Room enough as it is: what macOS could free on demand is not asked.
    // That answer takes seven thousandths of a second, before every file.
    if let plain, plain >= margin { return plain }
    let important = (try? existing.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    // The larger of the two: "important" counts space macOS would free on
    // demand, and is missing or zero on some disk images.
    return [plain, important].compactMap { $0 }.max()
  }

  /// Refuse before writing when the disk is as good as full.
  static func refuseIfFull(at folder: URL, for name: String) throws {
    guard let free = free(at: folder), free < margin else { return }
    let left = free.sizeText
    throw ProcessingError.conversionFailed(
      reason: "There is not enough space on \(volume(of: folder, beginning: false)) for \(name): \(left) is free. Nothing was moved or deleted."
    )
  }

  /// A failed write described as what it was: the disk filling up. Told by
  /// the error where it says so, and by the disk where it does not - ImageIO
  /// and the tools Forge calls report a full disk in words of their own. Any
  /// other failure is passed on as it came.
  static func explained(_ error: Error, at folder: URL, for name: String) -> Error {
    guard error is CancellationError == false else { return error }
    let free = free(at: folder)
    guard saysFull(error) || (free ?? .max) < margin else { return error }
    return ProcessingError.conversionFailed(
      reason: "\(volume(of: folder)) ran out of space while \(name) was being written. Nothing was moved or deleted."
    )
  }

  /// The disk by its name, capitalised to begin a sentence where it has none.
  private static func volume(of folder: URL, beginning: Bool = true) -> String {
    (try? folder.resourceValues(forKeys: [.volumeNameKey]))?.volumeName.map { "“\($0)”" } ?? (beginning ? "The disk" : "the disk")
  }

  private static func saysFull(_ error: Error) -> Bool {
    let error = error as NSError
    let codes = [(NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue), (NSPOSIXErrorDomain, Int(ENOSPC)), (NSPOSIXErrorDomain, Int(EDQUOT))]
    return codes.contains { $0.0 == error.domain && $0.1 == error.code } || error.underlyingErrors.contains(where: saysFull)
  }
}

/// A file name that the disk will take.
enum FileName {
  /// The most a name can be on APFS and HFS+: 255 UTF-16 units. Measured, not
  /// read: 255 "é" are taken and 256 are not, whatever their bytes come to.
  static let limit = 255

  /// `base`, cut on a character so that `base + suffix + "." + ext` fits.
  /// Counted decomposed, the longer of the two ways an accent can be written:
  /// Foundation hands the disk a name that way, an "é" as two units.
  static func fitted(_ base: String, suffix: String = "", ext: String) -> String {
    let tail = suffix + (ext.isEmpty ? "" : "." + ext)
    var kept = base
    while !kept.isEmpty, (kept + tail).decomposedStringWithCanonicalMapping.utf16.count > limit { kept.removeLast() }
    return kept + tail
  }
}
