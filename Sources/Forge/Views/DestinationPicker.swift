import SwiftUI
import AppKit

/// Where converted files go, as Quick convert and the maker both ask it.
///
/// Three places, as segments, so what is chosen is plain at a glance; a
/// sentence under them says what that means for these files. Copying into a
/// folder and moving into it are both "Another folder", told apart beside the
/// folder: every mode there is stays one press away.
struct DestinationPicker: View {
  @Binding var mode: DestinationMode
  @Binding var url: URL?
  let fileCount: Int
  /// A file to build the example from, and what it would come out as.
  var sampleName: String? = nil
  var sampleExtension: String? = nil

  /// The folder panel is up: the segment says "Another folder" meanwhile.
  @State private var isChoosing = false

  enum Place: CaseIterable { case beside, replace, folder }

  private var place: Place {
    if isChoosing { return .folder }
    switch mode {
    case .overwrite: return .replace
    case .moveTo: return .folder
    case .copyTo: return url == nil ? .beside : .folder
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker("Goes to", selection: Binding(get: { place }, set: choose)) {
        ForEach(Place.allCases, id: \.self) { Text(title($0)).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      if place == .folder { folderRow }
      Text(example)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var folderRow: some View {
    HStack(spacing: 10) {
      if let url {
        let path = MonitoredFolder.abbreviated(url)
        Label(path, systemImage: "folder")
          .lineLimit(1)
          .truncationMode(.middle)
          .help(url.path)
        Button("Change…") { pickFolder() }
      } else {
        Button { pickFolder() } label: { Label("Choose folder…", systemImage: "folder") }
      }
      Spacer(minLength: 8)
      Picker("The originals", selection: Binding(get: { mode == .moveTo }, set: { mode = $0 ? .moveTo : .copyTo })) {
        Text("Keep the originals").tag(false)
        Text("Remove the originals").tag(true)
      }
      .labelsHidden()
      .fixedSize()
      .help("Copy into the folder and keep the originals, or move into it and remove them")
    }
  }

  private func title(_ place: Place) -> String {
    switch place {
    case .beside: return Self.beside(fileCount)
    case .replace: return fileCount > 1 ? "Replace the originals" : DestinationMode.overwrite.displayName
    case .folder: return "Another folder"
    }
  }

  /// Where a copy goes when nowhere was said.
  static func beside(_ count: Int) -> String { count > 1 ? "Beside the originals" : "Beside the original" }

  /// What the choice means, with one of the files where there is one.
  private var example: String {
    let isOne = fileCount == 1
    switch place {
    case .beside:
      let what = arrow.map { "\($0), in the same folder." } ?? (sampleName.map { "Next to \($0), in the same folder." } ?? "In the same folder.")
      return what + (isOne ? " The original stays as it is." : " The originals stay as they are.")
    case .replace:
      let what = arrow.map { "\($0), in place of " + (isOne ? "the original." : "the originals.") }
        ?? (isOne ? "The converted file takes the place of the original." : "Each converted file takes the place of its original.")
      return what + " You're asked before anything is replaced."
    case .folder:
      guard let url else { return "Choose a folder for \(isOne ? "it" : "them") to go to." }
      let into = "Into \(MonitoredFolder.abbreviated(url))."
      guard mode == .moveTo else { return into + (isOne ? " The original stays where it is." : " The originals stay where they are.") }
      return into + (isOne ? " The original is removed once it is converted." : " The originals are removed once each is converted.")
    }
  }

  /// "photo.heic → photo.jpg", where the new extension is known and differs.
  private var arrow: String? {
    guard let sampleName, let sampleExtension else { return nil }
    let source = sampleName as NSString
    guard sampleExtension.lowercased() != source.pathExtension.lowercased() else { return nil }
    return "\(sampleName) → \(source.deletingPathExtension).\(sampleExtension)"
  }

  /// Picking a place. Another folder with no folder yet asks for one; cancelled,
  /// it is beside the originals as before.
  private func choose(_ new: Place) {
    switch new {
    case .beside:
      mode = .copyTo
      url = nil
    case .replace:
      mode = .overwrite
    case .folder:
      guard url == nil else {
        if mode == .overwrite { mode = .copyTo }
        return
      }
      let before = mode
      if mode == .overwrite { mode = .copyTo }
      isChoosing = true
      // After this update: a panel run from inside one holds it open.
      DispatchQueue.main.async {
        // Cancelled: where it was before, Replace included.
        if !pickFolder() { mode = before }
        isChoosing = false
      }
    }
  }

  @discardableResult
  private func pickFolder() -> Bool {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Choose"
    guard panel.runModal() == .OK, let chosen = panel.url else { return false }
    url = chosen
    return true
  }
}
