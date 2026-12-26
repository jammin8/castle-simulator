import Foundation
import Accelerate

private struct FoleyFilter {
    var a = 0.0, b = 0.0, gain = 0.0
    var previous = 0.0, older = 0.0

    mutating func tune(_ frequency: Double, _ bandwidth: Double, _ rate: Double) {
        let angle = 2 * Double.pi * min(frequency / rate, 0.46)
        let r = exp(-Double.pi * bandwidth / rate)
        a = 2 * r * cos(angle)
        b = -r * r
        gain = sqrt(2 * (1 - r * r)) * sin(angle)
    }

    mutating func tick(_ input: Double) -> Double {
        let output = gain * input + a * previous + b * older
        older = previous
        previous = output
        return output
    }
}

private struct Foley {
    let rate: Double
    var seed: UInt64
    var samples: [Double]

    mutating func random() -> Double {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return Double(seed >> 11) * 0x1p-53
    }

    mutating func noise() -> Double { 2 * random() - 1 }

    mutating func burst(_ start: Double, _ hz: Double, _ width: Double, _ decay: Double, _ level: Double, rise: Double = 0.0008) {
        var filter = FoleyFilter()
        filter.tune(hz, width, rate)
        let first = Int(rate * start)
        let end = min(samples.count, first + Int(7 * decay * rate))
        guard first < end else { return }
        let loss = exp(-1 / (rate * decay))
        let attack = exp(-1 / (rate * rise))
        var env = level, ramp = 1.0
        for i in first..<end {
            samples[i] += filter.tick(noise()) * env * (1 - ramp)
            env *= loss
            ramp *= attack
        }
    }

    mutating func ring(_ start: Double, _ hz: Double, _ decay: Double, _ level: Double) {
        let first = Int(rate * start)
        let end = min(samples.count, first + Int(7 * decay * rate))
        guard hz < 0.46 * rate, first < end else { return }
        let angle = 2 * Double.pi * hz / rate
        let r = exp(-1 / (rate * decay))
        let a = 2 * r * cos(angle), b = -r * r
        var x = 0.0, y = -level * sin(angle) / r
        for i in first..<end {
            samples[i] += x
            let next = a * x + b * y
            y = x
            x = next
        }
    }

    mutating func strike(_ t: Double, _ hz: Double, _ strength: Double, _ life: Double) {
        burst(t, hz, hz * 0.65, life, strength)
        burst(t, hz * 4, hz * 3, life * 0.43, strength * 0.65)
        burst(t, 3100 + 900 * noise(), 3800, 0.008, strength * 0.53)
        ring(t, hz * 0.8, life * 0.62, strength * 0.48)
    }

    mutating func steel(_ t: Double, _ fundamental: Double, _ life: Double, _ level: Double, bar: Bool = false) {
        let aspect = 0.48 + random() * 0.33
        let pitch = fundamental * (1 + 0.065 * noise())
        strike(t, pitch * 0.51, level, 0.039)
        burst(t, 5700, 4200, 0.022, level)
        for i in 0..<(bar ? 6 : 15) {
            let m = Double(i % 5 + 1), n = Double(i / 5 + 1)
            let ratio = bar ? pow((Double(i) + 1.5) / 1.5, 2) : (m * m + aspect * n * n) / (1 + aspect)
            let f = pitch * ratio * (1 + 0.014 * noise())
            let sustain = life * (0.76 + 0.47 * random()) / pow(ratio, 0.38)
            let gain = level * (0.25 + 0.46 * random()) / pow(ratio, 0.47)
            ring(t, f, sustain, gain)
            ring(t, f * (1.003 + 0.009 * random()), sustain * 0.71, gain * 0.58)
        }
    }

    mutating func rubble(_ t: Double, _ span: Double, _ count: Int, _ gain: Double) {
        for _ in 0..<count {
            let age = pow(random(), 1.4)
            let size = (0.12 + 0.88 * pow(random(), 3)) * (1 - 0.52 * age)
            let f = 145 / size
            let when = t + span * age
            let level = gain * sqrt(size) * (1 - age * 0.8)
            burst(when, f, f * 0.8, 0.013 + size * 0.05, level)
            burst(when, f * 3.2, f * 2, 0.007, level * 0.85)
            ring(when, f * 1.7, 0.009 + 0.02 * size, level * 0.57)
            burst(when + 0.03 + 0.09 * random(), f * 1.2, f, 0.014, level * 0.32)
        }
    }

    mutating func wood(_ t: Double, _ gain: Double, _ span: Double) {
        strike(t, 103 + 23 * noise(), gain, 0.096)
        for _ in 0..<19 {
            let age = random()
            let time = t + span * age * age
            let f = 240 + 1250 * random()
            let g = gain * (1 - age * 0.68)
            burst(time, f * 2, f * 2.3, 0.009, g)
            ring(time, f, 0.026, g * 0.43)
        }
    }

    mutating func creak(_ duration: Double) {
        var stress = 0.0, threshold = 1.0
        var box = FoleyFilter(), fiber = FoleyFilter()
        box.tune(149 + noise() * 19, 31, rate)
        fiber.tune(610, 68, rate)
        let speed = 61 + 14 * noise()
        for i in 0..<Int(rate * duration) {
            let t = Double(i) / rate, u = t / duration
            let load = sin(Double.pi * u)
            stress += (speed + u * 106) * (0.68 + 0.32 * sin(17 * t) + 0.22 * noise()) / rate
            var impulse = 0.0
            if stress >= threshold {
                impulse = stress
                stress *= 0.12
                threshold = 1 + 0.18 * noise()
                fiber.tune(460 + 280 * u + 39 * noise(), 58, rate)
            }
            let friction = impulse + noise() * 0.024 * stress
            samples[i] += load * (box.tick(friction) + fiber.tick(friction) * 0.69)
        }
    }

    mutating func string(_ t: Double, _ hz: Double, _ level: Double) {
        let period = max(3, Int(rate / hz))
        let cutoff = min(5200, hz * 21)
        let blend = 1 - exp(-2 * Double.pi * cutoff / rate)
        var excitation = 0.0
        var delay = (0..<period).map { _ in
            excitation += blend * (noise() - excitation)
            return excitation * 1.5
        }
        let first = Int(rate * t)
        var j = 0
        let loss = exp(-1 / (hz * 0.074))
        for i in first..<min(samples.count, first + Int(rate * 0.44)) {
            let next = j + 1 == period ? 0 : j + 1
            let x = delay[j]
            delay[j] = loss * (x + delay[next]) * 0.5
            samples[i] += level * x * min(1, Double(i - first) / (0.001 * rate))
            j = next
        }
        strike(t, hz * 0.71, level * 0.49, 0.039)
    }

    mutating func flight(_ arrow: Bool) {
        let speed = arrow ? 74.0 : 39.0
        let offset = arrow ? 3.6 : 9.4
        let hz = (arrow ? 1450.0 : 132.0) * (1 + noise() * 0.16)
        let center = 0.46 + noise() * 0.07
        var wake = FoleyFilter(), hiss = FoleyFilter(), whistle = FoleyFilter()
        var pressure = 0.0, turbulence = 0.0
        for i in samples.indices {
            if i % 32 == 0 {
                let x = speed * (Double(i) - center * Double(samples.count)) / rate
                let distance = hypot(offset, x)
                let f = hz * 343 / (343 + speed * x / distance)
                pressure = pow(offset / distance, 1.65)
                wake.tune(f * 0.48, f * 0.52, rate)
                hiss.tune(f * 2.9, f * 2.6, rate)
                whistle.tune(f * 1.41, f * 0.053, rate)
            }
            turbulence += 0.006 * (noise() - turbulence)
            let air = wake.tick(noise()) + hiss.tick(noise()) * 0.62 + whistle.tick(noise()) * 0.43
            samples[i] += pressure * (1 + 3 * turbulence) * air
        }
    }

    mutating func cry(_ pain: Bool) {
        for voice in 0..<(pain ? 1 : 9) {
            let first = voice == 0 ? 0 : Int(rate * random() * 0.39)
            let duration = (pain ? 0.84 : 1.49) * (1 + noise() * 0.16)
            let pitch = (pain ? 217.0 : 159.0) * (1 + noise() * 0.28)
            let tract = 1 + noise() * 0.13
            var mouth = FoleyFilter(), throat = FoleyFilter(), edge = FoleyFilter()
            var phase = 0.0, jitter = 1.0, shimmer = 1.0, f = pitch
            var envelope = 0.0, breath = 0.0, previous = 0.0
            for j in 0..<Int(duration * rate) {
                if j % 64 == 0 {
                    let u = Double(j) / (duration * rate)
                    let opening = sin(Double.pi * pow(u, pain ? 0.56 : 0.86))
                    let contour = pain ? 1.51 - 0.97 * u : 0.8 + 0.53 * opening + 0.13 * u
                    f = pitch * (contour + 0.037 * sin(41 * u + tract * 9))
                    envelope = min(1, u * 22) * pow(1 - u, 0.62) * (0.6 + opening)
                    breath = 0.029 + 0.087 * (1 - opening)
                    mouth.tune((430 + 410 * opening) * tract, 98, rate)
                    throat.tune((pain ? 1810 - 540 * u : 970 + 312 * opening) * tract, 144, rate)
                    edge.tune((2610 + 215 * opening) * tract, 236, rate)
                }
                phase += f * jitter / rate
                if phase >= 1 {
                    phase -= 1
                    jitter = 1 + 0.049 * noise()
                    shimmer = 1 + 0.21 * noise()
                }
                let open = min(1, phase / 0.66)
                let flow = 6.75 * open * open * (1 - open)
                let source = (flow - previous) * shimmer * 18 + breath * noise()
                previous = flow
                let vocal = mouth.tick(source) + 0.61 * throat.tick(source) + 0.33 * edge.tick(source)
                samples[first + j] += envelope * vocal * (voice == 0 ? 1 : 0.54)
            }
        }
    }

    mutating func horn() {
        let fundamental = 93 + 11 * noise()
        let length = rate / fundamental
        var bore = Array(repeating: 0.0, count: Int(length * 1.15) + 2)
        var travel = length, target = length
        var lip = FoleyFilter(), bell = FoleyFilter(), body = FoleyFilter()
        body.tune(fundamental, 21, rate)
        bell.tune(649 + 65 * noise(), 340, rate)
        var j = 0, pressure = 0.0, reflection = 0.0, opening = 0.0
        for i in samples.indices {
            if i % 32 == 0 {
                let t = Double(i) / rate
                let remaining = Double(samples.count - i) / rate
                pressure = min(1, t * 5) * min(1, remaining * 2.2) * (0.92 + 0.06 * sin(8 * t))
                let flex = 0.018 * sin(13 * t) + 0.008 * sin(32 * t) - 0.071 * (1 - pressure)
                target = length / (1 + flex)
                lip.tune(fundamental * (0.86 + pressure * 0.18 + flex), 11, rate)
            }
            travel += 0.002 * (target - travel)
            let delay = Int(travel)
            let first = j >= delay ? j - delay : j + bore.count - delay
            let second = first == 0 ? bore.count - 1 : first - 1
            let returning = bore[first] + (travel - Double(delay)) * (bore[second] - bore[first])
            reflection += 0.36 * (returning - reflection)
            let difference = pressure - reflection
            let displacement = lip.tick(difference + noise() * 0.021)
            opening = min(1, max(0, 0.25 + 0.15 * displacement))
            let flow = opening * sqrt(abs(difference)) * (difference < 0 ? -1 : 1)
            let wave = tanh(0.79 * reflection + 1.6 * flow + noise() * 0.013 * pressure)
            bore[j] = wave
            j = j + 1 == bore.count ? 0 : j + 1
            samples[i] = pressure * (body.tick(wave) * 0.22 + bell.tick(wave - reflection) * 0.59 + flow)
        }
    }

    mutating func thunder(_ near: Bool) {
        if near {
            let width = Int(rate * (0.005 + 0.007 * random()))
            let first = Int(rate * 0.004)
            for j in 0..<width {
                samples[first + j] += 2.4 * (1 - 2 * Double(j) / Double(width))
            }
            burst(0.004, 2100, 3300, 0.064, 1.35)
            strike(0.009, 73, 2.7, 0.24)
        }
        let span = near ? 4.8 : 5.7
        for _ in 0..<47 {
            let age = random()
            let f = (near ? 54 : 36) + (1 - age) * 93 * random()
            let t = span * age * age
            let g = (1 - 0.83 * age) * (0.28 + random() * 0.57)
            burst(t, f, f * 0.81, 0.31 + random() * 0.43, g, rise: near ? 0.027 : 0.18)
            burst(t, f * 3, f * 2.7, 0.17, g * (near ? 0.46 : 0.19), rise: 0.053)
        }
    }

    mutating func render(_ cue: SoundCue) -> [Float] {
        let pitch = 1 + noise() * 0.11
        var peak = 0.77
        switch cue {
        case .swordClash:
            steel(0, 619, 0.34, 1, bar: true)
            steel(0.003, 761, 0.29, 0.81, bar: true)
            burst(0.016, 3260, 2500, 0.071, 0.31)
        case .shieldImpact:
            strike(0, 92 * pitch, 1.7, 0.11)
            steel(0.003, 252, 0.18, 0.87)
        case .armorHit:
            for i in 0..<5 { steel(Double(i) * 0.024 * random(), 475 + random() * 413, 0.068, 1 / sqrt(Double(i + 1))) }
        case .bodyFall:
            strike(0, 71 * pitch, 1.4, 0.114)
            strike(0.105 + random() * 0.055, 107, 0.76, 0.079)
            burst(0.07, 531, 800, 0.166, 0.32)
            steel(0.16, 510, 0.054, 0.21)
        case .bowVolley:
            for _ in 0..<12 { string(random() * 0.213, 119 + random() * 107, 0.72 + random() * 0.49) }
            burst(0, 1590, 1710, 0.155, 0.48, rise: 0.069)
        case .arrowFlight, .boulderFlight:
            flight(cue == .arrowFlight)
            peak = cue == .arrowFlight ? 0.53 : 0.72
        case .arrowImpact:
            strike(0, 197 * pitch, 1.1, 0.056)
            ring(0.007, 321 * pitch, 0.075, 0.38)
            burst(0.019, 1380, 950, 0.035, 0.27)
        case .marchArmor:
            peak = 0.51
            for i in 0..<4 {
                let t = Double(i) * 0.35 + random() * 0.025
                strike(t, 91 + noise() * 12, 1, 0.065)
                steel(t + 0.027, 723, 0.056, 0.39)
                steel(t + 0.064, 531, 0.045, 0.23)
            }
        case .warCry, .painCry: cry(cue == .painCry)
        case .warHorn: horn()
        case .ramImpact:
            strike(0, 55 * pitch, 2, 0.21)
            wood(0.014, 0.81, 0.18)
            steel(0.041, 144, 0.19, 0.36)
        case .gateBreak:
            wood(0, 1.3, 0.32)
            wood(0.29, 1, 0.55)
            steel(0.39, 238, 0.17, 0.69)
            rubble(0.42, 1.33, 68, 0.71)
        case .stoneImpact:
            strike(0, 79 * pitch, 1.8, 0.135)
            rubble(0.004, 0.61, 35, 0.76)
        case .wallCollapse:
            peak = 0.89
            strike(0, 48 * pitch, 2, 0.42)
            burst(0, 87, 106, 1.03, 1.4, rise: 0.24)
            rubble(0, 3.6, 329, 1)
            rubble(0.57, 2.1, 127, 1.2)
        case .rubbleSettle:
            peak = 0.45
            rubble(0, 1.68, 53, 0.61)
        case .catapultCreak: creak(1.63)
        case .catapultRelease:
            wood(0, 0.79, 0.084)
            string(0.023, 62 * pitch, 1.1)
            burst(0.02, 263, 361, 0.23, 0.87, rise: 0.08)
            strike(0.33, 86, 1.4, 0.081)
        case .thunderNear, .thunderFar:
            thunder(cue == .thunderNear)
            peak = cue == .thunderNear ? 0.89 : 0.47
        case .oilIgnite:
            burst(0, 89 * pitch, 110, 0.452, 1.5, rise: 0.055)
            burst(0.015, 470, 610, 0.67, 0.72, rise: 0.14)
            for _ in 0..<91 { burst(random() * 1.86, 1200 + 3800 * random(), 2600, 0.003 + random() * 0.009, 0.37 * random()) }
        case .woodBreak: wood(0, 1, 0.29)
        case .footstepStone:
            peak = 0.39
            strike(0, 134 * pitch, 1, 0.042)
            strike(0.062 + random() * 0.023, 193, 0.57, 0.035)
            rubble(0, 0.15, 9, 0.23)
        }
        var low = 0.0, total = 0.0, weight = 0.0
        let alpha = 1 - exp(-2 * Double.pi * 26 / rate)
        let count = samples.count
        func fade(_ i: Int) -> Double {
            min(1, Double(i) / (rate * 0.00045), Double(count - 1 - i) / (rate * 0.038))
        }
        for i in samples.indices {
            low += (samples[i] - low) * alpha
            samples[i] -= low
            let w = fade(i)
            total += samples[i] * w
            weight += w
        }
        let mean = total / weight
        for i in samples.indices { samples[i] = (samples[i] - mean) * fade(i) }
        let scale = peak / max(1e-12, vDSP.maximumMagnitude(samples))
        return samples.map { Float($0 * scale) }
    }
}

func synthesizeCue(_ cue: SoundCue, variant: Int, sampleRate: Double) -> [Float] {
    let duration: Double
    switch cue {
    case .thunderFar: duration = 8.3
    case .thunderNear: duration = 7.2
    case .wallCollapse: duration = 4.3
    case .warHorn: duration = 2.87
    case .oilIgnite: duration = 2.67
    case .warCry, .gateBreak, .boulderFlight: duration = 2.19
    case .rubbleSettle, .swordClash: duration = 1.97
    case .catapultCreak: duration = 1.65
    case .marchArmor: duration = 1.5
    case .ramImpact: duration = 1.31
    case .painCry, .catapultRelease, .shieldImpact, .stoneImpact: duration = 1.03
    case .arrowFlight, .bodyFall, .bowVolley: duration = 0.79
    case .footstepStone: duration = 0.37
    case .woodBreak, .armorHit, .arrowImpact: duration = 0.56
    }
    let key = cue.rawValue.utf8.reduce(UInt64(truncatingIfNeeded: variant) &+ 37) { ($0 ^ UInt64($1)) &* 1099511628211 }
    var source = Foley(rate: sampleRate, seed: key | 1, samples: .init(repeating: 0, count: Int(duration * sampleRate)))
    return source.render(cue)
}
