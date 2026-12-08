import Foundation

extension WordMark {
  /// Every sign a name can begin a word with, by the rule `from` keeps: the
  /// ones on a keyboard, the usual one first, and one of somebody's own that
  /// the rule allows, where it is not among them.
  static func offered(including current: Character) -> [Character] {
    let typed = (0x21...0x7E).compactMap(UnicodeScalar.init).map(Character.init).filter { from(String($0)) == $0 }
    let signs = [usual] + typed.filter { $0 != usual }
    return signs.contains(current) || from(String(current)) == nil ? signs : signs + [current]
  }
}

extension AppSettings {
  /// Conversions at once: doubling, and what is stored where it is not one of those.
  static func atOnceChoices(current: Int) -> [Int] {
    let doubling = [1, 2, 4, 8]
    return doubling.contains(current) ? doubling : (doubling + [current]).sorted()
  }

  /// In the Dock, said the way round it is asked.
  var showsInDock: Bool {
    get { !hidesDockIcon }
    set { hidesDockIcon = !newValue }
  }
}

/// Keys held while a recorder listens: the most held at once is kept when
/// all of them are let go. With none held, nothing is.
struct KeyRecording: Equatable {
  /// What is held now, shown while it listens.
  private(set) var held: HoldKeys = []
  private var most: HoldKeys = []

  /// - Returns: the keys to keep, once every one is let go.
  mutating func reading(_ now: HoldKeys) -> HoldKeys? {
    held = now
    if now.rawValue.nonzeroBitCount >= most.rawValue.nonzeroBitCount, !now.isEmpty { most = now }
    guard now.isEmpty, !most.isEmpty else { return nil }
    defer { most = [] }
    return most
  }
}
