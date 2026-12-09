import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PresetsView: View {
  @EnvironmentObject private var model: AppModel
  /// The card files are being dragged over, outlined so the drop has a target.
  @State private var dropTarget: UUID?
  /// The preset waiting on a yes before it is deleted.
  @State private var deleting: RulePreset?
  @State private var search = ""

  private var found: [RulePreset] {
    model.presets.filter { preset in
      LibraryGrid.matches([preset.name, preset.description, preset.triggerWord ?? ""] + PresetChip.said(preset.actions), search)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      if model.presets.isEmpty {
        EmptyStateView(icon: "slider.horizontal.3", title: "No presets",
                       message: "Create a preset to define how files are converted.",
                       actionTitle: "New preset…") { openEditor(nil) }
      } else {
        // Outside the branch below: a search that finds nothing keeps its field.
        LibraryHeader(
          prompt: "Search presets", search: $search,
          count: LibraryGrid.count(found.count, of: model.presets.count, "preset", isNarrowed: !search.isEmpty),
          takesCommandF: model.presetEditor == nil
        )
        Divider()
        if found.isEmpty {
          EmptyStateView(icon: "magnifyingglass", title: "No preset matches “\(search)”",
                         message: "Try another word, or look in the Store.",
                         actionTitle: "Clear search") { search = "" }
        } else {
          grid
        }
      }
    }
    // A preset can be an afternoon's work, and there is no Undo: one click on
    // a small × used to delete it for good.
    .confirmationDialog(
      deleting.map { "Delete “\($0.name)”?" } ?? "",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      if let preset = deleting {
        Button("Delete", role: .destructive) { model.deletePreset(preset); deleting = nil }
        Button("Cancel", role: .cancel) { deleting = nil }
      }
    } message: {
      Text("It cannot be brought back. Share it first to keep a copy.")
    }
    .navigationTitle(model.editorTitle ?? "Presets")
    // The editor covers the screen, so the screen's own buttons step aside
    // rather than sit above it doing things to a list nobody can see.
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        if model.presetEditor == nil {
        // Sharing hangs off each card: a single button up here could only
        // ever mean "all of them", which is never what somebody handing a
        // preset to a friend wants.
        // Words beside the icons, as on Convert: an arrow into a tray says little.
        Button { importPresets() } label: { Label("Import…", systemImage: "square.and.arrow.down") }
          .labelStyle(.titleAndIcon).help("Import presets from a file")
        Button { openEditor(nil) } label: { Label("New preset…", systemImage: "plus") }
          .labelStyle(.titleAndIcon).help("New preset (⌘N)")
        }
      }
    }
  }

  private var grid: some View {
    ScrollView {
      LazyVGrid(columns: LibraryGrid.columns, spacing: Metrics.gridSpacing) {
        ForEach(found) { preset in
          PresetCard(
            preset: preset,
            deliverable: model.canDeliver(preset),
            isEnabled: Binding(
              get: { preset.isEnabled },
              set: { model.setPreset(preset, enabled: $0) }
            ),
            open: { openEditor(preset) },
            actions: { actions(for: preset) }
          )
            // Files dropped on a preset run through it: they go to the
            // Convert screen with this preset chosen, through the same
            // questions and confirmations as any other run.
            .dropDestination(for: URL.self) { urls, _ in
              guard !urls.isEmpty else { return false }
              model.pending = AppModel.PendingConversion(
                files: urls,
                preset: preset,
                destination: urls.first?.deletingLastPathComponent(),
                mode: .copyTo,
                replacesList: false
              )
              return true
            } isTargeted: { targeted in
              dropTarget = targeted ? preset.id : (dropTarget == preset.id ? nil : dropTarget)
            }
            .overlay(
              RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: dropTarget == preset.id ? 2.5 : 0)
                .allowsHitTesting(false)
            )
            .contextMenu { actions(for: preset) }
        }
      }
      .padding(Metrics.inset)
    }
  }

  private func openEditor(_ preset: RulePreset?) {
    model.presetEditor = PresetEditorRequest(preset: preset)
  }

  @ViewBuilder
  private func actions(for preset: RulePreset) -> some View {
    Button("Edit…") { openEditor(preset) }
    Button("Duplicate") { model.duplicatePreset(preset) }
    Button("Share…") { share(preset) }
    Divider()
    Button("Move up") { model.movePreset(preset, by: -1) }
      .disabled(model.presets.first?.id == preset.id)
    Button("Move down") { model.movePreset(preset, by: 1) }
      .disabled(model.presets.last?.id == preset.id)
    Divider()
    Button("Delete…", role: .destructive) { deleting = preset }
  }

  /// One preset to one file, named after it, so what lands in somebody's
  /// Downloads says which preset it is.
  private func share(_ preset: RulePreset) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "\(preset.name).json"
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    model.export([preset], to: url)
  }

  private func importPresets() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    model.importPresets(from: url)
  }

}

/// One of the user's presets, on the card every library screen uses.
struct PresetCard<Actions: View>: View {
  let preset: RulePreset
  /// False when the target format cannot be written on this Mac.
  var deliverable = true
  /// Off presets stay in the list and are offered nowhere.
  @Binding var isEnabled: Bool
  /// What a click on the card does: it opens the editor.
  let open: () -> Void
  /// What can be done with it, in the menu on the card.
  @ViewBuilder let actions: () -> Actions

  /// What is turned off dims its words, never the switch that turns it back on.
  private static var dimmed: Double { 0.5 }
  private static var mostTags: Int { 2 }
  private static var afterSwitch: CGFloat { 10 }

  var body: some View {
    ItemCard(icon: preset.cardSymbol, tint: preset.category.tint, title: preset.name, detail: preset.description, isDimmed: !isEnabled) {
      HStack(spacing: 6) {
        if !deliverable {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(Color.heavier)
            .help("This Mac cannot write \(preset.targetFormat.flatMap(FormatCatalog.name(for:)) ?? "that format"). Edit or delete this preset.")
            .accessibilityLabel(Text("Cannot be written on this Mac"))
        }
        if let word = preset.triggerWord {
          WordToken(word: word).opacity(isEnabled ? 1 : Self.dimmed)
        }
      }
    } footer: {
      HStack(spacing: 8) {
        Toggle("In Convert", isOn: $isEnabled)
          .toggleStyle(.switch)
          .controlSize(.small)
          .font(.callout)
          .fixedSize()
          .help(isEnabled ? "Offered when you convert" : "Kept, and offered nowhere")
          .accessibilityLabel(Text("In Convert, \(preset.name)"))
        // Two at most, as on the Store's card, and room between them and
        // the switch: they read as what it does, not as part of the switch.
        TagRow(texts: PresetChip.said(preset.actions), most: Self.mostTags)
          .opacity(isEnabled ? 1 : Self.dimmed)
          .padding(.leading, Self.afterSwitch)
        Spacer(minLength: 0)
        MoreMenu(for: preset.name, items: actions)
      }
    }
    .onTapGesture(perform: open)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(preset.name))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction(.default, open)
  }
}

extension RulePreset {
  /// The picture on its card: what its first real step does, so two presets
  /// of one kind still look different. A change of format alone says no more
  /// than the kind of file, so those take the kind's picture.
  var cardSymbol: String {
    actions.flatMap(\.leaves).first { !$0.isFormat }?.symbol ?? category.icon
  }

  /// The word that starts it from a file's name: its own, or, for a preset
  /// that is one tool and nothing else, the tool's.
  var cardWord: String? {
    if let triggerWord { return triggerWord }
    let steps = actions.flatMap(\.leaves).filter { !$0.isFormat }
    guard steps.count == 1, case .tool(let tool) = steps[0] else { return nil }
    return tool.word
  }
}

/// What a step is, in a word or two.
enum PresetChip {
  /// The steps as said everywhere but the preset editor: the quality number
  /// is set and read there alone.
  static func said(_ actions: [Operation]) -> [String] { actions.filter { !$0.isQuality }.map(text) }

  static func text(_ action: Operation) -> String {
    switch action {
    case .convertFormat(let to):
      return FormatCatalog.name(for: to) ?? "FMT"
    case .resize(let width, let height, let mode):
      switch (width, height) {
      // A box it fits inside: no side longer, the shape its own. Said as a
      // size, 1280 × 1280 read as a square it never is.
      case let (width?, height?) where mode == .proportional:
        return width == height ? "up to \(width) px" : "up to \(width) × \(height) px"
      case let (width?, height?): return "\(width) × \(height) px"
      case let (width?, nil): return "\(width) px wide"
      case let (nil, height?): return "\(height) px tall"
      case (nil, nil): return "resize"
      }
    case .stripMetadata(let policy):
      return policy.chip
    case .when(let condition, _, _):
      return "if \(condition.subject.title.lowercased())"
    case .split(let branches):
      return "\(branches.count) copies"
    case .join:
      return "rejoin"
    case .merge(let kind):
      return kind.title
    case .quality(let level):
      return "Q\(level)"
    case .filter(let type):
      return type.rawValue
    case .recognizeText(let languages):
      return languages.isEmpty ? "OCR" : "OCR \(languages.joined(separator: "/"))"
    case .encode(let codec):
      return codec.title
    case .film(let settings):
      return settings.encoder.title
    case .tool(let tool):
      return tool.title
    case .limitSize(let bytes):
      return "≤\(Int64(bytes).sizeText)"
    }
  }
}
