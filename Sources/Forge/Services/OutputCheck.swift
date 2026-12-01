import Foundation
import ImageIO

/// Whether a file Forge has just written is whole, before anything is done
/// that cannot be taken back - moving it into place, deleting the original.
///
/// A full disk is why this exists. ImageIO reports a write as finished when
/// the disk ran out under it, and leaves an empty file or one cut off half-way;
/// Forge used to hand that over as converted and then delete the original. A
/// cut-short JPEG still opens - ImageIO paints the missing half grey without a
/// word - so asking ImageIO is not enough: each format that says where it ends
/// is asked whether it got there. The ones a download can be cut short in are
/// `Completeness`'s; the rest are only ever checked on the way out.
enum OutputCheck {

  /// What is wrong with the file at `url`, in a sentence about `name`, or nil
  /// when it is whole. `mayBeEmpty` is for an empty source, whose conversion
  /// can fairly be empty too.
  static func problem(with url: URL, named name: String, mayBeEmpty: Bool = false) -> String? {
    guard FileManager.default.fileExists(atPath: url.path),
          let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]) else {
      return "\(name) was not written."
    }
    if values.isDirectory == true { return nil }
    let length = Int64(values.fileSize ?? 0)
    if length == 0 { return mayBeEmpty ? nil : "\(name) came out empty." }
    if Completeness.whatIsMissing(url) != nil { return cutShort(name) }
    guard let handle = try? FileHandle(forReadingFrom: url) else { return "\(name) cannot be read back." }
    defer { try? handle.close() }
    let head = (try? handle.read(upToCount: 16)) ?? Data()
    if let shape = shapes.first(where: { $0.begins(head) }) {
      return shape.isWhole(handle, length) ? nil : cutShort(name)
    }
    // Nothing that says where it ends. A picture can still be asked to open.
    if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetType(source) != nil,
       CGImageSourceCreateImageAtIndex(source, 0, nil) == nil {
      return "\(name) was written but does not open."
    }
    return nil
  }

  private static func cutShort(_ name: String) -> String { "\(name) was cut short while it was being written." }

  /// A kind of file known by how it begins, and how to tell it reached its end.
  private struct Shape {
    let begins: (Data) -> Bool
    let isWhole: (FileHandle, Int64) -> Bool
  }

  private static let shapes: [Shape] = [
    Shape(begins: { $0.starts(with: Array("GIF8".utf8)) }, isWhole: { endsWith([0x3B], $0, $1) }),
    Shape(begins: { $0.starts(with: Array("%PDF".utf8)) }, isWhole: { tail($0, $1).range(of: Data("%%EOF".utf8)) != nil }),
    // AIFF: the header says how long the rest is.
    Shape(begins: { $0.starts(with: Array("FORM".utf8)) }, isWhole: formLengthFits),
    // ISO media - MP4, MOV, M4A, HEIC, AVIF, 3GP: a row of boxes, each saying
    // how long it is, which has to add up to the file.
    Shape(begins: { $0.count >= 8 && $0[4..<8].elementsEqual(Array("ftyp".utf8)) }, isWhole: boxesAddUp),
  ]

  /// The last kilobyte, without any zero padding a writer left after it.
  private static func tail(_ handle: FileHandle, _ length: Int64) -> Data {
    guard (try? handle.seek(toOffset: UInt64(max(0, length - 1024)))) != nil,
          let data = try? handle.readToEnd(), let last = data.lastIndex(where: { $0 != 0 }) else { return Data() }
    return data[data.startIndex...last]
  }

  private static func endsWith(_ marker: [UInt8], _ handle: FileHandle, _ length: Int64) -> Bool {
    tail(handle, length).suffix(marker.count).elementsEqual(marker)
  }

  private static func bigEndian(_ bytes: Data) -> UInt64 { bytes.reduce(0) { $0 << 8 | UInt64($1) } }

  private static func formLengthFits(_ handle: FileHandle, _ length: Int64) -> Bool {
    guard (try? handle.seek(toOffset: 4)) != nil, let bytes = try? handle.read(upToCount: 4), bytes.count == 4 else {
      return false
    }
    // IFF pads a chunk to an even length, and writers disagree about counting it.
    let expected = Int64(bigEndian(bytes)) + 8
    return expected <= length && length - expected <= 1
  }

  /// Walk the top-level boxes: one that claims more than is left belongs to a
  /// file that stopped being written.
  private static func boxesAddUp(_ handle: FileHandle, _ length: Int64) -> Bool {
    var offset: Int64 = 0
    while offset < length {
      guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
            let header = try? handle.read(upToCount: 16), header.count >= 8 else { return false }
      var size = bigEndian(header.prefix(4))
      if size == 0 { return true }                 // runs to the end of the file
      if size == 1 {                               // a 64-bit size follows the type
        guard header.count == 16 else { return false }
        size = bigEndian(header[header.startIndex + 8..<header.startIndex + 16])
      }
      guard size >= 8, offset + Int64(size) <= length else { return false }
      offset += Int64(size)
    }
    return true
  }
}
