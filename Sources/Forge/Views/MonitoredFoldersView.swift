import SwiftUI
import AppKit

/// The watched folders on the left, and on the right everything about the one
/// chosen, always open, with what would become of a real file in it.
struct MonitoredFoldersView: View {
  @EnvironmentObject private var model: AppModel
  @State private var selected: UUID?

  private static let listWidth: CGFloat = 260

  var body: some View {
    Group {
      if model.folders.isEmpty {
        // In the order it works: turned on first, and only then does a name
        // that asks for something get heard.
        EmptyStateView(
          icon: "folder.badge.gearshape", title: "Forge can watch folders",
          message: "Turn it on, then rename a file to clip\(model.settings.mark)mute.mp4 and Forge does it. "
            + "Files that land in a watched folder are converted too.",
          actionTitle: "Watch Desktop and Downloads",
          action: { model.watchForNames() },
          secondaryTitle: "Add folder…",
          secondaryAction: add
        )
      } else {
        HStack(spacing: 0) {
          list.frame(width: Self.listWidth)
          Divider()
          if let folder = shown {
            FolderPane(folder: folder).id(folder.id)
          } else {
            Spacer()
          }
        }
      }
    }
    .navigationTitle(model.editorTitle ?? "Folders")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button(action: add) { Label("Add folder…", systemImage: "plus") }
          .labelStyle(.titleAndIcon)
      }
    }
  }

  /// The one chosen, or the first while none is.
  private var shown: MonitoredFolder? {
    model.folders.first { $0.id == selected } ?? model.folders.first
  }

  private var list: some View {
    List(selection: Binding(get: { shown?.id }, set: { selected = $0 })) {
      ForEach(model.folders) { folder in
        FolderListItem(folder: folder).tag(folder.id)
      }
    }
    .listStyle(.sidebar)
    .scrollContentBackground(.hidden)
    .background(Color.black.opacity(0.06))
  }

  /// Watched as Desktop and Downloads are, and chosen: what it does is set in
  /// the pane.
  private func add() {
    guard let url = chooseFolder(prompt: "Watch"), let folder = model.watchForNames(url) else { return }
    selected = folder.id
  }
}

extension MonitoredFolder {
  /// Copies or moves with nowhere to put them: watched, and nothing can come of it.
  /// A folder that only renames writes beside the file whatever it says, so
  /// it never lacks one.
  var lacksDestination: Bool {
    ruleId != AppModel.noPreset && destinationMode != .overwrite && destinationURL == nil
  }
}

extension AppModel {
  /// Its preset was deleted: it still watches, and converts nothing.
  func lacksPreset(_ folder: MonitoredFolder) -> Bool {
    folder.ruleId != AppModel.noPreset && !presets.contains { $0.id == folder.ruleId }
  }

  /// What is wrong with it, said where it is: nil where nothing is.
  func trouble(with folder: MonitoredFolder) -> String? {
    if lacksPreset(folder) { return "Its preset was deleted: choose what it makes." }
    if folder.lacksDestination { return "No folder is chosen for the copies: choose where they go." }
    return nil
  }
}

/// A folder, one picked in an Open panel, or nil if none was.
@MainActor
private func chooseFolder(prompt: String = "Choose") -> URL? {
  let panel = NSOpenPanel()
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.allowsMultipleSelection = false
  panel.prompt = prompt
  return panel.runModal() == .OK ? panel.url : nil
}

/// Show in Finder, and Remove… after asking: in the list on a right click, and
/// at the foot of the pane.
private struct FolderRemoval: ViewModifier {
  @EnvironmentObject private var model: AppModel
  let folder: MonitoredFolder
  @Binding var isAsking: Bool

  func body(content: Content) -> some View {
    // Deleting a preset asks; so does clearing the history. This went at once.
    content.confirmationDialog("Remove “\(folder.displayName)” from Folders?", isPresented: $isAsking) {
      Button("Remove", role: .destructive) {
        guard let index = model.folders.firstIndex(where: { $0.id == folder.id }) else { return }
        model.deleteFolders(at: IndexSet(integer: index))
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Forge stops converting what arrives in it. The folder and everything in it stay where they are.")
    }
  }
}

/// One folder in the list: its tile, its name, and what it does in a line.
private struct FolderListItem: View {
  @EnvironmentObject private var model: AppModel
  let folder: MonitoredFolder
  @State private var isAsking = false

  var body: some View {
    let trouble = model.trouble(with: folder)
    let summary = folder.asItWorks(backsUp: model.settings.createBackupBeforeOverwrite).summary(presetName: presetName)
    HStack(spacing: 9) {
      FolderTile(folder: folder, isTroubled: trouble != nil, size: Metrics.thumbnail)
      VStack(alignment: .leading, spacing: 1) {
        Text(folder.displayName).font(.body.weight(.semibold)).lineLimit(1)
        Text(folder.isActive ? trouble ?? summary : "Paused")
          .font(.caption)
          .foregroundStyle(trouble != nil && folder.isActive ? Color.heavier : .secondary)
          .lineLimit(1)
          .truncationMode(.tail)
      }
    }
    .padding(.vertical, 4)
    .help(folder.isActive ? summary : "Paused")
    .contextMenu {
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
      Divider()
      Button("Remove…", role: .destructive) { isAsking = true }
    }
    .modifier(FolderRemoval(folder: folder, isAsking: $isAsking))
  }

  private var presetName: String? { folder.ruleId == AppModel.noPreset ? nil : model.presetName(for: folder.ruleId) }
}

/// A folder's tile: blue while watched, grey while paused, a warning where
/// something is missing.
private struct FolderTile: View {
  let folder: MonitoredFolder
  let isTroubled: Bool
  let size: CGFloat

  var body: some View {
    BlockIcon(
      symbol: isTroubled ? "exclamationmark.triangle.fill" : "folder.fill",
      tint: isTroubled ? .heavier : folder.isActive ? .accentColor : .gray,
      size: size
    )
    .accessibilityHidden(true)
  }
}

/// Everything about one folder: When, Makes, Goes to, and what would become
/// of a real file in it.
private struct FolderPane: View {
  @EnvironmentObject private var model: AppModel
  let folder: MonitoredFolder
  @State private var sample = "photo.jpg"
  @State private var isAsking = false
  /// Why the last answer to When could not be taken.
  @State private var refusal: String?

  private static let labelWidth: CGFloat = 64
  private static let tile: CGFloat = 42

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        header
        Divider()
        question("When") { when }
        question("Makes") { makes }
        // One that does what names say was never asked where: the example says.
        if folder.ruleId != AppModel.noPreset { question("Goes to") { goesTo } }
        example
      }
      .padding(Metrics.inset + 2)
    }
    .safeAreaInset(edge: .bottom) { foot }
    .task(id: folder.url) {
      let url = folder.url
      // Off the main thread: Downloads can hold thousands.
      sample = await Task.detached { Self.realFile(in: url) }.value ?? "photo.jpg"
    }
    .modifier(FolderRemoval(folder: folder, isAsking: $isAsking))
  }

  private var header: some View {
    HStack(spacing: 12) {
      FolderTile(folder: folder, isTroubled: model.trouble(with: folder) != nil, size: Self.tile)
      VStack(alignment: .leading, spacing: 2) {
        Text(folder.displayName).font(.title2.weight(.bold)).lineLimit(1)
        Text(MonitoredFolder.abbreviated(folder.url)).font(.callout).foregroundStyle(.secondary)
          .lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 12)
      Toggle("Watching", isOn: Binding(get: { folder.isActive }, set: { model.toggleFolder(folder, active: $0) }))
        .toggleStyle(.switch)
        .help(folder.isActive ? "Pause watching \(folder.displayName)" : "Watch \(folder.displayName) again")
    }
  }

  private func question<Answer: View>(_ label: String, @ViewBuilder answer: () -> Answer) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(label).foregroundStyle(.secondary).frame(width: Self.labelWidth, alignment: .trailing)
      VStack(alignment: .leading, spacing: 6) { answer() }
      Spacer(minLength: 0)
    }
  }

  private func hint(_ text: String, isTrouble: Bool = false) -> some View {
    Text(text).font(.callout).foregroundStyle(isTrouble ? Color.heavier : .secondary).fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - When

  private var choice: MonitoredFolder.Choice { folder.choice }

  @ViewBuilder private var when: some View {
    Picker("When", selection: Binding(get: { choice.when }, set: { set(choice.choosing($0)) })) {
      ForEach(MonitoredFolder.When.allCases, id: \.self) { Text($0.title).tag($0) }
    }
    .labelsHidden()
    .fixedSize()
    HStack(spacing: 8) {
      Toggle("In subfolders too", isOn: Binding(get: { choice.inSubfolders }, set: { set(choice.ticking($0)) }))
        .toggleStyle(.checkbox)
      if choice.inSubfolders, choice.when.choosesWhichSubfolders {
        Picker("Which subfolders", selection: Binding(get: { choice.subfolders }, set: { set(choice.picking($0)) })) {
          Text("all of them").tag(MonitoredFolder.Subfolders.all)
          Text("only those that ask, like \(MonitoredFolder.When.trip)").tag(MonitoredFolder.Subfolders.named)
        }
        .labelsHidden()
        .fixedSize()
        .controlSize(.small)
      }
    }
    hint(choice.hint)
    if let refusal { hint(refusal, isTrouble: true) }
  }

  /// Taken, or said why not beside the question, and left as it was.
  private func set(_ choice: MonitoredFolder.Choice) {
    let changed = folder.with(choice)
    refusal = model.whyNot(folder, becoming: changed)
    guard refusal == nil else { return }
    model.replaceFolder(folder, with: changed)
  }

  // MARK: - Makes

  @ViewBuilder private var makes: some View {
    Picker("Makes", selection: Binding(get: { folder.ruleId }, set: { id in
      model.replaceFolder(folder, with: folder.making(id, backsUp: model.settings.createBackupBeforeOverwrite))
    })) {
      Text("As its name says").tag(AppModel.noPreset)
      Divider()
      // A deleted one keeps its place until another is chosen.
      if model.lacksPreset(folder) { Text("Deleted preset").tag(folder.ruleId) }
      ForEach(model.usablePresets) { Text($0.name).tag($0.id) }
    }
    .labelsHidden()
    .fixedSize()
    if model.lacksPreset(folder) {
      hint("Its preset was deleted: choose what it makes.", isTrouble: true)
    } else if let preset {
      hint(preset.description.isEmpty ? preset.actions.map(PresetChip.text).joined(separator: " · ") : preset.description)
    } else {
      hint("No preset: the words you type decide, like \(WordMark.word(MonitoredFolder.When.word)).")
    }
  }

  private var preset: RulePreset? { model.presets.first { $0.id == folder.ruleId } }

  // MARK: - Goes to

  @ViewBuilder private var goesTo: some View {
    DestinationPicker(
      destination: Binding(get: { folder.destination }, set: { new in
        // As it is now: a folder chosen in a panel comes back after a redraw.
        let now = model.folders.first { $0.id == folder.id } ?? folder
        model.replaceFolder(now, with: now.going(new.mode, to: new.url))
      }),
      fileCount: 1,
      watchedWithBackups: model.settings.createBackupBeforeOverwrite
    )
    if folder.lacksDestination { hint("No folder is chosen for the copies: choose where they go.", isTrouble: true) }
  }

  // MARK: - For example

  private var example: some View {
    let made = folder.asItWorks(backsUp: model.settings.createBackupBeforeOverwrite).example(for: sample, preset: preset)
    return VStack(alignment: .leading, spacing: 5) {
      Text("For example").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        Text(made.name).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
        Text(made.result).font(.callout.weight(.semibold)).foregroundStyle(Color.lighter).lineLimit(2)
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous).fill(Color.primary.opacity(0.05)))
    .accessibilityElement(children: .combine)
  }

  /// The newest file in it whose name asks nothing yet, where there is one:
  /// the example is about a file that is really there.
  nonisolated private static func realFile(in folder: URL) -> String? {
    let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let dated = files.compactMap { url -> (URL, Date)? in
      guard MonitoredFolder.asksNothing(url.lastPathComponent),
            let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
      return (url, values.contentModificationDate ?? .distantPast)
    }
    return dated.max { $0.1 < $1.1 }?.0.lastPathComponent
  }

  // MARK: - Foot

  private var foot: some View {
    HStack {
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
        .buttonStyle(.link)
      Spacer()
      Button("Remove…") { isAsking = true }
        .buttonStyle(.link)
        .foregroundStyle(Color.failure)
    }
    .padding(.horizontal, Metrics.inset + 2)
    .padding(.vertical, 12)
  }
}
