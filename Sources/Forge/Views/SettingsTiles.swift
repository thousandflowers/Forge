import AppKit
import SwiftUI

/// Whether a tile is being looked at. Its drawings move only then: at rest
/// they are still.
private struct TileIsLiveKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
  var tileIsLive: Bool {
    get { self[TileIsLiveKey.self] }
    set { self[TileIsLiveKey.self] = newValue }
  }
}

/// One thing in its own box: icon, title, a grey line, its switch where it
/// has one, and the control it needs.
struct Tile<Content: View>: View {
  let symbol: String
  let title: String
  var line: String? = nil
  var isOn: Binding<Bool>? = nil
  @ViewBuilder let content: Content
  @State private var isHovered = false

  static var radius: CGFloat { Radius.card }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 9) {
        Image(systemName: symbol)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 26, height: 26)
          .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.gray.opacity(0.6)))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
          if let line { SettingsCaption(line) }
        }
        Spacer(minLength: 4)
        if let isOn {
          Toggle(title, isOn: isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
      }
      content
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: Self.radius, style: .continuous).fill(Surface.fill))
    .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous).strokeBorder(Surface.edge))
    .onHover { isHovered = $0 }
    .environment(\.tileIsLive, isHovered)
  }
}

extension Tile where Content == EmptyView {
  init(symbol: String, title: String, line: String? = nil, isOn: Binding<Bool>? = nil) {
    self.init(symbol: symbol, title: title, line: line, isOn: isOn) { EmptyView() }
  }
}

/// Two tiles side by side, as wide and as tall as each other.
struct TilePair<Left: View, Right: View>: View {
  let left: Left
  let right: Right

  init(_ left: Left, _ right: Right) {
    self.left = left
    self.right = right
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) { left; right }
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// A small grey line.
struct SettingsCaption: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

/// A control with its name above it.
/// A pop-up as wide as the choice it shows, not as its longest one: a
/// Picker, like the pop-up button under it, is as wide as its widest item.
struct FittedPicker<Value: Hashable>: NSViewRepresentable {
  let title: String
  @Binding var selection: Value
  let options: [(value: Value, title: String)]

  func makeNSView(context: Context) -> FittedPopUp {
    let button = FittedPopUp(frame: .zero, pullsDown: false)
    button.target = context.coordinator
    button.action = #selector(Coordinator.chose(_:))
    button.setAccessibilityLabel(title)
    return button
  }

  func updateNSView(_ button: FittedPopUp, context: Context) {
    context.coordinator.parent = self
    let titles = options.map(\.title)
    if button.itemArray.map(\.title) != titles {
      // One by one: addItems(withTitles:) drops a title it has already.
      button.removeAllItems()
      titles.forEach { button.menu?.addItem(withTitle: $0, action: nil, keyEquivalent: "") }
    }
    button.selectItem(at: options.firstIndex { $0.value == selection } ?? -1)
    button.invalidateIntrinsicContentSize()
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject {
    var parent: FittedPicker
    init(_ parent: FittedPicker) { self.parent = parent }

    @objc func chose(_ button: NSPopUpButton) {
      guard parent.options.indices.contains(button.indexOfSelectedItem) else { return }
      parent.selection = parent.options[button.indexOfSelectedItem].value
    }
  }

  /// The cell's own width with the chosen title in place of the widest.
  final class FittedPopUp: NSPopUpButton {
    override var intrinsicContentSize: NSSize {
      var size = super.intrinsicContentSize
      guard let chosen = selectedItem?.title else { return size }
      let font = self.font ?? .systemFont(ofSize: NSFont.systemFontSize)
      let width = { (title: String) in ceil((title as NSString).size(withAttributes: [.font: font]).width) }
      size.width -= (itemTitles.map(width).max() ?? 0) - width(chosen)
      return size
    }
  }
}

struct Labeled<Control: View>: View {
  let title: String
  @ViewBuilder let control: Control

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      SettingsCaption(title)
      control
    }
  }
}

/// Moves while its tile is looked at, unless motion is reduced: a phase from
/// 0 to 1 every `period` seconds, and 0 at rest.
struct LivePhase<Content: View>: View {
  var period: Double = 1.6
  @ViewBuilder let content: (Double) -> Content
  @Environment(\.tileIsLive) private var isLive
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    TimelineView(.animation(paused: !isLive || isStill)) { time in
      let phase = isLive && !isStill ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period : 0
      content(phase)
    }
  }
}

// MARK: - Drawings

/// A bit of desktop to draw on.
private let desk = LinearGradient(
  colors: [Color(red: 0.45, green: 0.55, blue: 0.78), Color(red: 0.58, green: 0.46, blue: 0.72)],
  startPoint: .top, endPoint: .bottom
)

/// A picture, as drawings show one.
private let picture = LinearGradient(
  colors: [Color(red: 1, green: 0.6, blue: 0.3), Color(red: 0.6, green: 0.35, blue: 0.85)],
  startPoint: .bottomLeading, endPoint: .topTrailing
)

/// The top of a screen with the notch in it.
private struct NotchEdge: View {
  var symbol: String?

  var body: some View {
    ZStack(alignment: .top) {
      Rectangle().fill(Color(white: 0.85)).frame(height: 12)
      UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6).fill(.black).frame(width: 66, height: 14)
        .overlay { if let symbol { Image(systemName: symbol).font(.system(size: 7)).foregroundStyle(.white) } }
    }
  }
}

/// Where progress and the result show, drawn as they are set. Looked at, the
/// work goes by and the result comes.
struct FeedbackPreview: View {
  let workSign: AppSettings.WorkSign
  let result: AppSettings.ResultStyle
  let hasNotch: Bool

  var body: some View {
    LivePhase(period: 2.4) { phase in
      let isDone = phase == 0 || phase > 0.55
      ZStack(alignment: .top) {
        desk
        if workSign.showsNotch(hasNotch: hasNotch) {
          NotchEdge(symbol: isDone ? "checkmark" : "hammer.fill")
        } else {
          Rectangle().fill(Color(white: 0.85)).frame(height: 12)
            .overlay(alignment: .trailing) {
              if workSign.showsHammer(hasNotch: hasNotch) {
                Image(systemName: "hammer.fill").font(.system(size: 7)).foregroundStyle(.black.opacity(0.7))
                  .rotationEffect(.degrees(isDone ? 0 : -25)).padding(.trailing, 40)
              }
            }
        }
        if isDone, let chip = chip { chip }
      }
      .frame(width: 230, height: 92)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .accessibilityHidden(true)
  }

  /// The result, where it shows; nothing where all went well and only what
  /// was not done is shown.
  private var chip: AnyView? {
    let line = HStack(spacing: 5) {
      Image(systemName: result == .whenNotDone ? "xmark" : "checkmark").font(.system(size: 7, weight: .heavy))
      Text(WordMark.word(result == .whenNotDone ? "gray" : "800px")).font(.system(size: 8.5, weight: .semibold))
      Text(result == .whenNotDone ? "not for a JPEG" : "photo.jpg").font(.system(size: 8.5)).foregroundStyle(Color(white: 0.85))
    }
    .foregroundStyle(result == .whenNotDone ? ResultInk.notDone : ResultInk.done)
    .padding(.horizontal, 7).frame(height: 18)
    .background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.16)))
    switch result {
    case .notch: return AnyView(line.padding(.top, 15))
    case .nearFile:
      return AnyView(VStack(spacing: 3) {
        Image(systemName: "doc.fill").font(.system(size: 18)).foregroundStyle(.white)
        line
      }.padding(.top, 30))
    case .corner, .whenNotDone:
      return AnyView(line.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(8))
    }
  }
}

/// What resizing to a size does, drawn: the dashed box is the size asked for.
struct FitDrawing: View {
  let mode: ResizeFitMode

  var body: some View {
    ZStack {
      shape
      RoundedRectangle(cornerRadius: 2)
        .strokeBorder(Color.primary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        .frame(width: 40, height: 30)
    }
    .frame(width: 60, height: 44)
  }

  @ViewBuilder private var shape: some View {
    switch mode {
    case .proportional: RoundedRectangle(cornerRadius: 2).fill(picture).frame(width: 40, height: 22)
    case .cropCenter: RoundedRectangle(cornerRadius: 2).fill(picture).frame(width: 54, height: 30).frame(width: 40, height: 30).clipped()
    case .stretch:
      RoundedRectangle(cornerRadius: 2).fill(picture).frame(width: 40, height: 30)
        .overlay(Image(systemName: "arrow.up.and.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))
    case .pad:
      RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.9)).frame(width: 40, height: 30)
        .overlay(RoundedRectangle(cornerRadius: 2).fill(picture).frame(width: 40, height: 22))
    }
  }
}

/// A file dropped on the notch. Looked at, it rises into it.
struct NotchDrawing: View {
  var body: some View {
    LivePhase { phase in
      ZStack(alignment: .top) {
        desk
        NotchEdge()
        VStack(spacing: 2) {
          Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
          Image(systemName: "doc.fill").font(.system(size: 16))
        }
        .foregroundStyle(.white)
        .padding(.top, 20 - 8 * sin(phase * .pi))
      }
      .frame(width: 150, height: 64)
      .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
    .accessibilityHidden(true)
  }
}

/// A file, the keys, the menu. Looked at, each lights in turn.
struct DragDrawing: View {
  let keys: String

  var body: some View {
    LivePhase(period: 2.1) { phase in
      let lit = phase == 0 ? -1 : Int(phase * 3)
      HStack(spacing: 10) {
        Image(systemName: "doc.fill").font(.system(size: 20)).opacity(lit == 0 ? 1 : 0.7)
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
        Text(keys).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 7).frame(minWidth: 28, minHeight: 24)
          .background(RoundedRectangle(cornerRadius: 5).fill(lit == 1 ? Color.accentColor : Color.primary.opacity(0.15)))
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
        Image(systemName: "list.bullet.rectangle").font(.system(size: 20)).opacity(lit == 2 ? 1 : 0.7)
      }
    }
    .accessibilityHidden(true)
  }
}

/// Light, dark, or as the Mac is, as three swatches.
struct AppearanceSwatches: View {
  @Binding var appearance: Appearance

  var body: some View {
    HStack(spacing: 12) {
      ForEach(Appearance.allCases, id: \.self) { choice in
        Button { appearance = choice } label: {
          VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 6).fill(Self.fill(choice)).frame(width: 56, height: 38)
              .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
                choice == appearance ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: choice == appearance ? 2 : 1
              ))
            Text(choice.title).font(.caption).foregroundStyle(choice == appearance ? .primary : .secondary)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(choice.title))
        .accessibilityAddTraits(choice == appearance ? .isSelected : [])
      }
    }
  }

  private static func fill(_ choice: Appearance) -> LinearGradient {
    switch choice {
    case .light: return LinearGradient(colors: [Color(white: 0.96), Color(white: 0.88)], startPoint: .top, endPoint: .bottom)
    case .dark: return LinearGradient(colors: [Color(white: 0.24), Color(white: 0.14)], startPoint: .top, endPoint: .bottom)
    case .system:
      return LinearGradient(stops: [.init(color: Color(white: 0.93), location: 0.5), .init(color: Color(white: 0.18), location: 0.5)],
                            startPoint: .leading, endPoint: .trailing)
    }
  }
}

/// Click it, hold the keys, let go: they are kept. Esc, or a second click,
/// leaves them as they were, and with no key held nothing changes.
struct KeyRecorder: View {
  @Binding var keys: HoldKeys
  @StateObject private var listener = KeyListener()

  var body: some View {
    let recording = listener.recording
    VStack(alignment: .leading, spacing: 6) {
      Button { listener.toggle(in: NSApp.keyWindow) { keys = $0 } } label: {
        HStack(spacing: 6) {
          if let recording {
            Circle().fill(Color.red).frame(width: 7, height: 7)
            Text(recording.held.isEmpty ? "Hold the keys…" : Self.spelled(recording.held)).foregroundStyle(.secondary)
          } else {
            Text(Self.spelled(keys))
          }
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 190, minHeight: 26, maxHeight: 26, alignment: .leading)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
          recording == nil ? Color.primary.opacity(0.15) : Color.accentColor, lineWidth: recording == nil ? 1 : 1.5
        ))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text("Keys to hold: \(Self.names(keys))"))
      .accessibilityHint(Text(recording == nil ? "Click, then hold the keys you want" : "Click again to leave them as they were"))
      SettingsCaption(recording == nil ? "At least one key." : "Let go to keep them. Esc leaves them as they were.")
    }
    .onDisappear { listener.stop() }
  }

  static func names(_ keys: HoldKeys) -> String {
    HoldKeys.all.filter { keys.contains($0.keys) }.map(\.name).joined(separator: " ")
  }

  /// "⌥ Option ⌘ Command": each sign beside the name of its key, as the
  /// keyboard says neither alone to everybody.
  static func spelled(_ keys: HoldKeys) -> String {
    HoldKeys.all.filter { keys.contains($0.keys) }.map { "\($0.symbol) \($0.name)" }.joined(separator: " ")
  }
}

/// Listens for the keys being held, in one window, and only while Forge is
/// in front and that window has the keys: anywhere else, what is typed goes
/// where it was going. Whoever owns it going, the listening goes with it.
final class KeyListener: ObservableObject {
  @Published private(set) var recording: KeyRecording?
  private var monitor: Any?
  private var watchers: [NSObjectProtocol] = []
  private weak var window: NSWindow?

  static let escape: UInt16 = 53

  var isListening: Bool { recording != nil }

  enum Answer: Equatable { case pass, swallow, cancel, read }

  /// What a key does while it listens: in its window, a key typed is not
  /// typed and Esc stops; the keys held are read. Elsewhere, nothing.
  static func answer(to type: NSEvent.EventType, keyCode: UInt16, inItsWindow: Bool) -> Answer {
    guard inItsWindow else { return .pass }
    switch type {
    case .keyDown: return keyCode == escape ? .cancel : .swallow
    case .flagsChanged: return .read
    default: return .pass
    }
  }

  /// Listening, the click stops it; otherwise it begins.
  func toggle(in window: NSWindow?, kept: @escaping (HoldKeys) -> Void) {
    guard !isListening else { stop(); return }
    self.window = window
    recording = KeyRecording()
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
      self?.handle(event, kept: kept) ?? event
    }
    let center = NotificationCenter.default
    watchers = [
      center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.stop() },
      center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in self?.stop() },
    ]
  }

  private func handle(_ event: NSEvent, kept: (HoldKeys) -> Void) -> NSEvent? {
    let inItsWindow = event.window != nil && event.window === window
    switch Self.answer(to: event.type, keyCode: event.type == .keyDown ? event.keyCode : 0, inItsWindow: inItsWindow) {
    case .pass: return event
    case .swallow: return nil
    case .cancel: stop(); return nil
    case .read:
      if let keys = recording?.reading(HoldKeys(event.modifierFlags)) {
        kept(keys)
        stop()
      }
      return event
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    watchers.forEach(NotificationCenter.default.removeObserver)
    watchers = []
    recording = nil
  }

  deinit { stop() }
}

/// Apps the menu keeps out of, with their icons, and + and − under them.
struct AppList: View {
  @Binding var identifiers: [String]
  @State private var chosen: String?
  /// Each app's name and icon, asked of the system once for each list.
  @State private var found: [String: (name: String, icon: NSImage)] = [:]

  var body: some View {
    VStack(spacing: 0) {
      if identifiers.isEmpty {
        Text("No apps. Add one with +.").font(.callout).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(10)
      }
      ForEach(identifiers, id: \.self) { identifier in
        HStack(spacing: 8) {
          Image(nsImage: found[identifier]?.icon ?? NSWorkspace.shared.icon(for: .application)).resizable().frame(width: 20, height: 20)
          Text(found[identifier]?.name ?? identifier).lineLimit(1)
          Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(chosen == identifier ? Color.accentColor.opacity(0.3) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { chosen = identifier }
        .accessibilityAddTraits(chosen == identifier ? .isSelected : [])
      }
      Divider()
      HStack(spacing: 0) {
        IconButton("plus", help: "Add an app…", action: add)
        IconButton("minus", help: chosen.map { "Remove \(found[$0]?.name ?? $0)" } ?? "Remove") {
          identifiers = identifiers.filter { $0 != chosen }
          chosen = nil
        }
        .disabled(chosen == nil)
        Spacer()
      }
      .padding(.horizontal, 4)
    }
    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Surface.fill))
    .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    .task(id: identifiers) {
      found = Dictionary(identifiers.map { ($0, (Self.name(of: $0), Self.icon(of: $0))) }) { first, _ in first }
    }
  }

  static func name(of identifier: String) -> String {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)?.deletingPathExtension().lastPathComponent ?? identifier
  }

  private static func icon(of identifier: String) -> NSImage {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier).map { NSWorkspace.shared.icon(forFile: $0.path) }
      ?? NSWorkspace.shared.icon(for: .application)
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
