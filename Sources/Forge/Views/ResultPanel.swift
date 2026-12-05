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
    panel.title = "Forge did this"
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
    VStack(spacing: 10) {
      ForEach(center.cards) { card in
        ResultCardView(
          card: card, isUndone: center.undone.contains(card.id), isTooLate: center.tooLate.contains(card.id),
          isNext: center.nextCard == card.id, undo: { center.undo(card.id) }, choose: { center.choose($0, on: card.id) },
          open: center.open, close: { center.close(card.id) }
        ) { inside in
          if inside { center.held.insert(card.id) } else { center.held.remove(card.id) }
        }
        .transition(coming)
      }
    }
    .animation(isStill ? nil : Motion.move.delay(center.isLeaving ? Self.going : 0), value: center.cards.map(\.id))
    .padding(Floating.room)
    .background(GeometryReader { proxy in
      Color.clear.onAppear { room.height = proxy.size.height }.onChange(of: proxy.size.height) { room.height = $0 }
    })
    .frame(maxHeight: .infinity, alignment: .bottom)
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
  /// The one ⌘Z would put back.
  let isNext: Bool
  let undo: () -> Void
  let choose: (String) -> Void
  let open: () -> Void
  let close: () -> Void
  let hover: (Bool) -> Void
  @State private var inside = false
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      top
      if !card.words.isEmpty { rows } else if !card.lines.isEmpty || !card.choices.isEmpty { asked }
    }
    .padding(12)
    .frame(width: ResultCards.width, alignment: .leading)
    .floatingGlass(radius: 18)
    // Anywhere on it that is not a button: where it is kept.
    .contentShape(Rectangle())
    .onTapGesture(perform: open)
    .accessibilityAction(named: Text("Show in History"), open)
    .animation(isStill ? nil : .easeOut(duration: 0.2), value: isUndone)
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
        Text(line).font(.callout).fixedSize(horizontal: false, vertical: true)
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
    HStack(spacing: 12) {
      PreviewImage(url: card.file, maxPixels: 160)
        .frame(width: 60, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .saturation(isUndone ? 0 : 1)
        .opacity(isUndone ? Self.faded : 1)
        .onDrag { NSItemProvider(object: card.file as NSURL) }
        .help("Drag it anywhere")
      VStack(alignment: .leading, spacing: 2) {
        // On two lines it breaks where the words join, and not inside one.
        Text(card.title.replacingOccurrences(of: String(WordMark.current), with: "\(WordMark.current)\u{200B}"))
          .font(.callout.weight(.semibold)).lineLimit(2).truncationMode(.middle)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityLabel(Text(card.title))
          .strikethrough(isUndone)
        if let note = card.note {
          Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if card.hasUndo {
          HStack(spacing: 6) {
            Text(card.isSomethingElse ? size(card.after) : "\(size(card.before)) → \(size(card.after))").foregroundStyle(.secondary)
            if !card.isSomethingElse, let percent = ResultCard.percent(from: card.before, to: card.after) {
              Text(percent).fontWeight(.semibold).foregroundStyle(Color.lighter)
            }
          }
          .font(.callout).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.75)
        }
      }
      .opacity(isUndone ? Self.faded : 1)
      Spacer(minLength: 4)
      if !card.hasUndo {
        closeButton
      } else if isUndone {
        Label("Undone", systemImage: "arrow.uturn.backward").font(.callout.weight(.medium)).foregroundStyle(.secondary)
          .transition(.opacity)
      } else {
        ResultActions(urls: [card.file])
        if isTooLate {
          Text("Too late to undo").font(.caption).foregroundStyle(.secondary)
        } else {
          Button(action: undo) {
            HStack(spacing: 4) {
              Text("Undo")
              if isNext { Text("⌘Z").foregroundStyle(.secondary) }
            }
          }
          .controlSize(.small)
          .help(isNext ? "⌘Z puts it back, here and in the Finder" : "")
        }
        closeButton
      }
    }
  }

  private var closeButton: some View {
    Button(action: close) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
      .buttonStyle(.plain).foregroundStyle(.secondary)
      .opacity(inside ? 1 : 0.4)
      .accessibilityLabel(Text("Close"))
  }

  private static let faded = 0.45

  private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}
