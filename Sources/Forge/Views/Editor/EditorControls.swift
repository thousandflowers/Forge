import SwiftUI
import UniformTypeIdentifiers

extension View {
  /// Makes a block a place to drop: a library block lands here, a step dragged
  /// from elsewhere moves here. Highlights while something hovers.
  func dropSpot(_ spot: PresetEditorView.DropSpot, into editor: PresetEditorView) -> some View {
    self
      .overlay(alignment: .top) {
        if editor.isDropTarget(spot), spot.isBefore {
          Rectangle().fill(Color.accentColor).frame(maxWidth: Metrics.blockColumn).frame(height: 3).offset(y: 8)
        }
      }
      .onDrop(of: [.text], isTargeted: Binding(get: { editor.isDropTarget(spot) }, set: { editor.setDropTarget(spot, $0) })) { providers in
        editor.receive(providers, at: spot)
        return true
      }
  }
}

/// A plain text field with a surface that says it can be typed in: faint at
/// rest, plainer on hover, a ring when it has focus. Plain fields without it
/// read as labels.
struct EditableSurface: ViewModifier {
  @State private var hovering = false
  @FocusState private var focused: Bool
  @Environment(\.accessibilityReduceMotion) private var isStill

  func body(content: Content) -> some View {
    content
      .textFieldStyle(.plain)
      .focused($focused)
      .padding(.horizontal, 6)
      .padding(.vertical, 3)
      // Nothing at rest, so a name reads as a title rather than a disabled
      // box; a faint surface under the pointer, a ring while typing.
      .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.secondary.opacity(focused ? 0.1 : (hovering ? 0.08 : 0))))
      .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color.accentColor.opacity(focused ? 0.8 : 0), lineWidth: 1.5))
      .onHover { hovering = $0 }
      .animation(Motion.unlessStill(Motion.quick, isStill), value: hovering)
  }
}

extension View {
  func editableSurface() -> some View { modifier(EditableSurface()) }
}

/// A condition, as a sentence: what is tested, how, and against what, each a
/// token.
struct ConditionEditor: View {
  @Binding var condition: Condition

  var body: some View {
    HStack(spacing: 6) {
      // Changed on a copy and written back once. Written field by field, the
      // second write read the binding before the first had landed and put the
      // old subject back: choosing "Extension" changed only the comparison,
      // and the subject had to be chosen a second time.
      TokenMenu("What is tested", selection: Binding(get: { condition.subject }, set: { condition = condition.testing($0) }),
                options: Condition.Subject.allCases, title: \.title)

      if !condition.subject.comparisons.isEmpty {
        TokenMenu("How", selection: $condition.comparison, options: condition.subject.comparisons, title: \.title)
      }

      switch condition.subject {
      case .any:
        Text("every file passes").font(.callout).foregroundStyle(.secondary)
      case .kind:
        TokenMenu("Kind", selection: Binding(get: { condition.kind ?? .image }, set: { condition.kind = $0 }),
                  options: ConvertKind.allCases, title: \.plural)
      case .name, .folder, .fileExtension:
        TokenField(label: "\(condition.subject.title) to test", placeholder: condition.subject == .fileExtension ? "png" : "text",
                   text: condition.text, width: 140) { text, _ in
          condition.text = text
          return true
        }
      case .fileSize, .longestSide, .width, .height:
        TokenField(label: "\(condition.subject.title) in \(condition.subject.unit)", placeholder: "Value",
                   text: DecimalText.show(condition.value)) { text, _ in
          guard let value = DecimalText.parse(text), value >= 0 else { return false }
          condition.value = value
          return true
        }
        Text(condition.subject.unit).foregroundStyle(.secondary)
      }
    }
  }
}

/// The formats a copy can come out as, one chosen.
struct FormatChips: View {
  let offered: [OutputFormat]
  let chosen: UTType
  let choose: (UTType) -> Void

  var body: some View {
    FlowLayout(spacing: 6) {
      ForEach(offered) { format in
        if let type = format.type {
          chip(format.label, on: type == chosen) { choose(type) }
        }
      }
    }
  }

  private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(label)
        .font(.callout)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor : Color.secondary.opacity(0.14)))
        .foregroundStyle(on ? Color.white : Color.primary)
    }
    .buttonStyle(.plain)
  }
}

/// A library tile as a button that lifts a little under the pointer and
/// presses down under the click.
/// A chain of steps on the canvas, root or branch: every step rendered by the
/// editor, and a drop zone at the end. A separate view so a fork's branches
/// can hold the same thing without the type system chasing its own tail.
struct StepListView: View {
  @Binding var actions: [Action]
  let container: UUID
  let render: (Binding<Action>) -> AnyView
  let endZone: (UUID) -> AnyView

  var body: some View {
    VStack(spacing: 0) {
      ForEach($actions) { render($0) }
      endZone(container)
    }
  }
}

/// One entry in the block library.

/// The coloured square Shortcuts puts in front of an action.
struct BlockIcon: View {
  let symbol: String
  let tint: Color
  var size: CGFloat = 20

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.52, weight: .medium))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(RoundedRectangle(cornerRadius: size * 0.28).fill(tint))
      // A picture of what the words beside it say: VoiceOver read the
      // symbol's own name ("dial.medium") on every block.
      .accessibilityHidden(true)
  }
}

/// A selectable chip: accent when chosen, grey otherwise.
struct Chip: View {
  let title: String
  let selected: Bool
  let large: Bool
  let action: () -> Void

  init(_ title: String, selected: Bool, large: Bool = false, action: @escaping () -> Void) {
    self.title = title
    self.selected = selected
    self.large = large
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(large ? .body : .callout)
        .padding(.horizontal, large ? 14 : 11)
        .padding(.vertical, large ? 7 : 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Color.accentColor : Color.secondary.opacity(0.14)))
        .foregroundStyle(selected ? Color.white : Color.primary)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(title))
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

/// The ⊖ every removable thing shares. The glyph is 14pt; the hit area is
/// not, because a target the size of the glyph is a target people miss.
struct RemoveButton: View {
  let help: String
  let action: () -> Void

  init(_ help: String, action: @escaping () -> Void) {
    self.help = help
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark.circle.fill")
        .font(.system(size: 15))
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .foregroundStyle(Color.secondary)
    .help(help)
    .accessibilityLabel(Text(help))
  }
}

/// The shape every block shares: a coloured icon and a title, its remove
/// button when it has one, and the controls underneath. A selected block has
/// an accent outline; one that does nothing for the preset's kind is dimmed,
/// with the reason under it.
struct BlockCard<Content: View>: View {
  let title: String
  let symbol: String
  let tint: Color
  let remove: (() -> Void)?
  /// false for a block whose controls are several rows by nature (a
  /// question, the files that come in): those always go under the title.
  let inline: Bool
  var isSelected = false
  /// Why it is dimmed, or nil when it is not.
  var note: String? = nil
  var removeHelp = "Remove this step"
  /// What a click on the block's ground does: selects it, on the canvas.
  var onSelect: (() -> Void)? = nil
  @ViewBuilder let content: () -> Content

  init(title: String, symbol: String, tint: Color, remove: (() -> Void)?, inline: Bool = true,
       isSelected: Bool = false, note: String? = nil, removeHelp: String = "Remove this step",
       onSelect: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.symbol = symbol
    self.tint = tint
    self.remove = remove
    self.inline = inline
    self.isSelected = isSelected
    self.note = note
    self.removeHelp = removeHelp
    self.onSelect = onSelect
    self.content = content
  }

  /// One line when the controls fit beside the title, as a sentence the way
  /// Shortcuts writes its actions; the controls go underneath when they do not.
  @State private var narrow = false
  /// Below this the controls go under the title (an arm of a fork, say).
  private let inlineMinimum: CGFloat = 440

  var body: some View {
    let oneLine = inline && !narrow
    let layout = oneLine
      ? AnyLayout(HStackLayout(alignment: .center, spacing: 8))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
    let shape = RoundedRectangle(cornerRadius: Metrics.blockRadius, style: .continuous)
    VStack(alignment: .leading, spacing: 4) {
      layout {
        header
        content()
      }
      .opacity(note == nil ? 1 : 0.45)
      if let note {
        Text(note).font(.caption).foregroundStyle(.secondary)
          .padding(.leading, Metrics.iconSize + 8)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.trailing, remove == nil ? 0 : 28)
    .overlay(alignment: oneLine && note == nil ? .trailing : .topTrailing) { removeButton }
    .background(GeometryReader { geo in
      Color.clear
        .onAppear { narrow = geo.size.width < inlineMinimum }
        .onChange(of: geo.size.width) { narrow = $0 < inlineMinimum }
    })
    // Of several rows, clear of the corners.
    .padding(.horizontal, oneLine ? 12 : 16).padding(.vertical, oneLine ? 8 : 14)
    .frame(minHeight: Metrics.blockHeight)
    .frame(maxWidth: Metrics.blockColumn, alignment: .leading)
    // The card is the column's width, centred; the background goes on before
    // the frame that centres it, or it spans the whole canvas.
    .background(shape.fill(Color(nsColor: .card)))
    // On white it has nothing else to end at; selected, the accent says so.
    .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isSelected ? 2 : 1))
    // A click on anything in it that is not a control. Fields and menus
    // inside keep their clicks.
    .contentShape(shape)
    .onTapGesture { onSelect?() }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .modifier(SelectAction(onSelect: onSelect))
    .frame(maxWidth: .infinity)
  }

  private var header: some View {
    HStack(spacing: 8) {
      BlockIcon(symbol: symbol, tint: tint, size: Metrics.iconSize)
      Text(title).font(.system(size: Metrics.bodyText, weight: .semibold)).fixedSize()
    }
  }

  @ViewBuilder private var removeButton: some View {
    // The tooltip says what the click does; VoiceOver hears which block it is.
    if let remove { IconButton("xmark", help: removeHelp, name: "Remove \(title)", action: remove) }
  }
}

/// "Select" for VoiceOver, on a block that can be selected.
private struct SelectAction: ViewModifier {
  let onSelect: (() -> Void)?

  @ViewBuilder
  func body(content: Content) -> some View {
    if let onSelect {
      content.accessibilityAction(named: Text("Select"), onSelect)
    } else {
      content
    }
  }
}
