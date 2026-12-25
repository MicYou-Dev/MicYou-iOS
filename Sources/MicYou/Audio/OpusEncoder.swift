// SPDX-License-Identifier: GPL-3.0-or-later

@preconcurrency import AVFoundation
import AudioToolbox
import Foundation
import MicYouProtocol

enum OpusEncoderError: Error {
    case unsupportedFormat
    case encodeFailed(OSStatus)
}

/// Encodes interleaved Int16 PCM into raw 20 ms Opus packets with the system Opus encoder
/// Not thread safe, owned by the stream queue
final class OpusEncoder {
    private let framesPerPacket: AVAudioFrameCount
    private let converter: AVAudioConverter
    private let input: AVAudioPCMBuffer
    private let output: AVAudioCompressedBuffer
    /// Cuts the PCM stream into whole 20 ms frames
    private var frames: PCMChunker

    /// `sampleRate` must be one of OpusRates.supported, StreamConfig already carries one
    init(sampleRate: Double, channels: AVAudioChannelCount, bitrate: Int) throws {
        framesPerPacket = AVAudioFrameCount(sampleRate / 50)

        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(framesPerPacket),
            mBytesPerFrame: 0,
            mChannelsPerFrame: channels,
            mBitsPerChannel: 0,
            mReserved: 0
        )
        guard
            let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: channels, interleaved: true),
            let opusFormat = AVAudioFormat(streamDescription: &description),
            let converter = AVAudioConverter(from: pcmFormat, to: opusFormat),
            let input = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: framesPerPacket)
        else { throw OpusEncoderError.unsupportedFormat }

        if let rates = converter.applicableEncodeBitRates?.map(\.intValue), !rates.isEmpty {
            converter.bitRate = rates.min { abs($0 - bitrate) < abs($1 - bitrate) } ?? bitrate
        } else {
            converter.bitRate = bitrate
        }
        let maxPacket = max(converter.maximumOutputPacketSize, 1500)
        self.converter = converter
        self.input = input
        let frameBytes = Int(framesPerPacket) * Int(channels) * 2
        frames = PCMChunker(frameBytes: frameBytes, maxChunk: frameBytes)
        output = AVAudioCompressedBuffer(format: opusFormat, packetCapacity: 1, maximumPacketSize: maxPacket)
    }

    /// Buffers PCM and returns one Opus packet per complete 20 ms frame
    func encode(_ pcm: Data) throws -> [Data] {
        try frames.append(pcm).compactMap(encodeFrame)
    }

    func reset() {
        frames.reset()
        converter.reset()
    }

    private func encodeFrame(_ chunk: Data) throws -> Data? {
        guard !chunk.isEmpty, let dst = input.int16ChannelData?[0] else { return nil }
        let copied = chunk.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            _ = memcpy(dst, base, chunk.count)
            return true
        }
        guard copied else { return nil }
        input.frameLength = framesPerPacket

        var error: NSError?
        output.packetCount = 0
        output.byteLength = 0
        let status = converter.convert(to: output, feeding: input, error: &error)
        if status == .error {
            throw OpusEncoderError.encodeFailed(OSStatus((error?.code) ?? -1))
        }
        guard output.packetCount > 0 else { return nil }
        var offset = 0
        var size = Int(output.byteLength)
        if let descriptions = output.packetDescriptions {
            offset = Int(descriptions[0].mStartOffset)
            size = Int(descriptions[0].mDataByteSize)
        }
        guard size > 0 else { return nil }
        return Data(bytes: output.data.advanced(by: offset), count: size)
    }
}
