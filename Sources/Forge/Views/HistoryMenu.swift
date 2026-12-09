import AppKit
import SwiftUI

/// What can be done about a past moment, most useful first: the same for a
/// file by itself and for files converted together.
///
/// A run and a preset are the same thing said twice, so after Undo comes the
/// action that turns one into the other. The rest run it again, on files
/// chosen now or on the same ones.
struct HistoryMenu: View {
  @EnvironmentObject private var model: AppModel
  /// The newest first, never empty.
  let entries: [ProcessingHistory]

  private var newest: ProcessingHistory { entries[0] }
  private var isOne: Bool { entries.count == 1 }

  var body: some View {
    let undoable = entries.filter(Undo.isPossible)
    if !undoable.isEmpty {
      // ⌘Z, from the Edit menu, puts back the newest; it is shown on that one.
      Button("Undo") { model.undo(undoable) }
        .keyboardShortcut(isOne && model.nextUndo == newest.id ? KeyboardShortcut("z") : nil)
      Divider()
    }
    let redoable = entries.filter(Redo.isPossible)
    if !redoable.isEmpty {
      Button("Redo") { model.redo(redoable) }
      Divider()
    }
    if newest.isRepeatable {
      // Saved at once, and Presets shown: nothing is asked, so no "…".
      Button("Save as preset") { model.savePreset(from: newest) }

      Button("Run on other files…") {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Run the same steps on these."
        if panel.runModal() == .OK { model.reapply(newest, to: panel.urls) }
      }

      // The originals may have moved, been renamed, or been replaced in place
      // by this very conversion. What is gone is said out loud rather than
      // silently dropped, and what is here still goes through the ordinary
      // confirmation before anything is replaced.
      // A dropped folder's files are run again as the folder, below: as a
      // list they would lose their subfolders, and each its own steps.
      if isOne || newest.folder == nil {
        Button(isOne ? "Run again on the same file…" : "Run again on the same files…") { model.rerun(entries) }
          .disabled(!entries.contains { FileManager.default.fileExists(atPath: $0.fileURL.path) })
      }
    }

    // Outside the check above: a folder run only by its words records no
    // steps of its own, and is planned again from its folders' names.
    if let folder = newest.folder {
      Button("Run again on “\(folder.root.lastPathComponent)”…") { model.runAgain([newest]) }
        .disabled(!FileManager.default.fileExists(atPath: folder.root.path))
    }

    if newest.isRepeatable || newest.folder != nil {
      Divider()
    }

    if isOne {
      ForEach(newest.outputs, id: \.self) { output in
        Button("Show \(output.lastPathComponent) in Finder") {
          NSWorkspace.shared.activateFileViewerSelecting([output])
        }
        .disabled(!FileManager.default.fileExists(atPath: output.path))
      }
    }

    Button(isOne ? "Show the original in Finder" : "Show the originals in Finder") {
      NSWorkspace.shared.activateFileViewerSelecting(entries.map(\.fileURL))
    }
    .disabled(!entries.contains { FileManager.default.fileExists(atPath: $0.fileURL.path) })
  }
}
