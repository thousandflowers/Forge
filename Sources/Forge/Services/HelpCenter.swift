import AppKit
import UniformTypeIdentifiers

/// The list of words, shown for a file whose name asked for it.
@MainActor
final class HelpCenter: ObservableObject {
  struct Asked: Equatable {
    /// The file that asked, under the name it has again.
    let file: URL?
    /// What kind it is: the words shown are the ones for that.
    let kind: ConvertKind?
  }

  @Published private(set) var current: Asked?
  private let shows: Bool

  /// - Parameter shows: off in tests, where there is no screen to show it on.
  init(shows: Bool = true) { self.shows = shows }

  func show(for file: URL?) {
    let type = file.flatMap { UTType(filenameExtension: $0.pathExtension) }
    current = Asked(file: file, kind: type.flatMap(ConvertKind.init(fileType:)))
  }

  func dismiss() { current = nil }
}
