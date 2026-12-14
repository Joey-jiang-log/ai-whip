import AppKit
import Foundation

@MainActor
public final class SoundFX {
    private var cachedClips: [Int: Data] = [:]
    private var activeSound: NSSound?

    public init() {}

    public func play(level: IntensityLevel, combo: Int) {
        let tierKey: Int
        if level == .berserk || combo >= 4 {
            tierKey = 2
        } else if level == .furious || level == .pua || combo >= 2 {
            tierKey = 1
        } else {
            tierKey = 0
        }

        let wavData: Data
        if let cached = cachedClips[tierKey] {
            wavData = cached
        } else {
            wavData = Self.synthesizeClip(tierKey: tierKey)
            cachedClips[tierKey] = wavData
        }

        activeSound?.stop()
        if let sound = NSSound(data: wavData) {
            sound.volume = tierKey == 2 ? 0.36 : 0.28
            activeSound = sound
            sound.play()
        }
    }

    private static func synthesizeClip(tierKey: Int) -> Data {
        let sampleRate = 44_100
        let duration: Double = tierKey == 2 ? 0.145 : (tierKey == 1 ? 0.12 : 0.095)
        let frameCount = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: frameCount)

        // Deterministic noise seed for crisp whip transient without relying on runtime RNG overhead.
        var lfsr: UInt32 = 0xACE1_1337
        for i in 0..<frameCount {
            let t = Double(i) / Double(sampleRate)

            // 1. Punchy sub-bass thump (pitch sweep down from 170Hz -> 52Hz)
            let thumpDecay = exp(-t * (tierKey == 0 ? 48.0 : 32.0))
            let freq = 52.0 + 135.0 * exp(-t * 42.0)
            let thump = sin(2.0 * .pi * freq * t) * thumpDecay * (tierKey == 2 ? 0.72 : 0.56)

            // 2. Crisp whip crack transient (short high-frequency snap)
            lfsr ^= lfsr << 13
            lfsr ^= lfsr >> 17
            lfsr ^= lfsr << 5
            let noise = (Double(Int32(bitPattern: lfsr)) / Double(Int32.max))
            let crackDecay = exp(-t * 145.0)
            var crack = noise * crackDecay * (tierKey == 2 ? 0.45 : 0.32)

            // 3. Double-crack echo for berserk / high combo
            if tierKey == 2 && t >= 0.048 {
                let t2 = t - 0.048
                let crack2 = noise * exp(-t2 * 130.0) * 0.38
                crack += crack2
            }

            let mixed = max(-0.96, min(0.96, thump + crack))
            samples[i] = Int16(mixed * Double(Int16.max))
        }

        return encodeWAV(samples: samples, sampleRate: sampleRate)
    }

    private static func encodeWAV(samples: [Int16], sampleRate: Int) -> Data {
        let dataBytes = samples.count * MemoryLayout<Int16>.size
        let totalBytes = 44 + dataBytes
        var data = Data(capacity: totalBytes)

        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 4))
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 2))
        }

        data.append(contentsOf: "RIFF".utf8)
        appendU32(UInt32(36 + dataBytes))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendU32(16) // PCM chunk size
        appendU16(1)  // PCM format
        appendU16(1)  // Mono
        appendU32(UInt32(sampleRate))
        appendU32(UInt32(sampleRate * 2))
        appendU16(2)  // Block align
        appendU16(16) // Bits per sample
        data.append(contentsOf: "data".utf8)
        appendU32(UInt32(dataBytes))

        samples.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress {
                data.append(UnsafeBufferPointer(start: UnsafeRawPointer(base).assumingMemoryBound(to: UInt8.self), count: dataBytes))
            }
        }
        return data
    }
}
