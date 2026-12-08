import AppKit
import XCTest
@testable import Forge

/// What the Settings tiles offer is worked out from the rules the app keeps,
/// and a value stored outside the offer is still shown.
final class SettingsChoicesTests: XCTestCase {
  // MARK: - Words in names

  func test_whyASignIsRefused_comesFromTheRuleThatRefusesIt() {
    XCTAssertNil(WordMark.whyNot("+"))
    XCTAssertNil(WordMark.whyNot("§"), "one of somebody's own is fine")
    XCTAssertEqual(WordMark.whyNot("a"), "Letters and numbers can’t start a word.")
    XCTAssertEqual(WordMark.whyNot("5"), WordMark.whyNot("a"))
    XCTAssertEqual(WordMark.whyNot(" "), "A space can’t start a word.")
    XCTAssertEqual(WordMark.whyNot("."), "“.” is part of names and paths.")
    XCTAssertEqual(WordMark.whyNot("{"), "“{” is part of names and paths.")
    XCTAssertEqual(WordMark.whyNot("\u{7}"), "That key doesn’t type a sign.")
    // The message and the rule never disagree.
    for sign in Array("_+#a5 ./:{}§é") {
      XCTAssertEqual(WordMark.whyNot(String(sign)) == nil, WordMark.from(String(sign)) != nil, "\(sign)")
    }
  }

  func test_aSecondSignTyped_takesThePlaceOfTheFirst() {
    XCTAssertEqual(WordMark.typed("_+", over: "_"), "+", "typed after it")
    XCTAssertEqual(WordMark.typed("+_", over: "_"), "+", "typed before it")
    XCTAssertEqual(WordMark.typed("+", over: "_"), "+", "typed over it, selected")
    XCTAssertEqual(WordMark.typed("__", over: "_"), "_", "the same again")
    XCTAssertEqual(WordMark.typed("", over: "_"), "", "emptied")
  }

  // MARK: - Conversions at once

  func test_conversionsAtOnce_offersDoubling_andWhatIsStored() {
    XCTAssertEqual(AppSettings.atOnceChoices(current: 2), [1, 2, 4, 8])
    XCTAssertEqual(AppSettings.atOnceChoices(current: 3), [1, 2, 3, 4, 8])
    XCTAssertEqual(AppSettings.atOnceChoices(current: 12), [1, 2, 4, 8, 12])
  }

  // MARK: - Said plainly

  func test_showInTheDock_isHidingTheIconTheOtherWayRound() {
    var settings = AppSettings()
    settings.hidesDockIcon = true
    XCTAssertFalse(settings.showsInDock)
    settings.showsInDock = true
    XCTAssertFalse(settings.hidesDockIcon)
  }

  func test_authorAndLocation_threeChoicesInPlainWords() {
    XCTAssertEqual(PrivacyPolicy.allCases.map(\.title), ["Keep them", "Remove the location", "Remove them"])
  }

  func test_whenABatchFinishes_nothingIsDoNothing() {
    XCTAssertEqual(AppSettings.WhenFinished.nothing.title, "Do nothing")
  }

  func test_appearance_lightDarkThenTheMac() {
    XCTAssertEqual(Appearance.allCases, [.light, .dark, .system])
  }
}

/// Click, hold the keys, let go: what was held at most is what is kept.
final class KeyRecordingTests: XCTestCase {
  func test_whatWasHeldAtMost_isKept_whenAllAreLetGo() {
    var recording = KeyRecording()
    XCTAssertNil(recording.reading([.shift]))
    XCTAssertNil(recording.reading([.shift, .command]))
    XCTAssertNil(recording.reading([.shift]), "one let go: the others still held")
    XCTAssertEqual(recording.reading([]), [.shift, .command])
  }

  func test_nothingHeld_isNothingKept() {
    var recording = KeyRecording()
    XCTAssertNil(recording.reading([]), "at least one key")
    XCTAssertTrue(recording.held.isEmpty)
  }

  func test_whatIsHeldNow_isShownWhileRecording() {
    var recording = KeyRecording()
    _ = recording.reading([.option, .control])
    XCTAssertEqual(recording.held, [.option, .control])
  }
}

/// The recorder listens only while it is looked at: in its own window, for
/// as long as Forge is in front and that window has the keys.
final class KeyListenerTests: XCTestCase {
  func test_keysTypedElsewhere_areLeftAlone() {
    XCTAssertEqual(KeyListener.answer(to: .keyDown, keyCode: 0, inItsWindow: false), .pass)
    XCTAssertEqual(KeyListener.answer(to: .keyDown, keyCode: 0, inItsWindow: true), .swallow)
    XCTAssertEqual(KeyListener.answer(to: .keyDown, keyCode: KeyListener.escape, inItsWindow: true), .cancel)
    XCTAssertEqual(KeyListener.answer(to: .flagsChanged, keyCode: 56, inItsWindow: true), .read)
    XCTAssertEqual(KeyListener.answer(to: .flagsChanged, keyCode: 56, inItsWindow: false), .pass)
  }

  func test_aSecondClick_cancels() {
    let listener = KeyListener()
    listener.toggle(in: nil) { _ in XCTFail("nothing was held") }
    XCTAssertTrue(listener.isListening)
    listener.toggle(in: nil) { _ in }
    XCTAssertFalse(listener.isListening)
  }

  func test_forgeGoingToTheBack_stopsIt() {
    let listener = KeyListener()
    listener.toggle(in: nil) { _ in }
    NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
    XCTAssertFalse(listener.isListening)
  }

  func test_itsWindowLosingTheKeys_stopsIt() {
    let window = NSWindow()
    let listener = KeyListener()
    listener.toggle(in: window) { _ in }
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    XCTAssertFalse(listener.isListening)
  }

  func test_goneWithItsView_itListensNoMore() {
    weak var gone: KeyListener?
    autoreleasepool {
      let listener = KeyListener()
      listener.toggle(in: nil) { _ in }
      gone = listener
    }
    XCTAssertNil(gone, "nothing keeps it, so its monitor is taken away with it")
  }
}

/// Settings written by another version still open.
final class SettingsFromElsewhereTests: XCTestCase {
  func test_aResultStyleNotKnownHere_fallsBack_andTheRestIsKept() throws {
    let json = #"{"resultStyle":"somewhereNew","defaultQuality":42}"#
    let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    XCTAssertEqual(settings.resultStyle, .corner, "a file that was there is somebody's: never the new Mac's quiet")
    XCTAssertEqual(settings.defaultQuality, 42, "one unknown value does not cost the others")
  }
}
