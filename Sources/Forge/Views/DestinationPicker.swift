import SwiftUI
import AppKit

/// Where converted files go, as Quick convert and the maker both ask it.
///
/// One pop-up, as the Save panel's "Where:": next to the file, in its place,
/// one of the last folders chosen, or another. Beside it, one line says what
/// that means for the originals; in a folder, whether they are kept or
/// removed, so every mode there is stays one choice away.
struct DestinationPicker: View {
  @Binding var mode: DestinationMode
  @Binding var url: URL?
  let fileCount: Int
  /// A file to name the places by, where there is one.
  var sampleName: String? = nil
  var sampleExtension: String? = nil

  @State private var recent = RecentFolders.load()

  enum Place: Hashable { case beside, replace, folder(URL), choose }

  private var place: Place {
    switch mode {
    case .overwrite: return .replace
    case .copyTo, .moveTo:
      guard let url else { return .beside }
      // The same folder however its address was written.
      return .folder(folders.first { $0.path == url.path } ?? url)
    }
  }

  /// The one chosen first, where it is not one of the last ones; then those.
  private var folders: [URL] {
    let offered = recent.existing
    guard let url, !offered.contains(where: { $0.path == url.path }) else { return offered }
    return [url] + offered
  }

  var body: some View {
    HStack(spacing: 12) {
      Picker("Goes to", selection: Binding(get: { place }, set: choose)) {
        Label(Self.besideTitle(count: fileCount, sample: sampleName), systemImage: "folder").tag(Place.beside)
        Label(Self.replaceTitle(count: fileCount, sample: sampleName), systemImage: "arrow.triangle.2.circlepath").tag(Place.replace)
        if !folders.isEmpty {
          Divider()
          ForEach(folders, id: \.self) { folder in
            Label(FileManager.default.displayName(atPath: folder.path), systemImage: "folder").tag(Place.folder(folder))
          }
        }
        Divider()
        Label("Choose folder…", systemImage: "folder.badge.plus").tag(Place.choose)
      }
      .labelsHidden()
      .fixedSize()
      .help(url.map(\.path) ?? "")
      if url != nil, mode != .overwrite {
        Picker("The originals", selection: Binding(get: { mode == .moveTo }, set: { mode = $0 ? .moveTo : .copyTo })) {
          Text("Keep the originals").tag(false)
          Text("Remove the originals").tag(true)
        }
        .labelsHidden()
        .fixedSize()
        .help("Copy into the folder and keep the originals, or move into it and remove them")
      } else {
        Text(consequence)
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
      }
    }
  }

  /// Where a copy goes when nowhere was said, named by the file where there is one.
  static func besideTitle(count: Int, sample: String?) -> String {
    if count == 1, let sample { return "Next to \(sample)" }
    return beside(count)
  }

  static func replaceTitle(count: Int, sample: String?) -> String {
    if count == 1, let sample { return "Replace \(sample)" }
    return count > 1 ? "Replace the originals" : DestinationMode.overwrite.displayName
  }

  /// Where a copy goes when nowhere was said.
  static func beside(_ count: Int) -> String { count > 1 ? "Next to the originals" : "Next to the original" }

  /// What the choice means for the originals.
  private var consequence: String {
    let isOne = fileCount == 1
    switch place {
    case .replace: return "You're asked before anything is replaced."
    case .beside, .folder, .choose: return isOne ? "The original stays as it is." : "The originals stay as they are."
    }
  }

  /// Picking a place. Another folder is asked for; cancelled, the place is
  /// what it was, Replace included.
  private func choose(_ new: Place) {
    switch new {
    case .beside:
      mode = .copyTo
      url = nil
    case .replace:
      mode = .overwrite
    case .folder(let folder):
      take(folder)
    case .choose:
      // After this update: a panel run from inside one holds it open.
      DispatchQueue.main.async { if let chosen = pickFolder() { take(chosen) } }
    }
  }

  /// Into this folder, and offered first from now on.
  private func take(_ folder: URL) {
    if mode == .overwrite { mode = .copyTo }
    url = folder
    recent = recent.adding(folder)
    recent.save()
  }

  private func pickFolder() -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Choose"
    guard panel.runModal() == .OK else { return nil }
    return panel.url
  }
}
