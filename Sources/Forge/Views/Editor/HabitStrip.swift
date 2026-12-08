import SwiftUI

/// At the top of a new preset, and only there: what is done by hand often,
/// to start from. Nothing where there is nothing, and the editor is as it was.
struct HabitStrip: View {
  let habits: [Habit]
  let pick: (Habit) -> Void

  static let most = 3
  static func offered(_ habits: [Habit]) -> [Habit] { Array(habits.prefix(most)) }

  var body: some View {
    HStack(spacing: 10) {
      Text("Start from what you do often").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
      ForEach(habits) { habit in
        Button { pick(habit) } label: {
          VStack(alignment: .leading, spacing: 1) {
            Text(habit.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text("\(habit.times) times this week").font(.system(size: 11)).foregroundStyle(.secondary)
          }
          .padding(.horizontal, 10).padding(.vertical, 6)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
          .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Fill the preset with this, and a name. Nothing is saved until you save.")
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16).padding(.vertical, 10)
  }
}
