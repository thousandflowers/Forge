import AppKit
import Combine
import SwiftUI

/// The menu over a file that is being dragged, wherever it is dragged from.
///
/// Only the mouse is listened to, and the keys are looked at rather than
/// listened to, so no permission is needed for any of it.
@MainActor
final class DragMenu {
  /// What is looked at while something is being dragged.
  struct Hand {
    var changeCount: () -> Int = { NSPasteboard(name: .drag).changeCount }
    var files: () -> [URL] = {
      let found = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      return found as? [URL] ?? []
    }
    /// What kind of thing it is, without reading it.
    var holdsFiles: () -> Bool = { NSPasteboard(name: .drag).types?.contains(.fileURL) ?? false }
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    var flags: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    /// Whose window it is being dragged from.
    var app: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    var isDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
  }

  var keys = HoldKeys.usual
  /// Whether the menu comes up over a file being dragged at all.
  var answersKeys = true
  /// What brings it up: the keys held, or the file shaken; never both.
  var trigger = AppSettings.DragMenuTrigger.shift
  var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  private var shake = ShakeDetector()
  /// Told of every file being dragged, keys or no keys.
  var notch: NotchZone?
  /// Apps it keeps out of: ones that mean something else by the keys.
  var ignored: Set<String> = []
  var convert: AskCenter.Convert = { _, _ in [] }
  var preview: AskCenter.Preview?
  var join: AskCenter.Join?
  var suggest: (([ProcessableFile]) -> [RulePreset])?
  var cut: (@MainActor (ProcessableFile) -> Void)?
  /// Told when a conversion went wrong after its menu was put away: nobody
  /// was looking at the panel that would have said so.
  var failed: (@MainActor (URL, String) -> Void)?

  /// The menu this drag brought up, until the drag is over.
  private(set) var session: AskSession?

  var isWatching: Bool { timer != nil }

  private static let interval: TimeInterval = 0.05
  /// The button is up before the drop is delivered.
  private static let grace: TimeInterval = 0.6

  private let hand: Hand
  private let shows: Bool
  private var monitors: [Any] = []
  private var timer: Timer?
  private var seen: Int
  private var drag = 0
  private var isReading = false
  private var isIgnored = false
  private var isCarrying = false
  /// Whether the menu that is up came out of the notch.
  private(set) var isOutOfNotch = false
  /// Every menu that is up. Without a panel where there is no screen.
  private(set) var open: [(session: AskSession, panel: AskPanel?)] = []

  init(hand: Hand = Hand(), shows: Bool = true) {
    self.hand = hand
    self.shows = shows
    seen = hand.changeCount()
  }

  func start() {
    guard monitors.isEmpty else { return }
    seen = hand.changeCount()
    monitors = [
      NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .leftMouseDragged]) { [weak self] event in
        let isDrag = event.type == .leftMouseDragged
        MainActor.assumeIsolated { if isDrag { self?.dragged() } else { self?.pressed() } }
      },
      // Forge's own windows, which the other one does not hear.
      NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
        MainActor.assumeIsolated { self?.pressed(in: event.window) }
        return event
      },
    ].compactMap { $0 }
  }

  func stop() {
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    finishWatching()
    if let session { close(session) }
  }

  /// What the pasteboard holds before anything is dragged is an old drag's.
  /// And every menu that is up goes when the click is somewhere else: one
  /// still converting leaves the screen and finishes out of sight, since
  /// stopping it is said with the ✕, not by clicking on something.
  func pressed(in window: NSWindow? = nil) {
    for menu in open where !(window.map { menu.panel?.owns($0) ?? false } ?? false) {
      menu.session.isWorking ? putAway(menu.session) : close(menu.session)
    }
    guard timer == nil else { return }
    seen = hand.changeCount()
  }

  /// Converting out of sight, until it is done.
  private var finishing: [ObjectIdentifier: AnyCancellable] = [:]

  /// Whether a menu that is up is on the screen.
  func isShown(_ session: AskSession) -> Bool {
    open.contains { $0.session === session } && finishing[ObjectIdentifier(session)] == nil
  }

  private func putAway(_ session: AskSession) {
    let id = ObjectIdentifier(session)
    guard finishing[id] == nil else { return }
    if self.session === session { self.session = nil }
    panel(of: session)?.close()
    finishing[id] = session.$state.first { if case .working = $0 { return false } else { return true } }.sink { [weak self, weak session] state in
      MainActor.assumeIsolated {
        self?.finishing[id] = nil
        if case .failed(let reason) = state, let file = session?.files.first { self?.failed?(file.url, reason) }
        if let session { self?.close(session) }
      }
    }
  }

  func dragged() {
    guard timer == nil, hand.changeCount() != seen else { return }
    seen = hand.changeCount()
    isIgnored = hand.app().map(ignored.contains) ?? false
    guard notch != nil || (answersKeys && !isIgnored) else { return }
    drag += 1
    shake = ShakeDetector()
    let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.look() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  /// One look at the keys and the button, for as long as the drag lasts.
  func look() {
    guard hand.isDown() else { return released() }
    tellNotch()
    guard answersKeys, !isIgnored, session == nil, !isReading, isAsked() else { return }
    read { [weak self] in self?.show($0) }
  }

  /// The keys are held, or the file has just been shaken.
  private func isAsked() -> Bool {
    switch trigger {
    case .shift: return keys.areHeld(hand.flags())
    case .shake:
      shake = shake.adding(hand.mouse(), at: now())
      guard shake.didShake else { return false }
      // Answered once. It stayed shaken for the rest of the drag: a menu
      // closed came straight back, and a hand holding nothing Forge can use
      // was read again at every look.
      shake = ShakeDetector()
      return true
    }
  }

  /// What is in the hand, where Forge can do something with it.
  private func read(then: @escaping @MainActor ([ProcessableFile]) -> Void) {
    let urls = hand.files()
    guard !urls.isEmpty else { return }
    isReading = true
    let this = drag
    Task {
      let files = await Task.detached { urls.compactMap { try? ProcessableFile(url: $0) }.filter { ConvertKind(fileType: $0.fileType) != nil } }.value
      // Let go of, or dragging something else by now.
      guard this == drag, timer != nil else { return }
      // Nothing to be done with it, however often it is asked.
      guard !files.isEmpty else { return }
      isReading = false
      then(files)
    }
  }

  /// The notch stands out for a file, and its menu comes and goes with it.
  private func tellNotch() {
    guard let notch else { return }
    if !isCarrying {
      guard hand.holdsFiles() else { return }
      isCarrying = true
      notch.began()
    }
    guard let cutout = notch.cutout else { return }
    let mouse = hand.mouse()
    if let out = session, isOutOfNotch {
      guard !NotchShape.keeps(mouse, near: cutout, menu: panel(of: out)?.frame) else { return }
      close(out)
      notch.stand()
    } else if session == nil, !isReading, NotchShape.isNear(mouse, to: cutout) {
      read { [weak self] files in
        guard let self, self.session == nil, self.hand.isDown(), NotchShape.isNear(self.hand.mouse(), to: cutout) else { return }
        self.show(files, outOf: cutout)
        notch.hide()
      }
    }
  }

  private func panel(of session: AskSession) -> AskPanel? { open.first { $0.session === session }?.panel }

  /// Dropped on a choice: that choice. Anywhere else on the menu: it stays, to
  /// be answered with a click.
  func dropped(on tile: DropTiles.Tile?, of dropped: AskSession) -> Bool {
    guard session === dropped, case .asking = dropped.state else { return false }
    session = nil
    if let tile {
      dropped.choose(tile.answer, for: tile.question)
      if tile.answer != .cut { dropped.start() }
    }
    return true
  }

  private func released() {
    finishWatching()
    guard let left = session else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.grace) { [weak self] in
      // Answered with a click in the meantime, it is no longer waiting.
      guard let self, self.session === left, case .asking = left.state else { return }
      self.close(left)
    }
  }

  private func finishWatching() {
    timer?.invalidate()
    timer = nil
    shake = ShakeDetector()
    isReading = false
    if isCarrying { notch?.ended(at: hand.mouse()) }
    isCarrying = false
    seen = hand.changeCount()
  }

  private func show(_ files: [ProcessableFile], outOf notch: NSRect? = nil) {
    let session = AskSession(
      request: AskRequest(word: .everything, over: nil), file: files[0], convert: convert, preview: preview
    )
    session.files = files
    session.join = join
    session.suggest = suggest
    session.cut = cut
    session.onClose = { [weak self, weak session] in
      if let session { self?.close(session) }
    }
    // The one before, let go of a moment ago and not yet gone.
    if let before = self.session { close(before) }
    self.session = session
    isOutOfNotch = notch != nil
    guard shows else { return open.append((session, nil)) }
    let tiles = DropTiles()
    let panel = AskPanel(session: session, tiles: tiles, notch: notch) { [weak self, weak session] in
      if let session { self?.close(session) }
    }
    tiles.isLive = true
    tiles.drop = { [weak self, weak session, weak panel, weak tiles] tile in
      guard let self, let session, self.dropped(on: tile, of: session) else { return false }
      tiles?.isLive = false
      if tile != nil { panel?.gather() }
      panel?.takeKeysOnceDropped()
      return true
    }
    open.append((session, panel))
    panel.appear(takingKeys: false)
    session.measure()
  }

  /// The menu for files let go of somewhere, rather than held.
  /// - Parameter notch: what it comes out of, where that is not the pointer.
  func present(_ urls: [URL], outOf notch: NSRect? = nil) {
    Task { [self] in
      let files = await Task.detached { urls.compactMap { try? ProcessableFile(url: $0) }.filter { ConvertKind(fileType: $0.fileType) != nil } }.value
      guard !files.isEmpty else { NSSound.beep(); return }
      let session = AskSession(request: AskRequest(word: .everything, over: nil), file: files[0], convert: convert, preview: preview)
      session.files = files
      session.join = join
      session.suggest = suggest
      session.cut = cut
      session.onClose = { [weak self, weak session] in if let session { self?.close(session) } }
      guard shows else { return open.append((session, nil)) }
      let panel = AskPanel(session: session, notch: notch) { [weak self, weak session] in if let session { self?.close(session) } }
      open.append((session, panel))
      panel.appear()
      session.measure()
    }
  }

  private func close(_ session: AskSession) {
    if self.session === session { self.session = nil }
    session.stop()
    open.first { $0.session === session }?.panel?.close()
    open.removeAll { $0.session === session }
  }
}

/// Where the choices are, for a file held over them.
@MainActor
final class DropTiles: ObservableObject {
  struct Tile: Hashable {
    let question: AskRequest.Question
    let answer: AskRequest.Answer
  }

  /// The one under the file.
  @Published private(set) var over: Tile?
  /// From the top left, as SwiftUI counts.
  var frames: [Tile: CGRect] = [:]
  /// Whether a file is being held over what opens the rest.
  @Published private(set) var isResting = false
  /// What opens the rest.
  var more: CGRect?
  var openMore: () -> Void = {}
  private var waiting: Task<Void, Never>?
  /// Passing over it on the way somewhere is not resting on it.
  private let dwell: UInt64
  private static let dwell: UInt64 = 300_000_000
  static let dwellSeconds = Double(dwell) / 1_000_000_000

  init(dwell: UInt64? = nil) { self.dwell = dwell ?? Self.dwell }

  /// Whether a drag brought this menu up and is still going.
  @Published var isLive = false
  var drop: (Tile?) -> Bool = { _ in false }

  /// A choice takes a file that is nearly on it.
  private static let reach: CGFloat = 12
  /// And keeps it while the hand is unsteady.
  private static let hold: CGFloat = 3

  func tile(at point: CGPoint) -> Tile? {
    if let more, more.contains(point) { return nil }
    let near = frames.map { tile, frame in
      (tile, hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY)) - (tile == over ? Self.hold : 0))
    }
    return near.filter { $0.1 <= Self.reach }.min { $0.1 < $1.1 }?.0
  }

  func move(to point: CGPoint?) {
    let now = point.flatMap(tile)
    if now != over {
      over = now
      // Felt on a trackpad, as a guide is when something is dragged onto it.
      if now != nil, isLive { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }
    guard let point, isMore(point) else {
      if isResting { isResting = false }
      waiting?.cancel()
      waiting = nil
      return
    }
    guard waiting == nil else { return }
    isResting = true
    waiting = Task { [weak self, dwell] in
      try? await Task.sleep(nanoseconds: dwell)
      guard !Task.isCancelled else { return }
      self?.openMore()
    }
  }

  func isMore(_ point: CGPoint) -> Bool {
    more?.contains(point) ?? false
  }

  /// Never a move or a delete: whoever is being dragged from keeps its file.
  static func operation(of offered: NSDragOperation) -> NSDragOperation {
    [.copy, .generic, .link].first { offered.contains($0) } ?? []
  }
}
