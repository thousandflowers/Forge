import SwiftUI

/// The files a preset takes, what starts it, and the test they have to pass.
/// Always first on the canvas, never removed. Converting once, the files are
/// already here: the rules only a saved preset needs are folded away.
struct InputBlock: View {
  let conversion: EditorConversion?
  @Binding var category: PresetCategory
  @Binding var inputFormats: Set<String>
  @Binding var nameTrigger: String
  @Binding var gate: Condition?
  @State private var choosingFormats = false
  /// A test that decides whether these files run is not left out of sight.
  @State private var showsRules: Bool

  init(
    conversion: EditorConversion?, category: Binding<PresetCategory>, inputFormats: Binding<Set<String>>,
    nameTrigger: Binding<String>, gate: Binding<Condition?>
  ) {
    self.conversion = conversion
    _category = category
    _inputFormats = inputFormats
    _nameTrigger = nameTrigger
    _gate = gate
    _showsRules = State(initialValue: gate.wrappedValue != nil)
  }

  var body: some View {
    BlockCard(title: "Files that come in", symbol: category.icon, tint: category.tint, remove: nil, inline: false) {
      VStack(alignment: .leading, spacing: 10) {
        if let conversion {
          HStack {
            Text(conversion.title).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button { showsRules.toggle() } label: {
              Label(showsRules ? "Hide rules" : "Rules for a saved preset", systemImage: showsRules ? "chevron.up" : "chevron.right")
                .labelStyle(TrailingIconLabel())
            }
            .buttonStyle(.link)
          }
        } else {
          kindRow
        }

        if conversion == nil || showsRules {
          Divider()
          rules
        }
      }
    }
  }

  /// Which files a saved preset is for.
  private var kindRow: some View {
    HStack(spacing: 6) {
      Text("Takes")
      // A limit it carries (from a habit, say) is what the token says, PNG
      // rather than Images; a kind chosen from the menu takes all of it.
      TokenMenu("Kind", selection: Binding(get: { category }, set: { kind in
        if kind != .custom, category.keeps(inputFormats) != nil { inputFormats = [] }
        category = kind
      }), options: PresetCategory.allCases, title: \.title, shown: shown)

      if category == .custom {
        Button {
          choosingFormats = true
        } label: {
          Label("Choose formats…", systemImage: "line.3.horizontal.decrease.circle")
        }
        // The anchor keeps one width whatever is chosen: a label that grew
        // with the count moved the popover under the pointer at every click.
        .popover(isPresented: $choosingFormats, arrowEdge: .bottom) { InputFormatsPopover(chosen: $inputFormats) }
        Text(inputFormats.isEmpty ? "Any file Forge opens." : InputFormats.chosen(inputFormats.count))
          .font(.callout)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      } else if category.keeps(inputFormats) == nil {
        Text("Every \(category.noun) file dropped on Forge, or into a folder it watches.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// The kind, or the formats it is held to: "PNG", "JPEG, PNG".
  private func shown(_ kind: PresetCategory) -> String {
    guard kind != .custom, let only = kind.keeps(inputFormats) else { return kind.title }
    return only.map(FormatCatalog.name(ofExtension:)).joined(separator: ", ")
  }

  /// What starts a saved preset, and the test its files have to pass.
  private var rules: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Runs when: dropped, or renamed to say so.
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text("Runs when").foregroundStyle(.secondary).frame(width: 74, alignment: .trailing)
        VStack(alignment: .leading, spacing: 6) {
          Text("a file is dropped on Forge, or lands in a folder Forge watches")
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 6) {
            Text("or a file is renamed with the word").font(.callout)
            Text(String(WordMark.current)).foregroundStyle(.tertiary)
            TokenField(label: "Trigger word", placeholder: "word", text: nameTrigger, width: 90, isMonospaced: true) { text, _ in
              nameTrigger = text
              return true
            }
          }
          if !nameTrigger.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("In a watched folder, photo.jpg renamed to photo\(WordMark.current)\(nameTrigger.trimmingCharacters(in: .whitespaces)).jpg runs this preset, whatever the folder's own preset is. The word is dropped from the output's name.")
              .font(.caption)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }

      // Only if: a gate on the whole preset.
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text("Only if").foregroundStyle(.secondary).frame(width: 74, alignment: .trailing)
        VStack(alignment: .leading, spacing: 6) {
          Toggle(isOn: Binding(get: { gate != nil }, set: { gate = $0 ? Condition() : nil })) {
            Text("the file passes a test; otherwise it is left alone")
          }
          .toggleStyle(.checkbox)
          .font(.callout)
          if let current = gate {
            ConditionEditor(condition: Binding(get: { current }, set: { gate = $0 }))
          }
        }
      }
    }
  }
}

/// A label with its icon after the words: "Rules for a saved preset ›".
private struct TrailingIconLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 3) {
      configuration.title
      configuration.icon.imageScale(.small)
    }
  }
}
