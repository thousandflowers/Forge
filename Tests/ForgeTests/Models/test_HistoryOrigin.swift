import XCTest
@testable import Forge

/// Who started a conversion is written beside it, and a History written before
/// that, or by a later Forge, still opens.
final class HistoryOriginTests: XCTestCase {
  private let photos = URL(fileURLWithPath: "/tmp/Photos", isDirectory: true)

  /// As 0.3.2 wrote it: no origin, no words.
  private let written032 = """
  [{"id":"6F1C1D1E-0000-4000-8000-000000000001","fileURL":"file:///tmp/Photos/vela.png",
    "timestamp":786000000,"status":"completed","duration":0.4,
    "outputURL":"file:///tmp/Photos/vela.jpeg","destinationFolder":"file:///tmp/Photos/",
    "presetName":"JPEG"},
   {"id":"6F1C1D1E-0000-4000-8000-000000000002","fileURL":"file:///tmp/Photos/porto.png",
    "timestamp":786000100,"status":"failed","errorMessage":"The file is damaged.","duration":0.1,
    "folder":{"root":"file:///tmp/Photos/"}}]
  """

  func test_aHistoryFrom032_opens_withNoOrigin() throws {
    let entries = try JSONDecoder().decode([ProcessingHistory].self, from: Data(written032.utf8))
    XCTAssertEqual(entries.map(\.fileURL.lastPathComponent), ["vela.png", "porto.png"])
    XCTAssertEqual(entries.map(\.origin), [nil, nil], "never guessed")
  }

  func test_everyOrigin_isWrittenAndReadBack() throws {
    let origins: [HistoryOrigin] = [.menu, .convert, .automatic(.downloads), .automatic(.captures), .automatic(.renames), .folder(photos)]
    for origin in origins {
      let entry = ProcessingHistory(fileURL: photos.appendingPathComponent("a.png"), status: .completed, duration: 1, origin: origin)
      let read = try JSONDecoder().decode(ProcessingHistory.self, from: JSONEncoder().encode(entry))
      XCTAssertEqual(read.origin, origin)
    }
  }

  func test_noOrigin_writesNoKey_soTheFileLooksAsBefore() throws {
    let entry = ProcessingHistory(fileURL: photos.appendingPathComponent("a.png"), status: .completed, duration: 1)
    let text = String(decoding: try JSONEncoder().encode(entry), as: UTF8.self)
    XCTAssertFalse(text.contains("origin"), text)
  }

  func test_anOriginFromALaterForge_isNil_andTheRestOpens() throws {
    let later = written032.replacingOccurrences(of: "\"presetName\":\"JPEG\"", with: "\"presetName\":\"JPEG\",\"origin\":{\"terminal\":{}}")
    XCTAssertTrue(later.contains("terminal"))
    let entries = try JSONDecoder().decode([ProcessingHistory].self, from: Data(later.utf8))
    XCTAssertEqual(entries.count, 2)
    XCTAssertNil(entries[0].origin)
  }

  /// 0.3.2 reads what this one writes: its entry, field for field.
  private struct Entry032: Decodable {
    var id: UUID
    var fileURL: URL
    var ruleId: UUID?
    var timestamp: Date
    var status: ProcessingStatus
    var errorMessage: String?
    var duration: TimeInterval
    var outputURL: URL?
    var additionalOutputs: [URL]?
    var destinationFolder: URL?
    var actions: [Forge.Operation]?
    var presetName: String?
    var backupURL: URL?
    var isSomethingElse: Bool?
    var undoneAt: Date?
    var folder: FolderRun?
  }

  func test_whatThisWrites_032Reads() throws {
    let entries = [HistoryOrigin.menu, .automatic(.downloads), .folder(photos)].map {
      ProcessingHistory(fileURL: photos.appendingPathComponent("a.png"), status: .completed, duration: 1,
                        outputURL: photos.appendingPathComponent("a.jpeg"), actions: [.convertFormat(to: .jpeg)], origin: $0)
    }
    let read = try JSONDecoder().decode([Entry032].self, from: JSONEncoder().encode(entries))
    XCTAssertEqual(read.map(\.outputURL?.lastPathComponent), ["a.jpeg", "a.jpeg", "a.jpeg"])
  }

  func test_byHand_isTheMenuAndConvert_only() {
    XCTAssertEqual([HistoryOrigin.menu, .convert, .automatic(.downloads), .folder(photos)].map(\.isByHand), [true, true, false, false])
  }

  func test_whoDidIt_inWords_andItsSquare() {
    XCTAssertEqual(HistoryOrigin.menu.said, "by the menu over the file")
    XCTAssertEqual(HistoryOrigin.convert.said, "by Convert")
    XCTAssertEqual(HistoryOrigin.automatic(.downloads).said, "by Automatic")
    XCTAssertEqual(HistoryOrigin.folder(photos).said, "by the folder Photos")
    XCTAssertEqual([HistoryOrigin.menu, .convert, .automatic(.captures), .folder(photos)].map(\.symbol),
                   ["hand.draw", "arrow.triangle.2.circlepath", "bolt", "folder"])
  }
}
