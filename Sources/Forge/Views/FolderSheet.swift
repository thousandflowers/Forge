import AppKit
import SwiftUI
import os

/// A folder dropped to be converted whole: what will happen to the files in
/// it, agreed to before anything is written, and then what did.
///
/// Laid out as `ConfirmationSheet` is - what, then yes or no - because it is
/// the same question asked of a folder: one line per kind of file and what it
/// is asked, never one per file.
struct FolderSheet: View {
  let dropped: AppModel.DroppedFolder
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss

  @State private var plan: FolderPlan?
  @State private var problem: String?
  @State private var outcome: FolderPlan.Outcome?
  @State private var isRunning = false
  @State private var finished = 0
  private let stopping = OSAllocatedUnfairLock(initialState: false)
  private static let mostLines = 8

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.title3.weight(.semibold))
        // On as many lines as it takes: on one, where the files went was cut off.
        Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)

      Divider()

      // As tall as what it says. A ScrollView shrank the sheet to a line and
      // a half; a long list is cut short instead, and says how much is left.
      groups.fixedSize(horizontal: false, vertical: true)

      Divider()

      HStack {
        if outcome != nil, let plan {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([plan.output]) }
          Spacer()
          Button("Done") { dismiss() }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
        } else if isRunning {
          Spacer()
          Button("Stop") { stopping.withLock { $0 = true } }
            .keyboardShortcut(.cancelAction)
        } else {
          Spacer()
          Button("Cancel", role: .cancel) { dismiss() }
            .keyboardShortcut(.cancelAction)
          if let plan, plan.toConvert > 0 {
            Button(plan.toConvert == 1 ? "Convert 1 file" : "Convert \(plan.toConvert) files") { start(plan) }
              .keyboardShortcut(.defaultAction)
              .buttonStyle(.borderedProminent)
          }
        }
      }
      .padding(16)
    }
    .frame(width: 520)
    .translucentSheet()
    .interactiveDismissDisabled(isRunning)
    // Done, Esc closes it as Return does: there is nothing left to stop.
    .onExitCommand(perform: outcome == nil ? nil : { dismiss() })
    .task { load() }
  }

  private var groups: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let problem {
        Label(problem, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(Color.heavier)
          .fixedSize(horizontal: false, vertical: true)
      } else if let plan {
        let all = FolderPlan.groups(of: outcome?.lines ?? plan.lines)
        ForEach(all.prefix(Self.mostLines), id: \.self) { group in
          Label {
            Text(group.text)
          } icon: {
            Image(systemName: icon(for: group)).foregroundStyle(isWarning(group) ? Color.heavier : .secondary)
          }
        }
        if all.count > Self.mostLines {
          let rest = all.dropFirst(Self.mostLines).reduce(0) { $0 + $1.count }
          Text("and \(rest) more file\(rest == 1 ? "" : "s")").foregroundStyle(.secondary)
        }
        // Why, for the files a size was asked of and not kept.
        ForEach((outcome?.reasons ?? []).prefix(Self.mostLines), id: \.self) { reason in
          Text(reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if isRunning {
          ProgressView(value: Double(finished), total: Double(max(plan.toConvert, 1)))
            .padding(.top, 6)
        }
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var title: String {
    let name = dropped.root.lastPathComponent
    if outcome != nil { return "\(name) is done" }
    return dropped.preset.map { "Convert \(name) with \($0.name)?" } ?? "Convert \(name)?"
  }

  private var subtitle: String {
    guard let plan else { return problem == nil ? "Looking at what is in it…" : "" }
    let into = "“\(plan.output.lastPathComponent)”"
    if let outcome {
      return outcome.done(into: into)
    }
    guard plan.toConvert > 0 else {
      return "Nothing in its name or its folders’ names asks for anything. Drop it on a preset, or name it for what it wants, like \(plan.root.lastPathComponent)\(WordMark.word("privacy"))."
    }
    let count = plan.items.count == 1 ? "1 file" : "\(plan.items.count) files"
    return "\(count), into \(into) beside it. The original is not touched."
  }

  private func icon(for group: FolderPlan.Group) -> String {
    if group.what == FolderPlan.copied { return "doc.on.doc" }
    if group.what.hasPrefix("→") { return "arrow.right.circle" }
    return group.what == "stopped" ? "stop.circle" : "exclamationmark.triangle"
  }

  /// What could not be done, in the warning colour; the rest is said plainly.
  private func isWarning(_ group: FolderPlan.Group) -> Bool {
    icon(for: group) == "exclamationmark.triangle"
  }

  private func load() {
    do {
      plan = try FolderPlan.make(dropped.root, preset: dropped.preset, presets: model.presets)
    } catch {
      problem = "\(dropped.root.lastPathComponent) could not be read: \(error.localizedDescription)"
    }
  }

  private func start(_ plan: FolderPlan) {
    isRunning = true
    let stopping = stopping
    Task {
      outcome = await model.convert(plan, presetId: dropped.preset?.id, origin: .convert, shouldContinue: { !stopping.withLock { $0 } }) {
        Task { @MainActor in finished += 1 }
      }
      isRunning = false
    }
  }
}
