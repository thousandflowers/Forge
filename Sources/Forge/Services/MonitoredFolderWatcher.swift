import Foundation
import CoreServices

/// Watches one folder and reports files that have finished arriving.
///
/// Every piece of mutable state lives on `queue`. The FSEvents callback fires
/// there, and so does the settle timer, so the caller's thread never touches
/// the same storage they do.
final class MonitoredFolderWatcher {
  typealias FileAddedHandler = @Sendable (URL) async -> Void

  /// How long a file must stay unchanged before it counts as finished.
  private static let settleInterval: TimeInterval = 1.0
  /// How often to re-check a file that is still growing.
  private static let pollInterval: TimeInterval = 0.5
  /// How long a file another process keeps open is waited for. An editor can
  /// hold a file open for as long as it is on screen; after this it is taken
  /// as finished, the way it was before the open check existed.
  private static let longestWaitForAWriter: TimeInterval = 300

  private let queue = DispatchQueue(label: "com.eugeniozamengo.Forge.watcher", qos: .utility)

  /// Everything below is `queue`-only.
  private var stream: FSEventStreamRef?
  /// The folder watched, as it was when watching began: where it is, and
  /// which of its subfolders count.
  private var watched: MonitoredFolder?
  /// Whether a folder's name says what it wants. Nobody to ask, and none does.
  private var says: @Sendable (String) -> Bool = { _ in false }
  private var handler: FileAddedHandler?
  /// Whether a folder that turns up is handed over whole, once it stops
  /// changing, instead of being looked inside.
  private var takesWhole: (@Sendable (URL) -> Bool)?
  /// Folders waiting to be handed over whole: how much was in them when last
  /// seen, and since when.
  private var pendingWhole: [String: (size: Int64, since: Date)] = [:]
  /// Files seen but not yet settled: the size they were last seen at, since
  /// when, and when they first turned up.
  private var pending: [String: (size: Int64, since: Date, arrived: Date)] = [:]
  private var timer: DispatchSourceTimer?
  private var onGone: (@Sendable () -> Void)?
  /// When each file was last handed over. More of a file that arrived a
  /// moment ago is the same arrival going on; a change to one that has been
  /// here for an hour is somebody editing it.
  private var handedOver: [String: Date] = [:]

  deinit {
    // `deinit` cannot wait on the queue without risking a deadlock, and by the
    // time it runs nothing else holds a reference, so tear the stream down here.
    if let stream {
      FSEventStreamStop(stream)
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
    }
    timer?.cancel()
  }

  /// Returns at once: macOS may be asking whether this folder can be seen, and
  /// opening it waits for the answer.
  ///
  /// - Parameter onGone: called once if the folder itself is moved or deleted,
  ///   after which nothing more can arrive.
  /// - Parameter begun: called before anything is handed over, with what went
  ///   wrong if it could not be watched.
  /// - Parameter takesWhole: asked of each folder that turns up. Yes, and the
  ///   folder itself is handed over once it stops changing.
  /// - Parameter says: whether a subfolder's name says what it wants, for a
  ///   folder that watches only those.
  func start(
    folder: MonitoredFolder,
    onGone: (@Sendable () -> Void)? = nil,
    takesWhole: (@Sendable (URL) -> Bool)? = nil,
    says: (@Sendable (String) -> Bool)? = nil,
    begun: @escaping @Sendable (Error?) -> Void,
    handler: @escaping FileAddedHandler
  ) {
    queue.async { [self] in
      do {
        try open(folder, onGone: onGone, handler: handler)
        self.takesWhole = takesWhole
        if let says { self.says = says }
        begun(nil)
      } catch {
        begun(error)
      }
    }
  }

  /// The same, for whoever has nothing else to do meanwhile.
  func startWatching(
    folder: MonitoredFolder,
    onGone: (@Sendable () -> Void)? = nil,
    takesWhole: (@Sendable (URL) -> Bool)? = nil,
    says: (@Sendable (String) -> Bool)? = nil,
    handler: @escaping FileAddedHandler
  ) async throws {
    try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Void, Error>) in
      start(folder: folder, onGone: onGone, takesWhole: takesWhole, says: says, begun: { error in
        if let error { waiting.resume(throwing: error) } else { waiting.resume() }
      }, handler: handler)
    }
  }

  /// Does not wait either: what is being opened is closed when it has opened.
  func stop() {
    queue.async { [self] in teardown() }
  }

  // MARK: - Queue-only

  private func open(_ folder: MonitoredFolder, onGone: (@Sendable () -> Void)?, handler: @escaping FileAddedHandler) throws {
    dispatchPrecondition(condition: .onQueue(queue))
    teardown()

    let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
      guard let info else { return }
      let watcher = Unmanaged<MonitoredFolderWatcher>.fromOpaque(info).takeUnretainedValue()
      let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
      for index in 0..<count {
        watcher.handleEvent(path: String(cString: paths[index]), flags: flags[index])
      }
    }

    var context = FSEventStreamContext(
      version: 0,
      info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil
    )

    guard let stream = FSEventStreamCreate(
      kCFAllocatorDefault,
      callback,
      &context,
      [folder.url.path] as CFArray,
      FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
      Self.pollInterval,
      // WatchRoot: without it a stream goes on "watching" a folder that has
      // been moved or deleted, and says nothing.
      UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
    ) else {
      throw ProcessingError.conversionFailed(
        reason: "Cannot watch \(folder.url.lastPathComponent)"
      )
    }

    FSEventStreamSetDispatchQueue(stream, queue)
    guard FSEventStreamStart(stream) else {
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
      throw ProcessingError.conversionFailed(
        reason: "Cannot start watching \(folder.url.lastPathComponent)"
      )
    }

    self.stream = stream
    self.watched = folder
    self.handler = handler
    self.onGone = onGone
  }

  private func teardown() {
    dispatchPrecondition(condition: .onQueue(queue))
    if let stream {
      FSEventStreamStop(stream)
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
    }
    stream = nil
    timer?.cancel()
    timer = nil
    pending.removeAll()
    pendingWhole.removeAll()
    handedOver.removeAll()
    watched = nil
    says = { _ in false }
    handler = nil
    takesWhole = nil
    onGone = nil
  }

  private func handleEvent(path: String, flags: FSEventStreamEventFlags) {
    dispatchPrecondition(condition: .onQueue(queue))
    if Int(flags) & kFSEventStreamEventFlagRootChanged != 0 {
      // The folder itself: still where it was, or gone.
      if let root = watched?.url, !FileManager.default.fileExists(atPath: root.path) {
        let tell = onGone
        onGone = nil
        tell?()
      }
      return
    }
    let url = URL(fileURLWithPath: path)
    guard let watched, watched.covers(url, says: says) else { return }

    // A folder dragged in is one event, for the folder: what is in it has to
    // be looked for.
    if Self.isFolderArrival(flags) {
      // One whose name says what it wants is converted whole, the way a
      // folder dropped on Forge is: nothing in it is handed over by itself.
      if FolderPlan.isFolder(url), let takesWhole, takesWhole(url) {
        pendingWhole[path] = (size: Self.contentSize(url), since: Date())
        startTimerIfNeeded()
        return
      }
      guard watched.subfolders != .none else { return }
      let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey])
      while let file = inside?.nextObject() as? URL {
        // Only what it watches: a folder that says nothing, dragged into one
        // that hears the named ones, is not looked through.
        guard watched.covers(file, says: says) else { continue }
        if (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { consider(file) }
      }
      return
    }

    // Still arriving inside a folder that is waited for whole.
    if pendingWhole.keys.contains(where: { path.hasPrefix($0 + "/") }) { return }

    let grewAgain = Self.isMoreOfAFile(flags)
      && handedOver[path].map { Date().timeIntervalSince($0) < Self.longestWaitForAWriter } ?? false
    guard Self.isFileArrival(flags) || grewAgain else { return }
    consider(url)
  }

  private func consider(_ url: URL) {
    // Forge's own scratch files start with a dot; so do the system's.
    guard !url.lastPathComponent.hasPrefix(".") else { return }
    // A name that does not say what the file is - `photo.png.part`, while a
    // browser is still writing it - means it is not ready, whatever is inside.
    guard ProcessableFile.isNamedForWhatItIs(url) else { return }
    guard let size = Self.fileSize(url) else { return }

    let now = Date()
    pending[url.path] = (size: size, since: now, arrived: pending[url.path]?.arrived ?? now)
    startTimerIfNeeded()
  }

  private static func isFolderArrival(_ flags: FSEventStreamEventFlags) -> Bool {
    let flags = Int(flags)
    guard flags & kFSEventStreamEventFlagItemIsDir != 0, flags & kFSEventStreamEventFlagItemRemoved == 0 else { return false }
    return flags & kFSEventStreamEventFlagItemCreated != 0 || flags & kFSEventStreamEventFlagItemRenamed != 0
  }

  private static func isMoreOfAFile(_ flags: FSEventStreamEventFlags) -> Bool {
    let flags = Int(flags)
    return flags & kFSEventStreamEventFlagItemIsFile != 0 && flags & kFSEventStreamEventFlagItemModified != 0
  }

  /// Only creations and renames bring a new file in. Modifications, removals
  /// and permission changes used to trigger conversions of their own.
  private static func isFileArrival(_ flags: FSEventStreamEventFlags) -> Bool {
    let flags = Int(flags)
    guard flags & kFSEventStreamEventFlagItemIsFile != 0 else { return false }
    guard flags & kFSEventStreamEventFlagItemRemoved == 0 else { return false }
    return flags & kFSEventStreamEventFlagItemCreated != 0
      || flags & kFSEventStreamEventFlagItemRenamed != 0
  }

  /// What is in a folder, as one number that changes while it is still being
  /// filled: every byte, and one more for each file.
  private static func contentSize(_ url: URL) -> Int64 {
    guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
    var total: Int64 = 0
    for case let file as URL in inside {
      guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
      total += Int64(values.fileSize ?? 0) + 1
    }
    return total
  }

  private static func fileSize(_ url: URL) -> Int64? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    return attributes?[.size] as? Int64
  }

  private func startTimerIfNeeded() {
    dispatchPrecondition(condition: .onQueue(queue))
    guard timer == nil else { return }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + Self.pollInterval, repeating: Self.pollInterval)
    timer.setEventHandler { [weak self] in self?.drainSettled() }
    timer.resume()
    self.timer = timer
  }

  /// Hand over the files whose size has stopped changing. A file still being
  /// copied grows between ticks, so it simply waits another round.
  private func drainSettled() {
    dispatchPrecondition(condition: .onQueue(queue))
    let now = Date()
    var ready: [URL] = []

    for (path, seen) in pending {
      let url = URL(fileURLWithPath: path)
      guard let size = Self.fileSize(url) else {
        pending.removeValue(forKey: path)
        continue
      }
      if size != seen.size {
        pending[path] = (size: size, since: now, arrived: seen.arrived)
      } else if now.timeIntervalSince(seen.since) >= Self.settleInterval,
                FileActivity.isOpenElsewhere(url),
                now.timeIntervalSince(seen.arrived) < Self.longestWaitForAWriter {
        // Stopped growing, but whoever is writing it still has it open: a
        // stalled copy, not a finished one. Wait another round.
        pending[path] = (size: size, since: now, arrived: seen.arrived)
      } else if now.timeIntervalSince(seen.since) >= Self.settleInterval {
        pending.removeValue(forKey: path)
        handedOver[path] = now
        ready.append(url)
      }
    }

    for (path, seen) in pendingWhole {
      let url = URL(fileURLWithPath: path)
      guard FolderPlan.isFolder(url) else {
        pendingWhole.removeValue(forKey: path)
        continue
      }
      let size = Self.contentSize(url)
      if size != seen.size {
        pendingWhole[path] = (size: size, since: now)
      } else if now.timeIntervalSince(seen.since) >= Self.settleInterval {
        pendingWhole.removeValue(forKey: path)
        ready.append(url)
      }
    }

    if pending.isEmpty, pendingWhole.isEmpty {
      timer?.cancel()
      timer = nil
    }

    guard let handler, !ready.isEmpty else { return }
    for url in ready {
      Task { await handler(url) }
    }
  }
}
