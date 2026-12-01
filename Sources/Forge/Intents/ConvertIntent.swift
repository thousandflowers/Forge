import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Convert files from Shortcuts, using a preset saved in the app.
///
/// The engine and the presets are the ones the window and the command line
/// use, so a preset made once works in all three.
@available(macOS 13, *)
struct ConvertFilesIntent: AppIntent {
  static var title: LocalizedStringResource = "Convert Files"
  static var description = IntentDescription(
    "Convert files with one of Forge's presets, on this Mac."
  )

  @Parameter(title: "Files", supportedTypeIdentifiers: ["public.item"])
  var files: [IntentFile]

  @Parameter(title: "Preset", description: "The name of a preset saved in Forge.")
  var presetName: String

  @Parameter(title: "Save Into", description: "Folder to write the converted files into.")
  var destination: IntentFile?

  static var parameterSummary: some ParameterSummary {
    Summary("Convert \(\.$files) with \(\.$presetName)")
  }

  func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
    let written = try await Self.convert(
      files.map { (url: $0.fileURL, name: $0.filename) }, with: presetName, into: destination?.fileURL
    )
    return .result(value: written.map { IntentFile(fileURL: $0) })
  }

  /// What the action does, apart from how Shortcuts hands it its files: so it
  /// can be run where there is no Shortcuts, which is how it is tested.
  static func convert(
    _ files: [(url: URL?, name: String)],
    with presetName: String,
    into folder: URL?,
    persistence: PersistenceManager = .shared
  ) async throws -> [URL] {
    let presets = try await persistence.loadAllPresets()
    guard let preset = presets.first(where: {
      $0.name.caseInsensitiveCompare(presetName) == .orderedSame
    }) else {
      let names = presets.map(\.name).sorted().joined(separator: ", ")
      throw ConversionIntentError.noSuchPreset(asked: presetName, available: names)
    }

    guard let folder else {
      throw ConversionIntentError.noDestination
    }

    var sources: [ProcessableFile] = []
    var refused: [String] = []
    for file in files {
      guard let url = file.url, let source = try? ProcessableFile(url: url) else {
        refused.append(file.name)
        continue
      }
      sources.append(source)
    }
    guard !sources.isEmpty else { throw ConversionIntentError.nothingToConvert }
    // An automation that quietly converts seven of ten files is worse than one
    // that stops: nobody is watching it, and the three are never missed until
    // they are needed.
    guard refused.isEmpty else {
      throw ConversionIntentError.someRefused(names: refused.joined(separator: ", "))
    }

    let settings = AppSettings.load()
    let coordinator = ProcessingCoordinator(settings: settings, persistence: persistence)
    let collected = OutputCollector()

    let report = await Batch.run(
      sources,
      preset: preset,
      mode: .copyTo,
      destination: folder,
      limit: settings.maxConcurrentNative,
      coordinator: coordinator
    ) { event in
      // Every file, not the first: a preset asking for two formats handed the
      // Shortcut half of what it wrote.
      guard case .finished(_, _, _, let written, _) = event, !written.isEmpty else { return }
      written.forEach(collected.add)
    }

    guard report.failed == 0 else {
      throw ConversionIntentError.someFailed(count: report.failed)
    }
    return collected.all()
  }
}

@available(macOS 13, *)
enum ConversionIntentError: Error, CustomLocalizedStringResourceConvertible {
  case noSuchPreset(asked: String, available: String)
  case noDestination
  case nothingToConvert
  case someFailed(count: Int)
  case someRefused(names: String)

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .noSuchPreset(let asked, let available):
      return "Forge has no preset called “\(asked)”. It has: \(available)"
    case .noDestination:
      return "Choose a folder to save the converted files into."
    case .nothingToConvert:
      return "None of those files is one Forge can open."
    case .someFailed(let count):
      return "\(count) file\(count == 1 ? "" : "s") could not be converted."
    case .someRefused(let names):
      return "Forge cannot open \(names), so nothing was converted. Take them out of the list, or filter them in the shortcut."
    }
  }
}

/// Collects outputs from the batch, which reports them off the main actor.
private final class OutputCollector: @unchecked Sendable {
  private let lock = NSLock()
  private var urls: [URL] = []

  func add(_ url: URL) {
    lock.lock()
    urls.append(url)
    lock.unlock()
  }

  func all() -> [URL] {
    lock.lock()
    defer { lock.unlock() }
    return urls
  }
}

/// Makes the action discoverable in Shortcuts without the app being opened
/// first.
@available(macOS 13, *)
struct ForgeShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ConvertFilesIntent(),
      phrases: ["Convert files with \(.applicationName)"],
      shortTitle: "Convert Files",
      systemImageName: "hammer"
    )
  }
}
