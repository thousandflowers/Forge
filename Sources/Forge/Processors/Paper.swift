import AppKit

/// The page Forge lays something out on, in points.
enum Paper {
  static let a4 = CGSize(width: 595, height: 842)
  static let letter = CGSize(width: 612, height: 792)

  /// The longest side a PDF page can have: 200 inches.
  static let largestSide: CGFloat = 14_400

  /// The paper this Mac prints on: an Italian Mac's A4, an American's Letter.
  static var size: CGSize { size(printer: NSPrintInfo.shared.paperSize, locale: .current) }

  /// The printer's paper, or, where there is no printer to say, the locale's.
  static func size(printer: CGSize, locale: Locale) -> CGSize {
    guard printer.width < 1 || printer.height < 1 else { return printer }
    return locale.measurementSystem == .us ? letter : a4
  }

  /// Below this a DPI is not a DPI: ffmpeg and many web tools write 1, or no
  /// unit at all, and read as inches 1600 pixels are a page 1600 inches wide.
  private static let leastPlausibleDPI = 36.0
  private static let screenDPI = 72.0

  /// The DPI a picture is put on a page at: its own where it is one, 72 where
  /// it is not, and never so few that the page is larger than a PDF holds.
  static func dpi(_ said: Double?, pixels: CGSize) -> Double {
    let plausible = said.flatMap { $0 >= leastPlausibleDPI ? $0 : nil } ?? screenDPI
    return max(plausible, Double(max(pixels.width, pixels.height)) * screenDPI / Double(largestSide))
  }

  /// The page a picture of this shape is put on: the reference turned the way
  /// the picture is, wide for a wide one.
  static func page(_ reference: CGSize, for picture: CGSize) -> CGSize {
    let long = max(reference.width, reference.height), short = min(reference.width, reference.height)
    return picture.width > picture.height ? CGSize(width: long, height: short) : CGSize(width: short, height: long)
  }
}
