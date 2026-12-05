import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Forge

/// `_srgb`: the picture's colours carried into sRGB, pixel by pixel, and the
/// file saying so. Not the same numbers under another name.
final class SRGBWordTests: BaseTestCase {
  /// A colour both spaces can show, so nothing is clipped on the way: what
  /// comes out is what the conversion made of it.
  private static let inP3: [CGFloat] = [0.5, 0.25, 0.25, 1]

  private static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

  /// The numbers as they are written, with nothing converted.
  private static var asWritten: [Int] { inP3.prefix(3).map { Int(($0 * 255).rounded()) } }

  /// The same colour as sRGB writes it, from ColorSync and not from Forge.
  private static var inSRGB: [Int] {
    let colour = CGColor(colorSpace: p3, components: inP3)!.converted(to: srgb, intent: .relativeColorimetric, options: nil)!
    return colour.components!.prefix(3).map { Int(($0 * 255).rounded()) }
  }

  /// One flat colour, in the space given, at eight or sixteen bits.
  private func picture(_ name: String, in space: CGColorSpace = SRGBWordTests.p3, bits: Int = 8, metadata: [CFString: Any]? = nil) throws -> URL {
    let width = 64, height = 48
    let info = bits == 16
      ? CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
      : CGImageAlphaInfo.premultipliedLast.rawValue
    let context = try XCTUnwrap(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0, space: space, bitmapInfo: info
    ))
    context.setFillColor(try XCTUnwrap(CGColor(colorSpace: space, components: Self.inP3)))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try XCTUnwrap(context.makeImage())
    let url = path(name)
    let type = try XCTUnwrap(UTType(filenameExtension: url.pathExtension))
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, metadata as CFDictionary?)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return url
  }

  /// What a file is, as the few things these tests ask about.
  private struct Made {
    let space: CGColorSpace?
    let bits: Int
    let width: Int
    /// The middle pixel, as the file's own space writes it: nothing converted
    /// on the way to being read.
    let pixel: [Int]
    let properties: [CFString: Any]

    init(_ url: URL) throws {
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
      properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
      space = image.colorSpace
      bits = image.bitsPerComponent
      width = image.width
      var bytes = [UInt8](repeating: 0, count: 4)
      let context = try XCTUnwrap(CGContext(
        data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: try XCTUnwrap(image.colorSpace), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ))
      context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
      pixel = bytes.prefix(3).map(Int.init)
    }

    var isSRGB: Bool { space?.name == CGColorSpace.sRGB }
    var isP3: Bool { space?.name == CGColorSpace.displayP3 }
    var profile: String { properties[kCGImagePropertyProfileName] as? String ?? "" }
  }

  /// What comes of a picture called that, done as its name says.
  private func made(of source: URL, as format: UTType? = nil) async throws -> Made {
    let name = source.lastPathComponent
    let said = NameTokens.applying(to: [], from: name)
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: RulePreset(name: "words", description: "", category: .image, actions: (format.map { [.convertFormat(to: $0)] } ?? []) + said),
      destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString.prefix(6))")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, "\(name): \(entry.errorMessage ?? "")")
    return try Made(try XCTUnwrap(entry.outputURL))
  }

  private func assertSRGBColour(_ made: Made, within tolerance: Int = 3, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(made.isSRGB, "it says \(made.space?.name as String? ?? "nothing")", file: file, line: line)
    for (got, wanted) in zip(made.pixel, Self.inSRGB) {
      XCTAssertLessThanOrEqual(abs(got - wanted), tolerance, "\(made.pixel) is not \(Self.inSRGB)", file: file, line: line)
    }
  }

  // MARK: - The word

  func test_theWord() throws {
    let tool = try XCTUnwrap(Tool(word: "srgb"))
    XCTAssertEqual(tool.word, "srgb")
    XCTAssertEqual(Tool(word: "sRGB"), tool, "in capitals or not")
    XCTAssertEqual(tool.kind.kinds, [.image])
    XCTAssertNil(Tool(word: "srgb2"), "a second go at a name is not a word")
    XCTAssertNil(Tool(word: "rgb"))
  }

  /// The fixture is what it is meant to be: the two spaces write this colour
  /// with different numbers, or nothing below proves anything.
  func test_theColourIsWrittenDifferentlyInTheTwoSpaces() {
    XCTAssertGreaterThan(zip(Self.asWritten, Self.inSRGB).map { abs($0 - $1) }.max() ?? 0, 5)
  }

  // MARK: - What it does

  /// The pixels are converted and the file says sRGB.
  func test_srgb_convertsAWideGamutPicture() async throws {
    let made = try await made(of: try picture("shot_srgb.png"))
    assertSRGBColour(made)
    XCTAssertTrue(made.profile.contains("sRGB"), "the profile written in it is \(made.profile)")
  }

  /// Without the word a wide-gamut picture stays as it was, numbers and all.
  func test_withoutTheWord_aWideGamutPictureKeepsItsSpace() async throws {
    let made = try await made(of: try picture("shot_32px.png"))
    XCTAssertTrue(made.isP3)
    XCTAssertEqual(made.width, 32)
    for (got, wanted) in zip(made.pixel, Self.asWritten) { XCTAssertLessThanOrEqual(abs(got - wanted), 1) }
  }

  /// A JPEG too, which keeps its profile in another place.
  func test_srgb_inAJPEG() async throws {
    let made = try await made(of: try picture("photo_srgb.jpg"))
    assertSRGBColour(made, within: 5)
    XCTAssertTrue(made.profile.contains("sRGB"), made.profile)
  }

  /// And on the way to another format.
  func test_srgb_onTheWayToAnotherFormat() async throws {
    let made = try await made(of: try picture("photo_srgb.png"), as: .jpeg)
    assertSRGBColour(made, within: 5)
  }

  /// A picture that is sRGB already comes out with the numbers it had.
  func test_srgb_leavesAnSRGBPictureAsItWas() async throws {
    let made = try await made(of: try picture("plain_srgb.png", in: Self.srgb))
    XCTAssertTrue(made.isSRGB)
    for (got, wanted) in zip(made.pixel, Self.asWritten) { XCTAssertLessThanOrEqual(abs(got - wanted), 1) }
  }

  /// Sixteen bits a channel stay sixteen.
  func test_srgb_keepsSixteenBits() async throws {
    let made = try await made(of: try picture("deep_srgb.png", bits: 16))
    XCTAssertEqual(made.bits, 16)
    assertSRGBColour(made)
  }

  // MARK: - With other words

  func test_srgb_withAWidth() async throws {
    let made = try await made(of: try picture("shot_32px_srgb.png"))
    XCTAssertEqual(made.width, 32)
    assertSRGBColour(made)
  }

  /// In either order, and with what `_privacy` takes taken.
  func test_srgb_withPrivacy() async throws {
    let tags: [CFString: Any] = [
      kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "Mario Rossi"] as [CFString: Any],
      kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45.4408, kCGImagePropertyGPSLongitude: 12.3155] as [CFString: Any],
    ]
    for name in ["screenshot_srgb_privacy.jpg", "screenshot_privacy_srgb.jpg"] {
      let made = try await made(of: try picture(name, metadata: tags))
      assertSRGBColour(made, within: 5)
      XCTAssertNil(made.properties[kCGImagePropertyGPSDictionary], name)
      XCTAssertNil((made.properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFArtist], name)
    }
  }

  /// A size that is searched for writes the picture again and again: every
  /// time in sRGB.
  func test_srgb_withASizeToFit() async throws {
    let made = try await made(of: try picture("big_srgb_max2kb.jpg"))
    assertSRGBColour(made, within: 8)
  }

  /// Through cwebp, where this Mac has it.
  func test_srgb_inAWebP() async throws {
    try XCTSkipIf(ExternalTools.locate("cwebp") == nil, "no cwebp on this Mac")
    let made = try await made(of: try picture("shot_srgb.png"), as: try XCTUnwrap(UTType("org.webmproject.webp")))
    // A WebP with no profile in it is read as sRGB.
    XCTAssertFalse(made.isP3)
    for (got, wanted) in zip(made.pixel, Self.inSRGB) { XCTAssertLessThanOrEqual(abs(got - wanted), 6, "\(made.pixel) is not \(Self.inSRGB)") }
  }

  // MARK: - Where it is found

  /// Not for a film, a sound or a PDF.
  func test_srgb_isForPicturesOnly() throws {
    let tool = try XCTUnwrap(Tool(word: "srgb"))
    XCTAssertTrue(tool.suits(.png) && tool.suits(.jpeg) && tool.suits(.heic))
    XCTAssertFalse(tool.suits(.mpeg4Movie))
    XCTAssertFalse(tool.suits(.mp3))
    XCTAssertFalse(tool.suits(.pdf))
  }

  func test_srgb_isInTheListOfWords() throws {
    let entry = try XCTUnwrap(Vocabulary.all().first { $0.word == "srgb" })
    XCTAssertTrue(entry.applies, "nothing in it to change first")
    XCTAssertTrue(entry.suits(.image))
    XCTAssertFalse(entry.suits(.video))
  }

  /// A preset keeps it, and reads it back.
  func test_srgb_survivesBeingSaved() throws {
    let tool = try XCTUnwrap(Tool(word: "srgb"))
    let preset = RulePreset(name: "web", description: "", category: .image, actions: [.tool(tool)])
    XCTAssertEqual(try JSONDecoder().decode(RulePreset.self, from: JSONEncoder().encode(preset)), preset)
  }

  /// What is made for the web is made in the web's colours.
  func test_theWordsForTheWeb_areInSRGB() throws {
    let tool = try XCTUnwrap(Tool(word: "srgb"))
    for word in ["igpost", "story", "email"] {
      let entry = try XCTUnwrap(ReadyWords.entries.first { $0.preset.nameTrigger == word })
      XCTAssertTrue(entry.preset.actions.tools.contains(tool), word)
      XCTAssertTrue(entry.preset.description.contains("sRGB"), "\(word) says so: \(entry.preset.description)")
    }
  }

  // MARK: - Every way of saying it

  private func ask(_ arguments: [String: Any]) async throws -> (text: String, isError: Bool) {
    let server = MCPServer(presets: { [] }, coordinator: coordinator())
    let answer = await server.answer(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "convert", "arguments": arguments]])
    let result = try XCTUnwrap(answer?["result"] as? [String: Any])
    return (try XCTUnwrap((result["content"] as? [[String: String]])?.first?["text"]), try XCTUnwrap(result["isError"] as? Bool))
  }

  /// `forge convert --do srgb`.
  func test_srgb_fromTheCommandLine() throws {
    let tool = try XCTUnwrap(Tool(word: "srgb"))
    let preset = try ForgeCommand.Convert.parse(["a.png", "--do", "srgb"]).recipe.resolve(saved: [])
    XCTAssertEqual(preset.actions.tools, [tool])
  }

  /// The assistant's `do`.
  func test_srgb_fromTheMCPServer() async throws {
    let source = try picture("shot.png")
    let made = try await ask(["files": [source.path], "do": ["srgb"], "out": path("out").path])
    XCTAssertFalse(made.isError, made.text)
    assertSRGBColour(try Made(URL(fileURLWithPath: made.text)))
  }

  /// On a folder's name, for every picture in it.
  func test_srgb_onAFoldersName() async throws {
    let root = try folder("Trip_srgb")
    try FileManager.default.moveItem(at: try picture("photo.png"), to: root.appendingPathComponent("photo.png"))
    let made = try await ask(["files": [root.path]])
    XCTAssertFalse(made.isError, made.text)
    let out = path("Trip (Forge)")
    let name = try XCTUnwrap(contents(of: out).first { $0.hasSuffix(".png") }, "\(contents(of: out))")
    assertSRGBColour(try Made(out.appendingPathComponent(name)))
  }

  /// Typed onto a film, it is passed over with the reason, and the word
  /// beside it is done.
  func test_srgb_typedOntoAFilm_isPassedOverAndSaid() {
    let said = NameReport("clip_srgb_mute.mp4", before: "clip.mp4", presets: [])
    XCTAssertEqual(said.notes.map(\.line), ["_srgb skipped: only for images", "_mute"])
    XCTAssertEqual(said.read.tools, [.mute])
  }

  /// `_igpost` on a wide-gamut photo, start to end.
  func test_igpost_onAWideGamutPhoto() async throws {
    let entry = try XCTUnwrap(ReadyWords.entries.first { $0.preset.nameTrigger == "igpost" })
    let done = try await coordinator().processFile(
      try ProcessableFile(url: try picture("holiday.png")), with: entry.preset, destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    XCTAssertEqual(done.status, .completed, done.errorMessage ?? "")
    let made = try Made(try XCTUnwrap(done.outputURL))
    XCTAssertEqual(made.width, 1080)
    assertSRGBColour(made, within: 5)
  }
}
