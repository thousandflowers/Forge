import SwiftUI

/// One thing the preset asks for, and where the answer comes from: a window
/// once per batch, or the file's own name. Files that say nothing use the
/// default.
struct QuestionBlock: View {
  @Binding var parameter: PresetParameter
  let keyIsSound: Bool
  var isSelected = false
  var onSelect: (() -> Void)? = nil
  let remove: () -> Void

  var body: some View {
    BlockCard(title: parameter.kind.blockTitle, symbol: parameter.kind.symbol, tint: LibraryEntry.Group.ask.color,
              remove: remove, inline: false, isSelected: isSelected, removeHelp: "Remove this question",
              onSelect: onSelect) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          Text("Ask").foregroundStyle(.secondary)
          TokenField(label: "Question", placeholder: "Question", text: parameter.label, width: 200) { text, _ in
            parameter.label = text
            return true
          }
          Text("and call the answer").foregroundStyle(.secondary)
          TokenField(label: "Name of the answer", placeholder: "name", text: parameter.key, width: 90, isMonospaced: true) { text, isFinal in
            let tidy = text.trimmingCharacters(in: .whitespaces)
            guard !tidy.isEmpty else { return !isFinal }
            parameter.key = tidy
            return true
          }
          .help("Use it in a name template as {\(parameter.key)}")
        }
        if !keyIsSound {
          Label("Another question uses this name. Give each its own.", systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
        }

        HStack(spacing: 6) {
          Text("Answer").foregroundStyle(.secondary)
          TokenMenu("Where the answer comes from", selection: $parameter.source,
                    options: PresetParameter.Source.allCases, title: \.title)
          Text("default").foregroundStyle(.secondary)
          TokenField(label: "Default answer", placeholder: "Default", text: DecimalText.show(parameter.defaultValue)) { text, isFinal in
            let range = parameter.kind.range
            guard let typed = DecimalText.parse(text) else { return false }
            // While typing, only what is already in range: "1" on the way to
            // 1920 is not a width of 16.
            guard isFinal || range.contains(typed) else { return true }
            parameter.defaultValue = min(max(typed, range.lowerBound), range.upperBound)
            return true
          }
          Text(parameter.kind.unit).foregroundStyle(.secondary)
        }

        Text(parameter.source == .prompt
          ? "A small window asks for it once per batch, before the files run."
          : "Read from the file's own name: \(parameter.nameExample) says it. A file that says nothing uses the default.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

extension PresetParameter.Kind {
  /// Each question its own picture, all of them questions.
  var symbol: String {
    switch self {
    case .maxFileSize: return "questionmark.circle"
    case .width: return "questionmark.square"
    case .quality: return "questionmark.diamond"
    }
  }
}
