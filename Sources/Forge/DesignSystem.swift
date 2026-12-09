import SwiftUI

/// The app's top-level navigation destinations (sidebar).
enum AppSection: String, CaseIterable, Identifiable {
  case process, presets, store, folders, history
  var id: String { rawValue }

  var title: String {
    switch self {
    case .process: return "Convert"
    case .presets: return "Presets"
    case .store: return "Store"
    case .folders: return "Folders"
    case .history: return "History"
    }
  }

  var icon: String {
    switch self {
    case .process: return "arrow.triangle.2.circlepath"
    case .presets: return "slider.horizontal.3"
    case .store: return "bag"
    case .folders: return "folder"
    case .history: return "clock"
    }
  }
}

extension ProcessingStatus {
  var color: Color {
    switch self {
    case .pending, .cancelled, .skipped: return .secondary
    case .processing: return .heavier
    case .completed: return .lighter
    case .failed: return .failure
    }
  }

  var systemImage: String {
    switch self {
    case .pending: return "circle"
    case .processing: return "arrow.triangle.2.circlepath"
    case .completed: return "checkmark.circle.fill"
    case .cancelled: return "slash.circle"
    case .skipped: return "arrow.uturn.right.circle"
    case .failed: return "xmark.circle.fill"
    }
  }

  var label: some View {
    Label(displayName, systemImage: systemImage)
      .foregroundStyle(color)
      .font(.callout)
  }
}

/// One empty state for every screen: the symbol in a tinted circle, what it is,
/// what to do, and up to two ways to do it.
struct EmptyStateView: View {
  let icon: String
  let title: String
  let message: String
  var actionTitle: String? = nil
  var action: (() -> Void)? = nil
  var secondaryTitle: String? = nil
  var secondaryAction: (() -> Void)? = nil

  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 26, weight: .medium))
        .foregroundStyle(Color.accentColor)
        .frame(width: 64, height: 64)
        .background(Circle().fill(Color.accentColor.opacity(0.12)))
        .accessibilityHidden(true)
      Text(title)
        .font(.title3.weight(.semibold))
        .multilineTextAlignment(.center)
      Text(message)
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)
      if actionTitle != nil || secondaryTitle != nil {
        HStack(spacing: 10) {
          if let actionTitle, let action {
            Button(actionTitle, action: action).buttonStyle(.borderedProminent)
          }
          if let secondaryTitle, let secondaryAction {
            Button(secondaryTitle, action: secondaryAction)
          }
        }
        .controlSize(.large)
        .padding(.top, 6)
      }
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

extension PresetCategory {
  /// What it is about, at a glance, wherever it is drawn.
  var tint: Color {
    switch self {
    case .image: return .teal
    case .video: return .indigo
    case .audio: return .pink
    case .document: return .blue
    case .data: return .green
    case .model: return .orange
    case .subtitle: return .purple
    case .font: return .brown
    case .custom: return .gray
    }
  }
}

/// How things move, the same wherever they do: what answers a hand is quick, and
/// what goes somewhere slows down into it and stops there.
enum Motion {
  static let quick = Animation.easeOut(duration: 0.14)
  static let move = Animation.spring(response: 0.34, dampingFraction: 0.92)
  static let arrive = Animation.spring(response: 0.36, dampingFraction: 0.7)

  /// Whether the Mac asks for less movement, for code that has no environment.
  static var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  /// `animation`, unless the Mac asks for less movement.
  static func unlessStill(_ animation: Animation, _ still: Bool = isStill) -> Animation? { still ? nil : animation }
}

/// A few words on a card: a format, a size, what it is about.
struct Tag: View {
  let text: String
  var tint: Color = .secondary

  var body: some View {
    Text(text)
      .font(.caption2.weight(.medium))
      .lineLimit(1)
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
      .foregroundStyle(tint == .secondary ? Color.primary.opacity(0.75) : tint)
  }
}

/// As many as fit on one line, and how many more there are: cut off at the edge
/// of the card they said less than nothing.
struct TagRow: View {
  let texts: [String]
  var warning: String? = nil
  /// No more than this many, however many would fit: the rest is "+N".
  var most: Int? = nil

  /// How many to try, the most first: the first that fits is shown.
  static func counts(of count: Int, most: Int?) -> [Int] { Array((0...min(count, most ?? count)).reversed()) }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      ForEach(Self.counts(of: texts.count, most: most), id: \.self) { shown in
        HStack(spacing: 5) {
          if let warning { Tag(text: warning, tint: .orange) }
          ForEach(Array(texts.prefix(shown).enumerated()), id: \.offset) { Tag(text: $0.element) }
          if shown < texts.count { Tag(text: "+\(texts.count - shown)") }
        }
        .fixedSize()
      }
    }
    .frame(height: 20, alignment: .leading)
    .help(texts.joined(separator: " · "))
    .accessibilityElement()
    .accessibilityLabel(Text(([warning].compactMap { $0 } + texts).joined(separator: ", ")))
  }
}

/// A border to drop things in. The dashes are as many as go round it exactly, and
/// one is in the middle of every corner: left to themselves they broke off there.
struct DropBorder: View {
  var radius: CGFloat = Metrics.blockRadius
  var isLit = false

  private static let dash: CGFloat = 7

  var body: some View {
    GeometryReader { space in
      let line: CGFloat = isLit ? 2.5 : 1.5
      let box = CGRect(origin: .zero, size: space.size).insetBy(dx: line / 2, dy: line / 2)
      let r = min(radius, box.width / 2, box.height / 2)
      let color = isLit ? Color.accentColor : Color.secondary.opacity(0.35)
      if r > min(box.width, box.height) * 0.3 {
        // Nearly all corner: the dashes go round it, and come out even.
        let shape = RoundedRectangle(cornerRadius: r, style: .circular), round = 2 * (box.width + box.height - r * 4) + 2 * .pi * r
        let each = round / max(2, (round / (Self.dash * 2)).rounded())
        shape.path(in: box).stroke(color, style: StrokeStyle(lineWidth: line, dash: [each / 2, each / 2]))
      } else {
      ZStack {
        ForEach(0..<4, id: \.self) { Self.side($0, of: box, r).stroke(color, style: Self.style(line, along: $0 % 2 == 0 ? box.width - r * 2 : box.height - r * 2)) }
        Self.corners(of: box, r).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
      }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Between two corners, beginning and ending with a gap.
  private static func style(_ line: CGFloat, along length: CGFloat) -> StrokeStyle {
    let count = max(1, ((length / dash - 1) / 2).rounded(.down)), each = length / (count * 2 + 1)
    return StrokeStyle(lineWidth: line, lineCap: .round, dash: [max(0.1, each - line), each + line], dashPhase: each - line / 2)
  }

  private static func side(_ index: Int, of box: CGRect, _ r: CGFloat) -> Path {
    Path { path in
      switch index {
      case 0: path.move(to: CGPoint(x: box.minX + r, y: box.minY)); path.addLine(to: CGPoint(x: box.maxX - r, y: box.minY))
      case 1: path.move(to: CGPoint(x: box.maxX, y: box.minY + r)); path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - r))
      case 2: path.move(to: CGPoint(x: box.maxX - r, y: box.maxY)); path.addLine(to: CGPoint(x: box.minX + r, y: box.maxY))
      default: path.move(to: CGPoint(x: box.minX, y: box.maxY - r)); path.addLine(to: CGPoint(x: box.minX, y: box.minY + r))
      }
    }
  }

  /// Whole, each of them.
  private static func corners(of box: CGRect, _ r: CGFloat) -> Path {
    Path { path in
      for (x, y, from) in [(box.maxX - r, box.minY + r, -90.0), (box.maxX - r, box.maxY - r, 0), (box.minX + r, box.maxY - r, 90), (box.minX + r, box.minY + r, 180)] {
        let center = CGPoint(x: x, y: y)
        path.move(to: CGPoint(x: x + r * cos(from * .pi / 180), y: y + r * sin(from * .pi / 180)))
        path.addArc(center: center, radius: r, startAngle: .degrees(from), endAngle: .degrees(from + 90), clockwise: false)
      }
    }
  }
}

/// Sizes measured from Shortcuts on macOS 26, used wherever Forge draws a
/// block, a row or a card. Colours stay Forge's.
enum Metrics {
  static let blockHeight: CGFloat = 43
  static let blockColumn: CGFloat = 600
  static let iconSize: CGFloat = 22
  static let bodyText: CGFloat = 13
  /// Two corners for everything in a window: 12 round what stands alone
  /// (a tile, a card), 8 what sits in a list or a chain (a box, a row, a
  /// block). Shortcuts' 20 and 16 read as two more.
  static let blockRadius: CGFloat = 8
  static let cardRadius: CGFloat = 12
  /// The smallest a thing that can be clicked is, whatever it draws.
  static let hitTarget: CGFloat = 24
  /// Around the content of a sheet, a pane, a list.
  static let inset: CGFloat = 20
  static let gap: CGFloat = 12
  static let cardPadding: CGFloat = 14
  /// Every card in a grid is this tall: Presets, Store and Tools alike.
  static let cardHeight: CGFloat = 140
  static let gridMinimum: CGFloat = 260
  static let gridSpacing: CGFloat = 16
  static let rowHeight: CGFloat = 44
  static let thumbnail: CGFloat = 28
  static let chipHeight: CGFloat = 30
}

extension Font {
  /// A name before and after, `photo.pdf → photo.jpg`: one style wherever
  /// one is shown.
  static let beforeAfter = Font.callout.monospaced()
}

/// The greys a surface is drawn in, over the window's own ground, so the
/// editor, Settings, Folders and History are one palette.
enum Surface {
  /// A tile, a card, a box, a row under the pointer: a step above the ground.
  static let fill = Color.primary.opacity(0.05)
  /// Its edge.
  static let edge = Color.primary.opacity(0.08)
}

/// Every corner Forge draws, from the smallest to the largest.
enum Radius {
  /// A word inside a sentence: a value, a trigger word.
  static let token: CGFloat = 5
  /// Buttons, chips, fields, rows.
  static let control: CGFloat = 8
  static let card: CGFloat = Metrics.cardRadius
  /// Panels that float: corner cards, the Shift menu, the help list.
  static let panel: CGFloat = 18
  static let block: CGFloat = Metrics.blockRadius

  /// The corner of something inset by `inset` inside a shape with `outer`
  /// corners, so the two curves run side by side.
  static func inside(_ outer: CGFloat, inset: CGFloat) -> CGFloat { max(2, outer - inset) }
}

/// Sizes the way the app speaks: in English, whatever the Mac's region, so a
/// list never says "31 byte" or "1,6 MB" beside English words.
extension Int64 {
  var sizeText: String { formatted(.byteCount(style: .file).locale(Locale(identifier: "en_US"))) }
}

extension Color {
  /// The system's red is too pale to be read on a light panel; see `lighter`.
  static let failure = Color(nsColor: NSColor(name: nil) {
    $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemRed : NSColor(red: 0.74, green: 0.12, blue: 0.12, alpha: 1)
  })
}

extension View {
  /// Forge's cards in Shortcuts' shape: flat, generously rounded. One that can
  /// be pressed comes forward under the pointer.
  func forgeCard(radius: CGFloat = Metrics.cardRadius, lifts: Bool = false) -> some View {
    modifier(ForgeCard(radius: radius, lifts: lifts))
  }
}

extension NSColor {
  /// Above the window in the dark as well, where the system's own is below it.
  static let card = NSColor(name: "card") { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.075) : .white
  }
}

private struct ForgeCard: ViewModifier {
  let radius: CGFloat
  let lifts: Bool
  @State private var isUnder = false
  @Environment(\.accessibilityReduceMotion) private var isStill

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    content
      .background(
        shape.fill(Color(nsColor: .card))
          .shadow(color: .black.opacity(isUnder ? 0.14 : 0.05), radius: isUnder ? 10 : 2, y: isUnder ? 4 : 1)
      )
      .overlay(shape.strokeBorder(Color.primary.opacity(isUnder ? 0.12 : 0.06)))
      .contentShape(shape)
      .onHover { isUnder = lifts && $0 }
      .animation(isStill ? nil : Motion.quick, value: isUnder)
  }
}

/// A small button drawn as a symbol: always a 24 pt target, always a tooltip
/// and a name for VoiceOver.
struct IconButton: View {
  let symbol: String
  let help: String
  /// What VoiceOver says, where it needs more than the tooltip.
  var name: String? = nil
  var role: ButtonRole? = nil
  let action: () -> Void

  init(_ symbol: String, help: String, name: String? = nil, role: ButtonRole? = nil, action: @escaping () -> Void) {
    self.symbol = symbol
    self.help = help
    self.name = name
    self.role = role
    self.action = action
  }

  var body: some View {
    Button(role: role, action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(width: Metrics.hitTarget, height: Metrics.hitTarget)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .help(help)
    .accessibilityLabel(name ?? help)
  }
}

/// The ⋯ on a card or a row: 24 pt, and named after what it is for.
struct MoreMenu<Items: View>: View {
  let name: String
  let items: Items

  init(for name: String, @ViewBuilder items: () -> Items) {
    self.name = name
    self.items = items()
  }

  var body: some View {
    // The frame is the label's, so the 24 points are what takes the click: a
    // borderless menu button is as big as its picture, whatever frame is
    // put around it.
    Menu { items } label: {
      Image(systemName: "ellipsis.circle").font(.system(size: 15)).foregroundStyle(.secondary)
        .frame(width: Metrics.hitTarget, height: Metrics.hitTarget)
        .contentShape(Rectangle())
    }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
      .help("More for \(name)")
      .accessibilityLabel("More for \(name)")
  }
}

/// One chip for formats, presets and filters. Chosen is filled blue with a
/// check; nothing else is filled blue.
struct ChipStyle: ButtonStyle {
  var isChosen: Bool

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    ChipBody(configuration: configuration, isChosen: isChosen)
  }

  private struct ChipBody: View {
    let configuration: ButtonStyleConfiguration
    let isChosen: Bool
    @State private var isUnder = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      HStack(spacing: 5) {
        if isChosen { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
        configuration.label
      }
      .font(.callout.weight(isChosen ? .semibold : .regular))
      .lineLimit(1)
      .foregroundStyle(isChosen ? Color.white : Color.primary)
      .padding(.horizontal, 12)
      .frame(height: Metrics.chipHeight)
      .background(
        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
          .fill(isChosen ? Color.accentColor : Color.primary.opacity(isUnder ? 0.10 : 0.06)))
      .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.45)
      .contentShape(Rectangle())
      .onHover { isUnder = $0 }
      .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
  }
}

/// Status in words with a coloured dot: readable on any background, where
/// coloured text on a tint was not.
struct StatusTag: View {
  let text: String
  var color: Color = .secondary
  /// How many lines it may take before it is cut, the rest in its help.
  var lines = 1

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
      Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(lines)
        .fixedSize(horizontal: false, vertical: lines > 1)
    }
  }
}

/// One card for Presets, Store and Tools: same height, padding, corners and
/// shadow. What is turned off dims its words, never its controls.
struct ItemCard<Header: View, Footer: View>: View {
  let icon: String
  let tint: Color
  let title: String
  let detail: String
  var isDimmed = false
  let header: Header
  let footer: Footer

  init(icon: String, tint: Color, title: String, detail: String, isDimmed: Bool = false,
       @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
    self.icon = icon
    self.tint = tint
    self.title = title
    self.detail = detail
    self.isDimmed = isDimmed
    self.header = header()
    self.footer = footer()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 10) {
          Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .accessibilityHidden(true)
          // A long name and a long word do not fit side by side: the word
          // goes under the name rather than cutting it.
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
              Text(title).font(.headline).lineLimit(1).fixedSize()
              Spacer(minLength: 4)
              header
            }
            VStack(alignment: .leading, spacing: 2) {
              Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
              header
            }
          }
          .help(title)
        }
        Text(detail)
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
          .help(detail)
      }
      .opacity(isDimmed ? 0.5 : 1)
      Spacer(minLength: 0)
      footer
    }
    .padding(Metrics.cardPadding)
    .frame(maxWidth: .infinity, minHeight: Metrics.cardHeight, maxHeight: Metrics.cardHeight, alignment: .topLeading)
    .forgeCard(lifts: true)
  }
}

extension ItemCard where Header == EmptyView {
  init(icon: String, tint: Color, title: String, detail: String, isDimmed: Bool = false,
       @ViewBuilder footer: () -> Footer) {
    self.init(icon: icon, tint: tint, title: title, detail: detail, isDimmed: isDimmed, header: { EmptyView() }, footer: footer)
  }
}

/// A trigger word, drawn the same everywhere, with the sign chosen in Settings.
struct WordToken: View {
  let word: String

  var body: some View {
    let written = "\(WordMark.current)\(word)"
    Text(written)
      .font(.system(.callout, design: .monospaced).weight(.medium))
      .lineLimit(1)
      .foregroundStyle(Color.accentColor)
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.token, style: .continuous))
      .fixedSize()
      .help("Add \(written) to a file's name and Forge does this")
      .accessibilityLabel("Word \(written)")
  }
}

/// One row for Folders and History: same type, same spacing.
struct ListRow<Leading: View, Trailing: View>: View {
  let title: String
  let detail: String
  var detailColor: Color = .secondary
  /// A reason why something failed gets a second line; the rest keep to one.
  var detailLines = 1
  let leading: Leading
  let trailing: Trailing

  init(title: String, detail: String, detailColor: Color = .secondary, detailLines: Int = 1,
       @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.detail = detail
    self.detailColor = detailColor
    self.detailLines = detailLines
    self.leading = leading()
    self.trailing = trailing()
  }

  var body: some View {
    HStack(spacing: 10) {
      leading
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: Metrics.bodyText, weight: .medium)).lineLimit(1).truncationMode(.middle).help(title)
        Text(detail).font(.callout).foregroundStyle(detailColor).lineLimit(detailLines).truncationMode(.tail).help(detail)
      }
      Spacer(minLength: 8)
      trailing
    }
    .padding(.vertical, 6)
    .frame(minHeight: Metrics.rowHeight)
  }
}

/// What a question is called, wherever it is asked: the Convert sheet's cards
/// and the menu beside the pointer put the same picture before the same words.
struct QuestionTitle: View {
  let title: String
  let symbol: String
  let tint: Color

  var body: some View {
    HStack(spacing: 8) {
      BlockIcon(symbol: symbol, tint: tint, size: Metrics.iconSize)
      Text(title).font(.headline)
    }
  }
}

extension AskRequest.Question {
  /// The picture in front of the question, the same in the sheet and the menu.
  var symbol: String {
    switch self {
    case .format: return "arrow.triangle.2.circlepath"
    case .tool, .cut: return "wand.and.stars"
    case .join: return ActionKind.merge.symbol
    case .forYou: return AppSection.presets.icon
    case .language: return "text.bubble"
    case .privacy: return ActionKind.privacy.symbol
    case .size, .width, .quality, .parameter:
      switch kind {
      case .maxFileSize: return ActionKind.limitSize.symbol
      case .width: return ActionKind.resize.symbol
      case .quality: return ActionKind.quality.symbol
      default: return LibraryEntry.Group.ask.symbol
      }
    }
  }

  var tint: Color {
    switch self {
    case .format: return LibraryEntry.Group.output.color
    case .tool, .cut: return LibraryEntry.Group.transform.color
    case .forYou, .join: return .gray
    case .language: return PresetCategory.data.tint
    case .privacy: return LibraryEntry.Group.privacy.color
    case .size, .width, .quality, .parameter: return LibraryEntry.Group.ask.color
    }
  }

  /// Drawn as a title above its choices; the privacy one is a checkbox that says
  /// it. The user's own presets are a way in, not a question: a quiet title.
  @ViewBuilder var heading: some View {
    if self == .forYou {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    } else {
      QuestionTitle(title: title, symbol: symbol, tint: tint)
    }
  }
}
