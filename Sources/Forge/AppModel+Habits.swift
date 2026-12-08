import Foundation

/// What is done by hand again and again, and what can be done about it: the
/// same answer for History's tiles and for a new preset's strip.
extension AppModel {
  func habits(now: Date = Date()) -> [Habit] {
    Habits.of(history, presets: presets, setAside: settings.habitsSetAside, now: now)
  }

  /// Kept as a preset, without leaving the screen it was asked from.
  @discardableResult
  func keep(_ habit: Habit) -> RulePreset {
    if let made = presets.first(where: { $0.actions == habit.actions }) { return made }
    var preset = habit.preset
    preset.position = (presets.map(\.position).max() ?? 0) + 1
    savePreset(preset)
    return preset
  }

  /// The folder they all came from, watched for the same chain: kept as a
  /// preset first, where it is not one yet. Copies into the folder they all
  /// went to, or into the folder itself, as Folders does for "next to the
  /// file": a preset's copies need somewhere to go. Nothing is made where the
  /// folder cannot be watched.
  @discardableResult
  func watch(_ habit: Habit) -> MonitoredFolder? {
    guard let candidate = watching(habit), whyNotWatch(candidate) == nil else { return nil }
    let preset = keep(habit)
    addFolder(url: candidate.url, presetID: preset.id, mode: .copyTo, destination: candidate.destinationURL, subfolders: .none)
    let path = candidate.url.standardizedFileURL.path
    return folders.first { $0.url.standardizedFileURL.path == path && $0.ruleId == preset.id }
  }

  /// Why the habit's folder cannot be watched, for its tile to say. Nil where
  /// it can, or where there is no one folder.
  func whyNotWatch(_ habit: Habit) -> String? {
    watching(habit).flatMap(whyNotWatch)
  }

  /// The watch it would be: what the folder is watched for is not yet known.
  private func watching(_ habit: Habit) -> MonitoredFolder? {
    habit.from.map { MonitoredFolder(url: $0, ruleId: AppModel.noPreset, destinationMode: .copyTo, destinationURL: habit.into ?? $0, isActive: true, subfolders: .none) }
  }

  /// Where a preset is offered, by the names the app gives those places:
  /// Convert and Folders list every preset switched on; the menu over the
  /// file, where it is on, offers the ones it would for `file`.
  func places(offering preset: RulePreset, for file: URL?) -> [String] {
    let isOn = usablePresets.contains { $0.id == preset.id }
    let inMenu = isDragMenuOn && (file.flatMap { try? ProcessableFile(url: $0) }.map { suggestions(for: [$0]).contains { $0.id == preset.id } } ?? false)
    return [("Convert", isOn), ("Folders", isOn), ("the menu over the file", inMenu)].filter(\.1).map(\.0)
  }

  /// Not offered again.
  func setAside(_ habit: Habit) {
    guard !settings.habitsSetAside.contains(habit.actions) else { return }
    settings.habitsSetAside.append(habit.actions)
    do { try settings.save() } catch { report(error, doing: "saving settings") }
  }
}
