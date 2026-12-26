import Foundation

private struct SiegeAir {
    let rate: Double
    let count: Int
    var left: [Float]
    var right: [Float]
    var state: UInt64

    init(_ rate: Double, _ seconds: Int, _ seed: UInt64) {
        self.rate = rate
        count = Int((rate * Double(seconds)).rounded())
        left = .init(repeating: 0, count: count)
        right = .init(repeating: 0, count: count)
        state = seed
    }

    mutating func random() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 32) / 4294967296
    }

    mutating func wash(_ low: Double, _ high: Double, _ strength: Double, _ gust: Double) {
        let a = 1 - exp(-2 * .pi * low / rate)
        let b = 1 - exp(-2 * .pi * high / rate)
        let knots = Int(Double(count) / rate * gust) + 3
        let gains = (0..<knots).map { _ in 0.18 + random() }
        for side in 0...1 {
            var fast = 0.0
            var slow = 0.0
            var smooth = 0.0
            var channel = [Float]()
            if side == 0 { swap(&channel, &left) } else { swap(&channel, &right) }
            let warmup = min(count, Int(rate * 0.3))
            var tail = [Double]()
            tail.reserveCapacity(warmup)
            for _ in 0..<warmup { tail.append(random() * 2 - 1) }
            for i in -warmup..<count {
                let white = i < 0 ? tail[i + warmup] : (i >= count - warmup ? tail[i - count + warmup] : random() * 2 - 1)
                fast += b * (white - fast)
                smooth += b * (fast - smooth)
                slow += a * (smooth - slow)
                if i < 0 { continue }
                let position = Double(i) * Double(knots) / Double(count)
                let k = Int(position)
                let t = position - Double(k)
                let gain = gains[k] + (gains[(k + 1) % knots] - gains[k]) * t * t * (3 - 2 * t)
                channel[i] += Float((smooth - slow) * gain * strength / sqrt(b))
            }
            if side == 0 { swap(&channel, &left) } else { swap(&channel, &right) }
        }
    }

    mutating func impacts(_ density: Double, _ frequency: Double, _ decay: Double, _ level: Double, _ roughness: Double, _ drift: Double = 0) {
        let events = Int(Double(count) / rate * density)
        for _ in 0..<events {
            var i = Int(random() * Double(count))
            let pan = 0.04 + 0.92 * random()
            var j = (i + Int(pan * rate * 0.00068)) % count
            let gain = level * (0.15 + pow(random(), 3))
            let l = Float(sqrt(1 - pan) * gain)
            let r = Float(sqrt(pan) * gain)
            let f = frequency * (0.65 + 0.8 * random())
            let duration = decay * (0.55 + random())
            let step = 2 * Double.pi * f / rate
            let attenuation = exp(-1 / (rate * duration))
            let attack = exp(-1 / (rate * min(0.018, duration * 0.12)))
            let length = Int(rate * duration * 8)
            var phase = 0.0
            var envelope = 1.0
            var onset = 1.0
            var noise = 0.0
            let bandwidth = min(1, step * 1.8)
            for _ in 0..<length {
                noise += bandwidth * (random() * 2 - 1 - noise)
                let sound = Float(envelope * (1 - onset) * ((1 - roughness) * sin(phase) + roughness * noise * 2))
                left[i] += l * sound
                right[j] += r * sound
                phase += step * (1 + drift * (1 - envelope) + noise * roughness)
                envelope *= attenuation
                onset *= attack
                i += 1
                j += 1
                if i == count { i = 0 }
                if j == count { j = 0 }
            }
        }
    }

    mutating func finish(interior: Bool = false, ending: Bool = false) -> StereoClip {
        let delays = interior ? [0.013, 0.027, 0.046, 0.079, 0.121, 0.183, 0.272] : [0.041, 0.089, 0.154]
        let dryL = left
        let dryR = right
        for (tap, delay) in delays.enumerated() {
            var j = (count - Int(rate * delay)) % count
            var k = (count - Int(rate * delay * 1.13)) % count
            let gain = Float((interior ? 0.39 : 0.16) * pow(0.74, Double(tap)))
            for i in 0..<count {
                left[i] += dryR[j] * gain
                right[i] += dryL[k] * gain
                j += 1
                k += 1
                if j == count { j = 0 }
                if k == count { k = 0 }
            }
        }
        var peak: Float = 0
        var weight = 0.0
        var dcL = 0.0
        var dcR = 0.0
        for i in 0..<count {
            let t = Double(i) / rate
            let remaining = Double(count - 1 - i) / rate
            let u = ending ? min(1, t * 5, remaining / 4) : 1
            let w = u * u * (3 - 2 * u)
            weight += w
            dcL += (Double(left[i])) * w
            dcR += (Double(right[i])) * w
        }
        for i in 0..<count {
            let u = ending ? min(1, Double(i) * 5 / rate, Double(count - 1 - i) / (rate * 4)) : 1
            let w = Float(u * u * (3 - 2 * u))
            left[i] = (left[i] - Float(dcL / weight)) * w
            right[i] = (right[i] - Float(dcR / weight)) * w
            peak = max(peak, abs(left[i]), abs(right[i]))
        }
        let scale = 0.74 / max(peak, 0.001)
        for i in 0..<count {
            left[i] *= scale
            right[i] *= scale
        }
        return StereoClip(left: left, right: right, sampleRate: rate)
    }
}

func synthesizeBed(_ bed: AmbientBed, sampleRate: Double) -> StereoClip {
    let index = AmbientBed.allCases.firstIndex(of: bed)!
    var air = SiegeAir(sampleRate, 21 + index, UInt64(index + 431))
    switch bed {
    case .rain:
        air.wash(310, 7600, 0.16, 0.38)
        air.wash(85, 840, 0.08, 0.22)
        air.impacts(310, 2700, 0.003, 0.24, 0.67, 0.24)
        air.impacts(94, 480, 0.009, 0.17, 0.87, -0.4)
        air.impacts(29, 4600, 0.012, 0.082, 0.17)
    case .wind:
        air.wash(31, 157, 0.36, 0.26)
        air.wash(132, 530, 0.2, 0.43)
        air.wash(470, 1230, 0.073, 0.63)
        air.impacts(0.44, 370, 0.41, 0.053, 0.38, -0.25)
    case .torchFire:
        air.wash(64, 380, 0.19, 1.24)
        air.wash(400, 3600, 0.07, 3.3)
        air.impacts(53, 4200, 0.0017, 0.39, 0.94)
        air.impacts(7, 1060, 0.009, 0.43, 0.79, -0.54)
    case .distantBattle:
        air.wash(54, 350, 0.22, 0.55)
        air.wash(330, 1030, 0.063, 1.1)
        air.impacts(6, 291, 0.18, 0.099, 0.46, -0.31)
        air.impacts(2.7, 1650, 0.048, 0.071, 0.33)
        air.impacts(0.77, 81, 0.22, 0.29, 0.66, -0.39)
    case .keepInterior:
        air.wash(36, 152, 0.15, 0.18)
        air.wash(160, 620, 0.038, 0.42)
        air.impacts(1.7, 880, 0.035, 0.36, 0.13, 0.95)
        air.impacts(2.9, 2100, 0.012, 0.085, 0.56, 0.4)
    }
    return air.finish(interior: bed == .keepInterior)
}

func synthesizeScore(_ layer: ScoreLayer, sampleRate: Double) -> StereoClip {
    synthesizeMusic(layer, sampleRate: sampleRate)
}
