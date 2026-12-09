import AVFoundation
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Takes the identifying parts out of a file, and leaves the parts that make it
/// look like itself.
///
/// Everything here is a list rather than a chain of `if`s about formats: what
/// counts as a location, what counts as identifying, and what is never dropped.
/// A tag that is on no list is carried across, which is the safe direction - a
/// conversion that quietly loses something is worse than one that keeps too
/// much, and the level is what the user chose.
enum PrivacyFilter {

  /// What the chain asks for. The most thorough thing said wins: a preset
  /// asking to remove the location and a filename asking to remove everything
  /// means everything.
  static func policy(in operations: [Operation]) -> PrivacyPolicy {
    operations
      .compactMap { if case .stripMetadata(let policy) = $0 { return policy } else { return nil } }
      .max { $0.thoroughness < $1.thoroughness } ?? .keepAll
  }

  // MARK: - Images

  /// Never dropped, at any level.
  ///
  /// Orientation says which way up the photograph is; the profile says what its
  /// colours mean. A file without them is not a more private version of itself,
  /// it is a broken version of itself.
  static let alwaysKept: Set<String> = [
    kCGImagePropertyOrientation as String,
    kCGImagePropertyProfileName as String,
    kCGImagePropertyColorModel as String,
    kCGImagePropertyDepth as String,
    kCGImagePropertyHasAlpha as String,
    kCGImagePropertyDPIWidth as String,
    kCGImagePropertyDPIHeight as String,
    kCGImagePropertyPixelWidth as String,
    kCGImagePropertyPixelHeight as String,
  ]

  /// Where the picture was taken.
  private static let locationBlocks: Set<String> = [
    kCGImagePropertyGPSDictionary as String,
  ]

  /// Whole blocks that exist to say who, what and when.
  /// The place by name. A photo app that knows the coordinates usually writes
  /// the city beside them, and taking one without the other left "Venezia,
  /// Dorsoduro" in a file whose location had been removed.
  private static let locationIPTC: Set<String> = [
    kCGImagePropertyIPTCCity as String,
    kCGImagePropertyIPTCSubLocation as String,
    kCGImagePropertyIPTCProvinceState as String,
    kCGImagePropertyIPTCCountryPrimaryLocationCode as String,
    kCGImagePropertyIPTCCountryPrimaryLocationName as String,
    kCGImagePropertyIPTCContentLocationCode as String,
    kCGImagePropertyIPTCContentLocationName as String,
  ]

  /// What a PNG says about its maker in its own words. Not EXIF, so none of
  /// the lists above saw it, and ImageIO writes it out again as XMP in
  /// whatever format is asked for. The rest of the block is how the picture is
  /// drawn - gamma, chromaticities, interlacing - and stays.
  private static let identifyingPNG: Set<String> = [
    kCGImagePropertyPNGAuthor as String,
    kCGImagePropertyPNGCopyright as String,
    kCGImagePropertyPNGSoftware as String,
    kCGImagePropertyPNGDescription as String,
    kCGImagePropertyPNGTitle as String,
    kCGImagePropertyPNGComment as String,
    kCGImagePropertyPNGCreationTime as String,
    kCGImagePropertyPNGModificationTime as String,
    kCGImagePropertyPNGDisclaimer as String,
    kCGImagePropertyPNGSource as String,
    kCGImagePropertyPNGWarning as String,
  ]

  private static let identifyingBlocks: Set<String> = [
    kCGImagePropertyIPTCDictionary as String,
    kCGImagePropertyExifAuxDictionary as String,
  ]

  /// Tags inside the EXIF block that identify a device, a person or a moment.
  private static let identifyingExif: Set<String> = [
    kCGImagePropertyExifDateTimeOriginal as String,
    kCGImagePropertyExifDateTimeDigitized as String,
    kCGImagePropertyExifSubsecTime as String,
    kCGImagePropertyExifSubsecTimeOriginal as String,
    kCGImagePropertyExifSubsecTimeDigitized as String,
    kCGImagePropertyExifBodySerialNumber as String,
    kCGImagePropertyExifLensSerialNumber as String,
    kCGImagePropertyExifLensMake as String,
    kCGImagePropertyExifLensModel as String,
    kCGImagePropertyExifCameraOwnerName as String,
    kCGImagePropertyExifUserComment as String,
    kCGImagePropertyExifMakerNote as String,
    kCGImagePropertyExifImageUniqueID as String,
  ]

  /// The same, in the TIFF block, which is where a camera writes its name.
  private static let identifyingTIFF: Set<String> = [
    kCGImagePropertyTIFFMake as String,
    kCGImagePropertyTIFFModel as String,
    kCGImagePropertyTIFFSoftware as String,
    kCGImagePropertyTIFFArtist as String,
    kCGImagePropertyTIFFCopyright as String,
    kCGImagePropertyTIFFDateTime as String,
    kCGImagePropertyTIFFHostComputer as String,
    // The caption and the document's name: free text, and the likeliest place
    // for "Mario's house".
    kCGImagePropertyTIFFImageDescription as String,
    kCGImagePropertyTIFFDocumentName as String,
  ]

  /// How the block a maker keeps its own notes in is called: `{MakerApple}`,
  /// `{MakerCanon}`. The maker is in the name.
  private static let makersOwn = "{Maker"

  /// Whatever the chain says to leave behind, minus the two things that are
  /// never left behind, and the one thing each word of its own says to leave.
  static func filter(_ properties: [CFString: Any], by operations: [Operation]) -> [CFString: Any] {
    let kept = filter(filter(properties, to: policy(in: operations)), toWithin: roughness(in: operations))
    return filter(kept, without: parts(in: operations))
  }

  /// The properties to write, given the ones that were read.
  static func filter(
    _ properties: [CFString: Any],
    to policy: PrivacyPolicy
  ) -> [CFString: Any] {
    guard policy.removesSomething else { return properties }

    var kept: [CFString: Any] = [:]
    for (key, value) in properties {
      let name = key as String
      if alwaysKept.contains(name) {
        kept[key] = value
        continue
      }
      if locationBlocks.contains(name) { continue }
      if policy == .stripLocation {
        kept[key] = name == kCGImagePropertyIPTCDictionary as String ? strip(locationIPTC, from: value) : value
        continue
      }
      if identifyingBlocks.contains(name) { continue }
      // A maker note is whatever the camera felt like writing, under a key
      // named after the camera. Listing the cameras would be a list nobody can
      // finish; the shape of the key is the rule.
      if name.hasPrefix(makersOwn) { continue }

      if name == kCGImagePropertyExifDictionary as String {
        kept[key] = strip(identifyingExif, from: value)
      } else if name == kCGImagePropertyTIFFDictionary as String {
        kept[key] = strip(identifyingTIFF, from: value)
      } else if name == kCGImagePropertyPNGDictionary as String {
        kept[key] = strip(identifyingPNG, from: value)
      } else {
        kept[key] = value
      }
    }
    // And whatever one of the words takes, all of it takes: a serial
    // number in a block no list here names, as a DNG's is.
    // Of all of it, that is: asked only about the place, only the place goes.
    return policy == .stripAll ? filter(kept, without: Set(Tool.Without.allCases)) : kept
  }

  // MARK: - One thing at a time

  /// What each word takes, block by block: `_nodate` the dates and nothing
  /// else, wherever a date is written.
  ///
  /// The place has no line here because it is a block of its own, and the
  /// serial numbers have a rule beside their list: see `filter(_:without:)`.
  private static let taken: [Tool.Without: [String: Set<String>]] = [
    // What the camera is called. Its serial numbers are another word's, and
    // how long and how fast its lens is are numbers, and no name.
    .camera: [
      kCGImagePropertyTIFFDictionary as String: [
        kCGImagePropertyTIFFMake as String,
        kCGImagePropertyTIFFModel as String,
        // Where a phone says what it is a second time: "iPhone 15 Pro".
        kCGImagePropertyTIFFHostComputer as String,
      ],
      kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifMakerNote as String],
      kCGImagePropertyExifAuxDictionary as String: [kCGImagePropertyExifAuxLensID as String],
    ],
    .date: [
      kCGImagePropertyExifDictionary as String: [
        kCGImagePropertyExifDateTimeOriginal as String,
        kCGImagePropertyExifDateTimeDigitized as String,
        kCGImagePropertyExifSubsecTime as String,
        kCGImagePropertyExifSubsecTimeOriginal as String,
        kCGImagePropertyExifSubsecTimeDigitized as String,
      ],
      kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFDateTime as String],
      // The satellites' clock: the day and the second the position was read.
      kCGImagePropertyGPSDictionary as String: [
        kCGImagePropertyGPSDateStamp as String,
        kCGImagePropertyGPSTimeStamp as String,
      ],
      kCGImagePropertyIPTCDictionary as String: [
        kCGImagePropertyIPTCDateCreated as String,
        kCGImagePropertyIPTCTimeCreated as String,
        kCGImagePropertyIPTCDigitalCreationDate as String,
        kCGImagePropertyIPTCDigitalCreationTime as String,
        kCGImagePropertyIPTCReleaseDate as String,
        kCGImagePropertyIPTCReleaseTime as String,
        kCGImagePropertyIPTCExpirationDate as String,
        kCGImagePropertyIPTCExpirationTime as String,
      ],
      kCGImagePropertyPNGDictionary as String: [
        kCGImagePropertyPNGCreationTime as String,
        kCGImagePropertyPNGModificationTime as String,
      ],
    ],
    .author: [
      kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifCameraOwnerName as String],
      kCGImagePropertyTIFFDictionary as String: [
        kCGImagePropertyTIFFArtist as String,
        kCGImagePropertyTIFFCopyright as String,
      ],
      kCGImagePropertyIPTCDictionary as String: [
        kCGImagePropertyIPTCByline as String,
        kCGImagePropertyIPTCBylineTitle as String,
        kCGImagePropertyIPTCCredit as String,
        kCGImagePropertyIPTCCopyrightNotice as String,
        kCGImagePropertyIPTCContact as String,
        kCGImagePropertyIPTCWriterEditor as String,
        kCGImagePropertyIPTCCreatorContactInfo as String,
        kCGImagePropertyIPTCSource as String,
      ],
      kCGImagePropertyPNGDictionary as String: [
        kCGImagePropertyPNGAuthor as String,
        kCGImagePropertyPNGCopyright as String,
      ],
    ],
  ]

  /// What a tag's name says, where it is not on a list: `CameraSerialNumber`,
  /// `LensSerialNo`, `OwnerName`, `UniqueCameraModel`, `LensModel`.
  private static let said: [Tool.Without: [String]] = [
    .serial: ["serial"], .author: ["ownername"], .camera: ["cameramodel", "lensmodel", "lensmake"],
  ]

  /// The words in a chain that each take one thing.
  static func parts(in operations: [Operation]) -> Set<Tool.Without> {
    Set(operations.compactMap { if case .tool(.without(let part)) = $0 { return part } else { return nil } })
  }

  /// The properties to write without those things, and with everything else.
  static func filter(_ properties: [CFString: Any], without parts: Set<Tool.Without>) -> [CFString: Any] {
    guard !parts.isEmpty else { return properties }
    var kept: [CFString: Any] = [:]
    for (key, value) in properties {
      let name = key as String
      // The position: the whole block but its clock, which is a date.
      if parts.contains(.gps), locationBlocks.contains(name) { continue }
      // The maker's notes, filed under the maker's name.
      if parts.contains(.camera), name.hasPrefix(makersOwn) { continue }
      guard let block = value as? [CFString: Any] else {
        kept[key] = value
        continue
      }
      let listed = parts.reduce(into: Set<String>()) { $0.formUnion(taken[$1]?[name] ?? []) }
      // A serial number and an owner are written under names of the maker's
      // choosing, in the maker's own block: what the name says is the rule,
      // as it is for the maker notes above. In any capitals, and read the
      // same way whatever language the Mac is in.
      let named = said.filter { parts.contains($0.key) }.flatMap(\.value)
      let isNamed: (String) -> Bool = { tag in named.contains { tag.lowercased().contains($0) } }
      kept[key] = block.filter { !listed.contains($0.key as String) && !isNamed($0.key as String) }
    }
    return kept
  }

  // MARK: - The position, less exactly

  /// How rough the chain asks the position to be: the roughest said.
  static func roughness(in operations: [Operation]) -> Int? {
    operations.compactMap { if case .tool(.roughGPS(let kilometres)) = $0 { return kilometres } else { return nil } }.max()
  }

  /// The nearest corner of a grid that many kilometres wide.
  ///
  /// A grid and not a throw of dice: every photo taken in one place says the
  /// same corner, where places moved by chance would, over many photos,
  /// gather round the one they were moved from. Nothing is looked up: no map
  /// says which town it is, so nothing goes over the network.
  static func snapped(latitude: Double, longitude: Double, within kilometres: Int) -> (latitude: Double, longitude: Double) {
    let aDegree = 111.32
    let up = Double(kilometres) / aDegree
    let north = max(-90, min(90, (latitude / up).rounded() * up))
    // A degree across is shorter the further from the equator, and at the
    // poles no length at all.
    let across = Double(kilometres) / (aDegree * max(cos(north * .pi / 180), 0.01))
    let east = max(-180, min(180, (longitude / across).rounded() * across))
    return (north, east)
  }

  /// What is kept of a position made rough: where, on the grid, and the
  /// satellites' clock, which is a date and has a word of its own. The rest
  /// of the block is the spot said another way: how high, facing where, how
  /// fast, how exactly.
  private static let keptOfARoughPosition: Set<String> = [
    kCGImagePropertyGPSVersion as String,
    kCGImagePropertyGPSLatitudeRef as String,
    kCGImagePropertyGPSLongitudeRef as String,
    kCGImagePropertyGPSDateStamp as String,
    kCGImagePropertyGPSTimeStamp as String,
  ]

  /// The properties to write with the position to within that many
  /// kilometres. A position that cannot be read is left out, not passed on.
  static func filter(_ properties: [CFString: Any], toWithin kilometres: Int?) -> [CFString: Any] {
    guard let kilometres, let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] else { return properties }
    var rough = gps.filter { keptOfARoughPosition.contains($0.key as String) }
    if let latitude = (gps[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue,
       let longitude = (gps[kCGImagePropertyGPSLongitude] as? NSNumber)?.doubleValue {
      let place = snapped(latitude: latitude, longitude: longitude, within: kilometres)
      rough[kCGImagePropertyGPSLatitude] = place.latitude
      rough[kCGImagePropertyGPSLongitude] = place.longitude
    }
    var kept = properties
    kept[kCGImagePropertyGPSDictionary] = rough
    return kept
  }

  private static func strip(_ tags: Set<String>, from block: Any) -> Any {
    guard var dictionary = block as? [CFString: Any] else { return block }
    for key in dictionary.keys where tags.contains(key as String) {
      dictionary.removeValue(forKey: key)
    }
    return dictionary
  }

  // MARK: - PDF

  /// Clear what a PDF says about who made it.
  ///
  /// Only at the thorough level: a PDF has no location to remove, so taking the
  /// author out when the user asked about their whereabouts would be doing
  /// something they did not ask for.
  ///
  /// This runs on the scratch file, before it is moved into place, so nothing
  /// the user already has is touched.
  static func strip(pdfAt url: URL, to policy: PrivacyPolicy) throws {
    guard policy == .stripAll, let pdf = PDFDocument(url: url) else { return }

    // The title is kept: it is what the document is called, not who wrote it.
    var attributes: [AnyHashable: Any] = [:]
    if let title = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] {
      attributes[PDFDocumentAttribute.titleAttribute] = title
    }

    // A PDF says who wrote it twice: in its Info dictionary and in an XMP
    // packet. Rewriting the same document changed the first and carried the
    // second across untouched - compressed, where no search finds it. The
    // pages are moved into a new document, which has neither.
    let clean = PDFDocument()
    while let page = pdf.page(at: 0) {
      pdf.removePage(at: 0)
      clean.insert(page, at: clean.pageCount)
    }
    clean.outlineRoot = pdf.outlineRoot
    clean.documentAttributes = attributes

    guard clean.write(to: url) else {
      throw ProcessingError.conversionFailed(
        reason: "Cannot rewrite \(url.lastPathComponent) without its author details"
      )
    }
  }

  /// Apply what can only be done once a file exists, to files that are still
  /// scratch. A no-op for everything handled while it was written.
  static func applyAfterWriting(_ policy: PrivacyPolicy, to outputs: [URL]) throws {
    guard policy.removesSomething else { return }
    for output in outputs where output.pathExtension.lowercased() == "pdf" {
      try strip(pdfAt: output, to: policy)
    }
  }

  // MARK: - Audio and video

  /// The metadata an export should carry.
  static func metadata(_ items: [AVMetadataItem], to policy: PrivacyPolicy) -> [AVMetadataItem] {
    switch policy {
    case .keepAll:
      return items
    case .stripLocation:
      return items.filter { !isLocation($0) }
    case .stripAll:
      // Kept by name, not removed by name. A list of what gives somebody away
      // is never finished - it missed the copyright line, the comment and the
      // encoder - and a list of what a recording *is* can be: what it is
      // called, who performs it, which album, which track. Those stay, because
      // removing them is not privacy, it is loss.
      return items.filter(saysWhatItIs)
    }
  }

  /// The same tags under the names every container shares.
  ///
  /// A tag is filed under the name its own format gives it - `TIT2` in an MP3,
  /// `©nam` in an M4A - and handed across as it was, a recording that changed
  /// family arrived with none: the new format did not know the old names.
  /// What has no shared name cannot be carried and is left behind.
  static func portable(_ items: [AVMetadataItem]) async -> [AVMetadataItem] {
    var seen: Set<AVMetadataKey> = []
    var carried: [AVMetadataItem] = []
    for item in items {
      guard let key = item.commonKey, !seen.contains(key),
            let value = try? await item.load(.value) else { continue }
      seen.insert(key)
      let copy = AVMutableMetadataItem()
      copy.keySpace = .common
      copy.key = key.rawValue as NSString
      copy.value = value
      copy.extendedLanguageTag = item.extendedLanguageTag
      carried.append(copy)
    }
    return carried
  }

  /// What an export session should be told, where the session filters for
  /// itself. AVFoundation's own idea of what is safe to share is maintained by
  /// the people who know what each key means.
  static func filter(for policy: PrivacyPolicy) -> AVMetadataItemFilter? {
    policy == .stripAll ? .forSharing() : nil
  }

  private static func isLocation(_ item: AVMetadataItem) -> Bool {
    if item.commonKey == .commonKeyLocation { return true }
    guard let identifier = item.identifier?.rawValue.lowercased() else { return false }
    // Not only the word: QuickTime user data files the place under `©xyz`,
    // and 3GPP under `loci`.
    return ["location", "xyz", "loci", "gps"].contains { identifier.contains($0) }
  }

  private static let whatARecordingIs: Set<AVMetadataKey> = [
    .commonKeyTitle, .commonKeyArtist, .commonKeyAlbumName, .commonKeyArtwork,
  ]

  private static func saysWhatItIs(_ item: AVMetadataItem) -> Bool {
    if let key = item.commonKey { return whatARecordingIs.contains(key) }
    guard let identifier = item.identifier?.rawValue.lowercased() else { return false }
    // Track, disc and genre have no shared name; each format has its own.
    return ["trkn", "tracknumber", "disk", "discnumber", "gnre", "genre"].contains { identifier.contains($0) }
  }
}

private extension PrivacyPolicy {
  /// How much each level removes, for deciding which of two wins.
  var thoroughness: Int {
    switch self {
    case .keepAll: return 0
    case .stripLocation: return 1
    case .stripAll: return 2
    }
  }
}
