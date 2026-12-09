import Foundation

/// Why a file could not be converted, where the file itself can say: it is
/// empty, or what is in it is not what its name says. The processor only knew
/// it could not read it: "Cannot read empty.jpg", "Cannot decode notreally.png".
enum Unreadable {
  /// The failure in words about the file, where they can be found; the
  /// failure as it was otherwise.
  static func explained(_ error: Error, for file: ProcessableFile) -> Error {
    guard !(error is CancellationError), !ProcessingCoordinator.isLeftAlone(error) else { return error }
    if file.fileSize == 0 {
      return ProcessingError.conversionFailed(reason: "\(file.fileName) is empty: 0 bytes, with nothing in it to convert.")
    }
    let ext = file.url.pathExtension
    guard Signature.fits(file.url, ext) == false else { return error }
    let named = FormatCatalog.name(ofExtension: ext)
    if let real = Signature.telling(file.url) {
      return ProcessingError.conversionFailed(
        reason: "\(file.fileName) is a \(FormatCatalog.name(ofExtension: real)) file with a .\(ext) name. Rename it .\(real) and try again."
      )
    }
    guard isText(file.url) else { return error }
    return ProcessingError.conversionFailed(reason: "\(file.fileName) holds text, and not the \(named) its name says.")
  }

  /// What a person could read: letters, and no zero bytes.
  private static func isText(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    guard let start = try? handle.read(upToCount: 1024), !start.isEmpty, !start.contains(0) else { return false }
    return String(data: start, encoding: .utf8) != nil
  }
}
