import Foundation

/// The last folders chosen for converted files to go to, the newest first:
/// offered again under "Goes to", as the Save panel offers its own.
struct RecentFolders: Equatable, Sendable {
  /// More than this and the menu is a list to read, not a choice.
  static let most = 3
  private static let key = "ForgeRecentFolders"

  private(set) var urls: [URL] = []

  /// Chosen again: first, and only once.
  func adding(_ url: URL) -> RecentFolders {
    let folder = url.standardizedFileURL
    return RecentFolders(urls: Array(([folder] + urls.filter { $0.path != folder.path }).prefix(Self.most)))
  }

  /// Those still there: one deleted or on a disk that is gone is not offered.
  var existing: [URL] {
    urls.filter { url in
      var isFolder: ObjCBool = false
      return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }
  }

  static func load(from defaults: UserDefaults = .standard) -> RecentFolders {
    let paths = defaults.stringArray(forKey: key) ?? []
    return RecentFolders(urls: Array(paths.prefix(most).map { URL(fileURLWithPath: $0).standardizedFileURL }))
  }

  func save(to defaults: UserDefaults = .standard) {
    defaults.set(urls.map(\.path), forKey: Self.key)
  }
}
