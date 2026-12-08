import SwiftUI

/// "Start from what you do often", at the top of a new preset.
struct HabitStrip {
  static let most = 3
  static func offered(_ habits: [Habit]) -> [Habit] { Array(habits.prefix(most)) }
}
