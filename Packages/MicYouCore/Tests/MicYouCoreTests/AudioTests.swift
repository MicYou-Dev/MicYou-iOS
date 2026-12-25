// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import MicYouCore

@Suite struct Samples {
    private func run(
        _ samples: [Float],
        gain: Float = 1,
        channels: Int = 1,
        duplicate: Bool = false
    ) -> (pcm: [Int16], level: AudioLevel, limited: Bool) {
        var processor = SampleProcessor()
        let result = samples.withUnsafeBufferPointer {
            processor.process($0, gain: gain, channels: channels, duplicate: duplicate)
        }
        let pcm = result.pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Int16(littleEndian: $0) } }
        return (pcm, result.level, result.limited)
    }

    @Test func silenceReportsTheFloor() {
        let result = run([0, 0, 0])
        #expect(result.pcm == [0, 0, 0])
        #expect(result.level == .silence)
        #expect(run([]).level == .silence)
    }

    @Test func quietSamplesPassUnchanged() {
        let result = run([0.5, -0.5, 0.25])
        #expect(result.pcm == [16384, -16384, 8192])
    }

    @Test func levelIsRMS() {
        let result = run(Array(repeating: 0.5, count: 480))
        #expect(!result.level.isStereo)
        #expect(abs(result.level.peak - 20 * log10(0.5)) < 0.01)
    }

    @Test func stereoMeasuresChannelsIndependently() {
        // Interleaved L = 0.5 (-6 dBFS), R = 0.125 (-18 dBFS)
        var samples: [Float] = []
        for _ in 0..<240 {
            samples.append(0.5)
            samples.append(0.125)
        }
        let result = run(samples, channels: 2)
        #expect(result.level.isStereo)
        #expect(abs(result.level.left - 20 * log10(0.5)) < 0.01)
        #expect(abs(result.level.right - 20 * log10(0.125)) < 0.01)
        #expect(abs(result.level.peak - result.level.left) < 0.001)
    }

    @Test func duplicateWritesEachSampleTwiceAsMonoLevel() {
        let result = run([0.5, -0.25], channels: 1, duplicate: true)
        #expect(result.pcm == [16384, 16384, -8192, -8192])
        #expect(!result.level.isStereo)
    }

    @Test func combinedKeepsPeakPerChannel() {
        let a = AudioLevel(left: -20, right: -10)
        let b = AudioLevel(left: -5, right: -30)
        #expect(a.combined(with: b) == AudioLevel(left: -5, right: -10))
        #expect(AudioLevel(mono: -20).combined(with: AudioLevel(mono: -8)) == AudioLevel(mono: -8))
    }

    @Test func gainIsLimitedBelowFullScale() {
        let result = run(Array(repeating: 0.8, count: 100), gain: SampleProcessor.linearGain(dB: 24))
        let ceiling = Int16((PeakLimiter.ceiling * 32767).rounded())
        #expect(result.pcm.allSatisfy { abs(Int($0)) <= Int(ceiling) })
        #expect(result.limited)
        #expect(!run([0.5, -0.5]).limited)
    }

    @Test func limiterReleaseMatchesAcrossSampleRates() {
        var low = PeakLimiter(sampleRate: 16000)
        var high = PeakLimiter(sampleRate: 48000)
        // Drive both into heavy gain reduction
        _ = low.process(4.0)
        _ = high.process(4.0)
        // Let both recover for 50 ms (800 samples at 16 kHz, 2400 samples at 48 kHz)
        var outLow: Float = 0
        var outHigh: Float = 0
        for _ in 0..<800 { outLow = low.process(0.1) }
        for _ in 0..<2400 { outHigh = high.process(0.1) }
        #expect(abs(outLow - outHigh) < 0.002)
    }

    @Test func stereoLimitingPreservesChannelBalance() {
        // Left clips heavily while right is quieter; linked limiting scales both channels equally
        let result = run([4.0, 1.0], gain: 1, channels: 2)
        #expect(result.limited)
        let ratio = Double(result.pcm[0]) / Double(result.pcm[1])
        #expect(abs(ratio - 4.0) < 0.02)
    }
}

@Suite struct Meter {
    @Test func risesQuicklyAndFallsSteadily() {
        let meter = MeterBallistics()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        _ = meter.advance(to: -60, at: start)
        var reading = meter.advance(to: -10, at: start.addingTimeInterval(0.1))
        #expect(reading.level > -12)
        // A tenth of a second at 36 dB per second
        reading = meter.advance(to: -60, at: start.addingTimeInterval(0.2))
        #expect(abs(reading.level - (reading.peak - 3.6)) < 0.5)
    }

    @Test func peakHoldsThenFalls() {
        let meter = MeterBallistics()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        _ = meter.advance(to: -60, at: start)
        var time = 0.0
        var reading = meter.advance(to: 0, at: start)
        for _ in 0..<5 {
            time += 0.1
            reading = meter.advance(to: 0, at: start.addingTimeInterval(time))
        }
        let peak = reading.peak
        time += 0.1
        reading = meter.advance(to: -60, at: start.addingTimeInterval(time))
        #expect(reading.peak == peak)
        // One second of hold, then 60 dB at 18 dB per second
        for _ in 0..<50 {
            time += 0.1
            reading = meter.advance(to: -60, at: start.addingTimeInterval(time))
        }
        #expect(reading.isSettled)
        #expect(reading.level == MeterBallistics.floor)
        #expect(reading.peak == MeterBallistics.floor)
    }
}
