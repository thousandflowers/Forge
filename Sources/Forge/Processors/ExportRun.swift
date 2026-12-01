import AVFoundation
import os

/// An export that can be stopped at any moment, the one before it starts
/// included.
///
/// `AVAssetExportSession` raises an exception - not an error: the kind that
/// closes the program - when it is started after `cancelExport()` has been
/// called on it. Stop pressed in the instant a film began did exactly that,
/// and Forge was gone. So stopping is remembered here, and an export that was
/// stopped before it began is simply not begun.
///
/// Reading `progress` and cancelling from another task is what an export
/// session is for, but the class itself predates `Sendable`.
final class ExportRun: @unchecked Sendable {
  let session: AVAssetExportSession
  private let state = OSAllocatedUnfairLock(initialState: (began: false, stopped: false))

  init(_ session: AVAssetExportSession) { self.session = session }

  /// Run the export to its end, or not at all where it was stopped first.
  func export() async {
    let goes = state.withLock { state -> Bool in
      guard !state.stopped else { return false }
      state.began = true
      return true
    }
    guard goes else { return }
    await session.export()
  }

  /// Stop it. Before it began, that is a note to self. Once it has, the
  /// session is told - but only when it has really started: between "began"
  /// above and the session's own start there is a moment in which telling it
  /// is the same mistake, so it is told as soon as it says it is under way.
  func stop() {
    let began = state.withLock { state -> Bool in
      state.stopped = true
      return state.began
    }
    guard began else { return }
    let session = session
    Task.detached {
      for _ in 0..<Self.looks {
        if session.status != .unknown {
          session.cancelExport()
          return
        }
        try? await Task.sleep(nanoseconds: Self.pause)
      }
    }
  }

  /// Whether it was stopped, which a session that never began cannot say.
  var wasStopped: Bool { state.withLock(\.stopped) }

  /// A second in all, in steps too short to notice.
  private static let looks = 200
  private static let pause: UInt64 = 5_000_000
}
