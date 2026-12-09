import Foundation
import UniformTypeIdentifiers

/// User-configurable settings.
///
/// Only settings that change what Forge does live here. The screen used to
/// offer a memory threshold, a metadata toggle, a notifications switch and a
/// processor switch, none of which were read anywhere.
struct AppSettings: Codable, Sendable, Equatable {
  /// How many files convert at once. Range 1-8.
  var maxConcurrentNative: Int = 2

  /// Keep a copy of the original before an in-place conversion replaces it.
  var createBackupBeforeOverwrite: Bool = true

  /// Post a notification when a batch finishes.
  var notifyWhenFinished: Bool = true
  /// What happens once everything in the list has been converted.
  var whenFinished: WhenFinished = .nothing

  enum WhenFinished: String, Codable, CaseIterable, Sendable {
    case nothing, show, sleep, quit

    var title: String {
      switch self {
      case .nothing: return "Do nothing"
      case .show: return "Show the files in the Finder"
      case .sleep: return "Put the Mac to sleep"
      case .quit: return "Quit Forge"
      }
    }
  }

  // MARK: - Without being asked
  //
  // All off until somebody turns them on: these work on files nobody handed
  // over.

  /// Make a picture that is copied smaller before it is pasted.
  var lighterClipboard: Bool = false
  /// Compress screen recordings when they finish.
  var lighterRecordings: Bool = false
  /// Turn HEIC, WebP and AVIF downloads into JPEGs.
  var friendlyDownloads: Bool = false
  /// Make a file renamed to another extension into that kind of file.
  var convertsRenames: Bool = false

  // MARK: - In hand

  /// Bring the menu up over a file dragged with the keys held.
  var dragMenu: Bool = false
  var dragMenuKeys: HoldKeys = .usual
  /// What brings the menu up: the keys held, or the file shaken. One or the other.
  enum DragMenuTrigger: String, Codable, CaseIterable, Sendable {
    case shift, shake

    /// The keys' own names where they are what brings it up.
    func title(keys: HoldKeys) -> String { self == .shift ? keys.names : "Shaking the file" }
    func caption(keys: HoldKeys) -> String {
      self == .shift ? "Hold \(keys.names) while you drag a file." : "Drag a file and shake it left and right."
    }
  }

  var dragMenuTrigger: DragMenuTrigger = .shift
  /// Open the notch for a file that is being dragged.
  var notchZone: Bool = false
  /// Where it is seen that something is being converted, and what came of it.
  /// In the notch, or in the menu bar of a Mac without one.
  var workSign: WorkSign = .notch

  /// The sign that joins a word to a file's name. Kept as it was typed.
  var wordMark: String = String(WordMark.usual)
  /// The sign in force: what was chosen, where a name can hold it.
  var mark: Character { WordMark.from(wordMark) ?? WordMark.usual }
  /// Names are read with it from here on.
  func takeEffect() {
    WordMark.current = mark
    DoThisTo.chosen = doThisTo
  }

  /// The round controls of the menu over a file, by kind: the words of its
  /// tools, in order. A kind not in it has the usual ones.
  var doThisTo: [String: [String]] = [:]

  enum WorkSign: String, Codable, CaseIterable, Sendable {
    case notch, menuBar, both, nowhere

    /// What there is to choose from, on a Mac with a notch and on one without.
    static func choices(hasNotch: Bool) -> [WorkSign] { hasNotch ? allCases : [.menuBar, .nowhere] }
    /// The one of those that it comes to.
    func shown(hasNotch: Bool) -> WorkSign { hasNotch || self == .nowhere ? self : .menuBar }

    var title: String {
      switch self {
      case .nowhere: return "Nowhere"
      case .menuBar: return "The hammer in the menu bar"
      case .notch: return "The notch"
      case .both: return "Both"
      }
    }

    /// What the choice does, said under it.
    var caption: String {
      switch self {
      case .notch: return "The notch shows a hammer while Forge works, then a check for what was done or a cross for what was not."
      case .menuBar: return "The hammer in the menu bar strikes while Forge works, then shows a check for what was done or a cross for what was not."
      case .both: return "The notch and the hammer in the menu bar both show it: a hammer while Forge works, then a check or a cross."
      case .nowhere: return "Nothing shows while Forge works."
      }
    }

    /// Where there is no notch, what was to be in it is in the menu bar.
    func showsHammer(hasNotch: Bool) -> Bool { self == .menuBar || self == .both || (self == .notch && !hasNotch) }
    func showsNotch(hasNotch: Bool) -> Bool { hasNotch && (self == .notch || self == .both) }
  }
  /// What came of a conversion, and where it is said.
  var resultStyle: ResultStyle = .whenNotDone

  enum ResultStyle: String, Codable, CaseIterable, Sendable {
    case corner, nearFile, notch, whenNotDone

    /// Where a card is drawn.
    enum Place: Equatable { case corner, nearFile, notch }

    var title: String {
      switch self {
      case .corner: return "A line in the corner"
      case .nearFile: return "Next to the file"
      case .notch: return "From the notch"
      case .whenNotDone: return "Only when something is not done"
      }
    }

    /// What the choice does, said under it.
    var caption: String {
      switch self {
      case .corner: return "The file's name in a corner of the screen, the words that were done in green and the others crossed out."
      case .nearFile: return "A small label beside the file in the Finder, with a check for what was done and a cross for what was not."
      case .notch: return "What was done comes out of the notch, or the top of the screen on a Mac without one."
      case .whenNotDone: return "Nothing when everything was done. When something was not, a line in the corner says what and why."
      }
    }

    /// Everything is shown, but what was all done when only the rest is asked for.
    func shows(_ card: ResultCard) -> Bool { self != .whenNotDone || !card.isAllDone }

    /// A question, or something to read, needs the room of the corner; what
    /// came of a conversion goes where it was asked to.
    func place(of card: ResultCard) -> Place {
      guard card.isOutcome else { return .corner }
      switch self {
      case .nearFile: return .nearFile
      case .notch: return .notch
      case .corner, .whenNotDone: return .corner
      }
    }
  }

  /// Where a card meant for beside the file goes when the Finder cannot say
  /// where the file is: not in front, not allowed to be asked, or not showing it.
  enum NearFileFallback: String, Codable, CaseIterable, Sendable {
    case corner, pointer

    var title: String { self == .corner ? "In the corner" : "Beside the pointer" }

    /// Beside the file where the Finder is in front and shows it; anywhere
    /// else, where this says.
    func spot(finderInFront: Bool, icon: NSRect?) -> NearFileSpot {
      guard finderInFront, let icon else { return self == .corner ? .corner : .pointer }
      return .file(icon)
    }
  }

  enum NearFileSpot: Equatable { case file(NSRect), corner, pointer }

  var nearFileFallback: NearFileFallback = .corner

  /// Apps the menu keeps out of, by bundle identifier.
  var dragMenuIgnored: [String] = []
  /// The presets in the menu, where they were chosen. None, and the menu goes by
  /// what is used.
  var menuPresets: [UUID] = []

  /// Chains History was told Not now about: not offered as a habit again.
  var habitsSetAside: [[Operation]] = []
  /// How History opens a row's pictures under the pointer.
  var historyPictures: HistoryPictures = .fan

  // MARK: - What everything starts from
  //
  // A preference here is what Forge does when a preset does not say otherwise.
  // Every one of them can be overridden on the preset, and again on the batch:
  // general, then specific, then this once.

  /// What resizing means when nobody says: fit inside, fill and crop, stretch,
  /// or pad out to the exact box.
  var defaultFitMode: ResizeFitMode = .proportional

  /// The quality used when a preset names none. 1-100.
  var defaultQuality: Int = 80

  /// How much of what a file says about its maker survives a conversion, when
  /// nothing more specific says otherwise.
  ///
  /// Defaults to keeping everything: a conversion that quietly drops what the
  /// original said is a conversion that lost something, and this is a choice
  /// rather than a default anybody should have made for them.
  var privacy: PrivacyPolicy = .keepAll

  /// The language spoken in recordings, when a conversion names none. Empty is
  /// the Mac's own.
  var spokenLanguage: String = ""

  /// How an output file is named. `{name}` is the original's name without its
  /// extension; a preset's parameters are available by their own keys, so a
  /// preset asking for a size ceiling under the key `maxsize` can be named
  /// `{name}_{maxsize}` and produce `holiday_10MB.jpg`.
  var nameTemplate: String = "{name}"

  /// Whether the window follows the Mac's appearance or picks one. Sheets and
  /// panels are translucent either way.
  var appearance: Appearance = .system

  /// Forge in the menu bar only: no icon in the Dock, and no place in ⌘Tab.
  var hidesDockIcon: Bool = false

  /// The chain a preset asked for, with the general preferences filled in
  /// wherever it did not say. A preference is only a preference if something
  /// actually reads it when nobody overrides it.
  ///
  /// - Parameter writing: what the chain ends up writing. Quality is only put
  ///   in for images: an audio encoder reads a quality as a bitrate, and Apple
  ///   Lossless refuses a bitrate outright — a general preference must not turn
  ///   a working conversion into a failure.
  func applyingDefaults(to operations: [Operation], writing target: UTType?) -> [Operation] {
    var chain = operations

    // The privacy level applies to everything with metadata in it, which is
    // every kind of file here - unlike quality, which is only meaningful where
    // something is re-encoded.
    let saysPrivacy = chain.contains { if case .stripMetadata = $0 { return true } else { return false } }
    if !saysPrivacy, privacy.removesSomething {
      chain.append(.stripMetadata(policy: privacy))
    }

    guard let target, FormatCatalog.isWritableImage(target) else { return chain }

    let saysQuality = chain.contains { if case .quality = $0 { return true } else { return false } }
    guard !saysQuality else { return chain }

    return chain + [.quality(level: defaultQuality)]
  }

  /// What is said is listened to in this language unless the chain says.
  func addingLanguage(to operations: [Operation], of source: UTType) -> [Operation] {
    guard !spokenLanguage.isEmpty, [.audio, .video].contains(ConvertKind(fileType: source)),
          !operations.contains(where: { $0.id == "ocr" }) else { return operations }
    return operations + [.recognizeText(languages: [spokenLanguage])]
  }

  // MARK: - Persistence

  private static let settingsKey = "ForgeSettings"

  static func load(from defaults: UserDefaults = .standard) -> AppSettings {
    let stored = defaults.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
    let settings = stored ?? AppSettings()
    settings.takeEffect()
    return settings
  }

  func save() throws {
    let data = try JSONEncoder().encode(self)
    UserDefaults.standard.set(data, forKey: Self.settingsKey)
    takeEffect()
  }
}

extension AppSettings {
  private enum CodingKeys: String, CodingKey {
    case maxConcurrentNative, createBackupBeforeOverwrite, notifyWhenFinished, whenFinished
    case defaultFitMode, defaultQuality, privacy, nameTemplate, appearance, hidesDockIcon
    case lighterClipboard, lighterRecordings, friendlyDownloads, convertsRenames
    case dragMenu, dragMenuKeys, dragMenuIgnored, menuPresets, spokenLanguage, notchZone, workSign, wordMark, resultStyle
    case habitsSetAside, historyPictures, nearFileFallback, dragMenuTrigger, doThisTo
  }

  /// Every key is optional on the way in. A setting added in a later version
  /// must not make an older settings file unreadable and throw the rest away.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let fresh = AppSettings()
    self.init()
    maxConcurrentNative = try c.decodeIfPresent(Int.self, forKey: .maxConcurrentNative) ?? fresh.maxConcurrentNative
    createBackupBeforeOverwrite = try c.decodeIfPresent(Bool.self, forKey: .createBackupBeforeOverwrite) ?? fresh.createBackupBeforeOverwrite
    notifyWhenFinished = try c.decodeIfPresent(Bool.self, forKey: .notifyWhenFinished) ?? fresh.notifyWhenFinished
    whenFinished = try c.decodeIfPresent(WhenFinished.self, forKey: .whenFinished) ?? fresh.whenFinished
    defaultFitMode = try c.decodeIfPresent(ResizeFitMode.self, forKey: .defaultFitMode) ?? fresh.defaultFitMode
    defaultQuality = try c.decodeIfPresent(Int.self, forKey: .defaultQuality) ?? fresh.defaultQuality
    privacy = try c.decodeIfPresent(PrivacyPolicy.self, forKey: .privacy) ?? fresh.privacy
    nameTemplate = try c.decodeIfPresent(String.self, forKey: .nameTemplate) ?? fresh.nameTemplate
    appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? fresh.appearance
    hidesDockIcon = try c.decodeIfPresent(Bool.self, forKey: .hidesDockIcon) ?? fresh.hidesDockIcon
    lighterClipboard = try c.decodeIfPresent(Bool.self, forKey: .lighterClipboard) ?? fresh.lighterClipboard
    lighterRecordings = try c.decodeIfPresent(Bool.self, forKey: .lighterRecordings) ?? fresh.lighterRecordings
    friendlyDownloads = try c.decodeIfPresent(Bool.self, forKey: .friendlyDownloads) ?? fresh.friendlyDownloads
    convertsRenames = try c.decodeIfPresent(Bool.self, forKey: .convertsRenames) ?? fresh.convertsRenames
    dragMenu = try c.decodeIfPresent(Bool.self, forKey: .dragMenu) ?? fresh.dragMenu
    dragMenuKeys = try c.decodeIfPresent(HoldKeys.self, forKey: .dragMenuKeys) ?? fresh.dragMenuKeys
    dragMenuTrigger = (try? c.decodeIfPresent(DragMenuTrigger.self, forKey: .dragMenuTrigger)).flatMap { $0 } ?? fresh.dragMenuTrigger
    dragMenuIgnored = try c.decodeIfPresent([String].self, forKey: .dragMenuIgnored) ?? fresh.dragMenuIgnored
    notchZone = try c.decodeIfPresent(Bool.self, forKey: .notchZone) ?? fresh.notchZone
    workSign = try c.decodeIfPresent(WorkSign.self, forKey: .workSign) ?? fresh.workSign
    wordMark = try c.decodeIfPresent(String.self, forKey: .wordMark) ?? fresh.wordMark
    // A style from another version is not worth every other setting.
    // Settings that say nothing of it, or nothing known here, are somebody's
    // from before, who saw a line in the corner: kept. Only a Mac with no
    // settings at all starts quiet, with what `AppSettings()` says.
    resultStyle = (try? c.decodeIfPresent(ResultStyle.self, forKey: .resultStyle)).flatMap { $0 } ?? .corner
    nearFileFallback = (try? c.decodeIfPresent(NearFileFallback.self, forKey: .nearFileFallback)).flatMap { $0 } ?? fresh.nearFileFallback
    menuPresets = try c.decodeIfPresent([UUID].self, forKey: .menuPresets) ?? fresh.menuPresets
    spokenLanguage = try c.decodeIfPresent(String.self, forKey: .spokenLanguage) ?? fresh.spokenLanguage
    // A chain written by a later version is not worth every other setting.
    habitsSetAside = (try? c.decodeIfPresent([[Operation]].self, forKey: .habitsSetAside)).flatMap { $0 } ?? fresh.habitsSetAside
    // A way from another version is not worth every other setting.
    historyPictures = (try? c.decodeIfPresent(HistoryPictures.self, forKey: .historyPictures)).flatMap { $0 } ?? fresh.historyPictures
    doThisTo = (try? c.decodeIfPresent([String: [String]].self, forKey: .doThisTo)).flatMap { $0 } ?? fresh.doThisTo
  }
}
