import AppKit
import SwiftUI

/// What happened, one sentence a moment, the latest first; above it, what is
/// done by hand often enough to keep.
///
/// One column in a scroll view. A List inside the page sized itself to its
/// rows and pushed the window's toolbar over the sidebar; a ScrollView takes
/// the room it is given and scrolls inside it.
struct HistoryView: View {
  @EnvironmentObject private var model: AppModel

  @State private var confirmingClear = false
  /// The moments whose files are shown under them.
  @State private var open: Set<UUID> = []
  @State private var acted = HabitsActedOn()

  var body: some View {
    Group {
      if model.history.isEmpty {
        EmptyStateView(icon: "clock", title: "No history yet",
                       message: "Files you convert will show up here.")
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
              HabitTiles(acted: $acted)
              ForEach(model.historyDays) { day in
                Text(day.title)
                  .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                  .padding(.leading, HistoryMoment.edge).padding(.top, HistoryDay.titleTop).padding(.bottom, HistoryDay.titleBottom)
                ForEach(day.runs) { run in
                  HistoryMoment(run: run, isOpen: open.contains(run.id), isUndoing: run.entries.contains { model.undoing.contains($0.id) }) { toggle(run.id) }.id(run.id)
                }
              }
            }
            .padding(18)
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

  private func toggle(_ id: UUID) {
    if open.contains(id) { open.remove(id) } else { open.insert(id) }
  }

  /// Shows the moment a clicked card is about, its files open, once it is there.
  private func focus(_ proxy: ScrollViewProxy) {
    guard let id = model.historyFocus,
          let run = HistoryRun.run(holding: id, in: model.historyDays.flatMap(\.runs)) else { return }
    if run.isTogether { open.insert(run.id) }
    model.historyFocus = nil
    DispatchQueue.main.async { proxy.scrollTo(run.id, anchor: .center) }
  }
}

/// What was converted on one day, the latest first.
struct HistoryDay: Identifiable {
  /// Room over a title of History, and under it, before what it heads.
  static let titleTop: CGFloat = 32, titleBottom: CGFloat = 8

  let id: Date
  let entries: [ProcessingHistory]
  let title: String
  /// What was converted together that day, the latest first: a day's runs
  /// never cross midnight. Worked out once, with the day.
  let runs: [HistoryRun]

  init(id: Date, entries: [ProcessingHistory], title: String) {
    self.id = id
    self.entries = entries
    self.title = title
    runs = HistoryRun.runs(of: entries)
  }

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
