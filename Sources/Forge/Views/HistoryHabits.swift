import SwiftUI

/// "You do these often": at most two, side by side.
struct HabitTiles {
  static let most = 2
  static func offered(_ habits: [Habit]) -> [Habit] { Array(habits.prefix(most)) }
}
