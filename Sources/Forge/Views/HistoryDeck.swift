import SwiftUI

/// A row's pictures as a deck of cards, in a column of its own. At rest a
/// little crooked, "+N" where there are more; under the pointer, on the deck
/// itself, opened as a fan in its column or in a row floating over the
/// sentence. One picture stands straight; none leaves the column empty.
struct HistoryDeck: View {
  /// The newest first: it is the top card.
  let pictures: [URL]
  /// Nothing was made: the original stands there, with the dot.
  let failed: Bool
  let style: HistoryPictures
  @Binding var isOpen: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let height: CGFloat = 44

  var body: some View {
    let deck = Deck(pictures: pictures.count)
    // Bottom first: the newest is drawn last, on top.
    let shown = Array(pictures.prefix(Deck.most).reversed())
    ZStack {
      if Deck.moves(reduceMotion: reduceMotion) {
        cards(shown, deck: deck, posed: isOpen ? deck.open(style) : deck.rest, isOpen: isOpen)
      } else if isOpen {
        // Still, one fades into the other; the open one is built only while open.
        cards(shown, deck: deck, posed: deck.open(style), isOpen: true).transition(.opacity)
      } else {
        cards(shown, deck: deck, posed: deck.rest, isOpen: false).transition(.opacity)
      }
    }
    .frame(width: Deck.column, height: Self.height)
    .contentShape(Rectangle())
    .onHover { pointing in
      guard deck.opens else { return }
      withAnimation(Deck.animation(reduceMotion: reduceMotion)) { isOpen = pointing }
    }
    .accessibilityHidden(true)
  }

  private func cards(_ shown: [URL], deck: Deck, posed poses: [CardPose], isOpen: Bool) -> some View {
    ZStack {
      if isOpen, style == .row {
        let ground = deck.backdrop
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(Color(nsColor: .windowBackgroundColor))
          // Raised: a shade lighter than the window it floats over.
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
          .frame(width: ground.width, height: ground.height)
          .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
          .offset(x: ground.x, y: ground.y)
          .transition(.opacity)
      }
      ForEach(Array(zip(shown, poses).enumerated()), id: \.offset) { _, card in
        HistoryThumb(url: card.0, height: Deck.card.height, grows: Deck.rowScale)
          .shadow(color: .black.opacity(deck.opens ? 0.35 : 0), radius: 2, y: 1)
          .scaleEffect(card.1.scale)
          .rotationEffect(.degrees(card.1.rotation), anchor: .bottom)
          .offset(x: card.1.x, y: card.1.y)
      }
      if deck.extra > 0 {
        if isOpen, style == .row {
          more(deck.extra, size: 12).frame(width: Deck.card.width, height: Deck.card.height)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.1)))
            .scaleEffect(deck.chip.scale).offset(x: deck.chip.x, y: deck.chip.y)
        } else if !isOpen {
          more(deck.extra, size: 9).padding(.horizontal, 4).frame(height: 14)
            .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15)))
            .offset(x: Deck.card.width / 2, y: Deck.card.height / 2)
        }
      }
    }
    .overlay(alignment: .center) {
      if failed, !isOpen { NotDoneDot().offset(x: Deck.card.width / 2, y: Deck.card.height / 2) }
    }
  }

  private func more(_ count: Int, size: CGFloat) -> some View {
    Text("+\(count)").font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundStyle(.secondary)
  }
}
