import AppKit
import SwiftUI

/// The words a name can hold: read here, done to a file, or copied to be
/// typed.
struct WordList: View {
  /// What a click came to.
  enum Outcome: Equatable {
    case done, copied

    var says: String { self == .done ? "Done" : "Copied" }
  }

  let presets: [RulePreset]
  /// The file a word is done to, where one asked. Nil: whatever is selected
  /// in the Finder when a word is clicked.
  let file: URL?
  @State var kind: ConvertKind?
  /// Not beside the pointer: there the panel does not take the keyboard.
  var searches = true
  /// The Finder may not be asked which file is selected.
  var isRefused = false
  let act: (WordEntry) -> Outcome

  @State private var search = ""
  @State private var last: (word: String, outcome: Outcome)?
  @State private var under: String?

  /// The kinds of file that have words of their own: ones that are not for
  /// every file there is.
  static let kinds = ConvertKind.allCases.filter { kind in
    Vocabulary.tools.contains { $0.kinds.contains(kind) && $0.kinds.count < ConvertKind.allCases.count }
  }
  /// As long as a row says what a click came to.
  private static let saying: UInt64 = 1_400_000_000
  private static let tallest: CGFloat = 300

  private var entries: [WordEntry] {
    // Asked for by a file, the list is not asked for again from itself.
    let all = Vocabulary.words(for: kind, presets: presets).filter { file == nil || $0.word != NameTokens.help }
    let wanted = search.trimmingCharacters(in: .whitespaces).lowercased()
    return wanted.isEmpty ? all : all.filter { $0.word.lowercased().contains(wanted) || $0.does.lowercased().contains(wanted) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if file == nil {
        Picker("Kind of file", selection: $kind) {
          Text("All").tag(nil as ConvertKind?)
          ForEach(Self.kinds, id: \.self) { kind in
            Image(systemName: kind.icon).accessibilityLabel(Text(kind.plural.capitalized)).tag(kind as ConvertKind?)
          }
        }
        .pickerStyle(.segmented).labelsHidden()
      }
      if searches { SearchField(prompt: "Find a word", text: $search) }
      ScrollView {
        LazyVStack(spacing: 1) {
          ForEach(entries) { row($0) }
          if entries.isEmpty {
            Text("No word like that.").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
          }
        }
      }
      // In the menu bar as tall as it gets, always: a window that is already
      // open does not grow for a list that could do with more room, and showed
      // four words and a half.
      .frame(minHeight: file == nil ? Self.tallest : nil, maxHeight: Self.tallest)
      Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var hint: String {
    if isRefused {
      return "Forge may not ask the Finder which file is selected, so words are copied. To allow it: System Settings, Privacy & Security, Automation."
    }
    let target = file.map { "“\($0.lastPathComponent)”" } ?? "the file selected in the Finder"
    return "A click does the word to \(target). One with a number is copied, to be typed with yours."
  }

  /// Done to the file, or copied: refused the Finder, every word is copied,
  /// and its row says so before it is clicked (#88).
  private func doesIt(_ entry: WordEntry) -> Bool { entry.applies && !isRefused }

  private func row(_ entry: WordEntry) -> some View {
    let said = last?.word == entry.word ? last?.outcome.says : nil, does = doesIt(entry)
    return Button { click(entry) } label: {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(entry.written).font(.system(.callout, design: .monospaced).weight(.medium)).lineLimit(1).layoutPriority(1)
        Text(said ?? entry.does).font(.caption).foregroundStyle(said == nil ? Color.secondary : Color.lighter).lineLimit(1)
        Spacer(minLength: 4)
        Image(systemName: does ? "play.fill" : "doc.on.doc").font(.caption2).foregroundStyle(.tertiary)
      }
      .padding(.horizontal, 8).padding(.vertical, 5)
      .background(Color.primary.opacity(under == entry.word ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { under = $0 ? entry.word : under == entry.word ? nil : under }
    .help(does ? "Do it" : "Copy it")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("\(entry.written), \(entry.does)"))
    .accessibilityHint(Text(does ? "Does it to the file" : "Copies it"))
    .accessibilityAddTraits(.isButton)
  }

  private func click(_ entry: WordEntry) {
    last = (entry.word, act(entry))
    Task {
      try? await Task.sleep(nanoseconds: Self.saying)
      if last?.word == entry.word { last = nil }
    }
  }

  /// The word as it is typed, where it can be pasted onto a name.
  static func copy(_ entry: WordEntry) -> Outcome {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(entry.written, forType: .string)
    return .copied
  }
}

/// The words for one file, beside the pointer, over whatever is on screen.
@MainActor
final class HelpPanel {
  private let panel: NSPanel
  private var outside: Any?
  static let width: CGFloat = 340

  init(for asked: HelpCenter.Asked, presets: [RulePreset], act: @escaping (WordEntry) -> WordList.Outcome, close: @escaping () -> Void) {
    panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.title = "Forge’s words"
    panel.level = .floating
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    let host = NSHostingController(rootView: HelpView(asked: asked, presets: presets, act: act, close: close))
    host.sizingOptions = [.preferredContentSize]
    panel.contentViewController = host
    // A click anywhere else is done with it.
    outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in Task { @MainActor in close() } }
  }

  func appear() {
    panel.contentViewController?.view.layoutSubtreeIfNeeded()
    let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
    let mouse = NSEvent.mouseLocation
    let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
    panel.setContentSize(size)
    panel.setFrameOrigin(AskPanel.origin(for: size, at: mouse, in: screen))
    panel.orderFrontRegardless()
  }

  func close() {
    if let outside { NSEvent.removeMonitor(outside) }
    outside = nil
    panel.orderOut(nil)
  }
}

struct HelpView: View {
  let asked: HelpCenter.Asked
  let presets: [RulePreset]
  let act: (WordEntry) -> WordList.Outcome
  let close: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(asked.kind.map { "Words for \($0.plural)" } ?? "Words").font(.headline)
        Spacer()
        Button(action: close) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
          .buttonStyle(.plain).foregroundStyle(.secondary)
          .accessibilityLabel(Text("Close"))
      }
      WordList(presets: presets, file: asked.file, kind: asked.kind, searches: false, act: act)
    }
    .padding(14)
    .frame(width: HelpPanel.width, alignment: .leading)
    .floatingGlass(radius: 18)
    .padding(Floating.room)
  }
}
