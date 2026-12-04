import AppKit

/// Forge in the Dock, or in the menu bar and nowhere else.
///
/// Hidden, it is what macOS calls an accessory: no icon in the Dock, no place
/// in ⌘Tab, no menus at the top of the screen. Its windows open as they did,
/// from the menu bar's icon, which is there either way.
@MainActor
enum DockIcon {
  /// How long macOS takes over an icon: Forge asked to come forward sooner
  /// than this, a turn of the run loop later, stayed behind.
  static let settles: TimeInterval = 0.3

  static func policy(hidden: Bool) -> NSApplication.ActivationPolicy { hidden ? .accessory : .regular }

  /// What Forge is to become, or nil where it is that already: asked of
  /// macOS again, the window in front loses its place for nothing.
  static func change(from current: NSApplication.ActivationPolicy, hidden: Bool) -> NSApplication.ActivationPolicy? {
    let wanted = policy(hidden: hidden)
    return wanted == current ? nil : wanted
  }

  /// At launch, and whenever the setting is changed: no need to quit.
  /// - Parameter bringForward: how Forge is put back in front. Said, so that
  ///   trying this does not take the keyboard from whoever is typing.
  static func show(hidden: Bool, in app: NSApplication? = NSApp,
                   bringForward: (NSApplication) -> Void = { $0.activate(ignoringOtherApps: true) }) {
    guard let app, let policy = change(from: app.activationPolicy(), hidden: hidden) else { return }
    let hadWindow = app.windows.contains { $0.isVisible && $0.canBecomeKey }
    app.setActivationPolicy(policy)
    // Changed under a window that is open - the Settings, where the switch
    // is - macOS puts another app in front, and the window is behind it.
    if hadWindow { bringForward(app) }
  }
}
