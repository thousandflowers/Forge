import AppKit
import SwiftUI

/// The corner the cards come up in. It takes neither the keyboard nor the
/// front: it is there to be seen, and to be used by whoever wants to.
@MainActor
final class ResultPanel {
  private let panel: NSPanel
  private let host: NSHostingController<ResultCards>
  private let center: ResultCenter
  private static let gap: CGFloat = 18
  /// As long as it takes the cards to come down to where they are going.
  private static let settling = 0.8

  init(center: ResultCenter) {
    self.center = center
    let room = Room()
    host = NSHostingController(rootView: ResultCards(center: center, room: room))
    self.room = room
    host.sizingOptions = []
    panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.title = "Forge results"
    panel.level = .floating
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.canHide = false // or showing it unhides a hidden Forge (#63)
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.contentViewController = host
    room.changed = { [weak self] in self?.follow() }
  }

  /// How high the cards stand, as they say themselves.
  @MainActor
  final class Room {
    var changed: () -> Void = {}
    var height: CGFloat = 0 {
      didSet { if height != oldValue { changed() } }
    }
  }

  /// Said to VoiceOver: the panel never has the keyboard, so nothing in it
  /// would be read otherwise.
  static func announce(_ text: String) {
    guard let app = NSApp else { return }
    NSAccessibility.post(
      element: app, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
    )
  }

  func appear() {
    guard !panel.isVisible else { return }
    // On one screen for as long as there are cards in it.
    let mouse = NSEvent.mouseLocation
    screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame
    place(atLeast: 0)
    panel.orderFrontRegardless()
  }

  /// There are more cards, or fewer: room is made before they move, and taken
  /// away when they have moved.
  func follow() {
    place(atLeast: panel.frame.height)
    // Once, for however many came and went meanwhile.
    settle?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      if center.cards.isEmpty { panel.orderOut(nil) } else { place(atLeast: 0) }
    }
    settle = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settling, execute: work)
  }

  private let room: Room
  private var screen: NSRect?
  private var settle: DispatchWorkItem?

  private func place(atLeast height: CGFloat) {
    guard let screen else { return }
    let width = ResultCards.width + Floating.room * 2
    panel.setFrame(
      NSRect(x: screen.maxX - width - Self.gap + Floating.room, y: screen.minY + Self.gap - Floating.room, width: width, height: max(room.height, height, 1)),
      display: true
    )
  }
}

private struct ResultCards: View {
  static let width: CGFloat = 392
  @ObservedObject var center: ResultCenter
  let room: ResultPanel.Room
  @Environment(\.accessibilityReduceMotion) private var isStill

  /// Until the others are out of the way, or the one that goes has gone: two
  /// in one place is neither.
  private static let makingWay = 0.2, going = 0.14

  private var coming: AnyTransition {
    guard !isStill else { return .opacity }
    let slide = AnyTransition.modifier(active: Slide(x: 24, opacity: 0), identity: Slide(x: 0, opacity: 1))
    return .asymmetric(
      insertion: slide.animation(Motion.move.delay(center.cards.count > 1 ? Self.makingWay : 0)),
      removal: slide.animation(.easeOut(duration: Self.going))
    )
  }

  var body: some View {
    // The one that comes is at the bottom, and those before it move up.
    VStack(alignment: .trailing, spacing: 10) {
      if center.more > 0 { MoreCard(count: center.more, open: center.showMore).transition(.opacity) }
      ForEach(center.cards) { card in
        ResultCardView(
          card: card, isUndone: center.undone.contains(card.id), isTooLate: center.tooLate.contains(card.id),
          couldNotUndo: center.couldNotUndo[card.id], isNext: center.isKeyHeld && center.nextCard == card.id,
          undo: { center.undo(card.id) }, choose: { center.choose($0, on: card.id) },
          open: { center.open(card.entry) }, close: { center.close(card.id) }
        ) { inside in
          if inside { center.held.insert(card.id) } else { center.held.remove(card.id) }
        }
        .transition(coming)
      }
    }
    .animation(Motion.unlessStill(Motion.move.delay(center.isLeaving ? Self.going : 0), isStill), value: center.cards.map(\.id))
    .animation(Motion.unlessStill(Motion.quick, isStill), value: center.more)
    .padding(Floating.room)
    .background(GeometryReader { proxy in
      Color.clear.onAppear { room.height = proxy.size.height }.onChange(of: proxy.size.height) { room.height = $0 }
    })
    .frame(maxHeight: .infinity, alignment: .bottom)
  }
}

/// Those a newer card pushed out, said rather than dropped: they are in History.
private struct MoreCard: View {
  let count: Int
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      Text("+\(count) more")
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    // Conversions are in History; a copied picture made smaller never was.
    .help("Open History")
    .accessibilityLabel(Text(count == 1 ? "1 more result. Opens History" : "\(count) more results. Opens History"))
  }
}

/// All of it moves as one: what is drawn in it halfway is where the rest is.
private struct Slide: ViewModifier {
  let x: CGFloat
  let opacity: Double

  func body(content: Content) -> some View { content.modifier(Shift(x: x)).opacity(opacity) }

  private struct Shift: GeometryEffect {
    var x: CGFloat
    var animatableData: CGFloat {
      get { x }
      set { x = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: x, y: 0)) }
  }
}

private struct ResultCardView: View {
  let card: ResultCard
  /// Put back: it says so, and then it goes.
  let isUndone: Bool
  let isTooLate: Bool
  /// Why putting it back went wrong, when it did.
  let couldNotUndo: String?
  /// The one ⌘Z from the Finder would put back, while the key is Forge's.
  let isNext: Bool
  let undo: () -> Void
  let choose: (String) -> Void
  let open: () -> Void
  let close: () -> Void
  let hover: (Bool) -> Void
  @State private var inside = false
  @Environment(\.accessibilityReduceMotion) private var isStill

  private static let padding: CGFloat = 12
  /// The same width whatever the card says, so that its name never moves.
  private static let trailing = Metrics.hitTarget * 2 + 4
  private static let faded = 0.45
  /// The ✕ at rest: there, and quiet.
  private static let resting = 0.45

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      top
      if !card.words.isEmpty { rows } else if !card.lines.isEmpty || !card.choices.isEmpty { asked }
    }
    .padding(Self.padding)
    .frame(width: ResultCards.width, alignment: .leading)
    .floatingGlass(radius: Radius.panel)
    // Anywhere on it that is not a button: where it is kept.
    .contentShape(Rectangle())
    .onTapGesture(perform: open)
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: Text("Show in History"), open)
    .animation(Motion.unlessStill(.easeOut(duration: 0.2), isStill), value: isUndone)
    .onHover { inside = $0; hover($0) }
  }

  /// What its name came to: a row for each word, the ones that were done
  /// ticked, the others with why they were passed over beside them.
  private var rows: some View {
    VStack(alignment: .leading, spacing: 5) {
      Divider().opacity(0.5)
      ForEach(Array(card.words.enumerated()), id: \.offset) { _, note in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Image(systemName: note.isDone ? "checkmark" : "minus")
            .font(.caption2.weight(.bold))
            .foregroundStyle(note.isDone ? Color.lighter : Color.secondary)
            .frame(width: 12)
          Text(WordMark.word(note.word)).font(.callout.weight(.medium)).foregroundStyle(note.isDone ? .primary : .secondary)
          if let reason = note.reason { Text(reason).font(.caption).foregroundStyle(.secondary) }
          Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(note.line))
      }
    }
    .opacity(isUndone ? Self.faded : 1)
  }

  /// What is asked about it, and what can be answered.
  private var asked: some View {
    VStack(alignment: .leading, spacing: 8) {
      Divider().opacity(0.5)
      ForEach(card.lines, id: \.self) { line in
        Text(line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if !card.choices.isEmpty {
        HStack(spacing: 6) {
          ForEach(card.choices) { choice in
            Button(choice.title) { choose(choice.title) }.controlSize(.small)
          }
        }
      }
    }
  }

  private var top: some View {
    HStack(alignment: .top, spacing: 12) {
      PreviewImage(url: card.file, maxPixels: 160)
        .frame(width: 60, height: 46)
        // Its corner follows the card's, the padding in.
        .clipShape(RoundedRectangle(cornerRadius: Radius.inside(Radius.panel, inset: Self.padding), style: .continuous))
        .saturation(isUndone ? 0 : 1)
        .opacity(isUndone ? Self.faded : 1)
        // A failure made nothing to drag.
        .onDrag { card.failure == nil ? NSItemProvider(object: card.file as NSURL) : NSItemProvider() }
        .help(card.failure == nil ? "Drag it anywhere" : "")
      VStack(alignment: .leading, spacing: 2) {
        Group {
          // On two lines it breaks where the words join, and not inside one.
          Text(card.title.replacingOccurrences(of: String(WordMark.current), with: "\(WordMark.current)\u{200B}"))
            .font(.callout.weight(.semibold)).lineLimit(2).truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
            .help(card.title)
            .accessibilityLabel(Text(card.title))
            .strikethrough(isUndone)
          detail
        }
        .opacity(isUndone ? Self.faded : 1)
        state
      }
      Spacer(minLength: 4)
      trailing
    }
  }

  /// What it weighs now, or what is said in its place.
  @ViewBuilder private var detail: some View {
    if let note = card.note {
      Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    } else if card.hasUndo {
      HStack(spacing: 6) {
        Text(card.isSomethingElse ? card.after.sizeText : "\(card.before.sizeText) → \(card.after.sizeText)").foregroundStyle(.secondary)
        if !card.isSomethingElse, let percent = ResultCard.percent(from: card.before, to: card.after) {
          Text(percent).fontWeight(.semibold).foregroundStyle(Color.lighter)
        }
      }
      .font(.callout).monospacedDigit()
      .lineLimit(1).minimumScaleFactor(0.75)
    }
  }

  /// Where it stands: what went wrong, or whether it can still be undone.
  @ViewBuilder private var state: some View {
    if let failure = card.failure {
      Text(failure).font(.caption).foregroundStyle(Color.failure).fixedSize(horizontal: false, vertical: true)
      Button("Show in History", action: open).controlSize(.small).padding(.top, 4)
    } else if card.hasUndo {
      if isUndone {
        Label("Undone", systemImage: "arrow.uturn.backward")
          .font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.top, 4)
          .transition(.opacity)
      } else if isTooLate {
        Text("Too late to undo").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
      } else {
        if let couldNotUndo {
          Text("Couldn't undo: \(couldNotUndo)").font(.caption).foregroundStyle(Color.failure)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
        HStack(spacing: 6) {
          Button("Undo", action: undo).controlSize(.small)
          if isNext {
            Text("⌘Z").font(.caption.monospaced()).foregroundStyle(.secondary)
              .help("⌘Z in the Finder undoes it too")
              .accessibilityLabel(Text("Command Z in the Finder undoes it too"))
          }
        }
        .padding(.top, 4)
      }
    }
  }

  /// What to do with what was made, and the ✕: always there, and always as
  /// wide.
  private var trailing: some View {
    HStack(spacing: 4) {
      if card.hasUndo, card.failure == nil, !isUndone { ResultActions(urls: [card.file]) }
      IconButton("xmark", help: "Close", action: close)
        .opacity(inside ? 1 : Self.resting)
    }
    .frame(width: Self.trailing, alignment: .trailing)
  }
}
