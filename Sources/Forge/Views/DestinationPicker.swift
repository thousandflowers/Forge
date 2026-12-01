import SwiftUI
import AppKit

/// Where converted files go, as Quick convert and the maker both ask it.
struct DestinationPicker: View {
  @Binding var mode: DestinationMode
  @Binding var url: URL?
  let fileCount: Int

  var body: some View {
    FlowLayout(spacing: 6) {
      ForEach(DestinationMode.allCases, id: \.self) { option in
        Chip(title(option), selected: mode == option) { choose(option) }
      }
      if mode != .overwrite {
        Button { pickFolder() } label: {
          Label(url.map(MonitoredFolder.abbreviated) ?? (mode == .copyTo ? Self.beside(fileCount) : "Choose a folder…"), systemImage: "folder")
            .lineLimit(1)
            .truncationMode(.middle)
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 5)
      }
    }
  }

  private func title(_ option: DestinationMode) -> String {
    option == .overwrite && fileCount > 1 ? "Replace the originals" : option.displayName
  }

  /// Where a copy goes when nowhere was said.
  static func beside(_ count: Int) -> String { count > 1 ? "Beside the originals" : "Beside the original" }

  /// Move to… is a question until a folder answers it. Copy to… has an answer
  /// already, beside the original, and asks only when pressed a second time.
  private func choose(_ option: DestinationMode) {
    let wasOn = mode == option
    mode = option
    if option != .overwrite, wasOn || (url == nil && option == .moveTo) { pickFolder() }
  }

  private func pickFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Choose"
    if panel.runModal() == .OK { url = panel.url }
  }
}
