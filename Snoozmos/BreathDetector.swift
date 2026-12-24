import Foundation

/// Hears a gentle exhale in a stream of loudness values. Nothing is recorded or kept.
struct BreathDetector {
    private var floor = 0.004
    private var warmth: TimeInterval = 0
    private var held: TimeInterval = 0
    private var hasBeenQuiet = false

    /// Forgets the breath in progress, so the next one must start from quiet.
    mutating func startOver() {
        warmth = 0
        held = 0
        hasBeenQuiet = false
    }

    /// Returns true once for each breath that lasts long enough.
    mutating func hear(_ loudness: Double, for duration: TimeInterval) -> Bool {
        let duration = min(0.1, max(0, duration))
        warmth += duration
        guard warmth >= 1 else {
            floor = floor * 0.97 + loudness * 0.03
            return false
        }
        let threshold = max(0.008, floor * 2.6 + 0.002)
        if loudness < threshold * 0.72 {
            hasBeenQuiet = true
            held = 0
            floor = floor * 0.998 + loudness * 0.002
            return false
        }
        guard hasBeenQuiet else { return false }
        held = loudness > threshold ? held + duration : max(0, held - duration * 2)
        guard held >= 0.42 else { return false }
        hasBeenQuiet = false
        held = 0
        return true
    }
}

/// Keeps the band where breath is heard, 180 to 3500 Hz, and measures how loud it is.
struct BreathBand {
    private var high: Biquad
    private var low: Biquad

    init(sampleRate: Double) {
        high = Biquad(isHighPass: true, frequency: 180, sampleRate: sampleRate)
        low = Biquad(isHighPass: false, frequency: 3500, sampleRate: sampleRate)
    }

    mutating func loudness(of samples: UnsafeBufferPointer<Float>) -> Double {
        guard !samples.isEmpty else { return 0 }
        var sum = 0.0
        for sample in samples {
            let value = low.process(high.process(Double(sample)))
            sum += value * value
        }
        return (sum / Double(samples.count)).squareRoot()
    }
}

private struct Biquad {
    private let b0, b1, b2, a1, a2: Double
    private var z1 = 0.0, z2 = 0.0

    init(isHighPass: Bool, frequency: Double, sampleRate: Double) {
        let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let alpha = sin(w) / 2.0.squareRoot(), a0 = 1 + alpha
        let edge = isHighPass ? (1 + cos(w)) / 2 : (1 - cos(w)) / 2
        b0 = edge / a0
        b1 = (isHighPass ? -(1 + cos(w)) : 1 - cos(w)) / a0
        b2 = edge / a0
        a1 = -2 * cos(w) / a0
        a2 = (1 - alpha) / a0
    }

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}
