import SwiftUI

struct ContentView: View {
  @EnvironmentObject private var model: AppModel
  let batch: BatchViewModel
  @Environment(\.openWindow) private var openWindow
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    NavigationSplitView {
      Sidebar(section: $model.section, batch: batch)
      // Said from inside the sidebar, or the button stays.
      .modifier(EditorTakesTheBar(isOn: model.presetEditor != nil))
      .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
      .navigationTitle("Forge")
    } detail: {
      VStack(spacing: 0) {
        // What scrolls stops under the title bar, which has no ground of its own:
        // touching the top of the window, it would go on up behind it.
        Color.clear.frame(height: 1)
        detail
      }
      // Its own ground came out as a box of another shade, over the edge of the
      // sidebar.
      .toolbarBackground(.hidden, for: .windowToolbar)
    }
    // Covered by the editor, and so out of reach: the grid of presets behind it
    // could still be walked and pressed by VoiceOver, and by anything else
    // that reads the window that way.
    .accessibilityHidden(model.presetEditor != nil)
    .modifier(EditorTakesTheBar(isOn: model.presetEditor != nil))
    .task { await model.bootstrap() }
    .onAppear { model.showWindow = { openWindow(id: MenuBarView.windowID) } }
    .preferredColorScheme(model.settings.appearance.colorScheme)
    // A preset is a program, and a program is not written in a sheet: the
    // editor takes the window, sidebar included, the way Shortcuts does.
    .overlay {
      if let request = model.presetEditor {
        PresetEditorView(
          preset: request.preset,
          conversion: request.conversion,
          offer: request.offer,
          onSave: { request.offer == nil ? model.savePreset($0) : model.install($0) },
          onClose: { model.presetEditor = nil }
        )
        .id(request.id)
        // A short way: the whole height of the window was more than is drawn
        // in time.
        .transition(isStill ? .opacity : .offset(y: 16).combined(with: .opacity))
      }
    }
    .animation(Motion.move, value: model.presetEditor?.id)
    // Running something again from History is a conversion, so the Convert
    // screen is where it happens.
    .onChange(of: model.pending) { pending in if pending != nil { model.section = .process } }
    .onChange(of: model.opened) { opened in if !opened.isEmpty { model.section = .process } }
    .onChange(of: model.droppedFolders) { dropped in if !dropped.isEmpty { model.section = .process } }
    .alert(
      "Forge ran into a problem",
      isPresented: Binding(
        get: { model.lastError != nil },
        set: { if !$0 { model.lastError = nil } }
      ),
      presenting: model.lastError
    ) { _ in
      Button("OK", role: .cancel) { model.lastError = nil }
    } message: { message in
      Text(message)
    }
  }

  @ViewBuilder
  private var detail: some View {
    switch model.section ?? .process {
    case .process:  BatchProcessingView(vm: batch)
    case .presets:  PresetsView()
    case .store:    StoreView()
    case .folders:  MonitoredFoldersView()
    case .history:  HistoryView()
    }
  }
}

/// The places, drawn here rather than by a list: its rows were tight, and its
/// highlight had corners of its own instead of the app's.
private struct Sidebar: View {
  @Binding var section: AppSection?
  @ObservedObject var batch: BatchViewModel

  private static let rowHeight: CGFloat = 34
  private static let gap: CGFloat = 4
  /// From the edge of the sidebar to the highlight, and from it to the icon.
  private static let edge: CGFloat = 10
  private static let inside: CGFloat = 10
  /// Every icon in a box this wide, so that every name starts in one line.
  private static let iconWidth: CGFloat = 22

  var body: some View {
    // Five places never need scrolling, and a scroll view put a toolbar's
    // height of empty room above them.
    VStack(spacing: Self.gap) {
      ForEach(AppSection.allCases, id: \.self) { place in row(place) }
    }
    .padding(.horizontal, Self.edge)
    .padding(.vertical, Self.gap)
    .frame(maxHeight: .infinity, alignment: .top)
    .focusable()
    // Up and down go from place to place, as in the list it was.
    .onMoveCommand { direction in
      let all = AppSection.allCases
      guard let at = section.flatMap(all.firstIndex(of:)) else { return section = all.first }
      switch direction {
      case .up: section = all[max(at - 1, all.startIndex)]
      case .down: section = all[min(at + 1, all.index(before: all.endIndex))]
      default: break
      }
    }
  }

  private func row(_ place: AppSection) -> some View {
    let isChosen = place == section
    // What is only there is not counted: a number that never goes away is not read.
    let waiting = place == .process ? batch.waiting : 0
    return Button { section = place } label: {
      HStack(spacing: 8) {
        Image(systemName: place.icon).foregroundStyle(Color.accentColor).frame(width: Self.iconWidth)
        Text(place.title).foregroundStyle(.primary)
        Spacer(minLength: 4)
        if waiting > 0 { Text("\(waiting)").monospacedDigit().foregroundStyle(.secondary) }
      }
      .padding(.horizontal, Self.inside)
      .frame(height: Self.rowHeight)
      .background(
        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
          .fill(isChosen ? Color.primary.opacity(0.1) : .clear)
      )
      .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// While the editor has the window, the bar over it keeps nothing of the
/// screens under it: the sidebar button folded a sidebar the editor covers,
/// so it moved the title and showed nothing, and the title was said again,
/// away from the traffic lights, where the editor says it under them.
private struct EditorTakesTheBar: ViewModifier {
  let isOn: Bool

  func body(content: Content) -> some View {
    if #available(macOS 15, *) {
      content
        .toolbar(removing: isOn ? .sidebarToggle : nil)
        .toolbar(removing: isOn ? .title : nil)
    } else if #available(macOS 14, *) {
      content.toolbar(removing: isOn ? .sidebarToggle : nil)
    } else {
      content
    }
  }
}
