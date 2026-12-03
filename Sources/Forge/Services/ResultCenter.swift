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
  /// What was made is not the file in another form, and is not weighed against it.
  var isSomethingElse = false
  /// The row of History it is about, where there is one.
  var entry: UUID?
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

  struct Choice: Identifiable {
    let title: String
    let act: @MainActor () -> Void
    var id: String { title }
  }

  /// Only a saving is claimed: a JPEG made of a HEIC is often the heavier.
  static func percent(from before: Int64, to after: Int64) -> String? {
    guard before > 0, after > 0, after < before else { return nil }
    // Something is left of it.
    let share = min(Int((Double(before - after) / Double(before) * 100).rounded()), 99)
    return share > 0 ? "−\(share)%" : nil
  }
}

@MainActor
final class ResultCenter: ObservableObject {
  /// More than this is a wall, not a notice.
  private static let most = 3
  private let linger: UInt64

  @Published private(set) var cards: [ResultCard] = []
  /// Whether the last thing to happen was that one went.
  private(set) var isLeaving = false
  private var panel: ResultPanel?
  private let shows: Bool

  /// - Parameter linger: how long a card stays, in nanoseconds.
  init(shows: Bool = true, linger: UInt64 = 7_000_000_000) {
    self.shows = shows
    self.linger = linger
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
    cards.dropLast(Self.most).forEach { close($0.id) }
    isLeaving = false
    if shows {
      if panel == nil { panel = ResultPanel(center: self) }
      panel?.appear()
    }
    // A question is not gone in seven seconds: it is answered, or closed.
    if card.choices.isEmpty { leave(card.id) }
  }

  func close(_ id: UUID) {
    held.remove(id)
    guard let card = cards.first(where: { $0.id == id }) else { return }
    isLeaving = true
    cards.removeAll { $0.id == id }
    // With no row in History it is put back only while its card is up: a
    // clipboard an hour later is somebody else's.
    if card.entry == nil { past.removeAll { $0.id == id } }
    undone.remove(id)
    tooLate.remove(id)
    card.gone()
  }

  /// The one under the pointer waits until the pointer has gone.
  var held: Set<UUID> = []

  // MARK: - Put back

  /// Long enough to be read: it says Undone, and then it goes.
  private static let farewell: UInt64 = 1_400_000_000
  /// ⌘Z goes back this far and no further.
  private static let remembered = 100

  /// What can still be put back, the newest last, whether or not its card is
  /// still up: ⌘Z takes them one at a time.
  private var past: [ResultCard] = [] {
    didSet { if next != past.last?.entry { next = past.last?.entry } }
  }

  /// Those that were put back, for as long as their card says so.
  @Published private(set) var undone: Set<UUID> = []
  /// Those it was too late for.
  @Published private(set) var tooLate: Set<UUID> = []
  /// The row of History that ⌘Z would put back next.
  @Published private(set) var next: UUID?
  /// The card that ⌘Z would put back next.
  var nextCard: UUID? { past.last?.id }
  /// Whether one that ⌘Z would put back is on screen. Only then is the key
  /// taken from the Finder.
  var hasCardToUndo: Bool { cards.contains { card in card.isPossible() && past.contains { $0.id == card.id } } }
  /// A card was clicked.
  var open: @MainActor () -> Void = {}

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

  /// By its own button, or by the key.
  @discardableResult
  func undo(_ id: UUID) -> Bool {
    guard let card = past.first(where: { $0.id == id }) else { return false }
    if card.isPossible(), card.undo() {
      past.removeAll { $0.id == id }
      bowOut(id)
      return true
    }
    // It could have been and was not: something went wrong, whoever tried
    // has said so, and the next press is for this one again.
    guard !card.isPossible() else { return false }
    past.removeAll { $0.id == id }
    if cards.contains(where: { $0.id == id }) { tooLate.insert(id) }
    return false
  }

  /// ⌘Z: the newest that can still be put back, passing over what cannot.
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

  /// It does not vanish under the hand: it says what happened to it first.
  private func bowOut(_ id: UUID) {
    guard cards.contains(where: { $0.id == id }), undone.insert(id).inserted else { return }
    Task { [weak self] in
      try? await Task.sleep(nanoseconds: Self.farewell)
      self?.close(id)
    }
  }

  private func leave(_ id: UUID) {
    Task { [weak self] in
      repeat { try? await Task.sleep(nanoseconds: self?.linger ?? 0) } while self?.held.contains(id) == true
      self?.close(id)
    }
  }
}
