import XCTest
@testable import Forge

/// Nothing Forge starts can reach a network. Checked against a listener on
/// this Mac: a tool that got through would be heard.
final class OfflineTests: BaseTestCase {

  private var listener: Listener!

  override func setUpWithError() throws {
    try super.setUpWithError()
    listener = try Listener()
  }

  override func tearDownWithError() throws {
    listener = nil
    try super.tearDownWithError()
  }

  private let curl = URL(fileURLWithPath: "/usr/bin/curl")

  /// The listener hears a caller that is let through, or this proves nothing.
  func test_theListenerHearsACallerOutsideTheSandbox() throws {
    let process = Process()
    process.executableURL = curl
    process.arguments = ["-s", "-m", "3", "-o", "/dev/null", listener.address]
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    XCTAssertTrue(listener.wasCalled, "nothing reached the listener even without a sandbox")
  }

  func test_aToolThatIsRunCannotCallOut() {
    XCTAssertThrowsError(try ExternalTools.run(curl, ["-s", "-m", "3", "-o", "/dev/null", listener.address]))
    XCTAssertFalse(listener.wasCalled, "a tool Forge ran reached the network")
  }

  func test_aToolThatIsAskedCannotCallOut() {
    _ = ExternalTools.answer(of: curl, ["-s", "-m", "3", listener.address])
    XCTAssertFalse(listener.wasCalled, "a tool Forge asked a question of reached the network")
  }

  /// And it can still do its work: read a file, write another.
  func test_aToolStillReadsAndWritesFiles() throws {
    let source = path("a.txt")
    try Data("hello".utf8).write(to: source)
    try ExternalTools.run(URL(fileURLWithPath: "/bin/cp"), [source.path, path("b.txt").path])
    XCTAssertEqual(try String(contentsOf: path("b.txt"), encoding: .utf8), "hello")
  }

  /// A document that names a picture on a server is converted without the
  /// server hearing of it, and keeps the picture that sits beside it -
  /// which pandoc's own `--sandbox` would have dropped too.
  func test_aDocumentNamingARemotePicture_doesNotFetchIt_andKeepsTheLocalOne() throws {
    try XCTSkipIf(ExternalTools.locate("pandoc") == nil, "pandoc is not installed")
    let pandoc = try XCTUnwrap(ExternalTools.locate("pandoc"))
    try Fixture.image(at: path("beside.png"), width: 40, height: 40)
    let source = path("note.md")
    try Data("# Note\n\n![here](beside.png)\n\n![there](\(listener.address)tracker.png)\n".utf8).write(to: source)
    let output = path("note.docx")

    // The arguments Forge hands pandoc for a document, through the same door.
    try ExternalTools.run(pandoc, ["--standalone", "--resource-path", workspace.path, source.path, "-o", output.path])

    XCTAssertFalse(listener.wasCalled, "converting a document fetched a picture from a server")
    let listing = ExternalTools.answer(of: URL(fileURLWithPath: "/usr/bin/unzip"), ["-l", output.path])
    XCTAssertTrue(listing.contains("word/media/"), "the picture beside the document was left out:\n\(listing)")
  }

  /// Quick Look is the one tool run outside the sandbox, because it makes its
  /// own. What was measured when that was decided, kept measured: an Office
  /// file linking to a picture on a server is drawn without the server
  /// hearing of it.
  func test_anOfficeFileLinkingToARemotePicture_isDrawnWithoutFetchingIt() async throws {
    let source = path("linked.docx")
    try Zip.data(Self.docx(linkingTo: "\(listener.address)tracker.png")).write(to: source)

    try await Drawn.office(source, to: path("linked.pdf"))

    XCTAssertFalse(listener.wasCalled, "drawing an Office file fetched a picture from a server")
    XCTAssertGreaterThan(size(of: path("linked.pdf")), 0)
  }

  /// The least a .docx can be, with one picture that is a link.
  private static func docx(linkingTo address: String) -> [Zip.Entry] {
    let package = "http://schemas.openxmlformats.org/package/2006", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let drawing = "http://schemas.openxmlformats.org/drawingml/2006"
    let parts = [
      "[Content_Types].xml": #"<Types xmlns="\#(package)/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#,
      "_rels/.rels": #"<Relationships xmlns="\#(package)/relationships"><Relationship Id="rId1" Type="\#(office)/officeDocument" Target="word/document.xml"/></Relationships>"#,
      "word/_rels/document.xml.rels": #"<Relationships xmlns="\#(package)/relationships"><Relationship Id="rId5" Type="\#(office)/image" Target="\#(address)" TargetMode="External"/></Relationships>"#,
      "word/document.xml": #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="\#(office)" xmlns:wp="\#(drawing)/wordprocessingDrawing" xmlns:a="\#(drawing)/main" xmlns:pic="\#(drawing)/picture"><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p><w:p><w:r><w:drawing><wp:inline><wp:extent cx="1000000" cy="1000000"/><wp:docPr id="1" name="p"/><a:graphic><a:graphicData uri="\#(drawing)/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="0" name="p"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:link="rId5"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="1000000" cy="1000000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p></w:body></w:document>"#,
    ]
    let head = #"<?xml version="1.0" encoding="UTF-8"?>"#
    return parts.sorted { $0.key < $1.key }.map { Zip.Entry(name: $0.key, data: Data((head + $0.value).utf8)) }
  }

  /// The source files that say `word`, by name.
  private func sources(saying word: String) throws -> [String] {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Sources/Forge")
    let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    XCTAssertGreaterThan(files.count, 100, "the sources were not found at \(root.path)")
    return files
      .filter { (try? String(contentsOf: $0, encoding: .utf8))?.contains(word) ?? false }
      .map(\.lastPathComponent).sorted()
  }

  /// One way in. A `Process()` made anywhere else is a tool that can call out.
  /// The other is pmset, which puts the Mac to sleep when a batch ends and is
  /// handed no file.
  func test_everyToolIsStartedThroughTheOneDoor() throws {
    XCTAssertEqual(try sources(saying: "Process()"), ["ExternalTools.swift", "WhenFinished.swift"])
  }

  /// What the README says goes over the network, and nothing else: the list of
  /// presets, and a tool somebody pressed Download for. A third file here is a
  /// third thing to write down there.
  func test_onlyTheStoreAndTheToolboxAskTheNetwork() throws {
    XCTAssertEqual(try sources(saying: "URLSession"), ["PresetGallery.swift", "Toolbox.swift"])
  }
}

/// A socket on this Mac that remembers whether anybody called.
private final class Listener {
  private let descriptor: Int32
  let address: String

  init() throws {
    let made = socket(AF_INET, SOCK_STREAM, 0)
    descriptor = made
    var name = sockaddr_in()
    name.sin_family = sa_family_t(AF_INET)
    name.sin_addr.s_addr = inet_addr("127.0.0.1")
    name.sin_port = 0
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &name) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(made, $0, length) == 0 && getsockname(made, $0, &length) == 0 }
    }
    address = "http://127.0.0.1:\(UInt16(bigEndian: name.sin_port))/"
    guard made >= 0, bound, listen(made, 4) == 0 else { throw XCTSkip("cannot listen on this machine") }
    _ = fcntl(made, F_SETFL, O_NONBLOCK)
  }

  /// Whether a connection is waiting: one is, as soon as a caller gets through.
  var wasCalled: Bool {
    let caller = accept(descriptor, nil, nil)
    guard caller >= 0 else { return false }
    close(caller)
    return true
  }

  deinit { close(descriptor) }
}
