import AppKit
import XCTest
@testable import Forge

/// Forge without its Dock icon: in the menu bar and nowhere else.
@MainActor
final class DockIconTests: XCTestCase {
  func test_theIconIsThere_untilSomebodyHidesIt() {
    XCTAssertFalse(AppSettings().hidesDockIcon)
  }

  /// Settings saved before there was the choice are read whole, icon and all.
  func test_settingsFromBeforeTheChoice_keepTheIcon_andTheRest() throws {
    var older = AppSettings()
    older.defaultQuality = 70
    older.wordMark = "@"
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as? [String: Any])
    json.removeValue(forKey: "hidesDockIcon")

    let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))

    XCTAssertFalse(decoded.hidesDockIcon)
    XCTAssertEqual(decoded.defaultQuality, 70)
    XCTAssertEqual(decoded.wordMark, "@")
  }

  func test_theChoiceIsKept() throws {
    var settings = AppSettings()
    settings.hidesDockIcon = true
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertTrue(back.hidesDockIcon)
    XCTAssertEqual(back, settings)
  }

  /// Hidden, Forge is what macOS calls an accessory: no Dock icon, no place
  /// in ⌘Tab, and its windows open all the same.
  func test_hidden_isAnAccessory_andShownIsAnAppLikeAnyOther() {
    XCTAssertEqual(DockIcon.policy(hidden: true), .accessory)
    XCTAssertEqual(DockIcon.policy(hidden: false), .regular)
  }

  /// Nothing is asked of macOS where Forge is already as it should be:
  /// every setting saved would have taken the window from the front.
  func test_nothingChangesWhereItIsAlreadySo() {
    XCTAssertNil(DockIcon.change(from: .regular, hidden: false))
    XCTAssertNil(DockIcon.change(from: .accessory, hidden: true))
  }

  func test_itChangesWhileForgeIsRunning_bothWays() {
    XCTAssertEqual(DockIcon.change(from: .regular, hidden: true), .accessory)
    XCTAssertEqual(DockIcon.change(from: .accessory, hidden: false), .regular)
    // However it was started: as something with no face at all, it is given one.
    XCTAssertEqual(DockIcon.change(from: .prohibited, hidden: false), .regular)
    XCTAssertEqual(DockIcon.change(from: .prohibited, hidden: true), .accessory)
  }

  // MARK: - Done to the app itself

  /// Changed from the Settings, whose window is open: macOS puts another app
  /// in front as the icon goes, so Forge is brought back. With no window
  /// there is nothing to bring back, and whoever is typing elsewhere is left to.
  func test_theChangeIsMade_andAnOpenWindowIsKeptInFront() {
    let app = NSApplication.shared
    var broughtForward = 0
    let show: (Bool) -> Void = { DockIcon.show(hidden: $0, in: app) { _ in broughtForward += 1 } }
    // The tests are left as they were found, or as near as macOS lets them be.
    let found = app.activationPolicy()
    defer { _ = app.setActivationPolicy(found == .regular ? .regular : .accessory) }

    // Seen by AppKit and by nobody else.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.orderFrontRegardless()
    show(found != .accessory)
    XCTAssertEqual(app.activationPolicy(), found == .accessory ? .regular : .accessory)
    XCTAssertEqual(broughtForward, 1)

    show(found != .accessory)
    XCTAssertEqual(broughtForward, 1, "already so: nothing is asked, and nothing moves")

    window.close()
    show(found == .accessory)
    XCTAssertEqual(app.activationPolicy(), found == .accessory ? .accessory : .regular)
    XCTAssertEqual(broughtForward, 1, "no window, nothing to bring forward")
  }

  /// Run from the command line there is no app to change.
  func test_withoutAnApp_nothingIsDone() {
    DockIcon.show(hidden: true, in: nil) { _ in XCTFail("there is nothing to bring forward") }
  }

  // MARK: - Opened again

  /// With no icon in the Dock, and the hammer behind the notch of a full menu
  /// bar, opening Forge again is the one way left to its window.
  func test_openedAgainWithNoWindow_theWindowComes() {
    let delegate = AppDelegate()
    var opened = 0
    delegate.reopened = { opened += 1 }

    XCTAssertTrue(delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: false))
    XCTAssertEqual(opened, 1)
  }

  /// Opened again, macOS makes Forge an app with a Dock icon whatever it was:
  /// seen in the running app, where the icon came back with the setting still
  /// on. So what was chosen is said again, window or no window.
  func test_openedAgain_theDockIsAskedAgain_windowOrNot() {
    let delegate = AppDelegate()
    var asked = 0
    delegate.dockAgain = { asked += 1 }

    _ = delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: false)
    _ = delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: true)

    XCTAssertEqual(asked, 2)
  }

  func test_openedAgainWithAWindowUp_thatOneIsEnough() {
    let delegate = AppDelegate()
    delegate.reopened = { XCTFail("a window is there already") }

    XCTAssertTrue(delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: true))
  }
}
