import SwiftUI
import AppKit

struct ForgeApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @StateObject private var model = AppModel()
  /// Here rather than in the window, so a closed window keeps its files.
  @StateObject private var batch = BatchViewModel()
  /// What the text or editor in front can undo, for the Edit menu to say.
  @StateObject private var responder = ResponderUndo()
  /// Asked once: the lesson says it has been seen as soon as it opens.
  private let isFirst = Lesson.isNew
  /// Taken out of the Dock, Forge is wanted in the menu bar and quiet: it
  /// begins with no window, and the hammer opens one. Asked once, at launch.
  private let beginsInTheMenuBar = AppSettings.load().hidesDockIcon

  var body: some Scene {
    Window("Forge", id: MenuBarView.windowID) {
      ContentView(batch: batch)
        .environmentObject(model)
        // Small enough for a 13" display at its larger text setting; the
        // default size is where every column of the Convert list is whole.
        .frame(minWidth: 820, minHeight: 540)
        .onAppear { delegate.inbox.deliver = { model.open($0) } }
    }
    .defaultSize(width: 1100, height: 720)
    // Files opened from outside come through the delegate, to the window there
    // is. Left to itself SwiftUI opens the scene again for each: the window
    // faded out and came back.
    .handlesExternalEvents(matching: [])
    .waits(isFirst || beginsInTheMenuBar)
    .commands {
      SidebarCommands()
      ForgeCommands(model: model, batch: batch, results: model.results, responder: responder)
    }

    Settings {
      SettingsView().environmentObject(model)
    }

    // A conversion is usually a small errand, and going to the window for it
    // is more ceremony than the errand deserves.
    MenuBarExtra {
      MenuBarView(running: model.running)
        .environmentObject(model)
    } label: {
      // The symbol's own name was what VoiceOver read: "Build" ("Compilazione").
      MenuBarLabel(model: model, signs: model.signs, delegate: delegate)
    }
    // Pictures, and things to drag, which a menu cannot hold.
    .menuBarExtraStyle(.window)
  }
}

private extension Scene {
  /// The first time there is one small thing to look at, and the window comes
  /// after it; and with the Dock icon hidden it comes when it is asked for.
  /// Before macOS 15 a scene cannot be told to wait: the window is there.
  func waits(_ isWaiting: Bool) -> some Scene {
    if #available(macOS 15, *) {
      return defaultLaunchBehavior(isWaiting ? .suppressed : .automatic)
        // Nor the one that was open when Forge was last quit.
        .restorationBehavior(isWaiting ? .disabled : .automatic)
    } else {
      return self
    }
  }
}

/// The menu bar's icon, which is there from launch whether or not a window is:
/// so it is what says where files from outside go.
private struct MenuBarLabel: View {
  let model: AppModel
  @ObservedObject var signs: WorkSigns
  let delegate: AppDelegate
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Image(nsImage: HammerFrames.image(for: signs.hammer))
      .accessibilityLabel(Text("Forge"))
      .onAppear {
        model.showWindow = { openWindow(id: MenuBarView.windowID) }
        delegate.inbox.deliver = { model.open($0) }
        delegate.service.cut = { model.cut($0) }
        delegate.becameActive = { model.startAutomatic() }
        delegate.dockAgain = {
          guard model.settings.hidesDockIcon else { return }
          DockIcon.show(hidden: true)
          // Asked at once, macOS does not hear it while the icon is still
          // going, and the window came up behind whatever was in front.
          DispatchQueue.main.asyncAfter(deadline: .now() + DockIcon.settles) { NSApp.activate(ignoringOtherApps: true) }
        }
        delegate.reopened = { openWindow(id: MenuBarView.windowID) }
        if Lesson.isNew { Lesson.shared.open(model) }
        // Begun with no window, nobody else asks: the folders went unwatched
        // and the names unheard until the window was opened.
        Task { await model.bootstrap() }
      }
  }
}

/// Files handed to Forge from outside: dropped on the Dock icon, chosen from
/// Open With, or passed to `open -a Forge`. They are treated exactly like a
/// drop on the window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let inbox = OpenedFiles()
  let service = FinderService()

  func applicationWillTerminate(_ notification: Notification) { ClipboardLighter.leaveNothing() }

  func applicationWillFinishLaunching(_ notification: Notification) {
    // Before there is a window, so that an icon that is hidden is not seen
    // to go. macOS still shows it for the moment the launch takes.
    DockIcon.show(hidden: AppSettings.load().hidesDockIcon)
    // What pandoc writes is asked once, by running it. Asked here, in the
    // background, it is known before any window wants it.
    ExternalBridge.warmUp()
    PDFLock.ask = { await PasswordPrompt.ask($0) }
    service.convert = { [inbox] in inbox.receive($0) }
    NSApplication.shared.servicesProvider = service
    // Made at launch, or nothing looks for a newer Forge until the menu is used.
    _ = Updates.shared
  }

  /// Opened again while it runs, from the Finder, Spotlight or the Dock, with
  /// no window up. Nothing came of it. With the Dock icon hidden, and the
  /// hammer behind the notch of a full menu bar, it is the one way left in.
  var reopened: () -> Void = {}
  /// Opened again, macOS makes an app without a Dock icon one with it, and
  /// the icon was back with the setting still on. What was chosen is said
  /// again, before the window comes.
  var dockAgain: () -> Void = {}
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    dockAgain()
    if !hasVisibleWindows { reopened() }
    return true
  }

  var becameActive: () -> Void = {}
  func applicationDidBecomeActive(_ notification: Notification) { becameActive() }

  func application(_ application: NSApplication, open urls: [URL]) {
    inbox.receive(urls)
  }
}

/// Holds what arrives before the window does. At launch macOS hands the files
/// over before any view exists, so they wait here until one asks for them.
@MainActor
final class OpenedFiles {
  private var waiting: [URL] = []

  var deliver: (([URL]) -> Void)? {
    didSet { flush() }
  }

  func receive(_ urls: [URL]) {
    waiting += urls
    flush()
  }

  private func flush() {
    guard let deliver, !waiting.isEmpty else { return }
    let urls = waiting
    waiting = []
    deliver(urls)
  }
}

/// The menu bar's own commands: each one does what the window's button does.
struct ForgeCommands: Commands {
  @ObservedObject var model: AppModel
  @ObservedObject var batch: BatchViewModel
  /// Watched for what ⌘Z would put back.
  @ObservedObject var results: ResultCenter
  @ObservedObject var responder: ResponderUndo

  var body: some Commands {
    CommandGroup(after: .appInfo) {
      if let updates = Updates.shared { CheckForUpdates(updates: updates) }
    }
    CommandGroup(replacing: .newItem) {
      Button("New Preset…") { model.presetEditor = PresetEditorRequest(preset: nil) }
        .keyboardShortcut("n")
        .disabled(model.presetEditor != nil)
      Button("Add Files…") { addFiles() }
        .keyboardShortcut("o")
      // Named as the control under the list is, which it mirrors.
      Menu(StartChoices.label(for: batch.startsAt)) { StartChoices(batch: batch) }
      Divider()
      // Not ⌘T, which is Show Fonts, and not "Cut", which is Edit ▸ Cut.
      Button("Trim Video…") { trim() }
        .keyboardShortcut("t", modifiers: [.command, .option])
    }
    CommandGroup(replacing: .undoRedo) {
      Button(undoTitle) { undo() }
        .keyboardShortcut("z")
        .disabled(undoTarget == nil)
      Button(responder.state.redo ?? "Redo") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .disabled(!isRespondersTurn || responder.state.redo == nil)
    }
    // The default item put up "Help isn't available for Forge."
    CommandGroup(replacing: .help) {
      Button("Try Forge") { Lesson.shared.open(model) }
      Button("Forge Help") { NSWorkspace.shared.open(Self.helpURL) }
    }
    CommandGroup(after: .sidebar) {
      Divider()
      ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
        Button(section.title) { model.section = section }
          .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
          // The editor covers the window: a section changed behind it took the
          // files it was opened with away.
          .disabled(model.presetEditor != nil)
      }
    }
  }

  /// A field being typed in has the field editor in front of it, which is text.
  static func isWritingText(_ responder: NSResponder?) -> Bool { responder is NSText }

  /// What ⌘Z would do now.
  private enum UndoTarget {
    /// The text, or the preset editor: its own words ("Undo Typing").
    case responder(String)
    /// The last thing Forge did without being asked, named where it can be.
    case conversion(String?)
  }

  /// ⌘Z is the text's while text is being written, the editor's while it is
  /// open and has something to undo, and the last conversion's otherwise.
  private var isRespondersTurn: Bool { responder.state.isWriting || model.presetEditor != nil }

  private var undoTarget: UndoTarget? {
    if responder.state.isWriting { return responder.state.undo.map(UndoTarget.responder) }
    if model.presetEditor != nil, let title = responder.state.undo { return .responder(title) }
    // What ⌘Z in Forge takes next, the same one `undoLast` does.
    if let name = results.lastName { return .conversion("“\(name)”") }
    return nil
  }

  private var undoTitle: String {
    switch undoTarget {
    case .responder(let title): return title
    case .conversion(let name): return name.map { "Undo \($0)" } ?? "Undo"
    case nil: return "Undo"
    }
  }

  private func undo() {
    switch undoTarget {
    case .responder: NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
    case .conversion: model.undoLast()
    case nil: break
    }
  }

  static let helpURL = URL(string: "https://github.com/thousandflowers/Forge#readme")!

  private func trim() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image, .movie, .audio]
    panel.message = "Choose a video, a recording or a picture to trim."
    guard panel.runModal() == .OK, let url = panel.url, let file = try? ProcessableFile(url: url) else { return }
    model.cut(file)
  }

  /// Files picked here arrive the way files dropped on the Dock icon do.
  private func addFiles() {
    guard let urls = Self.chooseFiles() else { return }
    model.open(urls)
  }

  /// The one panel for adding files, here and on the Convert screen. A folder
  /// is converted whole, as its name and its folders' names say.
  static func chooseFiles() -> [URL]? {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.prompt = "Add"
    return panel.runModal() == .OK ? panel.urls : nil
  }
}

/// "Check for Updates…", in the menu and in Settings: grey while a check is
/// already going.
struct CheckForUpdates: View {
  @ObservedObject var updates: Updates
  var title = "Check for Updates…"

  var body: some View {
    Button(title) { updates.check() }.disabled(!updates.canCheck)
  }
}

/// What the text in front, or the preset editor, could undo and redo, kept up
/// to date: a menu item cannot ask at the moment it is shown, so it is told.
/// Published only when it changes.
@MainActor
final class ResponderUndo: ObservableObject {
  struct State: Equatable {
    var isWriting = false
    /// "Undo Typing", where there is something.
    var undo: String?
    var redo: String?
  }

  @Published private(set) var state = State()
  private var watches: [NSObjectProtocol] = []

  /// Looked at straight away: after each event a window handles, and whenever
  /// an undo manager gains or loses a step.
  private static let atOnce: [Notification.Name] = [
    NSWindow.didUpdateNotification,
    .NSUndoManagerDidCloseUndoGroup,
    .NSUndoManagerDidUndoChange,
    .NSUndoManagerDidRedoChange,
    NSText.didChangeNotification,
  ]
  /// Looked at once it has settled: while a field ends editing, or a window
  /// gives up being key, the one being left is still in front.
  private static let settled: [Notification.Name] = [
    NSText.didBeginEditingNotification,
    NSText.didEndEditingNotification,
    NSWindow.didBecomeKeyNotification,
    NSWindow.didResignKeyNotification,
  ]

  init() {
    let center = NotificationCenter.default
    watches = Self.atOnce.map { name in
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.look() }
      }
    } + Self.settled.map { name in
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in self?.look() }
      }
    }
  }

  deinit {
    watches.forEach(NotificationCenter.default.removeObserver)
  }

  func look() {
    let front = NSApp.keyWindow?.firstResponder
    let manager = front?.undoManager
    let now = State(
      isWriting: ForgeCommands.isWritingText(front),
      undo: manager?.canUndo == true ? manager?.undoMenuItemTitle : nil,
      redo: manager?.canRedo == true ? manager?.redoMenuItemTitle : nil
    )
    if now != state { state = now }
  }
}
