import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One moment of History, said in one sentence: the time, who did it, what
/// became of what, and a grey line under it. At rest the results sit on the
/// right; under the pointer they give way to what can be done.
struct HistoryMoment: View {
  @EnvironmentObject private var model: AppModel
  let run: HistoryRun
  let isOpen: Bool
  let toggle: () -> Void

  @State private var isHovered = false
  /// Each file's weight, looked up on the disk away from the main thread.
  @State private var weighed: [UUID: Recent] = [:]

  private static let square: CGFloat = 26

  var body: some View {
    let said = run.sentence(before: before, after: after)
    HStack(alignment: .top, spacing: 14) {
      Text(HistoryDay.time(of: run.newest.timestamp))
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
        .frame(width: 66, alignment: .leading).padding(.top, 5)
      originSquare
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
      ZStack(alignment: .topTrailing) {
        HistoryThumbs(entries: run.entries, failed: run.entries.allSatisfy { $0.status != .completed })
          .opacity(isHovered ? 0 : (run.isUndone ? 0.35 : 1))
        actions.opacity(isHovered ? 1 : 0).allowsHitTesting(isHovered)
      }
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
  /// where nothing was made.
  private var actions: some View {
    HStack(spacing: 8) {
      if run.isUndone {
        if run.newest.isRepeatable { Pill(symbol: "arrow.clockwise", title: "Run again") { model.rerun(run.entries) } }
      } else if run.entries.contains(where: Undo.isPossible) {
        Pill(symbol: "arrow.uturn.backward", title: "Undo") { run.entries.filter(Undo.isPossible).forEach { model.undo($0) } }
      }
      Pill(symbol: "folder", title: "Show") { NSWorkspace.shared.activateFileViewerSelecting(HistoryThumbs.shown(run.entries)) }
    }
  }

  /// The files, each on a line of its own under the sentence.
  private var files: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(run.entries.reversed()) { entry in
        HStack(spacing: 10) {
          HistoryThumb(entry: entry, height: 22).frame(width: 30, alignment: .leading)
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

/// What was made, a few of them, overlapping.
private struct HistoryThumbs: View {
  let entries: [ProcessingHistory]
  /// Nothing was made: the original stands there, with the dot.
  let failed: Bool

  private static let size: CGFloat = 30
  private static let most = 3

  var body: some View {
    let shown = Array(entries.prefix(Self.most))
    ZStack(alignment: .leading) {
      ForEach(Array(shown.enumerated()).reversed(), id: \.element.id) { index, entry in
        HistoryThumb(entry: entry, height: Self.size).offset(x: CGFloat(index) * Self.size * 0.45)
      }
    }
    .frame(width: Self.size * 1.3 + CGFloat(max(0, shown.count - 1)) * Self.size * 0.45, alignment: .leading)
    .overlay(alignment: .bottomTrailing) { if failed { NotDoneDot().offset(x: 2, y: 2) } }
  }

  /// What there is to show in the Finder: what was made, or the originals.
  static func shown(_ entries: [ProcessingHistory]) -> [URL] {
    entries.map(HistoryThumb.result).filter { FileManager.default.fileExists(atPath: $0.path) }
  }
}

/// A file in History as a picture: what was made, or the original where
/// nothing made is left.
struct HistoryThumb: View {
  let entry: ProcessingHistory
  let height: CGFloat

  var body: some View {
    PreviewImage(url: Self.result(entry), maxPixels: Int(height * 4))
      .frame(width: height * 1.3, height: height)
      .clipShape(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: height * 0.2, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
      .accessibilityHidden(true)
  }

  /// What was made and is still there, or the original.
  static func result(_ entry: ProcessingHistory) -> URL {
    guard !entry.isUndone else { return entry.fileURL }
    return entry.outputs.first { FileManager.default.fileExists(atPath: $0.path) } ?? entry.fileURL
  }
}
