import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Runs conversions, decides where their output lands, and keeps every write
/// off the file the user already has on disk.
actor ProcessingCoordinator {
  /// The processors, in the order they get asked: the same list the sheet
  /// consults to decide what to offer.
  private let processors: [FileProcessor] = Conversions.processors

  private let persistence: PersistenceManager
  /// Files kept in iCloud that are not here yet.
  private let cloud: Cloud
  private var settings: AppSettings

  /// Active tasks, so a cancel actually reaches the work in flight.
  private var activeTasks: [UUID: Task<ProcessingHistory, Error>] = [:]

  init(
    settings: AppSettings,
    persistence: PersistenceManager = .shared,
    cloud: Cloud = .real
  ) {
    self.settings = settings
    self.persistence = persistence
    self.cloud = cloud
    // What a Forge that was killed left half-written is taken away by the
    // next one to start work, whichever it is. Only the app did this, at
    // launch: `forge convert` stopped with kill -9 left an empty file under
    // the output's name and a hidden one beside it, and the next `forge
    // convert` walked past them. Nothing can be done at the moment of a
    // kill -9; this is the moment after.
    Claims.sweep(root: persistence.root)
    claims = Claims(root: persistence.root)
  }

  private let claims: Claims

  /// Settings are pushed in rather than snapshotted at init, so changing the
  /// concurrency limit takes effect without relaunching the app.
  func update(settings: AppSettings) {
    self.settings = settings
  }

  /// Max number of files to convert at once.
  var maxConcurrentNative: Int { settings.maxConcurrentNative }

  /// Convert one file and record the outcome in history.
  /// - Parameter counter: which file this is in the batch, counting from one,
  ///   for a name template that numbers them. Nil where there is no batch to
  ///   count - a watched folder, or one file on its own.
  /// Who wants to know what is being converted.
  private var hears: (@Sendable (Running.Event) -> Void)?

  func tell(_ hears: @escaping @Sendable (Running.Event) -> Void) { self.hears = hears }

  func processFile(
    _ file: ProcessableFile,
    with preset: RulePreset,
    destinationMode: DestinationMode,
    destinationURL: URL? = nil,
    counter: Int? = nil,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingHistory {
    let preset = preset.settled
    let fileId = file.id
    let hears = hears, job = UUID()
    hears?(.began(job, file.url))
    var outcome = Running.Outcome.quiet
    defer { hears?(.ended(job, outcome)) }

    let started = Date()
    let task = Task {
      do {
        // Kept in iCloud and not here yet: asked for and waited for, and not
        // without end. Opened as it is, with no connection, it would hang on
        // a download that is not coming.
        var file = file
        if self.cloud.isAway(file.url) {
          try await self.cloud.bringOrSay(file.url)
          // Opened by its name alone while it was away: read now, for what
          // it is and how large.
          file = (try? ProcessableFile(url: file.url, cloud: self.cloud)) ?? file
        }
        let result = try await self.run(
          file: file,
          preset: preset,
          destinationMode: destinationMode,
          destinationURL: destinationURL,
          counter: counter,
          progress: { fraction in
            progress(fraction)
            hears?(.reached(job, fraction))
          }
        )

        let history = ProcessingHistory(
          fileURL: file.url,
          ruleId: preset.id,
          timestamp: Date(),
          status: .completed,
          duration: result.duration,
          outputURL: result.outputURL,
          additionalOutputs: result.additionalOutputs.isEmpty ? nil : result.additionalOutputs,
          destinationFolder: destinationURL,
          // What was done, folders' words and all: what the preset says
          // alone is not what came out of `Trip_500px`.
          actions: preset.done(to: file),
          presetName: preset.name,
          backupURL: result.backupURL,
          isSomethingElse: preset.tools(for: file).contains(where: \.makesSomethingElse) || ProcessingHistory.isSomethingElse(result.outputURL, than: file.fileType) ? true : nil,
          folder: preset.folderRun,
          words: Self.words(of: file, for: preset),
          origin: preset.origin,
          note: result.note
        )
        // The record is bookkeeping. A conversion whose output is written and
        // whose history could not be saved is a conversion that worked.
        do {
          try await self.persistence.appendHistory(history)
        } catch {
          NSLog("Forge: converted %@ but could not record it in History: %@", file.fileName, error.localizedDescription)
        }
        return history
      } catch {
        let error = Unreadable.explained(error, for: file)
        let history = ProcessingHistory(
          fileURL: file.url,
          ruleId: preset.id,
          timestamp: Date(),
          status: error is CancellationError ? .cancelled : Self.isLeftAlone(error) ? .skipped : .failed,
          // Not CancellationError's own text, which History showed verbatim:
          // "The operation couldn't be completed. (Swift.CancellationError error 1.)"
          errorMessage: error is CancellationError ? "Stopped before it finished." : error.localizedDescription,
          // Measured rather than zeroed: a conversion that failed after two
          // minutes and one that failed at once are not the same event, and
          // history used to record both as taking no time at all.
          duration: Date().timeIntervalSince(started),
          outputURL: nil,
          additionalOutputs: nil,
          destinationFolder: destinationURL,
          actions: preset.done(to: file),
          presetName: preset.name,
          folder: preset.folderRun,
          origin: preset.origin
        )
        try? await self.persistence.appendHistory(history)
        throw error
      }
    }

    activeTasks[fileId] = task
    defer { activeTasks.removeValue(forKey: fileId) }

    // The work runs in a task of its own so the window can cancel one file by
    // id, and a task of its own does not hear its caller being cancelled. The
    // CLI's Ctrl-C and the editor's Preview cancel from outside, so it is
    // passed on here: otherwise the export ran to the end regardless.
    do {
      let history = try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
      outcome = .done(preset.words(for: file))
      return history
    } catch {
      outcome = Self.outcome(of: error)
      throw error
    }
  }

  /// What is not Forge's to convert, and what was stopped, is nothing to say.
  private static func outcome(of error: Error) -> Running.Outcome {
    switch error {
    case is CancellationError, ProcessingError.unreadableFormat, ProcessingError.unsupportedConversion, ProcessingError.unknownType: return .quiet
    case ProcessingError.leftAlone(let reason): return .leftAlone(reason)
    default: return .failed(error.localizedDescription)
    }
  }

  /// Convert one file into a folder of the caller's choosing, without writing
  /// it down.
  ///
  /// The same chain, the same processors, the same output planning - it is the
  /// real conversion, which is the only kind worth showing somebody before they
  /// agree to it. What it is not is an event in their history: a preview they
  /// looked at and cancelled did not happen.
  func preview(
    _ file: ProcessableFile,
    with preset: RulePreset,
    into folder: URL,
    progress: @escaping @Sendable (Double) -> Void = { _ in }
  ) async throws -> ProcessingResult {
    try await run(
      file: file,
      preset: preset.settled,
      destinationMode: .copyTo,
      destinationURL: folder,
      counter: nil,
      progress: progress
    )
  }

  /// Stop one file. Its siblings carry on: a row that is taking too long is a
  /// row, not a batch.
  func cancel(_ file: UUID) {
    activeTasks[file]?.cancel()
    activeTasks.removeValue(forKey: file)
  }

  func cancelAll() {
    for task in activeTasks.values { task.cancel() }
    activeTasks.removeAll()
  }

  // MARK: - Private

  /// Run the preset once per format it asks for.
  ///
  /// A preset naming two formats is not a preset that changed its mind: it is
  /// one that wants both, so the same file goes through twice and two files
  /// come out. One format is the ordinary case and takes the ordinary path.
  private func run(
    file: ProcessableFile,
    preset: RulePreset,
    destinationMode: DestinationMode,
    destinationURL: URL?,
    counter: Int?,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingResult {
    let asked = preset.tools(for: file).filter(\.asksAPassword)
    let work = {
      try await self.runSettled(
        file: file, preset: preset, destinationMode: destinationMode, destinationURL: destinationURL, counter: counter, progress: progress
      )
    }
    guard !asked.isEmpty else { return try await work() }
    // Before anything is begun, and once, however many files come of it.
    let passwords = try await PDFLock.passwords(for: asked, of: file)
    return try await PDFLock.$passwords.withValue(passwords) { try await work() }
  }

  private func runSettled(
    file: ProcessableFile,
    preset: RulePreset,
    destinationMode: DestinationMode,
    destinationURL: URL?,
    counter: Int?,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingResult {
    // A preset with a gate leaves alone whatever does not pass it, and says so.
    if let gate = preset.gate, !gate.holds(for: file) {
      throw ProcessingError.leftAlone(reason: "\(gate.measured(in: file)). Only if: \(gate.summary).")
    }

    // Every `if` decided for this file, every split fanned out: what is left
    // is one flat chain per output, and the processors only ever see those.
    var preset = preset
    let resolution = preset.actions.resolved(for: file)
    // What is written into the file's own name beats the preset, because
    // somebody typed it onto that file for this conversion.
    var chains: [(branch: String?, actions: [Operation])] = []
    // Pages are counted in what it becomes: an RTF made into a PDF is divided
    // by the PDF's pages.
    let counting = FileManager.default.temporaryDirectory.appendingPathComponent("forge-count-\(UUID().uuidString)", isDirectory: true)
    // Only where it was made. Built on GitHub, a removal that failed here was
    // what the caller was told had gone wrong, in place of what really had.
    defer { if FileManager.default.fileExists(atPath: counting.path) { try? FileManager.default.removeItem(at: counting) } }
    // `_800px_1600px`: one of each.
    let widths = NameTokens.widths(file.fileName)
    let wanted: [(branch: String?, actions: [Operation])] = widths.count < 2 ? resolution.chains : resolution.chains.flatMap { chain in
      widths.map { width in
        ([chain.branch, "\(width)px"].compactMap { $0 }.joined(separator: "-"),
         chain.actions.unsized + [.resize(width: width, height: nil, fitMode: .proportional)])
      }
    }
    for chain in wanted {
      // The folders first and the name over them: the nearer word wins.
      // `_800px_1600px` on the file itself is one of each, whatever a folder says.
      var actions = preset.withWords(chain.actions, for: file, widths: widths.count)
      if actions.tools.contains(.pictures) { actions = try PDFPictures.settled(actions, for: file) }
      if actions.tools.contains(.lighter) {
        preset.onlyIfLighter = true
        actions = try Lighter.settled(actions, for: file)
      }
      try Self.refuseToolsThatDoNotSuit(file, in: actions)
      // ponytail: each page is made from the file again; one made copy for all
      // of them if a long document divided this way is ever slow.
      let byPages = actions.tools.contains { if case .divide(let division) = $0, case .pages = division { return true } else { return false } }
      let counted = byPages ? try await madeFirst(file.url, of: file, for: actions, in: counting) : nil
      guard let parts = try await Division.chains(for: actions, of: counted ?? file) else {
        chains.append((chain.branch, actions))
        continue
      }
      chains += parts.map { ([chain.branch, $0.label].compactMap { $0 }.joined(separator: "-"), $0.actions) }
    }
    // A fingerprint, or pictures of a film, are not the file in another form:
    // nothing takes the original's place.
    var destinationMode = destinationMode, destinationURL = destinationURL
    if destinationMode != .copyTo, chains.contains(where: { $0.actions.tools.contains(where: \.leavesTheOriginal) }) {
      destinationURL = destinationMode == .overwrite ? file.url.deletingLastPathComponent() : destinationURL
      destinationMode = .copyTo
    }
    // Told apart from the one it is beside.
    if preset.nameTemplate == nil, chains.contains(where: { $0.actions.tools.contains(.lock) }) {
      preset.nameTemplate = settings.nameTemplate + " locked"
    }
    guard chains.count > 1 || chains.first?.branch != nil || resolution.merge != nil else {
      var flat = preset
      flat.actions = chains.first?.actions ?? []
      return try await runFormats(file: file, preset: flat, destinationMode: destinationMode, destinationURL: destinationURL, counter: counter, progress: progress)
    }

    guard destinationMode != .overwrite else {
      throw ProcessingError.validationFailed(
        message: resolution.merge != nil
          ? "“\(preset.name)” merges its copies into one file of another kind, so it cannot replace the original. Choose a destination folder."
          : "“\(preset.name)” writes \(chains.count) files per input, so it cannot replace the original. Choose a destination folder."
      )
    }

    // Copies that are about to be merged are written out of sight, and only
    // the merged file lands where the user asked.
    let scratch = resolution.merge == nil ? nil : FileManager.default.temporaryDirectory
      .appendingPathComponent("forge-merge-\(UUID().uuidString)", isDirectory: true)
    if let scratch { try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true) }
    defer { if let scratch { try? FileManager.default.removeItem(at: scratch) } }

    // A move that writes several files is several copies and then one
    // removal. Passing "move" down to each chain let the first one delete the
    // original, and the second found nothing to read.
    let movesAfterAll = destinationMode == .moveTo && scratch == nil
    var results: [ProcessingResult] = []
    for (index, chain) in chains.enumerated() {
      try Task.checkCancellation()
      var copy = preset
      copy.actions = chain.actions
      if let branch = chain.branch {
        copy.nameTemplate = Self.template(preset.nameTemplate ?? settings.nameTemplate, branch: branch)
      }
      let step = 1.0 / Double(chains.count)
      do {
        results.append(
          try await runFormats(
            file: file,
            preset: copy,
            destinationMode: scratch == nil && !movesAfterAll ? destinationMode : .copyTo,
            destinationURL: scratch ?? destinationURL,
            counter: counter,
            progress: { fraction in progress(Double(index) * step + fraction * step) }
          )
        )
      } catch {
        Self.discard(results)
        throw error
      }
    }
    let combined = try Self.merge(results)
    if movesAfterAll { try removeSource(of: file, unlessAmong: [combined.outputURL] + combined.additionalOutputs) }
    guard let kind = resolution.merge else { return combined }

    let written = [combined.outputURL] + combined.additionalOutputs
    let folder = destinationURL ?? file.url.deletingLastPathComponent()
    let stem = NameTemplate.resolve(
      preset.nameTemplate ?? settings.nameTemplate,
      with: Self.nameContext(for: file, preset: preset, operations: [], extension: kind.rawValue, counter: counter)
    )
    // Claimed like every other output: a photo.pdf already in the folder is
    // somebody's, and the merge takes the next free name instead.
    let merged = try reserveUniqueURL(folder.appendingPathComponent("\((stem.isEmpty ? (file.fileName as NSString).deletingPathExtension : stem)).\(kind.rawValue)"))
    do {
      switch kind {
      case .pdf: try Merger.pdf(from: written, to: merged)
      }
    } catch {
      try? FileManager.default.removeItem(at: merged)
      throw error
    }
    // A move is a move for a merge too: the original goes once the one file
    // it became is safely written.
    if destinationMode == .moveTo {
      do {
        try removeSource(of: file, unlessAmong: [merged])
      } catch {
        try? FileManager.default.removeItem(at: merged)
        throw error
      }
    }
    let size = (try? FileManager.default.attributesOfItem(atPath: merged.path)[.size] as? Int64) ?? 0
    return ProcessingResult(
      outputURL: merged,
      outputSize: size,
      outputDimensions: nil,
      duration: combined.duration,
      additionalOutputs: [],
      appliedQuality: combined.appliedQuality,
      note: combined.note
    )
  }

  /// The file made into the format asked for, where a change asked for is
  /// one for that format and not for the file as it is. Nil where none is.
  private func madeFirst(_ source: URL, of file: ProcessableFile, for operations: [Operation], in folder: URL) async throws -> ProcessableFile? {
    guard let target = operations.lazy.compactMap({ if case .convertFormat(let to) = $0 { return to } else { return nil } }).first,
          operations.tools.contains(where: { !$0.suits(file.fileType) && $0.suits(target) }) else { return nil }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let made = folder.appendingPathComponent((file.fileName as NSString).deletingPathExtension)
      .appendingPathExtension(Conversions.fileExtension(of: target))
    let converting = operations.filter { if case .tool = $0 { return false } else { return true } }
    for candidate in processors where candidate.canProcess(file) {
      do {
        _ = try await candidate.process(source, to: made, with: converting) { _ in }
        return try ProcessableFile(url: made)
      } catch let error as ProcessingError {
        guard case .unsupportedConversion = error else { throw error }
        try? FileManager.default.removeItem(at: made)
      }
    }
    throw ProcessingError.unsupportedConversion(from: file.fileType, to: target)
  }

  /// A tool that does nothing to a file is said, not skipped.
  private static func refuseToolsThatDoNotSuit(_ file: ProcessableFile, in actions: [Operation]) throws {
    // A change for what it becomes is made once it is that.
    let becomes = actions.compactMap { if case .convertFormat(let to) = $0 { return to } else { return nil } }
    guard let tool = actions.tools.first(where: { tool in !tool.suits(file.fileType) && !becomes.contains(where: tool.suits) }) else { return }
    let what = ConvertKind(fileType: file.fileType)?.plural ?? "this kind of file"
    throw ProcessingError.conversionFailed(reason: "“\(tool.title)” does not work on \(file.fileType.conforms(to: .pdf) ? "PDFs" : what).")
  }

  /// The name template for one branch of a split: `{branch}` becomes the
  /// branch's name; a template that never mentions it gets the name on the
  /// end, so two copies of one file never fight over one name.
  /// What the name said: as it was typed, where it has just been, and as it
  /// is read from its end otherwise.
  private static func words(of file: ProcessableFile, for preset: RulePreset) -> [WordNote]? {
    let notes = (preset.said ?? NameReport(file.fileName)).notes
    return notes.isEmpty ? nil : notes
  }

  static func isLeftAlone(_ error: Error) -> Bool {
    if case ProcessingError.leftAlone = error { return true }
    return false
  }

  static func template(_ template: String, branch: String) -> String {
    template.contains("{branch}")
      ? template.replacingOccurrences(of: "{branch}", with: branch)
      : template + "_" + branch
  }

  /// Some of what was wanted is not what was wanted, and nothing would say whose
  /// it was.
  private static func discard(_ results: [ProcessingResult]) {
    for url in results.flatMap({ [$0.outputURL] + $0.additionalOutputs }) { try? FileManager.default.removeItem(at: url) }
  }

  /// Several outputs of one input, reported as one result.
  private static func merge(_ results: [ProcessingResult]) throws -> ProcessingResult {
    guard let first = results.first else {
      throw ProcessingError.conversionFailed(reason: "Nothing was written")
    }
    return ProcessingResult(
      outputURL: first.outputURL,
      outputSize: results.reduce(0) { $0 + $1.outputSize },
      outputDimensions: first.outputDimensions,
      duration: results.reduce(0) { $0 + $1.duration },
      // Every file of every result. The later results' own extras - pages two
      // and three of a PDF - were left out, so a merge lost them and a watched
      // folder did not know they were Forge's.
      additionalOutputs: first.additionalOutputs
        + results.dropFirst().flatMap { [$0.outputURL] + $0.additionalOutputs },
      appliedQuality: first.appliedQuality,
      note: results.lazy.compactMap(\.note).first
    )
  }

  /// Run one flat chain once per format it asks for.
  ///
  /// A preset naming two formats is not a preset that changed its mind: it is
  /// one that wants both, so the same file goes through twice and two files
  /// come out. One format is the ordinary case and takes the ordinary path.
  private func runFormats(
    file: ProcessableFile,
    preset: RulePreset,
    destinationMode: DestinationMode,
    destinationURL: URL?,
    counter: Int?,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingResult {
    let formats = Self.formats(of: preset)
    guard formats.count > 1 else {
      return try await executeProcessing(
        file: file,
        preset: preset,
        destinationMode: destinationMode,
        destinationURL: destinationURL,
        counter: counter,
        progress: progress
      )
    }

    // Two files cannot both replace one original. Saying so beats writing one
    // of them over the other and calling it converted.
    guard destinationMode != .overwrite else {
      throw ProcessingError.validationFailed(
        message: "“\(preset.name)” writes \(formats.count) files per input, "
          + "so it cannot replace the original. Choose a destination folder."
      )
    }

    // As with a split: every format is written from the original, which goes
    // only once all of them exist.
    let moves = destinationMode == .moveTo
    var results: [ProcessingResult] = []
    for (index, format) in formats.enumerated() {
      try Task.checkCancellation()
      let step = 1.0 / Double(formats.count)
      do {
        results.append(
          try await executeProcessing(
            file: file,
            preset: Self.preset(preset, writingOnly: format),
            destinationMode: moves ? .copyTo : destinationMode,
            destinationURL: destinationURL,
            counter: counter,
            progress: { fraction in progress(Double(index) * step + fraction * step) }
          )
        )
      } catch {
        Self.discard(results)
        throw error
      }
    }

    let combined = try Self.merge(results)
    if moves { try removeSource(of: file, unlessAmong: [combined.outputURL] + combined.additionalOutputs) }
    return combined
  }

  /// The end of a move: the original goes, unless one of the files just
  /// written took its place.
  ///
  /// The one place an original is taken away, and it asks first: every file
  /// that replaces it has to be there and whole. A full disk used to leave an
  /// empty file in its place, and the original went all the same. It goes to
  /// the Trash: deleted outright, a move was the one thing Forge did that
  /// could not be taken back.
  /// - Parameter keptInBackups: true where Backups already holds it, as
  ///   `--overwrite` keeps it: the Trash would hold a second copy.
  private func removeSource(of file: ProcessableFile, unlessAmong written: [URL], keptInBackups: Bool = false) throws {
    let source = file.url.standardizedFileURL
    guard !written.contains(where: { $0.standardizedFileURL == source }),
          FileManager.default.fileExists(atPath: source.path) else { return }
    guard let folder = written.first?.deletingLastPathComponent() else {
      throw ProcessingError.conversionFailed(reason: "Nothing was written for \(file.fileName), so it was left where it was.")
    }
    for url in written {
      guard let problem = OutputCheck.problem(with: url, named: url.lastPathComponent, mayBeEmpty: file.fileSize == 0) else { continue }
      throw DiskSpace.explained(
        ProcessingError.conversionFailed(reason: "\(problem) \(file.fileName) was left where it was."),
        at: folder, for: file.fileName
      )
    }
    if keptInBackups {
      try FileManager.default.removeItem(at: source)
      return
    }
    do {
      try Self.takeAway(source, trash: persistence.trash)
    } catch {
      throw ProcessingError.conversionFailed(
        reason: "\(file.fileName) could not be put in the Trash, so it was left where it was: \(error.localizedDescription)"
      )
    }
  }

  /// Into the Trash. A disk that has none, a share or some cards, is where
  /// the Finder deletes at once, and so does a move there: failing instead
  /// took what had just been made away with it.
  static func takeAway(_ source: URL, trash: (URL) throws -> URL?) throws {
    do {
      _ = try trash(source)
    } catch let error as CocoaError where error.code == .featureUnsupported {
      try FileManager.default.removeItem(at: source)
    }
  }

  /// Every format the preset asks for, in the order it asks.
  static func formats(of preset: RulePreset) -> [UTType] {
    preset.actions.compactMap {
      if case .convertFormat(let to) = $0 { return to } else { return nil }
    }
  }

  /// The same preset with one of its formats and none of the others.
  private static func preset(_ preset: RulePreset, writingOnly format: UTType) -> RulePreset {
    var copy = preset
    let position = copy.actions.firstIndex { if case .convertFormat = $0 { return true } else { return false } } ?? 0
    copy.actions.removeAll { if case .convertFormat = $0 { return true } else { return false } }
    copy.actions.insert(.convertFormat(to: format), at: min(position, copy.actions.count))
    return copy
  }

  private func executeProcessing(
    file: ProcessableFile,
    preset: RulePreset,
    destinationMode: DestinationMode,
    destinationURL: URL?,
    counter: Int?,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> ProcessingResult {
    guard processors.contains(where: { $0.canProcess(file) }) || preset.actions.tools.contains(where: { $0.kind == .tidy }) else {
      throw ProcessingError.unreadableFormat(file.fileType)
    }
    try Completeness.refuseIfIncomplete(file.url)

    // A preset says what it cares about; Settings says the rest.
    let operations = settings.applyingDefaults(
      to: settings.addingLanguage(to: preset.actions, of: file.fileType),
      writing: preset.targetFormat ?? file.fileType
    )

    var plan = try makeOutputPlan(
      for: file,
      preset: preset,
      operations: operations,
      counter: counter,
      destinationMode: destinationMode,
      destinationFolder: destinationURL
    )

    // Anything written before the conversion succeeds is scratch, and must not
    // survive a failure or a cancellation.
    var succeeded = false
    let claimed = [plan.workURL] + [plan.reservationURL].compactMap { $0 }
    claimed.forEach(claims.add)
    defer { claimed.forEach(claims.remove) }
    defer {
      if !succeeded {
        try? FileManager.default.removeItem(at: plan.workURL)
        if let reservation = plan.reservationURL {
          try? FileManager.default.removeItem(at: reservation)
        }
        // A multi-page conversion may have written scratch siblings before it
        // failed; none of them should outlive the failure.
        let folder = plan.workURL.deletingLastPathComponent()
        let prefix = plan.workURL.deletingPathExtension().lastPathComponent
        let leftovers = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // ImageIO writes through a temporary of its own, named after the file
        // it was asked for with one more dot in front, and leaves it when the
        // write fails.
        for leftover in leftovers
        where leftover.lastPathComponent.hasPrefix(prefix) || leftover.lastPathComponent.hasPrefix("." + prefix) {
          try? FileManager.default.removeItem(at: leftover)
        }
      }
    }

    try Task.checkCancellation()

    // A disk that is as good as full is refused before anything is written.
    // Whether there is room for this particular file is found out by writing it.
    let destination = plan.workURL.deletingLastPathComponent()
    try DiskSpace.refuseIfFull(at: destination, for: file.fileName)

    // Which processor can open the file is not the whole question: the media
    // path reads an MP4 and cannot write a WMV, and saying so is not the same
    // as the conversion being impossible. So a processor that turns the pair
    // down hands the file to the next one that can read it - which is how a
    // tool the user installed gets asked about what macOS declined.
    //
    // The conversion always writes to a scratch file, never to a path the user
    // already has data at. Converting in place used to read and write the same
    // URL, which truncated the source mid-read and destroyed the original.
    var attempt: ProcessingResult?
    var declined: Error?
    // Opened first, so that whatever comes after finds a document like any other.
    var source = file.url
    let opened = FileManager.default.temporaryDirectory.appendingPathComponent("forge-open-\(UUID().uuidString)", isDirectory: true)
    defer { if FileManager.default.fileExists(atPath: opened.path) { try? FileManager.default.removeItem(at: opened) } }
    if operations.tools.contains(.unlock) {
      try FileManager.default.createDirectory(at: opened, withIntermediateDirectories: true)
      source = opened.appendingPathComponent(file.fileName)
      try PDFLock.unlock(file.url, with: PDFLock.passwords.old ?? "", to: source)
    }
    if operations.tools.contains(.lock), UTType(filenameExtension: plan.workURL.pathExtension) != .pdf {
      throw ProcessingError.conversionFailed(reason: "Only a PDF can have a password put on it.")
    }
    // A change for what it becomes and not what it is - Divide page by page
    // on an RTF made into a PDF: made into that first, out of sight, and the
    // change is made to that.
    var reading = file, asked = operations
    if let made = try await madeFirst(source, of: file, for: operations, in: opened) {
      source = made.url
      reading = made
      asked = operations.filter { if case .tool = $0 { return true } else { return false } }
    }
    let note = try await PartAsked.note(for: asked, on: source)
    attempt = try await WholeFileTools.attempt(asked, on: source, of: reading.fileType, to: plan.workURL, progress: progress)
    // Asked for nothing its pixels show, a picture keeps them as they are.
    if attempt == nil, FormatCatalog.isReadableImage(reading.fileType) {
      attempt = KeptPixels.attempt(asked: preset.actions, operations: asked, on: source, to: plan.workURL)
    }
    for candidate in processors where attempt == nil && candidate.canProcess(reading) {
      do {
        attempt = try await candidate.process(
          source,
          to: plan.workURL,
          with: asked,
          progress: progress
        )
        break
      } catch ProcessingError.tooBig where preset.onlyIfLighter {
        // The ceiling was an aim and not a promise.
        throw ProcessingError.leftAlone(reason: Lighter.notLighter)
      } catch let error as ProcessingError {
        guard case .unsupportedConversion = error else {
          throw DiskSpace.explained(Self.naming(error, scratch: plan.workURL, as: file), at: destination, for: file.fileName)
        }
        // Nothing has been written yet, but a processor that turned the pair
        // down after starting must not leave its scratch for the next one.
        try? FileManager.default.removeItem(at: plan.workURL)
        declined = error
      } catch {
        throw DiskSpace.explained(error, at: destination, for: file.fileName)
      }
    }

    guard let result = attempt else {
      throw declined ?? ProcessingError.unreadableFormat(file.fileType)
    }
    // A ceiling is a promise about the result. Pictures, sound and film work
    // towards it; for the rest - a PDF, a document, data - there is nothing to
    // turn down, and the ceiling was simply not looked at. It is now: a file
    // over it is not handed over as though it fitted.
    if !preset.onlyIfLighter, let ceiling = ImageProcessor.sizeCeiling(from: operations), result.outputSize > Int64(ceiling) {
      throw ProcessingError.conversionFailed(
        reason: "\(file.fileName) comes out at \(result.outputSize.sizeText), over the "
          + "\(Int64(ceiling).sizeText) asked for, and Forge has no way to make this kind of file smaller."
      )
    }

    if preset.onlyIfLighter, !Lighter.isWorthIt(from: file.fileSize, to: result.outputSize) {
      throw ProcessingError.leftAlone(reason: Lighter.notLighter)
    }

    try Task.checkCancellation()

    // A PDF's author details can only be taken out of a PDF that exists, so
    // this happens here rather than in a processor - on the scratch file,
    // before anything is moved into place.
    try PrivacyFilter.applyAfterWriting(
      PrivacyFilter.policy(in: operations),
      to: [plan.workURL] + result.additionalOutputs
    )

    if operations.tools.contains(.lock), let password = PDFLock.passwords.new {
      for url in [plan.workURL] + result.additionalOutputs { try PDFLock.lock(url, with: password) }
    }

    // Whole, before it replaces anything or the original goes: a full disk
    // used to leave an empty or cut-short file here that was handed over as
    // converted, and the original was then deleted.
    try verify([plan.workURL] + result.additionalOutputs, primaryName: plan.finalURL.lastPathComponent,
               source: file, at: destination)

    let backup = plan.replacesSource && settings.createBackupBeforeOverwrite ? try backUp(file.url) : nil

    // Now the file exists, the parts of its name that describe it can be
    // filled in - how wide it came out, what a size ceiling settled on.
    plan = try settle(plan, with: result)

    // A video taken apart into a hundred stills is a hundred loose files in
    // somebody's Downloads. They belong together, in a folder named after what
    // they came from.
    let committed = try commit(
      plan,
      extras: result.additionalOutputs,
      gatherIntoAFolder: Self.isFrameExport(from: file, to: plan.finalURL, extras: result.additionalOutputs)
        || (!result.additionalOutputs.isEmpty && operations.tools.contains(where: \.makesASet))
    )

    if plan.removesSource {
      do {
        try removeSource(of: file, unlessAmong: [committed.primary] + committed.extras, keptInBackups: backup != nil)
      } catch {
        // What arrived is not whole, and is not left looking like a result.
        ([committed.primary] + committed.extras).forEach { try? FileManager.default.removeItem(at: $0) }
        throw error
      }
    }

    succeeded = true

    return ProcessingResult(
      outputURL: committed.primary,
      outputSize: result.outputSize,
      outputDimensions: result.outputDimensions,
      duration: result.duration,
      additionalOutputs: committed.extras,
      appliedQuality: result.appliedQuality,
      backupURL: backup,
      note: note ?? result.note
    )
  }

  /// Throws when any of `outputs` is missing, empty or cut short, in words
  /// about the disk when the disk is what ran out.
  private func verify(_ outputs: [URL], primaryName: String, source: ProcessableFile, at folder: URL) throws {
    for (index, url) in outputs.enumerated() {
      let name = index == 0 ? primaryName : url.lastPathComponent
      guard let problem = OutputCheck.problem(with: url, named: name, mayBeEmpty: source.fileSize == 0) else { continue }
      throw DiskSpace.explained(
        ProcessingError.conversionFailed(reason: "\(problem) \(source.fileName) was left as it was."),
        at: folder, for: source.fileName
      )
    }
  }

  /// An error about the scratch file is an error about the user's file: the
  /// scratch name - `.forge-6549035B….dds` - means nothing to anybody.
  private static func naming(_ error: ProcessingError, scratch: URL, as file: ProcessableFile) -> ProcessingError {
    guard case .conversionFailed(let reason) = error else { return error }
    let scratchName = scratch.lastPathComponent
    guard reason.contains(scratchName) else { return error }
    return .conversionFailed(reason: reason.replacingOccurrences(of: scratchName, with: file.fileName))
  }

  /// Move the finished scratch files into their final places, replacing
  /// whatever reservation or previous file is sitting there.
  ///
  /// Extra outputs keep the suffix the processor gave them (`-002`, `-003`)
  /// but hang off the destination's name rather than the scratch name.
  /// Whether this was a video taken apart into stills — the one case where the
  /// extra files are a set rather than a sequel.
  static func isFrameExport(from file: ProcessableFile, to output: URL, extras: [URL]) -> Bool {
    guard !extras.isEmpty else { return false }
    guard FormatCatalog.isReadableMedia(file.fileType), !file.fileType.conforms(to: .audio) else {
      return false
    }
    guard let type = UTType(filenameExtension: output.pathExtension) else { return false }
    return FormatCatalog.isWritableImage(type)
  }

  private func commit(
    _ plan: OutputPlan,
    extras: [URL],
    gatherIntoAFolder: Bool = false
  ) throws -> (primary: URL, extras: [URL]) {
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: plan.finalURL.path) {
      _ = try fileManager.replaceItemAt(plan.finalURL, withItemAt: plan.workURL)
    } else {
      try fileManager.moveItem(at: plan.workURL, to: plan.finalURL)
    }

    let workBase = plan.workURL.deletingPathExtension().lastPathComponent
    let finalBase = plan.finalURL.deletingPathExtension().lastPathComponent
    var folder = plan.finalURL.deletingLastPathComponent()
    var primary = plan.finalURL

    if gatherIntoAFolder {
      // Not `reserveUniqueURL`: that claims a name by putting an empty file
      // there, and a folder cannot be created on top of a file.
      var home = folder.appendingPathComponent(finalBase)
      var attempt = 2
      while fileManager.fileExists(atPath: home.path) {
        home = folder.appendingPathComponent("\(finalBase) \(attempt)")
        attempt += 1
      }
      try fileManager.createDirectory(at: home, withIntermediateDirectories: true)
      // The first frame went out under the plan's own name; it belongs with
      // the rest of them.
      primary = home.appendingPathComponent(plan.finalURL.lastPathComponent)
      try fileManager.moveItem(at: plan.finalURL, to: primary)
      folder = home
    }

    // Pages and frames are numbered from the first: `three-001.png` beside
    // `three-002.png`. Left plain, the first sorted after the rest in the Finder.
    if let digits = Self.pageDigits(of: extras, workBase: workBase) {
      let ext = primary.pathExtension
      let name = "\(finalBase)-" + String(repeating: "0", count: digits - 1) + "1"
      let numbered = try reserveUniqueURL(primary.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)"))
      _ = try fileManager.replaceItemAt(numbered, withItemAt: primary)
      primary = numbered
    }

    let moved = try extras.map { extra -> URL in
      let suffix = extra.deletingPathExtension().lastPathComponent.replacingOccurrences(of: workBase, with: "")
      let ext = extra.pathExtension
      let name = ext.isEmpty ? "\(finalBase)\(suffix)" : "\(finalBase)\(suffix).\(ext)"
      let destination = try reserveUniqueURL(folder.appendingPathComponent(name))
      _ = try fileManager.replaceItemAt(destination, withItemAt: extra)
      return destination
    }

    // A file that names its companions - an OBJ names its material library -
    // named them while they still had the scratch name. Only looked at when
    // there are companions: a lone output has nobody to name.
    // ponytail: reads each file whole; a size ceiling if frame folders get slow.
    for url in moved.isEmpty ? [] : [primary] + moved {
      guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains(workBase) else { continue }
      try text.replacingOccurrences(of: workBase, with: finalBase).write(to: url, atomically: true, encoding: .utf8)
    }

    return (primary, moved)
  }

  /// How many digits the page numbers of `extras` have, where every one is a
  /// page or frame after the first (`work-002.png`). Nil where there are none,
  /// or where one is a companion of another name, such as an OBJ's `.mtl`.
  static func pageDigits(of extras: [URL], workBase: String) -> Int? {
    let suffixes = extras.map { $0.deletingPathExtension().lastPathComponent.replacingOccurrences(of: workBase, with: "") }
    let arePages = suffixes.allSatisfy { $0.count >= 4 && $0.first == "-" && $0.dropFirst().allSatisfy(\.isASCII) && $0.dropFirst().allSatisfy(\.isNumber) }
    guard arePages, let shortest = suffixes.map(\.count).min() else { return nil }
    return shortest - 1
  }

  private func backUp(_ url: URL) throws -> URL {
    let backups = persistence.backupsDirectory
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    let stamp = Self.backupStamp.string(from: Date())
    let name = url.deletingPathExtension().lastPathComponent
    let ext = url.pathExtension
    let desired = backups.appendingPathComponent(
      ext.isEmpty ? "\(name)-\(stamp)" : "\(name)-\(stamp).\(ext)"
    )
    let copy = try Self.freeURL(desired)
    try FileManager.default.copyItem(at: url, to: copy)
    return copy
  }

  private func makeOutputPlan(
    for file: ProcessableFile,
    preset: RulePreset,
    operations: [Operation],
    counter: Int?,
    destinationMode: DestinationMode,
    destinationFolder: URL?
  ) throws -> OutputPlan {
    // A file that stays the format it is keeps the extension it has: `keep.jpg`
    // resized or replaced in place came back as `keep.jpeg`. One that changes
    // format takes the format's own name.
    let format = preset.targetFormat ?? file.fileType
    let own = file.url.pathExtension
    let asked = preset.outputExtension.flatMap { (format.tags[.filenameExtension] ?? []).contains($0) ? $0 : nil }
    let outputExtension = asked
      ?? ((format.tags[.filenameExtension] ?? []).contains(own.lowercased()) ? own : nil)
      ?? FormatCatalog.fileExtension(for: format) ?? own
    let context = Self.nameContext(
      for: file, preset: preset, operations: operations, extension: outputExtension, counter: counter,
      saysDone: destinationMode != .overwrite
    )
    let suffix = Self.sizeSuffix(for: preset, file: file, name: context.name)

    switch destinationMode {
    case .overwrite:
      // Converting in place still renames when the format changes: JPEG bytes
      // in a file called `.png` are not a converted file, they are a broken one.
      let named = file.url
        .deletingLastPathComponent()
        // No size in the name here: converting in place means the file stays
        // where it is, under the name it has.
        .appendingPathComponent(
          outputName(for: file, preset: preset, context: context, extension: outputExtension, fallbackSuffix: "")
        )
      // Overwrite replaces the file it was handed, and nothing else. Changing
      // the format changes the name, and a *different* file already holding
      // that name is somebody else's data: it used to be replaced silently and
      // was not backed up either, because the backup is taken of the source.
      // It takes the next free name instead, which is what the other modes do.
      let final = named == file.url ? named : try reserveUniqueURL(named)
      return OutputPlan(
        finalURL: final,
        workURL: scratchURL(besides: final),
        reservationURL: final == file.url ? nil : final,
        replacesSource: true,
        removesSource: final != file.url,
        nameContext: context
      )

    case .copyTo, .moveTo:
      // With nowhere said, a copy goes beside its original, under a name that
      // is free: nothing is ever written over. A move with nowhere to move to
      // is not a move.
      guard let folder = destinationFolder ?? (destinationMode == .copyTo ? file.url.deletingLastPathComponent() : nil) else {
        throw ProcessingError.validationFailed(
          message: "\(destinationMode.displayName) needs a destination folder"
        )
      }
      let desired = folder.appendingPathComponent(
        outputName(for: file, preset: preset, context: context, extension: outputExtension, fallbackSuffix: suffix)
      )
      // Claim the name straight away: two files converging on one output name
      // used to leave a single file behind, with both reported as converted.
      let final = try reserveUniqueURL(desired)
      return OutputPlan(
        finalURL: final,
        workURL: scratchURL(besides: final),
        reservationURL: final,
        replacesSource: false,
        removesSource: destinationMode == .moveTo,
        nameContext: context
      )
    }
  }

  /// Find a free name and create an empty file to hold it, so a conversion
  /// running alongside this one cannot pick the same name.
  ///
  /// Claimed with `O_EXCL`, which fails rather than truncates when the name
  /// was taken a moment ago - by the CLI running beside the app, or by anyone
  /// else. What the disk says when it refuses is passed on: a read-only folder
  /// used to be tried ten thousand times and then called "Cannot claim a name".
  private func reserveUniqueURL(_ desired: URL) throws -> URL {
    let fileManager = FileManager.default
    let folder = desired.deletingLastPathComponent()
    do {
      try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch let error as CocoaError where [.fileWriteNoPermission, .fileWriteVolumeReadOnly].contains(error.code) {
      throw Self.refusal(errno: EACCES, folder: folder, name: desired.lastPathComponent)
    }

    var candidate = try Self.freeURL(desired)
    for _ in 0..<Self.namesToTry {
      let descriptor = open(candidate.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
      if descriptor >= 0 {
        close(descriptor)
        return candidate
      }
      let failure = errno
      guard failure == EEXIST else { throw Self.refusal(errno: failure, folder: folder, name: candidate.lastPathComponent) }
      candidate = try Self.freeURL(candidate)
    }
    throw ProcessingError.conversionFailed(reason: "Cannot find a free name for \(desired.lastPathComponent) in “\(folder.lastPathComponent)”.")
  }

  private static let namesToTry = 10_000

  /// What a refusal from the disk means, said about the folder it came from.
  private static func refusal(errno code: Int32, folder: URL, name: String) -> ProcessingError {
    let place = "“\(folder.lastPathComponent)”"
    switch code {
    case EROFS, EACCES, EPERM:
      return .conversionFailed(reason: "Cannot write into \(place): it is read-only. Choose another folder, or change its permissions in the Finder.")
    case ENOSPC, EDQUOT:
      return .conversionFailed(reason: "There is no space left on the disk holding \(place). Nothing was moved or deleted.")
    case ENAMETOOLONG:
      return .conversionFailed(reason: "The name \(name) is longer than a Mac allows. Rename the file to something shorter.")
    default:
      return .conversionFailed(reason: "Cannot write into \(place): \(String(cString: strerror(code))).")
    }
  }

  var privacyPolicy: PrivacyPolicy { settings.privacy }

  func claim(_ desired: URL) throws -> URL { try reserveUniqueURL(desired) }

  func record(_ entry: ProcessingHistory) async {
    do {
      try await persistence.appendHistory(entry)
    } catch {
      NSLog("Forge: converted %@ but could not record it in History: %@", entry.fileURL.lastPathComponent, error.localizedDescription)
    }
  }

  /// The first name in the `name`, `name 2`, `name 3` sequence that is free,
  /// each one cut to a length the disk takes.
  static func freeURL(_ desired: URL) throws -> URL {
    let fileManager = FileManager.default
    let folder = desired.deletingLastPathComponent()
    let base = desired.deletingPathExtension().lastPathComponent
    let ext = desired.pathExtension

    var candidate = folder.appendingPathComponent(FileName.fitted(base, ext: ext))
    var suffix = 2
    while fileManager.fileExists(atPath: candidate.path) {
      candidate = folder.appendingPathComponent(FileName.fitted(base, suffix: " \(suffix)", ext: ext))
      suffix += 1
      guard suffix < namesToTry else {
        throw ProcessingError.conversionFailed(
          reason: "Cannot find a free name for \(desired.lastPathComponent)"
        )
      }
    }
    return candidate
  }

  private func scratchURL(besides final: URL) -> URL {
    let ext = final.pathExtension
    let name = ext.isEmpty ? ".forge-\(UUID().uuidString)" : ".forge-\(UUID().uuidString).\(ext)"
    return final.deletingLastPathComponent().appendingPathComponent(name)
  }

  /// Everything a name can be built from before the conversion runs.
  static func nameContext(
    for file: ProcessableFile,
    preset: RulePreset,
    operations: [Operation],
    extension ext: String,
    counter: Int?,
    saysDone: Bool = false
  ) -> NameTemplate.Static {
    var answers: [String: String] = [:]
    for parameter in preset.parameters {
      let value = preset.parameterValues[parameter.key] ?? parameter.defaultValue
      answers[parameter.key] = parameter.token(for: value)
    }

    let quality = operations.compactMap { operation -> Int? in
      if case .quality(let level) = operation { return level } else { return nil }
    }.first
    let codec = operations.compactMap { operation -> String? in
      if case .encode(let codec) = operation { return codec.rawValue } else { return nil }
    }.first

    let called = file.fileName as NSString
    var stem = preset.readsTools ? NameTokens.spent(file.fileName) : called.deletingPathExtension
    if preset.isAnswered { stem = NameTokens.answered(stem, ext: called.pathExtension) }
    return NameTemplate.Static(
      // A copy says what its name asked for; a file replaced in place keeps
      // the name it had before it was renamed to ask.
      name: NameTokens.withoutWidths(preset.untriggered(stem: stem)) + (saysDone && preset.readsTools ? NameTokens.done(file.fileName) : ""),
      parent: file.url.deletingLastPathComponent().lastPathComponent,
      // The file's own date where the filesystem knows one, since a template
      // asking for a date is asking about the photograph, not about now.
      date: (try? file.url.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate ?? Date(),
      counter: counter ?? 1,
      ext: ext,
      quality: quality,
      codec: codec,
      parameters: answers
    )
  }

  /// What the finished file is called, as far as anything knows yet.
  ///
  /// The template is the preset's own if it has one, otherwise the general one
  /// from Settings. Tokens that only a written file can answer are left in the
  /// name and filled in afterwards.
  private func outputName(
    for file: ProcessableFile,
    preset: RulePreset,
    context: NameTemplate.Static,
    extension ext: String,
    fallbackSuffix: String
  ) -> String {
    let template = preset.nameTemplate ?? settings.nameTemplate
    // A file's own name is kept to the letter: what is tidied off the end is what
    // a token with nothing to say leaves there.
    var name = template == "{name}" ? context.name : NameTemplate.resolve(template, with: context)

    // A template that said nothing keeps the old behaviour, where a resize
    // puts its size in the name.
    if name == context.name { name += fallbackSuffix }
    if name.isEmpty { name = context.name }

    return ext.isEmpty ? name : "\(name).\(ext)"
  }

  /// The same name again, now that the file exists and can answer the rest.
  ///
  /// Only when there is something left to answer: the usual template has no
  /// such tokens in it, and renaming a file for no reason is a way to lose one.
  private func settle(_ plan: OutputPlan, with result: ProcessingResult) throws -> OutputPlan {
    let ext = plan.finalURL.pathExtension
    let stem = plan.finalURL.deletingPathExtension().lastPathComponent
    guard NameTemplate.needsSecondPass(stem) else { return plan }

    let dynamic = NameTemplate.Dynamic(
      width: result.outputDimensions?.width,
      height: result.outputDimensions?.height,
      bytes: result.outputSize,
      quality: result.appliedQuality
    )
    var settled = NameTemplate.resolve(stem, with: plan.nameContext, and: dynamic)
    if settled.isEmpty { settled = plan.nameContext.name }

    let wanted = plan.finalURL.deletingLastPathComponent()
      .appendingPathComponent(ext.isEmpty ? settled : "\(settled).\(ext)")
    guard wanted != plan.finalURL else { return plan }

    // The name claimed before the conversion is given up in the same breath as
    // the new one is claimed, so nothing else can take it in between.
    let final = try reserveUniqueURL(wanted)
    if let reservation = plan.reservationURL, reservation != final {
      try? FileManager.default.removeItem(at: reservation)
    }

    var updated = plan
    updated.finalURL = final
    updated.reservationURL = final
    return updated
  }

  /// A resize puts its size in the name. Converting one picture to three sizes
  /// used to give `photo.jpg`, `photo 2.jpg` and `photo 3.jpg`, which says
  /// nothing about which is which.
  ///
  /// The size is the one made, and is said once: `qa1_600px.png` came out
  /// `qa1_600px-600`, and 1280 x 720 on a 6000 x 4000 picture, 1080 wide,
  /// was called `big-1280`.
  private static func sizeSuffix(for preset: RulePreset, file: ProcessableFile, name: String) -> String {
    // What the name it is given says already.
    let named = NameTokens.read(name + "." + file.url.pathExtension)
    // Two shares of one picture are two names as well.
    if let said = preset.actions.tools.first(where: \.saysASize) { return named.tools.contains(said) ? "" : "-" + said.word }
    guard let resize = preset.resize, let asked = resize.width ?? resize.height else { return "" }
    if let width = resize.width, NameTokens.widths(name + ".x") == [width] { return "" }
    return "-\(widthMade(by: resize, of: file) ?? asked)"
  }

  /// The width a box makes: the picture keeps its shape inside it. Nil where
  /// there is no box, or the picture's size is not known yet.
  private static func widthMade(by resize: ResizeSpec, of file: ProcessableFile) -> Int? {
    guard resize.fitMode == .proportional, let width = resize.width, let height = resize.height,
          var size = file.dimensions.map({ CGSize(width: $0.width, height: $0.height) }), size.width > 0, size.height > 0 else { return nil }
    // A photograph stored on its side is resized standing up.
    if let source = CGImageSourceCreateWithURL(file.url as CFURL, nil), ImageProcessor.orientation(of: source).rawValue > 4 {
      size = CGSize(width: size.height, height: size.width)
    }
    return Int((size.width * min(CGFloat(width) / size.width, CGFloat(height) / size.height)).rounded())
  }

  private static let backupStamp: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    // The clock on the wall, which is the one somebody looks for a backup
    // by: in UTC, one made at 03:33 in Venice was called 02:33.
    formatter.timeZone = .current
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter
  }()
}

/// Where a conversion's output goes, and what happens to the original.
private struct OutputPlan {
  /// Where the converted file ends up.
  var finalURL: URL
  /// The scratch file the conversion actually writes to.
  let workURL: URL
  /// A zero-byte file created to hold `finalURL`, cleaned up on failure.
  var reservationURL: URL?
  /// Whether this replaces a file the user already had.
  let replacesSource: Bool
  /// Whether the original should be removed once the output is in place.
  let removesSource: Bool
  /// What the name was built from, for the tokens only a finished file can
  /// answer.
  let nameContext: NameTemplate.Static
}
