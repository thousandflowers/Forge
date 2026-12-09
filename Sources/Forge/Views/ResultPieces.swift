import AppKit
import SwiftUI

/// What every way of showing a result is made of: the tags, the Undo, the
/// dark ground, and what a click and a right click do.
enum ResultInk {
  static let done = Color.green
  static let notDone = Color.orange
  static let undo = Color(nsColor: .systemBlue)
  /// What a card says once it is put back. At 0.6 the green and the orange
  /// read 3.5:1 on the dark ground over a white desktop; at 0.8, 5:1.
  static let undoneFade = 0.8
}

/// What was asked of a file: a check for each thing done, a cross for each
/// that was not, as it was typed.
struct ResultTags: View {
  let tags: [ResultCard.Tag]
  /// Why each that was not done was not, beside it.
  var saysWhy = false

  var body: some View {
    // Each with its why on a line of its own; without, side by side.
    let layout = saysWhy ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
    layout {
      ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Image(systemName: tag.isDone ? "checkmark" : "xmark").font(.caption.weight(.bold))
          Text(tag.text).font(.callout.weight(.semibold))
          if saysWhy, let reason = tag.reason {
            // In the ground's ink, not the tag's: the why is read, the tag is seen.
            Text(reason).font(.callout).foregroundStyle(Color.primary.opacity(0.75)).padding(.leading, 4)
          }
        }
        .foregroundStyle(tag.isDone ? ResultInk.done : ResultInk.notDone)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([tag.text, tag.isDone ? "done" : "not done", tag.reason].compactMap { $0 }.joined(separator: ", ")))
      }
    }
  }
}

/// Undo, or where putting it back stands.
struct UndoSlot: View {
  @ObservedObject var center: ResultCenter
  let card: ResultCard
  /// The arrow alone, where there is room for little.
  var isSmall = false

  var body: some View {
    if card.hasUndo, card.failure == nil {
      if center.undone.contains(card.id) {
        // Faded with the rest of the card: the ground's ink, not secondary's,
        // keeps it above 4.5:1.
        Text("Undone").font(.callout).foregroundStyle(Color.primary.opacity(0.75))
      } else if center.tooLate.contains(card.id) {
        Text("Too late to undo").font(.callout).foregroundStyle(.secondary)
      } else if let why = center.couldNotUndo[card.id] {
        Text("Couldn't undo").font(.callout).foregroundStyle(Color.failure).help(why)
      } else {
        Button { center.undo(card.id) } label: {
          if isSmall {
            Image(systemName: "arrow.uturn.backward").font(.callout.weight(.semibold)).frame(width: 18, height: 18)
          } else {
            Text("Undo").font(.callout.weight(.semibold))
          }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ResultInk.undo)
        .contentShape(Rectangle())
        .help("Undo")
        .accessibilityLabel(Text("Undo"))
      }
    }
  }
}

/// Dark whatever the Mac's appearance, as what floats over everything is,
/// and alike in all of them: a click is History, a right click the rest.
struct ResultGround<Ground: Shape>: ViewModifier {
  @ObservedObject var center: ResultCenter
  let card: ResultCard
  let shape: Ground
  /// The notch is black and casts no shadow; the rest float.
  var isNotch = false

  func body(content: Content) -> some View {
    content
      // What it says fades once it is put back; the ground stays as dark.
      .opacity(center.undone.contains(card.id) ? ResultInk.undoneFade : 1)
      .background(shape.fill(Color.black.opacity(isNotch ? 1 : 0.84)))
      .overlay(shape.stroke(Color.white.opacity(isNotch ? 0 : 0.1), lineWidth: 1))
      .background(isNotch ? nil : shape.fill(Color.black).blur(radius: 10).opacity(0.25).offset(y: 4))
      .environment(\.colorScheme, .dark)
      .contentShape(shape)
      .onTapGesture { center.open(card.entry) }
      .contextMenu { ResultMenu(card: card, open: { center.open(card.entry) }) }
      .onHover { inside in
        if inside { center.held.insert(card.id) } else { center.held.remove(card.id) }
      }
      .accessibilityElement(children: .contain)
      .accessibilityAction(named: Text("Show in History")) { center.open(card.entry) }
  }
}

/// The right click: where it is, what it opens with, and its row of History.
struct ResultMenu: View {
  let card: ResultCard
  let open: () -> Void

  var body: some View {
    let isThere = card.failure == nil && FileManager.default.fileExists(atPath: card.file.path)
    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([card.file]) }.disabled(!isThere)
    Button("Open") { NSWorkspace.shared.open(card.file) }.disabled(!isThere)
    Divider()
    Button("Show in History", action: open)
  }
}

/// The name of what was made, the words in it that were done in green and
/// those that were not crossed out.
struct ResultName: View {
  let card: ResultCard

  var body: some View {
    Text(Self.marked(card.title, card.tags))
      .font(.callout.weight(.semibold))
      .lineLimit(1)
      .truncationMode(.middle)
      .help(card.title)
      .accessibilityLabel(Text(card.title))
  }

  /// Each tag where it is in the name, the last time it is there: the name
  /// itself may hold the same letters before.
  static func marked(_ name: String, _ tags: [ResultCard.Tag]) -> AttributedString {
    var text = AttributedString(name)
    for tag in tags {
      guard let range = text.range(of: tag.text, options: [.backwards, .caseInsensitive]) else { continue }
      text[range].foregroundColor = tag.isDone ? ResultInk.done : ResultInk.notDone
      if !tag.isDone { text[range].strikethroughStyle = .single }
    }
    return text
  }
}

/// One card in the corner: a line with the name and Undo, or, where only
/// what was not done is asked for, a line for each thing that was not.
/// A question or something to read has the room it needs under its name.
struct ResultLine: View {
  @ObservedObject var center: ResultCenter
  let card: ResultCard

  private static let radius: CGFloat = 14
  private static let widest: CGFloat = 392

  private static let padding = EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)

  /// As wide as it says, up to the corner's width; a question as wide as that.
  var body: some View {
    content
      .frame(width: card.isOutcome ? nil : Self.widest - Self.padding.leading - Self.padding.trailing, alignment: .leading)
      .padding(Self.padding)
      .modifier(ResultGround(center: center, card: card, shape: RoundedRectangle(cornerRadius: Self.radius, style: .continuous)))
      .frame(maxWidth: Self.widest, alignment: .trailing)
  }

  @ViewBuilder private var content: some View {
    if !card.isOutcome {
      VStack(alignment: .leading, spacing: 8) {
        header
        asked
      }
    } else if center.style == .whenNotDone {
      ResultTags(tags: card.notDone, saysWhy: true)
    } else if let failure = card.failure {
      ResultTags(tags: [.init(text: card.title, isDone: false, reason: failure)], saysWhy: true)
    } else {
      HStack(spacing: 10) {
        header
        UndoSlot(center: center, card: card).padding(.leading, 8)
      }
    }
  }

  private var header: some View {
    HStack(spacing: 8) {
      PreviewImage(url: card.file, maxPixels: 64)
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .onDrag { card.failure == nil ? NSItemProvider(object: card.file as NSURL) : NSItemProvider() }
      if card.note != nil {
        ResultTags(tags: card.notDone, saysWhy: true)
      } else {
        ResultName(card: card)
      }
    }
  }

  /// What is asked about it, and what can be answered.
  private var asked: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(card.lines, id: \.self) { line in
        Text(line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if !card.choices.isEmpty {
        HStack(spacing: 6) {
          ForEach(card.choices) { choice in
            Button(choice.title) { center.choose(choice.title, on: card.id) }.controlSize(.small)
          }
        }
      }
    }
  }
}
