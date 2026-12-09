import SwiftUI
import UniformTypeIdentifiers

/// Quick convert: what these files become and where they go, and nothing else.
///
/// Anything finer - a size, a quality, a filter - is the maker's, one press
/// away with the files already in it. Only what these files can really become
/// is offered: a format offered and then refused makes the app look like it
/// did something it did not do.
///
/// Files of more than one kind are never a dead end: the presets that take all
/// of them are offered, and the sheet can be narrowed to one kind at a time.
struct QuickConvertSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var isStill
  @ObservedObject private var installer = ToolInstaller.shared
  @State private var showsAllFormats = false
  @State private var showsAllTools = false
  /// The one kind the sheet has been narrowed to, out of a mixed batch.
  @State private var only: ConvertKind?
  /// How tall the fields are, so the sheet is as tall as they are.
  @State private var fieldsHeight: CGFloat = 320
  /// What each format on show would weigh, for one picture.
  @State private var weights: [UTType: Int64] = [:]

  /// The files the sheet was opened for.
  let sources: [ProcessableFile]
  /// Every preset that is on. Which of them are offered depends on the files
  /// shown, which change when the sheet is narrowed.
  let presets: [RulePreset]
  @Binding var choice: ConvertChoice
  /// The last conversion of this kind, run on the files shown.
  var onSameAsLast: ([ProcessableFile]) -> Void = { _ in }
  let onMore: ([ProcessableFile]) -> Void
  let onConvert: ([ProcessableFile]) -> Void
  /// Makes a format of a file out of sight, to say what it would weigh. Nil:
  /// nothing is weighed.
  var weigh: AskCenter.Preview?

  /// Above this the fields scroll, so the sheet stays inside its window and
  /// the footer is never pushed off the screen.
  private static var tallest: CGFloat {
    let screen = (NSScreen.main?.visibleFrame.height ?? 900) - 300
    // Found by name: opened with files at launch, Forge is not yet the
    // active app and has no main window to ask.
    let parent = NSApp.windows.first { $0.identifier?.rawValue == MenuBarView.windowID } ?? NSApp.mainWindow
    let window = (parent?.contentLayoutRect.height ?? .infinity) - chrome
    return max(240, min(screen, window))
  }
  /// The header, the footer and their dividers, around the fields.
  private static let chrome: CGFloat = 190

  /// The files the sheet is about now.
  private var shown: [ProcessableFile] {
    only.map { kind in sources.filter { $0.convertKind == kind } } ?? sources
  }

  private var kinds: Set<ConvertKind> { Set(shown.compactMap(\.convertKind)) }

  /// The one kind on show, or nil when the batch is mixed. Formats need a
  /// single kind to be about.
  private var kind: ConvertKind? { kinds.count == 1 ? kinds.first : nil }

  /// "2 images", "1 audio file", "4 files": the same words at the top and on
  /// the button.
  private var noun: String { Counting.noun(for: shown) }

  /// What Convert runs on: each its usual way leaves out a file already in
  /// its usual format, which has nothing to become.
  private var converting: [ProcessableFile] {
    choice.isUsual ? shown.filter { ConvertKind.usual(for: $0) != nil } : shown
  }

  /// The presets that take at least one of these files, and whose format every
  /// one of them can become.
  private var offered: [RulePreset] {
    presets.filter { preset in
      shown.contains { preset.accepts($0.url) } && preset.suits(kinds) && preset.suits(shown)
    }
  }

  /// The presets that take every one of these files.
  private var forAll: [RulePreset] {
    offered.filter { preset in shown.allSatisfy { preset.accepts($0.url) } }
  }

  /// The presets that take some of these files: the rest are left as they are.
  private var forSome: [RulePreset] {
    offered.filter { preset in !shown.allSatisfy { preset.accepts($0.url) } }
  }

  /// What a preset for some of the files leaves out, in words.
  private func leftOut(by preset: RulePreset) -> String {
    let kinds = shown.filter { !preset.accepts($0.url) }.map(\.convertKind)
    let words = ConvertKind.allCases.filter(kinds.contains).map { kind in
      let count = kinds.filter { $0 == kind }.count
      return count == 1 ? "the \(kind.title)" : "the \(count) \(kind.plural)"
    }
    return "Leaves out " + ListFormatter.localizedString(byJoining: words)
  }

  private var sameAsLast: LastConversion? { LastConversions.offer(for: shown) }

  private var canConvert: Bool {
    choice.isRunnable(against: presets) && choice.hasDestination
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      // As tall as what has to be answered, with where it goes in sight: a
      // fixed height hid "Goes to" under the footer.
      ScrollView {
        fields
          .padding(Metrics.inset)
          .background(GeometryReader { Color.clear.preference(key: FieldsHeight.self, value: $0.size.height) })
      }
      .frame(height: min(fieldsHeight, Self.tallest))
      Divider()
      footer
    }
    .frame(width: 680)
    .onPreferenceChange(FieldsHeight.self) { fieldsHeight = $0 }
    // The sheet is where an install is started, so it is where it is confirmed.
    .confirmsToolInstalls(with: installer)
    .translucentSheet()
  }

  // MARK: - Header

  private var header: some View {
    HStack(spacing: 12) {
      HStack(spacing: -12) {
        ForEach(shown.prefix(3)) { FileThumb(file: $0, size: 36) }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text("Convert \(noun)").font(.title3.weight(.semibold)).lineLimit(1)
        Text(subhead).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(subhead)
      }
      Spacer(minLength: 8)
      if only != nil {
        Button("Show all \(Counting.counted(sources.count, "file", "files"))") { narrow(to: nil) }
      }
    }
    .padding(Metrics.inset)
  }

  private var subhead: String {
    let size = shown.reduce(Int64(0)) { $0 + $1.fileSize }.sizeText
    if shown.count == 1 {
      let file = shown[0]
      // A film has both: how large and how long.
      let length = file.dimensions == nil ? nil : file.duration.map { Tool.clock($0.rounded()) }
      return ([file.fileName, size, file.measure, length].compactMap { $0 }).joined(separator: " · ")
    }
    guard kind != nil else { return "\(Counting.kinds(of: shown)) · \(size) in all" }
    return "\(size) in all · \(shown.map(\.fileName).joined(separator: ", "))"
  }

  // MARK: - Fields

  private var fields: some View {
    VStack(alignment: .leading, spacing: Metrics.gap) {
      if kinds.isEmpty {
        unopenable
      } else if let kind {
        formatCard(for: kind)
        toolCard
        if !offered.isEmpty { presetField }
      } else {
        mixed
      }
      if choice.draft.parameters.contains(where: { $0.source == .prompt }) { questions }
      if !PresetChip.said(choice.steps).isEmpty {
        Text("Also: \(PresetChip.said(choice.steps).joined(separator: " · ")). Change it in More options…")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      card(title: "Goes to", symbol: "folder", tint: .gray) {
        DestinationPicker(
          mode: $choice.destinationMode,
          url: $choice.destinationURL,
          fileCount: shown.count,
          sampleName: shown.first?.fileName,
          sampleExtension: choice.formats.first?.preferredFilenameExtension
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// More than one kind: what works on all of them, and a way to take one kind
  /// at a time.
  @ViewBuilder private var mixed: some View {
    let usual = ConvertKind.usualSummary(of: shown)
    if !forAll.isEmpty || usual != nil {
      card(title: "Works on all of them", symbol: "square.stack.3d.up", tint: .gray) {
        VStack(spacing: 6) {
          // Each kind what it most often becomes, in one go.
          if let usual {
            PresetPickRow(preset: ConvertKind.eachUsual, isChosen: choice.isUsual, note: usual) { choice = choice.eachUsual() }
          }
          ForEach(forAll) { preset in
            PresetPickRow(preset: preset, isChosen: choice.presetID == preset.id) { choice = choice.adopting(preset) }
          }
        }
      }
    }
    if !forSome.isEmpty {
      card(title: "Works on some of them", symbol: "square.stack", tint: .gray) {
        VStack(spacing: 6) {
          ForEach(forSome) { preset in
            PresetPickRow(preset: preset, isChosen: choice.presetID == preset.id, note: leftOut(by: preset)) {
              choice = choice.adopting(preset)
            }
          }
        }
      }
    }
    card(title: forAll.isEmpty && usual == nil ? "One kind at a time" : "Or one kind at a time", symbol: "square.split.2x1", tint: .gray) {
      VStack(alignment: .leading, spacing: 10) {
        if forAll.isEmpty, usual == nil {
          Text(forSome.isEmpty ? "No preset works on all of them, so pick one kind to convert first." : "No preset works on all of them.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        FlowLayout(spacing: 6) {
          ForEach(ConvertKind.allCases.filter(kinds.contains), id: \.self) { kind in
            Button(onlyTitle(kind)) { narrow(to: kind) }
              .buttonStyle(ChipStyle(isChosen: false))
          }
        }
      }
    }
  }

  private func onlyTitle(_ kind: ConvertKind) -> String {
    let count = sources.filter { $0.convertKind == kind }.count
    return count == 1 ? "Only the \(kind.title)" : "Only the \(count) \(kind.plural)"
  }

  private func narrow(to kind: ConvertKind?) {
    withAnimation(Motion.unlessStill(Motion.move, isStill)) {
      only = kind
      showsAllFormats = false
      showsAllTools = false
      // What was chosen was chosen for other files.
      choice = choice.cleared()
    }
  }

  private func formatCard(for kind: ConvertKind) -> some View {
    let groups = kind.offeredGroups(for: shown).filter { !$0.formats.isEmpty }
    let all = groups.flatMap(\.formats)
    let leading = kind.leading(of: all)
    // A format chosen from the long list stays on show once it is folded away.
    let chosen = all.filter { format in !leading.contains(format) && isChosen(format) }
    let tools = ToolOffers.missing(for: [kind])

    return card(.format) {
      VStack(alignment: .leading, spacing: 10) {
        if showsAllFormats {
          ForEach(groups) { group in
            VStack(alignment: .leading, spacing: 5) {
              if groups.count > 1 { Text(group.title).font(.caption).foregroundStyle(.secondary) }
              formatChips(group.formats)
            }
          }
          // What a tool that is not here would add, with the button that adds
          // it. The formats appear above as soon as it is in.
          ForEach(tools, id: \.id) { tool in
            ToolOfferRow(tool: tool, because: "With \(tool.name): \(tool.adds).", installer: installer)
          }
        } else {
          formatChips(leading + chosen)
        }
        if leading.count < all.count || !tools.isEmpty {
          Button(showsAllFormats ? "Fewer formats" : "All formats…") {
            withAnimation(Motion.unlessStill(Motion.move, isStill)) { showsAllFormats.toggle() }
          }
          .buttonStyle(.link)
        }
      }
    }
    .task(id: Weighing(file: FormatWeights.file(among: shown)?.id, formats: (showsAllFormats ? all : leading + chosen).compactMap(\.type), steps: choice.steps)) {
      await weighFormats((showsAllFormats ? all : leading + chosen).compactMap(\.type))
    }
  }

  /// What is weighed: the picture, the formats on show and what else is done.
  private struct Weighing: Equatable {
    let file: UUID?
    let formats: [UTType]
    let steps: [Operation]
  }

  /// Each format on show made of the one picture, as the menu over a file
  /// does. A batch is not weighed: it would take as long as converting it.
  private func weighFormats(_ formats: [UTType]) async {
    weights = [:]
    guard let weigh, let file = FormatWeights.file(among: shown) else { return }
    let found = await FormatWeights.measure(formats, with: choice.steps, of: file, by: weigh)
    if !Task.isCancelled { weights = found }
  }

  /// How many are shown before all of them are asked for.
  private static let fewTools = 6

  @ViewBuilder private var toolCard: some View {
    // What can be done follows what they become: an RTF made into a PDF can
    // be divided page by page.
    let all = Tool.all(for: shown, becoming: choice.formats.first)
    let few = Array(all.prefix(Self.fewTools))
    // What was chosen stays on show once the rest is folded away.
    let visible = showsAllTools ? all : few + all.dropFirst(Self.fewTools).filter(isChosen)
    if !all.isEmpty {
      card(.tool) {
        VStack(alignment: .leading, spacing: 10) {
          FlowLayout(spacing: 6) {
            ForEach(visible, id: \.word) { tool in
              Button(tool.title) { choice = choice.toggling(tool) }
                .buttonStyle(ChipStyle(isChosen: isChosen(tool)))
                .help("\(tool.kind.summary). In a file\u{2019}s name: \(WordMark.word(tool.word))")
            }
          }
          if all.count > few.count {
            Button(showsAllTools ? "Fewer changes" : "All \(all.count) changes…") {
              withAnimation(Motion.unlessStill(Motion.move, isStill)) { showsAllTools.toggle() }
            }
            .buttonStyle(.link)
          }
        }
      }
    }
  }

  private func isChosen(_ tool: Tool) -> Bool { choice.draft.actions.contains(.tool(tool)) }

  /// Without a change the new format has no use for: Divide page by page goes
  /// when an RTF is to be an RTF after all.
  private func fitting(_ chosen: ConvertChoice) -> ConvertChoice {
    let offered = Set(Tool.all(for: shown, becoming: chosen.formats.first).map(\.kind))
    var kept = chosen
    kept.draft.actions = chosen.draft.actions.filter { if case .tool(let tool) = $0 { return offered.contains(tool.kind) } else { return true } }
    return kept
  }

  private func formatChips(_ formats: [OutputFormat]) -> some View {
    FlowLayout(spacing: 6) {
      ForEach(formats) { format in
        Button {
          if let type = format.type { choice = fitting(choice.choosing(type)) }
        } label: {
          HStack(spacing: 6) {
            Text(format.label)
            if let bytes = format.type.flatMap({ weights[$0] }) { weight(bytes, isChosen: isChosen(format)) }
          }
        }
        .buttonStyle(ChipStyle(isChosen: isChosen(format)))
      }
    }
  }

  /// What it would weigh, as the menu says it: "3.8 MB, bigger" in orange.
  private func weight(_ bytes: Int64, isChosen: Bool) -> some View {
    let isBigger = shown.first.map { Foresight.isBigger(bytes, than: $0.fileSize) } ?? false
    return Text(SizeWords.said(bytes.sizeText, isBigger: isBigger))
      .font(.caption.monospacedDigit())
      .foregroundStyle(isChosen ? Color.white.opacity(0.85) : isBigger ? Color.heavier : Color.secondary)
  }

  private func isChosen(_ format: OutputFormat) -> Bool {
    format.type.map(choice.formats.contains) ?? false
  }

  /// The user's presets for this kind, as the same chips as the formats: a
  /// quiet title and no box, a way in beside the formats rather than one more
  /// question.
  private var presetField: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Or one of your presets")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
      FlowLayout(spacing: 6) {
        ForEach(offered) { preset in
          Button(preset.name) { choice = choice.adopting(preset) }
            .buttonStyle(ChipStyle(isChosen: choice.presetID == preset.id))
            .help(preset.description.isEmpty ? preset.name : preset.description)
        }
      }
    }
  }

  /// What the chain asks for, asked here.
  private var questions: some View {
    card(title: "Asks each time", symbol: "questionmark.circle", tint: LibraryEntry.Group.ask.color) {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(choice.draft.parameters.filter { $0.source == .prompt }) { parameter in
          HStack(spacing: 10) {
            Text(parameter.label.isEmpty ? parameter.kind.title : parameter.label)
              .frame(width: 150, alignment: .leading)
              .foregroundStyle(.secondary)
            AnswerField(
              parameter: parameter,
              answer: Binding(get: { choice.answers[parameter.key] }, set: { choice.answers[parameter.key] = $0 })
            )
            .frame(width: 90)
            if !parameter.kind.unit.isEmpty { Text(parameter.kind.unit).foregroundStyle(.secondary) }
          }
        }
      }
    }
  }

  /// No kind at all is not "more than one": it is files Forge cannot open, and
  /// the useful thing to say is what would open them.
  private var unopenable: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Forge cannot open these yet.")
        .font(.callout)
        .foregroundStyle(.secondary)
      let tools = Dictionary(grouping: shown.compactMap { ToolOffers.opener(for: $0.url) }, by: \.id).compactMap(\.value.first)
      ForEach(tools, id: \.id) { tool in
        ToolOfferRow(tool: tool, because: "\(tool.name) opens them. It adds \(tool.adds).", installer: installer)
      }
    }
  }

  /// A question the menu beside the pointer asks too, under the same title.
  private func card<Content: View>(_ question: AskRequest.Question, @ViewBuilder content: () -> Content) -> some View {
    card(title: question.title, symbol: question.symbol, tint: question.tint, content: content)
  }

  private func card<Content: View>(title: String, symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      QuestionTitle(title: title, symbol: symbol, tint: tint)
      content()
    }
    .padding(Metrics.cardPadding)
    .frame(maxWidth: .infinity, alignment: .leading)
    .forgeCard()
  }

  // MARK: - Footer

  private var footer: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(plan)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(plan)

      HStack(spacing: 12) {
        Button("More options…") {
          dismiss()
          onMore(shown)
        }
        .disabled(kinds.isEmpty)
        .help(moreHelp)

        Spacer(minLength: 12)

        if let last = sameAsLast {
          let chain = PresetChip.said(last.preset.actions).joined(separator: " · ")
          Button {
            dismiss()
            onSameAsLast(shown)
          } label: {
            Text("Same as last: \(chain)").lineLimit(1).truncationMode(.tail)
          }
          .help("Convert the way the last \(kind?.title ?? "file") was: \(chain)")
        }
        Button("Cancel", role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button {
          dismiss()
          onConvert(converting)
        } label: {
          Text("Convert \(Counting.noun(for: converting))").frame(minWidth: 76)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(!canConvert)
      }
    }
    .padding(Metrics.inset)
  }

  /// What is behind More options… for these files, and nothing they cannot use.
  private var moreHelp: String {
    let inside = kind.map { kind in
      [
        kind.supportsResize ? "resize" : nil,
        kind.supportsQuality ? "quality" : nil,
        kind.supportsFilter ? "filters" : nil,
        kind.supportsCodec ? "codec" : nil,
      ].compactMap { $0 }
    } ?? []
    let what = inside.isEmpty ? "Every step" : inside.joined(separator: ", ").capitalizedFirst + " and every other step"
    return "\(what), in the editor with these files."
  }

  /// What Convert will do, said once in the order it matters: how much, what
  /// changes, where it lands.
  private var plan: String {
    let preset = choice.resolved(against: presets)
    guard preset != nil || choice.isUsual else {
      return shown.count == 1 ? "Choose what it should become." : "Choose what they should become."
    }

    var parts = [Counting.noun(for: converting)]
    let chain = preset.map { PresetChip.said($0.actions).joined(separator: " · ") } ?? "each its usual way"
    if !chain.isEmpty { parts.append(chain) }

    switch choice.destinationMode {
    case .overwrite:
      parts.append(shown.count == 1 ? "replacing the original" : "replacing the originals")
    case .copyTo:
      parts.append(choice.destinationURL.map { "into \($0.lastPathComponent)" } ?? DestinationPicker.beside(shown.count).lowercased())
    case .moveTo:
      guard let folder = choice.destinationURL else {
        return parts.joined(separator: " · ") + ". Choose a folder for them to go to."
      }
      parts.append("moved into \(folder.lastPathComponent)")
    }
    return parts.joined(separator: " · ")
  }
}

private struct FieldsHeight: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension String {
  var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// A number the chain asks for. What is typed is kept as typed while it is
/// typed - "1" on the way to "15" is not snapped to the lowest allowed - and
/// tidied into range when the field is left or Return is pressed.
private struct AnswerField: View {
  let parameter: PresetParameter
  @Binding var answer: Double?
  @State private var text: String
  @FocusState private var isFocused: Bool

  init(parameter: PresetParameter, answer: Binding<Double?>) {
    self.parameter = parameter
    _answer = answer
    _text = State(initialValue: Self.format(answer.wrappedValue ?? parameter.defaultValue))
  }

  var body: some View {
    TextField(parameter.kind.title, text: $text)
      .focused($isFocused)
      .onSubmit(commit)
      .onChange(of: isFocused) { focused in if !focused { commit() } }
      // Every keystroke that reads as a number counts at once, in range, so
      // Convert pressed straight after typing uses what was typed.
      .onChange(of: text) { typed in if let value = Self.parse(typed) { answer = clamped(value) } }
  }

  private func commit() {
    let value = Self.parse(text).map(clamped) ?? answer ?? parameter.defaultValue
    answer = value
    text = Self.format(value)
  }

  private func clamped(_ value: Double) -> Double {
    min(max(value, parameter.kind.range.lowerBound), parameter.kind.range.upperBound)
  }

  private static func parse(_ text: String) -> Double? {
    Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
  }

  private static func format(_ value: Double) -> String { String(format: "%g", value) }
}

/// One preset in the list of what works on every file: its name, what it does,
/// and a check when it is the one chosen.
private struct PresetPickRow: View {
  let preset: RulePreset
  let isChosen: Bool
  /// What it leaves out, said instead of what it does.
  var note: String? = nil
  let action: () -> Void

  private var detail: String {
    if let note { return note }
    return preset.description.isEmpty ? PresetChip.said(preset.actions).joined(separator: " · ") : preset.description
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: preset.category.icon)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 26, height: 26)
          .background(preset.category.tint.gradient, in: RoundedRectangle(cornerRadius: Radius.token, style: .continuous))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text(preset.name).font(.callout.weight(.semibold)).lineLimit(1)
          Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(detail)
        }
        Spacer(minLength: 8)
        if isChosen {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).accessibilityHidden(true)
        }
      }
      .padding(8)
      .contentShape(Rectangle())
    }
    .buttonStyle(PickRowStyle(isChosen: isChosen))
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// A row that can be picked: a hairline, lit under the pointer, darker while
/// pressed, and the accent's edge when chosen.
private struct PickRowStyle: ButtonStyle {
  let isChosen: Bool

  func makeBody(configuration: Configuration) -> some View {
    RowBody(configuration: configuration, isChosen: isChosen)
  }

  private struct RowBody: View {
    let configuration: Configuration
    let isChosen: Bool
    @State private var isUnder = false

    var body: some View {
      let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
      configuration.label
        .background(shape.fill(isChosen ? Color.accentColor.opacity(0.12) : Color.primary.opacity(isUnder ? 0.06 : 0)))
        .overlay(shape.strokeBorder(isChosen ? Color.accentColor : Color.primary.opacity(0.08)))
        .opacity(configuration.isPressed ? 0.7 : 1)
        .onHover { isUnder = $0 }
    }
  }
}
