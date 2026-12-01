import Foundation
import ImageIO

/// ImageIO writing to a file, and hearing what the disk says about it.
///
/// Given a URL, ImageIO does its own writing and reports a full disk as a
/// success: `CGImageDestinationFinalize` returns true over an empty file, or
/// over one cut off where the room ran out. A BMP or a TIFF cut short still
/// opens, so nothing afterwards can tell. Given a consumer instead, every byte
/// goes through `write` here, and the first one the disk refuses is remembered.
final class ImageSink {
  let destination: CGImageDestination
  private let file: File

  /// Nil where ImageIO has no writer for `type`, or the file cannot be made.
  init?(writing url: URL, as type: CFString, count: Int) {
    let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    guard descriptor >= 0 else { return nil }
    let file = File(descriptor: descriptor)
    var callbacks = CGDataConsumerCallbacks(
      putBytes: { info, bytes, count in
        Unmanaged<File>.fromOpaque(info!).takeUnretainedValue().put(bytes, count)
      },
      releaseConsumer: { info in
        Unmanaged<File>.fromOpaque(info!).release()
      }
    )
    guard let consumer = CGDataConsumer(info: Unmanaged.passRetained(file).toOpaque(), cbks: &callbacks) else {
      Unmanaged.passUnretained(file).release()
      file.close()
      return nil
    }
    guard let destination = CGImageDestinationCreateWithDataConsumer(consumer, type, count, nil) else {
      file.close()
      try? FileManager.default.removeItem(at: url)
      return nil
    }
    self.destination = destination
    self.file = file
  }

  /// Finish the picture. False when ImageIO could not encode it; throws when
  /// it could and the disk would not take it.
  func finalize() throws -> Bool {
    let encoded = CGImageDestinationFinalize(destination)
    file.close()
    if let refused = file.refused {
      throw CocoaError(refused == ENOSPC || refused == EDQUOT ? .fileWriteOutOfSpace : .fileWriteUnknown,
                       userInfo: [NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: refused) ?? .EIO)])
    }
    return encoded
  }

  deinit { file.close() }

  /// The open file, and the first error writing to it.
  private final class File {
    private var descriptor: Int32
    private(set) var refused: Int32?

    init(descriptor: Int32) { self.descriptor = descriptor }

    func put(_ bytes: UnsafeRawPointer, _ count: Int) -> Int {
      guard refused == nil, descriptor >= 0 else { return 0 }
      var done = 0
      while done < count {
        let wrote = write(descriptor, bytes + done, count - done)
        if wrote < 0 {
          if errno == EINTR { continue }
          refused = errno
          break
        }
        done += wrote
      }
      return done
    }

    func close() {
      guard descriptor >= 0 else { return }
      // What was buffered reaches the disk here, and a full disk can say so
      // only now.
      if fsync(descriptor) != 0, refused == nil, errno != ENOTSUP, errno != EINVAL { refused = errno }
      Darwin.close(descriptor)
      descriptor = -1
    }
  }
}
