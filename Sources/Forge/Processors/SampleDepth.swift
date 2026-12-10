import AVFoundation
import AudioToolbox

/// How many bits a recording keeps for each sample.
enum SampleDepth {
  /// What Apple's lossless formats, FLAC among them, say for each depth.
  private static let losslessFlags: [Int: UInt32] = [
    16: kAppleLosslessFormatFlag_16BitSourceData, 20: kAppleLosslessFormatFlag_20BitSourceData,
    24: kAppleLosslessFormatFlag_24BitSourceData, 32: kAppleLosslessFormatFlag_32BitSourceData,
  ]

  /// The depth the recording has, where it says: a compressed one has none of
  /// its own and gets 16.
  static func of(_ file: AVAudioFile) -> Int {
    let description = file.fileFormat.streamDescription.pointee
    if description.mFormatID == kAudioFormatLinearPCM, description.mBitsPerChannel > 0 { return Int(description.mBitsPerChannel) }
    // The flags are a depth only in these two: in AAC the same field is the
    // kind of AAC, and 2 would have read as twenty bits.
    guard [kAudioFormatAppleLossless, kAudioFormatFLAC].contains(description.mFormatID) else { return 16 }
    return losslessFlags.first { $0.value == description.mFormatFlags }?.key ?? 16
  }

  /// As many bits as plain samples are written in: whole bytes, so twenty go in 24.
  static func whole(_ bits: Int) -> Int { (bits + 7) / 8 * 8 }

  /// A FLAC written at the depth asked for.
  ///
  /// `AVAudioFile` takes no depth for FLAC and writes every one as from a
  /// 24-bit source: a 16-bit WAV came out half as big again. The format is
  /// told through the flags it does read, here.
  final class FLAC {
    private let file: ExtAudioFileRef

    /// - Returns: nothing where the settings are not FLAC at a depth it has a flag for.
    init?(_ url: URL, settings: [String: Any], samples: AVAudioFormat) throws {
      guard settings[AVFormatIDKey] as? AudioFormatID == kAudioFormatFLAC,
            let bits = settings[AVEncoderBitDepthHintKey] as? Int, let flags = SampleDepth.losslessFlags[bits] else { return nil }
      var format = AudioStreamBasicDescription()
      format.mFormatID = kAudioFormatFLAC
      format.mFormatFlags = flags
      format.mSampleRate = settings[AVSampleRateKey] as? Double ?? samples.sampleRate
      format.mChannelsPerFrame = UInt32(settings[AVNumberOfChannelsKey] as? Int ?? Int(samples.channelCount))
      var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
      var made: ExtAudioFileRef?
      var client = samples.streamDescription.pointee
      try Self.check(AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &format))
      try Self.check(ExtAudioFileCreateWithURL(url as CFURL, kAudioFileFLACType, &format, nil, AudioFileFlags.eraseFile.rawValue, &made))
      guard let made else { throw ProcessingError.conversionFailed(reason: "A FLAC could not be made.") }
      file = made
      try Self.check(ExtAudioFileSetProperty(made, kExtAudioFileProperty_ClientDataFormat, size, &client))
    }

    func write(from buffer: AVAudioPCMBuffer) throws {
      try Self.check(ExtAudioFileWrite(file, buffer.frameLength, buffer.audioBufferList))
    }

    deinit { ExtAudioFileDispose(file) }

    private static func check(_ status: OSStatus) throws {
      guard status == noErr else { throw ProcessingError.conversionFailed(reason: "The FLAC could not be written (\(status)).") }
    }
  }
}
