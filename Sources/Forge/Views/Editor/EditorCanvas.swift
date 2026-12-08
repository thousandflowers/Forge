import SwiftUI
import UniformTypeIdentifiers

/// The canvas: the chain, top to bottom, and the blocks it is drawn with.
extension PresetEditorView {
  /// The chain, top to bottom: what comes in, what is asked, what is done,
  /// what comes out, what it is called. A line runs from each block to the
  /// next, so the canvas reads as the flow it is. Every block is a place to
  /// drop: a library block lands there, a step dragged from elsewhere on the
  /// canvas moves there. A click selects a block, ⌫ removes it.
  ///
  /// A plain scroll view, not a List: a List only took drops on rows it
  /// already had, wanted a click to select a row before its fields would
  /// take typing, and drew its own drag previews.
  var canvas: some View {
    GeometryReader { proxy in
      ScrollView([.vertical, .horizontal]) {
        VStack(spacing: 0) {
          if conversion == nil { header }
          inputBlock

          ForEach(document.binding(\.questions, "Change Question", undo: undo)) { question in
            questionRow(question)
          }

          // With a fork on the main line, what every path shares - the formats,
          // the naming - sits before the fork, where it reads as shared.
          if hasFork {
            if state.showsFormats { connected { formatsBlock }.dropSpot(steps.first.map { .before($0.id) } ?? .endOf(Self.rootID), into: self) }
            if state.showsTemplate { connected { templateBlock }.dropSpot(steps.first.map { .before($0.id) } ?? .endOf(Self.rootID), into: self) }
          }

          StepListView(actions: document.binding(\.steps, "Change Step", undo: undo), container: Self.rootID,
                       render: { AnyView(renderStep($0)) }, endZone: { AnyView(renderEnd($0)) })

          if !hasFork {
            if state.showsFormats { connected { formatsBlock }.dropSpot(.endOf(Self.rootID), into: self) }
            if state.showsTemplate { connected { templateBlock }.dropSpot(.endOf(Self.rootID), into: self) }
          }

          if let conversion { connected { destinationBlock(conversion) } }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        // At least as wide and as tall as the canvas: centred sideways when the
        // tree is narrow, scrolling when it is wide, and always starting at the
        // top - a two-way scroll view would otherwise float short content in
        // the middle.
        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height, alignment: .top)
        // A click on the empty canvas lets go of the selection.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { select(nil) })
        // Blocks move when blocks come, go or change places - not when a value
        // in one is typed.
        .animation(Motion.unlessStill(Motion.move, isStill), value: layoutShape)
      }
      .opensAtTheTop()
    }
    .frame(maxWidth: .infinity)
    // The selection lives here, and ⌫ and the move keys with it.
    .focusable()
    .focused($focus, equals: .canvas)
    .quietFocus()
    .onDeleteCommand { removeSelected() }
    // Anywhere else on the canvas: the block goes on the end.
    .onDrop(of: [.text], isTargeted: nil) { providers in
      receive(providers, at: .endOf(Self.rootID))
      return true
    }
  }

  /// What the canvas looks like, without the values: its blocks and their order.
  private var layoutShape: [AnyHashable] {
    let ids: [UUID] = state.questions.map(\.id) + steps.flatMap { $0.allIDs }
    return ids.map(AnyHashable.init) + [AnyHashable(state.showsFormats), AnyHashable(state.showsTemplate)]
  }

  /// The name and what it does, at the head of the chain. The reason Save
  /// cannot go has a line of its own under them, so nothing moves sideways.
  private var header: some View {
    VStack(alignment: .leading, spacing: 4) {
      TextField("Name this preset", text: $name)
        .font(.title2.weight(.semibold))
        .focused($focus, equals: .name)
        .onSubmit { focus = .description }
        .editableSurface()
        .accessibilityLabel(Text("Preset name"))
      // The system's placeholder grey is under 3:1; this one is secondary's.
      TextField("", text: $description)
        .font(.callout)
        .foregroundStyle(.secondary)
        .focused($focus, equals: .description)
        .onSubmit { focus = nil }
        .background(alignment: .leading) {
          if description.isEmpty {
            Text("What it does, in a line").font(.callout).foregroundStyle(.secondary).allowsHitTesting(false).accessibilityHidden(true)
          }
        }
        .editableSurface()
        .accessibilityLabel(Text("Preset description"))
      reasonLine
        .padding(.horizontal, 6)
        .frame(height: 18, alignment: .leading)
    }
    .frame(maxWidth: Metrics.blockColumn, alignment: .leading)
    .frame(maxWidth: .infinity)
    .padding(.bottom, 6)
  }

  @ViewBuilder
  private var reasonLine: some View {
    if triedSave, name.trimmingCharacters(in: .whitespaces).isEmpty {
      Label("Give it a name to save it.", systemImage: "exclamationmark.triangle.fill")
        .font(.callout)
        .foregroundStyle(.orange)
    } else if let unsound {
      Text(unsound).font(.callout).foregroundStyle(.secondary).lineLimit(1)
    } else if leftOutCount > 0 {
      Text(leftOutCount == 1 ? "1 block doesn't apply and is left out when you save."
           : "\(leftOutCount) blocks don't apply and are left out when you save.")
        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
    }
  }

  /// Why a block is dimmed, or nil when it applies.
  func dimmedNote(applies: Bool) -> String? {
    applies ? nil : "Doesn't apply to \(category.noun) files. Kept in case you switch back."
  }

  /// How a step is drawn, at any depth: a fork with its arms, a join node,
  /// or a block.
  @ViewBuilder
  func renderStep(_ step: Binding<Action>) -> some View {
    if !step.wrappedValue.branches.isEmpty {
      fork(step)
    } else if case .join = step.wrappedValue.operation {
      joinNode(step)
    } else {
      stepRow(step)
    }
  }

  /// The end of a chain, at any depth - unless the chain ends in a fork
  /// nothing rejoins, whose arms have ends of their own.
  @ViewBuilder
  func renderEnd(_ container: UUID) -> some View {
    let chain = container == Self.rootID ? steps : (steps.actions(in: container) ?? [])
    if chain.last?.branches.isEmpty ?? true {
      endZone(container)
    }
  }

  /// Whether the main line forks anywhere.
  var hasFork: Bool { steps.contains { !$0.branches.isEmpty } }

  /// The node where the arms come back to the main line.
  private func joinNode(_ step: Binding<Action>) -> some View {
    let id = step.wrappedValue.id
    let blocked = joinIsHeld(id)
    return connected {
      BlockCard(title: "Paths rejoin", symbol: step.wrappedValue.symbol, tint: step.wrappedValue.tint,
                remove: blocked ? nil : { remove(id) }, isSelected: selection == .step(id),
                removeHelp: "Remove the join", onSelect: { select(.step(id)) }) {
        Text("Every copy carries on from here, each still its own file.").font(.callout).foregroundStyle(.secondary)
        if blocked {
          IconButton("xmark", help: "Remove the steps after the join first") {}
            .disabled(true)
        }
      }
      .contextMenu { blockMenu(.step(id)) }
    }
    .dropSpot(.before(id), into: self)
  }

  /// A fork: the main line runs into a node - a split, or an if with its
  /// test - and from it an arm per path runs on its own, side by side, each
  /// a whole chain with its own end. The arms of an if are the two answers;
  /// a split has as many as there are copies.
  private func fork(_ step: Binding<Action>) -> some View {
    let id = step.wrappedValue.id
    let isSplit: Bool = { if case .split = step.wrappedValue.operation { return true } else { return false } }()
    return VStack(spacing: 0) {
      connected(insertingAt: .step(id)) {
        BlockCard(title: isSplit ? step.wrappedValue.title : "If", symbol: step.wrappedValue.symbol, tint: step.wrappedValue.tint,
                  remove: { requestRemove(id) }, isSelected: selection == .step(id),
                  removeHelp: isSplit ? "Remove the split; the arms go with it" : "Remove the if; both paths go with it",
                  onSelect: { select(.step(id)) }) {
          if case .when(let condition, let then, let otherwise) = step.wrappedValue.operation {
            ConditionEditor(condition: Binding(
              get: { condition },
              set: { new in document.change("Change Test", undo: undo, coalescing: true) { state in
                state.steps.updateStep(id: id) { $0.operation = .when(new, then: then, otherwise: otherwise) }
              } }
            ))
          }
        }
        .contextMenu { blockMenu(.step(id)) }
      }

      // The bar the arms hang from.
      Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1)
        .padding(.horizontal, 60)
        .padding(.top, 10)

      // The arms sit centred under the node, each as wide as it needs.
      HStack(alignment: .top, spacing: 16) {
        Spacer(minLength: 0)
        HStack(alignment: .top, spacing: 16) {
          ForEach(step.branches) { branch in
            arm(branch, of: step, renamable: isSplit)
          }
          if isSplit {
            Button { addCopy(to: id) } label: {
              Label("Add a copy", systemImage: "plus.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .frame(height: Metrics.hitTarget + 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .padding(.top, 22)
            .help("Add another copy, with a path of its own")
          }
        }
        Spacer(minLength: 0)
      }
      .fixedSize(horizontal: true, vertical: false)
      .padding(.horizontal, 8)

      // The arms are their own paths and stay apart. Only a join or a merge
      // the user put after this fork brings them back to one line, and then
      // the bar that says so is drawn.
      if rejoins(after: id) {
        Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1)
          .padding(.horizontal, 60)
          .padding(.top, 6)
      }
    }
  }

  /// Whether a join or a merge follows this fork in the chain it sits in.
  private func rejoins(after id: UUID) -> Bool {
    guard case .before(let nextID) = steps.spotAfter(id, root: Self.rootID), let next = steps.step(nextID) else { return false }
    switch next.operation {
    case .join, .merge: return true
    default: return false
    }
  }

  /// One arm of the fork: its name, its own chain, its own end.
  private func arm(_ branch: Binding<ActionBranch>, of step: Binding<Action>, renamable: Bool) -> some View {
    let nested = branch.wrappedValue.actions.contains { !$0.branches.isEmpty }
    let forkID = step.wrappedValue.id
    let branchID = branch.wrappedValue.id
    return VStack(spacing: 0) {
      Rectangle().fill(Color.secondary.opacity(0.35)).frame(width: 1, height: 14)
      HStack(spacing: 6) {
        Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary).font(.caption).accessibilityHidden(true)
        if renamable {
          TextField("Name this copy", text: branch.name)
            .font(.callout.weight(.semibold))
            .editableSurface()
            .accessibilityLabel(Text("Name of this copy"))
        } else {
          Text(branch.wrappedValue.name)
            .font(.callout.weight(.semibold))
          Spacer()
        }
        if renamable, step.wrappedValue.branches.count > 2 {
          IconButton("xmark", help: "Remove this copy") { removeCopy(branchID, from: forkID) }
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 6)
      .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Surface.fill))
      StepListView(actions: branch.actions, container: branchID, render: { AnyView(renderStep($0)) }, endZone: { AnyView(renderEnd($0)) })
    }
    .frame(width: nested ? nil : 420)
    .fixedSize(horizontal: nested, vertical: false)
  }

  /// The dashed zone that ends every chain, root or branch: the next block
  /// lands here.
  private func endZone(_ container: UUID) -> some View {
    let root = container == Self.rootID
    let empty = root ? steps.isEmpty && !state.showsFormats && state.questions.isEmpty : false
    let entries = LibraryEntry.all(for: category).filter(available)
    return connected {
      // A menu as well as a place to drop, grouped as the + on the line is.
      // Clicking a block in the library adds it to the end of the preset, so
      // the only way into a path of an If or a Split was to drag: nothing for
      // the keyboard, nothing for VoiceOver.
      Menu {
        LibraryMenu(entries: entries) { land($0.id, at: .endOf(container)) }
      } label: {
        Text(empty ? "Drag a block here from the library, or click it. They run top to bottom."
          : root ? "Drop the next block here, or choose one" : "Drop the next step of this path here, or choose one")
          .font(root ? .callout : .caption)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
          .padding(.vertical, root ? 14 : 8)
          .contentShape(Rectangle())
      }
      // Not borderlessButton: that style drops the label's own padding, and the
      // words sat on the dashes.
      .menuStyle(.button).buttonStyle(.plain)
      .menuIndicator(.hidden)
      .accessibilityLabel(root ? "Add a block at the end" : "Add a step to this path")
      .background(
        DropBorder(isLit: isDropTarget(.endOf(container)))
      )
      .frame(maxWidth: Metrics.blockColumn)
      .frame(maxWidth: .infinity)
    }
    .dropSpot(.endOf(container), into: self)
  }

  /// A question on the canvas: dropping a step on it puts the step first.
  private func questionRow(_ question: Binding<Question>) -> some View {
    let id = question.wrappedValue.id
    let index = state.questions.firstIndex { $0.id == id } ?? 0
    return connected(insertingAt: .question(index)) {
      QuestionBlock(parameter: question.parameter, keyIsSound: keyIsSound(question.wrappedValue.parameter),
                    isSelected: selection == .question(id), onSelect: { select(.question(id)) }) { remove(.question(id)) }
        .contextMenu { blockMenu(.question(id)) }
    }
    .dropSpot(steps.first.map { .before($0.id) } ?? .endOf(Self.rootID), into: self)
  }

  /// A step on the canvas: drags to reorder, takes drops in front of itself.
  private func stepRow(_ step: Binding<Action>) -> some View {
    let id = step.wrappedValue.id
    return connected(insertingAt: .step(id)) { stepBlock(step) }
      .onDrag { NSItemProvider(object: "step:\(id.uuidString)" as NSString) }
      .dropSpot(.before(id), into: self)
  }

  /// A block with the line that leads down to it from the one above, and on
  /// that line the + that puts another block between the two.
  func connected<Content: View>(insertingAt point: InsertPoint? = nil, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(spacing: 0) {
      if let point {
        Rectangle().fill(Color.secondary.opacity(0.35)).frame(width: 1, height: Metrics.gap / 2)
        InsertButton(entries: point.offers(for: category, in: steps)) { insert($0, at: point) }
      }
      Rectangle().fill(Color.secondary.opacity(0.35))
        .frame(width: 1, height: point == nil ? Metrics.gap : Metrics.gap / 2)
        .accessibilityHidden(true)
      content()
    }
  }

  private var inputBlock: some View {
    InputBlock(
      conversion: conversion,
      category: document.binding(\.category, "Change Kind", undo: undo),
      inputFormats: document.binding(\.inputFormats, "Change Formats It Takes", undo: undo),
      nameTrigger: document.binding(\.nameTrigger, "Change Trigger Word", undo: undo),
      gate: document.binding(\.gate, "Change Test", undo: undo)
    )
  }

  private func stepBlock(_ step: Binding<Action>) -> some View {
    let action = step.wrappedValue
    return BlockCard(title: action.title, symbol: action.symbol, tint: action.tint, remove: { remove(action.id) },
                     inline: action.kind != .film, isSelected: selection == .step(action.id),
                     note: dimmedNote(applies: document.keeps(action)), onSelect: { select(.step(action.id)) }) {
      ActionRow(action: step)
    }
    .contextMenu { blockMenu(.step(action.id)) }
  }

  var formatsBlock: some View {
    let formats = state.formats
    let leftOut = formats.filter { !keptFormats.contains($0) }
    let words = formats.isEmpty ? "the same format" : formats.map(\.label).joined(separator: ", ")
    return BlockCard(title: "Comes out as", symbol: "arrow.triangle.2.circlepath", tint: LibraryEntry.Group.output.color,
                     remove: conversion != nil ? nil : { removeFormatsBlock() },
                     note: leftOut.isEmpty ? nil : "\(leftOut.map(\.label).joined(separator: ", ")) doesn't apply to \(category.noun) files. Kept in case you switch back.",
                     removeHelp: "Remove this block") {
      // A menu on the word, as Shortcuts does, rather than every format at
      // once: the list comes from what this Mac writes, ticked where chosen.
      // Chosen ones this kind cannot write stay in it, to be taken off.
      Menu {
        Button { setFormats([]) } label: {
          if formats.isEmpty { Label("Same format", systemImage: "checkmark") } else { Text("Same format") }
        }
        Divider()
        ForEach(offeredFormats + leftOut) { format in
          Button { toggle(format) } label: {
            if formats.contains(format) { Label(format.label, systemImage: "checkmark") } else { Text(format.label) }
          }
        }
      } label: {
        TokenLabel(words)
      }
      .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      .accessibilityValue(Text(words))
      .accessibilityLabel(Text("Comes out as"))
      if formats.count > 1 {
        Text("\(formats.count) copies of every file, one per format.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func destinationBlock(_ conversion: EditorConversion) -> some View {
    BlockCard(title: "Goes to", symbol: "folder", tint: .gray, remove: nil, inline: false) {
      DestinationPicker(mode: $destinationMode, url: $destinationURL, fileCount: conversion.sources.count)
    }
  }

  var templateBlock: some View {
    BlockCard(title: "Names files", symbol: "textformat", tint: LibraryEntry.Group.output.color,
              remove: { removeTemplateBlock() }, inline: false, removeHelp: "Remove this block") {
      TemplateField(
        title: "Names files", template: document.binding(\.nameTemplate, "Change Name Template", undo: undo),
        sampleExtension: outputExtension, sampleWidth: exampleSize.width, sampleHeight: exampleSize.height
      )
    }
  }

  /// Move up, Move down and Remove, on a right-click.
  @ViewBuilder
  func blockMenu(_ item: EditorSelection) -> some View {
    Button("Move up") { move(item, by: -1) }.disabled(!canMove(item, by: -1))
    Button("Move down") { move(item, by: 1) }.disabled(!canMove(item, by: 1))
    Divider()
    Button("Remove") { remove(item) }
  }

  /// ⌘↑ and ⌘↓ move the selected block; only while the canvas has the keys,
  /// so a text field keeps its own.
  var keyboardMoves: some View {
    let isOn = selection != nil && focus == .canvas
    return VStack {
      Button("Move up") { if let selection { move(selection, by: -1) } }
        .keyboardShortcut(.upArrow, modifiers: .command)
      Button("Move down") { if let selection { move(selection, by: 1) } }
        .keyboardShortcut(.downArrow, modifiers: .command)
    }
    .disabled(!isOn)
    .opacity(0)
    .frame(width: 0, height: 0)
    .accessibilityHidden(true)
  }

  // MARK: - Library

  var library: some View {
    BlockLibraryView(search: $search, entries: offered, available: available, add: add)
  }

  private var offered: [LibraryEntry] {
    let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
    return LibraryEntry.all(for: category).filter {
      needle.isEmpty || $0.title.lowercased().contains(needle) || $0.summary.lowercased().contains(needle)
    }
  }
}

/// The library as a menu, in its groups: the + between two blocks and the end
/// of a chain offer the same thing the same way.
struct LibraryMenu: View {
  let entries: [LibraryEntry]
  let choose: (LibraryEntry) -> Void

  var body: some View {
    ForEach(LibraryEntry.Group.allCases, id: \.self) { group in
      let inGroup = entries.filter { $0.group == group }
      if !inGroup.isEmpty {
        Section(group.rawValue) {
          ForEach(inGroup) { entry in Button(entry.title) { choose(entry) } }
        }
      }
    }
  }
}

extension Action {
  /// This step's id and every id under it, in order.
  var allIDs: [UUID] {
    [id] + branches.flatMap { [$0.id] + $0.actions.flatMap(\.allIDs) }
  }
}

extension View {
  /// A view that takes the keys without a ring drawn round it.
  @ViewBuilder
  func quietFocus() -> some View {
    if #available(macOS 14, *) { focusEffectDisabled() } else { self }
  }

  /// A canvas that scrolls both ways opens in its middle, with the first block
  /// out of sight.
  @ViewBuilder
  func opensAtTheTop() -> some View {
    if #available(macOS 14, *) { defaultScrollAnchor(.top) } else { self }
  }
}
