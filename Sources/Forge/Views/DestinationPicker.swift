import SwiftUI
import AppKit

/// Where converted files go, as Quick convert and the maker both ask it.
///
/// One pop-up, as the Save panel's "Where:": next to the file, in its place,
/// one of the last folders chosen, or another. Beside it, one line says what
/// that means for the originals; in a folder, whether they are kept or
/// removed, so every mode there is stays one choice away.
struct DestinationPicker: View {
  /// Where copies go and what becomes of the originals, changed together:
  /// set one after the other, each from what was there before, the second
  /// undid the first.
  @Binding var destination: Destination
  let fileCount: Int
  /// A file to name the places by, where there is one.
  var sampleName: String? = nil
  var sampleExtension: String? = nil
  /// In a watched folder, whether Backups keeps what it replaces; nil where
  /// files are converted once, and asked about. There the line goes under it.
  var watchedWithBackups: Bool? = nil

  /// The last folders chosen, looked for on the disk when shown, not at
  /// every redraw.
  @State private var recent = RecentFolders.load()
  @State private var offered: [URL] = []

  struct Destination: Equatable {
    var mode: DestinationMode
    var url: URL?
  }

  enum Place: Hashable { case beside, replace, folder(URL), choose }

  /// Two bindings kept apart by whoever owns them: each set goes straight to
  /// the value, so one after the other is safe.
  init(mode: Binding<DestinationMode>, url: Binding<URL?>, fileCount: Int, sampleName: String? = nil, sampleExtension: String? = nil) {
    self.init(
      destination: Binding(get: { Destination(mode: mode.wrappedValue, url: url.wrappedValue) },
                           set: { mode.wrappedValue = $0.mode; url.wrappedValue = $0.url }),
      fileCount: fileCount, sampleName: sampleName, sampleExtension: sampleExtension
    )
  }

  init(destination: Binding<Destination>, fileCount: Int, sampleName: String? = nil, sampleExtension: String? = nil, watchedWithBackups: Bool? = nil) {
    _destination = destination
    self.fileCount = fileCount
    self.sampleName = sampleName
    self.sampleExtension = sampleExtension
    self.watchedWithBackups = watchedWithBackups
  }

  private var mode: DestinationMode { destination.mode }
  private var url: URL? { destination.url }

  private var place: Place {
    let place = Self.place(of: destination)
    // The same folder however its address was written.
    guard case .folder(let url) = place else { return place }
    return .folder(folders.first { $0.path == url.path } ?? url)
  }

  /// What the pop-up shows for where things go.
  static func place(of destination: Destination) -> Place {
    switch destination.mode {
    case .overwrite: return .replace
    case .copyTo, .moveTo: return destination.url.map(Place.folder) ?? .beside
    }
  }

  /// Where a place picked leaves both: next to it keeps the originals, a
  /// folder keeps or removes them as before, Replace keeps the folder for later.
  static func picked(_ place: Place, from now: Destination) -> Destination {
    switch place {
    case .beside: return Destination(mode: .copyTo, url: nil)
    case .replace: return Destination(mode: .overwrite, url: now.url)
    case .folder(let folder): return Destination(mode: now.mode == .overwrite ? .copyTo : now.mode, url: folder)
    case .choose: return now
    }
  }

  /// The same folder, keeping the originals or removing them.
  static func removing(_ removes: Bool, from now: Destination) -> Destination {
    Destination(mode: removes ? .moveTo : .copyTo, url: now.url)
  }

  /// The one chosen first, where it is not one of the last ones; then those.
  private var folders: [URL] {
    guard let url, !offered.contains(where: { $0.path == url.path }) else { return offered }
    return [url] + offered
  }

  var body: some View {
    let layout = watchedWithBackups == nil
      ? AnyLayout(HStackLayout(spacing: 12))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
    layout {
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
        Picker("The originals", selection: Binding(get: { mode == .moveTo }, set: { destination = Self.removing($0, from: destination) })) {
          Text("Keep the originals").tag(false)
          Text("Remove the originals").tag(true)
        }
        .labelsHidden()
        .fixedSize()
        .help("Copy into the folder and keep the originals, or move into it and remove them")
      } else {
        Text(Self.consequence(of: place, count: fileCount, watchedWithBackups: watchedWithBackups))
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(watchedWithBackups == nil ? 1 : 2)
          .truncationMode(.tail)
      }
    }
    .task(id: recent) { await lookForFolders() }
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

  /// What the choice means for the originals. Asked once, a replace is
  /// confirmed; in a watched folder nobody is there to ask.
  static func consequence(of place: Place, count: Int, watchedWithBackups: Bool?) -> String {
    switch (place, watchedWithBackups) {
    case (.replace, nil): return "You're asked before anything is replaced."
    case (.replace, true?): return "Replaced as files arrive; the original goes to Backups."
    case (.replace, false?): return "Replaced as files arrive; the original is not kept."
    default: return count == 1 ? "The original stays as it is." : "The originals stay as they are."
    }
  }

  /// Picking a place. Another folder is asked for; cancelled, the place is
  /// what it was, Replace included.
  private func choose(_ new: Place) {
    switch new {
    case .beside, .replace:
      destination = Self.picked(new, from: destination)
    case .folder(let folder):
      take(folder)
    case .choose:
      // After this update: a panel run from inside one holds it open.
      DispatchQueue.main.async { if let chosen = pickFolder() { take(chosen) } }
    }
  }

  /// Into this folder, and offered first from now on.
  private func take(_ folder: URL) {
    destination = Self.picked(.folder(folder), from: destination)
    recent = recent.adding(folder)
    recent.save()
  }

  /// Which of the last folders are still there, asked of the disk away from
  /// the window: one on a server that is gone can take seconds to say.
  private func lookForFolders() async {
    let recent = recent
    offered = await Task.detached(priority: .userInitiated) { recent.existing }.value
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
