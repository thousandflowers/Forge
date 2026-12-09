import AppKit
import ApplicationServices
import Combine
import SwiftUI

/// A panel that floats, never takes the keyboard or the front, and is gone
/// when there is nothing for it to say.
@MainActor
private func floatingPanel(title: String) -> NSPanel {
  let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
  panel.title = title
  panel.hang()
  panel.level = .floating
  return panel
}

/// What a panel that was off the screen holds: nothing, until it is on it.
/// A card already there when the panel comes up is found there, not seen to
/// come; let in a moment later, it comes as it should.
@MainActor
final class ComingIn: ObservableObject {
  @Published private(set) var isOpen = false

  func close() { isOpen = false }

  /// On the next turn, once the panel is drawn on the screen.
  func open() { DispatchQueue.main.async { [weak self] in self?.isOpen = true } }
}

// MARK: - Next to the file

/// What came of a conversion, in a small label beside the file in the Finder,
/// or beside the pointer where it is asked to go there when the file is not found.
@MainActor
final class ResultNearFile {
  private let center: ResultCenter
  private let panel = floatingPanel(title: "Forge result")
  private let arrival = ComingIn()
  private var watching: AnyCancellable?
  private static let size = NSSize(width: 460, height: 80)

  init(center: ResultCenter) {
    self.center = center
    panel.contentView = NSHostingView(rootView: ResultCapsuleHost(center: center, arrival: arrival))
    watching = center.$cards.sink { [weak self] _ in
      DispatchQueue.main.async { if self?.center.shown(in: .nearFile).isEmpty == true { self?.panel.orderOut(nil) } }
    }
  }

  func appear(at spot: AppSettings.NearFileSpot) {
    let mouse = NSEvent.mouseLocation
    let anchor: NSPoint
    if case .file(let icon) = spot { anchor = NSPoint(x: icon.midX, y: icon.minY - 6) } else { anchor = NSPoint(x: mouse.x, y: mouse.y - 28) }
    let frame = NSRect(x: anchor.x - Self.size.width / 2, y: anchor.y - Self.size.height, width: Self.size.width, height: Self.size.height)
    let screen = (NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main)?.visibleFrame ?? frame
    panel.setFrame(Self.inside(frame, screen), display: true)
    guard !panel.isVisible else { return }
    arrival.close()
    panel.orderFrontRegardless()
    arrival.open()
  }

  /// Kept on the screen it is meant for.
  static func inside(_ frame: NSRect, _ screen: NSRect) -> NSRect {
    var frame = frame
    frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - frame.width)
    frame.origin.y = min(max(frame.minY, screen.minY), screen.maxY - frame.height)
    return frame
  }
}

private struct ResultCapsuleHost: View {
  @ObservedObject var center: ResultCenter
  @ObservedObject var arrival: ComingIn

  var body: some View {
    VStack {
      if arrival.isOpen, let card = center.shown(in: .nearFile).last { ResultCapsule(center: center, card: card).id(card.id).transition(.opacity) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .padding(.top, 8)
    .animation(.easeOut(duration: 0.15), value: arrival.isOpen ? center.shown(in: .nearFile).map(\.id) : [])
  }
}

/// `✓ _800px ✗ _gray ↶`
struct ResultCapsule: View {
  @ObservedObject var center: ResultCenter
  let card: ResultCard

  var body: some View {
    HStack(spacing: 10) {
      ResultTags(tags: shown, saysWhy: card.failure != nil || card.note != nil)
      if card.hasUndo, card.failure == nil {
        Divider().frame(height: 14)
        UndoSlot(center: center, card: card, isSmall: true)
      }
    }
    .padding(.horizontal, 14)
    .frame(height: 32)
    .frame(maxWidth: 440)
    .fixedSize()
    .modifier(ResultGround(center: center, card: card, shape: Capsule()))
  }

  /// What was asked of it; with nothing asked by name, the file.
  private var shown: [ResultCard.Tag] {
    if card.failure != nil || card.note != nil { return card.notDone }
    return card.tags.isEmpty ? [.init(text: card.title, isDone: true)] : card.tags
  }
}

/// Where the Finder shows a file, asked of it by name. Nil where Forge may not
/// ask, the Finder is not in front, or the file is not in sight.
@MainActor
enum FinderIcon {
  /// No further than this through the Finder's windows: past it, the pointer.
  // ponytail: a walk of the front window on the main thread, a few hundred
  // calls at most; off the main thread if a crowded window is ever felt.
  private static let mostLooked = 800
  private static let patience: Float = 0.15
  /// The whole walk, however slow the Finder answers: each call may take
  /// `patience`, and 800 of them would hold the window for minutes.
  private static let deadline: TimeInterval = 0.3

  static func frame(named name: String) -> NSRect? {
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
          let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, patience)
    guard let window: AXUIElement = value(app, kAXFocusedWindowAttribute) else { return nil }
    var queue = [window], looked = 0
    let giveUp = Date().addingTimeInterval(deadline)
    while !queue.isEmpty, looked < mostLooked, Date() < giveUp {
      let element = queue.removeFirst()
      looked += 1
      let names = [kAXTitleAttribute, kAXValueAttribute, kAXFilenameAttribute].compactMap { value(element, $0) as String? }
      if names.contains(name), let frame = frame(of: element) { return frame }
      queue += (value(element, kAXChildrenAttribute) as [AXUIElement]?) ?? []
    }
    return nil
  }

  private static func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
    return raw as? T
  }

  /// In the screen's own coordinates, which count up from the bottom.
  private static func frame(of element: AXUIElement) -> NSRect? {
    guard let position: AXValue = value(element, kAXPositionAttribute), let size: AXValue = value(element, kAXSizeAttribute) else { return nil }
    var point = CGPoint.zero, extent = CGSize.zero
    guard AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(size, .cgSize, &extent),
          let top = NSScreen.screens.first?.frame.maxY else { return nil }
    return NSRect(x: point.x, y: top - point.y - extent.height, width: extent.width, height: extent.height)
  }
}

// MARK: - From the notch

/// What came of a conversion, coming out of the notch; on a Mac without one,
/// out of the top of the screen in the middle.
@MainActor
final class ResultNotch {
  private let center: ResultCenter
  private let panel = floatingPanel(title: "Forge result")
  private let arrival = ComingIn()
  private var watching: AnyCancellable?
  private static let widest: CGFloat = 520

  init(center: ResultCenter) {
    self.center = center
    // Over the sign that works in the notch: this is what it came to.
    panel.level = .popUpMenu
    watching = center.$cards.sink { [weak self] _ in
      DispatchQueue.main.async { if self?.center.shown(in: .notch).isEmpty == true { self?.panel.orderOut(nil) } }
    }
  }

  func appear() {
    guard !panel.isVisible, let screen = NSScreen.main else { return }
    let top = Self.top(of: screen)
    let size = NSSize(width: Self.widest, height: top.height + NotchSignView.shelf + Hanging.shoulder)
    arrival.close()
    panel.contentView = NSHostingView(rootView: ResultNotchHost(center: center, arrival: arrival, top: top.height, least: NotchSignView.size(around: top.size).width))
    panel.setFrame(NSRect(origin: NotchShape.origin(of: size, under: top), size: size), display: true)
    panel.orderFrontRegardless()
    // What the work in the notch came to: it comes out once that is over.
    center.whenNotchIsFree { [arrival] in arrival.open() }
  }

  /// The notch, or where it would be: the menu bar's height, in the middle.
  static func top(of screen: NSScreen) -> NSRect {
    if let cutout = NotchZone.cutout() { return cutout }
    let height = screen.frame.maxY - screen.visibleFrame.maxY
    let width: CGFloat = 180
    return NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
  }
}

private struct ResultNotchHost: View {
  @ObservedObject var center: ResultCenter
  @ObservedObject var arrival: ComingIn
  @Environment(\.accessibilityReduceMotion) private var isStill
  /// How tall the notch is: what comes out comes out under it.
  let top: CGFloat
  /// No narrower than the sign it takes the place of.
  let least: CGFloat

  var body: some View {
    VStack {
      if arrival.isOpen, let card = center.shown(in: .notch).last {
        ResultFromNotch(center: center, card: card, top: top, least: least)
          .id(card.id)
          .transition(isStill ? .opacity : .scale(scale: 0.6, anchor: .top).combined(with: .opacity))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .animation(.spring(response: 0.36, dampingFraction: 1), value: arrival.isOpen ? center.shown(in: .notch).map(\.id) : [])
    .ignoresSafeArea()
  }
}

/// `✓ _800px ✗ _gray            Undo`, under the notch.
struct ResultFromNotch: View {
  @ObservedObject var center: ResultCenter
  let card: ResultCard
  let top: CGFloat
  let least: CGFloat

  var body: some View {
    HStack(spacing: 16) {
      ResultTags(tags: shown, saysWhy: card.failure != nil || card.note != nil)
      Spacer(minLength: 24)
      UndoSlot(center: center, card: card)
    }
    .padding(.horizontal, 22)
    .frame(height: NotchSignView.shelf)
    .padding(.top, top)
    .frame(minWidth: least)
    .fixedSize()
    .padding(.horizontal, Hanging.shoulder)
    .modifier(ResultGround(center: center, card: card, shape: Hanging(radius: 24), isNotch: true))
  }

  private var shown: [ResultCard.Tag] {
    if card.failure != nil || card.note != nil { return card.notDone }
    return card.tags.isEmpty ? [.init(text: card.title, isDone: true)] : card.tags
  }
}
