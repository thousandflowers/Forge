import AppKit
import SwiftUI

/// Where presets and tools come from, in one place.
struct StoreView: View {
  enum Shelf: String, CaseIterable {
    case presets = "Presets", tools = "Tools"
  }

  @EnvironmentObject private var model: AppModel
  @AppStorage("storeShelf") private var shelf = Shelf.presets
  @ObservedObject private var installer = ToolInstaller.shared

  var body: some View {
    Group {
      switch shelf {
      case .presets: GalleryView(shelf: $shelf)
      case .tools: CapabilitiesView(shelf: $shelf)
      }
    }
    // What comes from somewhere else is said once, with where from and how
    // much, before it is fetched. Once for both shelves.
    .confirmsToolInstalls(with: installer)
    .navigationTitle(model.editorTitle ?? "Store")
  }
}

/// Which shelf of the Store is shown. It sits in the header beside the search,
/// so the search is at the same height here as on Presets. Not in the title
/// bar, which cut its ends off.
struct ShelfPicker: View {
  @Binding var shelf: StoreView.Shelf

  var body: some View {
    Picker("Show", selection: $shelf) {
      ForEach(StoreView.Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
  }
}

/// What the Store has fetched and how it is being looked at. Kept for the whole
/// session rather than by either shelf: switching shelves used to fetch the
/// list again, flash a spinner, and throw away the search and the filters.
@MainActor
final class StoreState: ObservableObject {
  static let shared = StoreState()

  // The presets shelf.
  @Published private(set) var entries: [PresetGallery.Entry] = []
  @Published private(set) var loading = false
  @Published private(set) var failure: String?
  @Published private(set) var hasLoaded = false
  @Published var search = ""
  /// `nil` on any of these means "do not narrow by this".
  @Published var category: PresetCategory?
  @Published var band: SizeBand?
  @Published var topic: String?

  // The tools shelf.
  @Published var toolSearch = ""
  @Published var kind: Capability.Status.Kind?
  /// How many files of each extension this Mac holds, once it has been asked.
  @Published var census: [String: Int] = [:]
  @Published var scanning = false
  @Published var hasScanned = false
  /// The shelf each tool was first shown on. A tool installed from its card
  /// stays where it is for the session instead of jumping away from the pointer.
  @Published private(set) var shelves: [String: Capability.Status.Kind] = [:]

  /// The first time with a spinner; after that, quietly, keeping what is shown
  /// until the new list is in: a tool installed since can bring presets with it.
  func loadIfNeeded() async {
    guard !loading else { return }
    guard hasLoaded else { return await load() }
    if let fresh = try? await PresetGallery().entries() {
      let next = ReadyWords.entries + ReadyTools.entries + fresh
      if next.map(\.id) != entries.map(\.id) { entries = next }
    }
  }

  func load() async {
    loading = true
    failure = nil
    do {
      entries = ReadyWords.entries + ReadyTools.entries + (try await PresetGallery().entries())
      hasLoaded = true
    } catch {
      failure = error.localizedDescription
    }
    loading = false
  }

  /// Puts every tool on the shelf it is on now. Called each time Tools is
  /// shown, so a tool stays put while it is being looked at and is where it
  /// belongs the next time.
  func place(_ capabilities: [Capability]) {
    shelves = Dictionary(capabilities.map { ($0.id, $0.status.kind) }, uniquingKeysWith: { first, _ in first })
  }

  func shelf(of capability: Capability) -> Capability.Status.Kind {
    shelves[capability.id] ?? capability.status.kind
  }
}

/// Presets other people have published.
struct GalleryView: View {
  @Binding var shelf: StoreView.Shelf
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var installer = ToolInstaller.shared
  @ObservedObject private var state = StoreState.shared

  /// Whether a gallery preset is already in the user's own list is a fact
  /// about the list, not about this screen. It used to be `@State`, so leaving
  /// the Gallery and coming back showed "Add" again on something already
  /// added - and adding it a second time gave two presets with one name.
  private func isInstalled(_ entry: PresetGallery.Entry) -> Bool {
    model.presets.contains { $0.name == entry.preset.name }
  }

  var body: some View {
    VStack(spacing: 0) {
      LibraryHeader(
        prompt: "Search the Store", search: $state.search, count: countLabel,
        takesCommandF: model.presetEditor == nil,
        leading: { ShelfPicker(shelf: $shelf) },
        filters: { if state.entries.count >= Self.fewEnough { filters } }
      )
      // Where the cards go under.
      Divider()
      content
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        // The editor covers what it is about.
        if model.presetEditor == nil {
          Button {
            NSWorkspace.shared.open(GalleryView.contributeURL)
          } label: {
            Label("Share yours…", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon)
          }
          .help("Open the Store's file on GitHub to add one")
        }
      }
    }
    .task { await state.loadIfNeeded() }
  }

  @ViewBuilder
  private var content: some View {
    // Until the first fetch has answered, one way or the other.
    if !state.hasLoaded && state.failure == nil {
      ProgressView("Fetching presets…")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if let failure = state.failure {
      EmptyStateView(
        icon: "wifi.slash",
        title: "Could not fetch the Store",
        message: failure,
        actionTitle: "Try again",
        action: { Task { await state.load() } }
      )
    } else if state.entries.isEmpty {
      EmptyStateView(
        icon: "square.grid.2x2",
        title: "Nothing here yet",
        message: "No published preset runs on this Mac."
      )
    } else if visible.isEmpty {
      EmptyStateView(
        icon: "magnifyingglass",
        title: "Nothing matches",
        message: "No published preset fits what you are looking for.",
        actionTitle: state.search.isEmpty ? nil : "Clear search",
        action: { state.search = "" },
        secondaryTitle: isFiltered ? "Clear filters" : nil,
        secondaryAction: clearFilters
      )
    } else {
      grid
    }
  }

  static let contributeURL = URL(
    string: "https://github.com/thousandflowers/Forge/blob/main/Gallery/presets.json"
  )!

  private static let fewEnough = 12
  /// Who wrote the presets that come with Forge: said once, here, not on every card.
  private static let ownAuthor = "Forge"

  // MARK: - Browsing

  private var grid: some View {
    ScrollView {
      LazyVGrid(columns: LibraryGrid.columns, spacing: Metrics.gridSpacing) {
        ForEach(visible) { entry in
          card(entry)
        }
      }
      .padding(Metrics.inset)
    }
  }

  /// The narrowing controls, built from what is actually in the list: a filter
  /// with one option is not a choice, so it is not shown.
  private var filters: some View {
    HStack(spacing: 10) {
      if categories.count > 1 {
        Picker("Type", selection: $state.category) {
          Text("Any type").tag(PresetCategory?.none)
          ForEach(categories, id: \.self) { category in
            Text(category.title).tag(Optional(category))
          }
        }
        .labelsHidden().pickerStyle(.menu).fixedSize()
      }

      if bands.count > 1 {
        Picker("Size", selection: $state.band) {
          Text("Any size").tag(SizeBand?.none)
          ForEach(bands, id: \.self) { band in
            Text(band.title).tag(Optional(band))
          }
        }
        .labelsHidden().pickerStyle(.menu).fixedSize()
      }

      if topics.count > 1 {
        Picker("Topic", selection: $state.topic) {
          Text("Any topic").tag(String?.none)
          ForEach(topics, id: \.self) { topic in
            Text(Self.sentence(topic)).tag(Optional(topic))
          }
        }
        .labelsHidden().pickerStyle(.menu).fixedSize()
      }

      if isFiltered {
        Button("Clear filters", action: clearFilters)
      }
    }
  }

  /// A topic as a label: the first letter up, the rest as written.
  private static func sentence(_ text: String) -> String {
    text.prefix(1).uppercased() + text.dropFirst()
  }

  private var countLabel: String {
    LibraryGrid.count(visible.count, of: state.entries.count, "preset", isNarrowed: isFiltered || !state.search.isEmpty)
  }

  private var isFiltered: Bool { state.category != nil || state.band != nil || state.topic != nil }

  private func clearFilters() {
    state.category = nil
    state.band = nil
    state.topic = nil
  }

  // MARK: - What is on offer

  private var categories: [PresetCategory] {
    let present = Set(state.entries.map(\.preset.category))
    return PresetCategory.allCases.filter { present.contains($0) }
  }

  private var bands: [SizeBand] {
    let present = Set(state.entries.map { SizeBand(of: $0.preset) })
    return SizeBand.allCases.filter { present.contains($0) }
  }

  private var topics: [String] {
    Set(state.entries.flatMap { $0.tags ?? [] }).sorted()
  }

  /// What survives the search box and the three menus.
  private var visible: [PresetGallery.Entry] {
    state.entries.filter { entry in
      if let category = state.category, entry.preset.category != category { return false }
      if let band = state.band, SizeBand(of: entry.preset) != band { return false }
      if let topic = state.topic, !(entry.tags ?? []).contains(topic) { return false }
      return matches(entry, state.search)
    }
  }

  /// Search reads everything written about an entry, including what it does:
  /// somebody typing "jpeg" means the action, not the prose.
  private func matches(_ entry: PresetGallery.Entry, _ query: String) -> Bool {
    let written = [
      entry.preset.name,
      entry.preset.description,
      entry.summary,
      entry.author,
      entry.preset.category.rawValue,
      entry.preset.cardWord ?? "",
    ]
    return LibraryGrid.matches(written + (entry.tags ?? []) + entry.preset.actions.map(PresetChip.text), query)
  }

  // MARK: - One card

  /// The card opens what it does; the button takes it as it is.
  private func card(_ entry: PresetGallery.Entry) -> some View {
    let tool = PresetGallery.toolNeeded(by: entry.preset)
    let offer = PresetOffer(isInstalled: isInstalled(entry), tool: tool)
    let word = entry.preset.cardWord
    // With the word on its own token, the sentence that spells it out again
    // gives way to the preset's own description.
    let detail = word == nil ? entry.summary : entry.preset.description
    return ItemCard(icon: entry.preset.cardSymbol, tint: entry.preset.category.tint, title: entry.preset.name, detail: detail) {
      if let word { WordToken(word: word) }
    } footer: {
      HStack(spacing: 8) {
        if let tool {
          StatusTag(text: "Needs \(tool.name)")
        } else if entry.author != Self.ownAuthor {
          Text("by \(entry.author)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        TagRow(texts: entry.preset.actions.map(PresetChip.text))
        Spacer(minLength: 4)
        Button(offer.isInstalled ? "Installed" : offer.installTitle) { install(entry, offer) }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .fixedSize()
          .disabled(offer.isInstalled)
          .accessibilityLabel(Text(offer.isInstalled ? "\(entry.preset.name), already added" : "\(offer.installTitle): \(entry.preset.name)"))
          .help(offer.isInstalled ? "Already in your presets" : offer.installTitle)
      }
    }
    .help("See how it works")
    .onTapGesture { open(entry, offer) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(entry.preset.name))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction(.default) { open(entry, offer) }
    .contextMenu {
      Button("Open") { open(entry, offer) }
      Button(offer.isInstalled ? "Installed" : offer.installTitle) { install(entry, offer) }
        .disabled(offer.isInstalled)
      Button("Share…") { share(entry.preset) }
    }
  }

  private func open(_ entry: PresetGallery.Entry, _ offer: PresetOffer) {
    model.presetEditor = PresetEditorRequest(preset: entry.preset, offer: offer)
  }

  private func install(_ entry: PresetGallery.Entry, _ offer: PresetOffer) {
    model.install(entry.preset)
    if let tool = offer.tool { installer.ask(tool) }
  }

  /// One preset to one file, named after it, the same way the Presets screen
  /// hands one over.
  private func share(_ preset: RulePreset) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "\(preset.name).json"
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    model.export([preset], to: url)
  }
}

/// How big what a preset writes comes out, as something you can filter by.
///
/// Taken from the resize the preset carries, because that is the only size a
/// preset actually decides: what a file weighs afterwards depends on the file
/// that went in.
enum SizeBand: String, CaseIterable, Hashable {
  case keepsSize
  case upToSmall
  case upToMedium
  case larger

  /// The edges of the bands, along the longest side in pixels.
  private static let small = 1280
  private static let medium = 1920

  init(of preset: RulePreset) {
    let longest = preset.actions.compactMap { action -> Int? in
      guard case .resize(let width, let height, _) = action else { return nil }
      return max(width ?? 0, height ?? 0)
    }.max()

    guard let longest, longest > 0 else { self = .keepsSize; return }
    if longest <= Self.small {
      self = .upToSmall
    } else if longest <= Self.medium {
      self = .upToMedium
    } else {
      self = .larger
    }
  }

  var title: String {
    switch self {
    case .keepsSize: return "Keeps its size"
    case .upToSmall: return "Up to \(Self.small) px"
    case .upToMedium: return "Up to \(Self.medium) px"
    case .larger: return "Bigger than \(Self.medium) px"
    }
  }
}
