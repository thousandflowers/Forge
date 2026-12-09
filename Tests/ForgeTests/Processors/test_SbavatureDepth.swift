import XCTest
import AVFoundation
import UniformTypeIdentifiers
@testable import Forge

/// A 16-bit recording comes out 16-bit: WAV to FLAC, and WAVs joined.
final class SbavatureDepthTests: BaseTestCase {

  /// The bits a FLAC says each sample has, from its STREAMINFO block.
  private func flacBits(_ url: URL) throws -> Int {
    let bytes = [UInt8](try Data(contentsOf: url))
    XCTAssertEqual(String(decoding: bytes.prefix(4), as: UTF8.self), "fLaC")
    return Int((bytes[20] & 0x01) << 4 | bytes[21] >> 4) + 1
  }

  func test_aSixteenBitWAV_becomesASixteenBitFLAC() async throws {
    let source = try Fixture.audio(at: path("tone.wav"))
    let flac = try XCTUnwrap(UTType(filenameExtension: "flac"))
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: .make(format: flac, category: .custom),
      destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    let made = try XCTUnwrap(entry.outputURL)
    XCTAssertEqual(try flacBits(made), 16)
    XCTAssertEqual(try AVAudioFile(forReading: made).length, 96_000, "every sample is there")
  }

  func test_sixteenBitWAVsJoined_areSixteenBit() async throws {
    let files = try ["a.wav", "b.wav"].map { try ProcessableFile(url: try Fixture.audio(at: path($0), seconds: 1)) }
    let output = path("joined.wav")
    try await Joiner.join(files, as: .sound, to: output)
    let made = try AVAudioFile(forReading: output)
    XCTAssertEqual(made.fileFormat.streamDescription.pointee.mBitsPerChannel, 16)
    XCTAssertEqual(made.length, 96_000)
  }
}
