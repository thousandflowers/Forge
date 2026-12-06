import SwiftUI

/// The files on the Convert screen: one row each, selectable, sortable, and
/// each one removable by itself.
struct ConvertFileTable<RowMenu: View>: View {
  @ObservedObject var vm: BatchViewModel
  let rows: [ProcessableFile]
  @Binding var selection: Set<ProcessableFile.ID>
  @Binding var sortOrder: [KeyPathComparator<ProcessableFile>]
  /// Take rows off the list; the files stay where they are.
  let remove: (Set<UUID>) -> Void
  /// Under the preset editor: ⌫ there is the editor's, never this list's.
  var isCovered = false
  /// Stop one file of the running batch.
  let stop: (ProcessableFile) -> Void
  @ViewBuilder let menu: (Set<UUID>) -> RowMenu

  var body: some View {
    // Widths chosen so every column, Status included, is whole at the window's
    // default size.
    Table(rows, selection: $selection, sortOrder: $sortOrder) {
      TableColumn("File", value: \.fileName) { file in nameCell(file) }
        .width(min: 160, ideal: 280)
      TableColumn("Type", value: \.kindName) { file in
        Text(file.kindName).foregroundStyle(.secondary).lineLimit(1).help(file.kindName)
      }
      .width(min: 80, ideal: 130)
      TableColumn("Size", value: \.fileSize) { file in
        Text(file.fileSize.sizeText)
          .foregroundStyle(.secondary).monospacedDigit()
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      .width(min: 64, ideal: 80)
      TableColumn("Dimensions") { file in
        Text(file.dimensions.map { "\($0.width) × \($0.height)" } ?? "—").foregroundStyle(.secondary).monospacedDigit()
      }
      .width(min: 80, ideal: 100)
      TableColumn("Status") { file in statusCell(file) }
        .width(min: 120, ideal: 150)
      TableColumn("") { file in
        IconButton("xmark.circle.fill", help: "Remove \(file.fileName) from the list") { remove([file.id]) }
      }
      .width(Metrics.hitTarget + 4)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: false))
    .onDeleteCommand { if !isCovered { remove(selection) } }
    .contextMenu(forSelectionType: ProcessableFile.ID.self) { ids in menu(ids) }
  }

  /// The sentence for a file that failed or was left alone, if there is one.
  private func failureReason(_ file: ProcessableFile) -> String? {
    guard let status = vm.statusMap[file.id], status == .failed || status == .skipped else { return nil }
    return vm.failures[file.id]
  }

  private func nameCell(_ file: ProcessableFile) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 8) {
        FileThumb(file: file)
        Text(file.fileName)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(file.fileName)
      }
      // Why it failed, whole, under the file it is about (#65): cut off in
      // the Status column it was the part of the sentence nobody saw.
      if let reason = failureReason(file) {
        Text(reason)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
          .padding(.leading, Metrics.thumbnail + 8)
      }
    }
    .frame(minHeight: Metrics.thumbnail + 4)
  }

  private func statusCell(_ file: ProcessableFile) -> some View {
    // Nothing until there is something to say: a list that has not been
    // converted is not a list of pending files.
    let status = vm.statusMap[file.id]
    return HStack(spacing: 6) {
      if status == .processing, let fraction = vm.fileProgress[file.id] {
        ProgressView(value: fraction).progressViewStyle(.linear).frame(maxWidth: 120)
          .accessibilityLabel("Converting \(file.fileName)")
      } else if let status {
        status.label
      }
      // One file taking too long is a file, not a batch.
      // Only for a file in this batch: rows left out of it are not stopped.
      if vm.isProcessing, vm.isInFlight(file.id) {
        IconButton("stop.circle.fill", help: "Stop converting \(file.fileName)") { stop(file) }
      }
    }
  }
}

/// A file as a small picture: the picture itself for images and films, the
/// kind's icon for the rest. A page of text this small is a white square.
struct FileThumb: View {
  let file: ProcessableFile
  var size: CGFloat = Metrics.thumbnail

  /// The kinds whose own picture says more than an icon would.
  private static let pictured: Set<ConvertKind> = [.image, .video]

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.token, style: .continuous)
    let kind = file.convertKind
    SwiftUI.Group {
      if let kind, Self.pictured.contains(kind) {
        PreviewImage(url: file.url, maxPixels: Int(size * 2.5))
      } else {
        Image(systemName: kind?.icon ?? "doc")
          .font(.system(size: size * 0.5, weight: .medium))
          .foregroundStyle(.white)
          .frame(width: size, height: size)
          .background((kind?.presetCategory.tint ?? .gray).gradient)
      }
    }
    .frame(width: size, height: size)
    .clipShape(shape)
    // A white picture on a white list has no edge of its own.
    .overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
    .accessibilityHidden(true)
  }
}
