import Foundation
import UniformTypeIdentifiers

// MARK: - Operation

/// Individual transformation operation to apply to a file
enum Operation: Codable, Hashable, Identifiable, Sendable {
  case convertFormat(to: UTType)
  case resize(width: Int?, height: Int?, fitMode: ResizeFitMode)
  case quality(level: Int)           // 1-100
  case filter(type: FilterType)
  /// Read the text out of an image. Empty languages lets Vision decide.
  case recognizeText(languages: [String])
  /// Encode with a specific codec, where the container allows more than one.
  case encode(codec: Codec)
  /// How a film is written, down to the last setting. ffmpeg's work.
  case film(FilmSettings)
  /// Come out no larger than this many bytes, whatever it takes.
  ///
  /// Unlike quality, this is a promise about the result rather than a setting
  /// handed to the encoder: the file is written, measured, and written again
  /// lower until it fits.
  case limitSize(bytes: Int)
  /// Leave out what the file says about the person, the device and the moment.
  ///
  /// A step in the chain like any other, so it can come from Settings, from a
  /// preset, from a batch, or from the filename - and so history records that
  /// it happened.
  case stripMetadata(policy: PrivacyPolicy)
  /// Cut, turned, sped up, taken apart: what is done to it, rather than what
  /// it becomes.
  case tool(Tool)
  /// One of two chains, decided per file: too big goes one way, the rest the
  /// other.
  case when(Condition, then: [Operation], otherwise: [Operation])
  /// Every branch on its own copy of the file. One preset, several outputs,
  /// each down its own path.
  case split([Branch])
  /// The arms of a split rejoin here: what follows runs on every copy, the
  /// copies staying separate files. A marker for the editor; the chain runs
  /// the same with or without it.
  case join
  /// The copies from a split become one file.
  case merge(MergeKind)

  /// A short name for the action, as the editor lists it.
  var title: String {
    switch self {
    case .when(let condition, _, _): return "If \(condition.summary)"
    case .split(let branches): return "Split into \(branches.count) copies"
    case .join: return "Paths rejoin"
    case .merge(let kind): return "Merge into \(kind.title)"
    case .convertFormat: return "Convert format"
    case .resize(_, _, let mode): return mode == .cropCenter ? "Crop" : "Resize"
    case .quality: return "Quality"
    case .filter: return "Filter"
    case .recognizeText: return "Read the text"
    case .encode: return "Codec"
    case .film: return "Video settings"
    case .limitSize: return "Max file size"
    case .stripMetadata: return "Remove author and location"
    case .tool(let tool): return tool.title
    }
  }

  var symbol: String {
    switch self {
    case .convertFormat: return "arrow.triangle.2.circlepath"
    case .resize(_, _, let mode): return mode == .cropCenter ? "crop" : "aspectratio"
    case .quality: return "dial.medium"
    case .filter: return "camera.filters"
    case .recognizeText: return "text.viewfinder"
    case .encode: return "cpu"
    case .film: return "film"
    case .limitSize: return "arrow.down.right.and.arrow.up.left"
    case .stripMetadata(let policy): return policy.symbol
    case .tool(let tool): return tool.kind.symbol
    case .when: return "arrow.triangle.branch"
    case .split: return "square.split.2x1"
    case .join: return "arrow.triangle.merge"
    case .merge: return "doc.on.doc"
    }
  }

  var id: String {
    switch self {
    case .convertFormat: return "convert"
    case .resize: return "resize"
    case .quality: return "quality"
    case .filter: return "filter"
    case .recognizeText: return "ocr"
    case .encode: return "codec"
    case .film: return "film"
    case .limitSize: return "limitSize"
    case .stripMetadata: return "privacy"
    case .tool(let tool): return "tool.\(tool.slot)"
    case .when: return "when"
    case .split: return "split"
    case .join: return "join"
    case .merge: return "merge"
    }
  }


  /// Every step under this one, branches included, in order. For anything
  /// that reads a chain flat: what format it writes, which chips to show.
  var leaves: [Operation] {
    switch self {
    case .when(_, let then, let otherwise): return (then + otherwise).flatMap(\.leaves)
    case .split(let branches): return branches.flatMap { $0.actions.flatMap(\.leaves) }
    case .join, .merge: return []
    default: return [self]
    }
  }
}

/// What the copies from a split become when they are merged.
enum MergeKind: String, Codable, CaseIterable, Sendable {
  case pdf

  var title: String {
    switch self {
    case .pdf: return "one PDF"
    }
  }
}

/// One path out of a split: a name, so its output can be told apart, and
/// the steps down it.
struct Branch: Codable, Hashable, Sendable {
  var name: String
  var actions: [Operation] = []
}

/// Something true or false about a file before it is converted.
extension Condition {
  /// The same condition asked of something else, with whatever no longer
  /// applies to it put right.
  func testing(_ subject: Subject) -> Condition {
    var changed = self
    changed.subject = subject
    // A comparison the new subject cannot make is swapped for its first.
    if !subject.comparisons.contains(changed.comparison), let first = subject.comparisons.first {
      changed.comparison = first
    }
    if subject == .kind, changed.kind == nil { changed.kind = .image }
    return changed
  }
}

struct Condition: Codable, Hashable, Sendable {
  enum Subject: String, Codable, CaseIterable, Sendable {
    case any, name, folder, kind, fileExtension, fileSize, longestSide, width, height

    var title: String {
      switch self {
      case .any: return "Any file"
      case .name: return "Name"
      case .folder: return "Folder"
      case .kind: return "Kind"
      case .fileExtension: return "Extension"
      case .fileSize: return "File size"
      case .longestSide: return "Longest side"
      case .width: return "Width"
      case .height: return "Height"
      }
    }

    var unit: String {
      switch self {
      case .longestSide, .width, .height: return "px"
      case .fileSize: return "MB"
      default: return ""
      }
    }

    var isNumeric: Bool { [.fileSize, .longestSide, .width, .height].contains(self) }

    /// The comparisons that make sense for this subject.
    var comparisons: [Comparison] {
      switch self {
      case .any: return []
      case .name, .folder: return [.equals, .differs, .contains, .startsWith, .endsWith]
      case .fileExtension, .kind: return [.equals, .differs]
      case .fileSize, .longestSide, .width, .height: return [.greaterThan, .lessThan, .equals, .differs]
      }
    }
  }

  enum Comparison: String, Codable, CaseIterable, Sendable {
    case greaterThan, lessThan, equals, differs, contains, startsWith, endsWith

    var title: String {
      switch self {
      case .greaterThan: return "is more than"
      case .lessThan: return "is less than"
      case .equals: return "is"
      case .differs: return "is not"
      case .contains: return "contains"
      case .startsWith: return "starts with"
      case .endsWith: return "ends with"
      }
    }
  }

  var subject: Subject = .longestSide
  var comparison: Comparison = .greaterThan
  /// Pixels or megabytes, depending on the subject.
  var value: Double = 2000
  /// The text, for name, folder and extension. Case does not matter. Empty
  /// to start with: "png" was the starting text for every subject, so a new
  /// test read "Name is png". The field's placeholder suggests one instead.
  var text: String = ""
  /// The kind, for `.kind`.
  var kind: ConvertKind? = nil

  /// Whether the file passes. A measure the file cannot give - a video's
  /// width before its tracks are read - fails rather than guesses.
  func holds(for file: ProcessableFile) -> Bool {
    switch subject {
    case .any:
      return true
    case .name:
      return matches(file.url.deletingPathExtension().lastPathComponent)
    case .folder:
      return matches(file.url.deletingLastPathComponent().lastPathComponent)
    case .fileExtension:
      // One format, two spellings: a test for "jpeg" passed over photo.jpg, and
      // one for "tif" over scan.tiff.
      guard !needle.isEmpty else { return true }
      let same = Self.spelling(of: file.url.pathExtension) == Self.spelling(of: needle)
      return comparison == .differs ? !same : same
    case .kind:
      let same = ConvertKind(fileType: file.fileType) == kind
      return comparison == .differs ? !same : same
    case .fileSize:
      return compare(Double(file.fileSize) / 1_000_000)
    case .width:
      guard let size = file.dimensions else { return false }
      return compare(Double(size.width))
    case .height:
      guard let size = file.dimensions else { return false }
      return compare(Double(size.height))
    case .longestSide:
      guard let size = file.dimensions else { return false }
      return compare(Double(max(size.width, size.height)))
    }
  }

  /// The extension macOS itself prefers for whatever this one names, so that
  /// every spelling of a format compares equal. One it does not know stays as
  /// it is.
  private static func spelling(of fileExtension: String) -> String {
    let lowered = fileExtension.lowercased()
    return UTType(filenameExtension: lowered)?.preferredFilenameExtension ?? lowered
  }

  private var needle: String {
    text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
  }

  private func matches(_ candidate: String) -> Bool {
    // No text yet is no test yet: an empty "Name is" left every file alone,
    // silently, in a preset saved before the field was filled in.
    guard !needle.isEmpty else { return true }
    let haystack = candidate.lowercased()
    switch comparison {
    case .equals: return haystack == needle
    case .differs: return haystack != needle
    case .contains: return haystack.contains(needle)
    case .startsWith: return haystack.hasPrefix(needle)
    case .endsWith: return haystack.hasSuffix(needle)
    case .greaterThan, .lessThan: return false
    }
  }

  private func compare(_ measured: Double) -> Bool {
    switch comparison {
    case .greaterThan: return measured > value
    case .lessThan: return measured < value
    case .equals: return measured == value
    case .differs: return measured != value
    case .contains, .startsWith, .endsWith: return false
    }
  }

  /// "longest side is more than 2000 px", as the block titles itself.
  var summary: String {
    switch subject {
    case .any:
      return "any file"
    case .kind:
      return "kind \(comparison.title) \(kind?.title ?? "…")"
    case .name, .folder, .fileExtension:
      let what = subject == .fileExtension ? ".\(needle)" : "“\(text)”"
      return "\(subject.title.lowercased()) \(comparison.title) \(what)"
    case .fileSize, .longestSide, .width, .height:
      return "\(subject.title.lowercased()) \(comparison.title) \(Self.number(value)) \(subject.unit)"
    }
  }

  /// What this file is, in the condition's own terms - "Longest side is
  /// 300 px" - so a file left alone says why next to what was asked.
  func measured(in file: ProcessableFile) -> String {
    let what = subject.title
    switch subject {
    case .any:
      return "Any file"
    case .name:
      return "\(what) is “\(file.url.deletingPathExtension().lastPathComponent)”"
    case .folder:
      return "\(what) is “\(file.url.deletingLastPathComponent().lastPathComponent)”"
    case .fileExtension:
      return "\(what) is .\(file.url.pathExtension.lowercased())"
    case .kind:
      return "\(what) is \(ConvertKind(fileType: file.fileType)?.title ?? "unknown")"
    case .fileSize:
      return "\(what) is \(Self.number(Double(file.fileSize) / 1_000_000)) MB"
    case .width, .height, .longestSide:
      guard let size = file.dimensions else { return "\(what) could not be measured" }
      let side = subject == .width ? size.width : subject == .height ? size.height : max(size.width, size.height)
      return "\(what) is \(side) px"
    }
  }

  /// Whole numbers without a point, the rest to one decimal: "5", "2.3".
  private static func number(_ value: Double) -> String {
    let tenth = (value * 10).rounded() / 10
    return tenth == tenth.rounded() ? String(Int(tenth)) : String(tenth)
  }
}

/// A chain made flat for one file: the chains that run, and whether what
/// they write is merged into one file afterwards.
struct Resolution {
  var chains: [(branch: String?, actions: [Operation])]
  var merge: MergeKind?
}

extension Array where Element == Operation {
  /// The flat chains this chain becomes for one file: every `when` decided,
  /// every `split` fanned out, a join passed over, a merge noted. One chain
  /// and no branch name is the ordinary case; more than one means more than
  /// one file comes out.
  func resolved(for file: ProcessableFile) -> Resolution {
    var merge: MergeKind?
    var chains: [(branch: String?, actions: [Operation])] = [(nil, [])]
    for operation in self {
      switch operation {
      case .join:
        continue
      case .merge(let kind):
        merge = kind
      case .when(let condition, let then, let otherwise):
        let taken = (condition.holds(for: file) ? then : otherwise).resolved(for: file).chains
        chains = chains.flatMap { chain in taken.map { (Self.join(chain.branch, $0.branch), chain.actions + $0.actions) } }
      case .split(let branches):
        chains = chains.flatMap { chain in
          branches.flatMap { branch in
            branch.actions.resolved(for: file).chains.map { (Self.join(Self.join(chain.branch, branch.name), $0.branch), chain.actions + $0.actions) }
          }
        }
      default:
        chains = chains.map { ($0.branch, $0.actions + [operation]) }
      }
    }
    return Resolution(chains: chains, merge: merge)
  }

  private static func join(_ a: String?, _ b: String?) -> String? {
    [a, b].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "-").nilIfEmpty
  }
}

private extension String {
  var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Codable

extension Operation {
  private enum CodingKeys: String, CodingKey {
    case kind, format, width, height, fitMode, level, filter, languages, codec, bytes, privacy, film, word
    case condition, then, otherwise, branches, mergeKind
  }

  private enum Kind: String, Codable {
    case convertFormat, resize, quality, filter, recognizeText, encode, film, limitSize, stripMetadata, tool
    case when, split, join, merge
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .convertFormat:
      self = .convertFormat(to: try container.decode(UTType.self, forKey: .format))
    case .resize:
      self = .resize(
        width: try container.decodeIfPresent(Int.self, forKey: .width),
        height: try container.decodeIfPresent(Int.self, forKey: .height),
        fitMode: try container.decodeIfPresent(ResizeFitMode.self, forKey: .fitMode) ?? .proportional
      )
    case .quality:
      self = .quality(level: try container.decode(Int.self, forKey: .level))
    case .filter:
      self = .filter(type: try container.decode(FilterType.self, forKey: .filter))
    case .recognizeText:
      self = .recognizeText(languages: try container.decodeIfPresent([String].self, forKey: .languages) ?? [])
    case .encode:
      self = .encode(codec: try container.decode(Codec.self, forKey: .codec))
    case .film:
      self = .film(try container.decode(FilmSettings.self, forKey: .film))
    case .limitSize:
      self = .limitSize(bytes: try container.decode(Int.self, forKey: .bytes))
    case .stripMetadata:
      self = .stripMetadata(policy: try container.decode(PrivacyPolicy.self, forKey: .privacy))
    case .tool:
      let word = try container.decode(String.self, forKey: .word)
      guard let tool = Tool(word: word) else {
        throw DecodingError.dataCorruptedError(forKey: .word, in: container, debugDescription: "No tool is called “\(word)”")
      }
      self = .tool(tool)
    case .when:
      self = .when(
        try container.decode(Condition.self, forKey: .condition),
        then: try container.decodeIfPresent([Operation].self, forKey: .then) ?? [],
        otherwise: try container.decodeIfPresent([Operation].self, forKey: .otherwise) ?? []
      )
    case .split:
      self = .split(try container.decodeIfPresent([Branch].self, forKey: .branches) ?? [])
    case .join:
      self = .join
    case .merge:
      self = .merge(try container.decodeIfPresent(MergeKind.self, forKey: .mergeKind) ?? .pdf)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .convertFormat(let to):
      try container.encode(Kind.convertFormat, forKey: .kind)
      try container.encode(to, forKey: .format)
    case .resize(let width, let height, let fitMode):
      try container.encode(Kind.resize, forKey: .kind)
      try container.encodeIfPresent(width, forKey: .width)
      try container.encodeIfPresent(height, forKey: .height)
      try container.encode(fitMode, forKey: .fitMode)
    case .quality(let level):
      try container.encode(Kind.quality, forKey: .kind)
      try container.encode(level, forKey: .level)
    case .filter(let type):
      try container.encode(Kind.filter, forKey: .kind)
      try container.encode(type, forKey: .filter)
    case .recognizeText(let languages):
      try container.encode(Kind.recognizeText, forKey: .kind)
      try container.encode(languages, forKey: .languages)
    case .encode(let codec):
      try container.encode(Kind.encode, forKey: .kind)
      try container.encode(codec, forKey: .codec)
    case .film(let settings):
      try container.encode(Kind.film, forKey: .kind)
      try container.encode(settings, forKey: .film)
    case .limitSize(let bytes):
      try container.encode(Kind.limitSize, forKey: .kind)
      try container.encode(bytes, forKey: .bytes)
    case .stripMetadata(let policy):
      try container.encode(Kind.stripMetadata, forKey: .kind)
      try container.encode(policy, forKey: .privacy)
    case .tool(let tool):
      try container.encode(Kind.tool, forKey: .kind)
      try container.encode(tool.word, forKey: .word)
    case .when(let condition, let then, let otherwise):
      try container.encode(Kind.when, forKey: .kind)
      try container.encode(condition, forKey: .condition)
      try container.encode(then, forKey: .then)
      try container.encode(otherwise, forKey: .otherwise)
    case .split(let branches):
      try container.encode(Kind.split, forKey: .kind)
      try container.encode(branches, forKey: .branches)
    case .join:
      try container.encode(Kind.join, forKey: .kind)
    case .merge(let kind):
      try container.encode(Kind.merge, forKey: .kind)
      try container.encode(kind, forKey: .mergeKind)
    }
  }
}

// MARK: - Supporting Types

enum ResizeFitMode: String, Codable, Hashable, CaseIterable, Sendable {
  case proportional    // Scale to fit within bounds, preserve aspect ratio
  case cropCenter      // Scale to fill, then crop center
  case stretch         // Stretch to exact dimensions (distorts)
  case pad             // Scale to fit, pad with background

  /// What each one does, said the way somebody choosing would say it.
  var title: String {
    switch self {
    case .proportional: return "Fit inside"
    case .cropCenter: return "Fill and crop"
    case .stretch: return "Stretch"
    case .pad: return "Pad out"
    }
  }

  /// What it does to a picture made into a box, said after its size:
  /// `a 1080 × 1080 JPEG, cut from the middle`. Nil where it only scales.
  var outcome: String? {
    switch self {
    case .proportional: return nil
    case .cropCenter: return "cut from the middle"
    case .stretch: return "stretched"
    case .pad: return "padded out"
    }
  }
}

enum FilterType: String, Codable, Hashable, CaseIterable, Sendable {
  case grayscale
  case sepia
  case blur
  case sharpen
  case invert
}
