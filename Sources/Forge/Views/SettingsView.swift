import SwiftUI
import AppKit

/// Settings, in the window every Mac app has them in.
struct SettingsView: View {
  @EnvironmentObject private var model: AppModel
  @State private var opensAtLogin = LoginItem.isOn

  /// Wide enough for the longest label beside its control.
  private static let width: CGFloat = 600

  var body: some View {
    TabView {
      page { general }.tabItem { Label("General", systemImage: "gearshape") }
      page { conversions }.tabItem { Label("Conversions", systemImage: "arrow.triangle.2.circlepath") }
      page { dragging }.tabItem { Label("Dragging", systemImage: "hand.draw") }
      page { automatic }.tabItem { Label("Automatic", systemImage: "bolt") }
    }
    .preferredColorScheme(model.settings.appearance.colorScheme)
    .onChange(of: model.settings) { _ in model.saveSettings() }
  }

  /// Each tab only as tall as what it holds: at one height for all of them,
  /// General and Dragging were half empty.
  private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    Form(content: content)
      .formStyle(.grouped)
      .scrollDisabled(true)
      .frame(width: Self.width)
      .fixedSize(horizontal: false, vertical: true)
      .background(GeometryReader { WindowFits(height: $0.size.height) })
  }

  /// Under a group rather than in it: in it, it looked like a row of its own.
  private func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary)
      // Left to the form, its second line began at the other side.
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 8)
  }

  /// Something to fix, said where it is, in the warning colour.
  private func warning(_ text: String) -> some View {
    Label(text, systemImage: "exclamationmark.triangle.fill")
      .font(.callout).foregroundStyle(Color.heavier)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func stepper(_ title: String, _ value: Binding<Int>, in range: ClosedRange<Int>) -> some View {
    LabeledContent(title) { NumberField(title: title, value: value, range: range) }
  }

  private var general: some View {
    Group {
      Section("Appearance") {
        Picker("Window", selection: $model.settings.appearance) {
          ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
        }
      }
      workSign
      resultStyle
      Section {
        Toggle("Hide the Dock icon", isOn: $model.settings.hidesDockIcon)
      } header: {
        Text("Dock")
      } footer: {
        note("Forge stays in the menu bar: its window, History and these Settings open from the hammer there. Without the icon there is nothing in the Dock to drop files on, and Forge is not in ⌘Tab.")
      }
      Section("When the Mac starts") {
        Toggle("Open Forge at login", isOn: Binding(get: { opensAtLogin }, set: { on in
          do { try LoginItem.set(on) } catch { model.report(error, doing: "changing what opens at login") }
          opensAtLogin = LoginItem.isOn
        }))
        if LoginItem.isWaiting {
          Text("Allow Forge in System Settings › General › Login Items.").font(.caption).foregroundStyle(.secondary)
        }
      }
      Section("About") {
        LabeledContent("Version", value: Bundle.main.shortVersion)
      }
    }
  }

  /// Where progress shows, and under it what that choice does.
  private var workSign: some View {
    let hasNotch = NotchZone.cutout() != nil
    let shown = model.settings.workSign.shown(hasNotch: hasNotch)
    return Section {
      Picker("Show it in", selection: Binding(get: { shown }, set: { model.settings.workSign = $0 })) {
        ForEach(AppSettings.WorkSign.choices(hasNotch: hasNotch), id: \.self) { Text($0.title).tag($0) }
      }
      Button("Try it") { model.signs.rehearse() }
        .disabled(model.settings.workSign == .nowhere)
    } header: {
      Text("While converting")
    } footer: {
      note(shown.caption)
    }
  }

  /// What came of a conversion, and where it is said.
  private var resultStyle: some View {
    Section {
      Picker("Show the result", selection: $model.settings.resultStyle) {
        ForEach(AppSettings.ResultStyle.allCases, id: \.self) { Text($0.title).tag($0) }
      }
    } header: {
      Text("When it is done")
    } footer: {
      note(model.settings.resultStyle.caption)
    }
  }

  private var conversions: some View {
    let mark = model.settings.mark
    return Group {
      Section {
        Picker("Resizing means", selection: $model.settings.defaultFitMode) {
          ForEach(ResizeFitMode.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        stepper("Quality when a preset says none", $model.settings.defaultQuality, in: 1...100)
        Picker(selection: $model.settings.privacy) {
          ForEach(PrivacyPolicy.allCases, id: \.self) { Text($0.title).tag($0) }
        } label: {
          Text("Author and location details")
          Text(model.settings.privacy.summary + " A preset, a batch, or a file named \(mark)privacy can ask for more.")
        }
        Picker("Spoken in recordings", selection: $model.settings.spokenLanguage) {
          Text("The Mac’s language").tag("")
          ForEach(Transcription.languages, id: \.tag) { Text($0.name).tag($0.tag) }
        }
        TemplateField(title: "Name new files", template: $model.settings.nameTemplate)
      } header: {
        Text("Defaults for new conversions")
      } footer: {
        note("Presets can change any of these. A preset that asks for a size can put it in the name: {name}\(mark){maxsize} writes holiday\(mark)10MB.jpg.")
      }
      Section("Speed") {
        stepper("Conversions at once", $model.settings.maxConcurrentNative, in: 1...8)
      }
      Section("Safety") {
        Toggle("Back up what is replaced", isOn: $model.settings.createBackupBeforeOverwrite)
        Button("Show backups") {
          let backups = PersistenceManager.shared.backupsDirectory
          try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
          NSWorkspace.shared.activateFileViewerSelecting([backups])
        }
      }
      Section("When a batch finishes") {
        Toggle("Notify me", isOn: $model.settings.notifyWhenFinished)
        Picker("And then", selection: $model.settings.whenFinished) {
          ForEach(AppSettings.WhenFinished.allCases, id: \.self) { Text($0.title).tag($0) }
        }
      }
    }
  }

  private var dragging: some View {
    Group {
      Section {
        // A Mac without one has nothing to turn on. A drop target, so that
        // "drop zone" is only ever the panel that floats.
        if NotchZone.cutout() != nil || model.settings.notchZone {
          Toggle("Use the notch as a drop target", isOn: $model.settings.notchZone)
        }
        Toggle("Show a menu over the file", isOn: $model.settings.dragMenu)
        LabeledContent("Keys to hold") { holdKeys }
          .disabled(!model.settings.dragMenu)
        IgnoredApps(identifiers: $model.settings.dragMenuIgnored).disabled(!model.settings.dragMenu)
        MenuPresets(chosen: $model.settings.menuPresets, presets: model.usablePresets).disabled(!model.settings.dragMenu)
      } header: {
        Text("While dragging")
      } footer: {
        note("Drag a file from anywhere, hold \(model.settings.dragMenuKeys.symbols), and drop it on what it should become. The result goes beside the original, which stays.")
      }
    }
  }

  /// The keys, each on or off. The last one on cannot be turned off: with no
  /// key there would be a menu on every drag, or on none.
  private var holdKeys: some View {
    HStack(spacing: 6) {
      if model.settings.dragMenuKeys != .usual {
        Button("Reset") { model.settings.dragMenuKeys = .usual }.controlSize(.small)
      }
      ForEach(HoldKeys.all) { key in
        let isLast = model.settings.dragMenuKeys == key.keys
        Toggle(key.symbol, isOn: Binding(
          get: { model.settings.dragMenuKeys.contains(key.keys) },
          set: { _ in model.settings.dragMenuKeys = model.settings.dragMenuKeys.toggling(key.keys) }
        ))
        .toggleStyle(.button)
        .disabled(isLast)
        .help(isLast ? "At least one key" : key.name)
        .accessibilityLabel(Text(key.name))
      }
    }
  }

  private var automatic: some View {
    Group {
      Section {
        Toggle("Compress copied pictures", isOn: $model.settings.lighterClipboard)
        Toggle("Compress screen recordings", isOn: $model.settings.lighterRecordings)
        Toggle("Turn HEIC, WebP and AVIF downloads into JPEGs", isOn: $model.settings.friendlyDownloads)
      } header: {
        Text("Without being asked")
      } footer: {
        note(model.settings.createBackupBeforeOverwrite
          ? "A card in the corner says what was done and undoes it. Originals are kept in Backups; a result that would not be smaller is not used."
          : "A card in the corner says what was done and undoes it. Backups are off, so nothing is replaced: the smaller copy is put beside it.")
      }
      wordMark
      Section {
        Toggle("Convert files I rename to another extension", isOn: $model.settings.convertsRenames)
      } header: {
        Text("Renamed files")
      } footer: {
        note("On the Desktop, and in Downloads, Documents and Pictures, when you rename in the Finder: photo.pdf becomes a real photo.jpg. "
          + (model.settings.createBackupBeforeOverwrite ? "The original is kept in Backups." : "The original stays beside it."))
      }
    }
  }

  /// The sign a word in a name begins with, and what it does, or what is wrong with it.
  private var wordMark: some View {
    let mark = model.settings.mark
    let isValid = WordMark.from(model.settings.wordMark) != nil
    // Empty is where a new sign is typed: nothing is wrong yet.
    let isWrong = !isValid && !model.settings.wordMark.isEmpty
    return Section {
      LabeledContent("Words in a file\u{2019}s name begin with") {
        // One sign: what is typed takes the place of what was there.
        TextField("", text: Binding(get: { model.settings.wordMark }, set: { model.settings.wordMark = String($0.suffix(1)) }))
          .labelsHidden().textFieldStyle(.roundedBorder)
          .multilineTextAlignment(.center).frame(width: 44)
          .accessibilityLabel(Text("Sign that begins a word"))
      }
      if isWrong {
        warning("Use one sign that names can hold: not a letter, a number, a space, a dot, a slash, a colon or a brace.")
      }
    } header: {
      Text("Words in names")
    } footer: {
      note(isValid
        ? "photo\(mark)800px.jpg is made 800 pixels wide, photo\(mark)privacy.jpg loses its author details. Only this sign begins a word."
        : "Until there is one, \(WordMark.usual) is used: photo\(WordMark.usual)800px.jpg.")
    }
  }
}

/// A whole number to type or to step, kept inside its range. What is typed
/// counts once Return is pressed or the field is left; the arrows count at once.
private struct NumberField: View {
  let title: String
  @Binding var value: Int
  let range: ClosedRange<Int>
  /// What is in the field, read as a number when it is left. A string, so
  /// leaving the field reads what was typed, and digits stay plain 0–9.
  @State private var draft = ""
  @FocusState private var isTyping: Bool

  private static let width: CGFloat = 48

  var body: some View {
    HStack(spacing: 2) {
      TextField(title, text: $draft)
        .labelsHidden().textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing).monospacedDigit()
        .frame(width: Self.width)
        .focused($isTyping)
        .onSubmit(commit)
      Stepper(title, value: $value, in: range).labelsHidden()
    }
    .onAppear { draft = String(value) }
    .onChange(of: value) { draft = String($0) }
    .onChange(of: isTyping) { if !$0 { commit() } }
  }

  private func commit() {
    // Not a number: what was there stays.
    let typed = Int(draft.trimmingCharacters(in: .whitespaces)) ?? value
    let kept = min(max(typed, range.lowerBound), range.upperBound)
    draft = String(kept)
    if kept != value { value = kept }
  }
}

/// Which presets the menu offers: what is used, or what is chosen.
private struct MenuPresets: View {
  @Binding var chosen: [UUID]
  let presets: [RulePreset]

  var body: some View {
    LabeledContent {
      Menu(chosen.isEmpty ? "What I use most" : Self.count(chosen.filter { id in presets.contains { $0.id == id } }.count)) {
        Button("What I use most") { chosen = [] }
        Divider()
        ForEach(presets) { preset in
          Toggle(preset.name, isOn: Binding(
            get: { chosen.contains(preset.id) },
            set: { chosen = $0 ? chosen + [preset.id] : chosen.filter { $0 != preset.id } }
          ))
        }
      }
      .fixedSize()
    } label: {
      Text("Presets in the menu")
      Text(chosen.isEmpty
        ? "The ones you use on files like the one in your hand come first. Forge learns it from History, on this Mac."
        : "In the order you chose them, and only where they suit the file. Up to \(Suggestions.most) are shown.")
    }
  }
}

extension MenuPresets {
  /// Only the chosen ones that are still on offer are counted.
  fileprivate static func count(_ n: Int) -> String { n == 1 ? "1 chosen preset" : "\(n) chosen presets" }
}

/// Apps the menu keeps out of.
private struct IgnoredApps: View {
  @Binding var identifiers: [String]

  var body: some View {
    LabeledContent("Not in these apps") {
      VStack(alignment: .trailing, spacing: 6) {
        if identifiers.isEmpty {
          Text("None").foregroundStyle(.secondary)
        }
        ForEach(identifiers, id: \.self) { identifier in
          HStack(spacing: 2) {
            Text(Self.name(of: identifier))
            IconButton("minus.circle.fill", help: "Remove \(Self.name(of: identifier))") {
              identifiers = identifiers.filter { $0 != identifier }
            }
          }
        }
        Button("Add an app…", action: add).controlSize(.small)
      }
    }
  }

  static func name(of identifier: String) -> String {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)?.deletingPathExtension().lastPathComponent ?? identifier
  }

  private func add() {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.prompt = "Add"
    guard panel.runModal() == .OK else { return }
    let added = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !identifiers.contains($0) }
    identifiers = identifiers + added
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
