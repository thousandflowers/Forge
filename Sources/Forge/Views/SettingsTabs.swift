import AppKit
import SwiftUI

/// The app, and what is seen while it works.
struct GeneralTab: View {
  @EnvironmentObject private var model: AppModel
  @State private var opensAtLogin = LoginItem.isOn

  var body: some View {
    let hasNotch = NotchZone.cutout() != nil
    let shown = model.settings.workSign.shown(hasNotch: hasNotch)
    Tile(symbol: "eye", title: "What you see", line: "While Forge works, and after.") {
      HStack(alignment: .center, spacing: 16) {
        FeedbackPreview(workSign: shown, result: model.settings.resultStyle, hasNotch: hasNotch)
        VStack(alignment: .leading, spacing: 10) {
          Labeled(title: "Progress") {
            HStack(spacing: 10) {
              FittedPicker(title: "Progress", selection: Binding(get: { shown }, set: { model.settings.workSign = $0 }),
                           options: AppSettings.WorkSign.choices(hasNotch: hasNotch).map { ($0, $0.title) })
                .fixedSize().help(shown.caption)
              Button("Try it") { model.signs.rehearse() }
                .buttonStyle(.link)
                .disabled(model.settings.workSign == .nowhere)
            }
          }
          Labeled(title: "Result") {
            FittedPicker(title: "Result", selection: $model.settings.resultStyle, options: AppSettings.ResultStyle.allCases.map { ($0, $0.title) })
              .fixedSize().help(model.settings.resultStyle.caption)
          }
          if model.settings.resultStyle == .nearFile {
            // Its words above it, as Progress and Result have theirs: beside
            // it they went onto two lines and squeezed the choice.
            Labeled(title: "When the Finder is not in front") {
              Picker("When the Finder is not in front", selection: $model.settings.nearFileFallback) {
                ForEach(AppSettings.NearFileFallback.allCases, id: \.self) { Text($0.title).tag($0) }
              }
              .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
          }
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    TilePair(
      Tile(symbol: "power", title: "Open at login", line: LoginItem.isWaiting ? "Allow Forge in System Settings › General › Login Items." : nil,
           isOn: Binding(get: { opensAtLogin }, set: { on in
             do { try LoginItem.set(on) } catch { model.report(error, doing: "changing what opens at login") }
             opensAtLogin = LoginItem.isOn
           })),
      Tile(symbol: "dock.rectangle", title: "Show in the Dock", line: "Off: Forge stays in the menu bar.", isOn: $model.settings.showsInDock)
    )
    TilePair(
      Tile(symbol: "circle.lefthalf.filled", title: "Appearance") {
        VStack(alignment: .leading, spacing: 10) {
          AppearanceSwatches(appearance: $model.settings.appearance)
          HStack {
            Text("Pictures in History")
            Spacer()
            FittedPicker(title: "Pictures in History", selection: $model.settings.historyPictures, options: HistoryPictures.allCases.map { ($0, $0.title) })
              .fixedSize()
          }
        }
      },
      Tile(symbol: "bell", title: "When a batch finishes") {
        VStack(spacing: 8) {
          HStack {
            Text("Notify me")
            Spacer()
            Toggle("Notify me", isOn: $model.settings.notifyWhenFinished).toggleStyle(.switch).labelsHidden().controlSize(.small)
          }
          HStack {
            Text("Then")
            Spacer()
            FittedPicker(title: "Then", selection: $model.settings.whenFinished, options: AppSettings.WhenFinished.allCases.map { ($0, $0.title) })
              .fixedSize()
          }
        }
      }
    )
    if let updates = Updates.shared { UpdatesTile(updates: updates) }
    Text("Forge \(Bundle.main.shortVersion)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
  }
}

/// Whether Forge looks for a newer Forge by itself, and a way to look now.
private struct UpdatesTile: View {
  @ObservedObject var updates: Updates

  var body: some View {
    Tile(symbol: "arrow.down.circle", title: "Check for updates automatically", line: "Once a day, in Forge’s releases on GitHub.", isOn: $updates.checksAutomatically) {
      CheckForUpdates(updates: updates, title: "Check now").buttonStyle(.link)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// How files come out.
struct ConversionsTab: View {
  @EnvironmentObject private var model: AppModel
  private static let macLanguage = "The Mac’s language"

  var body: some View {
    Tile(symbol: "arrow.up.left.and.arrow.down.right", title: "Resizing to a size", line: "When a picture must fit a size. Presets can change it.") {
      HStack(spacing: 14) {
        ForEach(ResizeFitMode.allCases, id: \.self) { mode in
          let isOn = model.settings.defaultFitMode == mode
          Button { model.settings.defaultFitMode = mode } label: {
            VStack(spacing: 5) {
              FitDrawing(mode: mode)
                .background(RoundedRectangle(cornerRadius: 7).fill(isOn ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isOn ? Color.accentColor : Color.clear, lineWidth: 1.5))
              Text(mode.title).font(.caption).foregroundStyle(isOn ? .primary : .secondary)
            }
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(mode.title))
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    TilePair(
      Tile(symbol: "dial.medium", title: "Quality", line: "When a preset doesn’t say.") {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Slider(value: Binding(get: { Double(model.settings.defaultQuality) }, set: { model.settings.defaultQuality = Int($0.rounded()) }),
                   in: 1...100)
              .controlSize(.small)
              .accessibilityValue(Text("\(model.settings.defaultQuality)"))
            // The number it is at, beside it: the slider alone said nothing of 80.
            Text("\(model.settings.defaultQuality)")
              .font(.callout.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(minWidth: Metrics.hitTarget, alignment: .trailing)
              .accessibilityHidden(true)
          }
          HStack { SettingsCaption("Smaller file"); Spacer(); SettingsCaption("Better picture") }
        }
      },
      Tile(symbol: "person.crop.square", title: "Author and location") {
        Picker("Author and location", selection: $model.settings.privacy) {
          ForEach(PrivacyPolicy.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.radioGroup).labelsHidden()
        .help(model.settings.privacy.summary)
      }
    )
    TilePair(
      Tile(symbol: "speedometer", title: "Conversions at once", line: "More is faster and warms the Mac.") {
        Picker("Conversions at once", selection: $model.settings.maxConcurrentNative) {
          ForEach(AppSettings.atOnceChoices(current: model.settings.maxConcurrentNative), id: \.self) { Text("\($0)").tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
      },
      Tile(symbol: "clock.arrow.circlepath", title: "Back up what is replaced", line: "The original goes to Backups first.",
           isOn: $model.settings.createBackupBeforeOverwrite) {
        Button("Show backups") {
          let backups = PersistenceManager.shared.backupsDirectory
          try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
          NSWorkspace.shared.activateFileViewerSelecting([backups])
        }
        .buttonStyle(.link)
      }
    )
    Tile(symbol: "waveform", title: "Language in recordings", line: "For what is said in videos and audio.") {
      FittedPicker(title: "Language in recordings", selection: $model.settings.spokenLanguage,
                   options: [("", Self.macLanguage)] + Transcription.languages.map { ($0.tag, $0.name) })
        .fixedSize()
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// Everything about names: the sign words begin with, how new files are
/// named, and an extension changed by hand.
struct NamesTab: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    Tile(symbol: "textformat", title: "Words in names", line: "The sign that starts a word Forge reads. Click it to type another.") {
      SignInName(stored: $model.settings.wordMark)
    }
    .fixedSize(horizontal: false, vertical: true)
    TilePair(
      Tile(symbol: "character.cursor.ibeam", title: "New files are named") {
        TemplateField(title: "New files are named", template: $model.settings.nameTemplate)
      },
      Tile(symbol: "arrow.left.arrow.right", title: "Convert when I change the extension", isOn: $model.settings.convertsRenames) {
        VStack(alignment: .leading, spacing: 6) {
          Text("photo.pdf → photo.jpg").font(.beforeAfter).foregroundStyle(.secondary)
          SettingsCaption(model.settings.createBackupBeforeOverwrite ? "The original is kept in Backups." : "The original stays beside it.")
          SettingsCaption("Works in")
          FlowLayout(spacing: 5) {
            ForEach(HandRenames.places, id: \.self) { place in
              Text(place.lastPathComponent).font(.caption).padding(.horizontal, 7).frame(height: 19)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
          }
        }
      }
    )
  }
}

/// The menu over a file being dragged.
struct DraggingTab: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    let isOn = model.settings.dragMenu
    let keys = model.settings.dragMenuKeys, trigger = model.settings.dragMenuTrigger
    Tile(symbol: "hand.draw", title: "Menu over the file",
         line: "Drag a file anywhere, \(trigger == .shift ? "hold the keys" : "shake it"), drop it on what it should become. The result goes next to the original.",
         isOn: $model.settings.dragMenu) {
      VStack(alignment: .leading, spacing: 10) {
        DragDrawing(keys: trigger == .shift ? keys.symbols : "↔").opacity(isOn ? 1 : 0.5)
        HStack(spacing: 8) {
          Text("Open the menu with")
          Picker("Open the menu with", selection: $model.settings.dragMenuTrigger) {
            ForEach(AppSettings.DragMenuTrigger.allCases, id: \.self) { Text($0.title(keys: keys)).tag($0) }
          }
          .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        .disabled(!isOn)
        SettingsCaption(trigger.caption(keys: keys))
      }
      .padding(.leading, 35)
    }
    .fixedSize(horizontal: false, vertical: true)
    TilePair(
      Tile(symbol: "keyboard", title: "Keys to hold", line: trigger == .shift ? "Click, then hold the keys you want." : "Not while shaking opens the menu.") {
        KeyRecorder(keys: $model.settings.dragMenuKeys)
      }
      .disabled(!isOn || trigger != .shift),
      Tile(symbol: "list.number", title: "Presets in the menu",
           line: model.settings.menuPresets.isEmpty ? "The ones you use on files like this come first." : "In the order you chose them.") {
        MenuPresets(chosen: $model.settings.menuPresets, presets: model.usablePresets)
      }
      .disabled(!isOn)
    )
    // A Mac without one has nothing to turn on.
    if NotchZone.cutout() != nil || model.settings.notchZone {
      TilePair(
        Tile(symbol: "rectangle.topthird.inset.filled", title: "Drop on the notch", line: "The notch takes files too.",
             isOn: $model.settings.notchZone) { NotchDrawing() },
        ignored
      )
    } else {
      ignored.fixedSize(horizontal: false, vertical: true)
    }
  }

  private var ignored: some View {
    Tile(symbol: "nosign", title: "Not in these apps", line: "There, dragging works as usual.") {
      AppList(identifiers: $model.settings.dragMenuIgnored)
    }
    .disabled(!model.settings.dragMenu)
  }
}

/// What Forge does by itself.
struct AutomaticTab: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    Text("Without being asked").font(.callout.weight(.semibold))
    // One under the other, each as wide as the window: three abreast, the
    // names and lines went onto three lines each.
    VStack(spacing: Metrics.gap) {
      automatic("doc.on.clipboard", "Copied pictures", "Pasted smaller.", $model.settings.lighterClipboard)
      automatic("record.circle", "Screen recordings", "Smaller as soon as they’re saved.", $model.settings.lighterRecordings)
      automatic("arrow.down.circle", "HEIC, WebP, AVIF downloads", "Become JPEG, so every app opens them.", $model.settings.friendlyDownloads)
    }
    .fixedSize(horizontal: false, vertical: true)
    SettingsCaption((model.settings.createBackupBeforeOverwrite
      ? "Originals are kept in Backups."
      : "Backups are off, so nothing is replaced: the smaller copy is put beside it.")
      + " You see what happened as set in General › What you see.")
  }

  /// The switch on the title's line, top right, as on every other tile.
  private func automatic(_ symbol: String, _ title: String, _ line: String, _ isOn: Binding<Bool>) -> some View {
    Tile(symbol: symbol, title: title, line: line, isOn: isOn)
  }
}

/// `photo_800px.jpg`, written large, with the sign itself the box to type
/// in: one sign, a second takes the place of the first, one the rule refuses
/// leaves the last that worked and says why, and emptied it is the one kept.
private struct SignInName: View {
  @Binding var stored: String
  @State private var refused: String?
  @State private var isTyping = false

  private static let size: CGFloat = 26

  var body: some View {
    let mark = String(WordMark.from(stored) ?? WordMark.usual)
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 1) {
        Text("photo")
        OneSignField(sign: mark, size: Self.size, typed: { type($0, over: mark) }, typing: { isTyping = $0; refused = nil })
          .frame(width: 30)
          .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(isTyping ? 0.12 : 0.07)))
          .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(isTyping ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: isTyping ? 1.5 : 1))
          .onHover { $0 ? NSCursor.iBeam.push() : NSCursor.pop() }
        Text("800px").foregroundColor(ResultInk.done).fontWeight(.bold)
        Text(".jpg").foregroundColor(.secondary)
      }
      .font(.system(size: Self.size, weight: .medium))
      SettingsCaption("is made 800 px wide")
      if let refused {
        // Said with the sign the result tags use, not by the orange alone.
        Label(refused, systemImage: "xmark").font(.caption).foregroundStyle(ResultInk.notDone)
      }
    }
  }

  /// What the box shows after a key: the sign taken, the one kept where it
  /// was refused, or nothing while it is emptied.
  private func type(_ text: String, over mark: String) -> String {
    let sign = WordMark.typed(text, over: mark)
    guard !sign.isEmpty else { refused = nil; return "" }
    refused = WordMark.whyNot(sign)
    guard refused == nil else { return mark }
    stored = sign
    return sign
  }
}

/// A box for one sign. SwiftUI's field keeps what was typed while it is being
/// typed in; this one shows what it is told after every key, with the sign
/// selected, so the next key takes its place. Left, it shows the sign kept.
private struct OneSignField: NSViewRepresentable {
  let sign: String
  let size: CGFloat
  let typed: (String) -> String
  let typing: (Bool) -> Void

  func makeNSView(context: Context) -> NSTextField {
    let field = NSTextField(string: sign)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.alignment = .center
    field.font = .systemFont(ofSize: size, weight: .medium)
    field.delegate = context.coordinator
    field.setAccessibilityLabel("Sign that starts a word")
    return field
  }

  func updateNSView(_ field: NSTextField, context: Context) {
    context.coordinator.parent = self
    if field.currentEditor() == nil, field.stringValue != sign { field.stringValue = sign }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: OneSignField
    init(_ parent: OneSignField) { self.parent = parent }

    func controlTextDidBeginEditing(_ note: Notification) { parent.typing(true) }

    func controlTextDidChange(_ note: Notification) {
      guard let field = note.object as? NSTextField else { return }
      field.stringValue = parent.typed(field.stringValue)
      field.currentEditor()?.selectAll(nil)
    }

    func controlTextDidEndEditing(_ note: Notification) {
      (note.object as? NSTextField)?.stringValue = parent.sign
      parent.typing(false)
    }
  }
}

/// Which presets the menu offers: what is used, or what is chosen.
private struct MenuPresets: View {
  @Binding var chosen: [UUID]
  let presets: [RulePreset]

  var body: some View {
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
  }

  /// Only the chosen ones that are still on offer are counted.
  static func count(_ n: Int) -> String { n == 1 ? "1 chosen preset" : "\(n) chosen presets" }
}
