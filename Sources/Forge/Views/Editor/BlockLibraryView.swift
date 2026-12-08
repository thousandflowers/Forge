import SwiftUI

/// Every block that can be added: click a row, or drag it onto the canvas.
/// The search at the top, the groups under it as a grid of buttons that narrow
/// the list, and the list itself, grouped and coloured by group.
struct BlockLibraryView: View {
  @Binding var search: String
  let entries: [LibraryEntry]
  let available: (LibraryEntry) -> Bool
  let add: (LibraryEntry) -> Void
  /// The group the list is narrowed to, or nil for all of them.
  @State private var group: LibraryEntry.Group?

  private static let rowIcon: CGFloat = 20
  private static let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

  /// The groups this kind of preset has anything in.
  private var groups: [LibraryEntry.Group] {
    LibraryEntry.Group.allCases.filter { group in entries.contains { $0.group == group } }
  }

  private var shown: [LibraryEntry] {
    entries.filter { group == nil || $0.group == group }
  }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        // ⌘F reaches it, Esc empties it.
        SearchField(prompt: "Search blocks", text: $search)
        groupGrid
      }
      .padding(14)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(LibraryEntry.Group.allCases, id: \.self) { group in
            let inGroup = shown.filter { $0.group == group }
            if !inGroup.isEmpty {
              VStack(alignment: .leading, spacing: 2) {
                Text(group.rawValue)
                  .font(.callout.weight(.semibold))
                  .foregroundStyle(.secondary)
                  .padding(.horizontal, 6)
                  .padding(.bottom, 2)
                  .accessibilityAddTraits(.isHeader)
                ForEach(inGroup) { entry in row(entry) }
              }
            }
          }
          if shown.isEmpty {
            Text(search.isEmpty ? "Nothing in this group for this kind of file." : "No block matches “\(search)”.")
              .font(.callout)
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity)
              .padding(.top, 20)
          }
        }
        .padding(14)
      }
    }
    .frame(width: 300)
    .background(Surface.fill)
    // A kind with fewer groups can leave the chosen one empty and out of reach.
    .onChange(of: groups) { now in if let chosen = group, !now.contains(chosen) { group = nil } }
  }

  /// The groups as a grid of buttons: one narrows the list to it, clicked
  /// again it shows everything.
  private var groupGrid: some View {
    LazyVGrid(columns: Self.columns, spacing: 6) {
      ForEach(groups, id: \.self) { item in
        let isChosen = group == item
        Button { group = isChosen ? nil : item } label: {
          HStack(spacing: 6) {
            // All one grey: here a colour told apart nothing the name does not.
            // The blocks below keep theirs, as on the canvas.
            Image(systemName: item.symbol)
              .foregroundStyle(.secondary)
              .frame(width: 16)
              .accessibilityHidden(true)
            Text(item.rawValue).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
          }
          .font(.callout)
          .padding(.horizontal, 8)
          .frame(height: 28)
          .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .fill(isChosen ? Color.accentColor.opacity(0.16) : Surface.fill))
          .contentShape(Rectangle())
        }
        .buttonStyle(PressedRowStyle())
        .help(isChosen ? "Show every group" : "Show only \(item.rawValue)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
      }
    }
  }

  /// One block in the library: coloured icon and name; what it does is in
  /// the tooltip. The whole row is a button, and the whole row drags onto the
  /// canvas.
  private func row(_ entry: LibraryEntry) -> some View {
    let usable = available(entry)
    return Button { add(entry) } label: {
      HStack(spacing: 8) {
        BlockIcon(symbol: entry.symbol, tint: usable ? entry.group.color : .gray, size: Self.rowIcon)
        Text(entry.title).font(.system(size: Metrics.bodyText))
        Spacer(minLength: 4)
        if !usable {
          Image(systemName: "checkmark").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 6)
      .frame(height: 30)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
    .buttonStyle(PressedRowStyle(isLit: usable))
    .disabled(!usable)
    .opacity(usable ? 1 : 0.55)
    .onDrag { NSItemProvider(object: entry.id as NSString) }
    .help(usable ? "\(entry.summary) — click, or drag onto the canvas" : "Already on the canvas")
    .accessibilityLabel(Text("Add \(entry.title)"))
  }
}

/// A library row or group button: lit faintly under the pointer, darker while
/// pressed.
private struct PressedRowStyle: ButtonStyle {
  var isLit = true

  func makeBody(configuration: Configuration) -> some View {
    PressedRow(configuration: configuration, isLit: isLit)
  }

  private struct PressedRow: View {
    let configuration: ButtonStyleConfiguration
    let isLit: Bool
    @State private var isUnder = false

    var body: some View {
      configuration.label
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
          .fill(Color.primary.opacity(!isLit ? 0 : configuration.isPressed ? 0.12 : isUnder ? 0.06 : 0)))
        .onHover { isUnder = $0 }
    }
  }
}
