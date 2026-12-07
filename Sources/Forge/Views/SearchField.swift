import SwiftUI

/// What is looked for, over what it is looked for in.
struct SearchField: View {
  let prompt: String
  @Binding var text: String
  /// Off while something covers the screen that has its own ⌘F.
  var takesCommandF = true
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(prompt, text: $text)
        .textFieldStyle(.plain)
        .focused($isFocused)
        .accessibilityLabel(Text(prompt))
        .onExitCommand { text = "" }
      if !text.isEmpty {
        Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).foregroundStyle(.secondary)
          .help("Clear search")
          .accessibilityLabel(Text("Clear search"))
      }
    }
    .padding(.horizontal, 10)
    .frame(height: Metrics.chipHeight)
    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color.accentColor, lineWidth: isFocused ? 2 : 0))
    // ⌘F goes to it.
    .background(
      Button("") { isFocused = true }
        .keyboardShortcut("f")
        .disabled(!takesCommandF)
        .opacity(0)
        .accessibilityHidden(true)
    )
  }
}

/// The top of Presets and of both Store shelves: the search, what narrows it,
/// and how many are shown. It sits above the content and outside whatever the
/// content turns into, so a search that finds nothing never rebuilds or moves
/// the field being typed in.
struct LibraryHeader<Leading: View, Filters: View>: View {
  let prompt: String
  @Binding var search: String
  let count: String
  var takesCommandF = true
  let leading: Leading
  let filters: Filters

  init(prompt: String, search: Binding<String>, count: String, takesCommandF: Bool = true,
       @ViewBuilder leading: () -> Leading, @ViewBuilder filters: () -> Filters) {
    self.prompt = prompt
    _search = search
    self.count = count
    self.takesCommandF = takesCommandF
    self.leading = leading()
    self.filters = filters()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        leading
        SearchField(prompt: prompt, text: $search, takesCommandF: takesCommandF)
          .frame(minWidth: 160, maxWidth: 260)
        Spacer(minLength: 8)
        Text(count)
          .font(.callout)
          .foregroundStyle(.secondary)
          .monospacedDigit()
          .lineLimit(1)
      }
      // On a line of its own, so the field above stays where it is whatever
      // the menus come to say.
      filters
    }
    .padding(.horizontal, Metrics.inset)
    .padding(.top, 14)
    .padding(.bottom, 12)
  }
}

extension LibraryHeader where Leading == EmptyView {
  init(prompt: String, search: Binding<String>, count: String, takesCommandF: Bool = true,
       @ViewBuilder filters: () -> Filters) {
    self.init(prompt: prompt, search: search, count: count, takesCommandF: takesCommandF, leading: { EmptyView() }, filters: filters)
  }
}

extension LibraryHeader where Leading == EmptyView, Filters == EmptyView {
  init(prompt: String, search: Binding<String>, count: String, takesCommandF: Bool = true) {
    self.init(prompt: prompt, search: search, count: count, takesCommandF: takesCommandF, leading: { EmptyView() }, filters: { EmptyView() })
  }
}

/// The grid every card screen lays its cards in.
enum LibraryGrid {
  static let columns = [GridItem(.adaptive(minimum: Metrics.gridMinimum), spacing: Metrics.gridSpacing)]

  /// "40 presets", or "3 of 40 presets" while something narrows them.
  static func count(_ shown: Int, of total: Int, _ noun: String, isNarrowed: Bool) -> String {
    let all = "\(total) \(total == 1 ? noun : noun + "s")"
    return isNarrowed ? "\(shown) of \(all)" : all
  }

  /// The words a search is compared with: trimmed, any case.
  static func matches(_ haystack: [String], _ query: String) -> Bool {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return true }
    return haystack.contains { $0.lowercased().contains(needle) }
  }
}
