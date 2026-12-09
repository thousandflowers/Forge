import AppKit
import CoreText
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Reading and writing the text document formats macOS understands.
///
/// AppKit ships readers and writers for HTML, RTF, DOCX and plain text, and
/// Foundation parses Markdown. Nothing here shells out to anything.
enum DocumentText {

  /// Formats that can be read, paired with the reader AppKit uses.
  static let readable: [UTType: NSAttributedString.DocumentType] = {
    let candidates: [(UTType?, NSAttributedString.DocumentType)] = [
      (.plainText, .plain),
      (.html, .html),
      (.rtf, .rtf),
      (UTType("public.rtfd"), .rtfd),
      // Not `.officeOpenXML`: that is Word's reader, and it refuses an ODT.
      (UTType("org.oasis-open.opendocument.text"), .openDocument),
      (UTType("org.openxmlformats.wordprocessingml.document"), .officeOpenXML),
      (UTType("org.openxmlformats.wordprocessingml.document.macroenabled"), .officeOpenXML),
      (UTType("org.openxmlformats.wordprocessingml.template"), .officeOpenXML),
      (UTType("com.microsoft.word.doc"), .docFormat),
    ]
    return candidates.reduce(into: [:]) { result, candidate in
      guard let type = candidate.0 else { return }
      result[type] = candidate.1
    }
  }()

  /// Markdown is read by Foundation rather than AppKit, so it is listed apart.
  static let markdown: UTType? = UTType("net.daringfireball.markdown")

  /// Formats that can be written, paired with the writer.
  ///
  /// Markdown is absent on purpose: Foundation parses it and nothing on the
  /// system writes it back out.
  static let writable: [UTType: NSAttributedString.DocumentType] = {
    let candidates: [(UTType?, NSAttributedString.DocumentType)] = [
      (.plainText, .plain),
      (.html, .html),
      (.rtf, .rtf),
      (UTType("org.openxmlformats.wordprocessingml.document"), .officeOpenXML),
      (UTType("org.oasis-open.opendocument.text"), .openDocument),
      (UTType("com.microsoft.word.doc"), .docFormat),
    ]
    return candidates.reduce(into: [:]) { result, candidate in
      guard let type = candidate.0 else { return }
      result[type] = candidate.1
    }
  }()

  static func canWrite(_ type: UTType) -> Bool {
    // Markdown conforms to plain text, so it would otherwise slip through as
    // writable - and the result would be the rendered words with every mark
    // stripped, in a file called `.md`. Nothing on the system writes Markdown.
    if let markdown, type.conforms(to: markdown) { return false }
    if let epub = Book.type, type.conforms(to: epub) { return true }
    return type.conforms(to: .pdf) || writable.keys.contains { type.conforms(to: $0) }
  }

  // MARK: - Reading

  @MainActor
  static func read(_ url: URL, as type: UTType) throws -> NSAttributedString {
    if let markdown, type.conforms(to: markdown) {
      return try rendered(markdown: try text(in: url))
    }

    if let epub = Book.type, type.conforms(to: epub) { return try Book.read(url) }

    if let email = Email.type, type.conforms(to: email) {
      return NSAttributedString(string: try Email.text(of: url))
    }

    guard let documentType = readable.first(where: { type.conforms(to: $0.key) })?.value else {
      throw ProcessingError.unreadableFormat(type)
    }
    if documentType == .plain {
      return NSAttributedString(string: try text(in: url))
    }
    guard let document = try? NSAttributedString(
      url: url,
      options: [.documentType: documentType],
      documentAttributes: nil
    ) else {
      throw ProcessingError.conversionFailed(reason: "Cannot read \(url.lastPathComponent)")
    }
    return document
  }

  // MARK: - What a document says about itself

  typealias Details = [NSAttributedString.DocumentAttributeKey: Any]

  /// What it is called, and who it gives away.
  private static let title: Set<NSAttributedString.DocumentAttributeKey> = [.title]
  private static let descriptive: Set<NSAttributedString.DocumentAttributeKey> = [
    .title, .author, .subject, .keywords, .company, .copyright, .comment, .editor, .manager, .category,
  ]

  /// The title, author and the rest, to be written onto whatever the document
  /// becomes. Reading the words alone dropped all of it, so a document that
  /// was to keep everything arrived without its author or its name. At the
  /// thorough level only what it is called is kept, as with a PDF.
  @MainActor
  static func details(of url: URL, as type: UTType, keeping policy: PrivacyPolicy) -> Details {
    var all: Details = [:]
    if let epub = Book.type, type.conforms(to: epub) {
      all = Book.details(of: url)
    } else {
      guard let documentType = readable.first(where: { type.conforms(to: $0.key) })?.value else { return [:] }
      var read: NSDictionary?
      _ = try? NSAttributedString(url: url, options: [.documentType: documentType], documentAttributes: &read)
      all = (read as? Details) ?? [:]
    }
    let wanted = policy == .stripAll ? title : descriptive
    return all.filter { wanted.contains($0.key) }
  }

  // MARK: - Plain text, in whatever it was saved as

  /// The words in a text file. UTF-8 where it is UTF-8; otherwise the encoding
  /// is worked out, with Windows' Latin-1 tried first: left to the default, a
  /// file from an older Windows program was read as Mac Roman and "Café" came
  /// back "CafÈ". A file that is not text at all - a picture renamed .txt -
  /// is refused rather than typed out as whatever its bytes happen to spell.
  static func text(in url: URL) throws -> String {
    let data = try Data(contentsOf: url)
    if let utf8 = String(data: data, encoding: .utf8) { return utf8 }

    let startsLikeUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
    guard startsLikeUTF16 || !data.prefix(8192).contains(0) else {
      throw ProcessingError.conversionFailed(
        reason: "\(url.lastPathComponent) is not text: it holds something else under that name."
      )
    }
    var converted: NSString?
    let found = NSString.stringEncoding(
      for: data,
      encodingOptions: [
        .suggestedEncodingsKey: [String.Encoding.windowsCP1252.rawValue],
        .allowLossyKey: false,
      ],
      convertedString: &converted,
      usedLossyConversion: nil
    )
    guard found != 0, let converted else {
      throw ProcessingError.conversionFailed(reason: "\(url.lastPathComponent) is in an encoding Forge cannot work out.")
    }
    return converted as String
  }

  // MARK: - Markdown, as what it means

  /// Markdown read for its meaning rather than its characters: a heading is
  /// larger and bold, emphasis is emphasis, a list item has a bullet, and the
  /// hashes and asterisks are gone. Read inline only, as it was, a heading
  /// reached a Word file as a line beginning with a hash.
  @MainActor
  private static func rendered(markdown source: String) throws -> NSAttributedString {
    let parsed = try AttributedString(markdown: source, options: .init(interpretedSyntax: .full))
    let base = NSFont.systemFontSize
    let headingScale: [CGFloat] = [2.0, 1.5, 1.25, 1.1, 1.0, 1.0]
    let spaced = NSMutableParagraphStyle()
    spaced.paragraphSpacing = base * 0.6

    let result = NSMutableAttributedString()
    var previous: PresentationIntent?
    var started = false

    for run in parsed.runs {
      let block = run.presentationIntent
      var font = NSFont.systemFont(ofSize: base)
      var isListItem = false
      var row: Int?
      for component in block?.components ?? [] {
        switch component.kind {
        case .header(let level):
          font = NSFont.boldSystemFont(ofSize: base * headingScale[min(max(level, 1), headingScale.count) - 1])
        case .codeBlock:
          font = NSFont.monospacedSystemFont(ofSize: base, weight: .regular)
        case .listItem:
          isListItem = true
        case .tableRow(let index):
          row = index
        case .tableHeaderRow:
          row = -1
          font = NSFont.boldSystemFont(ofSize: base)
        default:
          break
        }
      }
      if let inline = run.inlinePresentationIntent {
        if inline.contains(.code) { font = NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular) }
        if inline.contains(.stronglyEmphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        if inline.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
      }

      if started, block != previous {
        // A new block is a new line; the next cell of the same table row is
        // the same line, a tab along.
        let sameRow = row != nil && previous?.components.contains { component in
          if case .tableRow(let index) = component.kind { return index == row }
          if case .tableHeaderRow = component.kind { return row == -1 }
          return false
        } == true
        result.append(NSAttributedString(string: sameRow ? "\t" : "\n"))
        if isListItem, !sameRow { result.append(NSAttributedString(string: "\u{2022} ", attributes: [.font: font])) }
      } else if !started, isListItem {
        result.append(NSAttributedString(string: "\u{2022} ", attributes: [.font: font]))
      }
      started = true
      previous = block

      var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: spaced]
      if let link = run.link { attributes[.link] = link }
      result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
    }
    return result
  }

  // MARK: - Writing

  @MainActor
  static func write(
    _ document: NSAttributedString, to output: URL, as type: UTType, details: Details = [:]
  ) throws {
    guard canWrite(type) else {
      throw ProcessingError.unsupportedConversion(from: .plainText, to: type)
    }
    if type.conforms(to: .pdf) {
      return try writePDF(document, to: output, details: details)
    }

    if let epub = Book.type, type.conforms(to: epub) {
      // Never by the name Forge is writing it under for now.
      let first = document.string.split(whereSeparator: \.isNewline).first.map { String($0.prefix(80)) } ?? "Untitled"
      return try Book.data(document, details: details, fallbackTitle: first).write(to: output, options: .atomic)
    }

    guard let documentType = writable.first(where: { type.conforms(to: $0.key) })?.value else {
      throw ProcessingError.unsupportedConversion(from: .plainText, to: type)
    }

    if documentType == .plain {
      try document.string.write(to: output, atomically: true, encoding: .utf8)
      return
    }

    let data = try document.data(
      from: NSRange(location: 0, length: document.length),
      documentAttributes: details.merging([.documentType: documentType]) { _, type in type }
    )
    try data.write(to: output, options: .atomic)
  }

  /// Lay the text out with CoreText and paginate it into a PDF.
  ///
  /// Going through the print system would work too, but it needs a print
  /// dialogue's worth of state for something that is really just typesetting.
  private static func writePDF(_ document: NSAttributedString, to output: URL, details: Details = [:]) throws {
    // The paper this Mac prints on, with a margin wide enough to read.
    let page = CGRect(origin: .zero, size: Paper.size)
    let margin: CGFloat = 54
    let textArea = page.insetBy(dx: margin, dy: margin)

    var mediaBox = page
    var information: [CFString: Any] = [:]
    if let title = details[.title] as? String { information[kCGPDFContextTitle] = title }
    if let author = details[.author] as? String { information[kCGPDFContextAuthor] = author }
    if let subject = details[.subject] as? String { information[kCGPDFContextSubject] = subject }
    guard let context = CGContext(output as CFURL, mediaBox: &mediaBox, information as CFDictionary) else {
      throw ProcessingError.conversionFailed(reason: "Cannot create \(output.lastPathComponent)")
    }

    let framesetter = CTFramesetterCreateWithAttributedString(document)
    let path = CGPath(rect: textArea, transform: nil)
    var start = 0
    let length = document.length

    repeat {
      context.beginPDFPage(nil)
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(page)

      let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: start, length: 0), path, nil)
      CTFrameDraw(frame, context)

      let visible = CTFrameGetVisibleStringRange(frame)
      context.endPDFPage()

      // A page that fits nothing would loop for ever.
      guard visible.length > 0 else { break }
      start += visible.length
    } while start < length

    context.closePDF()
  }
}
