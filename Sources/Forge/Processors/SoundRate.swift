import AVFoundation
import AudioToolbox

/// The bit rate a quality from 1 to 100 means to the encoder at hand.
///
/// A fixed formula asked for rates the encoder does not have, which it then
/// rounded: quality 50 and 100 came out the same, and saying nothing left the
/// encoder's own choice, below quality 1. The scale is now the encoder's own
/// list of rates for this format, rate and channel count, 1 its lowest and
/// 100 its highest, and saying nothing is the middle of it.
enum SoundRate {
  static let unsaid = 50

  /// - Returns: nothing where the encoder lists no rates.
  static func chosen(_ quality: Int?, format: AudioFormatID, sampleRate: Double, channels: Int) -> Int? {
    let rates = offered(format, sampleRate: sampleRate, channels: channels)
    guard !rates.isEmpty else { return nil }
    let step = Double(max(1, min(100, quality ?? unsaid)) - 1) / 99
    return rates[Int((step * Double(rates.count - 1)).rounded())]
  }

  /// The rates the encoder offers, lowest first.
  static func offered(_ format: AudioFormatID, sampleRate: Double, channels: Int) -> [Int] {
    guard let samples = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)) else { return [] }
    var input = samples.streamDescription.pointee
    var output = AudioStreamBasicDescription()
    output.mFormatID = format
    output.mSampleRate = sampleRate
    output.mChannelsPerFrame = UInt32(channels)
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var converter: AudioConverterRef?
    guard AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &output) == noErr,
          AudioConverterNew(&input, &output, &converter) == noErr, let converter else { return [] }
    defer { AudioConverterDispose(converter) }
    var bytes: UInt32 = 0
    guard AudioConverterGetPropertyInfo(converter, kAudioConverterApplicableEncodeBitRates, &bytes, nil) == noErr else { return [] }
    var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(bytes) / MemoryLayout<AudioValueRange>.size)
    guard AudioConverterGetProperty(converter, kAudioConverterApplicableEncodeBitRates, &bytes, &ranges) == noErr else { return [] }
    return Set(ranges.map { Int($0.mMaximum) }.filter { $0 > 0 }).sorted()
  }
}
