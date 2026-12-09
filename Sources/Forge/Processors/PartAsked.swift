import Foundation

/// A part of a recording asked for by its times, against how long it is.
///
/// `_trim5-20` on a six-second clip made one second and said nothing, and a
/// part that began after the end was refused on some paths and not others.
enum PartAsked {
  /// - Returns: what to say where the part runs past the end and what there
  ///   is was kept; nothing where it is all there, or nothing was asked.
  /// - Throws: where the part starts after the end, so that nothing is in it.
  static func note(for operations: [Operation], on source: URL) async throws -> String? {
    guard let span = operations.lazy.compactMap(trim).first, let whole = try? await Division.length(of: source) else { return nil }
    let from = max(span.from ?? 0, 0), end = Tool.clock((whole * 10).rounded() / 10)
    guard from < whole else {
      throw ProcessingError.conversionFailed(
        reason: "\(source.lastPathComponent) is \(end) long: the part asked for starts at \(Tool.clock(from)), after its end."
      )
    }
    guard let to = span.to, to > whole else { return nil }
    return "Kept \(Tool.clock(from))–\(end), the clip ends at \(end)."
  }

  private static func trim(_ operation: Operation) -> Span? {
    guard case .tool(.trim(let span, _)) = operation else { return nil }
    return span
  }
}
