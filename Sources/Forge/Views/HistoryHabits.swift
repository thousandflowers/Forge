import SwiftUI

/// What was done about a habit while History is open. Made a preset, a habit
/// is no longer offered: its tile stays, saying so, until History is left.
struct HabitsActedOn: Equatable {
  var kept: [Habit] = []
  var made: Set<[Operation]> = []
  var watching: Set<[Operation]> = []

  /// Kept on screen. A habit is what it does: counted again, it is the same.
  mutating func hold(_ habit: Habit) {
    if !isKept(habit) { kept.append(habit) }
  }

  mutating func letGo(_ habit: Habit) {
    kept.removeAll { $0.actions == habit.actions }
  }

  /// Those acted on first, then those offered that are not them.
  func shown(offered: [Habit], most: Int) -> [Habit] {
    Array((kept + offered.filter { !isKept($0) }).prefix(most))
  }

  private func isKept(_ habit: Habit) -> Bool { kept.contains { $0.actions == habit.actions } }
}

/// "You do these often": at most two, side by side, and only when there are.
struct HabitTiles: View {
  @EnvironmentObject private var model: AppModel
  @Binding var acted: HabitsActedOn

  static let most = 2
  static func offered(_ habits: [Habit]) -> [Habit] { Array(habits.prefix(most)) }

  var body: some View {
    let shown = acted.shown(offered: model.habits(), most: Self.most)
    if !shown.isEmpty {
      VStack(alignment: .leading, spacing: HistoryDay.titleBottom) {
        Text("You do these often").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        HStack(alignment: .top, spacing: 12) {
          ForEach(shown) { HabitTile(habit: $0, acted: $acted) }
          if shown.count < Self.most { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      // On the edge the day's title and the times are on.
      .padding(.horizontal, HistoryMoment.edge)
      .padding(.top, HistoryDay.titleTop).padding(.bottom, HistoryDay.titleBottom)
    }
  }
}

/// One habit: the chain in words, how often, and the two ways to keep it.
/// Its buttons sit at the bottom, level with the tile beside it.
private struct HabitTile: View {
  @EnvironmentObject private var model: AppModel
  let habit: Habit
  @Binding var acted: HabitsActedOn
  @State private var isHovered = false
  /// Why its folder could not be watched: the button names the folder in
  /// the way, a line under the tile's says why.
  @State private var refusal: (button: String, why: String)?

  private var isMade: Bool { acted.made.contains(habit.actions) }
  private var isWatching: Bool { acted.watching.contains(habit.actions) }

  var body: some View {
    Tile(symbol: habit.category.icon, title: habit.title, line: line) {
      if let refusal { ProblemLine(text: refusal.why) }
      Spacer(minLength: 0)
      HStack(spacing: 8) {
        HabitButton(symbol: "square.stack", title: "Make it a preset", done: "In Presets", isDone: isMade) {
          hold()
          refusal = nil
          model.keep(habit)
          acted.made.insert(habit.actions)
        }
        if let refusal {
          HabitButton(symbol: "eye", title: refusal.button, done: refusal.button, isDone: false, isEnabled: false) {}
        } else if let from = habit.from, isWatching || !isWatched(from) {
          HabitButton(symbol: "eye", title: "Watch \(from.lastPathComponent) for it", done: "Watching \(from.lastPathComponent)", isDone: isWatching) {
            hold()
            refusal = model.refusal(habit)
            guard refusal == nil, model.watch(habit) != nil else { return }
            acted.made.insert(habit.actions)
            acted.watching.insert(habit.actions)
          }
        }
      }
    }
    .overlay(alignment: .topTrailing) {
      if !isMade {
        Button { notNow() } label: {
          Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            .frame(width: 18, height: 18).background(Circle().fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help("Not now")
        .accessibilityLabel("Not now")
        .padding(8)
        .opacity(isHovered ? 1 : 0)
      }
    }
    .onHover { isHovered = $0 }
  }

  private var line: String {
    if isWatching, let watched = habit.watchedLine { return watched }
    guard isMade else { return habit.line }
    let made = model.presets.first { $0.actions == habit.actions }
    return habit.madeLine(in: made.map { model.places(offering: $0, for: habit.sample) } ?? [])
  }

  /// Kept on screen, whatever it is now that something was done about it.
  private func hold() { acted.hold(habit) }

  private func notNow() {
    model.setAside(habit)
    acted.letGo(habit)
  }

  private func isWatched(_ folder: URL) -> Bool {
    model.folders.contains { $0.url.standardizedFileURL.path == folder.standardizedFileURL.path }
  }
}

/// A capsule like Undo and Show, that says it was done once it was: a check
/// and where it is now.
private struct HabitButton: View {
  let symbol: String
  let title: String
  let done: String
  let isDone: Bool
  var isEnabled = true
  let action: () -> Void

  var body: some View {
    Pill(symbol: isDone ? "checkmark" : symbol, title: isDone ? done : title, tint: isDone ? ResultInk.done : nil, action: action)
      .disabled(isDone || !isEnabled)
      .foregroundStyle(isEnabled || isDone ? .primary : .secondary)
  }
}
