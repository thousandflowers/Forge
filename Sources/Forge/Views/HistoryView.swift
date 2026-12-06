import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
  @EnvironmentObject private var model: AppModel

  @State private var confirmingClear = false
  /// The row a clicked card is about, selected and scrolled to.
  @State private var selected: UUID?

  var body: some View {
    Group {
      if model.history.isEmpty {
        EmptyStateView(icon: "clock", title: "No history yet",
                       message: "Files you convert will show up here.")
      } else {
        ScrollViewReader { proxy in
          List(selection: $selected) {
            ForEach(HistoryDay.days(of: model.history)) { day in
              Section(day.title) {
                ForEach(day.entries) { HistoryRow(entry: $0).id($0.id) }
              }
            }
          }
          .onAppear { focus(proxy) }
          .onChange(of: model.historyFocus) { _ in focus(proxy) }
          // The card can be clicked before its row has been read from disk.
          .onChange(of: model.history.count) { _ in focus(proxy) }
        }
      }
    }
    .navigationTitle(model.editorTitle ?? "History")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button(role: .destructive) { confirmingClear = true } label: { Label("Clear history…", systemImage: "trash") }
          .labelStyle(.titleAndIcon)
          .disabled(model.history.isEmpty)
      }
    }
    // Every past run, with what failed and why, went in one click.
    .confirmationDialog("Clear the history?", isPresented: $confirmingClear) {
      Button("Clear history", role: .destructive) { model.clearHistory() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Every past conversion goes, with what failed and why. The converted files stay where they are.")
    }
    .task {
      await model.refreshHistory()
      // A card whose row is gone (cleared, or pruned) asks for nothing.
      if let id = model.historyFocus, !model.history.contains(where: { $0.id == id }) { model.historyFocus = nil }
    }
    .onDisappear { model.historyFocus = nil }
  }

  /// Selects and shows the row a clicked card asked for, once it is there.
  private func focus(_ proxy: ScrollViewProxy) {
    guard let id = model.historyFocus, model.history.contains(where: { $0.id == id }) else { return }
    selected = id
    model.historyFocus = nil
    DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
  }
}

/// What was converted on one day, the latest first.
struct HistoryDay: Identifiable {
  let id: Date
  let entries: [ProcessingHistory]
  let title: String

  /// The app speaks English: its dates and times do too, whatever the Mac's
  /// region, as its sizes do (`Int64.sizeText`).
  static let locale = Locale(identifier: "en_US")

  static func days(of history: [ProcessingHistory], now: Date = Date(), calendar: Calendar = .current) -> [HistoryDay] {
    Dictionary(grouping: history) { calendar.startOfDay(for: $0.timestamp) }
      .sorted { $0.key > $1.key }
      .map { day, entries in HistoryDay(id: day, entries: entries.sorted { $0.timestamp > $1.timestamp }, title: title(of: day, now: now, calendar: calendar)) }
  }

  private static func title(of day: Date, now: Date, calendar: Calendar) -> String {
    let ago = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? 0
    switch ago {
    case 0: return "Today"
    case 1: return "Yesterday"
    default: return day.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale, calendar: calendar))
    }
  }

  /// The time of day a row shows, in the same English as the day above it.
  static func time(of date: Date) -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
  }
}

/// One conversion, and what can be done about it: the same row as Folders,
/// with what it was, what it became and how much it weighs, and a ⋯.
///
/// A row used to say that a file had failed and nothing else: not why, not
/// where the output went, and with a duration of "0.0s" on anything quick.
private struct HistoryRow: View {
  @EnvironmentObject private var model: AppModel
  let entry: ProcessingHistory
  /// Sizes, looked up on the disk away from the main thread.
  @State private var recent: Recent?

  var body: some View {
    // The words under the row's own two lines, as close as those are to each other.
    VStack(alignment: .leading, spacing: -4) {
      row
      words
    }
    .contextMenu { menu }
    .task(id: entry.undoneAt) {
      let entry = entry
      recent = await Task.detached(priority: .utility) { Recent(entry) }.value
    }
  }

  private var row: some View {
    ListRow(title: entry.fileURL.lastPathComponent, detail: detail, detailColor: detailColor,
            detailLines: entry.status == .completed ? 1 : 2) {
      leading
    } trailing: {
      VStack(alignment: .trailing, spacing: 2) {
        Text(HistoryDay.time(of: entry.timestamp))
        // What took no time is not worth a number: above a second, not from it.
        if entry.duration > 1, let duration = entry.durationText { Text(duration) }
      }
      .font(.callout).foregroundStyle(.secondary).monospacedDigit()
      MoreMenu(for: entry.fileURL.lastPathComponent) { menu }
    }
  }

  /// The kind of file, or how it ended when it did not end well.
  private var leading: some View {
    let isDone = entry.status == .completed
    return BlockIcon(symbol: isDone ? kind?.icon ?? "doc" : entry.status.systemImage,
                     tint: isDone ? kind?.presetCategory.tint ?? .gray : entry.status.color,
                     size: Metrics.thumbnail)
      .opacity(entry.isUndone ? 0.5 : 1)
      .help(entry.status.displayName)
      // VoiceOver read the symbol's own name: "selected", "close".
      .accessibilityLabel(entry.status.displayName)
  }

  /// What its name said, and what became of each word.
  @ViewBuilder
  private var words: some View {
    if let words = entry.words, entry.status == .completed {
      Text(WordNote.lines(words).joined(separator: " · "))
        .font(.caption).foregroundStyle(.secondary)
        .lineLimit(1).truncationMode(.tail)
        .help(WordNote.lines(words).joined(separator: "\n"))
        .padding(.leading, Metrics.thumbnail + 10)
        .padding(.bottom, 6)
    }
  }

  private var kind: ConvertKind? {
    UTType(filenameExtension: entry.fileURL.pathExtension).flatMap(ConvertKind.init(fileType:))
  }

  private var isNext: Bool { model.nextUndo == entry.id }

  private var detailColor: Color {
    entry.status == .failed ? .failure : .secondary
  }

  /// One line: why it failed, or that it was undone, or what it became.
  private var detail: String {
    if let reason = entry.errorMessage, entry.status != .completed { return reason }
    if entry.status != .completed { return entry.status.displayName }
    if entry.isUndone { return "Undone" }
    return [formats, sizes, landed].compactMap { $0 }.joined(separator: " · ")
  }

  /// "JPG → WEBP", where it became something it was not.
  private var formats: String? {
    guard let output = entry.outputURL else { return nil }
    let label = { (url: URL) in UTType(filenameExtension: url.pathExtension).map { OutputFormat(type: $0).label } ?? url.pathExtension.uppercased() }
    return "\(label(entry.fileURL)) → \(label(output))"
  }

  /// "1.6 MB → 412 KB", where both are still there to weigh.
  private var sizes: String? {
    guard let after = recent?.after else { return nil }
    guard let before = recent?.before else { return after.sizeText }
    return "\(before.sizeText) → \(after.sizeText)"
  }

  /// Where the conversion put things: a preset with two formats writes two
  /// files, and both are accounted for.
  private var landed: String? {
    guard let output = entry.outputURL else { return nil }
    let extras = entry.outputs.count - 1
    let folder = output.deletingLastPathComponent().lastPathComponent
    let named = extras > 0 ? "\(output.lastPathComponent) and \(extras) more" : output.lastPathComponent
    return "\(named) in the \(folder) folder"
  }

  /// What can be done about a past run, most useful first.
  ///
  /// A run and a preset are the same thing said twice, so the first action is
  /// the one that turns one into the other: a conversion done once becomes a
  /// conversion that can be done again, edited, exported, published. The rest
  /// run it again, on files chosen now or on the same ones.
  @ViewBuilder
  private var menu: some View {
    if Undo.isPossible(for: entry) {
      // ⌘Z, from the Edit menu, puts back the newest; it is shown on that one.
      Button("Undo") { model.undo(entry) }.keyboardShortcut(isNext ? KeyboardShortcut("z") : nil)
      Divider()
    }
    if entry.isRepeatable {
      // Saved at once, and Presets shown: nothing is asked, so no "…".
      Button("Save as preset") { model.savePreset(from: entry) }

      Button("Run on other files…") {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Run the same steps on these."
        if panel.runModal() == .OK { model.reapply(entry, to: panel.urls) }
      }

      // The original may have moved, been renamed, or been replaced in place by
      // this very conversion. What is gone is said out loud rather than
      // silently dropped, and what is here still goes through the ordinary
      // confirmation before anything is replaced.
      Button("Run again on the same file…") { model.rerun(entry) }
        .disabled(!FileManager.default.fileExists(atPath: entry.fileURL.path))
    }

    // Outside the check above: a folder run only by its words records no
    // steps of its own, and is planned again from its folders' names.
    if let folder = entry.folder {
      Button("Run again on “\(folder.root.lastPathComponent)”…") { model.rerunFolder(entry) }
        .disabled(!FileManager.default.fileExists(atPath: folder.root.path))
    }

    if entry.isRepeatable || entry.folder != nil {
      Divider()
    }

    ForEach(entry.outputs, id: \.self) { output in
      Button("Show \(output.lastPathComponent) in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([output])
      }
      .disabled(!FileManager.default.fileExists(atPath: output.path))
    }

    Button("Show the original in Finder") {
      NSWorkspace.shared.activateFileViewerSelecting([entry.fileURL])
    }
    .disabled(!FileManager.default.fileExists(atPath: entry.fileURL.path))
  }
}
