import Foundation
import os
import UniformTypeIdentifiers

/// Something done to a file that is not a change of format.
///
/// A tool is the word for it. `speed2x` is what it is called in a file's name,
/// in a saved preset and after `forge convert --do`, and reading the word is
/// the one way any of them has of making one.
enum Tool: Hashable, Sendable {
  case mute
  /// The same volume for every file.
  case normalize
  case reverse
  /// As light as it goes without anybody noticing, and left alone if it is.
  case lighter
  case speed(Double)
  case loop(Int)
  /// A part of it. Fast keeps the film as it was encoded; otherwise the part
  /// starts and ends on the very frame.
  case trim(Span, fast: Bool = false)
  case divide(Division)
  case turn(Turn)
  case crop(Crop)
  case removeBackground
  /// These pages, in this order.
  case pages(PageList)
  case dropPages(PageList)
  /// A picture of the film every so many seconds.
  case frames(every: Double)
  /// Its sound this much later, or earlier, in thousandths of a second.
  case sync(Int)
  case adjust(Adjustment, Int)
  /// A frame round it, in pixels.
  case border(Int, isBlack: Bool = false)
  /// Words in the corner.
  case mark(String)
  case digest(Digest)
  /// Without one of the things a picture says besides the picture: `_nogps`.
  case without(Without)
  /// Its GPS position to within this many kilometres: `_gps10km`, `_roughgps`.
  case roughGPS(Int)
  /// A film of what the sound looks like.
  case wave

  // Pictures
  /// Better light and colour, as macOS sees fit.
  case enhance
  /// This many times as large.
  case upscale(Int)
  /// This share of its size, in hundredths: `_50pct`, `_half`.
  case scale(Int)
  /// At the density of a screen that draws one point with this many pixels,
  /// read from its DPI: `_1x` halves a Retina screenshot.
  case density(Int)
  /// The sheet of paper in it, straightened and lit.
  case scan
  case gray
  /// Its colours carried into sRGB, the space every browser and phone takes
  /// a picture to be in: the pixels converted, and the file saying so.
  case srgb
  case blurBackground
  /// Corners this round, in pixels.
  case round(Int)
  /// Cut up, so many across and so many down.
  case tile(Int, Int)
  /// What a Photoshop document is made of, one by one.
  case layers

  // Films
  /// This many times slower, with the frames in between made up.
  case slowMotion(Int)
  /// The picture at that second.
  case still(at: Double)
  /// Frames a second.
  case rate(Int)
  /// No more lines than this: 1080p.
  case lines(Int)

  // Sound
  /// What is said, without what is behind it.
  case voice
  case mono
  /// In and out, over this many seconds.
  case fade(Double)
  /// Higher or lower by this many semitones, and as long as before.
  case pitch(Int)
  case noSilence

  // PDFs
  /// With a password, which is asked for and never written down.
  case lock
  case unlock
  case numbers
  /// This many pages to a sheet.
  case sheet(Int)
  /// How finely a page is drawn when it becomes a picture.
  case dpi(Int)
  /// The pictures in it, as they were put there.
  case pictures
  /// The tables in it.
  case tables

  /// The same thing, written short or written out.
  case tidy(Tidying)

  enum Tidying: String, CaseIterable, Sendable { case min, pretty }

  enum Adjustment: String, CaseIterable, Sendable {
    case brightness, contrast, saturation, blur

    /// Percent either way, but for a blur, which is a radius.
    var range: ClosedRange<Int> { self == .blur ? 1...200 : -100...100 }
  }

  enum Digest: String, CaseIterable, Sendable { case sha256, base64 }

  /// One thing a picture says about where, with what, when and by whom it
  /// was made. Each is its own word, and the word says the one thing it takes.
  enum Without: String, CaseIterable, Sendable {
    case gps = "nogps", serial = "noserial", camera = "nocamera", date = "nodate", author = "noauthor"
  }

  enum Division: Hashable, Sendable {
    case every(Double)
    case parts(Int)
    case chapters
    case pages(Int)
  }

  enum Turn: String, CaseIterable, Sendable {
    case right = "rotate90", half = "rotate180", left = "rotate270", mirror, flip
  }

  enum Crop: Hashable, Sendable {
    /// As much as there is in that shape, round what the picture is of.
    case shape(Int, Int)
    /// This much of it, from the top left, as it is seen.
    case box(x: Int, y: Int, width: Int, height: Int)
    /// One of so many across and so many down, counted from one.
    case cell(column: Int, row: Int, across: Int, down: Int)
  }
}

/// A stretch of time, in seconds.
struct Span: Hashable, Sendable {
  var from: Double?
  var to: Double?

  /// The stretch there really is in something this long.
  func clamped(to length: Double) -> ClosedRange<Double>? {
    let start = min(max(from ?? 0, 0), length), end = min(to ?? length, length)
    return end > start ? start...end : nil
  }
}

/// Pages as people write them: `2-5`, `1,3,7-`.
struct PageList: Hashable, Sendable {
  /// As it was written.
  let text: String
  private let runs: [(from: Int?, to: Int?)]
  // Made once, like every shape a name is read with.
  private static let runShape = #/(\d{0,5})(-?)(\d{0,5})/#

  init?(_ text: String) {
    var runs: [(Int?, Int?)] = []
    for piece in text.split(separator: ",", omittingEmptySubsequences: false) {
      guard let match = piece.wholeMatch(of: Self.runShape) else { return nil }
      let from = Int(match.1), to = Int(match.3)
      guard from != nil || to != nil, from != 0, to != 0 else { return nil }
      if match.2.isEmpty {
        guard let from else { return nil }
        runs.append((from, from))
      } else {
        runs.append((from, to))
      }
    }
    guard !runs.isEmpty else { return nil }
    self.text = text
    self.runs = runs
  }

  /// Counted from zero, in the order they were written, without the ones that
  /// are not there.
  func indices(of count: Int) -> [Int] {
    runs.flatMap { run -> [Int] in
      let from = run.from ?? 1
      let to = run.to ?? max(count, from)
      // From a page that is not there, on to the end, is no page.
      if run.to == nil, from > count { return [] }
      // Page ninety-nine thousand of five is nothing to count up to.
      let inside = { (page: Int) in min(max(page, 0), count + 1) }
      let pages = from <= to ? Array(inside(from)...max(inside(from), inside(to))) : Array((inside(to)...inside(from)).reversed())
      return pages.filter { (1...max(count, 1)).contains($0) && $0 <= count }.map { $0 - 1 }
    }
  }

  static func == (a: PageList, b: PageList) -> Bool { a.text == b.text }
  func hash(into hasher: inout Hasher) { hasher.combine(text) }
}

// MARK: - Words

extension Tool {
  private static let speeds = 0.1...16.0
  private static let loops = 2...100
  private static let parts = 2...500
  static let shares = 1...400
  /// The screens there are: one pixel to a point, or two.
  static let densities = 1...2
  static let pitches = -24...24
  /// What divides a page into pages of its own shape, or of the same on its side.
  static let sheets = [2, 4, 6, 8, 9, 16]

  /// What `_roughgps` means by rough: a town, not a street.
  static let roughly = 10

  private static func count(_ word: String, _ shape: Regex<(Substring, Substring)>, in range: ClosedRange<Int>) -> Int? {
    word.wholeMatch(of: shape).flatMap { Int($0.1) }.flatMap { range.contains($0) ? $0 : nil }
  }

  /// Each takes the words it knows. In no particular order: no two take the
  /// same one.
  private static let readers: [@Sendable (String) -> Tool?] = {
    // Each shape is made once, here. Written inside the closures they were
    // made again at every word of every name: half a second to read one
    // name that ends in a word nobody knows, and minutes for a folder.
    let upscaleShape = #/upscale(\d)x/#
    let pctShape = #/(\d{1,3})pct/#
    let densityShape = #/(\d)x/#
    let slowmoShape = #/slowmo(\d)x/#
    let roundShape = #/round(\d{2,4})/#
    let fpsShape = #/fps(\d{1,3})/#
    let linesShape = #/(\d{3,4})p/#
    let dpiShape = #/dpi(\d{2,4})/#
    let sheetShape = #/(\d{1,2})up/#
    let gridShape = #/grid(\d{1,2})x(\d{1,2})/#
    let stillShape = #/at(\d.*[hms]\d*)/#
    let fadeShape = #/fade(.+)s/#
    let pitchShape = #/pitch([+-]\d{1,2})/#
    let cropCellShape = #/crop(\d{1,2}),(\d{1,2})of(\d{1,2})x(\d{1,2})/#
    let speedShape = #/speed(.+)x/#
    let loopShape = #/loop(\d{1,3})/#
    let trimShape = #/trim([^-]*)-(.*?)(fast)?/#
    let splitShape = #/split(\d{1,3})/#
    let splitPagesShape = #/split(\d{1,4})pages/#
    let splitEveryShape = #/split(.*[hms])/#
    let cropShape = #/crop(\d{1,4})x(\d{1,4})/#
    let cropBoxShape = #/crop(\d{1,5}),(\d{1,5}),(\d{1,5})x(\d{1,5})/#
    let pagesShape = #/(no)?page(s?)([\d,\-]+)/#
    let listShape = #/[-,]/#
    let syncShape = #/sync([+-]?\d{1,5})ms/#
    let adjustShape = #/([a-z]+)([+-]?\d{1,3})/#
    let borderShape = #/border(\d{1,4})(black)?/#
    let gpsShape = #/gps(\d{1,4})km/#
    let framesShape = #/frames(.*[hms])/#
    return [
      { ["mute": .mute, "normalize": .normalize, "reverse": .reverse, "compress": .lighter, "lighter": .lighter, "wave": .wave, "nobg": .removeBackground, "splitchapters": .divide(.chapters), "splitpages": .divide(.pages(1))][$0] },
      { ["enhance": .enhance, "scan": .scan, "gray": .gray, "grey": .gray, "srgb": .srgb, "blurbg": .blurBackground, "layers": .layers][$0] },
      { ["voice": .voice, "mono": .mono, "nosilence": .noSilence, "4k": .lines(2160)][$0] },
      { ["askpassword": .lock, "unlock": .unlock, "numbers": .numbers, "images": .pictures, "tables": .tables][$0] },
      { Tidying(rawValue: $0).map(Tool.tidy) },
      { count($0, upscaleShape, in: 2...4).map(Tool.upscale) },
      // A hundred is the size it has.
      { $0 == "half" ? .scale(50) : count($0, pctShape, in: shares).flatMap { $0 == 100 ? nil : .scale($0) } },
      { count($0, densityShape, in: densities).map(Tool.density) },
      { count($0, slowmoShape, in: 2...8).map(Tool.slowMotion) },
      // Two digits: `image_round2` is a second go.
      { count($0, roundShape, in: 10...9999).map(Tool.round) },
      { count($0, fpsShape, in: 1...240).map(Tool.rate) },
      { count($0, linesShape, in: 144...4320).map(Tool.lines) },
      { count($0, dpiShape, in: 36...1200).map(Tool.dpi) },
      { count($0, sheetShape, in: 2...16).flatMap { sheets.contains($0) ? .sheet($0) : nil } },
      { $0.wholeMatch(of: gridShape).flatMap { match in
        guard let across = Int(match.1), let down = Int(match.2), across > 0, down > 0, across * down > 1 else { return nil }
        return .tile(across, down)
      } },
      { $0.wholeMatch(of: stillShape).flatMap { seconds($0.1) }.map { .still(at: $0) } },
      { $0.wholeMatch(of: fadeShape).flatMap { number($0.1) }.flatMap { $0 > 0 ? .fade($0) : nil } },
      { $0.wholeMatch(of: pitchShape).flatMap { Int($0.1) }.flatMap { $0 != 0 && pitches.contains($0) ? .pitch($0) : nil } },
      { $0.wholeMatch(of: cropCellShape).flatMap { match in
        guard let column = Int(match.1), let row = Int(match.2), let across = Int(match.3), let down = Int(match.4),
              (1...max(1, across)).contains(column), (1...max(1, down)).contains(row), across > 0, down > 0 else { return nil }
        return .crop(.cell(column: column, row: row, across: across, down: down))
      } },
      { (Turn(rawValue: $0) ?? ["rotateright": .right, "rotateleft": .left][$0]).map(Tool.turn) },
      { $0.wholeMatch(of: speedShape).flatMap { number($0.1) }.flatMap { speeds.contains($0) ? .speed($0) : nil } },
      { $0.wholeMatch(of: loopShape).flatMap { Int($0.1) }.flatMap { loops.contains($0) ? .loop($0) : nil } },
      { word in
        guard let match = word.wholeMatch(of: trimShape) else { return nil }
        let from = seconds(match.1), to = seconds(match.2)
        guard from != nil || match.1.isEmpty, to != nil || match.2.isEmpty, from != nil || to != nil else { return nil }
        if let from, let to, to <= from { return nil }
        return .trim(Span(from: from, to: to), fast: match.3 != nil)
      },
      { $0.wholeMatch(of: splitShape).flatMap { Int($0.1) }.flatMap { parts.contains($0) ? .divide(.parts($0)) : nil } },
      { $0.wholeMatch(of: splitPagesShape).flatMap { Int($0.1) }.flatMap { $0 > 0 ? .divide(.pages($0)) : nil } },
      // A unit, or it is a number of parts.
      { $0.wholeMatch(of: splitEveryShape).flatMap { seconds($0.1) }.flatMap { $0 > 0 ? .divide(.every($0)) : nil } },
      { $0.wholeMatch(of: cropShape).flatMap { match in
        guard let across = Int(match.1), let down = Int(match.2), across > 0, down > 0 else { return nil }
        return .crop(.shape(across, down))
      } },
      { $0.wholeMatch(of: cropBoxShape).flatMap { match in
        guard let x = Int(match.1), let y = Int(match.2), let width = Int(match.3), let height = Int(match.4), width > 0, height > 0 else { return nil }
        return .crop(.box(x: x, y: y, width: width, height: height))
      } },
      { word in
        guard let match = word.wholeMatch(of: pagesShape) else { return nil }
        // One page in the singular is what a scanner calls it: `scan_page2.pdf`.
        guard !match.2.isEmpty || match.3.contains(listShape), let list = PageList(String(match.3)) else { return nil }
        return match.1 == nil ? .pages(list) : .dropPages(list)
      },
      { $0.wholeMatch(of: syncShape).flatMap { Int($0.1) }.flatMap { $0 != 0 ? .sync($0) : nil } },
      { word in
        guard let match = word.wholeMatch(of: adjustShape), let what = Adjustment(rawValue: String(match.1)), let much = Int(match.2),
              // Signed, or it reads as one of several: `blur5` is a size and `contrast2` a second try.
              what == .blur || match.2.hasPrefix("+") || match.2.hasPrefix("-"), much != 0, what.range.contains(much) else { return nil }
        return .adjust(what, much)
      },
      { $0.wholeMatch(of: borderShape).flatMap { match in
        Int(match.1).flatMap { $0 > 0 ? .border($0, isBlack: match.2 != nil) : nil }
      } },
      { Digest(rawValue: $0).map(Tool.digest) },
      { Without(rawValue: $0).map(Tool.without) },
      { $0 == "roughgps" ? .roughGPS(roughly) : count($0, gpsShape, in: 1...1000).map(Tool.roughGPS) },
      { $0.wholeMatch(of: framesShape).flatMap { seconds($0.1) }.flatMap { $0 > 0 ? .frames(every: $0) : nil } },
    ]
  }()

  private static let markShape = #/(?i)mark\((.{1,200})\)/#
  private static let numberShape = #/\d{1,7}(\.\d+)?/#
  private static let lengthShape = #/(?:(\d{1,3})h)?(?:(\d{1,4})m)?(?:([\d.,]+)s?)?/#

  init?(word: String) {
    // What is written on it is written as it was written.
    if let mark = word.wholeMatch(of: Self.markShape) {
      self = .mark(String(mark.1))
      return
    }
    let word = word.lowercased()
    guard let tool = Self.known(word) else { return nil }
    self = tool
  }

  // ponytail: one table for the whole app, emptied when it is full. A name's
  // last word is tried a few hundred ways to find a slip in it, each way
  // twice, and a folder off a camera says the same word in every name.
  private static let read = OSAllocatedUnfairLock(initialState: [String: Tool?]())
  private static let mostRead = 4096

  private static func known(_ word: String) -> Tool? {
    if let was = read.withLock({ $0[word] }) { return was }
    let tool = readers.lazy.compactMap { $0(word) }.first
    read.withLock { if $0.count >= mostRead { $0.removeAll(keepingCapacity: true) }; $0[word] = tool }
    return tool
  }

  var word: String {
    switch self {
    case .mute: return "mute"
    case .normalize: return "normalize"
    case .reverse: return "reverse"
    // Its word before was `_lighter`, still read above.
    case .lighter: return "compress"
    case .removeBackground: return "nobg"
    case .speed(let times): return "speed\(Self.text(times))x"
    case .loop(let times): return "loop\(times)"
    case .trim(let span, let fast):
      return "trim\(span.from.map(Self.text) ?? "")-\(span.to.map(Self.text) ?? "")\(fast ? "fast" : "")"
    case .divide(.every(let seconds)): return "split\(Self.text(seconds))s"
    case .divide(.parts(let count)): return "split\(count)"
    case .divide(.chapters): return "splitchapters"
    case .divide(.pages(let count)): return count == 1 ? "splitpages" : "split\(count)pages"
    case .turn(let turn): return turn.rawValue
    case .crop(.shape(let across, let down)): return "crop\(across)x\(down)"
    case .crop(.box(let x, let y, let width, let height)): return "crop\(x),\(y),\(width)x\(height)"
    case .crop(.cell(let column, let row, let across, let down)): return "crop\(column),\(row)of\(across)x\(down)"
    case .pages(let list): return "pages\(list.text)"
    case .dropPages(let list): return "nopages\(list.text)"
    case .frames(let seconds): return "frames\(Self.text(seconds))s"
    case .sync(let thousandths): return "sync\(thousandths)ms"
    case .adjust(let what, let much): return what.rawValue + (what == .blur || much < 0 ? "" : "+") + "\(much)"
    case .border(let width, let isBlack): return "border\(width)\(isBlack ? "black" : "")"
    case .mark(let text): return "mark(\(text))"
    case .digest(let digest): return digest.rawValue
    case .without(let part): return part.rawValue
    case .roughGPS(let kilometres): return "gps\(kilometres)km"
    case .wave: return "wave"
    case .enhance: return "enhance"
    case .upscale(let times): return "upscale\(times)x"
    case .scale(let share): return "\(share)pct"
    case .density(let times): return "\(times)x"
    case .scan: return "scan"
    case .gray: return "gray"
    case .srgb: return "srgb"
    case .blurBackground: return "blurbg"
    case .round(let radius): return "round\(radius)"
    case .tile(let across, let down): return "grid\(across)x\(down)"
    case .layers: return "layers"
    case .slowMotion(let times): return "slowmo\(times)x"
    case .still(let second): return "at\(Self.text(second))s"
    case .rate(let frames): return "fps\(frames)"
    case .lines(let lines): return lines == 2160 ? "4k" : "\(lines)p"
    case .voice: return "voice"
    case .mono: return "mono"
    case .fade(let seconds): return "fade\(Self.text(seconds))s"
    case .pitch(let steps): return "pitch\(steps > 0 ? "+" : "")\(steps)"
    case .noSilence: return "nosilence"
    case .lock: return "askpassword"
    case .unlock: return "unlock"
    case .numbers: return "numbers"
    case .sheet(let count): return "\(count)up"
    case .dpi(let dots): return "dpi\(dots)"
    case .pictures: return "images"
    case .tables: return "tables"
    case .tidy(let tidying): return tidying.rawValue
    }
  }

  /// To the thousandth, and no more zeros than it needs.
  static func text(_ value: Double) -> String {
    var text = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text
  }

  static func number(_ text: some StringProtocol) -> Double? {
    let tidy = text.replacingOccurrences(of: ",", with: ".")
    guard tidy.wholeMatch(of: numberShape) != nil else { return nil }
    return Double(tidy)
  }

  /// `45`, `1.5`, `90s`, `1m20`, `1h02m03s`, `1:20`.
  static func seconds(_ text: some StringProtocol) -> Double? {
    let text = String(text).lowercased()
    if text.contains(":") {
      let pieces = text.split(separator: ":", omittingEmptySubsequences: false).map { number($0) }
      guard (2...3).contains(pieces.count), !pieces.contains(where: { $0 == nil }) else { return nil }
      return pieces.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
    guard let match = text.wholeMatch(of: lengthShape), !text.isEmpty else { return nil }
    let last = match.3.map { number($0) }
    if let last, last == nil { return nil }
    return (match.1.flatMap { Double($0) } ?? 0) * 3600 + (match.2.flatMap { Double($0) } ?? 0) * 60 + ((last ?? 0) ?? 0)
  }
}

// MARK: - In a chain

extension [Operation] {
  var tools: [Tool] { compactMap { if case .tool(let tool) = $0 { return tool } else { return nil } } }

  /// Those in its branches as well.
  var everyTool: [Tool] {
    flatMap { operation -> [Tool] in
      switch operation {
      case .tool(let tool): return [tool]
      case .when(_, let then, let otherwise): return then.everyTool + otherwise.everyTool
      case .split(let branches): return branches.flatMap { $0.actions.everyTool }
      default: return []
      }
    }
  }

  /// The chain with a tool in it, instead of the one of its kind.
  func adding(_ tool: Tool) -> [Operation] {
    (tool.saysASize ? unsized : self).filter { if case .tool(let other) = $0 { return other.slot != tool.slot } else { return true } } + [.tool(tool)]
  }

  /// Without the share or the density there was: a width takes their place.
  var withoutShares: [Operation] {
    filter { if case .tool(let tool) = $0 { return !tool.saysASize } else { return true } }
  }

  /// Without anything that says how large. One size at a time, whichever way
  /// it is said: `_half` over a preset 1280 wide came out 640.
  var unsized: [Operation] {
    withoutShares.filter { if case .resize = $0 { return false } else { return true } }
  }

  /// Some tools make something else of a file than what it was: a cut-out needs
  /// somewhere to be see-through, and a frame of a film is a picture.
  /// - Parameter overriding: whether a format already chosen gives way.
  /// - Parameter source: what is being made something of, where that is known.
  func settlingFormat(overriding: Bool = false, of source: UTType? = nil) -> [Operation] {
    let wanted: (type: UTType, takes: (UTType) -> Bool)
    if tools.contains(.removeBackground), source.map({ ConvertKind(fileType: $0) == .video }) ?? false, !tools.contains(where: \.takesAFrame) {
      // The one container that has somewhere to put what shows through.
      wanted = (.quickTimeMovie, { $0 == .quickTimeMovie || FormatCatalog.isWritableImage($0) })
    } else if tools.contains(.removeBackground) || tools.contains(where: { $0.kind == .round }) {
      wanted = (.png, { !FormatCatalog.isSolid($0) })
    } else if tools.contains(where: \.takesAFrame) || tools.contains(where: { $0.kind == .dpi }) {
      wanted = (.jpeg, FormatCatalog.isWritableImage)
    } else if tools.contains(.layers) {
      wanted = (.png, FormatCatalog.isWritableImage)
    } else if tools.contains(.tables), let book = UTType(filenameExtension: "xlsx") {
      wanted = (book, { DataFormats.writes(Conversions.fileExtension(of: $0)) || ConvertKind(fileType: $0) == .data })
    } else if tools.contains(where: { $0.kind == .digest }) {
      wanted = (.plainText, { $0 == .plainText })
    } else if tools.contains(.wave) {
      wanted = (.mpeg4Movie, { $0 == .mpeg4Movie || $0 == .quickTimeMovie })
    } else {
      return self
    }
    let formats = compactMap { if case .convertFormat(let to) = $0 { return to } else { return nil } }
    guard !formats.isEmpty else { return [.convertFormat(to: wanted.type)] + self }
    // These two are never what was asked by another name: a film is not a
    // picture of itself, and a fingerprint is not a PDF.
    guard overriding || tools.contains(where: \.leavesTheOriginal) else { return self }
    return map { operation in
      guard case .convertFormat(let to) = operation, !wanted.takes(to) else { return operation }
      return .convertFormat(to: wanted.type)
    }
  }
}

extension FormatCatalog {
  /// Pictures with no way to be see-through.
  static func isSolid(_ type: UTType) -> Bool {
    [UTType.jpeg, .bmp].contains { type.conforms(to: $0) }
  }
}

/// What a picture's DPI says of the screen it was drawn for.
enum Density {
  /// One pixel to a point.
  static let point = 72.0
  /// The screens there have been: past four pixels to a point, a DPI that
  /// happens to divide by 72 is a printer's.
  static let screens = 1...4

  /// Why a picture is not brought to a density: said, and never guessed at.
  enum Refusal: LocalizedError, Equatable {
    /// No DPI in it. With the density that was asked for.
    case unsaid(Int)
    /// A DPI no Retina screen gives: a printer's 300, the 96 of Windows.
    /// With it, and the density that was asked for.
    case noScreen(Int, Int)
    /// At that density: the one it is at.
    case already(Int)
    /// Below it. The one it is at, and the one that was asked for.
    case smaller(Int, Int)

    var errorDescription: String? {
      func word(_ tool: Tool) -> String { WordMark.word(tool.word) }
      switch self {
      case .unsaid(let times):
        return "This picture does not say its DPI, so \(word(.density(times))) has nothing to read. \(word(.scale(50))) halves it."
      case .noScreen(let dpi, let times):
        return "At \(dpi) DPI this is not a picture of a Retina screen, and \(word(.density(times))) is for those. \(word(.scale(50))) halves it."
      case .already(let times):
        return "It is \(times)x already."
      case .smaller(let has, let times):
        return "This is a \(has)x picture, and \(word(.density(times))) makes nothing larger."
      }
    }
  }

  /// How many pixels to a point, where the DPI is a screen's: 144 is two.
  static func times(_ dpi: Double?) -> Int? {
    guard let dpi, dpi > 0 else { return nil }
    let times = dpi / point
    // A PNG keeps it in pixels to the metre, and 144 comes back as 143.99.
    guard abs(times - times.rounded()) < 0.01, screens.contains(Int(times.rounded())) else { return nil }
    return Int(times.rounded())
  }

  /// How much of its size a picture at that DPI is at that density.
  static func factor(dpi: Double?, to wanted: Int) throws -> Double {
    guard let dpi, dpi > 0 else { throw Refusal.unsaid(wanted) }
    guard let has = times(dpi) else { throw Refusal.noScreen(Int(dpi.rounded()), wanted) }
    guard has > wanted else { throw has == wanted ? Refusal.already(has) : Refusal.smaller(has, wanted) }
    return Double(wanted) / Double(has)
  }

  /// The DPI a picture is written with once its size has changed. A
  /// screenshot is at 72, or at the density that was asked for: marked 144
  /// still, one made half the size opened at a quarter. A picture for print
  /// keeps what it had.
  /// - Returns: nil where it stays as it was.
  static func dpi(after dpi: Double?, density: Int?) -> Double? {
    guard let has = times(dpi), has > 1 else { return nil }
    return Double(density ?? 1) * point
  }
}
