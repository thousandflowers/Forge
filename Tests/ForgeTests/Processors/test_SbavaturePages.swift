import XCTest
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import Forge

/// The size of a page Forge makes: a picture's page from a DPI that is no DPI,
/// a document on the paper this Mac prints on, and photos joined to a PDF.
final class SbavaturePagesTests: BaseTestCase {

  private func convert(_ source: URL, to format: UTType, category: PresetCategory) async throws -> URL {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: .make(format: format, category: category),
      destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return try XCTUnwrap(entry.outputURL)
  }

  private func pageSizes(of url: URL) throws -> [CGSize] {
    let pdf = try XCTUnwrap(PDFDocument(url: url))
    return (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.bounds(for: .mediaBox).size }
  }

  /// ffmpeg and many web tools write a JPEG at 1 DPI, or with no unit at all:
  /// read as inches, 1600 pixels came out a page 1600 inches wide.
  func test_aPictureAtOneDPI_becomesAPageAt72DPI() async throws {
    let source = try Fixture.image(at: path("frame.jpg"), width: 1600, height: 1200, metadata: [
      kCGImagePropertyDPIWidth: 1, kCGImagePropertyDPIHeight: 1,
    ])
    XCTAssertEqual(ImageProcessor.dpi(of: source), 1, "the fixture says 1 DPI")

    let sizes = try pageSizes(of: try await convert(source, to: .pdf, category: .image))
    XCTAssertEqual(sizes.first?.width ?? 0, 1600, accuracy: 0.5)
    XCTAssertEqual(sizes.first?.height ?? 0, 1200, accuracy: 0.5)
  }

  /// However many pixels, no page past what a PDF can hold: 200 inches.
  func test_noPictureMakesAPageLargerThanAPDFHolds() async throws {
    let source = try Fixture.image(at: path("panorama.png"), width: 16000, height: 400)
    let made = try await convert(source, to: .pdf, category: .image)
    let size = try XCTUnwrap(try pageSizes(of: made).first)
    XCTAssertLessThanOrEqual(max(size.width, size.height), Paper.largestSide + 0.5)
    XCTAssertEqual(size.width / size.height, 40, accuracy: 0.1, "and the same shape")
  }

  /// On a Mac that prints on A4 a letter came out on US Letter.
  func test_aDocumentIsLaidOutOnThisMacsPaper() async throws {
    let source = path("note.rtf")
    let text = NSAttributedString(string: "Una lettera su carta A4.")
    let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    try data.write(to: source)

    let made = try await convert(source, to: .pdf, category: .document)
    let size = try XCTUnwrap(try pageSizes(of: made).first)
    XCTAssertEqual(size.width, NSPrintInfo.shared.paperSize.width, accuracy: 0.5)
    XCTAssertEqual(size.height, NSPrintInfo.shared.paperSize.height, accuracy: 0.5)
  }

  func test_thePaperIsThePrintersOrTheLocalesOne() {
    XCTAssertEqual(Paper.size(printer: CGSize(width: 595, height: 842), locale: Locale(identifier: "en_US")), CGSize(width: 595, height: 842))
    XCTAssertEqual(Paper.size(printer: .zero, locale: Locale(identifier: "en_US")), Paper.letter)
    XCTAssertEqual(Paper.size(printer: .zero, locale: Locale(identifier: "it_IT")), Paper.a4)
  }
}
