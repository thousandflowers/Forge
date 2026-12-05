import AppKit
import UniformTypeIdentifiers

/// The list of words, shown for a file whose name asked for it.
@MainActor
final class HelpCenter: ObservableObject {
  struct Asked: Equatable {
    /// The file that asked, under the name it has again.
    let file: URL?
    /// What kind it is: the words shown are the ones for that.
    let kind: ConvertKind?
  }

  @Published private(set) var current: Asked?
  private let shows: Bool
  private var panel: HelpPanel?
  /// The presets there are now: their words are in the list too.
  var presets: () -> [RulePreset] = { [] }
  /// What a click on a word does, to the file that asked.
  var choose: (WordEntry, URL?) -> WordList.Outcome = { entry, _ in WordList.copy(entry) }

  /// - Parameter shows: off in tests, where there is no screen to show it on.
  init(shows: Bool = true) { self.shows = shows }

  func show(for file: URL?) {
    let type = file.flatMap { UTType(filenameExtension: $0.pathExtension) }
    let asked = Asked(file: file, kind: type.flatMap(ConvertKind.init(fileType:)))
    panel?.close()
    current = asked
    guard shows else { return }
    let panel = HelpPanel(
      for: asked, presets: presets(),
      act: { [weak self] entry in
        let outcome = self?.choose(entry, file) ?? .copied
        // Done, there is nothing more to read here: the card says the rest.
        if outcome == .done { self?.dismiss() }
        return outcome
      },
      close: { [weak self] in self?.dismiss() }
    )
    self.panel = panel
    panel.appear()
  }

  func dismiss() {
    panel?.close()
    panel = nil
    current = nil
  }
}

/// What is selected in the Finder, asked of the Finder itself. The first time
/// macOS asks whether Forge may.
enum FinderSelection: Equatable {
  case files([URL])
  /// Forge may not ask: switched off under Automation in System Settings.
  case refused

  /// Not left waiting on a Finder that is busy: the menu is held meanwhile.
  private static let script = """
  with timeout of 5 seconds
    tell application "Finder" to set chosen to selection as alias list
  end timeout
  set paths to {}
  repeat with one in chosen
    set end of paths to POSIX path of one
  end repeat
  return paths
  """

  /// What macOS answers for an Apple event the user has not allowed.
  private static let notAllowed = -1743

  // ponytail: on the main thread, where NSAppleScript has to be, so the menu
  // waits while macOS asks the first time. A helper process if that is felt.
  @MainActor
  static func now() -> FinderSelection {
    guard !isRefusal(mayAsk()) else { return .refused }
    var failure: NSDictionary?
    let said = NSAppleScript(source: script)?.executeAndReturnError(&failure)
    return read(said, failure: failure)
  }

  /// Whether Forge may ask the Finder, asked of macOS before the Finder is.
  /// The first time macOS puts the question to whoever is there, and this
  /// waits for as long as the answer takes: the five seconds above are for a
  /// Finder that is busy, not for somebody reading what they are asked.
  /// Already refused, found without putting the question to anybody: so the
  /// list can say a click copies before the first click finds out (#88).
  static func isRefusedAlready() -> Bool { isRefusal(mayAsk(askingIfNeeded: false)) }

  private static func mayAsk(askingIfNeeded: Bool = true) -> OSStatus {
    var finder = AEAddressDesc()
    let made = Data("com.apple.finder".utf8).withUnsafeBytes { AECreateDesc(typeApplicationBundleID, $0.baseAddress, $0.count, &finder) }
    guard made == noErr else { return OSStatus(made) }
    defer { AEDisposeDesc(&finder) }
    return AEDeterminePermissionToAutomateTarget(&finder, typeWildCard, typeWildCard, askingIfNeeded)
  }

  /// A Finder that is not running was not refused: it has nothing selected.
  static func isRefusal(_ status: OSStatus) -> Bool { Int(status) == notAllowed }

  /// Anything but a refusal is nothing selected: a Finder that took too long
  /// or is not running has no file to do a word to.
  static func read(_ said: NSAppleEventDescriptor?, failure: NSDictionary?) -> FinderSelection {
    if let failure { return (failure[NSAppleScript.errorNumber] as? Int) == notAllowed ? .refused : .files([]) }
    guard let said, said.numberOfItems > 0 else { return .files([]) }
    return .files((1...said.numberOfItems).compactMap { said.atIndex($0)?.stringValue }.map { URL(fileURLWithPath: $0) })
  }
}
