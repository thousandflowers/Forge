import Foundation

/// A size written into a file's own name.
///
/// Renaming `holiday.jpg` to `holiday_10MB.jpg` is an instruction: come out
/// under ten megabytes. It beats what the preset says, because it was typed
/// onto that one file for this one conversion — and it needs no preset at all,
/// which is the point.
enum SizeInName {

  /// The units people write, and what each is worth. Bytes as a file listing
  /// counts them: a thousand thousand, not 1024 squared, because that is the
  /// number macOS shows and the number somebody is copying.
  private static let units: [(suffix: String, bytes: Double)] = [
    // The unit spelled out, and only then. `4k`, `8K`, `20k` are how
    // wallpapers, renders and camera files are named, and read as a size they
    // shrank `wallpaper_4k.png` to fit in four kilobytes.
    ("gb", 1_000_000_000),
    ("mb", 1_000_000),
    ("kb", 1_000),
  ]

  /// What a ceiling is written with: `_max500KB` says what the number is,
  /// where `_500KB` could be taken for the size the file has. Read with it or
  /// without, however any of it is cased.
  static let prefix = "max"

  /// A thousand terabytes: past this a number is a slip, and past `Int` it is
  /// a crash.
  private static let largest = 1e15

  /// The ceiling a filename asks for, or nil if it asks for nothing.
  ///
  /// Read from the end of the name, so `holiday_2024_5MB` works and
  /// `10MB_notes` — where the size is the subject rather than the instruction —
  /// does not. `NameTokens` reads the rest of what a name can say.
  static func ceiling(in fileName: String) -> Int? {
    NameTokens.read(fileName).ceiling
  }

  /// The size one piece of a name asks for, or nil if that piece is not a size.
  ///
  /// The piece rather than the name: a name can carry more than one
  /// instruction, and which pieces to look at is `NameTokens`' business.
  static func bytes(in token: String) -> Int? {
    let whole = token.lowercased().replacingOccurrences(of: ",", with: ".")
    let token = whole.hasPrefix(prefix) ? String(whole.dropFirst(prefix.count)) : whole
    for unit in units where token.hasSuffix(unit.suffix) {
      let number = String(token.dropLast(unit.suffix.count))
      guard !number.isEmpty, let value = Double(number), value > 0 else { continue }
      let bytes = value * unit.bytes
      guard bytes >= 1, bytes < largest else { continue }
      return Int(bytes)
    }
    return nil
  }

  /// A ceiling as it would be written in a name: `max10MB`, `max1.5GB`.
  static func word(for bytes: Int) -> String {
    let unit = units.first { Double(bytes) >= $0.bytes } ?? units[units.count - 1]
    let number = Double(bytes) / unit.bytes
    let written = number == number.rounded() ? String(Int(number)) : String(format: "%g", number)
    return prefix + written + unit.suffix.uppercased()
  }

  /// The chain with that ceiling in it, if the name asked for one.
  static func applying(to operations: [Operation], from fileName: String) -> [Operation] {
    NameTokens.applying(to: operations, from: fileName)
  }
}
