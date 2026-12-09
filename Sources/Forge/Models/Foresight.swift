import CoreGraphics
import UniformTypeIdentifiers

/// What a choice in the drag menu would make of a picture, before it is made:
/// said as History says what was made, but ahead, and shown on the picture.
/// Worked out from the steps the choice runs and from what trying them made.
struct Foresight: Hashable {
  /// How a part of the sentence is written.
  enum Ink: Hashable {
    /// Grey: what stays, and the words around what does not.
    case plain
    /// White: what the choice changes.
    case changed
    /// Orange, and said in words: heavier than the original.
    case bigger
  }

  struct Part: Hashable {
    let text: String
    let ink: Ink
    /// Left out where the line has no room: the tile beside it says it too.
    var isSpare = false
  }

  /// What the picture shows of it.
  enum Look: Hashable {
    case same
    /// What is kept, in the picture's own unit square, top left at zero.
    case cut(kept: CGRect)
    /// Its size against the original's, side for side.
    case shrunk(to: CGFloat)

    func hash(into hasher: inout Hasher) {
      switch self {
      case .same: hasher.combine(0)
      case .cut(let kept): [kept.minX, kept.minY, kept.width, kept.height].forEach { hasher.combine($0) }
      case .shrunk(let scale): hasher.combine(scale)
      }
    }
  }

  let parts: [Part]
  let look: Look
  /// What its tile says: the one thing that changes.
  let tile: String
  /// The tile for somebody listening: the arrow in words.
  let tileSpoken: String

  var sentence: String { parts.map(\.text).joined() }
  var shortSentence: String { parts.filter { !$0.isSpare }.map(\.text).joined() }
}

extension Foresight {
  /// A picture written again is always a little off: heavier by enough to be told.
  static func isBigger(_ bytes: Int64, than size: Int64) -> Bool { Double(bytes) > Double(size) * 1.05 }

  /// What the file is, before anything is chosen: `PNG · 851 kB · 1200 × 800`.
  static func atRest(_ type: UTType, size: Int64, shape: Dimensions?) -> String {
    [OutputFormat(type: type).label, size.sizeText, shape.map(said)].compactMap { $0 }.joined(separator: " · ")
  }

  /// - Parameters:
  ///   - type: what the file is now, with its `size` and `shape`.
  ///   - chain: the steps the choice runs on it.
  ///   - made: what trying them on it came out as. Nil where it cannot be made.
  static func of(_ type: UTType, size: Int64, shape: Dimensions?, chain: [Operation], made: AskSession.Weight) -> Foresight? {
    guard let bytes = made.bytes else { return nil }
    // In History's words: the formats as it joins them, every other step as it says it.
    let into = chain.compactMap { if case .convertFormat(let to) = $0 { return OutputFormat(type: to).label } else { return nil } }
    let now = OutputFormat(type: type).label
    let isNewFormat = !into.isEmpty && into != [now]
    let format = isNewFormat ? into.joined(separator: " + ") : now
    let others = PresetChip.said(chain.filter { !$0.isFormat && $0.resized == nil })
    let box = chain.compactMap(\.resized).last.flatMap { $0.width != nil && $0.height != nil ? $0.mode : nil }
    let out = made.shape.flatMap { $0 == shape ? nil : $0 }
    let isBigger = isBigger(bytes, than: size)

    var parts: [Part]
    var steps = others.map { Part(text: ", \($0)", ink: .plain) }
    switch (out, box?.outcome) {
    case let (out?, outcome?):
      parts = [Part(text: "becomes a ", ink: .plain), Part(text: said(out), ink: .changed), Part(text: " \(format), \(outcome)", ink: .plain)]
    case let (out?, nil):
      parts = [Part(text: "becomes \(format), ", ink: .plain), Part(text: said(out), ink: .changed)]
    case (nil, _) where isNewFormat:
      parts = [Part(text: "becomes ", ink: .plain), Part(text: format, ink: .changed)]
    case (nil, _) where !others.isEmpty:
      // Nothing new about what it is: as History says a run with no format in it.
      parts = [Part(text: "is converted: " + others.joined(separator: ", "), ink: .plain)]
      steps = []
    case (nil, _):
      parts = [Part(text: "stays \(format)", ink: .plain)]
    }
    parts += steps
    // Beside a new size the weight is a footnote; alone, it is the news.
    let isSpare = out != nil && !isBigger
    let saving = out == nil ? ResultCard.smaller(from: size, to: bytes).map { ", \($0)" } ?? "" : ""
    parts += [
      Part(text: " · ", ink: .plain, isSpare: isSpare),
      Part(text: SizeWords.said(bytes.sizeText, isBigger: isBigger) + saving, ink: isBigger ? .bigger : isSpare ? .plain : .changed, isSpare: isSpare),
    ]

    // ponytail: heavier wins the tile over a new size; a picture made larger
    // than it was is the one case where both change.
    let tile = isBigger ? "↑ \(bytes.sizeText)" : out.map(said) ?? bytes.sizeText
    return Foresight(
      parts: parts, look: look(of: shape, into: out, chain: chain), tile: tile,
      tileSpoken: isBigger ? SizeWords.said(bytes.sizeText, isBigger: true) : tile
    )
  }

  /// A crop shows what it cuts away; a resize, the picture smaller inside the
  /// original's size. Anything else, a turn among them, leaves it as it is.
  private static func look(of shape: Dimensions?, into out: Dimensions?, chain: [Operation]) -> Look {
    guard let shape, let out, shape.width > 0, shape.height > 0, out.width > 0, out.height > 0 else { return .same }
    let whole = CGSize(width: shape.width, height: shape.height)
    // ponytail: the first cut, against the picture as it came; a crop after
    // a turn or a resize is drawn on the picture before them.
    for step in chain {
      guard let box = cut(by: step, in: whole, into: out) else { continue }
      let kept = CGRect(x: box.minX / whole.width, y: box.minY / whole.height, width: box.width / whole.width, height: box.height / whole.height)
      if kept.width < 0.99 || kept.height < 0.99 { return .cut(kept: kept) }
    }
    guard chain.contains(where: \.isResize) else { return .same }
    let scale = min(CGFloat(out.width) / whole.width, CGFloat(out.height) / whole.height)
    // ponytail: one made larger looks as it is; its size is in the sentence.
    return scale < 0.99 ? .shrunk(to: scale) : .same
  }

  /// What a step keeps of the picture, counted from its top left; nil where it cuts nothing.
  private static func cut(by step: Operation, in whole: CGSize, into out: Dimensions) -> CGRect? {
    switch step {
    case .tool(.crop(let crop)):
      // Around the middle: where the subject is is found only when it is made.
      return try? crop.box(in: whole)
    case .resize(let width?, let height?, .cropCenter):
      return try? Tool.Crop.shape(width, height).box(in: whole)
    default:
      return nil
    }
  }

  private static func said(_ shape: Dimensions) -> String { "\(shape.width) × \(shape.height)" }
}

private extension Operation {
  var resized: (width: Int?, height: Int?, mode: ResizeFitMode)? {
    if case .resize(let width, let height, let mode) = self { return (width, height, mode) } else { return nil }
  }

  /// Made a size, rather than cut to one.
  var isResize: Bool {
    switch self {
    case .resize, .tool(.scale): return true
    default: return false
    }
  }
}
