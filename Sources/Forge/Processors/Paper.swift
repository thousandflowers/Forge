import CoreGraphics

/// The page Forge lays something out on, in points.
enum Paper {
  /// The longest side a PDF page can have: 200 inches.
  static let largestSide: CGFloat = 14_400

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
}
