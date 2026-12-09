import SwiftUI
import UniformTypeIdentifiers

/// A request to open the editor: a preset to change, or nil for a new one.
struct PresetEditorRequest: Identifiable {
  let id = UUID()
  let preset: RulePreset?
  /// Files to convert once, when it was opened from Quick convert.
  var conversion: EditorConversion? = nil
  /// What it is in the Store, which stays as it is whatever is done here.
  var offer: PresetOffer? = nil
}

/// A preset that is not in the list yet.
struct PresetOffer: Equatable {
  let isInstalled: Bool
  /// What it needs that this Mac has not got.
  let tool: ExternalTool?

  var installTitle: String { tool.map { "Install with \($0.name)" } ?? "Install" }
}

/// What is selected on the canvas: a step at any depth, or a question.
enum EditorSelection: Hashable {
  case step(UUID)
  case question(UUID)
}

/// The preset editor, laid out the way Shortcuts lays out an automation: the
/// files that come in at the top, the steps they go through stacked under it,
/// and on the right the library of blocks that can be added.
///
/// It takes the whole window. The first block is the input and cannot be
/// removed: a preset with nothing coming in is not a preset. The window's
/// toolbar is the editor's own while it is open: Cancel (Close when nothing
/// changed) and Save. Every edit on the canvas can be undone.
struct PresetEditorView: View {
  let existing: RulePreset?
  let conversion: EditorConversion?
  let offer: PresetOffer?
  let onSave: (RulePreset) -> Void
  let onClose: () -> Void

  @StateObject var document: EditorDocument
  @State var name: String
  @State var description: String
  @State var search = ""
  @State var confirmingDiscard = false
  @State var destinationMode: DestinationMode
  @State var destinationURL: URL?
  /// A fork about to be removed with steps in its arms, waiting for a yes.
  @State var removingFork: UUID?
  /// A save waiting for a yes, because steps that do nothing for this kind
  /// would be left out of it.
  @State var pendingSave: (() -> Void)?
  /// Whether Save has been pressed: "Give it a name" waits until then.
  @State var triedSave = false
  /// A habit was taken from the strip: it is not offered again.
  @State var startedFromHabit = false
  @State var selection: EditorSelection?
  @FocusState var focus: Field?

  enum Field: Hashable { case name, description, canvas }
  @EnvironmentObject var model: AppModel
  @Environment(\.undoManager) var undo
  @Environment(\.accessibilityReduceMotion) var isStill
  /// The original and the step being compared big, from the Preview.
  @State var compared: Compared?

  struct Compared: Equatable {
    let original: PreviewRunner.Step
    let step: PreviewRunner.Step
  }
  /// Where a dragged block would land: a step's id, or `end`.
  @State var dropTarget: DropSpot?

  enum DropSpot: Equatable {
    case before(UUID)
    case endOf(UUID)

    /// The step or branch the spot is on, for the no-dropping-into-yourself check.
    var target: UUID {
      switch self {
      case .before(let id), .endOf(let id): return id
      }
    }

    var isBefore: Bool { if case .before = self { return true } else { return false } }
  }

  /// The canvas itself, as a container: the end of the top-level chain.
  static let rootID = UUID()

  init(
    preset: RulePreset?,
    conversion: EditorConversion? = nil,
    offer: PresetOffer? = nil,
    onSave: @escaping (RulePreset) -> Void,
    onClose: @escaping () -> Void
  ) {
    self.existing = preset
    self.conversion = conversion
    self.offer = offer
    self.onSave = onSave
    self.onClose = onClose
    _destinationMode = State(initialValue: conversion?.mode ?? .copyTo)
    _destinationURL = State(initialValue: conversion?.destination)
    _name = State(initialValue: preset?.name ?? "")
    _description = State(initialValue: preset?.description ?? "")
    _document = StateObject(wrappedValue: EditorDocument(Self.start(preset, conversion)))
  }

  /// The canvas as it opens: the preset taken apart into blocks.
  static func start(_ preset: RulePreset?, _ conversion: EditorConversion?) -> EditorState {
    let actions = preset?.actions ?? []
    let chosen = actions.compactMap { action -> OutputFormat? in
      guard case .convertFormat(let to) = action else { return nil }
      return OutputFormat(type: to)
    }
    return EditorState(
      category: conversion?.category ?? preset?.category ?? .image,
      formats: chosen,
      steps: actions.filter { if case .convertFormat = $0 { return false } else { return true } }.map(Action.init),
      questions: (preset?.parameters ?? []).map(Question.init),
      nameTemplate: preset?.nameTemplate ?? "",
      showsFormats: conversion != nil || !chosen.isEmpty,
      showsTemplate: !(preset?.nameTemplate ?? "").isEmpty,
      inputFormats: Set(preset?.inputFormats ?? []),
      nameTrigger: preset?.nameTrigger ?? "",
      gate: preset?.gate
    )
  }

  var state: EditorState { document.state }
  var category: PresetCategory { state.category }
  var steps: [Action] { state.steps }

  var body: some View {
    VStack(spacing: 0) {
      if let conversion {
        conversionBar(conversion)
        Divider()
      }
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          // Under the traffic lights, where a window says what it is, and with
          // it the way out: Close and Save sat small in the far corner, over
          // the library, and were looked for.
          if conversion == nil {
            header
            Divider()
          }
          let habits = startingHabits
          if !habits.isEmpty {
            HabitStrip(habits: habits, pick: start(from:))
            Divider()
          }
          canvas
          // The sample file after each step, small; click for the big view.
          PreviewStrip(preset: draft(), coordinator: model.coordinator, own: conversion?.sources.first) { original, step in
            withAnimation(Motion.unlessStill(Motion.quick, isStill)) { compared = Compared(original: original, step: step) }
          }
        }
        Divider()
        library
      }
    }
    .overlay {
      if let compared {
        PreviewCompare(original: compared.original, step: compared.step) {
          withAnimation(Motion.unlessStill(Motion.quick, isStill)) { self.compared = nil }
        }
        .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(nsColor: .windowBackgroundColor))
    .background(keyboardMoves)
    .navigationTitle(windowTitle)
    // On the root, not on a button of one bar: Quick convert has the other
    // bar, and the × on a busy fork did nothing there.
    .confirmationDialog("Remove this fork and everything in its arms?", isPresented: Binding(get: { removingFork != nil }, set: { if !$0 { removingFork = nil } })) {
      Button("Remove fork and arms", role: .destructive) {
        if let id = removingFork { remove(id) }
        removingFork = nil
      }
      Button("Keep it", role: .cancel) { removingFork = nil }
    } message: {
      Text("The steps inside its arms go with it. ⌘Z brings them back.")
    }
    .confirmationDialog("Discard the changes to this preset?", isPresented: $confirmingDiscard) {
      Button("Discard changes", role: .destructive, action: close)
      Button("Keep editing", role: .cancel) {}
    } message: {
      Text("What you changed here has not been saved.")
    }
    .confirmationDialog(leftOutQuestion, isPresented: Binding(get: { pendingSave != nil }, set: { if !$0 { pendingSave = nil } })) {
      Button("Save without them") { pendingSave?(); pendingSave = nil }
      Button("Keep editing", role: .cancel) { pendingSave = nil }
    } message: {
      Text("They do nothing for \(category.noun) files, so the preset leaves them out. Switch the kind back to keep them.")
    }
    .onAppear {
      // A new preset starts at its name; the reason it cannot be saved waits.
      if existing == nil, conversion == nil { DispatchQueue.main.async { focus = .name } }
      model.editorTitle = windowTitle
    }
    // The screen under the editor names the window too, and would win.
    .onChange(of: windowTitle) { model.editorTitle = $0 }
    .onDisappear {
      document.forget(undo)
      model.editorTitle = nil
    }
  }

  /// What is done often, offered to a new preset until one is taken.
  private var startingHabits: [Habit] {
    guard existing == nil, conversion == nil, offer == nil, !startedFromHabit else { return [] }
    return HabitStrip.offered(model.habits())
  }

  /// Filled with what is done often, under its name: everything can still be
  /// changed before it is saved, and ⌘Z empties it again.
  private func start(from habit: Habit) {
    document.change("Start from \(habit.title)", undo: undo) { $0 = Self.start(habit.preset, nil) }
    rename(Self.name(typed: name, habit: habit.title))
    startedFromHabit = true
  }

  /// The habit's name, unless one was typed: that one is somebody's.
  static func name(typed: String, habit: String) -> String {
    typed.trimmingCharacters(in: .whitespaces).isEmpty ? habit : typed
  }

  /// In the same ⌘Z as the steps it came with, and back with ⌘⇧Z.
  private func rename(_ new: String) {
    let old = name
    guard new != old else { return }
    name = new
    undo?.registerUndo(withTarget: document) { _ in rename(old) }
  }

  private var windowTitle: String {
    if let conversion { return "Convert \(conversion.title)" }
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty ? "New preset" : trimmed
  }

  // MARK: - Header

  private var header: some View {
    HStack(spacing: 10) {
      Text(windowTitle)
        .font(.title2.weight(.semibold))
        .lineLimit(1)
        .truncationMode(.tail)
      Spacer(minLength: 16)
      toolbarActions
    }
    .controlSize(.large)
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }

  // MARK: - Toolbar

  /// Cancel, or Close when there is nothing to lose, and Save; or, for a
  /// preset from the Store, the ways to install it.
  @ViewBuilder
  private var toolbarActions: some View {
    Button(isDirty ? "Cancel" : "Close") {
      if isDirty { confirmingDiscard = true } else { close() }
    }
    // While the Preview's big view is up, Esc is its: two cancel actions in
    // one window meant Esc closed neither.
    .keyboardShortcut(compared == nil ? .cancelAction : nil)
    .help(isDirty ? "Close without saving" : "Close the editor")

    if let offer {
      if isDirty, let existing {
        Button("Install original") { install(existing, offer) }.disabled(offer.isInstalled)
        Button("Install with changes") { confirmingLeftOut { install(draft(), offer) } }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut("s", modifiers: .command)
          .disabled(cannotSave != nil)
          .help(cannotSave ?? "Install it as you changed it (⌘S)")
      } else {
        Button(offer.isInstalled ? "Installed" : offer.installTitle) { if let existing { install(existing, offer) } }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut("s", modifiers: .command)
          .disabled(offer.isInstalled)
      }
    } else {
      // ⌘S, not Return: Return in the name field used to save a preset that
      // was not finished being written.
      Button("Save", action: attemptSave)
        .buttonStyle(.borderedProminent)
        .keyboardShortcut("s", modifiers: .command)
        .disabled(unsound != nil)
        .help(unsound ?? "Save the preset (⌘S)")
    }
  }

  /// The top bar with files in the maker: back, keep it, or convert once.
  private func conversionBar(_ conversion: EditorConversion) -> some View {
    let needsFolder = destinationMode == .moveTo && destinationURL == nil
    return ConversionBar(
      title: conversion.title,
      suggestedName: conversion.sources.first.map {
        ProcessingHistory.describedName(for: $0.url, actions: draft().actions)
      } ?? "",
      blocked: unsound ?? (needsFolder ? "Choose a folder to go to" : nil),
      unsound: unsound,
      escGoesBack: compared == nil,
      back: { close(); conversion.onBack(outcome) },
      save: { name in
        var preset = draft()
        preset.name = name
        // What the preset it started from said about itself, which this no
        // longer is; and one word cannot start two presets.
        preset.description = ""
        if model.presets.contains(where: { $0.nameTrigger == preset.nameTrigger }) { preset.nameTrigger = nil }
        model.install(preset)
      },
      convert: { close(); conversion.onConvert(outcome) }
    )
  }

  private var outcome: EditorConversion.Outcome {
    .init(chain: draft(), mode: destinationMode, destination: destinationURL)
  }

  // MARK: - Whether it can be saved

  /// Why Save is off, in the words the button shows. `nil` means it is on.
  var cannotSave: String? {
    name.trimmingCharacters(in: .whitespaces).isEmpty ? "Give it a name" : unsound
  }

  /// What is wrong with the chain itself, whatever it is called.
  var unsound: String? {
    if !keysAreSound { return "Every question needs its own name" }
    let kept = keptSteps
    let hasSplit = kept.contains { if case .split = $0.operation { return true } else { return false } }
    let hasJoinOrMerge = kept.contains { if case .join = $0.operation { return true }; if case .merge = $0.operation { return true }; return false }
    if hasJoinOrMerge && !hasSplit { return "A join or a merge needs a split before it" }
    let doesSomething = !kept.isEmpty || !keptFormats.isEmpty || !state.questions.isEmpty
      || (state.showsTemplate && !state.nameTemplate.trimmingCharacters(in: .whitespaces).isEmpty)
    if !doesSomething {
      return state.showsFormats ? "Pick a format, or add a step" : "Add a block: with none it would only copy the file"
    }
    return nil
  }

  /// Every question has a key, and no two share one: the key is what a name
  /// template spends, and two questions under one key answer as one.
  private var keysAreSound: Bool {
    let keys = state.parameters.map(Self.normalKey)
    return !keys.contains("") && Set(keys).count == keys.count
  }

  func keyIsSound(_ parameter: PresetParameter) -> Bool {
    let key = Self.normalKey(parameter)
    return !key.isEmpty && state.parameters.filter { Self.normalKey($0) == key }.count == 1
  }

  private static func normalKey(_ parameter: PresetParameter) -> String {
    parameter.key.trimmingCharacters(in: .whitespaces).lowercased()
  }

  /// The formats chosen that this kind of preset can write. The others stay
  /// on the canvas, dimmed, in case the kind changes back.
  var keptFormats: [OutputFormat] {
    guard document.hasChangedKind else { return state.formats }
    let offered = Set(offeredFormats)
    return state.formats.filter(offered.contains)
  }

  /// The steps Save keeps: all of them, unless the kind changed.
  var keptSteps: [Action] {
    document.hasChangedKind ? steps.keeping(applicableTo: category) : steps
  }

  /// How many blocks Save would leave out for doing nothing for this kind.
  var leftOutCount: Int {
    (document.hasChangedKind ? steps.countNotApplying(to: category) : 0) + state.formats.count - keptFormats.count
  }

  private var leftOutQuestion: String {
    leftOutCount == 1 ? "Save without the step that doesn't apply?" : "Save without the \(leftOutCount) steps that don't apply?"
  }

  // MARK: - Saving

  /// Whether anything differs from what was opened, dimmed blocks included.
  /// A new preset with nothing typed is not dirty; a new preset with a name is.
  var isDirty: Bool {
    let now = draft(keepingAll: true)
    guard let existing else {
      return !now.name.isEmpty || !now.description.isEmpty || !now.actions.isEmpty
        || !now.parameters.isEmpty || now.nameTemplate != nil || now.inputFormats != nil || now.nameTrigger != nil || now.gate != nil
    }
    return now.name != existing.name || now.description != existing.description
      || now.category != existing.category || now.actions != existing.actions
      || now.parameters != existing.parameters || now.nameTemplate != existing.nameTemplate
      || now.inputFormats != existing.inputFormats || now.nameTrigger != existing.nameTrigger || now.gate != existing.gate
  }

  /// The preset as it stands on the canvas. What does nothing for its kind is
  /// left out, unless `keepingAll`, which is for telling whether it changed.
  func draft(keepingAll: Bool = false) -> RulePreset {
    let formats = keepingAll ? state.formats : keptFormats
    let chain = keepingAll ? steps : keptSteps
    var preset = RulePreset(
      id: existing?.id ?? UUID(),
      name: name.trimmingCharacters(in: .whitespaces),
      description: description,
      category: category,
      actions: formats.compactMap { $0.type.map { Operation.convertFormat(to: $0) } } + chain.map(\.resolved)
    )
    preset.parameters = state.parameters.filter { !$0.key.trimmingCharacters(in: .whitespaces).isEmpty }
    let template = state.nameTemplate.trimmingCharacters(in: .whitespaces)
    preset.nameTemplate = state.showsTemplate && !template.isEmpty ? template : nil
    preset.inputFormats = Self.inputFormats(state.inputFormats, category: category, existing: existing)
    let word = state.nameTrigger.trimmingCharacters(in: .whitespaces).lowercased()
    preset.nameTrigger = word.isEmpty ? nil : word
    preset.gate = state.gate
    return preset
  }

  /// The formats it takes. Its kind and its formats as they were: exactly as
  /// they were, a ready preset's own included, in their order. A new preset,
  /// another kind or other formats: those of its kind among the ones chosen.
  static func inputFormats(_ chosen: Set<String>, category: PresetCategory, existing: RulePreset?) -> [String]? {
    if let existing, existing.category == category, Set(existing.inputFormats ?? []) == chosen { return existing.inputFormats }
    return category.keeps(chosen)
  }

  /// Runs `save` at once, or after a yes when it would leave blocks out.
  private func confirmingLeftOut(_ save: @escaping () -> Void) {
    if leftOutCount > 0 { pendingSave = save } else { save() }
  }

  private func install(_ preset: RulePreset, _ offer: PresetOffer) {
    onSave(preset)
    close()
    if let tool = offer.tool { ToolInstaller.shared.ask(tool) }
  }

  /// Save pressed: without a name it says so under the name and goes there.
  private func attemptSave() {
    triedSave = true
    guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
      focus = .name
      return
    }
    guard unsound == nil else { return }
    confirmingLeftOut(save)
  }

  private func save() {
    var preset = draft()
    preset.position = existing?.position ?? 0
    preset.isEnabled = existing?.isEnabled ?? true
    onSave(preset)
    close()
  }

  /// Gone, with nothing of it left in the Edit menu.
  private func close() {
    document.forget(undo)
    onClose()
  }
}
