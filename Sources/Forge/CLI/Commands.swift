import ArgumentParser
import Foundation
import UniformTypeIdentifiers

// MARK: - convert

extension ForgeCommand {
  @available(macOS 13, *)
struct Convert: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Convert files.",
      discussion: """
        Examples:
          forge convert *.png --to jpeg --quality 80 --out ./web
          forge convert photo.heic --preset "Web JPEG" --out ~/Desktop
          forge convert clip.mov --to mp4 --resize 1280x720 --out ./out
          forge convert clip.mov --to gif --out ./out
          forge convert clip.mov --do trim10-45 --do mute --out ./out
          forge convert thesis.pdf --do pages2-5 --out ./out
          forge convert scan.pdf --to txt --ocr-language it-IT --out ./text
          forge convert *.png --to jpeg --overwrite
          forge convert delivery_max10MB_privacy --dry-run
          forge convert shoot --preset "Web JPEG" --out ~/Desktop

        A folder is converted whole, into "name (Forge)" beside it (or under
        --out), laid out the same. The words in the names of the folders
        inside it are read like a file's own: delivery_max10MB_privacy makes
        every picture in it lighter than ten megabytes and takes the
        author and location out of every file that has any. Files nothing is asked of
        are copied as they are. A folder is never converted in place.
        """
    )

    @Argument(help: "Files or folders to convert.", completion: .file())
    var files: [String]

    @OptionGroup var recipe: RecipeOptions
    @OptionGroup var destination: DestinationOptions

    @Option(name: [.customShort("j"), .long], help: "How many files to convert at once.")
    var jobs: Int?

    @Flag(name: [.customShort("q"), .long], help: "Only report failures.")
    var quiet = false

    @Flag(name: .customLong("dry-run"), help: "Do the work on copies that are thrown away, and say where each file would go or why it would not. It takes as long as converting.")
    var dryRun = false

    private static func complain(_ line: String) {
      FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    /// What Settings offers for Conversions at once. 0 was taken and quietly
    /// made 1; more than 8, quietly 8.
    static let jobsRange = 1...8

    func validate() throws {
      if let jobs, !Self.jobsRange.contains(jobs) {
        throw ValidationError("--jobs takes \(Self.jobsRange.lowerBound) to \(Self.jobsRange.upperBound) files at once, as Settings does. Got \(jobs).")
      }
    }

    /// Each path once: the same file given twice, as `*.jpg photo.jpg` does,
    /// was converted twice.
    private static func once(_ paths: [String]) -> [String] {
      var seen: Set<String> = []
      return paths.filter { path in
        let first = seen.insert(URL(fileURLWithPath: path).resolvingSymlinksInPath().path).inserted
        if !first { complain(Reporter.note("\(path) was given more than once, and is converted once.")) }
        return first
      }
    }

    func run() async throws {
      guard !files.isEmpty else { throw ValidationError("No files given.") }
      // Asked before the files are looked at: what pandoc reads decides
      // whether an .rst or an .org is a file Forge knows. The tool can wait
      // for the answer; a window cannot, and uses whatever is known by then.
      _ = ExternalBridge.pandocFormats
      let saved = try await ForgeCommand.presets()
      let isFolder = { FolderPlan.isFolder(URL(fileURLWithPath: $0)) }
      var failed = 0
      let folders = files.filter(isFolder), loose = files.filter { !isFolder($0) }
      if !folders.isEmpty { failed += try await convert(folders: folders, saved: saved) }
      if !loose.isEmpty { failed += try await convert(files: loose, saved: saved) }
      if failed > 0 { throw ExitCode.failure }
    }

    private var settings: AppSettings {
      var settings = destination.settings
      if let jobs { settings.maxConcurrentNative = jobs }
      return settings
    }

    /// Each folder whole, through the plan the app uses.
    /// - Parameter persistence: where what was done is written down. Said, and
    ///   not assumed: a test of this wrote a line into the History of whoever
    ///   ran the tests, every time.
    func convert(folders: [String], saved: [RulePreset], persistence: PersistenceManager = .shared) async throws -> Int {
      guard !destination.overwrite, !destination.move else {
        throw ValidationError("A folder is never converted in place: what comes out goes into “name (Forge)” beside it, or under --out. Leave out --overwrite and --move.")
      }
      let base = recipe.anythingGiven ? try recipe.resolve(saved: saved) : nil
      let into = destination.out.map { URL(fileURLWithPath: $0) }
      var failed = 0
      for path in Self.once(folders) {
        let plan = try FolderPlan.make(URL(fileURLWithPath: path), preset: base, presets: saved, into: into)
        // Said before anything is done, in a dry run too: a word that is no
        // word was passed over in silence.
        plan.unread.map(Reporter.note).forEach(Self.complain)
        guard plan.toConvert > 0 else {
          Self.complain(Reporter.failed(path, "nothing in its name or its folders' names asks for anything. Give --preset or --to, or name it for what it wants, like \(plan.root.lastPathComponent)_privacy"))
          failed += 1
          continue
        }
        let presetId = recipe.preset == nil ? nil : base?.id
        if dryRun {
          let outcome = try await DryRun.folder(plan.root, preset: base, presets: saved, settings: settings, presetId: presetId)
          print("\(plan.root.path) → \(plan.output.path)")
          print(outcome.said)
          failed += outcome.failed
          continue
        }
        if let into { try DestinationOptions.ready(into) }
        let outcome = await plan.run(coordinator: ProcessingCoordinator(settings: settings, persistence: persistence), limit: settings.maxConcurrentNative,
                                     presetId: presetId)
        // stdout is what was made, as it is for files.
        print(plan.output.path)
        if !quiet { Self.complain(outcome.said) }
        failed += outcome.failed
      }
      return failed
    }

    func convert(files: [String], saved: [RulePreset], persistence: PersistenceManager = .shared) async throws -> Int {
      let (mode, outputURL) = try destination.resolve()
      let settings = settings
      // Nothing given: each file's name says what it wants, as it does in a
      // watched folder and in a folder given words.
      let preset = recipe.anythingGiven ? try recipe.resolve(saved: saved) : nil

      // Each path is taken on its own. One that could not be opened used to
      // stop the whole batch before anything was converted; it is now a
      // failure like any other, said, counted, and gone past.
      var jobs: [Batch.Job] = []
      var unasked: [ProcessableFile] = []
      var turnedAway = 0
      for path in Self.once(files) {
        do {
          let file = try ProcessableFile(url: URL(fileURLWithPath: path))
          guard let wanted = preset ?? Self.asked(by: file, saved: saved) else {
            unasked.append(file)
            continue
          }
          // The preset says which files it is for; the window only offers it
          // for those, and from here it was run on anything.
          guard wanted.accepts(file.url) else {
            Self.complain(Reporter.failed(file.fileName, "“\(wanted.name)” is not for this kind of file"))
            turnedAway += 1
            continue
          }
          jobs.append(Batch.Job(file: file, preset: wanted, destination: outputURL))
        } catch {
          Self.complain(Reporter.failed(path, error.localizedDescription))
          turnedAway += 1
        }
      }
      if jobs.isEmpty, turnedAway == 0, !unasked.isEmpty {
        throw ValidationError("\(RecipeOptions.nothingToDo), or put a word in the file's name, like photo_800px.jpg.")
      }
      for file in unasked { Self.complain(Reporter.skipped(file.fileName, "nothing in its name asks for anything")) }
      let sources = jobs.map(\.file)
      for note in recipe.notes(for: sources) { Self.complain(Reporter.note(note)) }
      if dryRun {
        let said = try await DryRun.files(jobs, mode: mode, settings: settings)
        said.made.forEach { print($0) }
        said.problems.forEach(Self.complain)
        return said.failed + turnedAway
      }

      if let outputURL { try DestinationOptions.ready(outputURL) }

      let reporter = Reporter(names: sources, quiet: quiet)
      var report = await Batch.run(
        jobs,
        mode: mode,
        limit: settings.maxConcurrentNative,
        coordinator: ProcessingCoordinator(settings: settings, persistence: persistence)
      ) { event in
        reporter.report(event)
      }
      report.failed += turnedAway
      report.skipped += unasked.count

      // To stderr, with the problems: stdout is the converted paths and
      // nothing else, so that `> converted.txt` is a list of files.
      if !quiet {
        report.backups.map(Reporter.backedUp).forEach(Self.complain)
        report.notes.map(Reporter.noted).forEach(Self.complain)
        Self.complain(Reporter.summary(report))
      }
      return report.failed
    }

    /// What a file's name asks of it, decided as a watched folder decides:
    /// its words, or a preset's own word. Nil where it asks nothing, or asks
    /// in a menu, which only the app has.
    private static func asked(by file: ProcessableFile, saved: [RulePreset]) -> RulePreset? {
      guard case .run(let preset) = Arrival.of(file.url, folderPreset: nil, presets: saved, onlyWhenRenamed: false) else { return nil }
      return preset
    }
  }
}

// MARK: - join

extension ForgeCommand {
  @available(macOS 13, *)
  struct Join: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Make several files into one, in the order given.",
      discussion: """
        PDFs and pictures become one PDF, films one film, recordings one recording.

          forge join cover.pdf chapter*.pdf --out ~/Desktop
          forge join *.jpg --as film --name holiday --out .
        """
    )

    @Argument(help: "Files to join.", completion: .file())
    var files: [String]

    @Option(name: .customLong("as"), help: "What to make. Without it, what the files suggest.")
    var kind: Joiner.Kind?

    @Option(name: [.customShort("o"), .long], help: "Folder to write into. Without it, beside the first file.")
    var out: String?

    @Option(help: "What to call it, without an extension.")
    var name: String?

    func run() async throws {
      let sources = try files.map { path in
        do { return try ProcessableFile(url: URL(fileURLWithPath: path)) } catch {
          throw CLIError("\(path): \(error.localizedDescription)")
        }
      }
      let possible = Joiner.kinds(for: sources)
      guard let chosen = kind ?? possible.first, possible.contains(chosen) else {
        throw CLIError(sources.count < 2 ? "Give at least two files to join." : "These files cannot be joined.")
      }
      let coordinator = ProcessingCoordinator(settings: AppSettings.load())
      print(try await coordinator.join(sources, as: chosen, into: out.map { URL(fileURLWithPath: $0) }, named: name).path)
    }
  }
}

extension Joiner.Kind: ExpressibleByArgument {}

// MARK: - the presets the tool knows

extension ForgeCommand {
  /// The saved presets, or the ones Forge starts with where none has been
  /// saved. The app writes its defaults the first time it opens, so on a Mac
  /// where only the tool had been used the README's own example -
  /// `--preset "Web JPEG"` - answered "Available: none".
  static func presets() async throws -> [RulePreset] {
    let saved = (try? await PersistenceManager.shared.loadAllPresets()) ?? []
    return saved.isEmpty ? await AppModel.defaultPresets : saved
  }
}

// MARK: - presets

extension ForgeCommand {
@available(macOS 13, *)
struct Presets: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List the presets Forge knows about.",
      discussion: "These are the same presets the app shows, so one saved in the window works here."
    )

    @Flag(help: "Print just the names, one per line, for scripting.")
    var namesOnly = false

    func run() async throws {
      let presets = try await ForgeCommand.presets().sorted { $0.name < $1.name }
      for file in await PersistenceManager.shared.presetFilesThatDoNotRead() {
        FileHandle.standardError.write(Data((Reporter.note("\(file) is in the presets folder and cannot be read as a preset") + "\n").utf8))
      }

      if namesOnly {
        presets.forEach { print($0.name) }
        return
      }

      let width = presets.map(\.name.count).max() ?? 0
      for preset in presets {
        let recipe = preset.actions.map(Self.describe).joined(separator: " · ")
        // Turned off in the app: it still runs by name, and says so here.
        let state = preset.isEnabled ? "" : "  (turned off in Forge)"
        print("\(preset.name.padding(toLength: width, withPad: " ", startingAt: 0))  \(recipe)\(state)")
      }
    }

    static func describe(_ operation: Operation) -> String {
      switch operation {
      case .convertFormat(let to):
        return FormatCatalog.name(for: to) ?? to.identifier.uppercased()
      case .resize(let width, let height, let mode):
        let size = "\(width.map(String.init) ?? "auto")×\(height.map(String.init) ?? "auto")"
        return "\(size) \(mode.title.lowercased())"
      case .quality(let level):
        return "q\(level)"
      case .filter(let type):
        return type.rawValue
      case .recognizeText(let languages):
        return languages.isEmpty ? "read text" : "read text (\(languages.joined(separator: ", ")))"
      case .encode(let codec):
        return codec.title
      case .film(let settings):
        return settings.summary
      case .tool(let tool):
        return tool.word
      case .limitSize(let bytes):
        return "under \(Int64(bytes).sizeText)"
      case .when(let condition, _, _):
        return "if \(condition.summary)"
      case .split(let branches):
        return "\(branches.count) copies"
      case .join:
        return "join"
      case .merge(let kind):
        return "merge into \(kind.title)"
      case .stripMetadata(let policy):
        return policy.chip
      }
    }
  }
}

// MARK: - formats

extension ForgeCommand {
  struct Formats: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Show what this Mac can read and write.",
      discussion: "Asked of ImageIO and AVFoundation at run time, so it is what your machine really supports."
    )

    @Flag(help: "Only list formats that can be written.")
    var writableOnly = false

    func run() throws {
      // Everything Forge converts, kind by kind: it used to list pictures,
      // sound and film and leave out documents, data, subtitles, models and
      // fonts, and whatever an installed tool adds.
      func row(_ title: String, _ extensions: [String]) {
        guard !extensions.isEmpty else { return }
        print("  \((title + ":").padding(toLength: 13, withPad: " ", startingAt: 0)) " + extensions.joined(separator: " "))
      }
      let pandoc = ExternalBridge.pandocFormats

      if !writableOnly {
        print("Read")
        for group in InputFormats.groups { row(group.kind.plural, group.extensions) }
        if !pandoc.read.isEmpty { row("pandoc", pandoc.read.sorted()) }
        print("")
        print("Text recognition (\(TextRecognizer.supportedLanguages.count) languages)")
        print("  " + TextRecognizer.supportedLanguages.joined(separator: " "))
        print("")
      }
      print("Write")
      for kind in Self.written { row(kind.title, kind.extensions) }
      if !pandoc.write.isEmpty { row("pandoc", pandoc.write.sorted()) }
      if ExternalTools.locate("ffmpeg") != nil {
        row("ffmpeg", ["sound and video into any container it writes, by extension (see `ffmpeg -muxers`)"])
      }
    }

    /// What is written, kind by kind and under the names Read uses. Sound and
    /// film with what ffmpeg adds: MP3 was missing from audio, and `--to mp3`
    /// works.
    static var written: [(title: String, extensions: [String])] {
      _ = ExternalBridge.ffmpegWrites  // asked now: the kinds below read only what it has said
      let own: [(ConvertKind, [OutputFormat])] = [
        (.image, OutputFormat.imagesWithTools), (.audio, OutputFormat.audio), (.video, OutputFormat.video),
        (.document, OutputFormat.documents), (.data, OutputFormat.data), (.subtitle, OutputFormat.subtitles),
        (.model, OutputFormat.models), (.font, OutputFormat.fonts),
      ]
      return own.map { kind, formats in
        let tools = [.audio, .video].contains(kind) ? OutputFormat.withTools(for: kind) : []
        let names = Set((formats + tools).compactMap { $0.type.flatMap(FormatCatalog.fileExtension(for:))?.lowercased() })
        return (kind.plural, names.sorted())
      }
    }

  }
}

// MARK: - watch

extension MonitoredFolder.Subfolders: ExpressibleByArgument {}

extension ForgeCommand {
  @available(macOS 13, *)
struct Watch: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Watch a folder and convert whatever lands in it.",
      discussion: """
        Runs in the foreground until interrupted. Files Forge writes itself are
        ignored, so the destination may sit inside the watched folder.

          forge watch ~/Desktop/incoming --preset "Web JPEG" --out ~/Desktop/web
          forge watch ~/Desktop --preset "Web JPEG" --out ~/Desktop --only-renamed
        """
    )

    @Argument(help: "Folder to watch.", completion: .directory)
    var folder: String

    @OptionGroup var recipe: RecipeOptions
    @OptionGroup var destination: DestinationOptions

    @Option(help: "Which subfolders are watched too: none, named (the ones whose names say what they want, like Trip_800px), or all.")
    var subfolders: MonitoredFolder.Subfolders?

    @Flag(help: "Also watch subfolders: the same as --subfolders all.")
    var recursive = false

    @Flag(help: "Leave every file alone but the ones whose names say what they want: photo_max2MB.heic, photo_privacy.heic, or a preset's own word.")
    var onlyRenamed = false

    var subfolderMode: MonitoredFolder.Subfolders { subfolders ?? (recursive ? .all : .none) }

    /// With `--only-renamed`: every subfolder watched wanted a rename
    /// everywhere, and still does; with the named ones, their names ask.
    var namedSubfoldersAsk: Bool { subfolderMode.namesAskedBefore }

    func validate() throws {
      if recursive, let subfolders, subfolders != .all {
        throw ValidationError("--recursive watches every subfolder and --subfolders \(subfolders.rawValue) does not: say one of them.")
      }
    }

    func run() async throws {
      let watched = URL(fileURLWithPath: folder)
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: watched.path, isDirectory: &isDirectory) else {
        throw CLIError("\(folder) does not exist.")
      }
      guard isDirectory.boolValue else { throw CLIError("\(folder) is not a folder.") }

      let (mode, outputURL) = try destination.resolve()
      // A file converted by hand can land beside its original. A folder that
      // is watched cannot be where its own results arrive unasked: said, as
      // it always had to be.
      if mode == .copyTo, outputURL == nil {
        throw ValidationError("Choose a destination: --out <folder>, or --overwrite to convert in place.")
      }
      _ = ExternalBridge.pandocFormats
      let saved = try await ForgeCommand.presets()
      let preset = try recipe.resolve(saved: saved)
      if let outputURL { try DestinationOptions.ready(outputURL) }

      let runner = WatchRunner(
        preset: preset,
        mode: mode,
        destination: outputURL,
        settings: destination.settings,
        others: saved,
        onlyWhenRenamed: onlyRenamed,
        namedSubfoldersAsk: namedSubfoldersAsk
      )
      try await runner.run(
        folder: MonitoredFolder(
          url: watched,
          ruleId: preset.id,
          destinationMode: mode,
          destinationURL: outputURL,
          subfolders: subfolderMode
        )
      )
    }
  }
}

// MARK: - Errors

struct CLIError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
