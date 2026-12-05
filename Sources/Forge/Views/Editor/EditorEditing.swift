import SwiftUI
import UniformTypeIdentifiers

/// What can be done to the canvas: select, add, remove, move, drop. Every edit
/// goes through the document under a name, so it can be undone.
extension PresetEditorView {
  // MARK: - Selection

  /// Selects a block, or nothing, and gives the canvas the keys: ⌫ removes
  /// what is selected, ⌘↑ and ⌘↓ move it.
  func select(_ item: EditorSelection?) {
    selection = item
    if item != nil { focus = .canvas }
  }

  func removeSelected() {
    guard let selection else { return }
    remove(selection)
  }

  func remove(_ item: EditorSelection) {
    switch item {
    case .step(let id): requestRemove(id)
    case .question(let id):
      document.change("Remove Question", undo: undo) { $0.questions.removeAll { $0.id == id } }
      if selection == item { selection = nil }
    }
  }

  /// Removes a step, unless that would lose more than it says: a fork with
  /// steps in its arms asks first, and a join with steps after it stays.
  func requestRemove(_ id: UUID) {
    guard let step = steps.step(id) else { return }
    if case .join = step.operation, joinIsHeld(id) { return NSSound.beep() }
    if step.branches.contains(where: { !$0.actions.isEmpty }) {
      removingFork = id
    } else {
      remove(id)
    }
  }

  /// Takes the step out, whatever it holds.
  func remove(_ id: UUID) {
    let isFork = !(steps.step(id)?.branches.isEmpty ?? true)
    document.change(isFork ? "Remove Fork" : "Remove Step", undo: undo) { _ = $0.steps.removeStep(id: id) }
    if case .step(let selected) = selection, steps.step(selected) == nil { selection = nil }
  }

  /// A join with steps after it holds them to one line: those go first.
  func joinIsHeld(_ id: UUID) -> Bool {
    if case .before = steps.spotAfter(id, root: Self.rootID) ?? .endOf(Self.rootID) { return true }
    return false
  }

  func canMove(_ item: EditorSelection, by offset: Int) -> Bool {
    switch item {
    case .step(let id): return steps.canMoveStep(id: id, by: offset)
    case .question(let id):
      guard let index = state.questions.firstIndex(where: { $0.id == id }) else { return false }
      return state.questions.indices.contains(index + offset)
    }
  }

  func move(_ item: EditorSelection, by offset: Int) {
    guard canMove(item, by: offset) else { return NSSound.beep() }
    switch item {
    case .step(let id):
      document.change("Move Step", undo: undo) { state in
        state.steps.moveStep(id: id, by: offset)
        state.steps.ensureJoins()
      }
    case .question(let id):
      document.change("Move Question", undo: undo) { state in
        guard let index = state.questions.firstIndex(where: { $0.id == id }) else { return }
        state.questions.swapAt(index, index + offset)
      }
    }
  }

  // MARK: - Forks

  func addCopy(to forkID: UUID) {
    document.change("Add Copy", undo: undo) { state in
      state.steps.updateStep(id: forkID) { fork in
        fork.branches.append(ActionBranch(name: "Copy \(fork.branches.count + 1)", actions: []))
      }
    }
  }

  func removeCopy(_ branchID: UUID, from forkID: UUID) {
    document.change("Remove Copy", undo: undo) { state in
      state.steps.updateStep(id: forkID) { fork in fork.branches.removeAll { $0.id == branchID } }
    }
  }

  // MARK: - Formats and naming

  func removeFormatsBlock() {
    document.change("Remove Formats", undo: undo) { state in
      state.formats.removeAll()
      state.showsFormats = false
    }
  }

  func removeTemplateBlock() {
    document.change("Remove Name Template", undo: undo) { state in
      state.nameTemplate = ""
      state.showsTemplate = false
    }
  }

  func setFormats(_ formats: [OutputFormat]) {
    document.change("Change Formats", undo: undo) { $0.formats = formats }
  }

  func toggle(_ format: OutputFormat) {
    let formats = state.formats
    setFormats(formats.contains(format) ? formats.filter { $0 != format } : formats + [format])
  }

  /// The formats worth offering for what this preset is about. An audio preset
  /// has no business listing TIFF.
  var offeredFormats: [OutputFormat] {
    // With files in hand, what those files can really become.
    if let conversion { return conversion.formats }
    switch category {
    case .image: return OutputFormat.imagesWithTools + OutputFormat.text
    case .video: return OutputFormat.video + OutputFormat.images + OutputFormat.text
    case .audio: return OutputFormat.audio + OutputFormat.text
    case .document: return OutputFormat.documents + OutputFormat.images + OutputFormat.audio
    case .data: return OutputFormat.data
    case .model: return OutputFormat.models
    case .subtitle: return OutputFormat.subtitles + OutputFormat.text
    case .font: return OutputFormat.fonts
    case .custom:
      return OutputFormat.images + OutputFormat.audio + OutputFormat.video + OutputFormat.documents
    }
  }

  /// The size the name example shows: the one this preset resizes to, where
  /// it resizes, keeping the example photograph's shape for a side left out.
  var exampleSize: (width: Int, height: Int) {
    let photograph = (width: 1920, height: 1080)
    for step in steps {
      guard case .resize(let width, let height, _) = step.operation else { continue }
      switch (width, height) {
      case (let width?, let height?): return (width, height)
      case (let width?, nil): return (width, width * photograph.height / photograph.width)
      case (nil, let height?): return (height * photograph.width / photograph.height, height)
      case (nil, nil): continue
      }
    }
    return photograph
  }

  var outputExtension: String {
    keptFormats.compactMap { $0.type.flatMap(FormatCatalog.fileExtension(for:)) }.first ?? "jpeg"
  }

  // MARK: - Dropping

  /// What a drop means, once the payload has been read: a library block to
  /// add at the spot, or a step already on the canvas to move there.
  func receive(_ providers: [NSItemProvider], at spot: DropSpot) {
    for provider in providers where provider.canLoadObject(ofClass: NSString.self) {
      provider.loadObject(ofClass: NSString.self) { object, _ in
        guard let payload = object as? String else { return }
        DispatchQueue.main.async { land(payload, at: spot) }
      }
    }
  }

  func land(_ payload: String, at spot: DropSpot) {
    if payload.hasPrefix("step:"), let id = UUID(uuidString: String(payload.dropFirst(5))) {
      // A fork dropped into one of its own branches would vanish into itself.
      if let moving = steps.step(id), moving.contains(spot.target) { return }
      document.change("Move Step", undo: undo) { state in
        guard let moving = state.steps.removeStep(id: id) else { return }
        if !state.steps.insert(moving, at: spot, root: Self.rootID) { state.steps.append(moving) }
        state.steps.ensureJoins()
      }
      return
    }
    guard let entry = LibraryEntry.all(for: category).first(where: { $0.id == payload }), available(entry) else { return }
    switch entry.kind {
    case .step(let kind):
      land(blank(kind), at: spot, named: entry.title)
    case .tool(let kind):
      land(Action(.tool(kind.blank)), at: spot, named: entry.title)
    case .formats where spot.target != Self.rootID && !steps.contains(where: { $0.id == spot.target }):
      // Dropped into an arm: that copy gets a format of its own.
      if let type = offeredFormats.first?.type {
        land(Action(.convertFormat(to: type)), at: spot, named: entry.title)
      }
    default:
      add(entry)
    }
  }

  private func land(_ step: Action, at spot: DropSpot, named title: String) {
    document.change("Add \(title)", undo: undo) { state in
      if !state.steps.insert(step, at: spot, root: Self.rootID) { state.steps.append(step) }
      state.steps.ensureJoins()
    }
  }

  func setDropTarget(_ spot: DropSpot, _ on: Bool) {
    if on { dropTarget = spot } else if dropTarget == spot { dropTarget = nil }
  }

  func isDropTarget(_ spot: DropSpot) -> Bool { dropTarget == spot }

  // MARK: - Adding

  /// A block that can only be on the canvas once is offered once.
  func available(_ entry: LibraryEntry) -> Bool {
    switch entry.kind {
    case .formats: return !state.showsFormats || trailingSplit != nil
    case .template: return !state.showsTemplate
    case .question, .step, .tool: return true
    }
  }

  /// The split on the main line, when there is one. What follows it is the
  /// tail every copy runs, after the arms have done their own work.
  private var trailingSplit: Action? {
    steps.first { if case .split = $0.operation { return true } else { return false } }
  }

  func add(_ entry: LibraryEntry) {
    let action = "Add \(entry.title)"
    switch entry.kind {
    case .formats: document.change(action, undo: undo) { $0.showsFormats = true }
    case .template: document.change(action, undo: undo) { $0.showsTemplate = true }
    case .question(let kind): add(kind)
    case .step(let kind):
      let step = blank(kind)
      document.change(action, undo: undo) { $0.steps.append(step) }
    case .tool(let kind):
      let step = Action(.tool(kind.blank))
      document.change(action, undo: undo) { $0.steps.append(step) }
    }
  }

  /// A new step. While converting, a resize starts the way Settings says new
  /// conversions fit.
  private func blank(_ kind: ActionKind) -> Action {
    var operation = kind.blank(for: category)
    if kind == .resize, let conversion, case .resize(let width, let height, _) = operation {
      operation = .resize(width: width, height: height, fitMode: conversion.fitMode)
    }
    return Action(operation)
  }

  func insert(_ entry: LibraryEntry, at point: InsertPoint) {
    switch (point, entry.kind) {
    case (.question(let index), .question(let kind)): add(kind, at: index)
    case (.question, _): add(entry)
    case (.step(let id), _): land(entry.id, at: .before(id))
    }
  }

  /// A question needs a key nothing else is using, since the key is what a
  /// name template spends.
  private func add(_ kind: PresetParameter.Kind, at index: Int? = nil) {
    let parameters = state.parameters
    var key = kind.defaultKey
    var attempt = 2
    while parameters.contains(where: { $0.key == key }) {
      key = "\(kind.defaultKey)\(attempt)"
      attempt += 1
    }
    let question = Question(PresetParameter(key: key, label: kind.title, kind: kind))
    document.change("Add Question", undo: undo) { state in
      state.questions.insert(question, at: min(index ?? state.questions.count, state.questions.count))
    }
  }
}
