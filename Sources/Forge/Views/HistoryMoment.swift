import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One moment of History, said in one sentence: the time, who did it, what
/// was made, then what became of what and a grey line under it. Under the
/// pointer, on the right, what can be done; at rest, nothing there.
struct HistoryMoment: View {
  @EnvironmentObject private var model: AppModel
  let run: HistoryRun
  let isOpen: Bool
  /// Its Undo is putting it back.
  let isUndoing: Bool
  let toggle: () -> Void

  @State private var isHovered = false
  /// The deck of pictures opened under the pointer: the row comes forward,
  /// so that a row of cards floats over the rows beside it.
  @State private var isDeckOpen = false
  /// Each file as it is on the disk now: its weight, its picture, whether it
  /// can be put back. Looked up away from the main thread, never in `body`.
  @State private var weighed: [UUID: Recent] = [:]
  /// The sentence, worked out with the weights rather than at every redraw.
  @State private var sentence: HistorySentence?

  private static let square: CGFloat = 26
  /// From the edge of History to the times, the day's title and the tiles.
  static let edge: CGFloat = 14
  /// Above and below each row: room to breathe, inside its hover ground.
  static let air: CGFloat = 12
  /// Past this the weight has a column of its own at the far end.
  private static let wide: CGFloat = 620
  @State private var width: CGFloat = 0

  var body: some View {
    let said = sentence ?? run.sentence(before: nil, after: nil)
    HStack(alignment: .top, spacing: 18) {
      Text(HistoryDay.time(of: run.newest.timestamp))
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
        .frame(width: 66, alignment: .leading).padding(.top, 5)
      originSquare.padding(.top, 2)
      HistoryDeck(
        pictures: run.entries.compactMap { weighed[$0.id]?.picture }, failed: run.entries.allSatisfy { $0.status != .completed },
        style: model.settings.historyPictures, isOpen: $isDeckOpen
      )
      .opacity(run.isUndone ? 0.35 : 1)
      .zIndex(1)
      VStack(alignment: .leading, spacing: 4) {
        (Text(said.subject).fontWeight(.semibold) + Text(said.rest))
          .font(.system(size: 14))
          .foregroundStyle(run.isUndone ? .secondary : .primary)
          .fixedSize(horizontal: false, vertical: true)
        Text(isWide ? said.about : said.line).font(.system(size: 12)).foregroundStyle(.secondary)
        ForEach(said.problems, id: \.self) { ProblemLine(text: $0).padding(.top, 4) }
        if isOpen { files }
      }
      Spacer(minLength: 12)
      actions.opacity(isHovered ? 1 : 0).allowsHitTesting(isHovered)
      if isWide, let weight = said.weight {
        Text(weight)
          .font(.system(size: 12.5).monospacedDigit()).foregroundStyle(.secondary)
          .frame(minWidth: 130, alignment: .trailing).padding(.top, 2)
      }
    }
    .padding(.horizontal, Self.edge).padding(.vertical, Self.air)
    .background(GeometryReader { box in Color.clear.onAppear { width = box.size.width }.onChange(of: box.size.width) { width = $0 } })
    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(isHovered ? Surface.fill : .clear))
    .contentShape(Rectangle())
    .onTapGesture { if run.isTogether { toggle() } }
    .onHover { isHovered = $0 }
    .contextMenu { HistoryMenu(entries: run.entries) }
    .accessibilityElement(children: .combine)
    .accessibilityHint(run.isTogether ? Text(isOpen ? "Hides the files" : "Shows the files") : Text(""))
    .task(id: run.entries.map { "\($0.id)\($0.undoneAt?.timeIntervalSince1970 ?? 0)" }) {
      let entries = run.entries
      weighed = await Task.detached(priority: .utility) {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.id, Recent($0)) })
      }.value
      sentence = run.sentence(before: before, after: after)
    }
    .zIndex(isDeckOpen ? 1 : 0)
  }

  private var isWide: Bool { width >= Self.wide }

  /// Who did it, in a grey square. Nothing where it was not written down.
  @ViewBuilder
  private var originSquare: some View {
    if let origin = run.newest.origin {
      RoundedRectangle(cornerRadius: Self.square * 0.27, style: .continuous)
        .fill(Color.primary.opacity(0.1))
        .frame(width: Self.square, height: Self.square)
        .overlay(Image(systemName: origin.symbol).font(.system(size: Self.square * 0.46, weight: .medium)).foregroundStyle(.secondary))
        .opacity(run.isUndone ? 0.45 : 1)
        .help(origin.said.prefix(1).uppercased() + origin.said.dropFirst())
        .accessibilityHidden(true)
    } else {
      Color.clear.frame(width: Self.square, height: Self.square)
    }
  }

  /// What they all weighed before, where every one of them can still be weighed.
  private var before: Int64? {
    let all = run.entries.filter { $0.status == .completed }.map { weighed[$0.id]?.before }
    return all.isEmpty || all.contains(where: { $0 == nil }) ? nil : all.compactMap { $0 }.reduce(0, +)
  }

  /// What they weigh now, those still there.
  private var after: Int64? {
    let all = run.entries.compactMap { weighed[$0.id]?.after }
    return all.isEmpty ? nil : all.reduce(0, +)
  }

  /// Under the pointer: Undo and Show; once undone, Redo where all it took
  /// away can come back, else Run again; Show alone where nothing was made.
  /// Being put back or brought back, it says so.
  private var actions: some View {
    let undoable = run.entries.filter { weighed[$0.id]?.canUndo == true }
    let redoable = run.entries.filter { weighed[$0.id]?.canRedo == true }
    return HStack(spacing: 8) {
      if isUndoing {
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text(run.isUndone ? "Redoing…" : "Undoing…") }
          .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(height: 26)
      } else if run.isUndone {
        // Run again stays in the row's menu.
        if !redoable.isEmpty {
          Pill(symbol: "arrow.uturn.forward", title: "Redo") { model.redo(redoable) }
        } else if run.canRunAgain {
          Pill(symbol: "arrow.clockwise", title: "Run again") { model.runAgain(run.entries) }
        }
      } else if !undoable.isEmpty {
        Pill(symbol: "arrow.uturn.backward", title: "Undo") { model.undo(undoable) }
      }
      Pill(symbol: "folder", title: "Show") {
        NSWorkspace.shared.activateFileViewerSelecting(run.entries.compactMap { weighed[$0.id]?.picture })
      }
    }
  }

  /// The files, each on a line of its own under the sentence; the weights
  /// in a column right after the names, not across the row.
  private var files: some View {
    SwiftUI.Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 0) {
      ForEach(run.entries.reversed()) { entry in
        GridRow {
          Group { if let picture = weighed[entry.id]?.picture { HistoryThumb(url: picture, height: 22) } }
            .frame(width: 30, alignment: .leading)
          HStack(spacing: 6) {
            Text(HistoryRun.name(of: entry)).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
            if HistoryRun.hasProblem(entry) { NotDoneDot() }
          }
          Text(HistoryRun.weight(before: weighed[entry.id]?.before, after: weighed[entry.id]?.after) ?? "")
            .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(height: 36)
        .contentShape(Rectangle())
        .contextMenu { HistoryMenu(entries: [entry]) }
      }
    }
    .padding(.top, 8)
  }
}

/// A sentence beside an orange dot: something that was not done.
struct ProblemLine: View {
  let text: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 7) {
      NotDoneDot().offset(y: -1)
      Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// The small orange dot beside what was not all done.
struct NotDoneDot: View {
  var body: some View {
    Circle().fill(ResultInk.notDone).frame(width: 6, height: 6).accessibilityLabel(Text("Something wasn’t done"))
  }
}

/// A rounded button with a symbol and a word: History's rows and tiles.
struct Pill: View {
  let symbol: String
  let title: String
  var tint: Color? = nil
  let action: () -> Void

  static let height: CGFloat = 26

  var body: some View {
    Button(action: action) {
      Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(tint ?? .primary) }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10).frame(height: Self.height)
        .background(Capsule().fill(Color.primary.opacity(0.1)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}

/// A file in History as a picture.
struct HistoryThumb: View {
  let url: URL
  let height: CGFloat
  /// How much bigger it is ever shown: a deck opened in a row.
  var grows: CGFloat = 1

  private static let aspect: CGFloat = 1.3

  /// Its longest side, at the largest it is shown, on a Retina screen.
  static func pixels(height: CGFloat, grows: CGFloat) -> Int { Int((height * aspect * grows * 2).rounded(.up)) }

  var body: some View {
    PreviewImage(url: url, maxPixels: Self.pixels(height: height, grows: grows))
      .frame(width: height * Self.aspect, height: height)
      .clipShape(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
      .accessibilityHidden(true)
  }
}
