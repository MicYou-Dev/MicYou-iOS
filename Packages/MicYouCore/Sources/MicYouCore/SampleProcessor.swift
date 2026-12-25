// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Input level in dBFS, either mono or separate left and right channels
public struct AudioLevel: Equatable, Sendable {
    public var left: Float
    public var right: Float
    public var isStereo: Bool

    public static let silence = AudioLevel(mono: SampleProcessor.silence)

    public init(mono level: Float) {
        self.left = level
        self.right = level
        self.isStereo = false
    }

    public init(left: Float, right: Float) {
        self.left = left
        self.right = right
        self.isStereo = true
    }

    /// Loudest channel in dBFS, used by gain advice and single value readouts
    public var peak: Float { isStereo ? max(left, right) : left }

    /// Keeps the louder reading of each channel across throttled blocks
    public func combined(with other: AudioLevel) -> AudioLevel {
        if isStereo || other.isStereo {
            return AudioLevel(left: max(left, other.left), right: max(right, other.right))
        }
        return AudioLevel(mono: max(left, other.left))
    }
}

/// Keeps gained samples below full scale: instant attack, consistent ~50 ms release across sample rates
public struct PeakLimiter: Sendable {
    public static let ceiling: Float = 0.95
    /// Release time constant in seconds
    public static let releaseTime: Double = 0.05

    private var reduction: Float = 1
    private var release: Float
    private var sampleRate: Double

    public init(sampleRate: Double = 48000) {
        self.sampleRate = sampleRate
        self.release = Self.releaseCoefficient(sampleRate: sampleRate)
    }

    /// Updates the release coefficient when the stream sample rate changes
    public mutating func configure(sampleRate: Double) {
        guard sampleRate != self.sampleRate, sampleRate > 0 else { return }
        self.sampleRate = sampleRate
        self.release = Self.releaseCoefficient(sampleRate: sampleRate)
    }

    /// Advances the limiter for one mono sample or stereo frame peak and returns the gain reduction factor
    @inline(__always)
    public mutating func nextGain(forPeak peak: Float) -> Float {
        // Release first, so a sample right after a loud one cannot slip past the ceiling
        reduction += (1 - reduction) * release
        if peak * reduction > Self.ceiling {
            reduction = Self.ceiling / peak
        }
        return reduction
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        x * nextGain(forPeak: abs(x))
    }

    private static func releaseCoefficient(sampleRate: Double) -> Float {
        let clamped = max(sampleRate, 1)
        return Float(1 - exp(-1 / (clamped * releaseTime)))
    }
}

/// Turns converted float samples into the interleaved little-endian Int16 the desktop expects
/// Not thread safe, the limiter carries state from one block to the next
public struct SampleProcessor: Sendable {
    /// Level reported for silence, in dBFS
    public static let silence: Float = -160

    private var limiter: PeakLimiter

    public init(sampleRate: Double = 48000) {
        self.limiter = PeakLimiter(sampleRate: sampleRate)
    }

    /// Keeps the limiter release aligned with the output sample rate
    public mutating func configure(sampleRate: Double) {
        limiter.configure(sampleRate: sampleRate)
    }

    /// Applies the linear gain and the limiter, writing each sample twice when `duplicate` is set,
    /// which turns mono hardware into a stereo stream. Returns the PCM, the RMS level in dBFS
    /// (per channel for interleaved stereo input) and whether any sample hit the limiter ceiling
    public mutating func process(
        _ samples: UnsafeBufferPointer<Float>,
        gain: Float,
        channels: Int = 1,
        duplicate: Bool = false
    ) -> (pcm: Data, level: AudioLevel, limited: Bool) {
        let count = samples.count
        let stereoInput = channels == 2 && !duplicate
        guard count > 0, let src = samples.baseAddress else {
            return (Data(), stereoInput ? AudioLevel(left: Self.silence, right: Self.silence) : .silence, false)
        }

        let copies = duplicate ? 2 : 1
        var data = Data(count: count * 2 * copies)
        var limited = false
        let ceiling = PeakLimiter.ceiling

        if stereoInput {
            let frames = count / 2
            var sumSquaresL: Float = 0
            var sumSquaresR: Float = 0
            data.withUnsafeMutableBytes { raw in
                guard let dst = raw.bindMemory(to: Int16.self).baseAddress else { return }
                for frame in 0..<frames {
                    let i = frame &* 2
                    let xL = src[i] * gain
                    let xR = src[i &+ 1] * gain
                    let peak = max(abs(xL), abs(xR))
                    if peak > ceiling { limited = true }
                    // Stereo-linked gain keeps the stereo image centered during peaks
                    let g = limiter.nextGain(forPeak: peak)
                    let yL = xL * g
                    let yR = xR * g
                    sumSquaresL += yL * yL
                    sumSquaresR += yR * yR
                    dst[i] = Self.toPCM(yL)
                    dst[i &+ 1] = Self.toPCM(yR)
                }
                if count & 1 == 1 {
                    let last = count &- 1
                    let x = src[last] * gain
                    if abs(x) > ceiling { limited = true }
                    let y = limiter.process(x)
                    sumSquaresL += y * y
                    dst[last] = Self.toPCM(y)
                }
            }
            let countL = frames + (count & 1)
            let left = countL > 0 ? Self.dBFS(rms: (sumSquaresL / Float(countL)).squareRoot()) : Self.silence
            let right = frames > 0 ? Self.dBFS(rms: (sumSquaresR / Float(frames)).squareRoot()) : Self.silence
            return (data, AudioLevel(left: left, right: right), limited)
        }

        var sumSquares: Float = 0
        data.withUnsafeMutableBytes { raw in
            guard let dst = raw.bindMemory(to: Int16.self).baseAddress else { return }
            if duplicate {
                for i in 0..<count {
                    let x = src[i] * gain
                    if abs(x) > ceiling { limited = true }
                    let y = limiter.process(x)
                    sumSquares += y * y
                    let pcm = Self.toPCM(y)
                    let out = i &* 2
                    dst[out] = pcm
                    dst[out &+ 1] = pcm
                }
            } else {
                for i in 0..<count {
                    let x = src[i] * gain
                    if abs(x) > ceiling { limited = true }
                    let y = limiter.process(x)
                    sumSquares += y * y
                    dst[i] = Self.toPCM(y)
                }
            }
        }
        let mono = Self.dBFS(rms: (sumSquares / Float(count)).squareRoot())
        return (data, AudioLevel(mono: mono), limited)
    }

    @inline(__always)
    private static func toPCM(_ sample: Float) -> Int16 {
        Int16(max(-32768, min(32767, (sample * 32767).rounded()))).littleEndian
    }

    public static func dBFS(rms: Float) -> Float {
        rms > 0 ? max(silence, 20 * log10(rms)) : silence
    }

    /// Linear factor for a gain in dB
    public static func linearGain(dB: Double) -> Float {
        Float(pow(10, dB / 20))
    }
}
