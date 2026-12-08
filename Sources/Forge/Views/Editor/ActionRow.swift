import SwiftUI
import UniformTypeIdentifiers

struct ActionRow: View {
  @Binding var action: Action
  @State private var showingCustomSize = false

  var body: some View {
    settings
  }

  @ViewBuilder
  private var settings: some View {
    switch action.operation {
    case .convertFormat(let to):
      // At the top level formats have a block of their own; inside an arm a
      // copy picks the one format it comes out as.
      FormatChips(offered: OutputFormat.images + OutputFormat.video + OutputFormat.audio + OutputFormat.documents, chosen: to) { action.operation = .convertFormat(to: $0) }

    case .join:
      Text("Every copy carries on from here, each still its own file.")
        .font(.callout)
        .foregroundStyle(.secondary)

    case .merge(let kind):
      TokenMenu("Merge into", selection: Binding(get: { kind }, set: { action.operation = .merge($0) }),
                options: MergeKind.allCases, title: \.title)

    case .resize(let width, let height, let mode):
      HStack(spacing: 6) {
        numberField("Width", value: width) {
          action.operation = .resize(width: $0, height: height, fitMode: mode)
        }
        Text("×").foregroundStyle(.secondary)
        numberField("Height", value: height) {
          action.operation = .resize(width: width, height: $0, fitMode: mode)
        }
        unitToken(isShare: false)
        TokenMenu("How it fits", selection: Binding(
          get: { mode },
          set: { action.operation = .resize(width: width, height: height, fitMode: $0) }
        ), options: ResizeFitMode.allCases, title: \.title)
        // The micro menu: a frame to drag, ready-made shapes, how it fits.
        IconButton("aspectratio", help: "Custom size: drag a frame, pick a shape") { showingCustomSize = true }
          .popover(isPresented: $showingCustomSize, arrowEdge: .bottom) {
            CustomSizeMenu(
              width: Binding(get: { width }, set: { setResize(width: .some($0)) }),
              height: Binding(get: { height }, set: { setResize(height: .some($0)) }),
              fit: Binding(get: { mode }, set: { setResize(fit: $0) })
            )
          }
      }

    case .quality(let level):
      HStack(spacing: 6) {
        NumberToken(
          value: Binding(get: { level }, set: { action.operation = .quality(level: $0 ?? level) }),
          placeholder: "\(level)", range: 1...100, startingFrom: level
        )
        .accessibilityLabel(Text("Quality"))
        Text("%").foregroundStyle(.secondary)
        Slider(
          value: Binding(
            get: { Double(level) },
            set: { action.operation = .quality(level: Int($0.rounded())) }
          ),
          // No step: on macOS a step draws a tick for every one of the hundred.
          in: 1...100
        )
        .frame(maxWidth: 160)
        .accessibilityLabel(Text("Quality"))
      }

    case .filter(let type):
      TokenMenu("Filter", selection: Binding(get: { type }, set: { action.operation = .filter(type: $0) }),
                options: FilterType.allCases, title: { $0.rawValue.capitalized })

    case .encode(let codec):
      TokenMenu("Codec", selection: Binding(get: { codec }, set: { action.operation = .encode(codec: $0) }), sections: [
        TokenMenuSection(name: "Video", options: Codec.videoCodecs),
        TokenMenuSection(name: "Audio", options: Codec.audioCodecs),
      ], title: \.title)

    case .film(let settings):
      FilmSettingsView(settings: Binding(get: { settings }, set: { action.operation = .film($0) }))

    case .tool(.scale(let share)):
      // A share of its size; the unit token goes back to pixels.
      HStack(spacing: 6) {
        ToolRow(tool: toolBinding(.scale(share)))
        unitToken(isShare: true)
      }

    case .tool(let tool):
      ToolRow(tool: toolBinding(tool))

    case .when, .split:
      EmptyView()

    case .stripMetadata(let policy):
      // Keeping is a choice too: it overrules a general preference to remove.
      TokenMenu("Author and location", selection: Binding(get: { policy }, set: { action.operation = .stripMetadata(policy: $0) }),
                options: PrivacyPolicy.allCases, title: \.blockTitle)

    case .limitSize(let bytes):
      HStack(spacing: 6) {
        TokenField(label: "Largest size, in megabytes", placeholder: "10", text: DecimalText.show(Double(bytes) / 1_000_000)) { text, _ in
          guard let megabytes = DecimalText.parse(text), megabytes > 0 else { return false }
          action.operation = .limitSize(bytes: Int(megabytes * 1_000_000))
          return true
        }
        Text("MB").foregroundStyle(.secondary)
      }

    case .recognizeText(let languages):
      TokenMenu("Language", selection: Binding(
        get: { languages.first ?? "" },
        set: { action.operation = .recognizeText(languages: $0.isEmpty ? [] : [$0]) }
      ), options: [""] + TextRecognizer.supportedLanguages, title: Self.languageName)
    }
  }

  /// A language as words: "English (United States)" rather than "en-US".
  static func languageName(_ code: String) -> String {
    guard !code.isEmpty else { return "Detect automatically" }
    return Locale(identifier: "en_US").localizedString(forIdentifier: code) ?? code
  }

  private func toolBinding(_ tool: Tool) -> Binding<Tool> {
    Binding(get: { tool }, set: { tool in
      guard let readable = tool.readable else { return NSSound.beep() }
      action.operation = .tool(readable)
    })
  }

  /// Pixels or a share of its size, both ways: a resize becomes a scale and
  /// back, each starting where a new one would.
  private func unitToken(isShare: Bool) -> some View {
    TokenMenu("Unit", selection: Binding(get: { isShare }, set: { share in
      guard share != isShare else { return }
      action.operation = share ? .tool(.scale(50)) : ActionKind.resize.blank(for: .image)
    }), options: [false, true], title: { $0 ? "%" : "px" })
  }

  /// Changes one side of a resize, reading the other side from the operation
  /// as it is now: the menu sets width and then height in one go, and a
  /// value captured before the first change would put the width back.
  private func setResize(width newWidth: Int?? = nil, height newHeight: Int?? = nil, fit newFit: ResizeFitMode? = nil) {
    guard case .resize(let width, let height, let fit) = action.operation else { return }
    action.operation = .resize(width: newWidth ?? width, height: newHeight ?? height, fitMode: newFit ?? fit)
  }

  /// A number in the sentence: click and type, ↑↓, drag sideways, Tab, Esc.
  private func numberField(_ label: String, value: Int?, set: @escaping (Int?) -> Void) -> some View {
    NumberToken(value: Binding(get: { value }, set: set), placeholder: "auto")
      .help(label)
      .accessibilityLabel(Text(label))
  }
}

/// The output formats offered, taken from what this machine can really write
/// rather than a list typed out by hand.
