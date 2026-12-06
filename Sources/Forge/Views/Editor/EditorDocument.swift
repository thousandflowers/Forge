import SwiftUI

/// A question on the canvas, with an identity of its own. The parameter's own
/// id is its key, which is typed: a block keyed by it was rebuilt at every
/// keystroke, and two questions given one key were one block.
struct Question: Identifiable, Hashable {
  let id: UUID
  var parameter: PresetParameter

  init(_ parameter: PresetParameter) {
    id = UUID()
    self.parameter = parameter
  }
}

/// Everything on the canvas that an edit changes: what Undo puts back. The
/// preset's name and description are not here; their fields undo their own
/// typing, and a step put back should not take a name typed since with it.
struct EditorState: Equatable {
  var category: PresetCategory
  /// The formats the files come out as. Kept apart from the steps so the steps
  /// can be reordered by index without the format rows in the way.
  var formats: [OutputFormat]
  var steps: [Action]
  var questions: [Question]
  /// Empty means "use the general one from Settings".
  var nameTemplate: String
  var showsFormats: Bool
  var showsTemplate: Bool
  /// The extensions a custom preset takes. Empty means anything Forge opens.
  var inputFormats: Set<String>
  var nameTrigger: String
  var gate: Condition?

  var parameters: [PresetParameter] { questions.map(\.parameter) }
}

/// The editor's state and its history. Every edit goes through `change`, which
/// registers it with the window's undo manager under a name, so ⌘Z, ⇧⌘Z and
/// Edit ▸ "Undo Remove Step" work. Undoing registers the way back, which is
/// what Redo is.
final class EditorDocument: ObservableObject {
  @Published private(set) var state: EditorState
  /// The last edit that may be folded into the next one of the same name: a
  /// number typed or dragged is one Undo, not one per digit.
  private var lastRun: (action: String, at: Date)?
  private static let runLength: TimeInterval = 1.5

  /// The kind it opened as. What does nothing for the kind is only judged
  /// once the kind has changed: the table of what suits what is rougher than
  /// the processors (a size limit does work on a video), and a preset that
  /// was opened and saved must come out with every step it went in with.
  let openedCategory: PresetCategory

  init(_ state: EditorState) {
    self.state = state
    openedCategory = state.category
  }

  var hasChangedKind: Bool { state.category != openedCategory }

  /// Whether Save keeps this step: always, unless the kind changed and the
  /// step does nothing for the new one.
  func keeps(_ action: Action) -> Bool { !hasChangedKind || action.applies(to: state.category) }

  /// Makes an edit and registers its undo. `coalescing` folds a quick run of
  /// edits with the same name - typing a number, dragging it - into one step.
  func change(_ action: String, undo: UndoManager?, coalescing: Bool = false, _ edit: (inout EditorState) -> Void) {
    var next = state
    edit(&next)
    guard next != state else { return }
    let before = state
    state = next
    // A text field undoing its own typing writes through here too; that write
    // is the undo itself, not an edit to register.
    guard let undo, !undo.isUndoing, !undo.isRedoing else { return }
    if coalescing, let lastRun, lastRun.action == action, Date().timeIntervalSince(lastRun.at) < Self.runLength {
      self.lastRun = (action, Date())
      return
    }
    register(before, action, undo)
    lastRun = coalescing ? (action, Date()) : nil
  }

  /// A binding whose writes are edits, folded into runs.
  func binding<Value>(_ path: WritableKeyPath<EditorState, Value>, _ action: String, undo: UndoManager?) -> Binding<Value> {
    Binding(
      get: { self.state[keyPath: path] },
      set: { value in self.change(action, undo: undo, coalescing: true) { $0[keyPath: path] = value } }
    )
  }

  /// Leaves nothing behind in the window's Edit menu once the editor is gone.
  func forget(_ undo: UndoManager?) {
    undo?.removeAllActions(withTarget: self)
  }

  private func register(_ previous: EditorState, _ action: String, _ undo: UndoManager) {
    undo.registerUndo(withTarget: self) { document in
      let current = document.state
      document.state = previous
      document.lastRun = nil
      document.register(current, action, undo)
    }
    undo.setActionName(action)
  }
}

// MARK: - What applies to a kind

extension Action {
  /// Whether this step does anything for files of this kind. Forks, joins and
  /// merges are about the chain, not the file, and always apply.
  func applies(to category: PresetCategory) -> Bool {
    if case .tool(let tool) = operation { return tool.kind.suits(category) }
    return kind?.suits(category) ?? true
  }
}

extension Array where Element == Action {
  /// The chain with every step that does nothing for this kind left out, at
  /// any depth.
  func keeping(applicableTo category: PresetCategory) -> [Action] {
    filter { $0.applies(to: category) }.map { action in
      var kept = action
      kept.branches = action.branches.map { branch in
        var branch = branch
        branch.actions = branch.actions.keeping(applicableTo: category)
        return branch
      }
      return kept
    }
  }

  /// How many steps, at any depth, do nothing for this kind.
  func countNotApplying(to category: PresetCategory) -> Int {
    reduce(0) { count, action in
      let own = action.applies(to: category) ? 0 : 1
      let inside = action.branches.reduce(0) { $0 + $1.actions.countNotApplying(to: category) }
      return count + own + (action.applies(to: category) ? inside : 0)
    }
  }
}
