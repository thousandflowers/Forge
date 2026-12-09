import CoreGraphics
import Foundation

/// Whether a file being dragged was shaken: left and right, quickly, more than
/// once. Fed where the pointer is as the drag goes on; each step gives a new
/// detector and says nothing of the old one.
///
/// A shake is three turns within `window`, between strokes each at least
/// `stroke` long and much more across than up or down: a drag that wanders,
/// trembles or goes up and down is never one. It is said once a drag.
struct ShakeDetector: Equatable {
  static let turns = 3
  static let window: TimeInterval = 0.6
  static let stroke: CGFloat = 30
  /// How much more across than up or down a stroke is.
  static let across: CGFloat = 1.5

  struct Sample: Equatable {
    let point: CGPoint
    let time: TimeInterval
  }

  /// Where the stroke under way began.
  private(set) var start: Sample?
  /// How far it has gone: where it will have turned, if it turns.
  private(set) var farthest: Sample?
  /// Left or right, once the stroke under way is long enough to count.
  private(set) var direction: CGFloat = 0
  /// When it turned, between strokes that count.
  private(set) var turnedAt: [TimeInterval] = []
  /// It was shaken: said once, until the next drag.
  private(set) var didShake = false

  func adding(_ point: CGPoint, at time: TimeInterval) -> ShakeDetector {
    guard !didShake else { return self }
    let here = Sample(point: point, time: time)
    guard let start, let farthest else { return Self(start: here, farthest: here) }
    if direction == 0 { return began(from: start, to: here) }
    // Further the same way: the stroke goes on.
    if (point.x - farthest.point.x) * direction >= 0 {
      return Self(start: start, farthest: Self.isAcross(from: start, to: here) ? here : farthest, direction: direction, turnedAt: turnedAt)
    }
    // Back the other way, but not yet far enough to be a stroke.
    guard abs(point.x - farthest.point.x) >= Self.stroke else { return self }
    // The stroke that ended, and the one that began, both across.
    guard Self.isAcross(from: start, to: farthest), Self.isAcross(from: farthest, to: here) else {
      return Self(start: here, farthest: here)
    }
    let turns = (turnedAt + [farthest.time]).filter { time - $0 <= Self.window }
    return Self(start: farthest, farthest: here, direction: -direction, turnedAt: turns, didShake: turns.count >= Self.turns)
  }

  /// The first stroke counts once it is long enough and across; one that
  /// wanders up or down starts again from where it is.
  private func began(from start: Sample, to here: Sample) -> ShakeDetector {
    let dx = here.point.x - start.point.x
    guard abs(dx) >= Self.stroke else {
      return abs(here.point.y - start.point.y) >= Self.stroke ? Self(start: here, farthest: here) : self
    }
    guard Self.isAcross(from: start, to: here) else { return Self(start: here, farthest: here) }
    return Self(start: start, farthest: here, direction: dx > 0 ? 1 : -1)
  }

  private static func isAcross(from a: Sample, to b: Sample) -> Bool {
    abs(b.point.x - a.point.x) > across * abs(b.point.y - a.point.y)
  }
}
