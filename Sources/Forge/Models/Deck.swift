import SwiftUI

/// How History opens a row's pictures under the pointer.
enum HistoryPictures: String, Codable, CaseIterable, Sendable {
  case fan, row

  var title: String {
    switch self {
    case .fan: return "As a fan"
    case .row: return "In a row"
    }
  }
}

/// Where a card of a deck lies, from where it would stand straight.
struct CardPose: Equatable {
  var rotation: Double
  var x: Double
  var y: Double
  var scale: Double = 1

  static let straight = CardPose(rotation: 0, x: 0, y: 0)
}

/// A row's pictures as a deck of cards: at rest a little crooked, the top
/// one nearly straight; under the pointer opened as a fan, or in a row.
/// One picture stays straight and does not open.
struct Deck: Equatable {
  /// Cards shown; more are said as "+N".
  static let most = 3
  /// A card at rest, as HistoryThumb draws it.
  static let card = CGSize(width: 39, height: 30)
  /// The column the deck has: room for the fan, so that it never covers the
  /// sentence beside it.
  static let column = max(88, (2...most).map { Deck(pictures: $0).fanWidth }.max().map { $0.rounded(.up) } ?? 88)

  /// At rest, bottom first. The top card's is last, whatever the count.
  private static let resting = [CardPose(rotation: -9, x: -3, y: 1), CardPose(rotation: 6, x: 3, y: -1), CardPose(rotation: -1, x: 0, y: 0)]
  private static let fanAngle = 13.0, fanReach = 19.0, fanScale = 1.12
  /// The middle of the hand is raised; its ends are not.
  private static let fanLow = 4.0, fanHigh = -5.0
  static let rowScale = 1.75
  private static let rowGap = 4.0, rowLift = -4.0
  /// From one card's centre to the next: a card's width, and the gap.
  private static let rowStep = card.width * rowScale + rowGap
  /// Round the row, the same on every side.
  private static let backdropMargin = 10.0

  let cards: Int
  let extra: Int

  init(pictures: Int) {
    cards = min(max(pictures, 0), Self.most)
    extra = max(pictures - Self.most, 0)
  }

  var opens: Bool { cards > 1 }

  var rest: [CardPose] { cards > 1 ? Array(Self.resting.suffix(cards)) : Array(repeating: .straight, count: cards) }

  /// Opened, bottom first.
  func open(_ style: HistoryPictures) -> [CardPose] {
    guard opens else { return rest }
    return (0..<cards).map { index in
      switch style {
      case .fan:
        // From -1 at the left end to 1 at the right.
        let t = Double(index) * 2 / Double(cards - 1) - 1
        return CardPose(rotation: t * Self.fanAngle, x: t * Self.fanReach, y: Self.fanHigh + abs(t) * (Self.fanLow - Self.fanHigh), scale: Self.fanScale)
      case .row:
        return CardPose(rotation: 0, x: Double(index) * Self.rowStep, y: Self.rowLift, scale: Self.rowScale)
      }
    }
  }

  /// Places in the opened deck: the cards, and in a row the "+N" after them.
  func slots(_ style: HistoryPictures) -> Int { cards + (style == .row && extra > 0 ? 1 : 0) }

  /// Where the "+N" goes in a row.
  var chip: CardPose { CardPose(rotation: 0, x: Double(cards) * Self.rowStep, y: Self.rowLift, scale: Self.rowScale) }

  /// The raised ground a row lies on, from the deck's centre.
  var backdrop: (width: Double, height: Double, x: Double, y: Double) {
    let span = Double(slots(.row) - 1) * Self.rowStep
    return (span + Self.card.width * Self.rowScale + 2 * Self.backdropMargin,
            Self.card.height * Self.rowScale + 2 * Self.backdropMargin, span / 2, Self.rowLift)
  }

  /// How wide the fan is, every corner of every card: each is scaled about
  /// its centre, turned about its bottom edge, then moved.
  var fanWidth: Double {
    let edges = open(.fan).flatMap { pose -> [Double] in
      let half = (w: Self.card.width * pose.scale / 2, h: Self.card.height * pose.scale / 2)
      let bottom = Self.card.height / 2, angle = pose.rotation * .pi / 180
      return [(-half.w, -half.h), (half.w, -half.h), (-half.w, half.h), (half.w, half.h)].map { x, y in
        x * cos(angle) - (y - bottom) * sin(angle) + pose.x
      }
    }
    return 2 * (edges.map(abs).max() ?? 0)
  }

  /// With Reduce Motion the poses do not move: one fades into the other.
  static func moves(reduceMotion: Bool) -> Bool { !reduceMotion }

  static func animation(reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.7)
  }
}
