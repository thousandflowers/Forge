import XCTest
@testable import Forge

/// The README, held to the code. It said forty-five things and listed words
/// for forty-two of them; nothing kept the two in step but somebody
/// remembering to.
final class ReadmeTests: XCTestCase {

  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  private func readme() throws -> String {
    try String(contentsOf: Self.root.appendingPathComponent("README.md"), encoding: .utf8)
  }

  /// The part of the README under one heading.
  private func section(_ heading: String) throws -> String {
    let text = try readme()
    let start = try XCTUnwrap(text.range(of: "## \(heading)\n"), "the README has no “\(heading)” section")
    let rest = text[start.upperBound...]
    return String(rest[..<(rest.range(of: "\n## ")?.lowerBound ?? rest.endIndex)])
  }

  /// Every `_word` written as code in a piece of the README.
  private func words(in text: String) -> [String] {
    text.matches(of: #/`_([^`\s]+)`/#).map { String($0.1) }
  }

  /// The number the README gives is the number of kinds of tool there are.
  func test_theNumberOfThingsIsTheNumberThereAre() throws {
    let spelled = NumberFormatter()
    spelled.numberStyle = .spellOut
    spelled.locale = Locale(identifier: "en_US")
    let count = try XCTUnwrap(spelled.string(from: Tool.Kind.allCases.count as NSNumber))
    let said = try section("What it does to a file").lowercased()
    XCTAssertTrue(
      said.contains("\(count) things"),
      "Forge has \(Tool.Kind.allCases.count) kinds of tool (\(count)); the README says otherwise"
    )
  }

  /// Every word the README lists is one Forge reads.
  func test_everyWordListedIsRead() throws {
    let listed = words(in: try section("What it does to a file"))
    XCTAssertGreaterThan(listed.count, 40, "the table of words was not found")
    let unread = listed.filter { Tool(word: $0.lowercased()) == nil }
    XCTAssertEqual(unread, [], "listed in the README and not read by Forge")
  }

  /// The words that are not tools are on the page as well: what the list
  /// shows is explained somewhere.
  func test_theWordsThatAreNotToolsAreInTheReadme() throws {
    let text = try readme()
    let missing = Vocabulary.general.map(\.word).filter { !text.contains("_" + $0) }
    XCTAssertEqual(missing, [], "in the list of words and nowhere in the README")
  }

  /// And every kind of tool has a word there: a thing counted is a thing shown.
  func test_everyKindOfToolHasAWordListed() throws {
    let shown = Set(words(in: try section("What it does to a file")).compactMap { Tool(word: $0.lowercased())?.kind })
    let missing = Tool.Kind.allCases.filter { !shown.contains($0) }.map(\.rawValue)
    XCTAssertEqual(missing, [], "counted in the README's number and given no word in its table")
  }

  /// The names in "Say it in the name" do what the table says they do.
  func test_theNamesInTheFirstTableAreRead() throws {
    let names = try section("Say it in the name").matches(of: #/→ `([^`]+)`/#).map { String($0.1) }
    XCTAssertGreaterThan(names.count, 4, "the table of names was not found")
    for name in names {
      let read = NameTokens.read(name)
      let changesFormat = name.contains("Letter") || name.contains("clip") || name.contains("talk")
      XCTAssertTrue(!read.isEmpty || changesFormat, "\(name) is in the README and says nothing to Forge")
    }
  }

  /// What the README must not promise until it is true.
  func test_nothingIsPromisedThatIsNotThere() throws {
    let text = try readme()
    for promise in ["on the menu bar", "other people have published", "JPEG XL", "No dependencies"] {
      XCTAssertFalse(text.contains(promise), "the README promises “\(promise)”")
    }
  }
}
