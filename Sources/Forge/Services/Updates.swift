import Combine
import Foundation
import Sparkle

/// A newer Forge, brought to the one that is installed. Sparkle does the
/// work and shows its own windows: it reads the feed named in Info.plist,
/// and takes nothing that is not signed with the key named beside it.
@MainActor
final class Updates: ObservableObject {
  /// Where Info.plist says the feed is. `Scripts/build_app.sh` writes it.
  nonisolated static let feedKey = "SUFeedURL"

  /// Nil on the command line, under the tests, and for a binary that is not
  /// in the app: there is nothing there for an update to replace.
  static let shared: Updates? = isOffered() ? Updates() : nil

  /// Only the app, and only one that was built with a feed to ask.
  nonisolated static func isOffered(
    isCommandLine: Bool = LaunchMode.isCommandLine(),
    info: [String: Any] = Bundle.main.infoDictionary ?? [:]
  ) -> Bool {
    !isCommandLine && info[feedKey] is String
  }

  private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  /// False while a check is already going.
  @Published private(set) var canCheck = false

  private init() {
    controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
  }

  /// Sparkle keeps the answer, not Forge: its own first question sets it too.
  var checksAutomatically: Bool {
    get { controller.updater.automaticallyChecksForUpdates }
    set {
      objectWillChange.send()
      controller.updater.automaticallyChecksForUpdates = newValue
    }
  }

  func check() { controller.checkForUpdates(nil) }
}
