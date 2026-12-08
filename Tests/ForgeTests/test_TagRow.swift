import XCTest
@testable import Forge

/// A row of tags tries the most that fit, and never more than it is allowed.
final class TagRowTests: XCTestCase {
  func test_withNoLimit_everyCountIsTried_mostFirst() {
    XCTAssertEqual(TagRow.counts(of: 3, most: nil), [3, 2, 1, 0])
  }

  func test_aLimit_capsWhatIsTried_andTheRestIsCounted() {
    XCTAssertEqual(TagRow.counts(of: 5, most: 2), [2, 1, 0])
    XCTAssertEqual(TagRow.counts(of: 1, most: 2), [1, 0])
    XCTAssertEqual(TagRow.counts(of: 0, most: 2), [0])
  }
}
