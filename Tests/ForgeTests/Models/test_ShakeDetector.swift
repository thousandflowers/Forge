import XCTest
@testable import Forge

/// A file shaken while it is dragged, and everything that is not a shake.
final class ShakeDetectorTests: XCTestCase {
  /// The pointer through these points, one every `step` seconds.
  private func drag(_ points: [(CGFloat, CGFloat)], step: TimeInterval = 0.05, from detector: ShakeDetector = ShakeDetector()) -> ShakeDetector {
    points.enumerated().reduce(detector) { $0.adding(CGPoint(x: $1.element.0, y: $1.element.1), at: Double($1.offset) * step) }
  }

  /// Left and right `times` strokes of `width`, `steps` samples a stroke.
  private func strokes(_ times: Int, width: CGFloat, rise: CGFloat = 0, steps: Int = 3) -> [(CGFloat, CGFloat)] {
    var points: [(CGFloat, CGFloat)] = [(500, 300)]
    for stroke in 0..<times {
      let (x0, y0) = points.last!
      let sign: CGFloat = stroke.isMultiple(of: 2) ? 1 : -1
      for step in 1...steps {
        let share = CGFloat(step) / CGFloat(steps)
        points.append((x0 + sign * width * share, y0 + rise * share))
      }
    }
    return points
  }

  func test_aRealShake_isOne() {
    XCTAssertTrue(drag(strokes(4, width: 80)).didShake)
  }

  func test_slowlyBackAndForth_isNot() {
    XCTAssertFalse(drag(strokes(6, width: 80), step: 0.12).didShake, "a turn every 0.36 s")
  }

  func test_tremblingUnderAStroke_isNot() {
    XCTAssertFalse(drag(strokes(10, width: 25)).didShake)
  }

  func test_upAndDown_isNot() {
    let vertical = strokes(6, width: 0).enumerated().map { ($0.element.0, $0.element.1 + ($0.offset % 6 < 3 ? 1 : -1) * CGFloat($0.offset % 3) * 30) }
    XCTAssertFalse(drag(vertical).didShake)
    XCTAssertFalse(drag(strokes(6, width: 40, rise: 60)).didShake, "more up than across")
  }

  func test_aLongStraightDrag_isNot() {
    XCTAssertFalse(drag((0..<40).map { (CGFloat($0) * 25, 300) }).didShake)
  }

  func test_saidOnceADrag_andAgainTheNext() {
    let shaken = drag(strokes(4, width: 80))
    XCTAssertTrue(shaken.didShake)
    let more = drag(strokes(8, width: 80), from: shaken)
    XCTAssertEqual(more, shaken, "nothing more is said in this drag")
    XCTAssertTrue(drag(strokes(4, width: 80)).didShake, "a new drag starts afresh")
  }

  func test_threeTurnsNeedAFourthStroke() {
    XCTAssertFalse(drag(strokes(3, width: 80)).didShake, "two turns")
  }
}
