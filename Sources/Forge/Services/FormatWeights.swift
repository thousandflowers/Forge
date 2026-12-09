import Foundation
import UniformTypeIdentifiers

/// What each format would make of a file, found by making it, as the menu over
/// a file finds it. One picture at a time: a batch, a film or a sound would
/// take as long to weigh as to convert.
@MainActor
enum FormatWeights {
  /// The file to weigh, where there is one: a single picture.
  static func file(among files: [ProcessableFile]) -> ProcessableFile? {
    guard files.count == 1, let file = files.first, file.convertKind == .image else { return nil }
    return file
  }

  /// Each format tried on the file with the other steps, a few at a time, as
  /// the menu tries them. A format that cannot be made has no weight.
  static func measure(
    _ formats: [UTType], with steps: [Operation], of file: ProcessableFile, by preview: @escaping AskCenter.Preview
  ) async -> [UTType: Int64] {
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("ForgeWeights-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    var weights: [UTType: Int64] = [:]
    var left = formats[...]
    while !left.isEmpty, !Task.isCancelled {
      let batch = left.prefix(AskSession.atOnce)
      left = left.dropFirst(batch.count)
      await withTaskGroup(of: (UTType, Int64?).self) { group in
        for format in batch {
          group.addTask { @MainActor in
            let folder = scratch.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let preset = RulePreset(name: "Weighed", description: "", category: .image, actions: [.convertFormat(to: format)] + steps)
            let made = try? await preview(file, preset, folder)
            return (format, made?.outputSize)
          }
        }
        for await (format, bytes) in group { weights[format] = bytes }
      }
    }
    return weights
  }
}
