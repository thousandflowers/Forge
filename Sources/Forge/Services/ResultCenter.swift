import Foundation
import SwiftUI

/// What was done without being asked, said once in a corner.
struct ResultCard: Identifiable {
  let id = UUID()
  let title: String
  let file: URL
  let before: Int64
  let after: Int64
  /// Said where nothing was made, in place of what it weighs.
  var note: String?
  /// Why it could not be done, where it went wrong: said in the failure
  /// colour, with the way to History.
  var failure: String?
  /// What was made is not the file in another form, and is not weighed against it.
  var isSomethingElse = false
  /// The row of History it is about, where there is one.
  var entry: UUID?
  /// The file it was made from, where it is another: a new extension is what
  /// was asked of it when no word was.
  var source: URL?
  /// What its name came to, a line for each thing there is to say.
  var lines: [String] = []
  /// The words of its name, each with what became of it.
  var words: [WordNote] = []
  /// What can be answered on it. A card that asks waits for its answer.
  var choices: [Choice] = []
  /// False where nothing was done: there is nothing to put back.
  var hasUndo = true
  /// Whether it could still be put back: asked before it is tried, and after
  /// it failed, to tell too late from gone wrong.
  var isPossible: @MainActor () -> Bool = { true }
  /// Whether it could be put back.
  let undo: @MainActor () -> Bool
  /// When the card has gone, whichever way it went.
  var gone: @MainActor () -> Void = {}

  /// A card that asks waits for its answer: it is never pushed out, and
  /// never goes by itself.
  var asks: Bool { !choices.isEmpty }

  /// What came of a conversion, and nothing to answer or read: the lines of
  /// a named one say its words again.
  var isOutcome: Bool { choices.isEmpty && (lines.isEmpty || !words.isEmpty) }

  /// Everything asked of it was done, and there is nothing more to say.
  var isAllDone: Bool { isOutcome && failure == nil && note == nil && words.allSatisfy(\.isDone) }

  /// One thing asked of a file, as it was typed, and whether it was done.
  struct Tag: Equatable {
    let text: String
    let isDone: Bool
    var reason: String?
  }

  /// What was asked of it: its words, with the sign in force; with none, a
  /// new extension.
  var tags: [Tag] {
    guard words.isEmpty else { return words.map { Tag(text: WordMark.word($0.word), isDone: $0.isDone, reason: $0.reason) } }
    let made = file.pathExtension
    guard let from = source?.pathExtension, !made.isEmpty, made.lowercased() != from.lowercased() else { return [] }
    return [Tag(text: ".\(made)", isDone: true)]
  }

  /// What was not done, each with why: its words, or the file itself where
  /// it went wrong or was left alone.
  var notDone: [Tag] {
    if let why = failure ?? note { return [Tag(text: title, isDone: false, reason: why)] }
    return tags.filter { !$0.isDone }
  }

  /// What VoiceOver says when it comes up: its name, and the one thing to know.
  var spoken: String {
    let weighed = isSomethingElse ? after.sizeText : "\(before.sizeText) to \(after.sizeText)"
    let detail = failure ?? note ?? lines.first ?? (hasUndo ? weighed : nil)
    return [title, detail].compactMap { $0 }.joined(separator: ", ")
  }

  struct Choice: Identifiable {
    let title: String
    let act: @MainActor () -> Void
    var id: String { title }
  }

  /// Only a saving is claimed: a JPEG made of a HEIC is often the heavier.
  static func percent(from before: Int64, to after: Int64) -> String? {
    share(from: before, to: after).map { "−\($0)%" }
  }

  /// The same saving, in words: `97% smaller`.
  static func smaller(from before: Int64, to after: Int64) -> String? {
    share(from: before, to: after).map { "\($0)% smaller" }
  }

  private static func share(from before: Int64, to after: Int64) -> Int? {
    guard before > 0, after > 0, after < before else { return nil }
    // Something is left of it.
    let share = min(Int((Double(before - after) / Double(before) * 100).rounded()), 99)
    return share > 0 ? share : nil
  }
}

@MainActor
final class ResultCenter: ObservableObject {
  /// More than this is a wall, not a notice.
  private static let most = 3
  private let linger: UInt64

  @Published private(set) var cards: [ResultCard] = []
  /// How they are shown, as Settings say. Every one, until told.
  @Published var style: AppSettings.ResultStyle = .corner
  /// Those on screen: one that was all done is not, where only the rest is
  /// asked for. It still goes, and is put back, like any other.
  var shown: [ResultCard] { cards.filter { style.shows($0) && !tucked.contains($0.id) } }
  /// Kept, out of sight: beside the file and in the notch a newer card took
  /// their place, and they were under the pointer or are the only way back.
  /// ⌘Z in Forge still reaches them, and they go in their time.
  @Published private(set) var tucked: Set<UUID> = []
  /// Those on screen in one place.
  func shown(in place: AppSettings.ResultStyle.Place) -> [ResultCard] { shown.filter { self.place(of: $0) == place } }
  /// Where the Finder cannot say where the file is, the card goes where this says.
  @Published var nearFileFallback: AppSettings.NearFileFallback = .corner
  /// Where a card meant for beside its file was put, decided as it came.
  private var spots: [UUID: AppSettings.NearFileSpot] = [:]
  /// Runs what is given once the notch is not busy saying that something is
  /// being converted: what that came to comes out of it after, not over it.
  var whenNotchIsFree: (@escaping @MainActor () -> Void) -> Void = { $0() }
  /// Whether the Finder is in front, and where it shows a file.
  var finderInFront: () -> Bool
  var findInFinder: (URL) -> NSRect?

  /// Where a card is drawn: beside its file only where it was found.
  func place(of card: ResultCard) -> AppSettings.ResultStyle.Place {
    let place = style.place(of: card)
    return place == .nearFile && spots[card.id] == .corner ? .corner : place
  }
  /// How many newer cards pushed out while these were up: said on one card,
  /// "+N more", that opens History. Counted again from nothing when the
  /// corner is empty.
  @Published private(set) var more = 0
  /// Why an undo that was tried went wrong, by card: the card says so.
  @Published private(set) var couldNotUndo: [UUID: String] = [:]
  /// Whether the last thing to happen was that one went.
  private(set) var isLeaving = false
  private var panel: ResultPanel?
  private var near: ResultNearFile?
  private var notch: ResultNotch?
  private let shows: Bool

  /// - Parameter linger: how long a card stays, in nanoseconds.
  init(shows: Bool = true, linger: UInt64 = 7_000_000_000) {
    self.shows = shows
    self.linger = linger
    // Shown nowhere, nothing is asked of the Finder: every file is found.
    finderInFront = shows ? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" } : { true }
    findInFinder = shows ? { FinderIcon.frame(named: $0.lastPathComponent) } : { _ in .zero }
  }

  /// One of the answers on a card that asks: the card goes, and it is done.
  func choose(_ title: String, on id: UUID) {
    guard let choice = cards.first(where: { $0.id == id })?.choices.first(where: { $0.title == title }) else { return }
    close(id)
    choice.act()
  }

  func show(_ card: ResultCard) {
    if card.hasUndo { remember(card) }
    cards.append(card)
    if style.shows(card), style.place(of: card) == .nearFile {
      spots[card.id] = nearFileFallback.spot(finderInFront: finderInFront(), icon: findInFinder(card.file))
    }
    makeRoom(for: card)
    isLeaving = false
    if shows, style.shows(card) { present(card) }
    // A question is not gone in seven seconds: it is answered, or closed.
    // What went wrong is given longer to be read.
    guard !card.asks else { return }
    countDown(card.id, from: card.failure == nil ? linger : linger * 2, afterLeaving: min(Self.afterLeaving, linger))
  }

  /// In the place it is drawn.
  private func present(_ card: ResultCard) {
    switch place(of: card) {
    case .corner:
      if panel == nil { panel = ResultPanel(center: self) }
      panel?.appear()
    case .nearFile:
      if near == nil { near = ResultNearFile(center: self) }
      near?.appear(at: spots[card.id] ?? .pointer)
    case .notch:
      if notch == nil { notch = ResultNotch(center: self) }
      notch?.appear()
    }
    ResultPanel.announce(card.spoken)
  }

  /// Beside the file and in the notch there is room for one, and the newer
  /// takes the older's place: the older goes, or is kept out of sight where
  /// it may not go yet. In the corner, past three the oldest that may
  /// go goes, and is counted: never one under the pointer, and never one that
  /// asks. One with no row in History that can still be put back goes last:
  /// its card is the only way back.
  private func makeRoom(for card: ResultCard) {
    guard style.shows(card) else { return }
    let place = place(of: card)
    guard place == .corner else {
      for older in shown(in: place) where older.id != card.id {
        guard mayGo(older) else { tuck(older.id); continue }
        close(older.id)
      }
      return
    }
    while shown(in: .corner).count > Self.most, let oldest = oldestThatMayGo {
      close(oldest.id)
      more += 1
    }
  }

  private var oldestThatMayGo: ResultCard? {
    let mayGo = shown(in: .corner).dropLast().filter { !held.contains($0.id) && !$0.asks }
    return mayGo.first { $0.entry != nil || !$0.hasUndo } ?? mayGo.first
  }

  /// Not under the pointer, and not the only way back: one with no row in
  /// History that can still be put back is put back only through its card.
  private func mayGo(_ card: ResultCard) -> Bool {
    !held.contains(card.id) && (card.entry != nil || !card.hasUndo)
  }

  /// Out of sight, it is no longer under the pointer: its time runs from now.
  private func tuck(_ id: UUID) {
    tucked.insert(id)
    held.remove(id)
  }

  func close(_ id: UUID) {
    held.remove(id)
    tucked.remove(id)
    left[id] = nil
    timers.removeValue(forKey: id)?.cancel()
    guard let card = cards.first(where: { $0.id == id }) else { return }
    isLeaving = true
    cards.removeAll { $0.id == id }
    if shown(in: .corner).isEmpty { more = 0 }
    // With no row in History it is put back only while its card is up: a
    // clipboard an hour later is somebody else's.
    if card.entry == nil { past.removeAll { $0.id == id } }
    undone.remove(id)
    tooLate.remove(id)
    couldNotUndo[id] = nil
    card.gone()
  }

  /// "+N more" was clicked: they are in History.
  func showMore() {
    more = 0
    open(nil)
  }

  /// The one under the pointer waits until the pointer has gone, and a
  /// moment more.
  var held: Set<UUID> = [] {
    didSet { oldValue.subtracting(held).forEach { left[$0] = DispatchTime.now().uptimeNanoseconds } }
  }

  /// When the pointer left each card.
  private var left: [UUID: UInt64] = [:]
  private var timers: [UUID: Task<Void, Never>] = [:]
  /// Long enough to come back to it, short enough for it to be gone.
  private static let afterLeaving: UInt64 = 5_000_000_000
  /// How often a card under the pointer looks whether it still is.
  private static let watching: UInt64 = 200_000_000

  // MARK: - Put back

  /// Long enough to be read: it says Undone, and then it goes.
  private static let farewell: UInt64 = 1_400_000_000
  /// ⌘Z goes back this far and no further.
  private static let remembered = 100
  /// Said where whoever tried did not say why.
  static let unknownReason = "it is not where it was, or has changed since."

  /// What can still be put back, the newest last, whether or not its card is
  /// still up: ⌘Z in Forge takes them one at a time.
  private var past: [ResultCard] = [] {
    didSet {
      if next != past.last?.entry { next = past.last?.entry }
      let name = past.last?.file.lastPathComponent
      if lastName != name { lastName = name }
    }
  }

  /// The file ⌘Z in Forge puts back next, card on screen or not: what the
  /// Edit menu names, and whether it can do anything at all.
  @Published private(set) var lastName: String?

  /// Those that were put back, for as long as their card says so.
  @Published private(set) var undone: Set<UUID> = []
  /// Those it was too late for.
  @Published private(set) var tooLate: Set<UUID> = []
  /// The row of History that ⌘Z in Forge would put back next.
  @Published private(set) var next: UUID?
  /// The card ⌘Z from the Finder would put back: the newest on screen that
  /// can still be. Never one closed, and never one that was never shown.
  var nextCard: UUID? {
    shown.last { card in !undone.contains(card.id) && past.contains { $0.id == card.id } && card.isPossible() }?.id
  }
  /// Whether one that ⌘Z would put back is on screen. Only then is the key
  /// taken from the Finder.
  var hasCardToUndo: Bool { nextCard != nil }
  /// A card was clicked: History, at its row where it has one.
  var open: @MainActor (UUID?) -> Void = { _ in }
  /// Whether a row's Undo in History is putting this row back right now: its
  /// card and the key wait rather than undo it a second time.
  var isBeingUndone: @MainActor (UUID) -> Bool = { _ in false }

  /// Done without a card, and put back by the key like the rest.
  func remember(_ card: ResultCard) {
    past.append(card)
    if past.count > Self.remembered { past.removeFirst(past.count - Self.remembered) }
  }

  /// Put back from somewhere else, its row in History: the card says so, and
  /// the key moves on to the one before.
  func wasUndone(entry: UUID) {
    past.removeAll { $0.entry == entry }
    cards.filter { $0.entry == entry }.forEach { bowOut($0.id) }
  }

  /// Putting back the one with this row went wrong: its card says why.
  /// - Returns: whether a card is up to say it.
  @discardableResult
  func undoFailed(entry: UUID, reason: String) -> Bool {
    let shown = cards.filter { $0.entry == entry && !undone.contains($0.id) }
    shown.forEach { couldNotUndo[$0.id] = reason }
    if shows, let card = shown.last { ResultPanel.announce("Couldn't undo \(card.title): \(reason)") }
    return !shown.isEmpty
  }

  /// By its own button, or by the key.
  @discardableResult
  func undo(_ id: UUID) -> Bool {
    guard let card = past.first(where: { $0.id == id }), card.entry.map(isBeingUndone) != true else { return false }
    couldNotUndo[id] = nil
    if card.isPossible(), card.undo() {
      past.removeAll { $0.id == id }
      bowOut(id)
      return true
    }
    // It could have been and was not: something went wrong, the card says
    // so, and the next press is for this one again.
    guard !card.isPossible() else {
      if cards.contains(where: { $0.id == id }), couldNotUndo[id] == nil { couldNotUndo[id] = Self.unknownReason }
      return false
    }
    past.removeAll { $0.id == id }
    if cards.contains(where: { $0.id == id }) { tooLate.insert(id) }
    return false
  }

  /// ⌘Z in Forge: the newest that can still be put back, passing over what
  /// cannot, whether or not its card is up.
  /// - Returns: whether anything was.
  @discardableResult
  func undoLast() -> Bool {
    while let card = past.last {
      if undo(card.id) { return true }
      // Still there: it went wrong, and the one before is not put back in
      // its place without a word.
      if past.last?.id == card.id { return false }
    }
    return false
  }

  /// ⌘Z from the Finder: the card it says it undoes, and nothing else.
  @discardableResult
  func undoShown() -> Bool {
    guard let id = nextCard else { return false }
    return undo(id)
  }

  /// It does not vanish under the hand: it says what happened to it first.
  private func bowOut(_ id: UUID) {
    guard let card = cards.first(where: { $0.id == id }), undone.insert(id).inserted else { return }
    if shows { ResultPanel.announce("Undone: \(card.title)") }
    countDown(id, from: Self.farewell, afterLeaving: min(Self.farewell, linger))
  }

  /// It goes after `wait`, unless the pointer is on it then; and once the
  /// pointer has left, after `afterLeaving` more.
  private func countDown(_ id: UUID, from wait: UInt64, afterLeaving: UInt64) {
    timers[id]?.cancel()
    timers[id] = Task { [weak self] in
      try? await Task.sleep(nanoseconds: wait)
      while !Task.isCancelled, let pause = self?.stays(id, afterLeaving: afterLeaving) {
        try? await Task.sleep(nanoseconds: pause)
      }
      guard !Task.isCancelled else { return }
      self?.close(id)
    }
  }

  /// How much longer it stays, or nil when it can go.
  private func stays(_ id: UUID, afterLeaving: UInt64) -> UInt64? {
    guard cards.contains(where: { $0.id == id }) else { return nil }
    if held.contains(id) { return Self.watching }
    guard let left = left[id] else { return nil }
    let since = DispatchTime.now().uptimeNanoseconds &- left
    return since < afterLeaving ? afterLeaving - since : nil
  }
}
