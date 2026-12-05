import SwiftUI
import AppKit

struct MonitoredFoldersView: View {
  @EnvironmentObject private var model: AppModel
  @State private var showAdd = false

  var body: some View {
    Group {
      if model.folders.isEmpty {
        EmptyStateView(icon: "folder.badge.gearshape", title: "No watched folders",
                       message: "Rename a file on the Desktop to clip_mute.mp4, and it is done. Or add a folder, and Forge converts what is dropped into it.",
                       actionTitle: "Watch my Desktop and Downloads for names",
                       action: { model.watchForNames() })
      } else {
        List {
          ForEach(model.folders) { folder in
            FolderRow(folder: folder)
          }
          .onDelete { model.deleteFolders(at: $0) }
        }
      }
    }
    .navigationTitle("Folders")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button { showAdd = true } label: { Label("Add Folder", systemImage: "plus") }
          .disabled(model.usablePresets.isEmpty)
      }
    }
    .sheet(isPresented: $showAdd) { AddFolderSheet() }
  }
}

/// One watched folder as a sentence: folder → preset, what happens, a switch.
private struct FolderRow: View {
  @EnvironmentObject private var model: AppModel
  let folder: MonitoredFolder

  private var preset: RulePreset? { model.presets.first { $0.id == folder.ruleId } }
  @State private var confirmingRemoval = false

  var body: some View {
    HStack(spacing: 14) {
      HStack(spacing: 6) {
        BlockIcon(symbol: "folder.fill", tint: folder.isActive ? .accentColor : .gray, size: 30)
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
        // Without a preset it is the name that says.
        BlockIcon(
          symbol: folder.ruleId == AppModel.noPreset ? "character.cursor.ibeam" : preset?.category.icon ?? "questionmark",
          tint: folder.isActive ? preset?.category.tint ?? .orange : .gray, size: 30
        )
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(folder.arrivalSentence).font(.system(size: Metrics.bodyText, weight: .semibold))
        Text(folder.detail(presetName: model.presetName(for: folder.ruleId)))
          .font(.callout).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer()
      Toggle("", isOn: Binding(
        get: { folder.isActive },
        set: { model.toggleFolder(folder, active: $0) }
      ))
      .toggleStyle(.switch).labelsHidden()
      .help(folder.isActive ? "Stop watching" : "Watch again")
      Menu {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
        converts
        subfolders
        Divider()
        Button("Remove…", role: .destructive) { confirmingRemoval = true }
      } label: { Image(systemName: "ellipsis.circle") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("More")
    }
    .padding(.vertical, 6)
    .contextMenu {
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
      converts
      subfolders
      Button("Remove…", role: .destructive) { confirmingRemoval = true }
    }
    // Deleting a preset asks; so does clearing the history. This went at once.
    .confirmationDialog("Stop watching “\(folder.displayName)”?", isPresented: $confirmingRemoval) {
      Button("Remove", role: .destructive) { remove() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Forge stops converting what arrives in it. The folder and everything in it stay where they are.")
    }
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
            Text("Choose…").tag(UUID?.none)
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
    .frame(width: 460, height: 430)
    .translucentSheet()
    .onAppear { if presetID == nil { presetID = model.presets.first?.id } }
  }

  private func pick(source: Bool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Choose"
    if panel.runModal() == .OK {
      if source { folderURL = panel.url } else { destinationURL = panel.url }
    }
  }
}
