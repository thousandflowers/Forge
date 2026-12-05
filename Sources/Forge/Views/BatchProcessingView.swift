import SwiftUI
import AppKit
import os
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
  @State private var showingOptions = false
  @State private var isTargeted = false
  @State private var confirming = false
  /// The conversions worth one question, one per kind. Empty means there is
  /// nothing to ask.
  @State private var asking: [ConfirmationGroup] = []
  /// The file being looked through for things to cover up. Redaction is not
  /// part of a conversion: it is irreversible, it needs a person to agree to
  /// every region, and it writes a copy of its own.
  @State private var reviewing: ProcessableFile?

  /// The kinds of file in the list. What the sheet offers is decided from this,
  /// so a PDF is asked different questions than a video.
  private var kinds: Set<ConvertKind> {
    Set(vm.files.compactMap { ConvertKind(fileType: $0.fileType) })
  }

  private var totalSize: Int64 {
    vm.files.reduce(0) { $0 + $1.fileSize }
  }

  private var preset: RulePreset? { vm.adhoc ?? vm.choice.resolved(against: model.presets) }

  var body: some View {
    VStack(spacing: 0) {
      if vm.files.isEmpty {
        dropZone
      } else {
        fileTable
      }
      // The bar is there whenever there are files, with the button that
      // converts them always in the same corner.
      if vm.isProcessing {
        Divider()
        processingBar
      } else if !vm.files.isEmpty {
        Divider()
        convertBar
      }

      if let skipped = vm.skipped {
        Divider()
        Label(skipped, systemImage: "exclamationmark.triangle")
          .font(.callout)
          .foregroundStyle(.secondary)
          .padding(.horizontal).padding(.vertical, 8)
      }

      // Where the need is: a file that would not open, and the tool that
      // opens it. Once it is in, the files are tried again.
      let openers = vm.openers
      if !openers.isEmpty {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          ForEach(openers, id: \.tool.id) { offer in
            ToolOfferRow(
              tool: offer.tool,
              because: "\(offer.names) needs \(offer.tool.name) to open. It adds \(offer.tool.adds).",
              installer: installer,
              then: { vm.retry(offer.urls) }
            )
          }
        }
        .padding(.horizontal).padding(.vertical, 8)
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
        RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
          .strokeBorder(Color.accentColor, lineWidth: 2.5)
          .padding(6)
          .allowsHitTesting(false)
      }
    }
    .animation(Motion.quick, value: isTargeted)
    // A run started from History arrives here. Both hooks are needed: the
    // screen may already be showing, or may be about to appear because
    // something set this.
    .onAppear {
      if let pending = model.pending { take(pending) }
      takeOpened()
    }
    .onChange(of: model.pending) { pending in if let pending { take(pending) } }
    .onChange(of: model.opened) { _ in takeOpened() }
    .navigationTitle("Convert")
    .toolbar {
      // Behind the maker these would act on a list nobody can see. Nothing to
      // clear is not a reason to show a disabled bin: it is a reason for there to
      // be no bin.
      ToolbarItem(placement: .primaryAction) {
        if model.presetEditor == nil, !vm.files.isEmpty {
          Button { clear() } label: { Label("Clear", systemImage: "trash") }
            .help("Clear the list")
            .disabled(vm.isProcessing)
        }
      }
      ToolbarItem(placement: .primaryAction) {
        if model.presetEditor == nil {
          // As dark as the others: drawn by itself it looked switched off.
          Button { addFiles() } label: { Label("Add Files", systemImage: "plus").foregroundStyle(Color(nsColor: .labelColor).opacity(0.65)) }
            .help("Add files")
        }
      }
    }
    .sheet(isPresented: $showingOptions) {
      QuickConvertSheet(
        kinds: kinds,
        sources: vm.files,
        presets: offeredPresets,
        choice: $vm.choice,
        sameAsLast: LastConversions.offer(for: vm.files),
        onSameAsLast: sameAsLast,
        onMore: openMaker,
        onConvert: convert
      )
    }
    .sheet(item: Binding(get: { model.droppedFolders.first }, set: { if $0 == nil, !model.droppedFolders.isEmpty { model.droppedFolders.removeFirst() } })) { dropped in
      FolderSheet(dropped: dropped)
    }
    .sheet(item: $reviewing) { file in
      RedactionReviewSheet(file: file) { written in
        model.remember(written)
        vm.lastSaving = "Covered copy written to \(written.lastPathComponent)."
      }
    }
    .sheet(isPresented: Binding(get: { !asking.isEmpty }, set: { if !$0 { asking = [] } })) {
      ConfirmationSheet(
        groups: asking,
        coordinator: model.coordinator,
        onConvert: {
          asking = []
          start()
        },
        onCancel: { asking = [] }
      )
    }
    .confirmationDialog(summaryTitle, isPresented: $confirming) {
      Button(vm.choice.destinationMode == .overwrite ? "Replace Files" : "Move Files", role: .destructive) {
        start()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(summary)
    }
  }

  private var dropZone: some View {
    let shape = RoundedRectangle(cornerRadius: Metrics.blockRadius, style: .continuous)
    return VStack(spacing: 14) {
      FileFan(isOpen: isTargeted)
      Text("Drop files to convert").font(.title2.weight(.semibold))
      Button { addFiles() } label: { Label("Choose Files…", systemImage: "folder") }
        .controlSize(.large)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(shape.fill(Color.accentColor.opacity(isTargeted ? 0.08 : 0)))
    .overlay(DropBorder(isLit: isTargeted))
    .padding(20)
    .contentShape(Rectangle())
  }

  /// The sentence for a file that failed or was left alone, if there is one.
  private func failureReason(_ f: ProcessableFile) -> String? {
    guard let status = vm.statusMap[f.id], status == .failed || status == .skipped else { return nil }
    return vm.failures[f.id]
  }

  private var fileTable: some View {
    Table(vm.files.sorted(using: sortOrder), sortOrder: $sortOrder) {
      TableColumn("File", value: \.fileName) { f in
        VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) {
          PreviewImage(url: f.url, maxPixels: 64)
            .frame(width: 24, height: 24)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            // A white picture on a white list has no edge of its own.
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            .accessibilityHidden(true)
          Text(f.fileName)
            .lineLimit(1)
            .truncationMode(.middle)
        }
          // Why it failed, whole, under the file it is about (#65): cut off in
          // the Status column it was the part of the sentence nobody saw.
          if let reason = failureReason(f) {
            Text(reason)
              .font(.caption)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
              .padding(.leading, 32)
          }
        }
          .frame(minHeight: 30)
          .contextMenu {
            // Images only: Vision reads pictures, and offering this for a CSV
            // would be a menu item that finds nothing every time.
            if FormatCatalog.isReadableImage(f.fileType) {
              Button("Review for Redaction…") { reviewing = f }
            }
            if CutModel(file: f) != nil { Button("Cut…") { model.cut(f) } }
          }
      }
      .width(min: 180, ideal: 300)
      TableColumn("Type", value: \.kindName) { f in
        Text(f.kindName)
          .foregroundStyle(.secondary)
      }
      .width(min: 110, ideal: 140)
      TableColumn("Size", value: \.fileSize) { f in
        Text(f.fileSize.formatted(.byteCount(style: .file)))
          .foregroundStyle(.secondary).monospacedDigit()
      }
      TableColumn("Dimensions") { f in
        Text(f.dimensions.map { "\($0.width) × \($0.height)" } ?? "—").foregroundStyle(.secondary)
      }
      TableColumn("Status") { f in
        // Nothing until there is something to say: a list that has not been
        // converted is not a list of pending files.
        let status = vm.statusMap[f.id]
        HStack(spacing: 6) {
          if status == .processing, let fraction = vm.fileProgress[f.id] {
            ProgressView(value: fraction).progressViewStyle(.linear).frame(maxWidth: 120)
          } else if let status {
            status.label
          }
          // One file taking too long is a file, not a batch.
          if vm.isProcessing, status == .processing || status == nil {
            Button { vm.cancel(f, model: model) } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Stop converting this one")
            // Without it VoiceOver reads the symbol's own name: "Close".
            .accessibilityLabel(Text("Stop converting \(f.fileName)"))
          }
        }
      }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: false))
  }

  private var processingBar: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 14) {
        ProgressView(value: vm.progress).progressViewStyle(.linear)
        Button(vm.isPaused ? "Resume" : "Pause") {
          if vm.isPaused { vm.resume() } else { vm.pause() }
        }
        Button("Cancel") { vm.cancel(model: model) }
      }
      if vm.isPaused {
        Label(
          "Paused. Files already converting finish; nothing new starts.",
          systemImage: "pause.circle"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      if let throttle = vm.throttle {
        Label(throttle, systemImage: "thermometer.medium")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding()
  }

  /// The button that converts, and beside it what the last batch cost once it
  /// is known. Measured, not promised.
  private var convertBar: some View {
    HStack(spacing: 14) {
      if let saving = vm.lastSaving {
        Text(saving).font(.callout).foregroundStyle(.secondary)
      }
      Spacer()
      Menu {
        StartChoices(batch: vm)
      } label: {
        Label(vm.startsAt.map { "Starts at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Start now", systemImage: "clock")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help("Start this conversion now, or later")
      Button(vm.convertTitle) { openOptions() }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
    .padding()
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
      // batch's choice is one press away, as "Same as Last", instead of
      // riding along where it may not fit - a film's MOV · 1280×720 · HEVC
      // showed on the next song.
      vm.choice = vm.choice.cleared()
    }
    route()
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
    // Nothing chosen yet: the sheet is the question. Asked before "Replace
    // these files?", which a new batch kept from the last one's Overwrite
    // asked about a conversion nobody had picked.
    guard preset != nil else { openOptions(); return }

    let plans = vm.files.map {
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
    for (file, plan) in zip(vm.files, plans) {
      guard let kind = ConvertKind(fileType: file.fileType) else { continue }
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

  /// The presets the sheet shows: the ones that take at least one of these
  /// files, and whose format every one of them can become. Decided here as
  /// well as in the sheet, because this list is also what a choice carried
  /// over from the last batch is checked against.
  private var offeredPresets: [RulePreset] {
    model.usablePresets.filter { preset in
      vm.files.contains { preset.accepts($0.url) } && preset.suits(kinds) && preset.suits(vm.files)
    }
  }

  private func clear() {
    vm.clear()
    vm.adhoc = nil
  }

  /// The sheet is the place where the user says what they want, so opening it
  /// puts them back in charge of the chain.
  private func openOptions() {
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
  private func openMaker() {
    model.presetEditor = PresetEditorRequest(
      preset: vm.choice.draftForMaker,
      conversion: EditorConversion(
        sources: vm.files,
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
  private func sameAsLast() {
    guard let last = LastConversions.offer(for: vm.files) else { return }
    vm.adhoc = last.preset
    vm.choice.destinationMode = last.mode
    vm.choice.destinationURL = last.destination
    if last.mode == .copyTo { start() } else { confirming = true }
  }

  /// Take a conversion handed over from somewhere else in the app - the same
  /// files or new ones, with the chain a past run used - and put it through the
  /// ordinary route, gate and confirmations included.
  /// Files opened from the Dock or Open With: a drop, made elsewhere.
  private func takeOpened() {
    let urls = model.opened
    guard !urls.isEmpty else { return }
    model.opened = []
    add(urls)
  }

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
    guard let preset else { return }
    LastConversions.record(
      LastConversion(preset: preset, mode: vm.choice.destinationMode, destination: vm.choice.destinationURL),
      for: kinds
    )
    Task {
      await vm.convert(
        model: model,
        preset: preset,
        mode: vm.choice.destinationMode,
        destination: vm.choice.destinationURL
      )
    }
  }

  private var summaryTitle: String {
    vm.choice.destinationMode == .overwrite
      ? (vm.files.count == 1 ? "Replace this file?" : "Replace these \(vm.files.count) files?")
      : (vm.files.count == 1 ? "Move this file?" : "Move these \(vm.files.count) files?")
  }

  /// What is about to happen, in the order it matters: what changes, where it
  /// goes, and whether anything can be got back.
  private var summary: String {
    var lines: [String] = []

    lines.append("\(vm.files.count) file\(vm.files.count == 1 ? "" : "s"), \(totalSize.formatted(.byteCount(style: .file)))")

    if let preset {
      let chain = preset.actions.map(PresetChip.text).joined(separator: " · ")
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

  private func addFiles() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    // A folder is converted whole, as its name and its folders' names say.
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    if panel.runModal() == .OK { add(panel.urls) }
  }
}

@MainActor
final class BatchViewModel: ObservableObject {
  @Published var files: [ProcessableFile] = []
  /// Put here, and nothing done about them yet.
  var waiting: Int { files.filter { statusMap[$0.id] == nil }.count }
  /// What they should become, kept with them.
  @Published var choice = ConvertChoice()
  /// A chain handed to the screen rather than chosen on it - a row in history
  /// asking to be run again. It is not one of the saved presets, so it cannot
  /// be looked up by id, and it stands until the user opens the sheet and says
  /// something else.
  @Published var adhoc: RulePreset?
  @Published var statusMap: [UUID: ProcessingStatus] = [:]
  /// Why a file failed, as the engine said it. The row used to say "Failed"
  /// and nothing else, with the reason thrown away.
  @Published var failures: [UUID: String] = [:]
  @Published var fileProgress: [UUID: Double] = [:]
  @Published var isProcessing = false
  /// When to begin, where that is not now.
  @Published var startsAt: Date?
  @Published var progress: Double = 0
  /// What the last batch actually cost, once it is known. Guessing beforehand
  /// would be a guess; this is measured.
  @Published var lastSaving: String?
  /// Whether the files on screen have been through a batch.
  @Published private var hasConverted = false

  var convertTitle: String { hasConverted ? "Convert Again…" : "Convert…" }

  /// What was dropped and not taken, and why. Files Forge cannot open used to
  /// be discarded without a word: drop ten and see seven, with nothing to say
  /// which three were missing or what was wrong with them.
  @Published var skipped: String?

  /// Whether the queue is holding back new files.
  @Published var isPaused = false
  /// Why the engine has backed off, when it has, in the user's words.
  @Published var throttle: String?

  private let cancellation = OSAllocatedUnfairLock(initialState: false)
  /// Rows somebody stopped by hand. A row waiting its turn has no task to
  /// cancel yet, so the batch asks this before starting it.
  private let stopped = OSAllocatedUnfairLock(initialState: Set<UUID>())

  func add(_ urls: [URL]) {
    // What the last batch cost describes files that are no longer the ones on
    // screen, so it stops being shown the moment the batch changes.
    lastSaving = nil
    skipped = nil

    var known = Set(files.map(\.url))
    var added: [ProcessableFile] = []
    var unreadable: [URL] = []

    for url in urls {
      guard let file = try? ProcessableFile(url: url) else {
        unreadable.append(url)
        continue
      }
      // Looked up, not looked for: five thousand of them held the window still
      // for seconds.
      guard known.insert(file.url).inserted else { continue }
      added.append(file)
    }

    files.append(contentsOf: added)
    if !added.isEmpty { hasConverted = false }
    loadVideoDimensions(for: added)
    skipped = Self.describe(unreadable)
    // Turned away, or taken in with nothing that can read it - an old Word
    // file is a file macOS can name and Forge cannot open.
    let unopened = added.filter { file in !Conversions.processors.contains { $0.canProcess(file) } }.map(\.url)
    turnedAway = unreadable + unopened
  }

  /// What was turned away, kept so it can be tried again once a tool is in.
  @Published private(set) var turnedAway: [URL] = []

  struct Opener {
    let tool: ExternalTool
    let urls: [URL]
    var names: String {
      urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) of these files"
    }
  }

  /// For each tool that would open something turned away, which files.
  var openers: [Opener] {
    var grouped: [String: (tool: ExternalTool, urls: [URL])] = [:]
    for url in turnedAway {
      guard let tool = ToolOffers.opener(for: url) else { continue }
      grouped[tool.binary, default: (tool, [])].urls.append(url)
    }
    return grouped.values.map { Opener(tool: $0.tool, urls: $0.urls) }.sorted { $0.tool.name < $1.tool.name }
  }

  /// Once a tool is in, the files it opens are taken in again.
  func retry(_ urls: [URL]) {
    files.removeAll { file in urls.contains(file.url) }
    add(urls)
  }

  /// The files that were turned away, named by what they are rather than
  /// counted: "Forge cannot open .zzz" is something to act on.
  static func describe(_ unreadable: [URL]) -> String? {
    guard !unreadable.isEmpty else { return nil }

    let kinds = Set(unreadable.map { $0.pathExtension.lowercased() })
      .filter { !$0.isEmpty }
      .sorted()
      .map { ".\($0)" }

    let what = kinds.isEmpty ? "those files" : kinds.joined(separator: ", ")
    return unreadable.count == 1
      ? "\(unreadable[0].lastPathComponent) was not added: Forge cannot open \(what)."
      : "\(unreadable.count) files were not added: Forge cannot open \(what)."
  }

  /// Video sizes need the asset opened, which is far too slow to do for every
  /// file while the drop is being handled. They fill in as they arrive.
  private func loadVideoDimensions(for added: [ProcessableFile]) {
    for file in added where file.dimensions == nil {
      Task { [weak self] in
        guard let size = await ProcessableFile.videoDimensions(url: file.url, type: file.fileType) else { return }
        guard let self, let index = self.files.firstIndex(where: { $0.id == file.id }) else { return }
        self.files[index].dimensions = size
      }
    }
  }

  func clear() {
    files.removeAll()
    statusMap.removeAll()
    failures.removeAll()
    fileProgress.removeAll()
    progress = 0
    lastSaving = nil
    hasConverted = false
  }

  /// Stop starting new files. The ones already converting finish: a native
  /// encode cannot be frozen halfway, and a button that claimed to would be
  /// lying about what happened to the file.
  func pause() {
    isPaused = true
    Task { await BatchEngine.shared.pause() }
  }

  func resume() {
    isPaused = false
    Task { await BatchEngine.shared.resume() }
  }

  /// Stop one file. The rest of the batch carries on.
  func cancel(_ file: ProcessableFile, model: AppModel) {
    statusMap[file.id] = .cancelled
    fileProgress.removeValue(forKey: file.id)
    stopped.withLock { _ = $0.insert(file.id) }
    let coordinator = model.coordinator
    Task { await coordinator.cancel(file.id) }
  }

  func cancel(model: AppModel) {
    // The flag stops new files from being started; cancelling the coordinator
    // stops the ones already running. Doing only the second let the loop keep
    // queueing work after the user asked it to stop.
    cancellation.withLock { $0 = true }
    let coordinator = model.coordinator
    Task { await coordinator.cancelAll() }
  }

  func convert(model: AppModel, preset: RulePreset, mode: DestinationMode, destination: URL?) async {
    // Two batches over one list would race for the same output names, and the
    // second would report files the first is still writing.
    guard !files.isEmpty, !isProcessing else { return }

    let cancellation = self.cancellation
    cancellation.withLock { $0 = false }
    let stopped = self.stopped
    stopped.withLock { $0.removeAll() }
    isPaused = false
    await BatchEngine.shared.resume()
    isProcessing = true
    progress = 0
    fileProgress.removeAll()
    statusMap.removeAll()
    failures.removeAll()
    lastSaving = nil
    defer { isProcessing = false }

    // Not yet, where it was asked for later. Stopped in the meantime it is not
    // begun at all.
    while let startsAt, startsAt > Date(), !cancellation.withLock({ $0 }) { try? await Task.sleep(nanoseconds: 500_000_000) }
    self.startsAt = nil
    guard !cancellation.withLock({ $0 }) else { return }

    let total = files.count
    let coordinator = model.coordinator
    let limit = await coordinator.maxConcurrentNative

    // Progress arrives far more often than the screen can use, so it is
    // coalesced before hopping to the main actor rather than after.
    let gates = OSAllocatedUnfairLock(initialState: [UUID: Double]())
    let outputs = OSAllocatedUnfairLock(initialState: [URL]())

    // What the engine is doing about the state of the Mac, asked for rather
    // than pushed: it changes on the order of seconds, and a batch that
    // redrew the screen every time the temperature moved would be worse than
    // one that noticed a moment late.
    let watching = Task { [weak self] in
      while !Task.isCancelled {
        let pressure = await BatchEngine.shared.currentPressure
        await MainActor.run { self?.throttle = pressure == .none ? nil : pressure.reason }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
    defer { watching.cancel() }

    // What is added while it works is worked on as well, the same way.
    var begun: Set<UUID> = []
    while !cancellation.withLock({ $0 }) {
      let next = files.filter { !begun.contains($0.id) }
      guard !next.isEmpty else { break }
      begun.formUnion(next.map(\.id))
      _ = await Batch.run(
      next,
      preset: preset,
      mode: mode,
      destination: destination,
      limit: limit,
      coordinator: coordinator,
      shouldContinue: { !cancellation.withLock { $0 } },
      isCancelled: { id in stopped.withLock { $0.contains(id) } }
    ) { [weak self] event in
      if case .progress(let id, let fraction) = event {
        let rounded = (fraction * 100).rounded() / 100
        // Only a value that moved gets through, per file.
        guard gates.withLock({ last in
          if last[id] == rounded { return false }
          last[id] = rounded
          return true
        }) else { return }
      }
      // Every file written, not the first one: the measured saving at the end
      // of a batch counted one output of a two-format conversion and called it
      // the total.
      if case .finished(_, _, _, let written, _) = event, !written.isEmpty {
        outputs.withLock { $0.append(contentsOf: written) }
      }
      Task { @MainActor [weak self] in self?.apply(event, of: max(total, self?.files.count ?? total), in: model) }
    }
    }

    watching.cancel()
    throttle = nil
    hasConverted = true
    // Against the files that were converted. Counting the ones that were
    // stopped or failed as "before" made two finished films out of four read
    // as 94% smaller.
    lastSaving = Self.saving(
      from: outputs.withLock { $0 },
      sources: files.filter { statusMap[$0.id] == .completed },
      isSomethingElse: files.contains { preset.tools(for: $0).contains(where: \.makesSomethingElse) }
    )
    await model.refreshHistory()

    if model.settings.notifyWhenFinished, !cancellation.withLock({ $0 }) {
      let finished = statusMap.values
      await Notifier.batchFinished(
        converted: finished.filter { $0 == .completed }.count,
        failed: finished.filter { $0 == .failed }.count
      )
    }
    // Stopped by hand is not finished.
    if !cancellation.withLock({ $0 }) { model.settings.whenFinished.run(outputs.withLock { $0 }) }
  }

  /// What the batch cost, compared with what went in. A pure reading of file
  /// sizes, so it belongs to nobody's actor.
  /// - Parameter isSomethingElse: what was made is not the files in another form.
  nonisolated static func saving(from outputs: [URL], sources: [ProcessableFile], isSomethingElse: Bool = false) -> String? {
    guard !outputs.isEmpty else { return nil }
    let before = sources.reduce(Int64(0)) { $0 + $1.fileSize }
    let after = outputs.reduce(Int64(0)) { total, url in
      let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int64
      return total + (size ?? 0)
    }
    guard before > 0, after > 0 else { return nil }

    let written = after.formatted(.byteCount(style: .file))
    if isSomethingElse { return "\(written) written" }
    let change = Int(((Double(before) - Double(after)) / Double(before) * 100).rounded())
    if change > 0 { return "\(written) written, \(change)% smaller" }
    if change < 0 { return "\(written) written, \(-change)% larger" }
    return "\(written) written"
  }

  private func apply(_ event: Batch.Event, of total: Int, in model: AppModel) {
    switch event {
    case .started(let id):
      statusMap[id] = .processing

    case .progress(let id, let fraction):
      fileProgress[id] = fraction

    case .finished(let id, let status, let output, _, let error):
      statusMap[id] = status
      failures[id] = status == .failed || status == .skipped ? error : nil
      fileProgress[id] = status == .completed ? 1 : 0
      if let output { model.remember(output) }
      let done = statusMap.values.filter { $0 != .pending && $0 != .processing }.count
      progress = total > 0 ? Double(done) / Double(total) : 0
    }
  }

}

private extension ProcessableFile {
  /// What the Type column shows and sorts by.
  var kindName: String { fileType.localizedDescription ?? fileType.preferredFilenameExtension ?? "—" }
}

/// When the next conversion starts.
struct StartChoices: View {
  @ObservedObject var batch: BatchViewModel

  var body: some View {
    Button(batch.startsAt == nil ? "✓ Now" : "Now") { batch.startsAt = nil }
    ForEach([15, 60, 180, 480], id: \.self) { minutes in
      Button(minutes < 60 ? "In \(minutes) minutes" : "In \(minutes / 60) \(minutes == 60 ? "hour" : "hours")") {
        batch.startsAt = Date().addingTimeInterval(Double(minutes) * 60)
      }
    }
    if let startsAt = batch.startsAt { Text("At \(startsAt.formatted(date: .omitted, time: .shortened))") }
  }
}
