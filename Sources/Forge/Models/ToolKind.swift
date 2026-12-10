import Foundation
import UniformTypeIdentifiers

// MARK: - What they are for

extension Tool {
  /// The kinds of tool, for a library and for saying which step replaces which.
  enum Kind: String, CaseIterable, Sendable {
    case trim, divide, speed, loop, reverse, mute, normalize, frames
    case crop, turn, removeBackground
    case pages, dropPages
    case lighter
    case sync, adjust, border, mark, digest, without, roughGPS, wave
    case enhance, upscale, scale, density, scan, gray, srgb, blurBackground, round, tile, layers
    case slowMotion, still, rate, lines
    case voice, mono, fade, pitch, noSilence
    case lock, unlock, numbers, sheet, dpi, pictures, tables
    case tidy

    var title: String {
      switch self {
      case .trim: return "Keep a part"
      case .divide: return "Divide"
      case .speed: return "Speed"
      case .loop: return "Repeat"
      case .reverse: return "Reverse"
      case .mute: return "Mute"
      case .normalize: return "Even volume"
      case .frames: return "A frame every"
      case .crop: return "Crop to a shape"
      case .turn: return "Turn or mirror"
      case .removeBackground: return "Remove background"
      case .pages: return "Keep pages"
      case .dropPages: return "Remove pages"
      case .lighter: return "Compress"
      case .sync: return "Move the sound"
      case .adjust: return "Adjust"
      case .border: return "Border"
      case .mark: return "Watermark"
      case .digest: return "Fingerprint or Base64"
      case .without: return "Leave out"
      case .roughGPS: return "Rough position"
      case .wave: return "Draw the sound"
      case .enhance: return "Enhance"
      case .upscale: return "Enlarge"
      case .scale: return "Scale"
      case .density: return "Screen density"
      case .scan: return "Scan"
      case .gray: return "Black and white"
      case .srgb: return "Convert to sRGB"
      case .blurBackground: return "Blur the background"
      case .round: return "Round the corners"
      case .tile: return "Cut into tiles"
      case .layers: return "Layers"
      case .slowMotion: return "Slow motion"
      case .still: return "One frame"
      case .rate: return "Frame rate"
      case .lines: return "Resolution"
      case .voice: return "Keep the voice"
      case .mono: return "Mono"
      case .fade: return "Fade in and out"
      case .pitch: return "Pitch"
      case .noSilence: return "Skip the silences"
      case .lock: return "Add a password"
      case .unlock: return "Remove the password"
      case .numbers: return "Number the pages"
      case .sheet: return "Pages per sheet"
      case .dpi: return "Page resolution"
      case .pictures: return "Take out the pictures"
      case .tables: return "Take out the tables"
      case .tidy: return "Tidy the code"
      }
    }

    var symbol: String {
      switch self {
      case .trim: return "scissors"
      case .divide: return "square.split.2x1"
      case .speed: return "gauge.with.needle"
      case .loop: return "repeat"
      case .reverse: return "backward"
      case .mute: return "speaker.slash"
      case .normalize: return "speaker.wave.2"
      case .frames: return "film.stack"
      case .crop: return "crop"
      case .turn: return "rotate.right"
      case .removeBackground: return "person.crop.rectangle"
      case .pages: return "doc.text.magnifyingglass"
      case .dropPages: return "minus.rectangle.portrait"
      case .lighter: return "leaf"
      case .sync: return "waveform.path"
      case .adjust: return "slider.horizontal.3"
      case .border: return "square.dashed"
      case .mark: return "signature"
      case .digest: return "number"
      case .without: return "eye.slash"
      case .roughGPS: return "location.circle"
      case .wave: return "waveform"
      case .enhance: return "wand.and.stars"
      case .upscale: return "arrow.up.left.and.arrow.down.right"
      case .scale: return "arrow.down.right.and.arrow.up.left"
      case .density: return "rectangle.on.rectangle"
      case .scan: return "doc.viewfinder"
      case .gray: return "circle.lefthalf.filled"
      case .srgb: return "paintpalette"
      case .blurBackground: return "person.and.background.dotted"
      case .round: return "app"
      case .tile: return "square.grid.3x3"
      case .layers: return "square.3.layers.3d"
      case .slowMotion: return "tortoise"
      case .still: return "photo"
      case .rate: return "film"
      case .lines: return "rectangle.arrowtriangle.2.inward"
      case .voice: return "person.wave.2"
      case .mono: return "speaker.wave.1"
      case .fade: return "waveform.path.ecg"
      case .pitch: return "tuningfork"
      case .noSilence: return "forward.end"
      case .lock: return "lock"
      case .unlock: return "lock.open"
      case .numbers: return "textformat.123"
      case .sheet: return "rectangle.split.2x2"
      case .dpi: return "circle.grid.3x3"
      case .pictures: return "photo.on.rectangle"
      case .tables: return "tablecells"
      case .tidy: return "curlybraces"
      }
    }

    var summary: String {
      switch self {
      case .trim: return "From one second to another"
      case .divide: return "By time, in parts, by chapter or by page"
      case .speed: return "Faster or slower, at the same pitch"
      case .loop: return "The same thing again"
      case .reverse: return "From the end to the beginning"
      case .mute: return "The video without its sound"
      case .normalize: return "The same volume for every file"
      case .frames: return "Pictures of the video, so many seconds apart"
      case .crop: return "Square, 16 to 9, or a box of your own"
      case .turn: return "Rotate, mirror or flip"
      case .removeBackground: return "Keep only the subject"
      case .pages: return "These pages, in this order"
      case .dropPages: return "All the pages but these"
      case .lighter: return "A smaller file that looks the same"
      case .sync: return "Later or earlier, to match the picture"
      case .adjust: return "Brightness, contrast, saturation or blur"
      case .border: return "A frame around it, in white or black"
      case .mark: return "Words in the corner"
      // Base64 is the whole file written as text, not a fingerprint of it.
      case .digest: return "Its SHA-256 fingerprint, or the whole file as Base64 text"
      case .without: return "The GPS position, the serial numbers, the camera’s name, the date or the author"
      case .roughGPS: return "The GPS position to within so many kilometers"
      case .wave: return "A video of its waveform, to post where only videos go"
      case .enhance: return "Better light and colors, chosen by macOS"
      case .upscale: return "Two, three or four times as large"
      case .scale: return "A share of its size: half, a quarter, any percentage"
      case .density: return "A Retina screenshot at 1x or 2x, read from its DPI"
      case .scan: return "The sheet in the photo, straightened and lit"
      case .gray: return "Without its colors"
      case .srgb: return "The colors every browser and phone shows the same"
      case .blurBackground: return "The subject stays sharp"
      case .round: return "Transparent corners"
      case .tile: return "So many across and so many down"
      case .layers: return "A picture for each layer of a Photoshop file"
      case .slowMotion: return "Slower, with the frames in between made up"
      case .still: return "The picture at that moment"
      case .rate: return "So many frames a second"
      case .lines: return "No larger than 1080p, 720p and so on"
      case .voice: return "Without the noise behind it"
      case .mono: return "One channel"
      case .fade: return "The sound comes up at the start and goes down at the end"
      case .pitch: return "Higher or lower, and as long as before"
      case .noSilence: return "Long pauses are cut out"
      case .lock: return "Asked for every time, and never written down"
      case .unlock: return "Asked for every time, and never written down"
      case .numbers: return "At the foot of every page"
      case .sheet: return "Two, four or more on each sheet"
      case .dpi: return "How finely they are drawn as pictures"
      case .pictures: return "As they were put in the PDF"
      case .tables: return "Into a spreadsheet"
      case .tidy: return "JSON, XML, CSS and JavaScript, short or in order"
      }
    }

    /// What it starts as.
    var blank: Tool {
      switch self {
      case .trim: return .trim(Span(from: 0, to: 30))
      case .divide: return .divide(.parts(2))
      case .speed: return .speed(2)
      case .loop: return .loop(2)
      case .reverse: return .reverse
      case .mute: return .mute
      case .normalize: return .normalize
      case .frames: return .frames(every: 5)
      case .crop: return .crop(.shape(1, 1))
      case .turn: return .turn(.right)
      case .removeBackground: return .removeBackground
      case .pages: return .pages(PageList("1-2")!)
      case .dropPages: return .dropPages(PageList("1")!)
      case .lighter: return .lighter
      case .sync: return .sync(250)
      case .adjust: return .adjust(.brightness, 10)
      case .border: return .border(40)
      case .mark: return .mark("©")
      case .digest: return .digest(.sha256)
      case .without: return .without(.gps)
      case .roughGPS: return .roughGPS(Tool.roughly)
      case .wave: return .wave
      case .enhance: return .enhance
      case .upscale: return .upscale(2)
      case .scale: return .scale(50)
      case .density: return .density(1)
      case .scan: return .scan
      case .gray: return .gray
      case .srgb: return .srgb
      case .blurBackground: return .blurBackground
      case .round: return .round(40)
      case .tile: return .tile(3, 3)
      case .layers: return .layers
      case .slowMotion: return .slowMotion(2)
      case .still: return .still(at: 10)
      case .rate: return .rate(30)
      case .lines: return .lines(1080)
      case .voice: return .voice
      case .mono: return .mono
      case .fade: return .fade(2)
      case .pitch: return .pitch(2)
      case .noSilence: return .noSilence
      case .lock: return .lock
      case .unlock: return .unlock
      case .numbers: return .numbers
      case .sheet: return .sheet(2)
      case .dpi: return .dpi(300)
      case .pictures: return .pictures
      case .tables: return .tables
      case .tidy: return .tidy(.pretty)
      }
    }

    /// What it can be done to. A PDF and no other document: the rest have no
    /// pages until something is made of them.
    var kinds: Set<ConvertKind> {
      switch self {
      case .trim, .divide, .speed, .loop, .reverse, .normalize: return [.audio, .video]
      case .mute, .frames: return [.video]
      case .crop, .turn: return [.image, .video, .document]
      case .removeBackground: return [.image, .video]
      case .pages, .dropPages: return [.document]
      case .lighter: return [.image, .video, .audio, .document]
      case .sync: return [.video]
      case .adjust, .border, .mark: return [.image]
      case .digest: return Set(ConvertKind.allCases)
      case .without: return [.image]
      case .roughGPS: return [.image]
      case .wave: return [.audio]
      case .enhance: return [.image]
      case .upscale: return [.image]
      case .scale: return [.image, .video]
      case .density: return [.image]
      case .scan: return [.image]
      case .gray: return [.image, .video]
      case .srgb: return [.image]
      case .blurBackground: return [.image]
      case .round: return [.image]
      case .tile: return [.image]
      case .layers: return [.image]
      case .slowMotion: return [.video]
      case .still: return [.video]
      case .rate: return [.video]
      case .lines: return [.video]
      case .voice: return [.audio, .video]
      case .mono: return [.audio, .video]
      case .fade: return [.audio, .video]
      case .pitch: return [.audio, .video]
      case .noSilence: return [.audio, .video]
      case .lock: return [.document]
      case .unlock: return [.document]
      case .numbers: return [.document]
      case .sheet: return [.document]
      case .dpi: return [.document]
      case .pictures: return [.document]
      case .tables: return [.document, .image]
      case .tidy: return [.data, .document]
      }
    }
  }

  var kind: Kind {
    switch self {
    case .mute: return .mute
    case .normalize: return .normalize
    case .reverse: return .reverse
    case .speed: return .speed
    case .loop: return .loop
    case .trim: return .trim
    case .divide: return .divide
    case .turn: return .turn
    case .crop: return .crop
    case .removeBackground: return .removeBackground
    case .pages: return .pages
    case .dropPages: return .dropPages
    case .frames: return .frames
    case .lighter: return .lighter
    case .sync: return .sync
    case .adjust: return .adjust
    case .border: return .border
    case .mark: return .mark
    case .digest: return .digest
    case .without: return .without
    case .roughGPS: return .roughGPS
    case .wave: return .wave
    case .enhance: return .enhance
    case .upscale: return .upscale
    case .scale: return .scale
    case .density: return .density
    case .scan: return .scan
    case .gray: return .gray
    case .srgb: return .srgb
    case .blurBackground: return .blurBackground
    case .round: return .round
    case .tile: return .tile
    case .layers: return .layers
    case .slowMotion: return .slowMotion
    case .still: return .still
    case .rate: return .rate
    case .lines: return .lines
    case .voice: return .voice
    case .mono: return .mono
    case .fade: return .fade
    case .pitch: return .pitch
    case .noSilence: return .noSilence
    case .lock: return .lock
    case .unlock: return .unlock
    case .numbers: return .numbers
    case .sheet: return .sheet
    case .dpi: return .dpi
    case .pictures: return .pictures
    case .tables: return .tables
    case .tidy: return .tidy
    }
  }

  /// What people reach for, by what is in their hand.
  static func handy(for kind: ConvertKind) -> [Tool] {
    DoThisTo.words(for: kind).compactMap(Tool.init(word:))
  }

  /// What a tool is about, for a gallery of them in groups.
  enum Family: String, CaseIterable {
    case shape, look, size, time, sound, pages, tells

    var title: String {
      switch self {
      case .shape: return "Shape"
      case .look: return "Look"
      case .size: return "Size"
      case .time: return "Time"
      case .sound: return "Sound"
      case .pages: return "Pages"
      case .tells: return "What it tells"
      }
    }
  }

  var family: Family {
    if case .divide(.pages) = self { return .pages }
    switch kind {
    case .crop, .turn, .round, .tile, .border: return .shape
    case .removeBackground, .gray, .blurBackground, .enhance, .adjust, .scan, .srgb, .mark: return .look
    case .upscale, .scale, .density, .lighter, .lines, .dpi, .rate: return .size
    case .trim, .divide, .speed, .loop, .reverse, .slowMotion, .still, .frames, .fade, .noSilence: return .time
    case .mute, .normalize, .sync, .voice, .mono, .pitch, .wave: return .sound
    case .pages, .dropPages, .lock, .unlock, .numbers, .sheet, .pictures, .tables, .layers: return .pages
    case .digest, .without, .roughGPS, .tidy: return .tells
    }
  }

  /// Its name under a round control: the tool's own, or its kind's where
  /// that is too long to read there.
  var short: String { title.count > 20 ? kind.title : title }

  /// What a kind of file has until somebody chooses: two rows of round
  /// controls, the most reached for first. None that fits one file and not
  /// the next, as a part from here to there does: those are in the gallery.
  static let usual: [ConvertKind: [String]] = [
    .image: ["nobg", "gray", "crop1x1", "rotate90", "upscale2x", "round40", "blurbg", "enhance"],
    .video: ["mute", "speed2x", "normalize", "rotate90", "crop1x1", "crop9x16", "1080p", "slowmo2x"],
    .audio: ["normalize", "speed1.5x", "split2", "voice", "mono", "fade2s", "nosilence", "wave"],
    .document: ["splitpages", "rotate90", "crop1x1", "compress", "askpassword", "unlock", "numbers", "images"],
  ]

  /// How far into a sound or a film it reaches, in seconds: where a trim
  /// ends, the moment a still is taken, a fade in and out. Nil for what has
  /// nothing to do with time.
  var reach: Double? {
    switch self {
    case .trim(let span, _): return span.to ?? span.from
    case .still(let at): return at
    case .divide(.every(let seconds)): return seconds
    case .frames(let seconds): return seconds
    case .fade(let seconds): return 2 * seconds
    default: return nil
    }
  }

  /// Whether it does anything to that file, as far as is known of it: no
  /// "Keep 0:00 to 0:30" for a clip of three seconds.
  func fits(_ file: ProcessableFile) -> Bool {
    guard let reach, let duration = file.duration else { return true }
    return reach < duration
  }

  /// What to offer of these, for these files: what suits them all, and one of
  /// each kind, the first in the order given. Speed 1.5× and Speed 2× side by
  /// side was one choice offered twice.
  static func offered(_ tools: [Tool], for files: [ProcessableFile]) -> [Tool] {
    var seen: Set<String> = []
    return tools.filter { tool in files.allSatisfy { tool.suits($0.fileType) && tool.fits($0) } && seen.insert(tool.offeredOnce).inserted }
  }

  /// What counts as offering the same thing twice: two speeds are one change
  /// in two amounts, two crop shapes are two results.
  private var offeredOnce: String {
    if case .crop(.shape(let across, let down)) = self { return "\(kind) \(across):\(down)" }
    return "\(kind)"
  }

  /// What it makes is about the file, and not the file.
  /// And a locked copy is beside the document: in its place, what is kept of the
  /// original would be it without its password, out of sight.
  var leavesTheOriginal: Bool { [.digest, .frames, .wave, .still, .layers, .pictures, .tables, .lock].contains(kind) }

  /// Not the file made lighter or heavier: what it weighs beside the file says
  /// nothing.
  var makesSomethingElse: Bool { leavesTheOriginal && self != .lock }

  /// What it makes of a film is pictures.
  var takesAFrame: Bool { kind == .frames || kind == .still }

  /// What it makes is a set, and goes in a folder.
  var makesASet: Bool { [.layers, .pictures].contains(kind) }

  var asksAPassword: Bool { self == .lock || self == .unlock }

  /// As it would be read back: a preset keeps the word, and a word nothing reads
  /// takes the preset with it.
  var readable: Tool? { Tool(word: word) }

  /// What another step of takes its place: a turn one way is instead of a turn
  /// another way, and not instead of a mirror.
  var slot: String {
    if case .turn(let turn) = self, turn == .mirror || turn == .flip { return turn.rawValue }
    // And brighter is not instead of more contrast.
    if case .adjust(let what, _) = self { return what.rawValue }
    // And without its place is not instead of without its date.
    if case .without(let part) = self { return part.rawValue }
    // One size at a time, however it is said.
    if case .density = self { return Kind.scale.rawValue }
    return kind.rawValue
  }

  /// A share or a density: a size, said another way than a width.
  var saysASize: Bool { slot == Kind.scale.rawValue }

  func suits(_ type: UTType) -> Bool {
    if case .divide(let division) = self {
      if case .pages = division { return type.conforms(to: .pdf) }
      return ConvertKind(fileType: type).map([.audio, .video].contains) ?? false
    }
    if case .digest = self { return true }
    if case .tidy = self { return Tidier.language(of: type) != nil }
    if case .layers = self { return PSDLayers.reads(type) }
    if kind == .tables, type.conforms(to: .pdf) { return true }
    guard let kind = ConvertKind(fileType: type), self.kind.kinds.contains(kind) else { return false }
    // A PDF has a way to say it is turned, and none to say it is mirrored.
    return kind != .document || (type.conforms(to: .pdf) && self != .turn(.mirror) && self != .turn(.flip))
  }

  /// "Keep a part: 0:10 to 0:45", as a step is listed.
  var title: String {
    switch self {
    case .speed(let times): return "Speed \(Self.text(times))×"
    case .loop(let times): return "Repeat \(times) times"
    case .trim(let span, _): return "Keep \(span.from.map(Self.clock) ?? "the start") to \(span.to.map(Self.clock) ?? "the end")"
    case .divide(.every(let seconds)): return "Divide every \(Self.clock(seconds))"
    case .divide(.parts(let count)): return "Divide in \(count)"
    case .divide(.chapters): return "Divide by chapter"
    case .divide(.pages(let count)): return count == 1 ? "Divide page by page" : "Divide every \(count) pages"
    case .turn(let turn): return turn.title
    case .crop(.shape(let across, let down)): return "Crop \(across):\(down)"
    case .crop(.box(_, _, let width, let height)): return "Crop \(width) × \(height)"
    case .crop(.cell(let column, let row, _, _)): return "Tile \(column), \(row)"
    case .pages(let list): return "Pages \(list.text)"
    case .dropPages(let list): return "Without pages \(list.text)"
    case .frames(let seconds): return "A frame every \(Self.text(seconds)) s"
    case .sync(let thousandths): return "Sound \(abs(thousandths)) ms \(thousandths < 0 ? "earlier" : "later")"
    case .adjust(let what, let much): return "\(what.rawValue.capitalized) \(what == .blur || much < 0 ? "" : "+")\(much)"
    case .border(let width, let isBlack): return "\(isBlack ? "Black" : "White") border, \(width) px"
    case .mark(let text): return "Watermark “\(text)”"
    case .digest(let digest): return digest == .sha256 ? "SHA-256" : "Base64"
    case .without(let part): return part.title
    case .roughGPS(let kilometres): return "GPS position to within \(kilometres) km"
    case .upscale(let times): return "Enlarge \(times)×"
    case .scale(let share): return share == 50 ? "Half its size" : "\(share)% of its size"
    case .density(let times): return "At \(times)×"
    case .round(let radius): return "Round the corners, \(radius) px"
    case .tile(let across, let down): return "Cut into \(across) × \(down)"
    case .slowMotion(let times): return "Slow motion \(times)×"
    case .still(let second): return "The frame at \(Self.clock(second))"
    case .rate(let frames): return "\(frames) frames a second"
    case .lines(let lines): return lines == 2160 ? "4K at most" : "\(lines)p at most"
    case .fade(let seconds): return "Fade in and out, \(Self.text(seconds)) s"
    case .pitch(let steps): return "Pitch \(steps > 0 ? "+" : "")\(steps)"
    case .sheet(let count): return "\(count) pages a sheet"
    case .dpi(let dots): return "\(dots) dpi"
    case .tidy(let tidying): return tidying == .min ? "Minified" : "Pretty-printed"
    case .mute, .normalize, .reverse, .removeBackground, .lighter, .wave, .enhance, .scan, .gray, .srgb, .blurBackground, .layers,
         .voice, .mono, .noSilence, .lock, .unlock, .numbers, .pictures, .tables:
      return kind.title
    }
  }

  /// 80 as 1:20.
  static func clock(_ seconds: Double) -> String {
    let whole = Int(seconds), rest = seconds - Double(whole)
    let tail = rest > 0.0005 ? text(rest).dropFirst() : ""
    let minutes = whole / 60 % 60, left = whole % 60
    let clock = whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, minutes, left) : String(format: "%d:%02d", minutes, left)
    return clock + tail
  }
}

extension Tool.Without {
  var title: String {
    switch self {
    case .gps: return "Without the GPS position"
    case .serial: return "Without the serial numbers"
    case .camera: return "Without the camera’s name"
    case .date: return "Without the date"
    case .author: return "Without the author"
    }
  }
}

extension Tool.Turn {
  var title: String {
    switch self {
    case .right: return "Rotate right"
    case .half: return "Rotate upside down"
    case .left: return "Rotate left"
    case .mirror: return "Mirror"
    case .flip: return "Flip"
    }
  }
}
