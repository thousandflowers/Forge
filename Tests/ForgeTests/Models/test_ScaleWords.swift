import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Forge

/// The words for scale: a share of what it is (`_50pct`, `_half`), or the
/// density its DPI says it was drawn for (`_1x`, `_2x`).
final class ScaleWordTests: XCTestCase {
  func test_theWords() {
    XCTAssertEqual(Tool(word: "50pct"), .scale(50))
    XCTAssertEqual(Tool(word: "half"), .scale(50))
    XCTAssertEqual(Tool(word: "25pct"), .scale(25))
    XCTAssertEqual(Tool(word: "150pct"), .scale(150))
    XCTAssertEqual(Tool(word: "1x"), .density(1))
    XCTAssertEqual(Tool(word: "2X"), .density(2))
  }

  func test_whatIsNotAScale() {
    for word in ["0pct", "100pct", "401pct", "pct", "50%", "0x", "3x", "10x", "x", "halves", "1.5x"] {
      XCTAssertNil(Tool(word: word), word)
    }
  }

  func test_aScaleIsWrittenAsItIsRead() {
    for tool in [Tool.scale(50), .scale(25), .scale(150), .density(1), .density(2)] {
      XCTAssertEqual(Tool(word: tool.word), tool, tool.word)
    }
    XCTAssertEqual(Tool.scale(50).word, "50pct")
    XCTAssertEqual(Tool.density(1).word, "1x")
  }

  /// A digit and an x, a number and two letters: the words that were there
  /// before still mean what they meant.
  func test_theWordsThatLookLikeThemAreStillThemselves() {
    for word in ["2up", "4k", "720p", "upscale2x", "speed2x", "slowmo2x", "crop1x1", "grid2x2", "dpi300"] {
      let tool = Tool(word: word)
      XCTAssertNotNil(tool, word)
      XCTAssertEqual(tool?.word, word)
      XCTAssertFalse([.scale, .density].contains(tool?.kind), word)
    }
  }

  /// A share is for pictures and films. A density is read from a picture's
  /// DPI, and a film has none.
  func test_whatTheyAreFor() {
    XCTAssertTrue(Tool.scale(50).suits(.png))
    XCTAssertTrue(Tool.scale(50).suits(.mpeg4Movie))
    XCTAssertFalse(Tool.scale(50).suits(.mp3))
    XCTAssertFalse(Tool.scale(50).suits(.pdf))
    XCTAssertTrue(Tool.density(1).suits(.png))
    XCTAssertFalse(Tool.density(1).suits(.mpeg4Movie))
  }

  func test_inAName() {
    XCTAssertEqual(NameTokens.read("shot_half.png").tools, [.scale(50)])
    XCTAssertEqual(NameTokens.read("shot_1x.png").tools, [.density(1)])
    XCTAssertEqual(NameTokens.read("clip_50pct.mov").tools, [.scale(50)])
    XCTAssertEqual(NameReport("clip_1x.mov", before: "clip.mov").lines, ["_1x skipped: only for images"])
    XCTAssertEqual(NameReport("talk_half.m4a", before: "talk.m4a").lines, ["_half skipped: only for images and videos"])
    // One size at a time: the nearer word is the one.
    XCTAssertEqual(NameTokens.read("shot_1x_half.png").tools, [.scale(50)])
  }

  /// One size at a time, whichever way each was said: what the name says
  /// takes the place of what the preset had.
  func test_aShareTakesThePlaceOfAWidth_andAWidthOfAShare() {
    let wide: [Forge.Operation] = [.convertFormat(to: .jpeg), .resize(width: 1280, height: nil, fitMode: .proportional)]
    XCTAssertEqual(NameTokens.applying(NameTokens.read("photo_half.png"), to: wide, of: .png).sizes, [.tool(.scale(50))])
    XCTAssertEqual(NameTokens.applying(NameTokens.read("photo_1x.png"), to: wide, of: .png).sizes, [.tool(.density(1))])
    let halved: [Forge.Operation] = [.convertFormat(to: .jpeg), .tool(.scale(50))]
    XCTAssertEqual(NameTokens.applying(NameTokens.read("photo_800px.png"), to: halved, of: .png).sizes, [.resize(width: 800, height: nil, fitMode: .proportional)])
    XCTAssertEqual(wide.adding(.gray).sizes, [.resize(width: 1280, height: nil, fitMode: .proportional)], "another tool leaves the size alone")
  }

  /// A hundredth of a small film is still a film: two pixels, and not none.
  func test_theSmallestFilmFFmpegIsAskedFor() {
    XCTAssertEqual(MediaEdit([.tool(.scale(1))]).ffmpegPicture, ["scale='max(2,trunc(iw*1/200)*2)':'max(2,trunc(ih*1/200)*2)'"])
  }

  // MARK: - What a density comes to

  func test_aDensityIsReadFromTheDPI() throws {
    XCTAssertEqual(try Density.factor(dpi: 144, to: 1), 0.5)
    XCTAssertEqual(try Density.factor(dpi: 216, to: 1), 1.0 / 3, accuracy: 0.0001)
    XCTAssertEqual(try Density.factor(dpi: 216, to: 2), 2.0 / 3, accuracy: 0.0001)
    XCTAssertEqual(try Density.factor(dpi: 288, to: 2), 0.5)
  }

  /// Refused with a sentence, and never guessed at.
  func test_whereThereIsNothingToRead_itIsRefused() {
    XCTAssertThrowsError(try Density.factor(dpi: nil, to: 1)) { XCTAssertEqual($0 as? Density.Refusal, .unsaid(1)) }
    XCTAssertThrowsError(try Density.factor(dpi: 300, to: 1)) { XCTAssertEqual($0 as? Density.Refusal, .noScreen(300, 1)) }
    // What Windows writes in a screenshot: one pixel to a point, by another count.
    XCTAssertThrowsError(try Density.factor(dpi: 96, to: 1)) { XCTAssertEqual($0 as? Density.Refusal, .noScreen(96, 1)) }
    XCTAssertThrowsError(try Density.factor(dpi: 72, to: 1)) { XCTAssertEqual($0 as? Density.Refusal, .already(1)) }
    XCTAssertThrowsError(try Density.factor(dpi: 144, to: 2)) { XCTAssertEqual($0 as? Density.Refusal, .already(2)) }
    XCTAssertThrowsError(try Density.factor(dpi: 72, to: 2)) { XCTAssertEqual($0 as? Density.Refusal, .smaller(1, 2)) }
  }

  func test_aRefusalSaysWhatToUseInstead() {
    XCTAssertEqual(Density.Refusal.unsaid(1).errorDescription, "This picture does not say its DPI, so _1x has nothing to read. _50pct halves it.")
    XCTAssertEqual(Density.Refusal.noScreen(300, 1).errorDescription, "At 300 DPI this is not a picture of a Retina screen, and _1x is for those. _50pct halves it.")
    XCTAssertEqual(Density.Refusal.already(1).errorDescription, "It is 1x already.")
    XCTAssertEqual(Density.Refusal.smaller(1, 2).errorDescription, "This is a 1x picture, and _2x makes nothing larger.")
  }

  /// #69. Made smaller, a screenshot is no longer a 2x picture of anything:
  /// 72. A picture for print keeps the DPI it had.
  func test_theDPIAfterAResize() {
    XCTAssertEqual(Density.dpi(after: 144, density: nil), 72)
    XCTAssertEqual(Density.dpi(after: 216, density: nil), 72)
    XCTAssertEqual(Density.dpi(after: 216, density: 2), 144)
    XCTAssertEqual(Density.dpi(after: 144, density: 1), 72)
    XCTAssertNil(Density.dpi(after: 300, density: nil), "as it was")
    XCTAssertNil(Density.dpi(after: 72, density: nil))
    XCTAssertNil(Density.dpi(after: nil, density: nil))
  }

  // MARK: - In the Resize block and after --resize

  func test_aPercentageInAResize() throws {
    let preset = RulePreset.make(format: .png, resize: ResizeSpec(percent: 50), category: .image)
    XCTAssertTrue(preset.actions.contains(.tool(.scale(50))))
    XCTAssertEqual(preset.resize, ResizeSpec(percent: 50))
    let kept = try JSONDecoder().decode(ResizeSpec.self, from: JSONEncoder().encode(ResizeSpec(percent: 50)))
    XCTAssertEqual(kept.percent, 50)
    // One written before there was a percentage.
    let old = try JSONDecoder().decode(ResizeSpec.self, from: Data(#"{"width":800,"fitMode":"proportional"}"#.utf8))
    XCTAssertEqual(old, ResizeSpec(width: 800, height: nil, fitMode: .proportional))
  }
}

/// What comes out, in pixels and in DPI.
final class ScaleConversionTests: BaseTestCase {
  private func picture(_ name: String, width: Int, height: Int, dpi: Double?) throws -> URL {
    let url = path(name)
    let context = try XCTUnwrap(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let type = try XCTUnwrap(UTType(filenameExtension: url.pathExtension))
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    let properties = dpi.map { [kCGImagePropertyDPIWidth: $0, kCGImagePropertyDPIHeight: $0] as CFDictionary }
    CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), properties)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return url
  }

  private func said(by url: URL) throws -> (width: Int, height: Int, dpi: Double?) {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    return (properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0,
            (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue)
  }

  private func convert(_ source: URL, _ actions: [Forge.Operation]) async throws -> ProcessingHistory {
    try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: RulePreset(name: "Scale", description: "", category: .image, actions: actions),
      destinationMode: .copyTo,
      destinationURL: try folder("out-\(UUID().uuidString.prefix(6))")
    ) { _ in }
  }

  private func made(_ source: URL, _ actions: [Forge.Operation], file: StaticString = #filePath, line: UInt = #line) async throws -> (width: Int, height: Int, dpi: Double?) {
    let entry = try await convert(source, actions)
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "", file: file, line: line)
    return try said(by: try XCTUnwrap(entry.outputURL, file: file, line: line))
  }

  /// The screenshot somebody on Reddit asked about: 2400 wide at 144 DPI.
  func test_aRetinaScreenshotAt1x_isHalfThePixels_at72() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let out = try await made(shot, [.tool(.density(1))])
    XCTAssertEqual([out.width, out.height], [1200, 750])
    XCTAssertEqual(out.dpi, 72)
  }

  func test_a3xScreenshot_at1xAndAt2x() async throws {
    let shot = try picture("shot3.png", width: 3600, height: 2250, dpi: 216)
    let one = try await made(shot, [.tool(.density(1))])
    XCTAssertEqual([one.width, one.height], [1200, 750])
    XCTAssertEqual(one.dpi, 72)
    let two = try await made(shot, [.tool(.density(2))])
    XCTAssertEqual([two.width, two.height], [2400, 1500])
    XCTAssertEqual(two.dpi, 144)
  }

  func test_half_isHalfThePixels() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let out = try await made(shot, [.tool(.scale(50))])
    XCTAssertEqual([out.width, out.height], [1200, 750])
    XCTAssertEqual(out.dpi, 72, "a screenshot made smaller is at 72")
    let quarter = try await made(shot, [.tool(.scale(25))])
    XCTAssertEqual([quarter.width, quarter.height], [600, 375])
  }

  /// #69: `b_1200px.png` came out 1200 wide and still marked 144 DPI, so it
  /// opened at half its size.
  func test_aScreenshotResizedByWidth_isAt72() async throws {
    let shot = try picture("b.png", width: 2400, height: 1500, dpi: 144)
    let out = try await made(shot, [.resize(width: 1200, height: nil, fitMode: .proportional)])
    XCTAssertEqual(out.width, 1200)
    XCTAssertEqual(out.dpi, 72)
    let jpeg = try await made(shot, [.convertFormat(to: .jpeg), .resize(width: 1200, height: nil, fitMode: .proportional)])
    XCTAssertEqual(jpeg.dpi, 72)
  }

  /// A picture for print keeps the DPI it was given, as Photoshop leaves it.
  func test_aPictureForPrintKeepsItsDPI() async throws {
    let photo = try picture("photo.jpg", width: 3000, height: 2000, dpi: 300)
    let out = try await made(photo, [.tool(.scale(50))])
    XCTAssertEqual([out.width, out.height], [1500, 1000])
    XCTAssertEqual(out.dpi, 300)
  }

  /// Not resized, a screenshot is the 2x picture it was.
  func test_whatIsNotResizedKeepsItsDPI() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let out = try await made(shot, [.convertFormat(to: .jpeg)])
    XCTAssertEqual(out.width, 2400)
    XCTAssertEqual(out.dpi, 144)
  }

  /// Cropped or turned it has other sides, and every pixel it keeps is the
  /// pixel it was: still a 2x picture.
  func test_whatIsCroppedOrTurnedKeepsItsDPI() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let cropped = try await made(shot, [.tool(try XCTUnwrap(Tool(word: "crop1x1")))])
    XCTAssertEqual([cropped.width, cropped.height], [1500, 1500])
    XCTAssertEqual(cropped.dpi, 144)
    let turned = try await made(shot, [.tool(try XCTUnwrap(Tool(word: "rotate90")))])
    XCTAssertEqual([turned.width, turned.height], [1500, 2400])
    XCTAssertEqual(turned.dpi, 144)
  }

  /// Half of what is left of it after the crop, and not half of what it was.
  func test_aDensityAfterACrop_isOfWhatIsLeft() async throws {
    let shot = try picture("shot.png", width: 3000, height: 2000, dpi: 144)
    let out = try await made(shot, [.tool(try XCTUnwrap(Tool(word: "crop1x1"))), .tool(.density(1))])
    XCTAssertEqual([out.width, out.height], [1000, 1000])
    XCTAssertEqual(out.dpi, 72)
  }

  /// Made smaller to fit under a size, it is made smaller all the same.
  func test_aScreenshotShrunkToFitUnderASize_isAt72() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let whole = try await convert(shot, [])
    let bytes = try XCTUnwrap(try XCTUnwrap(whole.outputURL).resourceValues(forKeys: [.fileSizeKey]).fileSize)
    let out = try await made(shot, [.limitSize(bytes: bytes * 7 / 10)])
    XCTAssertLessThan(out.width, 2400)
    XCTAssertEqual(out.dpi, 72)
  }

  /// `_1x` with the other words a name can hold: a 2880 pixel screenshot at
  /// 144 DPI is 1440 at 72, under the size and without what is private.
  func test_1xWithASizeAndWithPrivacy() async throws {
    for name in ["shot_1x_max500kb.png", "shot_1x_500KB.png", "shot_1x_privacy.png", "shot_privacy_1x_max2MB.png"] {
      let shot = try picture(name, width: 2880, height: 1800, dpi: 144)
      let actions = NameTokens.applying(to: [], from: name)
      XCTAssertTrue(actions.contains(.tool(.density(1))), name)
      let entry = try await convert(shot, actions)
      XCTAssertEqual(entry.status, .completed, "\(name): \(entry.errorMessage ?? "")")
      let output = try XCTUnwrap(entry.outputURL)
      let out = try said(by: output)
      XCTAssertEqual([out.width, out.height], [1440, 900], name)
      XCTAssertEqual(out.dpi, 72, name)
      if let ceiling = NameTokens.read(name).ceiling { XCTAssertLessThanOrEqual(Int(size(of: output)), ceiling, name) }
    }
  }

  /// Two shares of one picture are two files, each named for its share.
  func test_theShareIsInTheNameOfWhatIsMade() async throws {
    let shot = try picture("shot.png", width: 2400, height: 1500, dpi: 144)
    let half = try await convert(shot, [.tool(.scale(50))])
    XCTAssertEqual(half.outputURL?.lastPathComponent, "shot-50pct.png")
    let one = try await convert(shot, [.tool(.density(1))])
    XCTAssertEqual(one.outputURL?.lastPathComponent, "shot-1x.png")
  }

  func test_aPictureForPrintAt1x_isRefusedWithASentence() async throws {
    let photo = try picture("photo.jpg", width: 3000, height: 2000, dpi: 300)
    do {
      _ = try await convert(photo, [.tool(.density(1))])
      XCTFail("a printer's DPI says nothing of a screen")
    } catch {
      XCTAssertEqual(error.localizedDescription, "At 300 DPI this is not a picture of a Retina screen, and _1x is for those. _50pct halves it.")
    }
  }

  /// A GIF of a film is 640 on its long side unless a size is asked, and a
  /// share is a size asked.
  func test_aGIFOfAFilmAtAShare_isThatShare() async throws {
    let source = try await Fixture.video(at: path("wide.mp4"), size: CGSize(width: 640, height: 360), withAudio: false)
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: RulePreset(name: "GIF", description: "", category: .video, actions: [.convertFormat(to: .gif), .tool(.scale(150))]),
      destinationMode: .copyTo, destinationURL: try folder("gifs")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertEqual(try said(by: try XCTUnwrap(entry.outputURL)).width, 960)
  }

  func test_aFilmAtHalf_isHalfEachWay() async throws {
    let source = try await Fixture.video(at: path("clip.mp4"), size: CGSize(width: 640, height: 360), withAudio: false)
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: RulePreset(name: "Half", description: "", category: .video, actions: [.tool(.scale(50))]),
      destinationMode: .copyTo, destinationURL: try folder("films")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    let tracks = try await AVURLAsset(url: try XCTUnwrap(entry.outputURL)).loadTracks(withMediaType: .video)
    let natural = try await XCTUnwrap(tracks.first).load(.naturalSize)
    XCTAssertEqual(CGSize(width: abs(natural.width), height: abs(natural.height)), CGSize(width: 320, height: 180))
  }
}

private extension Array where Element == Forge.Operation {
  /// The steps that say how large.
  var sizes: [Forge.Operation] {
    filter { if case .resize = $0 { return true }; if case .tool(let tool) = $0 { return tool.slot == Tool.Kind.scale.rawValue }; return false }
  }
}
