import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// A table keeps the order of its columns, and a number stays a number.
final class SbavatureDataTests: BaseTestCase {

  private func convert(_ source: URL, to format: UTType) async throws -> String {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: .make(format: format, category: .custom),
      destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return try String(contentsOf: try XCTUnwrap(entry.outputURL), encoding: .utf8)
  }

  private func write(_ text: String, to name: String) throws -> URL {
    let url = path(name)
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  /// The order things are named in, in a text: `"name"` before `"age"`.
  private func order(of words: [String], in text: String) -> [String] {
    words.compactMap { word in text.range(of: "\"\(word)\"").map { (word, $0.lowerBound) } }
      .sorted { $0.1 < $1.1 }.map(\.0)
  }

  /// CSV to JSON put the columns in alphabetical order, and "age": "30".
  func test_csvToJSON_keepsTheColumnsAndTheNumbers() async throws {
    let source = try write("name,age,city,zip,phone\nAnna,30,Roma,00184,+39061234\n\"Rossi, Mario\",45.5,Venezia,30121,+39041\n", to: "people.csv")
    let json = try await convert(source, to: .json)

    XCTAssertEqual(order(of: ["name", "age", "city", "zip", "phone"], in: json), ["name", "age", "city", "zip", "phone"], json)
    let rows = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
    XCTAssertEqual((rows[0]["age"] as? NSNumber)?.intValue, 30, "a number is a number")
    XCTAssertEqual((rows[1]["age"] as? NSNumber)?.doubleValue, 45.5)
    XCTAssertEqual(rows[0]["zip"] as? String, "00184", "a zip code keeps its zero")
    XCTAssertEqual(rows[0]["phone"] as? String, "+39061234", "a telephone number keeps its plus")
    XCTAssertEqual(rows[1]["name"] as? String, "Rossi, Mario")
  }

  func test_jsonToCSV_keepsTheKeysInTheirOrder() async throws {
    let source = try write(#"[{"name":"Anna","age":30,"city":"Roma"},{"name":"Bob","age":null,"tags":["a","b"]}]"#, to: "people.json")
    let csv = try await convert(source, to: try XCTUnwrap(DataProcessor.csv))
    XCTAssertTrue(csv.hasPrefix("name,age,city,tags\n"), csv)
    XCTAssertTrue(csv.contains("Anna,30,Roma,"), csv)
  }

  func test_jsonToYAML_keepsTheKeysInTheirOrder() async throws {
    let source = try write(#"{"zeta":1,"alpha":{"mike":true,"bravo":"x"},"kilo":[1,2]}"#, to: "settings.json")
    let yaml = try await convert(source, to: try XCTUnwrap(UTType(filenameExtension: "yaml")))
    let keys = yaml.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.compactMap { $0.split(separator: ":").first.map(String.init) }
    XCTAssertEqual(keys.filter { ["zeta", "alpha", "mike", "bravo", "kilo"].contains($0) }, ["zeta", "alpha", "mike", "bravo", "kilo"], yaml)
  }

  /// The same reading of a number as a spreadsheet gets.
  func test_aNumberIsReadTheWayASpreadsheetReadsIt() {
    XCTAssertEqual(Grid.typed("30") as? Int, 30)
    XCTAssertEqual((Grid.typed("-2.25") as? NSNumber)?.doubleValue, -2.25)
    for text in ["00184", "+39", "1e5", "30 ", "", "0x1F", "1234567890123456"] {
      XCTAssertEqual(Grid.typed(text) as? String, text, "\(text) stays words")
    }
  }
}
