import SwiftUI

/// What a tool needs said, in as few controls as it takes.
struct ToolRow: View {
  @Binding var tool: Tool

  private static let shapes: [(Int, Int)] = [(1, 1), (4, 5), (3, 4), (2, 3), (9, 16), (16, 9), (3, 2), (4, 3), (21, 9)]
  private static let speeds: [Double] = [0.25, 0.5, 0.75, 1.25, 1.5, 2, 4, 8]

  var body: some View {
    switch tool {
    case .trim(let span, let fast):
      HStack(spacing: 6) {
        moment("From", span.from, none: "the start") { tool = .trim(Span(from: $0, to: span.to), fast: fast) }
        Text("to").foregroundStyle(.secondary)
        moment("To", span.to, none: "the end") { tool = .trim(Span(from: span.from, to: $0), fast: fast) }
        Toggle("Fast", isOn: Binding(get: { fast }, set: { tool = .trim(span, fast: $0) }))
          .toggleStyle(.checkbox)
          .help("Not encoded again, so it is fast. The moment before the cut stays in the file, hidden.")
      }
    case .divide(let division): divide(division)
    case .speed(let speed):
      TokenMenu("Speed", selection: Binding(get: { speed }, set: { tool = .speed($0) }),
                options: Array(Set(Self.speeds + [speed])).sorted(), title: { "\(Tool.text($0))×" })
    case .loop(let times):
      HStack(spacing: 6) {
        NumberToken(value: Binding(get: { times }, set: { tool = .loop($0 ?? times) }), placeholder: "2", range: 2...100, startingFrom: times)
          .accessibilityLabel(Text("Times"))
        Text("times").foregroundStyle(.secondary)
      }
    case .turn(let turn):
      TokenMenu("Turn or mirror", selection: Binding(get: { turn }, set: { tool = .turn($0) }),
                options: Tool.Turn.allCases, title: \.title)
    case .crop(let crop): cropping(crop)
    case .pages(let list): pages(list) { tool = .pages($0) }
    case .dropPages(let list): pages(list) { tool = .dropPages($0) }
    case .frames(let seconds):
      HStack(spacing: 6) {
        moment("Seconds apart", seconds, none: "5") { if let value = $0, value > 0 { tool = .frames(every: value) } }
        Text("seconds").foregroundStyle(.secondary)
      }
    case .sync(let thousandths):
      HStack(spacing: 6) {
        NumberToken(value: Binding(get: { thousandths }, set: { if let value = $0, value != 0 { tool = .sync(value) } }), placeholder: "250", range: -10_000...10_000, startingFrom: thousandths)
        Text("milliseconds later").foregroundStyle(.secondary)
      }
    case .adjust(let what, let much):
      HStack(spacing: 6) {
        TokenMenu("Adjust", selection: Binding(get: { what }, set: { tool = .adjust($0, min(max(much, $0.range.lowerBound), $0.range.upperBound)) }),
                  options: Tool.Adjustment.allCases, title: { $0.rawValue.capitalized })
        NumberToken(value: Binding(get: { much }, set: { if let value = $0, value != 0 { tool = .adjust(what, value) } }), placeholder: "10", range: what.range, startingFrom: much)
      }
    case .border(let width, let isBlack):
      HStack(spacing: 6) {
        NumberToken(value: Binding(get: { width }, set: { tool = .border($0 ?? width, isBlack: isBlack) }), placeholder: "40", range: 1...9999, startingFrom: width)
        Text("px").foregroundStyle(.secondary)
        Toggle("Black", isOn: Binding(get: { isBlack }, set: { tool = .border(width, isBlack: $0) })).toggleStyle(.checkbox)
      }
    case .mark(let text):
      TokenField(label: "Words", placeholder: "© Your name", text: text, width: 200) { typed, _ in
        let tidy = typed.trimmingCharacters(in: .whitespaces)
        guard !tidy.isEmpty else { return false }
        tool = .mark(tidy)
        return true
      }
    case .digest(let digest):
      TokenMenu("Fingerprint", selection: Binding(get: { digest }, set: { tool = .digest($0) }),
                options: Tool.Digest.allCases, title: { Tool.digest($0).title })
    case .without(let part):
      TokenMenu("Leave out", selection: Binding(get: { part }, set: { tool = .without($0) }),
                options: Tool.Without.allCases, title: { Tool.without($0).title })
    case .upscale(let times): picked("Times", times, [2, 3, 4], { "\($0)×" }) { tool = .upscale($0) }
    case .scale(let share): typed(share, in: Tool.shares, "% of its size") { tool = .scale($0) }
    case .density(let times): picked("Density", times, Array(Tool.densities), { "\($0)×" }) { tool = .density($0) }
    case .slowMotion(let times): picked("Times", times, [2, 4, 8], { "\($0)×" }) { tool = .slowMotion($0) }
    case .round(let radius): typed(radius, in: 10...9999, "px") { tool = .round($0) }
    case .roughGPS(let kilometres): typed(kilometres, in: 1...1000, "km") { tool = .roughGPS($0) }
    case .rate(let frames): typed(frames, in: 1...240, "frames a second") { tool = .rate($0) }
    case .lines(let lines): picked("Resolution", lines, [480, 720, 1080, 1440, 2160], { $0 == 2160 ? "4K" : "\($0)p" }) { tool = .lines($0) }
    case .dpi(let dots): typed(dots, in: 36...1200, "dpi") { tool = .dpi($0) }
    case .sheet(let count): picked("Pages", count, Tool.sheets, { "\($0)" }) { tool = .sheet($0) }
    case .tile(let across, let down):
      HStack(spacing: 6) {
        typed(across, in: 1...99, "across") { tool = .tile($0, $0 * down > 1 ? down : 2) }
        typed(down, in: 1...99, "down") { tool = .tile(across * $0 > 1 ? across : 2, $0) }
      }
    case .still(let second):
      moment("At", second, none: "0:10") { if let value = $0 { tool = .still(at: value) } }
    case .fade(let seconds):
      HStack(spacing: 6) {
        moment("Seconds", seconds, none: "2") { if let value = $0, value > 0 { tool = .fade(value) } }
        Text("seconds").foregroundStyle(.secondary)
      }
    case .pitch(let steps):
      HStack(spacing: 6) {
        NumberToken(value: Binding(get: { steps }, set: { if let value = $0, value != 0 { tool = .pitch(value) } }), placeholder: "2", range: Tool.pitches, startingFrom: steps)
        Text("semitones").foregroundStyle(.secondary)
      }
    case .tidy(let tidying):
      TokenMenu("Tidy the code", selection: Binding(get: { tidying }, set: { tool = .tidy($0) }),
                options: Tool.Tidying.allCases, title: { Tool.tidy($0).title })
    case .mute, .normalize, .reverse, .removeBackground, .lighter, .wave, .enhance, .scan, .gray, .srgb, .blurBackground, .layers,
         .voice, .mono, .noSilence, .lock, .unlock, .numbers, .pictures, .tables:
      Text(tool.kind.summary).font(.callout).foregroundStyle(.secondary)
    }
  }

  private func moment(_ label: String, _ value: Double?, none: String, set: @escaping (Double?) -> Void) -> some View {
    TokenField(label: label, placeholder: none, text: value.map(Tool.clock) ?? "", width: 80) { typed, isFinal in
      let tidy = typed.trimmingCharacters(in: .whitespaces)
      // Emptied on the way to another time is not "the start" yet.
      if tidy.isEmpty { if isFinal { set(nil) }; return isFinal }
      guard let seconds = Tool.seconds(tidy) else { return false }
      set(seconds)
      return true
    }
  }

  private func typed(_ value: Int, in range: ClosedRange<Int>, _ unit: String, set: @escaping (Int) -> Void) -> some View {
    HStack(spacing: 6) {
      NumberToken(value: Binding(get: { value }, set: { set($0 ?? value) }), placeholder: "\(value)", range: range, startingFrom: value)
        .accessibilityLabel(Text(unit))
      Text(unit).foregroundStyle(.secondary)
    }
  }

  private func picked(_ label: String, _ value: Int, _ all: [Int], _ title: @escaping (Int) -> String, set: @escaping (Int) -> Void) -> some View {
    TokenMenu(label, selection: Binding(get: { value }, set: set), options: Array(Set(all + [value])).sorted(), title: title)
  }

  private func pages(_ list: PageList, set: @escaping (PageList) -> Void) -> some View {
    TokenField(label: "Pages", placeholder: "2-5, 8", text: list.text, width: 140) { typed, _ in
      guard let list = PageList(typed.filter { !$0.isWhitespace }) else { return false }
      set(list)
      return true
    }
  }

  /// "Into [2] parts", "Every [30] seconds", "Every [1] pages", "By chapter":
  /// the way is a token, and the number sits between its words.
  @ViewBuilder
  private func divide(_ division: Tool.Division) -> some View {
    HStack(spacing: 6) {
      TokenMenu("Divide", selection: Binding(get: { division.way }, set: { tool = .divide($0.blank) }),
                options: Tool.Division.Way.allCases, title: \.title, shown: \.word)
      switch division {
      case .every(let seconds): moment("Seconds", seconds, none: "30") { if let value = $0, value > 0 { tool = .divide(.every(value)) } }
      case .parts(let count):
        NumberToken(value: Binding(get: { count }, set: { tool = .divide(.parts($0 ?? count)) }), placeholder: "2", range: 2...500, startingFrom: count)
          .accessibilityLabel(Text("Parts"))
      case .pages(let count):
        NumberToken(value: Binding(get: { count }, set: { tool = .divide(.pages($0 ?? count)) }), placeholder: "1", range: 1...9999, startingFrom: count)
          .accessibilityLabel(Text("Pages"))
      case .chapters: EmptyView()
      }
      if let unit = division.way.unit { Text(unit).foregroundStyle(.secondary) }
    }
  }

  @ViewBuilder
  private func cropping(_ crop: Tool.Crop) -> some View {
    switch crop {
    case .shape(let across, let down):
      let own = [(across, down)].filter { one in !Self.shapes.contains { $0 == one } }
      TokenMenu("Shape", selection: Binding(get: { "\(across):\(down)" }, set: { text in
        let sides = text.split(separator: ":").compactMap { Int($0) }
        if sides.count == 2 { tool = .crop(.shape(sides[0], sides[1])) }
      }), options: (Self.shapes + own).map { "\($0.0):\($0.1)" }, title: { $0 })
    case .box(let x, let y, let width, let height):
      Text("\(width) × \(height) from \(x), \(y)").font(.callout).foregroundStyle(.secondary)
    case .cell: Text(tool.title).font(.callout).foregroundStyle(.secondary)
    }
  }
}

extension Tool.Division {
  enum Way: CaseIterable {
    case parts, every, chapters, pages

    var title: String {
      switch self {
      case .parts: return "Into parts"
      case .every: return "Every few seconds"
      case .chapters: return "By chapter"
      case .pages: return "Every few pages"
      }
    }

    /// The word before the number, in the sentence.
    var word: String {
      switch self {
      case .parts: return "Into"
      case .every, .pages: return "Every"
      case .chapters: return "By chapter"
      }
    }

    /// The word after the number, where there is one.
    var unit: String? {
      switch self {
      case .parts: return "parts"
      case .every: return "seconds"
      case .pages: return "pages"
      case .chapters: return nil
      }
    }

    var blank: Tool.Division {
      switch self {
      case .parts: return .parts(2)
      case .every: return .every(30)
      case .chapters: return .chapters
      case .pages: return .pages(1)
      }
    }
  }

  var way: Way {
    switch self {
    case .parts: return .parts
    case .every: return .every
    case .chapters: return .chapters
    case .pages: return .pages
    }
  }
}
