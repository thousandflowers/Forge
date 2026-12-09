import AppKit
import SwiftUI

/// The corner the cards come up in. It takes neither the keyboard nor the
/// front: it is there to be seen, and to be used by whoever wants to.
@MainActor
final class ResultPanel {
  private let panel: NSPanel
  private let host: NSHostingController<ResultCards>
  private let center: ResultCenter
  private let arrival = ComingIn()
  private static let gap: CGFloat = 18
  /// As long as it takes the cards to come down to where they are going.
  private static let settling = 0.8

  init(center: ResultCenter) {
    self.center = center
    let room = Room()
    host = NSHostingController(rootView: ResultCards(center: center, room: room, arrival: arrival))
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
    arrival.close()
    panel.orderFrontRegardless()
    arrival.open()
  }

  /// There are more cards, or fewer: room is made before they move, and taken
  /// away when they have moved.
  func follow() {
    place(atLeast: panel.frame.height)
    // Once, for however many came and went meanwhile.
    settle?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      if center.shown(in: .corner).isEmpty { panel.orderOut(nil) } else { place(atLeast: 0) }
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
  @ObservedObject var arrival: ComingIn
  @Environment(\.accessibilityReduceMotion) private var isStill

  /// Until the others are out of the way, or the one that goes has gone: two
  /// in one place is neither.
  private static let makingWay = 0.2, going = 0.14

  private var coming: AnyTransition {
    guard !isStill else { return .opacity }
    let slide = AnyTransition.modifier(active: Slide(x: 24, opacity: 0), identity: Slide(x: 0, opacity: 1))
    return .asymmetric(
      insertion: slide.animation(Motion.move.delay(center.shown(in: .corner).count > 1 ? Self.makingWay : 0)),
      removal: slide.animation(.easeOut(duration: Self.going))
    )
  }

  var body: some View {
    // The one that comes is at the bottom, and those before it move up.
    VStack(alignment: .trailing, spacing: 10) {
      if center.more > 0 { MoreCard(count: center.more, open: center.showMore).transition(.opacity) }
      ForEach(arrival.isOpen ? center.shown(in: .corner) : []) { card in
        ResultLine(center: center, card: card).transition(coming)
      }
    }
    .animation(Motion.unlessStill(Motion.move.delay(center.isLeaving ? Self.going : 0), isStill), value: center.shown(in: .corner).map(\.id))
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
        .background(Color.black.opacity(0.84), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    // As dark as the lines it is counted with.
    .environment(\.colorScheme, .dark)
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
