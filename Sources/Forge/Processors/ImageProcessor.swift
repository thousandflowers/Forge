import Foundation
import CoreGraphics
import ImageIO
import CoreImage
import UniformTypeIdentifiers

/// Image conversion through ImageIO and Core Image.
final class ImageProcessor: FileProcessor, @unchecked Sendable {
  let name = "Image Processor"

  /// Quality used when a preset does not say. Measured rather than picked:
  /// dropping from 85 to 80 takes about a third off the file, and below 80 the
  /// curve flattens - 80 to 70 saves another three per cent.
  static let defaultQuality = 80

  private let ciContext: CIContext

  init() {
    self.ciContext = CIContext(options: [
      .useSoftwareRenderer: false,
      .cacheIntermediates: false
    ])
  }

  func canProcess(_ file: ProcessableFile) -> Bool {
    FormatCatalog.isReadableImage(file.fileType)
  }

  func takes(_ file: ProcessableFile, to target: UTType) -> Bool {
    // Text is a reading job; WebP is written by cwebp where it is installed.
    if target.conforms(to: .plainText) { return true }
    if Self.isWebP(target), ExternalTools.locate("cwebp") != nil { return true }
    if target == .svg, file.fileType != .svg { return true }
    // A texture: only as a square whose side is a power of two.
    if FormatCatalog.isTexture(target) {
      guard let size = file.dimensions else { return false }
      return size.width == size.height && size.width.nonzeroBitCount == 1
    }
    return FormatCatalog.isWritableImage(target) || FormatCatalog.isWritableVideo(target)
  }

  func process(
    _ input: URL,
    to output: URL,
    with operations: [Operation],
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingResult {
    let start = Date()

    let inputOptions: [CFString: Any] = [
      kCGImageSourceShouldCache: false,
      kCGImageSourceShouldAllowFloat: true
    ]

    guard let source = CGImageSourceCreateWithURL(input as CFURL, inputOptions as CFDictionary) else {
      throw ProcessingError.conversionFailed(reason: "Cannot read \(input.lastPathComponent)")
    }

    // Every frame, not just the first. An animated GIF used to convert to a
    // single still and a multi-page TIFF lost all but its first page.
    let frames = ImageFrames.read(source, options: inputOptions as CFDictionary)
    guard !frames.isEmpty else {
      throw ProcessingError.conversionFailed(reason: "Cannot decode \(input.lastPathComponent)")
    }

    let outputUTI = determineOutputUTI(from: output, operations: operations)
    let inputType = UTType(filenameExtension: input.pathExtension) ?? .image
    let orientation = Self.orientation(of: source)
    let lies = orientation.rawValue > 4
    let upright = CGSize(width: lies ? frames[0].image.height : frames[0].image.width, height: lies ? frames[0].image.width : frames[0].image.height)
    // A density is a share of its size, once the DPI has been read: where the
    // DPI is no Retina screen's, or it is there already, the picture is left
    // as it is, with a sentence. Nothing went wrong: it was a failure, and
    // the run exited 1, where a lighter file that could not be made was a skip.
    let density = operations.tools.lazy.compactMap { tool -> Int? in if case .density(let times) = tool { return times } else { return nil } }.first
    let share: Double?
    do {
      share = try density.map { try Density.factor(dpi: Self.dpi(of: source), to: $0) }
    } catch {
      throw ProcessingError.leftAlone(reason: error.localizedDescription)
    }

    // An image asked for text is a reading job, not a conversion.
    if outputUTI.conforms(to: .plainText) {
      // Read the way it is seen: a phone photo stored sideways was read
      // sideways. And every page of a file that has pages - a multi-page TIFF
      // used to give up its first and nothing else. An animation is the same
      // picture many times, so only its first frame is read.
      let pages = frames.count > 1 && frames.allSatisfy({ $0.duration == 0 }) ? frames : [frames[0]]
      return try Self.recognizeText(
        in: try pages.map { try transform($0.image, with: operations.filter { if case .tool = $0 { return true } else { return false } }, orientation: orientation, density: share) },
        languages: languages(from: operations),
        to: output,
        start: start,
        progress: progress
      )
    }

    // WebP is one macOS reads but cannot write. If this Mac has cwebp, use it
    // rather than refusing a conversion the machine can plainly do. Forge does
    // not ship or download the encoder; it only notices one that is there.
    if Self.isWebP(outputUTI), let cwebp = ExternalTools.locate("cwebp") {
      let image = try transform(frames[0].image, with: operations, orientation: orientation, density: share)
      progress(0.9)
      // What it says about itself goes too, as it does into a PNG or a HEIC,
      // less what was asked to go.
      let details = destinationOptions(for: .png, operations: operations, source: source)
      try Self.writeWebP(image, saying: details, to: output, using: cwebp, quality: quality(from: operations))
      progress(1.0)

      let attributes = try FileManager.default.attributesOfItem(atPath: output.path)
      return ProcessingResult(
        outputURL: output,
        outputSize: attributes[.size] as? Int64 ?? 0,
        outputDimensions: (image.width, image.height),
        duration: Date().timeIntervalSince(start),
        additionalOutputs: []
      )
    }

    if outputUTI == .svg {
      let image = try transform(frames[0].image, with: operations, orientation: orientation, onWhite: true, density: share)
      progress(0.5)
      try Tracer.svg(of: image).write(to: output, atomically: true, encoding: .utf8)
      progress(1)
      return ProcessingResult(
        outputURL: output, outputSize: Int64(try Self.fileSize(of: output)), outputDimensions: (image.width, image.height),
        duration: Date().timeIntervalSince(start)
      )
    }

    guard FormatCatalog.isWritableImage(outputUTI) || FormatCatalog.isWritableVideo(outputUTI) else {
      throw ProcessingError.unsupportedConversion(from: inputType, to: outputUTI)
    }

    var rendered: [ImageFrame] = []
    rendered.reserveCapacity(frames.count)
    for (index, frame) in frames.enumerated() {
      try Task.checkCancellation()
      rendered.append(ImageFrame(
        image: try transform(frame.image, with: operations, orientation: orientation, onWhite: FormatCatalog.isSolid(outputUTI), isAlone: frames.count == 1, density: share),
        duration: frame.duration
      ))
      progress(Double(index + 1) / Double(frames.count) * 0.9)
    }

    // An animation asked to become a movie is written as one, which is what
    // turns a GIF back into video.
    var extras: [URL] = []
    // What the encoder was asked for, until a ceiling settles on something else.
    var settled: Float? = isLossy(outputUTI) ? quality(from: operations) : nil
    if FormatCatalog.isWritableVideo(outputUTI) {
      try await MovieWriter.write(rendered, to: output, as: outputUTI) { progress(0.9 + $0 * 0.1) }
    } else {
      // Asked another size and given one. Cropped or turned it has other
      // sides too, and every pixel it keeps is the pixel it was.
      let asksASize = operations.contains { operation in
        if case .resize(let width, let height, _) = operation { return width != nil || height != nil }
        if case .tool(let tool) = operation { return tool.saysASize }
        return false
      }
      let isResized = asksASize && rendered.first.map { CGSize(width: $0.image.width, height: $0.image.height) != upright } ?? false
      var options = destinationOptions(for: outputUTI, operations: operations, source: source, isResized: isResized, density: density)
      // A page is as large as its DPI says, and 1 DPI says 1600 inches.
      if outputUTI.conforms(to: .pdf), let first = rendered.first {
        Self.say(Paper.dpi((options[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue, pixels: CGSize(width: first.image.width, height: first.image.height)), in: &options)
      }
      // How many times it plays is the animation's own; it used to come out
      // as "for ever" whatever it had been.
      extras = try writeFrames(
        rendered, to: output, as: outputUTI, options: options, loopCount: ImageFrames.loopCount(of: source)
      )

      // A size ceiling is a promise about the result rather than a setting for
      // the encoder, so it is kept the only way a promise about a result can
      // be: write it, measure it, and write it again lower until it fits.
      if let ceiling = Self.sizeCeiling(from: operations) {
        settled = try squeeze(
          rendered, of: input, to: output, as: outputUTI, options: options, ceiling: ceiling, loopCount: ImageFrames.loopCount(of: source)
        )
      }
    }
    progress(1.0)

    let attributes = try FileManager.default.attributesOfItem(atPath: output.path)
    return ProcessingResult(
      outputURL: output,
      outputSize: attributes[.size] as? Int64 ?? 0,
      outputDimensions: (rendered[0].image.width, rendered[0].image.height),
      duration: Date().timeIntervalSince(start),
      additionalOutputs: extras,
      appliedQuality: settled.map { Int(($0 * 100).rounded()) }
    )
  }

  /// Put the frames where they belong: one file if the format can hold them
  /// all, otherwise one file each, the way PDF pages are handled.
  private func writeFrames(
    _ frames: [ImageFrame],
    to output: URL,
    as type: UTType,
    options: [CFString: Any],
    loopCount: Int = ImageFrames.infiniteLoop
  ) throws -> [URL] {
    // An icon file is expected to carry several resolutions; one picture in an
    // .ico is a picture with an .ico extension. And an icon is square: the
    // picture is shown whole on one, which is also the only shape ICNS takes.
    if let sizes = ImageFrames.iconSizes(for: type), let first = frames.first {
      try ImageFrames.write(
        ImageFrames.iconLadder(from: first.image, sizes: sizes),
        to: output, as: type, frameOptions: options
      )
      return []
    }

    if frames.count == 1 || FormatCatalog.holdsMultipleFrames(type) {
      try ImageFrames.write(frames, to: output, as: type, frameOptions: options, loopCount: loopCount)
      return []
    }

    var extras: [URL] = []
    for (index, frame) in frames.enumerated() {
      let destination = index == 0 ? output : output.numbered(index + 1, of: frames.count)
      try ImageFrames.write([frame], to: destination, as: type, frameOptions: options)
      if index > 0 { extras.append(destination) }
    }
    return extras
  }

  /// Which way up the file says its pixels go. One is "as stored".
  static func orientation(of source: CGImageSource) -> CGImagePropertyOrientation {
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let raw = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
    return CGImagePropertyOrientation(rawValue: raw) ?? .up
  }

  /// Apply the preset's operations to one frame and render it.
  ///
  /// The frame is turned the way it is seen before anything else touches it. A
  /// phone held upright stores a sideways picture with a note saying which way
  /// is up; working on the stored pixels meant "300 wide" was applied to what
  /// the viewer sees as the height, and a format with nowhere to keep the note
  /// (WebP through cwebp, GIF, BMP) came out lying on its side.
  private func transform(
    _ image: CGImage,
    with operations: [Operation],
    orientation: CGImagePropertyOrientation = .up,
    onWhite: Bool = false,
    isAlone: Bool = true,
    density: Double? = nil
  ) throws -> CGImage {
    var ciImage = CIImage(cgImage: image)
    if orientation != .up {
      ciImage = ciImage.oriented(orientation)
      ciImage = ciImage.transformed(by: CGAffineTransform(
        translationX: -ciImage.extent.minX, y: -ciImage.extent.minY
      ))
    }
    for operation in operations {
      ciImage = try applyOperation(operation, to: ciImage, isAlone: isAlone, density: density)
    }
    if onWhite, operations.tools.contains(where: { [.removeBackground, .round].contains($0.kind) }) { ciImage = PictureTools.onWhite(ciImage) }

    // Whole pixels only. An extent ending at 533.33 was rendered 534 wide, the
    // last column a third picture and the rest nothing.
    let extent = CGRect(
      x: ciImage.extent.minX.rounded(), y: ciImage.extent.minY.rounded(),
      width: max(1, ciImage.extent.width.rounded()), height: max(1, ciImage.extent.height.rounded())
    )

    // Sixteen bits a channel stay sixteen, and a wide-gamut picture stays in
    // its own colour space: the default is eight bits of sRGB whatever came in.
    // Asked for sRGB, it is drawn into sRGB: the colours are carried across,
    // and what is written says the space they are in now.
    let deep = image.bitsPerComponent > 8
    let space = operations.tools.contains(.srgb) ? nil : image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
    let rendered = ciContext.createCGImage(
      ciImage,
      from: extent,
      format: deep ? .RGBA16 : .RGBA8,
      colorSpace: space ?? CGColorSpace(name: CGColorSpace.sRGB)
    )
    guard let rendered else {
      throw ProcessingError.conversionFailed(reason: "Failed to render frame")
    }
    return rendered
  }

  // MARK: - Text

  static func recognizeText(
    in image: CGImage,
    languages: [String],
    to output: URL,
    start: Date,
    progress: @escaping @Sendable (Double) -> Void
  ) throws -> ProcessingResult {
    try recognizeText(in: [image], languages: languages, to: output, start: start, progress: progress)
  }

  /// One text file for all the pages, a form feed between them, as a PDF's
  /// pages are written.
  static func recognizeText(
    in pages: [CGImage],
    languages: [String],
    to output: URL,
    start: Date,
    progress: @escaping @Sendable (Double) -> Void
  ) throws -> ProcessingResult {
    progress(0.3)
    var texts: [String] = []
    for (index, page) in pages.enumerated() {
      try Task.checkCancellation()
      texts.append(try TextRecognizer.text(in: page, languages: languages))
      progress(0.3 + 0.6 * Double(index + 1) / Double(pages.count))
    }
    let text = texts.joined(separator: "\u{0C}")
    // A picture with nothing written in it is not a text file with nothing in
    // it: said the way a recording with no speech in it is.
    guard texts.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
      throw ProcessingError.conversionFailed(reason: "No text found")
    }
    progress(0.9)
    try text.write(to: output, atomically: true, encoding: .utf8)
    progress(1.0)

    let attributes = try FileManager.default.attributesOfItem(atPath: output.path)
    return ProcessingResult(
      outputURL: output,
      outputSize: attributes[.size] as? Int64 ?? 0,
      outputDimensions: nil,
      duration: Date().timeIntervalSince(start)
    )
  }

  private func languages(from operations: [Operation]) -> [String] {
    operations.compactMap { operation -> [String]? in
      guard case .recognizeText(let languages) = operation else { return nil }
      return languages
    }.first ?? []
  }

  // MARK: - Output

  private func determineOutputUTI(from outputURL: URL, operations: [Operation]) -> UTType {
    let requested = operations.compactMap { operation -> UTType? in
      guard case .convertFormat(let to) = operation else { return nil }
      return to
    }.first
    return requested ?? UTType(filenameExtension: outputURL.pathExtension) ?? .jpeg
  }

  /// Carry the source's metadata across, and add the encoder settings the
  /// requested operations imply. Conversions used to drop EXIF, GPS and
  /// orientation on every single image.
  private func destinationOptions(
    for uti: UTType,
    operations: [Operation],
    source: CGImageSource,
    isResized: Bool = false,
    density: Int? = nil
  ) -> [CFString: Any] {
    var options: [CFString: Any] = [:]

    if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
      // The pixels were turned upright on the way through, so the note that
      // said to turn them has been spent. Left in, the picture is turned twice.
      options = Self.carried(properties, turned: 1)
      if isResized, let dpi = Density.dpi(after: (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue, density: density) {
        Self.say(dpi, in: &options)
      }
    }

    if isLossy(uti) {
      options[kCGImageDestinationLossyCompressionQuality] = quality(from: operations)
    }
    return PrivacyFilter.filter(options, by: operations)
  }

  /// What is said about the source, to be said about what is written: with
  /// the note that says which way up the pixels go.
  static func carried(_ properties: [CFString: Any], turned orientation: Int) -> [CFString: Any] {
    // The pixel dimensions belong to the source; a resize makes them wrong,
    // and ImageIO fills in the real ones anyway. Depth and colour model
    // describe the source's pixels, not these.
    var options = properties
    for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth] { options.removeValue(forKey: key) }
    options[kCGImagePropertyOrientation] = orientation
    if var tiff = options[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
      tiff[kCGImagePropertyTIFFOrientation] = orientation
      options[kCGImagePropertyTIFFDictionary] = tiff
    }
    return options
  }

  /// The DPI, in every place a format keeps it: left in one of them, the old
  /// one is what is read back.
  private static func say(_ dpi: Double, in options: inout [CFString: Any]) {
    options[kCGImagePropertyDPIWidth] = dpi
    options[kCGImagePropertyDPIHeight] = dpi
    let places: [(CFString, [CFString], Double)] = [
      (kCGImagePropertyTIFFDictionary, [kCGImagePropertyTIFFXResolution, kCGImagePropertyTIFFYResolution], dpi),
      (kCGImagePropertyJFIFDictionary, [kCGImagePropertyJFIFXDensity, kCGImagePropertyJFIFYDensity], dpi),
      (kCGImagePropertyPNGDictionary, [kCGImagePropertyPNGXPixelsPerMeter, kCGImagePropertyPNGYPixelsPerMeter], (dpi / 0.0254).rounded()),
    ]
    for (place, keys, value) in places {
      guard var kept = options[place] as? [CFString: Any] else { continue }
      for key in keys where kept[key] != nil { kept[key] = value }
      options[place] = kept
    }
  }

  static func dpi(of source: CGImageSource) -> Double? {
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    return (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
  }

  static func dpi(of url: URL) -> Double? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(dpi(of:))
  }

  static func isWebP(_ uti: UTType) -> Bool {
    guard let webp = UTType("org.webmproject.webp") else { return false }
    return uti.conforms(to: webp)
  }

  /// Hand the image to cwebp as a lossless PNG, so the only lossy step is the
  /// one that was asked for.
  private static func writeWebP(_ image: CGImage, saying details: [CFString: Any], to output: URL, using cwebp: URL, quality: Float) throws {
    let scratch = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("forge-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: scratch) }

    guard let destination = CGImageDestinationCreateWithURL(
      scratch as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
      throw ProcessingError.conversionFailed(reason: "Cannot stage the image for cwebp")
    }
    CGImageDestinationAddImage(destination, image, details as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      throw ProcessingError.conversionFailed(reason: "Cannot stage the image for cwebp")
    }

    // Left to itself cwebp drops all of it: the colour profile, and a Display
    // P3 photo is shown as sRGB, flatter than it was; the camera, the moment
    // and the place, which a PNG or a HEIC keeps. What is private was taken
    // out of `details` before the picture got here.
    try ExternalTools.run(cwebp, [
      "-quiet",
      "-metadata", "all",
      "-q", String(Int((quality * 100).rounded())),
      scratch.path,
      "-o", output.path,
    ])
  }

  static func sizeCeiling(from operations: [Operation]) -> Int? {
    operations.compactMap { if case .limitSize(let bytes) = $0 { return bytes } else { return nil } }
      .filter { $0 > 0 }
      .min()
  }

  /// Write the image again, smaller, until it is under the ceiling, and no
  /// smaller than it has to be.
  ///
  /// Quality goes first because it costs the least visibly; once there is no
  /// quality left to give, the pixels go. Both have a floor: past it the file
  /// is not the file anybody asked for, and saying so beats handing back
  /// something unrecognisable that happens to be small.
  ///
  /// Each is searched for and not stepped down to: a step lands wherever it
  /// lands, and a photo asked to be under 300 KB came out at 209, with a
  /// third of the room it was given left empty and the quality gone for it.
  /// - Returns: the quality it settled on, which is what the ceiling cost.
  private func squeeze(
    _ frames: [ImageFrame],
    of input: URL,
    to output: URL,
    as uti: UTType,
    options: [CFString: Any],
    ceiling: Int,
    loopCount: Int
  ) throws -> Float {
    let lowestQuality = 0.2
    let smallestScale = 0.15
    let asked = Double((options[kCGImageDestinationLossyCompressionQuality] as? Float) ?? 0.8)
    guard try Self.fileSize(of: output) > ceiling else { return Float(asked) }

    func write(quality: Double, scale: Double) throws -> Int {
      try Task.checkCancellation()
      var next = options
      if isLossy(uti) { next[kCGImageDestinationLossyCompressionQuality] = Float(quality) }
      var current = frames
      if scale < 1 {
        let width = max(16, Int(Double(frames[0].image.width) * scale))
        current = try frames.map { frame in
          ImageFrame(
            image: try transform(frame.image, with: [.resize(width: width, height: nil, fitMode: .proportional)]),
            duration: frame.duration
          )
        }
        // Made smaller to fit, a screenshot is made smaller all the same.
        if let dpi = Density.dpi(after: (next[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue, density: nil) { Self.say(dpi, in: &next) }
      }
      // Written again, an animation plays as many times as it did.
      _ = try writeFrames(current, to: output, as: uti, options: next, loopCount: loopCount)
      return try Self.fileSize(of: output)
    }

    var quality = asked
    if isLossy(uti), asked > lowestQuality {
      if let best = try Self.most(from: lowestQuality, below: asked, under: ceiling, { try write(quality: $0, scale: 1) }) {
        return Float(best)
      }
      quality = lowestQuality
    }
    guard try Self.most(from: smallestScale, below: 1, under: ceiling, { try write(quality: quality, scale: $0) }) != nil else {
      // What is written now is the least there is: the smallest it goes.
      let finalSize = try Self.fileSize(of: output)
      // The input's name: `output` is the hidden scratch file.
      throw ProcessingError.tooBig(reason: Self.cannotFit(input.lastPathComponent, under: ceiling, smallest: finalSize))
    }
    return Float(quality)
  }

  /// What is said of a size that cannot be reached. Two sizes that round to
  /// the same are said to the byte: "under 2 kB; the smallest it goes is
  /// 2 kB" says nothing.
  static func cannotFit(_ name: String, under ceiling: Int, smallest: Int) -> String {
    let rounded = [ceiling, smallest].map { Int64($0).sizeText }
    let said = rounded[0] == rounded[1] ? [ceiling, smallest].map { "\($0.formatted()) bytes" } : rounded
    return "Cannot get \(name) under \(said[0]); the smallest it goes is \(said[1])."
  }

  /// How many times the search halves what is left to look in: six leave a
  /// sixty-fourth of it, which is one point of quality.
  private static let searchSteps = 6
  /// Near enough to the ceiling to stop looking: the rest is not worth
  /// another write.
  private static let nearEnough = 0.95

  /// The most of something, quality or size, that still comes out under the
  /// ceiling: between the least there is and an amount known to be too much.
  /// What is on disk when it returns is what it returns.
  /// - Returns: nil where even the least is too heavy, and the least is then
  ///   what was written.
  static func most(from least: Double, below tooMuch: Double, under ceiling: Int, _ write: (Double) throws -> Int) throws -> Double? {
    var bytes = try write(least)
    guard bytes <= ceiling else { return nil }
    var fits = least, over = tooMuch, written = least
    for _ in 0..<searchSteps {
      guard Double(bytes) < Double(ceiling) * nearEnough else { break }
      let middle = (fits + over) / 2
      let size = try write(middle)
      written = middle
      if size <= ceiling { (fits, bytes) = (middle, size) } else { over = middle }
    }
    if written != fits { _ = try write(fits) }
    return fits
  }

  private static func fileSize(of url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.size] as? NSNumber)?.intValue ?? 0
  }

  /// Quality only means something for formats that throw information away.
  private func isLossy(_ uti: UTType) -> Bool {
    [UTType.jpeg, .heic, UTType("public.avif"), UTType("public.jpeg-2000")]
      .compactMap { $0 }
      .contains { uti.conforms(to: $0) }
  }

  private func quality(from operations: [Operation]) -> Float {
    let level = operations.compactMap { operation -> Int? in
      guard case .quality(let level) = operation else { return nil }
      return level
    }.first
    return Float(level ?? Self.defaultQuality) / 100.0
  }

  // MARK: - Operations

  private func applyOperation(_ operation: Operation, to image: CIImage, isAlone: Bool, density: Double? = nil) throws -> CIImage {
    switch operation {
    case .convertFormat, .quality, .recognizeText, .encode, .film, .limitSize, .stripMetadata, .when, .split, .join, .merge:
      return image // settled when the file is written, or decided before it is read
    case .resize(let width, let height, let mode):
      return applyResize(image, targetWidth: width, targetHeight: height, mode: mode)
    case .filter(let type):
      return applyFilter(image, type: type)
    case .tool(.scale(let share)):
      let width = (image.extent.width * CGFloat(share) / 100).rounded(), height = (image.extent.height * CGFloat(share) / 100).rounded()
      guard max(width, height) <= Self.largest else {
        throw ProcessingError.conversionFailed(reason: "At \(share)% it would be \(Int(width)) × \(Int(height)): the most is \(Int(Self.largest)) on a side.")
      }
      return applyResize(image, targetWidth: max(1, Int(width)), targetHeight: nil, mode: .proportional)
    case .tool(.density):
      // Of what there is of it by now: half of what a crop left.
      guard let density else { return image }
      return applyResize(image, targetWidth: max(1, Int((image.extent.width * density).rounded())), targetHeight: nil, mode: .proportional)
    case .tool(let tool):
      return try PictureTools.apply(tool, to: image, isAlone: isAlone)
    }
  }

  /// As large as a picture is made by a share of its size.
  private static let largest = 20_000.0

  private func applyResize(
    _ image: CIImage,
    targetWidth: Int?,
    targetHeight: Int?,
    mode: ResizeFitMode
  ) -> CIImage {
    let original = image.extent.size
    let targetW = CGFloat(targetWidth ?? Int(original.width))
    let targetH = CGFloat(targetHeight ?? Int(original.height))
    guard targetW > 0, targetH > 0, original.width > 0, original.height > 0 else { return image }
    // With one side there is no box to crop to, pad out or stretch into, so
    // the shape is kept whatever the fit says. Using the original for the
    // side nobody named turned 800 x 600, "1600 wide, cropped", into 1600 x 600.
    let mode = targetWidth == nil || targetHeight == nil ? .proportional : mode

    // Only the sides that were actually asked for decide the scale.
    //
    // Filling the missing one in with the original and handing both to min()
    // looks harmless and is not: the unasked side always has a ratio of exactly
    // 1, so it silently became the floor. "1600 wide" on an 800 pixel picture
    // scaled by min(2, 1) and came back unchanged, which reads as a resize that
    // did nothing. The box for a crop or a pad still uses the original for the
    // side nobody named - that part was right.
    let asked = [
      targetWidth.map { CGFloat($0) / original.width },
      targetHeight.map { CGFloat($0) / original.height },
    ].compactMap { $0 }.filter { $0 > 0 }

    switch mode {
    case .proportional:
      guard let scale = asked.min() else { return image }
      return Self.scaled(image, to: CGSize(width: original.width * scale, height: original.height * scale))

    case .stretch:
      return Self.scaled(image, to: CGSize(width: targetW, height: targetH))

    case .cropCenter:
      guard let scale = asked.max() else { return image }
      let scaled = Self.scaled(image, to: CGSize(width: original.width * scale, height: original.height * scale))
      let crop = CGRect(
        x: ((scaled.extent.width - targetW) / 2).rounded(.down),
        y: ((scaled.extent.height - targetH) / 2).rounded(.down),
        width: targetW,
        height: targetH
      )
      return scaled.cropped(to: crop).transformed(
        by: CGAffineTransform(translationX: -crop.origin.x, y: -crop.origin.y)
      )

    case .pad:
      let scale = asked.min() ?? 1
      let scaled = Self.scaled(image, to: CGSize(width: original.width * scale, height: original.height * scale))
      let canvas = CGRect(x: 0, y: 0, width: targetW, height: targetH)
      let centred = scaled.transformed(by: CGAffineTransform(
        translationX: ((targetW - scaled.extent.width) / 2).rounded(.down),
        y: ((targetH - scaled.extent.height) / 2).rounded(.down)
      ))
      // The image goes over the backdrop, not under it. Reversed, the padding
      // covered the picture and the result was the wrong size as well.
      let backdrop = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: canvas)
      return centred.composited(over: backdrop).cropped(to: canvas)
    }
  }

  /// The picture at exactly `size`, rounded to whole pixels, starting at zero.
  ///
  /// Two things a bare scale gets wrong. A size that is not a whole number of
  /// pixels leaves a last row or column that is part picture and part nothing.
  /// And the scaler reads a little past the edge, where there is nothing, so
  /// the border pixels come out blended with transparency. The edge pixels are
  /// repeated outwards first, and the result cut to whole pixels.
  private static func scaled(_ image: CIImage, to size: CGSize) -> CIImage {
    let extent = image.extent
    guard extent.width > 0, extent.height > 0 else { return image }
    let width = max(1, size.width.rounded())
    let height = max(1, size.height.rounded())
    return image
      .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
      .clampedToExtent()
      .transformed(by: CGAffineTransform(scaleX: width / extent.width, y: height / extent.height))
      .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
  }

  private func applyFilter(_ image: CIImage, type: FilterType) -> CIImage {
    switch type {
    case .grayscale:
      return image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
    case .sepia:
      return image.applyingFilter("CISepiaTone", parameters: [:])
    case .blur:
      // The blur reaches past the edge, and past the edge is nothing: the
      // border faded to transparent. Repeating the edge outwards first gives
      // it something of the picture's own to reach into.
      return image.clampedToExtent()
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 10.0])
        .cropped(to: image.extent)
    case .sharpen:
      return image.applyingFilter("CISharpenLuminance", parameters: [:])
    case .invert:
      // A negative is taken of the picture as it is seen, not of the light as
      // the pipeline holds it: inverted in linear light, mid grey came back
      // nearly white. So: to the eye's curve, invert, and back.
      return image
        .applyingFilter("CILinearToSRGBToneCurve", parameters: [:])
        .applyingFilter("CIColorInvert", parameters: [:])
        .applyingFilter("CISRGBToneCurveToLinear", parameters: [:])
    }
  }
}
