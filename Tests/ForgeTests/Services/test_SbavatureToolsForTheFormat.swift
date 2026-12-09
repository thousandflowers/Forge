import XCTest
import PDFKit
import UniformTypeIdentifiers
@testable import Forge

/// A change for what a file becomes, not what it is: an RTF made into a PDF
/// can be divided page by page, which used to be refused as "does not work on
/// documents", and the Convert window offered an RTF nothing but SHA-256.
final class SbavatureToolsForTheFormatTests: BaseTestCase {

  private func letter(lines: Int = 120) throws -> ProcessableFile {
    let body = (0..<lines).map { "Line \($0) of a long letter.\\par\n" }.joined()
    try Data("{\\rtf1\\ansi \(body)}".utf8).write(to: path("long.rtf"))
    return try ProcessableFile(url: path("long.rtf"))
  }

  private func run(_ words: [String], on file: ProcessableFile, to format: UTType) async throws -> ProcessingHistory {
    let preset = RulePreset(name: "t", description: "", category: .document,
                            actions: [.convertFormat(to: format)] + words.map { .tool(Tool(word: $0)!) })
    return try await coordinator().processFile(file, with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")) { _ in }
  }

  func test_anRTFMadeIntoAPDFIsDividedPageByPage() async throws {
    let entry = try await run(["splitpages"], on: try letter(), to: .pdf)
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertGreaterThan(entry.outputs.count, 1)
    XCTAssertTrue(entry.outputs.allSatisfy { PDFDocument(url: $0)?.pageCount == 1 })
  }

  func test_anRTFMadeIntoAPDFIsTurned() async throws {
    let entry = try await run(["rotate90"], on: try letter(lines: 5), to: .pdf)
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertEqual(PDFDocument(url: try XCTUnwrap(entry.outputURL))?.page(at: 0)?.rotation, 90)
  }

  func test_aChangeForNeitherIsStillRefused() async throws {
    do {
      _ = try await run(["splitpages"], on: try letter(lines: 5), to: .rtf)
      XCTFail("an RTF made into RTF has no pages to divide")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("does not work on"), error.localizedDescription)
    }
  }

  func test_theWindowOffersTheChangesForTheFormatChosen() throws {
    let file = try letter(lines: 5)
    let before = Tool.all(for: [file]).map(\.kind)
    let after = Tool.all(for: [file], becoming: .pdf).map(\.kind)
    XCTAssertFalse(before.contains(Tool(word: "splitpages")!.kind))
    XCTAssertTrue(after.contains(Tool(word: "splitpages")!.kind))
    XCTAssertTrue(after.contains(Tool(word: "rotate90")!.kind))
    XCTAssertEqual(Tool.all(for: [file], becoming: nil).map(\.kind), before)
  }
}
