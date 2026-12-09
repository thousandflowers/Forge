import Foundation
import os

/// The round controls of the menu over a file: which tools each kind of file
/// has, and in what order. The usual ones until somebody changes them; theirs
/// from then on, kept with the settings.
enum DoThisTo {
  /// Two rows of four.
  static let most = 8

  // A process-wide value, as the sign of the words is: the menu, the Convert
  // window and the settings all read the one list.
  private static let held = OSAllocatedUnfairLock<[String: [String]]>(initialState: [:])

  /// By kind of file, the words of its tools. A kind not in it has the usual ones.
  static var chosen: [String: [String]] {
    get { held.withLock { $0 } }
    set { held.withLock { $0 = newValue } }
  }

  /// Told what was chosen, to keep it: set by whoever owns the settings.
  @MainActor static var keep: (([String: [String]]) -> Void)?

  static func words(for kind: ConvertKind) -> [String] { chosen[kind.rawValue] ?? Tool.usual[kind] ?? [] }

  /// The list changed for one kind, and kept.
  @MainActor static func set(_ words: [String], for kind: ConvertKind) {
    var all = chosen
    all[kind.rawValue] = words
    chosen = all
    keep?(all)
  }

  static func removing(_ word: String, from words: [String]) -> [String] { words.filter { $0 != word } }

  /// In at the end, or out if it was there: the tick in the gallery.
  static func toggling(_ word: String, in words: [String]) -> [String] {
    words.contains(word) ? removing(word, from: words) : words + [word]
  }

  /// Put where another one is, which gives way: dragged forwards it lands
  /// after it, dragged back, before.
  static func moving(_ word: String, onto other: String, in words: [String]) -> [String] {
    guard word != other, words.contains(word), let place = words.firstIndex(of: other) else { return words }
    var moved = removing(word, from: words)
    moved.insert(word, at: min(place, moved.count))
    return moved
  }
}
