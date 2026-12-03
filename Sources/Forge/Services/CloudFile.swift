import Foundation

/// A file kept in iCloud whose bytes are not on this Mac yet.
///
/// macOS downloads such a file when something opens it, and with a connection
/// that is all there is to it. Without one the open waits on a download that
/// is not coming. So a file that is away is asked for and waited for a
/// measured time, and what is waiting is said. Nothing here goes over the
/// network itself: iCloud is asked, through macOS, for the user's own file.
struct Cloud: Sendable {
  /// Whether it is kept in iCloud and is not here.
  var isAway: @Sendable (URL) -> Bool
  /// Ask for it to be downloaded.
  var fetch: @Sendable (URL) throws -> Void
  /// What iCloud says went wrong with the download, where it says.
  var failure: @Sendable (URL) -> String?

  /// Between one look and the next.
  var step: Duration = .seconds(1)
  /// As long as a file is waited for before anything is said: with a
  /// connection a photo is here in a few seconds.
  var quiet: Duration = .seconds(10)
  /// As long as one conversion waits before it gives up.
  var patience: Duration = .seconds(60)
  /// Between one asking and the next, for a file still waited for.
  var retry: Duration = .seconds(30)
  /// After this a file is no longer waited for: a day.
  var longest: Duration = .seconds(86_400)

  static let real = Cloud(
    isAway: { url in
      // A new URL each time: one that was asked before answers from memory.
      let fresh = URL(fileURLWithPath: url.path)
      let values = try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
      return values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded
    },
    fetch: { try FileManager.default.startDownloadingUbiquitousItem(at: $0) },
    failure: { url in
      let fresh = URL(fileURLWithPath: url.path)
      return (try? fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey]))?.ubiquitousItemDownloadingError?.localizedDescription
    }
  )

  enum Wait: Equatable {
    case here
    /// Still not here when the time was up, with what iCloud said, if anything.
    case away(String?)
    /// No longer where it was: renamed, moved or deleted meanwhile.
    case gone
  }

  static let waiting = "Waiting for iCloud. It will be converted when it is downloaded."

  static func couldNot(_ name: String, _ why: String?) -> String {
    ["Could not download “\(name)” from iCloud.", why].compactMap { $0 }.joined(separator: " ")
  }

  static func gaveUp(_ name: String) -> String { "Stopped waiting for “\(name)” from iCloud." }

  /// Said with the first of several that are waited for at once.
  static func more(_ count: Int) -> String { count == 1 ? "So will 1 more file." : "So will \(count) more files." }

  /// Asks for a file that is away and waits for it, no longer than that.
  func bring(_ url: URL, within time: Duration) async -> Wait {
    guard isAway(url) else { return .here }
    var refused: String?
    do { try fetch(url) } catch { refused = error.localizedDescription }
    let end = ContinuousClock.now + time
    while ContinuousClock.now < end {
      try? await Task.sleep(for: step)
      guard FileManager.default.fileExists(atPath: url.path) else { return .gone }
      if !isAway(url) { return .here }
      if Task.isCancelled { break }
    }
    return .away(failure(url) ?? refused)
  }

  /// The same, for a conversion: it goes on when the file is here, and is
  /// told in a sentence when it is not. Stopped while it waits, it was
  /// stopped, and that is not a download that failed.
  func bringOrSay(_ url: URL) async throws {
    let wait = await bring(url, within: patience)
    try Task.checkCancellation()
    if case .away(let why) = wait { throw ProcessingError.conversionFailed(reason: Self.couldNot(url.lastPathComponent, why)) }
  }

  /// Waits for a file for as long as it may take, asking again now and then,
  /// and says once what it is waiting for.
  /// - Returns: whether it is here. False where it went, or a day passed.
  func whenHere(_ url: URL, say: @Sendable (String) async -> Void) async -> Bool {
    var said: String?
    var time = quiet
    let end = ContinuousClock.now + longest
    while ContinuousClock.now < end, !Task.isCancelled {
      let wait = await bring(url, within: time)
      // Stopped by whoever asked: nothing more to say about it.
      if Task.isCancelled { return false }
      switch wait {
      case .here: return true
      case .gone: return false
      case .away(let why):
        let line = why.map { Self.couldNot(url.lastPathComponent, $0) } ?? Self.waiting
        // Once, and once more only where iCloud has since said why.
        if said == nil || (why != nil && line != said) {
          await say(line)
          said = line
        }
        time = retry
      }
    }
    if !Task.isCancelled { await say(Self.gaveUp(url.lastPathComponent)) }
    return false
  }
}
