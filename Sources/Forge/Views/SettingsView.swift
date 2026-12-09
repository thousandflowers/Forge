import SwiftUI
import AppKit

/// Settings, in the window every Mac app has them in: five tabs, each a few
/// tiles, one thing to a tile.
struct SettingsView: View {
  @EnvironmentObject private var model: AppModel

  private static let width: CGFloat = 640

  var body: some View {
    TabView {
      page { GeneralTab() }.tabItem { Label("General", systemImage: "gearshape") }
      page { ConversionsTab() }.tabItem { Label("Conversions", systemImage: "arrow.triangle.2.circlepath") }
      page { NamesTab() }.tabItem { Label("Names", systemImage: "textformat") }
      page { DraggingTab() }.tabItem { Label("Dragging", systemImage: "hand.draw") }
      page { AutomaticTab() }.tabItem { Label("Automatic", systemImage: "bolt") }
    }
    .preferredColorScheme(model.settings.appearance.colorScheme)
    .onChange(of: model.settings) { _ in model.saveSettings() }
  }

  /// Each tab only as tall as what it holds: at one height for all of them,
  /// the short ones were half empty.
  private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 12, content: content)
      .padding(16)
      .frame(width: Self.width, alignment: .topLeading)
      .fixedSize(horizontal: false, vertical: true)
      .background(GeometryReader { WindowFits(height: $0.size.height) })
  }
}

extension Bundle {
  /// The version, read from the bundle rather than typed into a view where it
  /// goes stale.
  ///
  /// Installed as `forge`, the tool is reached through a symlink, and
  /// `Bundle.main` then describes the folder the link sits in rather than the
  /// app. Following the executable back to its own bundle is what makes
  /// `forge --version` report the same number the app does.
  var shortVersion: String {
    if let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
      return version
    }
    return Self.versionFromExecutablePath() ?? "development build"
  }

  /// Where the program really is, not what was typed to start it: typed as
  /// `forge` and found on the PATH, the first argument is the word "forge",
  /// which is a path to nothing, and the version came out as "development
  /// build" for everybody who installed the command the way the README says.
  static func versionFromExecutablePath() -> String? {
    let executable = Bundle.main.executableURL ?? CommandLine.arguments.first.map { URL(fileURLWithPath: $0) }
    return executable.flatMap(version(ofBundleHolding:))
  }

  /// The version of the app an executable is in, through any links to it.
  static func version(ofBundleHolding executable: URL) -> String? {
    let resolved = executable.resolvingSymlinksInPath()
    // .../Forge.app/Contents/MacOS/Forge -> .../Forge.app/Contents/Info.plist
    let contents = resolved.deletingLastPathComponent().deletingLastPathComponent()
    let plist = contents.appendingPathComponent("Info.plist")

    guard let data = try? Data(contentsOf: plist),
          let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
      return nil
    }
    return info["CFBundleShortVersionString"] as? String
  }
}

/// SwiftUI sized the Settings window to the tab shown before the one picked,
/// so a tab came up cut or with a gap under it. Once the tab is laid out the
/// window is made its height, keeping its top where it was.
private struct WindowFits: NSViewRepresentable {
  let height: CGFloat

  func makeNSView(context: Context) -> Fitter { Fitter() }

  func updateNSView(_ view: Fitter, context: Context) {
    view.height = height
    view.fit()
  }

  final class Fitter: NSView {
    var height: CGFloat = 0

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      fit()
    }

    func fit() {
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window, self.height > 0 else { return }
        let now = window.contentLayoutRect.height
        guard abs(now - self.height) > 0.5 else { return }
        var frame = window.frame
        frame.origin.y += now - self.height
        frame.size.height += self.height - now
        window.setFrame(frame, display: true, animate: !Motion.isStill)
      }
    }
  }
}
