import Foundation

/// Who started a conversion, as History shows it beside the conversion.
///
/// Written from the moment it was, and never worked out afterwards: a
/// conversion recorded before has none, and History says nothing about who
/// did it rather than guess.
enum HistoryOrigin: Codable, Hashable, Sendable {
  /// The menu that comes up over a file in somebody's hand, or the Finder's.
  case menu
  /// The Convert window, or the menu bar's Convert.
  case convert
  /// Something Forge was allowed to do by itself.
  case automatic(Errand)
  /// A watched folder, by the folder watched.
  case folder(URL)

  /// What Automatic was doing.
  enum Errand: String, Codable, Hashable, Sendable {
    case captures, downloads, renames
  }

  /// Somebody chose to do it, there and then.
  var isByHand: Bool {
    switch self {
    case .menu, .convert: return true
    case .automatic, .folder: return false
    }
  }

  /// Said at the end of a row's line: `· Menu over the file`, `· by Automatic`.
  var said: String {
    switch self {
    case .menu: return "by the menu over the file"
    case .convert: return "by Convert"
    case .automatic: return "by Automatic"
    case .folder(let root): return "by the folder \(root.lastPathComponent)"
    }
  }

  /// The square beside the row.
  var symbol: String {
    switch self {
    case .menu: return "hand.draw"
    case .convert: return "arrow.triangle.2.circlepath"
    case .automatic: return "bolt"
    case .folder: return "folder"
    }
  }
}

/// A value read where it can be and left out where it cannot, so that one a
/// later version wrote does not make the whole file unreadable.
///
/// History is decoded whole: one entry this version could not read set the
/// whole file aside.
@propertyWrapper
struct Lenient<Value: Codable & Sendable>: Codable, Sendable {
  var wrappedValue: Value?

  init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }

  init(from decoder: Decoder) throws { wrappedValue = try? Value(from: decoder) }

  func encode(to encoder: Encoder) throws { try wrappedValue.encode(to: encoder) }
}

extension Lenient: Equatable where Value: Equatable {}

extension KeyedDecodingContainer {
  /// Absent, it is nil; present and unreadable, nil too.
  func decode<Value>(_ type: Lenient<Value>.Type, forKey key: Key) throws -> Lenient<Value> {
    try decodeIfPresent(type, forKey: key) ?? Lenient(wrappedValue: nil)
  }
}

extension KeyedEncodingContainer {
  /// Nil is not written at all: the file looks as it did before there was one.
  mutating func encode<Value>(_ value: Lenient<Value>, forKey key: Key) throws {
    if let wrapped = value.wrappedValue { try encode(wrapped, forKey: key) }
  }
}
