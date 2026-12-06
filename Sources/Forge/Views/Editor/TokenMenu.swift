import SwiftUI
import AppKit

extension View {
  /// The look of a value inside a block's sentence: accent words on a faint
  /// accent ground, with a ring while it is being typed in.
  func tokenSurface(isEditing: Bool = false) -> some View {
    let shape = RoundedRectangle(cornerRadius: Radius.token, style: .continuous)
    return self
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(shape.fill(Color.accentColor.opacity(isEditing ? 0.06 : 0.12)))
      .overlay(shape.strokeBorder(Color.accentColor, lineWidth: isEditing ? 1.5 : 0))
  }
}

/// A value in a block's sentence, as words: blue, on a faint blue ground.
struct TokenLabel: View {
  let text: String

  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .foregroundStyle(Color.accentColor)
      .lineLimit(1)
      .tokenSurface()
  }
}

/// A group of choices in a token's menu, under a heading or none.
struct TokenMenuSection<Value: Hashable> {
  let name: String?
  let options: [Value]
}

/// A choice inside a block's sentence: the chosen value as blue words, the
/// others in a menu on click, the chosen one ticked. Takes the place of a
/// bordered pop-up, and offers every option the pop-up did.
struct TokenMenu<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let sections: [TokenMenuSection<Value>]
  /// How an option reads in the menu.
  let title: (Value) -> String
  /// How the chosen one reads in the sentence, where that is shorter.
  let shown: (Value) -> String

  init(_ label: String, selection: Binding<Value>, sections: [TokenMenuSection<Value>],
       title: @escaping (Value) -> String, shown: ((Value) -> String)? = nil) {
    self.label = label
    _selection = selection
    self.sections = sections
    self.title = title
    self.shown = shown ?? title
  }

  init(_ label: String, selection: Binding<Value>, options: [Value],
       title: @escaping (Value) -> String, shown: ((Value) -> String)? = nil) {
    self.init(label, selection: selection, sections: [TokenMenuSection(name: nil, options: options)], title: title, shown: shown)
  }

  var body: some View {
    Menu {
      ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
        if let name = section.name {
          Section(name) { items(section.options) }
        } else {
          items(section.options)
        }
      }
    } label: {
      TokenLabel(shown(selection))
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(label)
    .accessibilityLabel(Text(label))
    .accessibilityValue(Text(title(selection)))
  }

  private func items(_ options: [Value]) -> some View {
    ForEach(options, id: \.self) { option in
      Button { selection = option } label: {
        if option == selection { Label(title(option), systemImage: "checkmark") } else { Text(title(option)) }
      }
    }
  }
}

/// Text inside a block's sentence, drawn as a token. What is typed is kept
/// here and handed on as it goes, while it makes sense, so the field never
/// rewrites itself under the keys ("1." stays "1." on the way to "1.5"). When
/// the typing ends - Return, Tab, a click elsewhere - it is handed on for the
/// last time; refused, the field beeps and shows what was there.
struct TokenField: View {
  let label: String
  let placeholder: String
  /// What is there now, as it would be written.
  let text: String
  var width: CGFloat = 80
  var isMonospaced = false
  /// Takes the text; `isFinal` is true once the typing ends. Returns false
  /// for text it cannot use, which is fine while typing and refused at the end.
  let take: (_ text: String, _ isFinal: Bool) -> Bool
  @State private var typed = ""
  /// Between the first key and the end of the typing: what the field shows is
  /// what was typed, not what it was turned into.
  @State private var isTyping = false
  /// What `finish` put back in the field itself: that write is not typing,
  /// and must not be handed on again as if it were.
  @State private var putBack: String?
  @FocusState private var isFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    TextField(placeholder, text: $typed)
      .textFieldStyle(.plain)
      .font(isMonospaced ? .body.monospaced() : .body)
      .foregroundStyle(Color.accentColor)
      .focused($isFocused)
      .frame(width: width)
      .tokenSurface(isEditing: isFocused)
      .animation(Motion.unlessStill(Motion.quick, isStill), value: isFocused)
      .onAppear { typed = text }
      // From elsewhere - an undo, say - but never under the keys.
      .onChange(of: text) { if !isTyping { putBack = nil; typed = $0 } }
      .onChange(of: typed) { now in
        if now == putBack { putBack = nil; return }
        guard isFocused, now != text else { return }
        isTyping = true
        _ = take(now, false)
      }
      .onSubmit(finish)
      .onChange(of: isFocused) { if !$0 { finish() } }
      .accessibilityLabel(Text(label))
  }

  private func finish() {
    isTyping = false
    if typed != text, !take(typed, true) { NSSound.beep() }
    if typed != text { putBack = text }
    typed = text
  }
}

/// A decimal number typed into a sentence: megabytes, a test's value, a
/// question's default. Commas read as points.
enum DecimalText {
  static func parse(_ text: String) -> Double? {
    Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
  }

  static func show(_ value: Double) -> String { String(format: "%g", value) }
}
