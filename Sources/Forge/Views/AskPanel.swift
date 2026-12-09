import AppKit
import SwiftUI

/// The little menu, beside the pointer, over whatever is on screen. It takes
/// the keyboard without bringing Forge to the front.
@MainActor
final class AskPanel {
  private let panel: KeyPanel
  /// As tall as it can get, so that there is room for it to open where it is.
  private let tallest: () -> CGFloat
  /// SwiftUI hands the keyboard to the first field a moment after it appears.
  private static let settling: TimeInterval = 0.15

  /// Where it hangs from, if it comes out of the notch.
  private let notch: NSRect?
  private let reveal: NotchReveal?

  /// - Parameter tiles: where a file being dragged can be dropped.
  /// - Parameter notch: what it comes out of, where that is not the pointer.
  init(session: AskSession, tiles: DropTiles? = nil, notch: NSRect? = nil, close: @escaping () -> Void) {
    self.notch = notch
    let reveal = notch.map { NotchReveal(notch: $0.size) }
    self.reveal = reveal
    tallest = {
      NSHostingController(rootView: AskView(session: session, tiles: DropTiles(), isOpen: true, close: {})).view.fittingSize.height
    }
    panel = KeyPanel(
      contentRect: NSRect(x: 0, y: 0, width: AskView.width, height: 200),
      styleMask: [.nonactivatingPanel, .borderless],
      backing: .buffered, defer: false
    )
    panel.title = "Forge asks"
    panel.hasShadow = true
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.animationBehavior = .none
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.onEscape = close
    if notch != nil {
      panel.hang()
      panel.isHung = true
    }
    if let tiles {
      panel.takeDrops(on: tiles)
      tiles.openMore = { [weak session] in session?.showsMore = true }
    }
    // The controller's preferred size is the window's: it grows and shrinks
    // with what is being asked.
    let host = NSHostingController(rootView: AskView(session: session, tiles: tiles ?? DropTiles(), notch: reveal, close: close))
    host.sizingOptions = [.preferredContentSize]
    panel.contentViewController = host
  }

  /// - Parameter takingKeys: not while the mouse is in the middle of a drag.
  func appear(takingKeys: Bool = true) {
    panel.contentViewController?.view.layoutSubtreeIfNeeded()
    let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
    let mouse = NSEvent.mouseLocation
    let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
    panel.setContentSize(size)
    if let notch {
      panel.setFrameOrigin(NotchShape.origin(of: panel.frame.size, under: notch))
      takingKeys ? takeKeys() : panel.orderFrontRegardless()
      // Drawn once as the notch, to be seen to come out of it.
      DispatchQueue.main.async { [reveal] in reveal?.isOut = true }
      return
    }
    let room = NSSize(width: panel.frame.width, height: max(panel.frame.height, tallest()))
    let origin = Self.origin(for: room, at: mouse, in: screen, lead: takingKeys ? nil : Self.lead(of: panel.frame.height))
    panel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y + room.height - panel.frame.height))
    panel.alphaValue = 0
    fade(to: 1, in: Self.fadeIn)
    guard takingKeys else { return panel.orderFrontRegardless() }
    takeKeys()
  }

  /// Dropped on: the app the file came from takes the keys back as its drag
  /// ends, after the drop. Taken again once it has, Esc reaches the menu.
  func takeKeysOnceDropped() {
    takeKeys()
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.dragEnding) { [weak self] in self?.takeKeys() }
  }

  private static let dragEnding: TimeInterval = 0.3

  func takeKeys() {
    panel.makeKeyAndOrderFront(nil)
    // Not in the field: the numbers are there to be pressed, and in a field
    // they are only typed.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settling) { [panel] in panel.makeFirstResponder(nil) }
  }

  /// Just under the pointer and to its right, or on its other side where there
  /// is no room, and wholly on the screen. Never over the pointer where that
  /// can be helped: a file let go of there would be dropped on it.
  /// - Parameter lead: how far its top is above the pointer, where it is beside it.
  static func origin(for size: NSSize, at mouse: NSPoint, in screen: NSRect, lead: CGFloat? = nil) -> NSPoint {
    let gap: CGFloat = 14
    let right = mouse.x + gap, left = mouse.x - gap - size.width
    let below = mouse.y + (lead ?? -gap) - size.height
    let x = right + size.width + gap <= screen.maxX || left < screen.minX + gap ? right : left
    return NSPoint(
      x: min(max(x, screen.minX + gap), screen.maxX - size.width - gap),
      y: min(max(below, screen.minY + gap), screen.maxY - size.height - gap)
    )
  }

  /// The middle of the choices is where the file is: none of them is far.
  static func lead(of height: CGFloat) -> CGFloat { (height + AskView.headerHeight) / 2 }

  private func fade(to alpha: CGFloat, in seconds: TimeInterval, then done: @escaping @Sendable () -> Void = {}) {
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = seconds
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().alphaValue = alpha
    }, completionHandler: done)
  }

  private static let fadeIn: TimeInterval = 0.1
  private static let fadeOut: TimeInterval = 0.08

  var frame: NSRect { panel.frame }
  func owns(_ window: NSWindow) -> Bool { window === panel }
  var target: any NSDraggingDestination { panel }

  /// What is left when the choices have gone is where the file was let go.
  func gather(at mouse: NSPoint = NSEvent.mouseLocation) {
    // What hangs from the notch stays there.
    guard notch == nil else { return }
    let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
    panel.gather(to: Self.top(around: mouse.y, in: screen, from: panel.frame))
  }

  /// Its middle at the pointer, and never above where it was or off the screen.
  static func top(around y: CGFloat, in screen: NSRect, from frame: NSRect) -> CGFloat {
    max(min(y + AskView.restingHeight / 2, frame.maxY), screen.minY + AskView.restingHeight)
  }

  func close() {
    panel.unregisterDraggedTypes()
    panel.ignoresMouseEvents = true
    let panel = panel
    if let reveal {
      reveal.isOut = false
      DispatchQueue.main.asyncAfter(deadline: .now() + NotchReveal.seconds) { panel.orderOut(nil) }
      return
    }
    fade(to: 0, in: Self.fadeOut) { Task { @MainActor in panel.orderOut(nil) } }
  }
}

/// A panel that can be typed into, and that Esc closes.
private final class KeyPanel: NSPanel, NSDraggingDestination {
  var onEscape: () -> Void = {}
  override var canBecomeKey: Bool { true }
  var isHung = false

  /// Left to itself AppKit puts it under the menu bar.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    isHung ? frameRect : super.constrainFrameRect(frameRect, to: screen)
  }

  /// It grows downwards. Its top is where the eye, and a file being held, is.
  override func setFrame(_ frame: NSRect, display: Bool) {
    var frame = frame
    if frame.height != self.frame.height { frame.origin.y = top(at: frame.height) - frame.height }
    let grew = frame.size != self.frame.size
    super.setFrame(frame, display: display)
    // The system draws it round what was there before, until it is told.
    if grew, hasShadow { DispatchQueue.main.async { [weak self] in self?.invalidateShadow() } }
  }

  private var gathering: (height: CGFloat, top: CGFloat, end: CGFloat)?

  func gather(to top: CGFloat) { gathering = (frame.height, frame.maxY, top) }

  /// Its top stays, unless it is closing on somewhere: then it goes there as it
  /// grows small.
  private func top(at height: CGFloat) -> CGFloat {
    guard let gathering, gathering.height > AskView.restingHeight else { return frame.maxY }
    let share = min(max((gathering.height - height) / (gathering.height - AskView.restingHeight), 0), 1)
    return gathering.top + (gathering.end - gathering.top) * share
  }

  override func cancelOperation(_ sender: Any?) {
    // A key held down would go through every question waiting behind this one.
    guard NSApp.currentEvent?.type != .keyDown || NSApp.currentEvent?.isARepeat == false else { return }
    onEscape()
  }

  // MARK: - A file dropped on it

  private var tiles: DropTiles?

  func takeDrops(on tiles: DropTiles) {
    self.tiles = tiles
    registerForDraggedTypes([.fileURL])
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard let tiles, tiles.isLive else { return [] }
    tiles.move(to: fromTheTop(sender.draggingLocation))
    return DropTiles.operation(of: sender.draggingSourceOperationMask)
  }

  func draggingExited(_ sender: NSDraggingInfo?) { tiles?.move(to: nil) }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard let tiles else { return false }
    let point = fromTheTop(sender.draggingLocation)
    let tile = tiles.tile(at: point)
    if tile == nil, tiles.isMore(point) { tiles.openMore() }
    tiles.move(to: nil)
    return tiles.drop(tile)
  }

  private func fromTheTop(_ point: NSPoint) -> CGPoint {
    CGPoint(x: point.x, y: (contentView?.bounds.height ?? 0) - point.y)
  }
}

/// What these files should be, in as few presses as it takes.
struct AskView: View {
  static let width: CGFloat = 400
  static let notchWidth: CGFloat = 520
  static let headerHeight: CGFloat = padding + portrait + section
  /// With nothing left to choose.
  static let restingHeight: CGFloat = padding * 2 + portrait
  /// The corners of every panel that floats, and of every chip inside one.
  private static let radius: CGFloat = Radius.panel
  private static let padding: CGFloat = 12
  private static let gap: CGFloat = 6
  private static let section: CGFloat = 12
  /// Between a question's title and its choices, as on the Convert sheet's cards.
  private static let titleGap: CGFloat = 10
  private static let portrait: CGFloat = 46
  /// A wide picture no wider than this many times the header is tall.
  private static let widest: CGFloat = 1.5
  /// What the name leaves for the button beside it.
  private static let leaveRoom: CGFloat = 26
  /// The header's sentence and picture, from one choice to another.
  private static let fade = Animation.easeInOut(duration: 0.2)
  fileprivate static let inset: CGFloat = 10
  /// Two of a row of four are as wide as one of a row of two, so they line up.
  private static let shapes = [4, 2]
  /// The notch is wide and low, so that nothing in it is far from it.
  private static let notchShapes = [6, 3]
  private static let ear: CGFloat = 22
  /// A choice with nothing said under it.
  fileprivate static let plain: CGFloat = 34
  private static let weighed: CGFloat = 44
  /// Round controls to a row, and between their rows.
  private static let controlsAcross = 4
  private static let controlsGap: CGFloat = 6
  /// A row of controls, top to top: what a drag is measured in.
  private static let controlsRow: CGFloat = 46 + 6 + 28 + 6
  private static let galleryHeight: CGFloat = 300
  /// As long as a phone asks before its controls can be moved.
  private static let holding = 0.5
  /// How far a control moves before it is being carried, not pressed.
  private static let carrying: CGFloat = 6
  /// What a choice is measured in: the chips' size, as wide as when chosen.
  fileprivate static let labelFont = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold)
  /// How long a finished one stays up.
  private static let linger: UInt64 = 5_000_000_000
  private static let bar: CGFloat = 38
  private static let arming: UInt64 = 800_000_000
  private static let patience: UInt64 = 300_000_000
  private static let quick = Motion.quick

  @ObservedObject var session: AskSession
  @ObservedObject var tiles: DropTiles
  /// To be measured, whatever is folded.
  var isOpen = false
  var notch: NotchReveal?
  let close: () -> Void
  /// The menu keeps still. A choice lights up under what is held and the rest
  /// is there or is not: the tiles that grew, the sections that came out one
  /// after another and the choices that folded away were tried, and not liked.
  private let isStill = true
  @State private var typed: [AskRequest.Question: String] = [:]
  @State private var hovered: DropTiles.Tile?
  @State private var hoversUsual = false
  @State private var isOverMore = false
  @State private var isFolded = false
  @State private var isSlow = false
  /// Whether the numbers answer yet. The panel comes up over somebody who may
  /// be in the middle of typing one.
  @State private var armed = false
  /// The pointer on it: made, it stays while it is looked at, as a card in the
  /// corner does, and goes a while after the pointer has left.
  @State private var isUnder = false
  /// The round controls being changed in place: a minus on each, and each
  /// can be dragged to another's place.
  @State private var isEditing = false
  /// The gallery of what can be added, in the controls' place.
  @State private var isAdding = false
  @State private var sought = ""
  /// The control held, and how far it has been carried.
  @State private var lifted: String?
  @State private var carried: CGSize = .zero
  /// A press that was a hold or a carry: letting go of it is not a click.
  @State private var swallowsPress = false
  /// Counts the changes, so that what is drawn is what was just chosen.
  @State private var changes = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let notch {
        // Made, it is said under it, and larger.
        ears(around: notch.notch).opacity(outputs.isEmpty ? 1 : 0).accessibilityHidden(!outputs.isEmpty)
        if !outputs.isEmpty { header.padding(.top, Self.gap) }
      } else {
        header
      }
      if isAsking {
        choices
      } else if !isFolded {
        Folding(isStill: isStill, done: { isFolded = true }) { choices }
      }
      if case .failed(let reason) = session.state {
        Label(reason, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, Self.section)
          .task { if NSWorkspace.shared.isVoiceOverEnabled { Self.say(reason) } }
      }
    }
    .overlay(alignment: .bottom) { progress }
    .onPreferenceChange(DropTileFrames.self) { tiles.frames = $0 }
    .onPreferenceChange(MoreFrame.self) { tiles.more = $0 }
    .padding(notch == nil ? .all : [.horizontal, .bottom], Self.padding)
    .frame(width: width, alignment: .leading)
    .modifier(Dress(notch: notch, radius: Self.radius))
    .task {
      try? await Task.sleep(nanoseconds: Self.arming)
      armed = true
    }
    .task(id: outputs) {
      // Somebody listening to it is told once, and leaves when they have heard.
      guard case .done(let made) = session.state, NSWorkspace.shared.isVoiceOverEnabled, !made.isEmpty else { return }
      Self.say(made.count == 1 ? "Done: \(made[0].lastPathComponent)" : "Done: \(made.count) files")
    }
    .onHover { isUnder = $0 }
    .task(id: Lingering(outputs: outputs, isUnder: isUnder)) {
      guard case .done = session.state, !NSWorkspace.shared.isVoiceOverEnabled else { return }
      // ponytail: hover only; a drag of the result out of it that takes longer
      // than `linger` after leaving it still loses its source.
      guard !isUnder else { return }
      try? await Task.sleep(nanoseconds: Self.linger)
      if !Task.isCancelled { close() }
    }
  }

  private var width: CGFloat { notch == nil ? Self.width : Self.notchWidth }
  private var shapes: [Int] { notch == nil ? Self.shapes : Self.notchShapes }

  // MARK: - What it is, and what it would be

  /// On either side of the notch: what it is, and what it weighs.
  private func ears(around notch: NSSize) -> some View {
    let room = max((width - notch.width) / 2 - Self.padding - Self.gap, 0)
    return HStack(spacing: 0) {
      HStack(spacing: 7) {
        PreviewImage(url: outputs.first ?? session.files[0].url, maxPixels: 60)
          .frame(width: Self.ear, height: Self.ear)
          .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        Text(name).font(.callout).lineLimit(1).truncationMode(.middle)
      }
      .frame(width: room, alignment: .leading)
      Spacer(minLength: 0)
      HStack(spacing: 7) {
        if outputs.isEmpty { detail.font(.callout.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7) }
        if !tiles.isLive, outputs.isEmpty { leave }
      }
      .frame(width: room, alignment: .trailing)
    }
    .frame(height: notch.height)
  }

  private var leave: some View {
    Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
      .buttonStyle(.plain).foregroundStyle(.secondary)
      .help("Leave it as it is")
      .accessibilityLabel(Text("Leave it as it is"))
  }

  private var isAsking: Bool { if case .asking = session.state { return !session.isStarted } else { return false } }

  /// With the room above them, so that when they go it goes with them.
  private var choices: some View {
    VStack(alignment: .leading, spacing: Self.section) { asking }.padding(.top, Self.section)
  }

  private var outputs: [URL] { if case .done(let outputs) = session.state { return outputs } else { return [] } }

  /// Along the bottom edge, where it takes no room and moves nothing. What is
  /// over in a moment is not seen to have begun.
  @ViewBuilder
  private var progress: some View {
    if case .working(let fraction) = session.state {
      GeometryReader { place in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.primary.opacity(0.1))
          Capsule().fill(Color.accentColor).frame(width: max(place.size.width * fraction, 4))
        }
      }
      // Inside the corners, where nothing cuts its ends off.
      .frame(height: 4)
      .offset(y: notch == nil ? Self.padding - 4 : 3)
      .opacity(isSlow ? 1 : 0)
      .animation(Motion.unlessStill(Motion.quick, isStill), value: fraction)
      .accessibilityElement()
      .accessibilityLabel(Text("Converting"))
      .accessibilityValue(Text("\(Int(fraction * 100))%"))
      .task {
        try? await Task.sleep(nanoseconds: Self.patience)
        if !Task.isCancelled { isSlow = true }
      }
    }
  }

  private var aimed: DropTiles.Tile? { tiles.over ?? (tiles.isLive ? nil : hovered) }

  private var header: some View {
    HStack(spacing: 11) {
      ForesightPicture(
        url: outputs.first ?? session.files[0].url, size: Self.frame(for: session.files.count == 1 ? session.files[0].dimensions : nil),
        look: foreseen?.look ?? .same, radius: Self.inset
      )
      // Cross-faded with the line under the name, or the picture jumped.
      .animation(Motion.unlessStill(Self.fade, isStill), value: foreseen?.look)
      .modifier(DraggedOut(file: outputs.first))
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
          .padding(.trailing, isAsking && !tiles.isLive ? Self.leaveRoom : 0)
        line.font(.subheadline.monospacedDigit()).lineLimit(1)
      }
      Spacer(minLength: 8)
      if !outputs.isEmpty {
        ResultActions(urls: outputs)
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(outputs); close() }.controlSize(.small)
      }
      // Nothing to press while the button is down.
      if !tiles.isLive, !isAsking { leave }
    }
    .frame(height: Self.portrait)
    // Beside the name, so that what a choice would make has the line under it whole.
    .overlay(alignment: .topTrailing) { if !tiles.isLive, isAsking { leave } }
  }

  /// Over a choice: what it would make of the one file it is about.
  private var foreseen: Foresight? {
    guard isAsking, session.files.count == 1, let aimed else { return nil }
    return session.foresight(aimed.answer, for: aimed.question)
  }

  /// Under the name: what it is; over a choice, what that would make of it;
  /// made, what it did. Only going from one choice to another fades.
  @ViewBuilder
  private var line: some View {
    if isAsking {
      ZStack(alignment: .leading) {
        Group {
          if let foreseen { ForesightLine(seen: foreseen) } else { Text(atRest).foregroundColor(.secondary) }
        }
        .id(foreseen)
        .transition(.opacity)
      }
      .animation(Motion.unlessStill(Self.fade, isStill), value: foreseen)
    } else {
      detail
    }
  }

  private var atRest: String {
    let files = session.files
    if files.count == 1 { return Foresight.atRest(files[0].fileType, size: files[0].fileSize, shape: files[0].dimensions) }
    let kinds = Set(files.map { OutputFormat(type: $0.fileType).label })
    let total = files.reduce(Int64(0)) { $0 + $1.fileSize }.sizeText
    return ((kinds.count == 1 ? Array(kinds) : []) + [total]).joined(separator: " · ")
  }

  /// The picture as tall as the header, as wide as its shape, up to a limit:
  /// the whole of it, so that what a crop cuts away can be seen.
  static func frame(for shape: Dimensions?) -> CGSize {
    guard let shape, shape.width > 0, shape.height > 0 else { return CGSize(width: portrait, height: portrait) }
    let aspect = CGFloat(shape.width) / CGFloat(shape.height)
    let width = min(portrait * aspect, portrait * widest)
    return CGSize(width: width, height: width / aspect)
  }

  private var name: String {
    if !outputs.isEmpty { return outputs.count == 1 ? outputs[0].lastPathComponent : "\(outputs.count) files" }
    return session.files.count == 1 ? session.files[0].fileName : "\(session.files.count) files"
  }

  /// What it weighs; over a choice, what it would weigh; made, what it does.
  private var detail: Text {
    let now = session.files.reduce(Int64(0)) { $0 + $1.fileSize }
    let size = now.sizeText
    if case .done(let made) = session.state {
      guard !made.isEmpty else { return Text("Left as it is: its folder is no longer watched.").font(.callout) }
      let after = Self.weight(of: made)
      // What it was is known by now, and there is more beside it.
      return change(from: nil, of: now, to: after, isHeavier: after > now + now / 20)
    }
    var weight = isAsking ? aimed.flatMap { session.measured[$0.answer] } : session.promised
    if case .failed = session.state { weight = nil }
    if session.files.count == 1, let after = weight?.bytes {
      return change(from: now, of: now, to: after, isHeavier: session.isHeavier(after))
    }
    guard session.files.count == 1, let shape = session.files[0].dimensions else { return Text(size) }
    return Text(size) + Text("  \(shape.width) × \(shape.height)").font(.callout).foregroundColor(.secondary)
  }

  private func change(from before: Int64?, of whole: Int64, to after: Int64, isHeavier: Bool) -> Text {
    if session.makesSomethingElse { return Text(after.sizeText) }
    let percent = ResultCard.percent(from: whole, to: after).map { "  \($0)" } ?? ""
    return Text(before.map { "\($0.sizeText) → " } ?? "").foregroundColor(.secondary)
      + Text(SizeWords.said(after.sizeText, isBigger: isHeavier)).foregroundColor(isHeavier ? .heavier : .primary)
      + Text(percent).foregroundColor(.lighter)
  }

  // MARK: - Asking

  @ViewBuilder
  private var asking: some View {
    let questions = session.questions
    if questions.isEmpty {
      if let usual = session.usualSummary {
        eachUsual(usual)
      } else {
        Text(session.isMixed ? "These are different kinds of file. Take one kind at a time." : "There is nothing to choose for this kind of file.").font(.callout).foregroundStyle(.secondary)
      }
    }
    let folds = session.folds
    ForEach(folds ? questions.filter { !$0.isSecondary } : questions, id: \.self) { section($0) }
    if folds, isOpen || session.showsMore { rest(of: questions) }
    if !questions.isEmpty, !session.answersAtOnce, !tiles.isLive, isAsking {
      HStack {
        Spacer()
        Button { go() } label: { Text("Convert \(Counting.noun(for: session.files))").frame(minWidth: 76) }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(session.answers.values.allSatisfy { $0 == .flag(false) })
      }
    }
    if folds, !isOpen, !session.showsMore { more }
  }

  @ViewBuilder
  private func section(_ question: AskRequest.Question) -> some View {
    if question == .privacy {
      Toggle(question.title, isOn: Binding(
        get: { session.answers[question] == .flag(true) },
        set: { session.choose(.flag($0), for: question) }
      ))
      .toggleStyle(.checkbox)
      .dropTile(.init(question: question, answer: .flag(true)))
    } else {
      VStack(alignment: .leading, spacing: Self.titleGap) {
        HStack {
          // Being changed, they say whose they are: each kind of file has its own.
          if question == .tool, isEditing, let kind {
            QuestionTitle(title: "Do this to \(kind.plural)", symbol: question.symbol, tint: question.tint)
          } else {
            question.heading
          }
          Spacer()
          if question == .tool, isEditing {
            Button("Done") { withAnimation(isStill ? nil : Self.quick) { isEditing = false; isAdding = false; sought = "" } }
              .buttonStyle(.link).font(.callout.weight(.semibold))
              .keyboardShortcut(.cancelAction)
          }
        }
        if question == .tool, isAdding, let kind {
          gallery(for: kind)
        } else {
          grid(question, numbered: question == numbered).id(changes)
          if question == .tool, isEditing { addATool }
        }
      }
    }
  }

  /// The one kind of file in hand, whose controls these are.
  private var kind: ConvertKind? {
    let kinds = Set(session.files.compactMap { ConvertKind(fileType: $0.fileType) })
    return kinds.count == 1 ? kinds.first : nil
  }

  private var addATool: some View {
    Button { withAnimation(isStill ? nil : Self.quick) { isAdding = true } } label: {
      Label("Add a tool", systemImage: "plus")
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14).frame(height: 30)
        .background(Capsule().fill(Color.primary.opacity(0.13)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
  }

  private func change(_ words: [String], for kind: ConvertKind) {
    DoThisTo.set(words, for: kind)
    session.objectWillChange.send()
    changes += 1
  }

  /// Everything that can be a control for this kind of file, in groups, with
  /// a tick on what already is one: pressed, it comes or goes.
  private func gallery(for kind: ConvertKind) -> some View {
    let mine = DoThisTo.words(for: kind)
    let all = Tool.gallery(for: session.files).filter { sought.isEmpty || $0.title.localizedCaseInsensitiveContains(sought) || $0.kind.title.localizedCaseInsensitiveContains(sought) }
    let cell = Self.cell(of: Self.controlsAcross, in: width)
    return VStack(alignment: .leading, spacing: Self.titleGap) {
      TextField("Search tools", text: $sought).textFieldStyle(.roundedBorder)
      ScrollView {
        VStack(alignment: .leading, spacing: Self.titleGap) {
          ForEach(Tool.Family.allCases.filter { family in all.contains { $0.family == family } }, id: \.self) { family in
            Text(family.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            let tools = all.filter { $0.family == family }
            let rows = stride(from: 0, to: tools.count, by: Self.controlsAcross).map { Array(tools[$0..<min($0 + Self.controlsAcross, tools.count)]) }
            ForEach(rows, id: \.first?.word) { row in
              HStack(alignment: .top, spacing: Self.gap) {
                ForEach(row, id: \.word) { tool in
                  let isMine = mine.contains(tool.word)
                  Button { change(DoThisTo.toggling(tool.word, in: mine), for: kind) } label: {
                    ControlFace(
                      label: tool.short, symbol: tool.kind.symbol, isLit: false, isAimed: false, isFaint: false,
                      isHovered: false, isStill: isStill, isOnBlack: false, width: cell, badge: isMine ? .tick : nil
                    )
                  }
                  .buttonStyle(.plain)
                  .help(tool.kind.summary)
                  .accessibilityLabel(Text(tool.title))
                  .accessibilityAddTraits(isMine ? [.isButton, .isSelected] : .isButton)
                }
              }
            }
          }
          if all.isEmpty { Text("No tool is called that.").font(.callout).foregroundStyle(.secondary) }
        }
      }
      .frame(maxHeight: Self.galleryHeight)
    }
  }

  /// One section after another, each as it makes room for itself.
  private func rest(of questions: [AskRequest.Question]) -> some View {
    let sections = questions.filter { $0.isSecondary && ($0 != .cut || !questions.contains(.tool) && !handsOutCut) }
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(sections.enumerated()), id: \.element) { step, question in
        Unfolding(step: step, isWhole: isOpen || isStill) {
          section(question).padding(.top, step == 0 ? 0 : Self.section)
        }
      }
    }
    // No shorter than what it takes the place of: it grows, and only grows.
    .frame(minHeight: Self.bar - Self.section, alignment: .top)
  }

  /// The whole width of the menu, along the bottom of it.
  private var more: some View {
    Button { session.showsMore = true } label: {
      HStack {
        Text("More…").font(.callout)
        Spacer()
        Image(systemName: "chevron.down").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, Self.padding + Self.inset)
      .frame(width: width, height: Self.bar)
      .background(alignment: .leading) {
        // As long as it takes to open, so that it is seen to be opening.
        Color.accentColor.opacity(0.3)
          .scaleEffect(x: tiles.isResting ? 1 : 0, anchor: .leading)
          .animation(tiles.isResting ? .linear(duration: DropTiles.dwellSeconds) : nil, value: tiles.isResting)
      }
      .background(Color.primary.opacity(isOverMore && !tiles.isLive ? 0.06 : 0))
      .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1) }
      .opacity(tiles.over == nil ? 1 : 0.55)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("File size, author and location")
    .onHover { isOverMore = $0 }
    .background(GeometryReader { Color.clear.preference(key: MoreFrame.self, value: $0.frame(in: .global)) })
    .padding([.horizontal, .bottom], -Self.padding)
  }

  /// The numbers go to what stays where it is: what is suggested moves about,
  /// and a key that does something else tomorrow is worse than none.
  private var numbered: AskRequest.Question? { session.questions.first { $0 != .forYou && $0 != .join } }

  /// As many to a row as leave every one of them room for its words.
  static func columns(for labels: [String], shapes: [Int] = shapes, in width: CGFloat = width) -> Int {
    let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: labelFont]).width }.max() ?? 0
    return shapes.first { widest + inset * 2 <= cell(of: $0, in: width) } ?? shapes.last ?? 2
  }

  private static func cell(of columns: Int, in width: CGFloat) -> CGFloat {
    (width - padding * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
  }

  private struct Offer: Identifiable {
    let question: AskRequest.Question
    let choice: AskOptions.Choice
    let number: Int?
    var id: String { "\(question) \(choice.id)" }
  }

  /// Places a last row has to spare.
  static func leftOver(_ count: Int, in columns: Int) -> Int {
    (columns - count % columns) % columns
  }

  /// Whether cutting by hand has a place among the formats, and is not looked for
  /// under what is folded.
  private var handsOutCut: Bool {
    guard session.questions.contains(.cut), session.questions.contains(.format) else { return false }
    let labels = session.choices(for: .format).map(\.label)
    return Self.leftOver(labels.count, in: Self.columns(for: labels, shapes: shapes, in: width)) > 0
  }

  private func grid(_ question: AskRequest.Question, numbered: Bool) -> some View {
    let byNumber = numbered && !tiles.isLive && isAsking
    // Cutting by hand is one more thing to do to it.
    let byHand = session.questions.contains(.cut) ? session.choices(for: .cut).first : nil
    let joinsTools = question == .tool && !handsOutCut, fillsRow = question == .format && handsOutCut
    let offers = session.choices(for: question).enumerated().map { Offer(question: question, choice: $1, number: byNumber && $0 < 9 ? $0 + 1 : nil) }
      + [joinsTools ? byHand : nil].compactMap { $0 }.map { Offer(question: .cut, choice: $0, number: nil) }
    let columns = Self.columns(for: offers.map(\.choice.label), shapes: shapes, in: width)
    let cell = Self.cell(of: columns, in: width)
    let height: CGFloat = session.weighs && question != .join || offers.contains { $0.choice.isDefault } ? Self.weighed : Self.plain
    // What is done to it is reached for, not read: round controls, four to
    // a row, the way a phone's Control Centre has them. The notch is low and
    // keeps its row of words.
    let isRound = question == .tool && notch == nil
    let across = isRound ? Self.controlsAcross : columns
    let rows = stride(from: 0, to: offers.count, by: across).map { Array(offers[$0..<min($0 + across, offers.count)]) }
    return VStack(alignment: .leading, spacing: isRound ? Self.controlsGap : Self.gap) {
      ForEach(rows, id: \.first?.id) { row in
        HStack(alignment: .top, spacing: Self.gap) {
          ForEach(row) { offer in button(offer, width: isRound ? Self.cell(of: across, in: width) : cell, height: height, isRound: isRound) }
          if fillsRow, let byHand, row.count < columns {
            button(
              Offer(question: .cut, choice: byHand, number: nil),
              width: CGFloat(columns - row.count) * (cell + Self.gap) - Self.gap, height: height
            )
          }
        }
      }
      if question.kind != nil {
        TextField("Something else: \(hint(question))", text: Binding(get: { typed[question] ?? "" }, set: { typed[question] = $0 }))
          .textFieldStyle(.roundedBorder)
          .onSubmit { submit(question) }
          .accessibilityLabel(Text("\(question.title): something else"))
      }
    }
  }

  private func hint(_ question: AskRequest.Question) -> String {
    switch question.kind {
    case .maxFileSize: return "300 kB, 1.5 MB"
    case .width: return "640"
    default: return "70"
    }
  }

  private func button(_ offer: Offer, width: CGFloat, height: CGFloat, isRound: Bool = false) -> some View {
    let choice = offer.choice, question = offer.question
    let tile = DropTiles.Tile(question: question, answer: choice.value)
    let isAimed = tiles.over == tile
    let isChosen = session.answers[question] == choice.value
    let isLit = isAimed || isChosen
    let weight = session.measured[choice.value]
    let seen = session.foresight(choice.value, for: question)
    let says = seen?.tile ?? (weight.map { $0.bytes == nil } == true ? "Not for this file" : choice.isDefault ? "default" : nil)
    let isHeavier = session.isHeavier(weight?.bytes)
    let isWeighed = height > Self.plain && (question != .cut || says != nil)
    let face = ChoiceFace(
      label: choice.label, says: says, number: offer.number, isLit: isLit, isChosen: isChosen, isAimed: isAimed,
      isHeavier: isHeavier, isWeighed: isWeighed, isFaint: !isLit && (tiles.over != nil || weight.map { $0.bytes == nil } ?? false), isHovered: hovered == tile && !tiles.isLive, isCommand: question == .cut,
      isStill: isStill, isOnBlack: notch != nil, width: width, height: height
    )
    // Its word, where it is one of the controls that can be moved and taken away.
    let word: String? = { if isRound, case .tool(let tool) = choice.value { return tool.word } else { return nil } }()
    let short: String = { if case .tool(let tool) = choice.value { return tool.short } else { return choice.label } }()
    let isLifted = word != nil && lifted == word
    let control = ControlFace(
      label: short, symbol: Self.symbol(of: choice.value), isLit: isLit && !isEditing, isAimed: isAimed || isLifted,
      isFaint: face.isFaint && !isEditing, isHovered: face.isHovered && !isEditing, isStill: isStill, isOnBlack: notch != nil, width: width,
      badge: isEditing && word != nil ? .minus : nil
    )
    return Button {
      // The button under a hold or a carry hears the mouse come up too.
      if swallowsPress { swallowsPress = false } else if isRound, isEditing { remove(word) } else { pick(choice.value, for: question) }
    } label: {
      Group { if isRound { control } else { face } }.animation(isStill ? nil : Self.quick, value: tiles.over)
    }
    .buttonStyle(.plain)
    .offset(isLifted ? carried : .zero)
    .zIndex(isAimed || isLifted ? 1 : 0)
    // Held, as on a phone, or from the menu a right click brings: the
    // controls can then be taken away, moved, and added to.
    .simultaneousGesture(LongPressGesture(minimumDuration: Self.holding).onEnded { _ in
      guard isRound, word != nil, !isEditing else { return }
      swallowsPress = true
      edit()
    })
    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { drag in
      guard isEditing, let word, lifted == word || hypot(drag.translation.width, drag.translation.height) > Self.carrying else { return }
      swallowsPress = true
      lifted = word
      carried = drag.translation
    }.onEnded { drag in
      if let word, lifted == word { drop(word, after: drag.translation) }
      // After the button has heard the same mouse come up, or has not.
      DispatchQueue.main.async { swallowsPress = false }
    })
    .contextMenu { if isRound, word != nil, !isEditing { Button("Edit the controls…") { edit() } } }
    .onHover { hovered = $0 ? tile : hovered == tile ? nil : hovered }
    .modifier(NumberKey(number: armed ? offer.number : nil))
    .dropTile(tile)
    // What it is called, for the next time: typed onto the name it needs no menu.
    .help(Vocabulary.word(for: choice.value, to: question).map { "In a name: \(WordMark.word($0))" } ?? "")
    .accessibilityLabel(Text(choice.label))
    .accessibilityValue(Text([seen?.tileSpoken ?? says, armed ? offer.number.map { "key \($0)" } : nil].compactMap { $0 }.joined(separator: ", ")))
    .accessibilityAddTraits(isLit ? [.isButton, .isSelected] : .isButton)
  }

  private func edit() { withAnimation(isStill ? nil : Self.quick) { isEditing = true } }

  /// Taken away from this kind of file's controls; the gallery has it still.
  private func remove(_ word: String?) {
    guard let word, let kind else { return }
    change(DoThisTo.removing(word, from: DoThisTo.words(for: kind)), for: kind)
  }

  /// Let go over another control, it takes its place.
  private func drop(_ word: String, after carried: CGSize) {
    defer { lifted = nil; self.carried = .zero }
    guard let kind else { return }
    let shown = session.choices(for: .tool).compactMap { choice -> String? in
      if case .tool(let tool) = choice.value { return tool.word } else { return nil }
    }
    guard let from = shown.firstIndex(of: word) else { return }
    let across = Self.controlsAcross, step = Self.cell(of: across, in: width) + Self.gap
    let column = min(max(from % across + Int((carried.width / step).rounded()), 0), across - 1)
    let row = max(from / across + Int((carried.height / Self.controlsRow).rounded()), 0)
    let to = min(row * across + column, shown.count - 1)
    guard to != from else { return }
    change(DoThisTo.moving(word, onto: shown[to], in: DoThisTo.words(for: kind)), for: kind)
  }

  /// The drawing in a round control: the tool's own, as its block has it.
  static func symbol(of answer: AskRequest.Answer) -> String {
    if case .tool(let tool) = answer { return tool.kind.symbol }
    return "scissors"
  }

  private func pick(_ answer: AskRequest.Answer, for question: AskRequest.Question) {
    session.choose(session.answers[question] == answer ? nil : answer, for: question)
    if session.answersAtOnce, answer != .cut { go() }
  }

  private func submit(_ question: AskRequest.Question) {
    guard let answer = AskOptions.typed(typed[question] ?? "", for: question) else { NSSound.beep(); return }
    session.choose(answer, for: question)
    if session.answersAtOnce { go() }
  }

  private func go() { session.start() }

  /// Several kinds at once: each made into what its kind most often becomes,
  /// with one press, the way the Convert window offers it.
  private func eachUsual(_ usual: String) -> some View {
    let face = ChoiceFace(
      label: ConvertKind.eachUsual.name, says: usual, number: nil, isLit: false, isChosen: false, isAimed: tiles.over == AskSession.eachUsual,
      isHeavier: false, isWeighed: true, isFaint: false, isHovered: hoversUsual, isCommand: false,
      isStill: isStill, isOnBlack: notch != nil, width: Self.cell(of: 1, in: width), height: Self.weighed
    )
    return Button {
      session.chooseEachUsual()
      go()
    } label: { face.animation(isStill ? nil : Self.quick, value: tiles.over) }
    .buttonStyle(.plain)
    // Files of several kinds are let go on it as one file is on a format.
    .dropTile(AskSession.eachUsual)
    .onHover { hoversUsual = $0 }
    .help(usual)
    .accessibilityLabel(Text(ConvertKind.eachUsual.name))
    .accessibilityValue(Text(usual))
  }

  // MARK: - Done

  private static func say(_ words: String) {
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
      .announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue,
    ])
  }

  private static func weight(of outputs: [URL]) -> Int64 {
    outputs.reduce(Int64(0)) { $0 + (((try? FileManager.default.attributesOfItem(atPath: $1.path)[.size]) as? Int64) ?? 0) }
  }
}

/// What the time it stays made is counted from: what was made, and whether
/// the pointer is on it.
private struct Lingering: Hashable {
  let outputs: [URL]
  let isUnder: Bool
}

/// Glass beside the pointer, and black out of the notch.
private struct Dress: ViewModifier {
  let notch: NotchReveal?
  let radius: CGFloat

  func body(content: Content) -> some View {
    if let notch {
      content.modifier(OutOfTheNotch(reveal: notch))
    } else {
      // What reaches its edges, More… along the bottom, turns with its corners.
      content
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .floatingSurface(radius: radius)
    }
  }
}

/// What one choice looks like.
private struct ChoiceFace: View {
  let label: String
  /// The one thing about it that changes.
  let says: String?
  let number: Int?
  let isLit: Bool
  /// Chosen, not only under the file: ticked, as a chip is.
  let isChosen: Bool
  let isAimed: Bool
  let isHeavier: Bool
  let isWeighed: Bool
  let isFaint: Bool
  let isHovered: Bool
  /// Something done to it, among what it can become.
  let isCommand: Bool
  let isStill: Bool
  /// Where the glass's greys cannot be told from it.
  let isOnBlack: Bool
  let width: CGFloat
  let height: CGFloat

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.control, style: .continuous) }
  private var fill: Color { isLit ? .accentColor : Color.primary.opacity((isHovered ? 0.13 : isCommand ? 0 : 0.07) * (isOnBlack ? 2.2 : 1)) }
  private var weightColor: Color { isLit ? Color.white.opacity(0.9) : isHeavier ? .heavier : .secondary }

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 5) {
        if isChosen { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
        Text(label).font(.callout.weight(isLit ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: 0)
        // Chosen, the tick takes the number's room: in the notch's six columns
        // both would squeeze the label.
        if let number, !isChosen {
          Text("\(number)").font(.caption2.weight(.semibold)).foregroundColor(isLit ? Color.white.opacity(0.8) : .secondary)
        }
      }
      if isWeighed { weight }
    }
    .padding(.horizontal, AskView.inset)
    .frame(width: width, height: height, alignment: .leading)
    .background(shape.fill(fill))
    .overlay(shape.strokeBorder(Color.primary.opacity(isCommand && !isLit ? isOnBlack ? 0.3 : 0.16 : 0)))
    .foregroundColor(isLit ? .white : .primary)
    .contentShape(Rectangle())
    .scaleEffect(isAimed && !isStill ? 1.05 : 1)
    .shadow(color: Color.accentColor.opacity(isAimed ? 0.35 : 0), radius: 8, y: 3)
    .opacity(isFaint ? isOnBlack ? 0.7 : 0.55 : 1)
  }

  private var weight: some View {
    Text(says ?? " ").font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
      .foregroundColor(weightColor)
  }
}

/// Something done to the file, as a round control with its name under it.
private struct ControlFace: View {
  let label: String
  let symbol: String
  let isLit: Bool
  let isAimed: Bool
  let isFaint: Bool
  let isHovered: Bool
  let isStill: Bool
  let isOnBlack: Bool
  let width: CGFloat
  /// On its corner: a minus while the controls are changed, a tick in the
  /// gallery on what is already one of them.
  var badge: Badge?

  enum Badge { case minus, tick }

  private static let disc: CGFloat = 46
  private static let name: CGFloat = 28

  private var ground: Color {
    if isLit { return .accentColor }
    return Color.primary.opacity(isHovered ? 0.92 : isOnBlack ? 0.22 : 0.13)
  }
  /// Under the pointer the disc takes the ink's colour, and the drawing the ground's.
  private var ink: Color { isLit ? .white : isHovered ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.95) }

  var body: some View {
    VStack(spacing: 6) {
      ZStack {
        Circle().fill(ground)
        Circle().strokeBorder(
          LinearGradient(colors: [Color.primary.opacity(0.22), Color.primary.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75
        )
        Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(ink)
      }
      .frame(width: Self.disc, height: Self.disc)
      .overlay(alignment: badge == .tick ? .topTrailing : .topLeading) {
        if let badge {
          Image(systemName: badge == .minus ? "minus" : "checkmark")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(badge == .minus ? Color.black.opacity(0.8) : Color.white)
            .frame(width: 18, height: 18)
            .background(Circle().fill(badge == .minus ? Color(white: 0.7) : Color.accentColor))
            .offset(x: badge == .minus ? -4 : 4, y: -4)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
        }
      }
      .scaleEffect(isAimed && !isStill ? 1.1 : 1)
      .shadow(color: Color.accentColor.opacity(isAimed ? 0.35 : 0), radius: 8, y: 3)
      Text(label)
        .font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
        .foregroundColor(isLit ? .primary : .secondary)
        .frame(width: width, height: Self.name, alignment: .top)
    }
    .frame(width: width)
    .contentShape(Rectangle())
    .opacity(isFaint ? isOnBlack ? 0.7 : 0.55 : 1)
  }
}

/// Says where a choice is, for a file held over it. Gathered as one, every
/// time it is drawn: a choice drawn again goes after the new one has come.
private struct DropTileFrames: PreferenceKey {
  static let defaultValue: [DropTiles.Tile: CGRect] = [:]
  static func reduce(value: inout [DropTiles.Tile: CGRect], nextValue: () -> [DropTiles.Tile: CGRect]) {
    value.merge(nextValue()) { $1 }
  }
}

private struct MoreFrame: PreferenceKey {
  static let defaultValue: CGRect? = nil
  static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

private extension View {
  func dropTile(_ tile: DropTiles.Tile) -> some View {
    background(GeometryReader { Color.clear.preference(key: DropTileFrames.self, value: [tile: $0.frame(in: .global)]) })
  }
}

/// The first nine choices answer to their number.
private struct NumberKey: ViewModifier {
  let number: Int?

  func body(content: Content) -> some View {
    if let number {
      content.keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
    } else {
      content
    }
  }
}

extension Color {
  /// The system's green and orange are too pale to be read on a light panel.
  static let lighter = Color(nsColor: shade(light: NSColor(red: 0.05, green: 0.45, blue: 0.22, alpha: 1), dark: .systemGreen))
  static let heavier = Color(nsColor: shade(light: NSColor(red: 0.65, green: 0.3, blue: 0, alpha: 1), dark: .systemOrange))

  private static func shade(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
  }
}

/// Something that comes out by itself, from when it is first drawn. What it holds
/// is made once: only how much of it shows is worked out again.
private struct Unfolding<Content: View>: View {
  let step: Int
  let isWhole: Bool
  let content: Content
  @State private var since: Date?
  @State private var isOut = false

  init(step: Int, isWhole: Bool, @ViewBuilder content: () -> Content) {
    self.step = step
    self.isWhole = isWhole
    self.content = content()
  }

  var body: some View {
    TimelineView(.animation(paused: isWhole || isOut)) { time in
      let progress = isWhole || isOut ? 1 : Unfold.progress(after: since.map { time.date.timeIntervalSince($0) } ?? 0, step: step)
      Unfold(progress: progress) { content }
        .opacity(progress)
        .modifier(CutBelow(isCut: progress < 1))
    }
    .onAppear { if since == nil { since = Date() } }
    .task {
      try? await Task.sleep(nanoseconds: UInt64((Unfold.length(of: step + 1) + 0.1) * 1_000_000_000))
      isOut = true
    }
  }
}

/// Cut off at the bottom, where there is more to come, and nowhere else: what is
/// aimed at grows, and throws a shadow, past the edges of where it is.
private struct CutBelow: ViewModifier {
  let isCut: Bool
  private static let around: CGFloat = 24

  func body(content: Content) -> some View {
    content.mask(Rectangle().padding([.horizontal, .top], -Self.around).padding(.bottom, isCut ? 0 : -Self.around))
  }
}

/// Something that goes back in by itself.
private struct Folding<Content: View>: View {
  let isStill: Bool
  let done: () -> Void
  let content: Content
  @State private var since: Date?

  init(isStill: Bool, done: @escaping () -> Void, @ViewBuilder content: () -> Content) {
    self.isStill = isStill
    self.done = done
    self.content = content()
  }

  var body: some View {
    TimelineView(.animation(paused: isStill)) { time in
      let left = 1 - (isStill ? 1 : Unfold.progress(after: since.map { time.date.timeIntervalSince($0) } ?? 0, step: 0))
      Unfold(progress: left) { content }
        .opacity(left)
        .modifier(CutBelow(isCut: true))
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .onAppear { if since == nil { since = Date() } }
    .task {
      try? await Task.sleep(nanoseconds: UInt64(Unfold.length(of: 1) * 1_000_000_000))
      done()
    }
  }
}

/// As much of something as has come out, from the top. The room it takes is the
/// room it shows, so what it is in grows with it.
struct Unfold: Layout {
  let progress: Double

  private static let each: TimeInterval = 0.22
  private static let apart: TimeInterval = 0.09

  static func length(of steps: Int) -> TimeInterval { each + apart * Double(max(steps - 1, 0)) }

  /// Fast to begin with, and slow to come to rest.
  static func progress(after elapsed: TimeInterval, step: Int) -> Double {
    let share = min(max((elapsed - apart * Double(step)) / each, 0), 1)
    return 1 - pow(1 - share, 3)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let size = whole(proposal, subviews)
    return CGSize(width: size.width, height: size.height * progress)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let size = whole(proposal, subviews)
    for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(size)) }
  }

  private func whole(_ proposal: ProposedViewSize, _ subviews: Subviews) -> CGSize {
    subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
  }
}

/// A weight as said where it can be orange: the orange is never all that
/// says it is more than the original.
enum SizeWords {
  static func said(_ size: String, isBigger: Bool) -> String { isBigger ? "\(size), bigger" : size }
}

/// The sentence under the name, white where the choice changes it. What the
/// tile beside it says too goes first where there is no room.
private struct ForesightLine: View {
  let seen: Foresight

  var body: some View {
    ViewThatFits(in: .horizontal) {
      Self.text(seen.parts)
      Self.text(seen.parts.filter { !$0.isSpare })
      Self.text(seen.parts.filter { !$0.isSpare }).font(.caption.monospacedDigit())
    }
  }

  private static func text(_ parts: [Foresight.Part]) -> Text {
    parts.reduce(Text(verbatim: "")) { $0 + Text(verbatim: $1.text).foregroundColor(ink($1.ink)) }
  }

  private static func ink(_ ink: Foresight.Ink) -> Color {
    switch ink {
    case .plain: return .secondary
    case .changed: return .primary
    case .bigger: return .heavier
    }
  }
}

/// The file's picture; over a choice, what it would do to it: what a crop
/// cuts away is dimmed, a smaller picture sits inside the size it was.
private struct ForesightPicture: View {
  let url: URL
  let size: CGSize
  let look: Foresight.Look
  let radius: CGFloat
  /// ponytail: a tenth of the size would be a dot; the sentence says how small.
  private static let smallest: CGFloat = 0.3

  var body: some View {
    ZStack { layer.id(look).transition(.opacity) }
      .frame(width: size.width, height: size.height)
      .accessibilityHidden(true)
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
  private var picture: some View { PreviewImage(url: url, maxPixels: 160) }

  @ViewBuilder
  private var layer: some View {
    switch look {
    case .same:
      picture.frame(width: size.width, height: size.height).clipShape(shape)
    case .cut(let kept):
      let box = CGRect(x: kept.minX * size.width, y: kept.minY * size.height, width: kept.width * size.width, height: kept.height * size.height)
      picture.frame(width: size.width, height: size.height)
        .overlay(Path { $0.addRect(CGRect(origin: .zero, size: size)); $0.addRect(box) }.fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true)))
        .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 1).frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY))
        .clipShape(shape)
    case .shrunk(let scale):
      let scale = max(scale, Self.smallest)
      ZStack {
        shape.strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
        picture.frame(width: size.width * scale, height: size.height * scale)
          .clipShape(RoundedRectangle(cornerRadius: radius * scale, style: .continuous))
      }
    }
  }
}
