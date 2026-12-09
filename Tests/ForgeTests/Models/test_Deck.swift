import XCTest
import SwiftUI
@testable import Forge

/// A row's pictures as a deck of cards: crooked at rest, opened under the
/// pointer as a fan or in a row.
final class DeckTests: XCTestCase {
  func test_onePicture_staysStraight_andDoesNotOpen() {
    let deck = Deck(pictures: 1)
    XCTAssertEqual(deck.cards, 1)
    XCTAssertEqual(deck.extra, 0)
    XCTAssertEqual(deck.rest.map(\.rotation), [0])
    XCTAssertFalse(deck.opens)
  }

  func test_three_lieAtTheirAngles_theTopOneNearlyStraight() {
    let deck = Deck(pictures: 3)
    XCTAssertEqual(deck.rest.map(\.rotation), [-9, 6, -1], "bottom first, the top card last")
    XCTAssertEqual(deck.rest.map(\.x), [-3, 3, 0])
    XCTAssertTrue(deck.opens)
    XCTAssertEqual(Deck(pictures: 2).rest.last?.rotation, -1, "whatever the count, the top card is the one nearly straight")
  }

  func test_moreThanThree_showsThree_andSaysHowManyMore() {
    let deck = Deck(pictures: 8)
    XCTAssertEqual(deck.cards, 3)
    XCTAssertEqual(deck.extra, 5)
    XCTAssertEqual(deck.open(.fan).count, 3, "the fan: three cards")
    XCTAssertEqual(deck.slots(.row), 4, "the row: three cards and the +5")
    XCTAssertEqual(Deck(pictures: 3).slots(.row), 3)
    XCTAssertEqual(Deck(pictures: 3).extra, 0)
  }

  func test_theFan_isAHand_aroundTheBottom() {
    let fan = Deck(pictures: 3).open(.fan)
    XCTAssertEqual(fan.map(\.rotation), [-13, 0, 13])
    XCTAssertEqual(fan.map(\.x), [-19, 0, 19])
    XCTAssertEqual(fan.map(\.y), [4, -5, 4], "the middle card raised")
    XCTAssertEqual(Set(fan.map(\.scale)), [1.12])
    XCTAssertEqual(Deck(pictures: 2).open(.fan).map(\.rotation), [-13, 13])
  }

  /// Opened as a fan the deck stays in its column: the sentence beside it
  /// is never covered.
  func test_theFan_staysInItsColumn() {
    for count in 2...Deck.most {
      XCTAssertLessThanOrEqual(Deck(pictures: count).fanWidth, Deck.column, "\(count) cards")
    }
    XCTAssertGreaterThanOrEqual(Deck.column, 88)
  }

  func test_theRow_straightensThem_largerThanAtRest_sideBySide() {
    let deck = Deck(pictures: 8)
    let row = deck.open(.row)
    XCTAssertEqual(Set(row.map(\.rotation)), [0])
    XCTAssertEqual(Set(row.map(\.scale)), [1.75])
    let wide = Deck.card.width * 1.75
    let gaps = zip(row.dropFirst(), row).map { $0.x - $1.x - wide }
    XCTAssertEqual(gaps.count, 2)
    XCTAssertTrue(gaps.allSatisfy { $0 >= 2 }, "the next one to the right, never touching: \(gaps)")
    XCTAssertEqual(deck.chip.x - row[2].x, row[1].x - row[0].x, "the +5 takes the next place")
  }

  /// The ground under the row has the same margin all round, and takes the
  /// "+N" too.
  func test_theRowsGround_fitsItsCards() {
    for count in [2, 3, 8] {
      let deck = Deck(pictures: count), ground = deck.backdrop
      let first = deck.open(.row)[0].x, last = count > 3 ? deck.chip.x : deck.open(.row).last!.x
      let wide = Deck.card.width * 1.75, high = Deck.card.height * 1.75
      let side = (ground.width - (last - first + wide)) / 2
      XCTAssertEqual(side, (ground.height - high) / 2, accuracy: 0.001, "\(count): the same margin all round")
      XCTAssertGreaterThan(side, 4)
      XCTAssertEqual(ground.x, (first + last) / 2, accuracy: 0.001, "centred under them")
    }
  }

  func test_reduceMotion_fadesInsteadOfSpringing() {
    XCTAssertTrue(Deck.moves(reduceMotion: false))
    XCTAssertFalse(Deck.moves(reduceMotion: true))
    XCTAssertNotEqual(Deck.animation(reduceMotion: true), Deck.animation(reduceMotion: false))
  }
}

final class HistoryPicturesSettingTests: XCTestCase {
  func test_aFan_byDefault_andAnythingUnknownIsAFan() throws {
    XCTAssertEqual(AppSettings().historyPictures, .fan)
    var settings = AppSettings()
    settings.historyPictures = .row
    let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(read.historyPictures, .row)
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).historyPictures, .fan)
    let later = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"historyPictures":"spiral","defaultQuality":55}"#.utf8))
    XCTAssertEqual(later.historyPictures, .fan, "a way from another version is not worth the other settings")
    XCTAssertEqual(later.defaultQuality, 55)
    XCTAssertEqual(HistoryPictures.allCases.map(\.title), ["As a fan", "In a row"])
  }
}

/// Pictures are decoded once for each file, size and change: History scrolled
/// back up, or a deck opened again, shows what was made before.
final class PictureCacheTests: BaseTestCase {
  func test_theSamePicture_isDecodedOnce_untilTheFileChanges() async throws {
    let url = try Fixture.image(at: path("a.png"), width: 400, height: 300)
    let first = await PreviewImage.seen(url, maxPixels: 80)
    let again = await PreviewImage.seen(url, maxPixels: 80)
    XCTAssertTrue(first === again, "kept, not decoded again")
    let bigger = await PreviewImage.seen(url, maxPixels: 160)
    XCTAssertFalse(first === bigger, "another size is another picture")

    try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
    let changed = await PreviewImage.seen(url, maxPixels: 80)
    XCTAssertFalse(first === changed, "a file written again is looked at again")
  }

  /// Twice the largest it is shown at, for a Retina screen; not eight times.
  func test_aCardIsDecodedAtTwiceItsLargestSize() {
    XCTAssertEqual(HistoryThumb.pixels(height: 30, grows: 1.75), 137)
    XCTAssertEqual(HistoryThumb.pixels(height: 22, grows: 1), 58)
  }
}
