import SwiftUI
import AppKit

struct MonitoredFoldersView: View {
  @EnvironmentObject private var model: AppModel
  @State private var showAdd = false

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
          secondaryTitle: canAdd ? "Add folder…" : nil,
          secondaryAction: canAdd ? { showAdd = true } : nil
        )
      } else {
        List {
          ForEach(model.folders) { folder in
            FolderRow(folder: folder)
          }
          .onDelete { model.deleteFolders(at: $0) }
        }
      }
    }
    .navigationTitle(model.editorTitle ?? "Folders")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button { showAdd = true } label: { Label("Add folder…", systemImage: "plus") }
          .labelStyle(.titleAndIcon)
          .disabled(!canAdd)
      }
    }
    .sheet(isPresented: $showAdd) { AddFolderSheet() }
  }

  /// A folder is watched for a preset: with none turned on there is nothing to tie it to.
  private var canAdd: Bool { !model.usablePresets.isEmpty }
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
  /// Where a folder's copies go, chosen after it was added. Through the switch,
  /// which writes the folders down and has the watcher begin again: it was
  /// told where to put things when it began.
  func setDestination(_ folder: MonitoredFolder, to destination: URL) {
    guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
    var changed = folders[index]
    changed.destinationURL = destination
    folders[index] = changed
    toggleFolder(changed, active: false)
    if folder.isActive { toggleFolder(changed, active: true) }
  }
}

/// A folder, one picked in an Open panel, or nil if none was.
@MainActor
fileprivate func chooseFolder(prompt: String = "Choose") -> URL? {
  let panel = NSOpenPanel()
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.allowsMultipleSelection = false
  panel.prompt = prompt
  return panel.runModal() == .OK ? panel.url : nil
}

/// One watched folder as a sentence: where, what happens, a switch, and ⋯.
private struct FolderRow: View {
  @EnvironmentObject private var model: AppModel
  let folder: MonitoredFolder
  @State private var confirmingRemoval = false

  private var isBroken: Bool { folder.lacksDestination }
  /// Its preset was deleted: it still watches, and converts nothing.
  private var lacksPreset: Bool {
    folder.ruleId != AppModel.noPreset && !model.presets.contains { $0.id == folder.ruleId }
  }
  private var needsCare: Bool { isBroken || lacksPreset }
  private var detail: String { folder.detail(presetName: model.presetName(for: folder.ruleId)) }

  var body: some View {
    ListRow(title: folder.arrivalSentence, detail: detail, detailColor: needsCare ? .heavier : .secondary) {
      BlockIcon(symbol: needsCare ? "exclamationmark.triangle.fill" : "folder.fill",
                tint: needsCare ? .heavier : folder.isActive ? .accentColor : .gray,
                size: Metrics.thumbnail)
        .accessibilityHidden(true)
    } trailing: {
      if isBroken {
        Button("Choose folder…", action: chooseDestination)
          .controlSize(.small)
          .help(detail)
      }
      Toggle("Watch \(folder.displayName)", isOn: Binding(
        get: { folder.isActive },
        set: { model.toggleFolder(folder, active: $0) }
      ))
      .toggleStyle(.switch).labelsHidden().controlSize(.small)
      .help(folder.isActive ? "Pause watching \(folder.displayName)" : "Watch \(folder.displayName) again")
      MoreMenu(for: folder.displayName) { menu }
    }
    .contextMenu { menu }
    // Deleting a preset asks; so does clearing the history. This went at once.
    .confirmationDialog("Remove “\(folder.displayName)” from Folders?", isPresented: $confirmingRemoval) {
      Button("Remove", role: .destructive) { remove() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Forge stops converting what arrives in it. The folder and everything in it stay where they are.")
    }
  }

  /// The same in the ⋯ and on a right-click.
  @ViewBuilder
  private var menu: some View {
    if isBroken {
      Button("Choose folder…", action: chooseDestination)
    }
    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
    converts
    subfolders
    Divider()
    Button("Remove…", role: .destructive) { confirmingRemoval = true }
  }

  /// Whatever arrives, or only what asks: each of the two things that can
  /// ask has a tick of its own.
  private var converts: some View {
    Menu("Converts") {
      Toggle(MonitoredFolder.Converts.everything.title, isOn: Binding(
        get: { folder.converts.isEmpty },
        set: { model.setConverts(folder, folder.converts.settingEverything($0)) }
      ))
      ForEach(MonitoredFolder.Converts.choices, id: \.self) { choice in
        Toggle(choice.title, isOn: Binding(
          get: { folder.converts.contains(choice) },
          set: { _ in model.setConverts(folder, folder.converts.toggled(choice)) }
        ))
      }
    }
  }

  /// For any folder, the Desktop and Downloads among them, while it is watched.
  private var subfolders: some View {
    Picker("Subfolders", selection: Binding(
      get: { folder.subfolders },
      set: { model.setSubfolders(folder, $0) }
    )) {
      ForEach(MonitoredFolder.Subfolders.allCases, id: \.self) { Text($0.title).tag($0) }
    }
  }

  private func chooseDestination() {
    guard let destination = chooseFolder() else { return }
    model.setDestination(folder, to: destination)
  }

  private func remove() {
    guard let index = model.folders.firstIndex(where: { $0.id == folder.id }) else { return }
    model.deleteFolders(at: IndexSet(integer: index))
  }
}

private struct AddFolderSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var folderURL: URL?
  @State private var presetID: UUID?
  @State private var mode: DestinationMode = .copyTo
  @State private var destinationURL: URL?
  @State private var subfolders: MonitoredFolder.Subfolders = .none
  @State private var converts: MonitoredFolder.Converts = .everything

  private var canAdd: Bool {
    folderURL != nil && presetID != nil && (mode == .overwrite || destinationURL != nil)
  }

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section("Folder to watch") {
          Button { pick(source: true) } label: {
            Label(folderURL?.path ?? "Choose folder…", systemImage: "folder").lineLimit(1)
          }
          Picker(selection: $subfolders) {
            ForEach(MonitoredFolder.Subfolders.allCases, id: \.self) { Text($0.title).tag($0) }
          } label: {
            Text("Subfolders")
            Text(subfolders.explanation)
          }
        }
        Section {
          Toggle(MonitoredFolder.Converts.everything.title, isOn: Binding(
            get: { converts.isEmpty },
            set: { converts = converts.settingEverything($0) }
          ))
          ForEach(MonitoredFolder.Converts.choices, id: \.self) { choice in
            Toggle(choice.title, isOn: Binding(
              get: { converts.contains(choice) },
              set: { _ in converts = converts.toggled(choice) }
            ))
          }
        } header: {
          Text("Converts")
        } footer: {
          Text(converts.explanation)
        }
        Section("Apply") {
          Picker("Preset", selection: $presetID) {
            Text("Choose a preset").tag(UUID?.none)
            ForEach(model.usablePresets) { Text($0.name).tag(Optional($0.id)) }
          }
          Picker("Destination", selection: $mode) {
            ForEach(DestinationMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
          }
          if mode != .overwrite {
            Button { pick(source: false) } label: {
              Label(destinationURL?.path ?? "Choose destination…", systemImage: "tray.and.arrow.down").lineLimit(1)
            }
          }
        }
      }
      .formStyle(.grouped)
      // As tall as what it holds: at a fixed height it scrolled inside the sheet.
      .scrollDisabled(true)
      .fixedSize(horizontal: false, vertical: true)
      // Each brings the other with it, as it does for a folder already watched.
      .onChange(of: converts) { subfolders = $0.subfolders(from: subfolders) }
      .onChange(of: subfolders) { converts = $0.converts(from: converts) }
      // One ground, with the buttons under it.
      .scrollContentBackground(.hidden)
      Divider()
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Add") {
          if let folderURL, let presetID {
            model.addFolder(
              url: folderURL,
              presetID: presetID,
              mode: mode,
              destination: destinationURL,
              subfolders: subfolders,
              converts: converts
            )
          }
          dismiss()
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canAdd)
        .keyboardShortcut(.defaultAction)
      }
      .padding()
    }
    .frame(width: 460)
    .fixedSize(horizontal: false, vertical: true)
    .translucentSheet()
    // One that is on offer: the first preset may be turned off, and is not in the list.
    .onAppear { if presetID == nil { presetID = model.usablePresets.first?.id } }
  }

  private func pick(source: Bool) {
    guard let url = chooseFolder() else { return }
    if source { folderURL = url } else { destinationURL = url }
  }
}
