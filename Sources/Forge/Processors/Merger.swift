import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Puts the copies a split wrote into one file.
enum Merger {
  /// One PDF, a page per copy: images become pages, PDFs contribute theirs.
  ///
  /// A picture is put on a page the size of the document it joins, its first
  /// page's, or on this Mac's paper where there is no document: it used to
  /// keep its pixels as points, 1600 × 1200 after pages of Letter.
  static func pdf(from sources: [URL], to destination: URL) throws {
    let document = PDFDocument()
    // Opened as a PDF only where it is one: a photo asked first made
    // CoreGraphics log an error for every picture.
    let documents = sources.map { isPDF($0) ? PDFDocument(url: $0) : nil }
    let reference = documents.lazy.compactMap { $0?.page(at: 0)?.bounds(for: .mediaBox).size }.first ?? Paper.size
    for (source, existing) in zip(sources, documents) {
      if let existing {
        for index in 0..<existing.pageCount {
          if let page = existing.page(at: index) { document.insert(page, at: document.pageCount) }
        }
      } else if let image = NSImage(contentsOf: source), let page = page(of: image, on: reference) {
        document.insert(page, at: document.pageCount)
      } else {
        throw ProcessingError.conversionFailed(reason: "\(source.lastPathComponent) cannot be put into a PDF")
      }
    }
    guard document.pageCount > 0 else {
      throw ProcessingError.conversionFailed(reason: "Nothing to merge")
    }
    guard document.write(to: destination) else {
      throw ProcessingError.conversionFailed(reason: "The merged PDF could not be written")
    }
  }

  /// The picture whole on a page of that size, turned the way the picture is.
  private static func page(of image: NSImage, on reference: CGSize) -> PDFPage? {
    let box = CGRect(origin: .zero, size: Paper.page(reference, for: image.size))
    return PDFPage(image: image, options: [.mediaBox: NSValue(rect: box), .upscaleIfSmaller: true])
  }

  /// A PDF says so in its first kilobyte, whatever it is called.
  private static func isPDF(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    return (try? handle.read(upToCount: 1024))?.range(of: Data("%PDF".utf8)) != nil
  }
}
