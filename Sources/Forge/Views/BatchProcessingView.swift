import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct BatchProcessingView: View {
  @EnvironmentObject private var model: AppModel
  /// Owned by the window, not by this screen: a screen is made again every time
  /// it is come back to, and the files, the results and a batch still running
  /// went with it.
  @ObservedObject var vm: BatchViewModel
  @ObservedObject private var installer = ToolInstaller.shared

  /// Empty until a column header is clicked: the list keeps the order the
  /// files were added in, which is also the order they convert in.
  @State private var sortOrder: [KeyPathComparator<ProcessableFile>] = []
  @State private var selection = Set<ProcessableFile.ID>()
  @State private var showingOptions = false
  @State private var isTargeted = false
  @State private var confirming = false
  @State private var confirmingClear = false
  /// The rows the sheet, and the conversion after it, are about. Nil is all of
  /// them.
  @State private var scope: Set<UUID>?
  /// The conversions worth one question, one per kind. Empty means there is
  /// nothing to ask.
  @State private var asking: [ConfirmationGroup] = []
  /// The file being looked through for things to cover up. Redaction is not
  /// part of a conversion: it is irreversible, it needs a person to agree to
  /// every region, and it writes a copy of its own.
  @State private var reviewing: ProcessableFile?
  @Environment(\.accessibilityReduceMotion) private var isStill

  /// As tall whatever it holds, so the button never moves.
  private static let barHeight: CGFloat = 56

  /// The files a conversion is about now: the scope, or the whole list.
  private var targets: [ProcessableFile] {
    scope.map { ids in vm.files.filter { ids.contains($0.id) } } ?? vm.files
  }

  /// The kinds of file being converted. What the sheet offers is decided from
  /// this, so a PDF is asked different questions than a video.
  private var kinds: Set<ConvertKind> { Set(targets.compactMap(\.convertKind)) }

  private var totalSize: Int64 { targets.reduce(0) { $0 + $1.fileSize } }

  /// The selected rows that are still on the list.
  private var selected: Set<UUID> { selection.intersection(vm.files.map(\.id)) }

  private var preset: RulePreset? { vm.adhoc ?? vm.choice.resolved(against: model.presets) }

  var body: some View {
    VStack(spacing: 0) {
      // Above the list, so the bar under it never moves when one comes or goes.
      notices
      if vm.files.isEmpty {
        dropZone
      } else {
        fileTable
        Divider()
        // The bar is there whenever there are files, with the button that
        // converts them always in the same corner.
        Group { if vm.isProcessing { processingBar } else { convertBar } }
          .padding(.horizontal, Metrics.inset)
          .frame(height: Self.barHeight)
      }
    }
    .confirmsToolInstalls(with: installer)
    // A drop is accepted anywhere on the screen. Hanging this on the empty
    // state meant dragging worked for the first file and silently stopped
    // working for the second.
    .dropDestination(for: URL.self) { urls, _ in
      add(urls)
      return true
    } isTargeted: { isTargeted = $0 }
    .overlay {
      if isTargeted, !vm.files.isEmpty {
        // The same lit border as the empty drop zone.
        DropBorder(isLit: true)
          .background(RoundedRectangle(cornerRadius: Metrics.blockRadius, style: .continuous).fill(Color.accentColor.opacity(0.06)))
          .padding(6)
          .allowsHitTesting(false)
      }
    }
    .animation(Motion.unlessStill(Motion.quick, isStill), value: isTargeted)
    // A run started from History arrives here. Both hooks are needed: the
    // screen may already be showing, or may be about to appear because
    // something set this.
    .onAppear {
      if let pending = model.pending { take(pending) }
      takeOpened()
    }
    .onChange(of: model.pending) { pending in if let pending { take(pending) } }
    .onChange(of: model.opened) { _ in takeOpened() }
    .navigationTitle(model.editorTitle ?? "Convert")
    .toolbar { toolbar }
    .modifier(sheets)
    .confirmationDialog(summaryTitle, isPresented: $confirming) {
      Button(replaceTitle, role: .destructive) { start() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(summary)
    }
    .confirmationDialog("Remove all \(Counting.counted(vm.files.count, "file", "files")) from the list?", isPresented: $confirmingClear) {
      Button("Remove all", role: .destructive) { clear() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("The files stay where they are. Only the list is cleared.")
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    // Behind the maker these would act on a list nobody can see.
    ToolbarItemGroup(placement: .primaryAction) {
      if model.presetEditor == nil {
        Button { addFiles() } label: { Label("Add files…", systemImage: "plus") }
          .labelStyle(.titleAndIcon)
          .help("Add files or folders (⌘O)")
        Button { confirmingClear = true } label: { Label("Clear list…", systemImage: "xmark.bin") }
          .labelStyle(.titleAndIcon)
          .help("Empty the list. The files stay where they are.")
          .disabled(vm.files.isEmpty || vm.isProcessing)
      }
    }
  }

  private var sheets: some ViewModifier {
    ConvertSheets(
      showingOptions: $showingOptions,
      asking: $asking,
      reviewing: $reviewing,
      options: {
        QuickConvertSheet(
          sources: targets,
          presets: model.usablePresets,
          choice: $vm.choice,
          onSameAsLast: sameAsLast,
          onMore: openMaker,
          onConvert: { files in
            narrow(to: files)
            convert()
          },
          weigh: { [coordinator = model.coordinator] file, preset, folder in
            try await coordinator.preview(file, with: preset, into: folder)
          }
        )
      },
      confirmation: {
        ConfirmationSheet(
          groups: asking,
          total: targets.count,
          coordinator: model.coordinator,
          onConvert: {
            asking = []
            start()
          },
          onCancel: { asking = [] }
        )
      },
      written: { written in
        model.remember(written)
        vm.lastSaving = "Covered copy written to \(written.lastPathComponent)."
      }
    )
  }

  // MARK: - Above the list

  /// What was turned away, what would open it, and what the running batch is
  /// waiting on.
  @ViewBuilder private var notices: some View {
    let openers = vm.openers
    let pausedOrSlowed = vm.isProcessing && (vm.isPaused || vm.throttle != nil)
    if vm.skipped != nil || !openers.isEmpty || pausedOrSlowed {
      VStack(alignment: .leading, spacing: 8) {
        if let skipped = vm.skipped {
          Label {
            Text(skipped).foregroundStyle(.secondary)
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.heavier)
          }
        }
        // Where the need is: a file that would not open, and the tool that
        // opens it. Once it is in, the files are tried again.
        ForEach(openers, id: \.tool.id) { offer in
          ToolOfferRow(
            tool: offer.tool,
            because: "\(offer.needs) \(offer.tool.name) to open. It adds \(offer.tool.adds).",
            installer: installer,
            then: { vm.retry(offer.urls) }
          )
        }
        if vm.isProcessing, vm.isPaused {
          Label("Paused. Files already converting finish; nothing new starts.", systemImage: "pause.circle")
            .foregroundStyle(.secondary)
        }
        if vm.isProcessing, let throttle = vm.throttle {
          Label(throttle, systemImage: "thermometer.medium").foregroundStyle(.secondary)
        }
      }
      .font(.callout)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Metrics.inset).padding(.vertical, 10)
      Divider()
    }
  }

  private var dropZone: some View {
    let shape = RoundedRectangle(cornerRadius: Metrics.blockRadius, style: .continuous)
    return VStack(spacing: 14) {
      FileFan(isOpen: isTargeted)
      Text("Drop files to convert").font(.title3.weight(.semibold))
      Button { addFiles() } label: { Label("Add files…", systemImage: "plus") }
        .controlSize(.large)
        .help("Add files or folders (⌘O)")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(shape.fill(Color.accentColor.opacity(isTargeted ? 0.08 : 0)))
    .overlay(DropBorder(isLit: isTargeted))
    .padding(Metrics.inset)
    .contentShape(Rectangle())
  }

  // MARK: - The list

  private var fileTable: some View {
    ConvertFileTable(
      vm: vm,
      rows: vm.files.sorted(using: sortOrder),
      selection: $selection,
      sortOrder: $sortOrder,
      remove: remove,
      isCovered: model.presetEditor != nil,
      stop: { vm.cancel($0, model: model) }
    ) { ids in
      rowMenu(ids)
    }
  }

  /// The menu on the rows: what is selected, or the one row under the pointer.
  @ViewBuilder private func rowMenu(_ ids: Set<UUID>) -> some View {
    if ids.isEmpty {
      Button("Add files…") { addFiles() }
    } else {
      Button("Convert \(Counting.noun(for: vm.files.filter { ids.contains($0.id) }))…") { openOptions(for: ids) }
        .disabled(vm.isProcessing)
      Button("Remove from list") { remove(ids) }
      if ids.count == 1, let file = vm.files.first(where: { ids.contains($0.id) }) {
        let canReview = FormatCatalog.isReadableImage(file.fileType)
        let canTrim = CutModel(file: file) != nil
        if canReview || canTrim { Divider() }
        // Images only: Vision reads pictures, and offering this for a CSV
        // would be a menu item that finds nothing every time.
        if canReview { Button("Review for redaction…") { reviewing = file } }
        if canTrim { Button("Trim…") { model.cut(file) } }
      }
    }
  }

  // MARK: - The bar

  private var processingBar: some View {
    HStack(spacing: 14) {
      if let startsAt = vm.startsAt {
        // Waiting to begin: there is nothing to pause yet, and an empty bar
        // said nothing about when it would start.
        Label("Starts at \(startsAt.formatted(date: .omitted, time: .shortened))", systemImage: "clock")
          .foregroundStyle(.secondary)
        Spacer()
        Button("Start now") { vm.startsAt = nil }
      } else {
        ProgressView(value: vm.progress)
          .progressViewStyle(.linear)
          .accessibilityLabel("Converting")
          .accessibilityValue("\(vm.finished) of \(vm.total)")
        Text("\(vm.finished) of \(vm.total)")
          .font(.callout).monospacedDigit().foregroundStyle(.secondary)
          .fixedSize()
        Button { if vm.isPaused { vm.resume() } else { vm.pause() } } label: {
          // One width for both words, so Cancel stays under the pointer.
          Text(vm.isPaused ? "Resume" : "Pause").frame(minWidth: 56)
        }
      }
      Button("Cancel") { vm.cancel(model: model) }
    }
  }

  /// The button that converts, and beside it what the last batch cost once it
  /// is known. Measured, not promised.
  private var convertBar: some View {
    let said = vm.lastSaving ?? "\(Counting.counted(vm.files.count, "file", "files")): \(Counting.kinds(of: vm.files))"
    return HStack(spacing: 14) {
      Text(said)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
        .help(said)
      Spacer()
      Menu {
        StartChoices(batch: vm)
      } label: {
        Label(StartChoices.label(for: vm.startsAt), systemImage: "clock")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help("Start this conversion now, or later")
      convertButton
    }
  }

  /// Return presses it - but not from behind the maker, which covers this
  /// screen without taking it away.
  @ViewBuilder private var convertButton: some View {
    let button = Button(vm.convertTitle(selected: selected.count)) {
      openOptions(for: selected.isEmpty ? nil : selected)
    }
    .buttonStyle(.borderedProminent)
    .controlSize(.large)
    if model.presetEditor == nil {
      button.keyboardShortcut(.defaultAction)
    } else {
      button
    }
  }

  // MARK: - Doing it

  /// Adding files opens the sheet: the question "what should these become" is
  /// the whole reason the files were dropped, so it is asked straight away
  /// rather than waiting to be found in a toolbar.
  private func add(_ urls: [URL]) {
    let urls = model.takeFolders(from: urls)
    guard !urls.isEmpty else { return }
    let wasEmpty = vm.files.isEmpty
    vm.add(urls)
    guard !vm.files.isEmpty else { return }
    if wasEmpty {
      // A new batch starts from nothing but where its files go. The last
      // batch's choice is one press away, as "Same as last", instead of
      // riding along where it may not fit - a film's MOV · 1280×720 · HEVC
      // showed on the next song.
      vm.choice = vm.choice.cleared()
    }
    route()
  }

  private func remove(_ ids: Set<UUID>) {
    withAnimation(Motion.unlessStill(Motion.quick, isStill)) { vm.remove(ids, model: model) }
    selection.subtract(ids)
    if vm.files.isEmpty { vm.adhoc = nil }
  }

  /// What, if anything, to ask before converting what was just dropped.
  ///
  /// The rule is `ConfirmationLevel`'s, and the whole point of it is the first
  /// case: a drop whose outcome is already settled - the second batch through a
  /// preset chosen a minute ago, or a file the user renamed to say what they
  /// wanted - just runs. What is left is one question, not one per file.
  private func route() {
    // Files dropped while a batch is running join the list and wait their turn.
    // Routing them would start a second batch over the same files, which is two
    // conversions writing the same output names at once.
    // Nor while the maker is open over the list: they join what it converts.
    guard !vm.isProcessing, model.presetEditor == nil else { return }
    // A drop is about the whole list.
    scope = nil
    // Nothing chosen yet: the sheet is the question. Asked before "Replace
    // these files?", which a new batch kept from the last one's Overwrite
    // asked about a conversion nobody had picked.
    guard preset != nil else { openOptions(); return }

    let plans = targets.map {
      ConversionPlan(file: $0, preset: preset, destinationMode: vm.choice.destinationMode)
    }

    switch ConfirmationLevel.forBatch(plans) {
    case .silent:
      start()

    case .block:
      // Replacing or moving the originals, which has always been asked about.
      confirming = true

    case .confirm:
      // Nothing says what these should become yet: that question is the sheet,
      // and the sheet is the whole answer to it.
      if plans.contains(where: \.hasUndefinedRequiredParams) {
        openOptions()
      } else {
        asking = groups(from: plans)
      }
    }
  }

  /// One group per kind, standing for every file of that kind in the batch.
  private func groups(from plans: [ConversionPlan]) -> [ConfirmationGroup] {
    guard let preset else { return [] }

    var seen: [ConvertKind: (file: ProcessableFile, plan: ConversionPlan, count: Int)] = [:]
    for (file, plan) in zip(targets, plans) {
      guard let kind = file.convertKind else { continue }
      if var already = seen[kind] {
        already.count += 1
        // The one worth asking about represents the group; a silent file in a
        // group that also has a surprising one is not the file to show.
        if plan.confirmationLevel > already.plan.confirmationLevel {
          already.file = file
          already.plan = plan
        }
        seen[kind] = already
      } else {
        seen[kind] = (file, plan, 1)
      }
    }

    return seen
      .filter { $0.value.plan.confirmationLevel == .confirm }
      .map { kind, group in
        ConfirmationGroup(
          kind: kind,
          representative: group.file,
          count: group.count,
          preset: preset,
          plan: group.plan,
          destination: vm.choice.destinationURL
        )
      }
      .sorted { $0.kind.rawValue < $1.kind.rawValue }
  }

  private func clear() {
    vm.clear()
    vm.adhoc = nil
    selection = []
    scope = nil
  }

  /// The rows a conversion is about, from now until it starts.
  private func narrow(to files: [ProcessableFile]) {
    scope = files.count == vm.files.count ? nil : Set(files.map(\.id))
  }

  /// The sheet is the place where the user says what they want, so opening it
  /// puts them back in charge of the chain.
  /// - Parameter ids: the rows it is about; nil is all of them.
  private func openOptions(for ids: Set<UUID>? = nil) {
    scope = ids ?? vm.pendingScope
    vm.adhoc = nil
    vm.choice = vm.choice.cleared()
    showingOptions = true
  }

  /// Overwrite and Move both change what is already on disk, so they are worth
  /// a sentence before rather than an apology after.
  private func convert() {
    if vm.choice.destinationMode == .copyTo { start() } else { confirming = true }
  }

  /// The maker with these files in it, and back here however it is left.
  private func openMaker(_ files: [ProcessableFile]) {
    narrow(to: files)
    model.presetEditor = PresetEditorRequest(
      preset: vm.choice.draftForMaker,
      conversion: EditorConversion(
        sources: files,
        fitMode: model.settings.defaultFitMode,
        mode: vm.choice.destinationMode,
        destination: vm.choice.destinationURL,
        onBack: { take($0); showingOptions = true },
        onConvert: { take($0); convert() }
      )
    )
  }

  private func take(_ outcome: EditorConversion.Outcome) {
    vm.choice = vm.choice.edited(outcome.chain)
    vm.choice.destinationMode = outcome.mode
    vm.choice.destinationURL = outcome.destination
  }

  /// The last conversion of this kind, run on these files: the same chain and
  /// the same place, with the same question first if that place is over the
  /// originals.
  private func sameAsLast(_ files: [ProcessableFile]) {
    guard let last = LastConversions.offer(for: files) else { return }
    narrow(to: files)
    vm.adhoc = last.preset
    vm.choice.destinationMode = last.mode
    vm.choice.destinationURL = last.destination
    if last.mode == .copyTo { start() } else { confirming = true }
  }

  /// Files opened from the Dock or Open With: a drop, made elsewhere.
  private func takeOpened() {
    let urls = model.opened
    guard !urls.isEmpty else { return }
    model.opened = []
    add(urls)
  }

  /// Take a conversion handed over from somewhere else in the app - the same
  /// files or new ones, with the chain a past run used - and put it through the
  /// ordinary route, gate and confirmations included.
  private func take(_ pending: AppModel.PendingConversion) {
    // Never cleared while a batch runs: that emptied the rows mid-run. Files
    // dropped on a preset join what is already here.
    let files = model.takeFolders(from: pending.files, preset: pending.preset)
    model.pending = nil
    guard !files.isEmpty else { return }
    if pending.replacesList, !vm.isProcessing { vm.clear() }
    vm.add(files)
    vm.adhoc = pending.preset
    vm.choice.destinationMode = pending.mode
    vm.choice.destinationURL = pending.destination
    guard !vm.files.isEmpty else { return }
    route()
  }

  private func start() {
    // Several kinds, each made into what its kind most often becomes.
    let each = vm.adhoc == nil && vm.choice.isUsual
    guard let preset = each ? ConvertKind.eachUsual : preset else { return }
    let only = scope
    if !each {
      LastConversions.record(
        LastConversion(preset: preset, mode: vm.choice.destinationMode, destination: vm.choice.destinationURL),
        for: kinds
      )
    }
    scope = nil
    Task {
      await vm.convert(
        model: model,
        preset: preset,
        mode: vm.choice.destinationMode,
        destination: vm.choice.destinationURL,
        only: only,
        each: each ? ConvertKind.usualPreset : nil
      )
    }
  }

  private var replaceTitle: String {
    let isOne = targets.count == 1
    return vm.choice.destinationMode == .overwrite
      ? (isOne ? "Replace the original" : "Replace the originals")
      : (isOne ? "Move file" : "Move files")
  }

  private var summaryTitle: String {
    let count = targets.count
    return vm.choice.destinationMode == .overwrite
      ? (count == 1 ? "Replace this file?" : "Replace these \(count) files?")
      : (count == 1 ? "Move this file?" : "Move these \(count) files?")
  }

  /// What is about to happen, in the order it matters: what changes, where it
  /// goes, and whether anything can be got back.
  private var summary: String {
    var lines: [String] = []

    lines.append("\(Counting.counted(targets.count, "file", "files")), \(totalSize.sizeText)")

    if let preset {
      let chain = PresetChip.said(preset.actions).joined(separator: " · ")
      if !chain.isEmpty { lines.append(chain) }
    }

    switch vm.choice.destinationMode {
    case .overwrite:
      lines.append(
        model.settings.createBackupBeforeOverwrite
          ? "The originals are replaced. A copy of each is kept in Backups."
          : "The originals are replaced and not kept."
      )
    case .moveTo:
      lines.append("The originals are removed once each conversion succeeds.")
    case .copyTo:
      break
    }

    return lines.joined(separator: "\n")
  }

  /// The same panel as File ▸ Add Files…, so the two do the same thing.
  private func addFiles() {
    guard let urls = ForgeCommands.chooseFiles() else { return }
    add(urls)
  }
}

/// The sheets the Convert screen puts up, kept together so the screen reads as
/// what it shows.
private struct ConvertSheets<Options: View, Confirmation: View>: ViewModifier {
  @EnvironmentObject private var model: AppModel
  @Binding var showingOptions: Bool
  @Binding var asking: [ConfirmationGroup]
  @Binding var reviewing: ProcessableFile?
  @ViewBuilder let options: () -> Options
  @ViewBuilder let confirmation: () -> Confirmation
  let written: (URL) -> Void

  func body(content: Content) -> some View {
    content
      .sheet(isPresented: $showingOptions) { options() }
      .sheet(item: Binding(get: { model.droppedFolders.first }, set: { if $0 == nil, !model.droppedFolders.isEmpty { model.droppedFolders.removeFirst() } })) { dropped in
        FolderSheet(dropped: dropped)
      }
      .sheet(item: $reviewing) { file in
        RedactionReviewSheet(file: file, onFinish: written)
      }
      .sheet(isPresented: Binding(get: { !asking.isEmpty }, set: { if !$0 { asking = [] } })) { confirmation() }
  }
}
