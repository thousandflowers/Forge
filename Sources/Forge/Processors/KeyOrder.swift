import Foundation

/// The order a file named its keys in, for the formats that write them out.
///
/// A dictionary forgets it, and every writer sorted the keys instead: CSV to
/// JSON put `age` before `name`, and JSON to CSV or YAML did the same. Where
/// the source says an order - a table's columns, the keys as a JSON file has
/// them - it is kept; where it says none, keys are alphabetical, as before.
enum KeyOrder {
  /// Where each key first came in the source. Set around a conversion.
  @TaskLocal static var ranks: [String: Int] = [:]

  static func sorted<Keys: Sequence>(_ keys: Keys) -> [String] where Keys.Element == String {
    keys.sorted { (ranks[$0] ?? .max, $0) < (ranks[$1] ?? .max, $1) }
  }

  /// The order a value read from a file says: its columns, or for JSON the
  /// keys in the order the text has them.
  static func ranks(of value: Any, json text: String?) -> [String: Int] {
    switch value {
    case let table as Separated.Table: return ranked(table.columns)
    case let book as DataFormats.Book: return ranked(book.sheets.flatMap(\.table.columns))
    default: return text.map { ranked(keys(in: $0)) } ?? [:]
    }
  }

  private static func ranked(_ keys: [String]) -> [String: Int] {
    keys.enumerated().reduce(into: [:]) { ranks, pair in ranks[pair.element] = ranks[pair.element] ?? pair.offset }
  }

  /// Every string followed by a colon, in order: the keys of a JSON text.
  private static func keys(in text: String) -> [String] {
    var keys: [String] = [], start: String.Index?, escaped = false, index = text.startIndex
    while index < text.endIndex {
      let character = text[index]
      if let opened = start {
        if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" {
          start = nil
          let after = text[text.index(after: index)...].first { !$0.isWhitespace }
          if after == ":", let key = try? JSONSerialization.jsonObject(with: Data(text[opened...index].utf8), options: .fragmentsAllowed) as? String {
            keys.append(key)
          }
        }
      } else if character == "\"" {
        start = index
      }
      index = text.index(after: index)
    }
    return keys
  }

  /// JSON as `JSONSerialization` pretty-prints it, with the keys in order.
  static func json(_ value: Any, indent: String = "") throws -> String {
    let inner = indent + "  "
    switch value {
    case let record as [String: Any]:
      guard !record.isEmpty else { return "{}" }
      let lines = try sorted(record.keys).map { inner + (try scalar($0)) + " : " + (try json(record[$0] ?? NSNull(), indent: inner)) }
      return "{\n" + lines.joined(separator: ",\n") + "\n" + indent + "}"
    case let list as [Any]:
      guard !list.isEmpty else { return "[]" }
      return "[\n" + (try list.map { inner + (try json($0, indent: inner)) }).joined(separator: ",\n") + "\n" + indent + "]"
    default:
      return try scalar(value)
    }
  }

  private static func scalar(_ value: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
  }
}
