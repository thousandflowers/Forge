import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What this Mac can do, and what it cannot.
///
/// Doubles as the answer to "which formats does Forge support": the list is
/// computed from the frameworks at run time, so it describes the machine it is
/// running on rather than a claim written months ago.
struct CapabilitiesView: View {
  @Binding var shelf: StoreView.Shelf
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var installer = ToolInstaller.shared
  /// Search, filter, scan and where each card sits: kept for the session.
  @ObservedObject private var state = StoreState.shared
  /// The tool waiting on a yes before its download is deleted.
  @State private var removing: ExternalTool?

  var body: some View {
    VStack(spacing: 0) {
      LibraryHeader(
        prompt: "Search tools", search: $state.toolSearch, count: countLabel,
        takesCommandF: model.presetEditor == nil,
        leading: { ShelfPicker(shelf: $shelf) },
        filters: { filters }
      )
      // Where the cards go under.
      Divider()
      if visible.isEmpty {
        EmptyStateView(
          icon: "magnifyingglass",
          title: "Nothing matches",
          message: "No tool fits what you are looking for.",
          actionTitle: state.toolSearch.isEmpty ? nil : "Clear search",
          action: { state.toolSearch = "" },
          secondaryTitle: state.kind == nil ? nil : "Clear filters",
          secondaryAction: { state.kind = nil }
        )
      } else {
        list
      }
    }
    .onAppear { state.place(Capabilities.all) }
    // Tens of megabytes, fetched on purpose: not deleted on one click.
    .confirmationDialog(
      removing.map { "Remove \($0.name)?" } ?? "",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    ) {
      if let tool = removing {
        Button("Remove", role: .destructive) { installer.remove(tool); removing = nil }
        Button("Cancel", role: .cancel) { removing = nil }
      }
    } message: {
      if let tool = removing {
        Text("Forge deletes the copy of \(tool.name) it downloaded\(tool.weight.isEmpty ? "" : " (\(tool.weight))"). You can download it again from here.")
      }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          ExternalTools.forgetWhatWasFound()
          Task { await scan() }
        } label: {
          Label(state.hasScanned ? "Look again" : "Suggest from my files", systemImage: "sparkle.magnifyingglass")
            .labelStyle(.titleAndIcon)
        }
        .disabled(state.scanning)
        .help("Look at the kinds of file you have, and put what would help first")
      }
    }
  }

  private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 22) {
        if state.scanning {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Looking at what you have…").foregroundStyle(.secondary)
          }
        } else if !suggested.isEmpty {
          section("Suggested for your files", suggested, showEvidence: true)
        } else if state.hasScanned {
          Text("Nothing on this Mac needs a tool Forge is missing.")
            .font(.callout)
            .foregroundStyle(.secondary)
        }

        ForEach(Capability.Status.Kind.allCases, id: \.self) { kind in
          let matching = visible.filter { capability in
            state.shelf(of: capability) == kind && !suggested.contains(capability)
          }
          if !matching.isEmpty {
            section(kind.title, matching, showEvidence: false)
          }
        }
      }
      .padding(Metrics.inset)
    }
  }

  private var filters: some View {
    HStack(spacing: 10) {
      Picker("Status", selection: $state.kind) {
        Text("Any status").tag(Capability.Status.Kind?.none)
        ForEach(Capability.Status.Kind.allCases, id: \.self) { kind in
          Text(kind.title).tag(Optional(kind))
        }
      }
      .labelsHidden().pickerStyle(.menu).fixedSize()

      if state.kind != nil {
        Button("Clear filters") { state.kind = nil }
      }
    }
  }

  private var countLabel: String {
    LibraryGrid.count(visible.count, of: Capabilities.all.count, "tool", isNarrowed: state.kind != nil || !state.toolSearch.isEmpty)
  }

  // MARK: - What to show

  private var visible: [Capability] {
    Capabilities.all.filter { capability in
      if let kind = state.kind, state.shelf(of: capability) != kind { return false }
      return matches(capability, state.toolSearch)
    }
  }

  /// The capabilities the files on this Mac argue for, most-wanted first.
  /// Empty until the scan is asked for: looking through somebody's folders
  /// uninvited is not a thing to do quietly.
  private var suggested: [Capability] {
    guard !state.census.isEmpty else { return [] }
    return visible
      .map { ($0, evidenceCount(for: $0)) }
      .filter { $0.1 > 0 }
      .sorted { $0.1 > $1.1 }
      .map(\.0)
  }

  private func evidenceCount(for capability: Capability) -> Int {
    capability.evidence.reduce(0) { $0 + (state.census[$1.lowercased()] ?? 0) }
  }

  private func matches(_ capability: Capability, _ query: String) -> Bool {
    var haystack = [capability.title, capability.summary, state.shelf(of: capability).title]
    haystack.append(contentsOf: capability.evidence)
    switch capability.status {
    case .available(let detail):
      haystack.append(detail)
    case .installable(let install):
      haystack.append(install.adds)
    case .needsPack(let pack):
      haystack.append(pack.name)
      if let tool = pack.tool { haystack.append(contentsOf: [tool.binary, tool.name, tool.adds]) }
    case .unavailable(let reason):
      haystack.append(reason)
    case .planned:
      break
    }
    return LibraryGrid.matches(haystack, query)
  }

  private func scan() async {
    state.scanning = true
    let wanted = Set(Capabilities.all.flatMap(\.evidence))
    state.census = await FileCensus.counts(of: wanted)
    state.scanning = false
    state.hasScanned = true
  }

  @ViewBuilder
  private func section(_ title: String, _ capabilities: [Capability], showEvidence: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline)
      LazyVGrid(columns: LibraryGrid.columns, spacing: Metrics.gridSpacing) {
        ForEach(capabilities) { capability in
          CapabilityCard(
            capability: capability,
            evidence: showEvidence ? evidenceCount(for: capability) : 0,
            installer: installer,
            remove: { removing = $0 }
          )
        }
      }
    }
  }
}

/// One tool on the shared card. Installed or not it has the same shape: what
/// state it is in on the left, at most one button on the right.
private struct CapabilityCard: View {
  let capability: Capability
  /// How many files on this Mac argue for it. Zero means do not mention it.
  var evidence: Int = 0
  @ObservedObject var installer: ToolInstaller
  /// Asks before a downloaded tool is deleted.
  let remove: (ExternalTool) -> Void

  var body: some View {
    ItemCard(icon: capability.symbol, tint: capability.tint, title: capability.title, detail: capability.summary) {
      if evidence > 0 {
        Text("\(evidence) file\(evidence == 1 ? "" : "s")")
          .font(.caption.weight(.medium))
          .foregroundStyle(Color.accentColor)
          .lineLimit(1)
          .fixedSize()
          .help("\(evidence) file\(evidence == 1 ? "" : "s") on this Mac")
      }
    } footer: {
      if let tool = downloading, case .running(let share) = installer.state(of: tool.binary) {
        ToolProgress(tool: tool, share: share)
      } else {
        row(footing)
      }
    }
  }

  private func row(_ footing: Footing) -> some View {
    HStack(spacing: 8) {
      // Two lines, so what a tool's card says can be read: one cut "180
      // voices in 49 languages install…". The whole of it is in the help.
      StatusTag(text: footing.status, color: footing.color, lines: 2)
        .help(footing.help ?? footing.status)
      Spacer(minLength: 4)
      if let action = footing.action {
        Button(action.title, action: action.run)
          .buttonStyle(.bordered)
          .controlSize(.small)
          .fixedSize()
          .help(action.help)
          .accessibilityLabel(Text(action.name))
      }
    }
  }

  /// The tool this card downloads, if it is one Forge fetches.
  private var downloading: ExternalTool? {
    if case .needsPack(let pack) = capability.status { return pack.tool }
    return nil
  }

  private var footing: Footing {
    switch capability.status {
    case .available(let detail):
      return Footing(status: "Ready · \(detail)", color: .lighter, help: detail)
    case .installable(let install):
      return Footing(status: install.adds, help: install.adds, action: .init(
        title: install.action, help: "Opens System Settings", name: install.action,
        run: { NSWorkspace.shared.open(install.settings) }
      ))
    case .planned:
      return Footing(status: "Coming soon")
    case .unavailable(let reason):
      return Footing(status: reason, help: reason)
    case .needsPack(let pack):
      guard let tool = pack.tool else {
        let text = "\(pack.name): needs \(pack.requires), about \(pack.approximateSize)."
        return Footing(status: text, help: text)
      }
      return footing(for: tool, wired: pack.isWired)
    }
  }

  /// What is true of the tool: whether this Mac has it, whose copy it is, and
  /// whether Forge calls it. Three different facts, never run together.
  private func footing(for tool: ExternalTool, wired: Bool) -> Footing {
    if case .failed(let reason) = installer.state(of: tool.binary) {
      return Footing(status: reason, color: .failure, help: reason, action: .init(
        title: "Try again", help: "Download \(tool.name) again", name: "Try again, \(tool.name)",
        run: { installer.ask(tool) }
      ))
    }
    guard tool.isInstalled else {
      let status = ["\(tool.name) not installed", tool.weight].filter { !$0.isEmpty }.joined(separator: " · ")
      return Footing(status: status, help: "\(tool.name) adds \(tool.adds).", action: .init(
        title: "Download…", help: "\(tool.name) adds \(tool.adds).", name: "Download \(tool.name)",
        run: { installer.ask(tool) }
      ))
    }
    let sentence = wired
      ? "\(tool.name) is here, and Forge uses it for \(tool.adds)."
      : "\(tool.name) is here. Forge does not call it yet."
    let removal = Toolbox.shared.has(tool.name)
      ? Footing.Action(title: "Remove…", help: "Remove the copy Forge downloaded", name: "Remove \(tool.name)", run: { remove(tool) })
      : nil
    return Footing(status: wired ? "Ready" : "Not used yet", color: wired ? .lighter : .secondary, help: sentence, action: removal)
  }
}

/// The bottom line of a tool's card, as data: one status, at most one button.
private struct Footing {
  struct Action {
    let title: String
    let help: String
    /// What VoiceOver says: the title with the tool's name.
    let name: String
    let run: () -> Void
  }

  let status: String
  var color: Color = .secondary
  var help: String? = nil
  var action: Action? = nil
}

extension Capability {
  /// The kind of file it is about, read from what it says of itself: the files
  /// its tool serves, the files that argue for it, or its own name.
  var fileKind: ConvertKind? {
    if case .needsPack(let pack) = status, let serves = pack.tool?.serves,
       let kind = ConvertKind.allCases.first(where: serves.contains) {
      return kind
    }
    if let kind = evidence.lazy.compactMap({ UTType(filenameExtension: $0) }).compactMap(ConvertKind.init(fileType:)).first {
      return kind
    }
    return ConvertKind.allCases.first { id.hasPrefix($0.rawValue) }
  }

  /// Coloured by the kind of file, like every other card; what state it is in
  /// is said in words underneath.
  var tint: Color { (fileKind?.presetCategory ?? .custom).tint }
}

extension Capability.Status {
  /// The shelves the list is sorted onto, and what the filter offers.
  enum Kind: String, CaseIterable, Hashable {
    case needsTool
    case addFromMacOS
    case ready
    case coming
    case notPossible

    var title: String {
      switch self {
      case .ready: return "Ready on this Mac"
      case .addFromMacOS: return "Add from macOS"
      case .needsTool: return "Can be added"
      case .coming: return "Coming soon"
      case .notPossible: return "Not possible on macOS"
      }
    }
  }

  var kind: Kind {
    switch self {
    case .available: return .ready
    case .installable: return .addFromMacOS
    case .planned: return .coming
    case .needsPack(let pack): return pack.tool?.isInstalled == true && pack.isWired ? .ready : .needsTool
    case .unavailable: return .notPossible
    }
  }
}
