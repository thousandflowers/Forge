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
  let toggle: () -> Void

  @State private var isHovered = false
  /// Each file as it is on the disk now: its weight, its picture, whether it
  /// can be put back. Looked up away from the main thread, never in `body`.
  @State private var weighed: [UUID: Recent] = [:]

  private static let square: CGFloat = 26

  var body: some View {
    let said = run.sentence(before: before, after: after)
    HStack(alignment: .top, spacing: 14) {
      Text(HistoryDay.time(of: run.newest.timestamp))
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
        .frame(width: 66, alignment: .leading).padding(.top, 5)
      originSquare.padding(.top, 2)
      HistoryThumbs(pictures: run.entries.compactMap { weighed[$0.id]?.picture }, failed: run.entries.allSatisfy { $0.status != .completed })
        .frame(width: HistoryThumbs.column, alignment: .leading)
        .opacity(run.isUndone ? 0.35 : 1)
      VStack(alignment: .leading, spacing: 4) {
        (Text(said.subject).fontWeight(.semibold) + Text(said.rest))
          .font(.system(size: 14))
          .foregroundStyle(run.isUndone ? .secondary : .primary)
          .fixedSize(horizontal: false, vertical: true)
        Text(said.line).font(.system(size: 12)).foregroundStyle(.secondary)
        ForEach(said.problems, id: \.self) { ProblemLine(text: $0).padding(.top, 4) }
        if isOpen { files }
      }
      Spacer(minLength: 12)
      actions.opacity(isHovered ? 1 : 0).allowsHitTesting(isHovered)
    }
    .padding(14)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isHovered ? Color.primary.opacity(0.05) : .clear))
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
    }
  }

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

  /// Under the pointer: Undo and Show, Run again once undone, Show alone
  /// where nothing was made. Being put back, it says so.
  private var actions: some View {
    let undoable = run.entries.filter { weighed[$0.id]?.canUndo == true }
    return HStack(spacing: 8) {
      if run.entries.contains(where: { model.undoing.contains($0.id) }) {
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Undoing…") }
          .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(height: 26)
      } else if run.isUndone {
        if run.canRunAgain { Pill(symbol: "arrow.clockwise", title: "Run again") { model.runAgain(run.entries) } }
      } else if !undoable.isEmpty {
        Pill(symbol: "arrow.uturn.backward", title: "Undo") { model.undo(undoable) }
      }
      Pill(symbol: "folder", title: "Show") {
        NSWorkspace.shared.activateFileViewerSelecting(run.entries.compactMap { weighed[$0.id]?.picture })
      }
    }
  }

  /// The files, each on a line of its own under the sentence.
  private var files: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(run.entries.reversed()) { entry in
        HStack(spacing: 10) {
          Group { if let picture = weighed[entry.id]?.picture { HistoryThumb(url: picture, height: 22) } }
            .frame(width: 30, alignment: .leading)
          Text(HistoryRun.name(of: entry)).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
          if HistoryRun.hasProblem(entry) { NotDoneDot() }
          Spacer(minLength: 8)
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
private struct ProblemLine: View {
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

/// A rounded button with a symbol and a word.
private struct Pill: View {
  let symbol: String
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10).frame(height: 26)
        .background(Capsule().fill(Color.primary.opacity(0.1)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}

/// What was made, a few of them, overlapping: only files that are there.
private struct HistoryThumbs: View {
  let pictures: [URL]
  /// Nothing was made: the original stands there, with the dot.
  let failed: Bool

  private static let size: CGFloat = 30
  private static let most = 3
  /// Room for the most there can be, kept with none, so that every row's
  /// sentence starts at the same place.
  static let column = size * 1.3 + CGFloat(most - 1) * size * 0.45

  var body: some View {
    let shown = Array(pictures.prefix(Self.most))
    if !shown.isEmpty {
      ZStack(alignment: .leading) {
        ForEach(Array(shown.enumerated()).reversed(), id: \.offset) { index, picture in
          HistoryThumb(url: picture, height: Self.size).offset(x: CGFloat(index) * Self.size * 0.45)
        }
      }
      .frame(width: Self.size * 1.3 + CGFloat(shown.count - 1) * Self.size * 0.45, alignment: .leading)
      .overlay(alignment: .bottomTrailing) { if failed { NotDoneDot().offset(x: 2, y: 2) } }
    } else {
      // Something, or the column it is framed in collapses and the sentence moves left.
      Color.clear.frame(height: Self.size)
    }
  }
}

/// A file in History as a picture.
struct HistoryThumb: View {
  let url: URL
  let height: CGFloat

  var body: some View {
    PreviewImage(url: url, maxPixels: Int(height * 4))
      .frame(width: height * 1.3, height: height)
      .clipShape(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
      .accessibilityHidden(true)
  }
}
