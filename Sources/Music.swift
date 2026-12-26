import Foundation

enum MusicArmy: String, CaseIterable {
    case attackers, defenders
}

enum MusicPiece: String, CaseIterable {
    case council, dread, march, battle, desperation, lull, dawn, victory, defeat

    init(_ layer: ScoreLayer) { self = MusicPiece(rawValue: layer.rawValue)! }
}

struct MusicMoment: Equatable {
    var phrase: Int
    var watch: Int
    var army: MusicArmy
}

struct MusicNote: Equatable {
    var beat: Double
    var beats: Double
    var pitch: Double
}

struct MusicChord {
    var beat: Double
    var beats: Double
    var tones: [Double]
}

struct MusicCell {
    let name: String
    let harmony: String
    let lead: String
    let fragment: String
    let reply: String
    let gut: String
}

enum MusicPlan {
    static let title = "The Second Degree"
    static let tempo = 52.5
    static let beatsPerBar = 7
    static let barsPerPhrase = 2
    static let phraseBeats = 14.0
    static let phraseSeconds = 16.0
    static let nightMode = "D Eb F G A B C"
    static let dawnMode = "D E F G A B C"

    static let watchMotif = "A3:2.5 G3:0.5 B3:4 Eb3:3 D3:4"
    static let attackersMotif = "Eb3:1 F3:0.5 D3:2 A3:1 B3:2.5"
    static let defendersMotif = "D3:2 Eb3:1 B3:1.5 G3:0.5 A3:2"
    static let victoryLine = "A3:1.5 G3:0.5 B3:2 E3:2 D3:8"
    static let defeatLine = "A3:2 G3:1 B3:3 Eb3:5"

    static let cells = [
        MusicCell(name: "vigil",
                  harmony: "14 D2 A2 D3 A3",
                  lead: "r:3 D3:4 A2:2.5 G2:0.5 A2:4",
                  fragment: "r:7 A3:2.5 G3:0.5 A3:3",
                  reply: "r:5 A4:2 C5:1 A4:3",
                  gut: "D2:2 A2:2 D3:3 r:2 C3:1 A2:4"),
        MusicCell(name: "watch",
                  harmony: "3 D2 A2 D3 F3 | 4 D2 G2 D3 B3 | 3 Eb2 G2 C3 G3 | 4 D2 A2 D3 A3",
                  lead: watchMotif,
                  fragment: "A3:2.5 G3:0.5 B3:3",
                  reply: "r:7.5 G4:1 Eb4:1.5 D4:3",
                  gut: "D2:1 A2:1 F3:1 G2:2 D3:2 Eb2:1 C3:1 G3:1 D2:4"),
        MusicCell(name: "vanguard",
                  harmony: "3.5 D2 A2 D3 F3 | 3.5 B1 G2 D3 G3 | 7 C2 G2 Eb3 G3",
                  lead: attackersMotif + " F3:1 G3:0.5 Eb3:2 B3:1 C4:2.5",
                  fragment: "r:3.5 A2:1 B2:2.5 r:3.5 B2:1 C3:2.5",
                  reply: "r:4.5 D5:2.5 r:3 Eb4:1 G4:2.5",
                  gut: "D2:1.5 A2:2 B2:1 D3:2.5 C2:1.5 G2:2 C3:3.5"),
        MusicCell(name: "stone",
                  harmony: "3 D2 A2 D3 F3 | 2 D2 G2 D3 B3 | 2 D2 A2 D3 A3 | 5 F2 C3 F3 A3 | 2 G2 D3 G3 B3",
                  lead: defendersMotif + " C3:2 D3:1 A3:1.5 F3:0.5 G3:2",
                  fragment: "D3:2 Eb3:1 B2:2 A2:3",
                  reply: "r:5 A4:2 C5:3 A4:2",
                  gut: "D2:2 F3:1 G2:2 A2:2 F2:2 C3:1 A3:2 G2:2"),
        MusicCell(name: "river",
                  harmony: "4 D2 A2 D3 F3 | 3 C2 A2 F3 A3 | 3 B1 G2 D3 G3 | 4 A1 A2 D3 F3",
                  lead: "D3:2 F3:2 C3:3 B2:2 G2:1 A2:4",
                  fragment: "r:4 C3:3 B2:3 A2:3",
                  reply: "r:2 A4:2 G4:1 F4:2 D4:3",
                  gut: "D2:2 F3:2 C2:1.5 A2:1.5 B2:1 G3:2 A2:2 D3:2"),
        MusicCell(name: "cinder",
                  harmony: "4 D2 G2 Eb3 B3 | 3 D2 A2 D3 A3 | 4 D2 B2 F3 B3 | 3 D2 A2 F3 A3",
                  lead: "B3:2 Eb3:2 D3:3 F3:3 B3:1 A3:3",
                  fragment: "B3:2 Eb3:2 D3:3",
                  reply: "r:4 D5:3 B4:3 A4:2",
                  gut: "D2:2 Eb3:2 D3:3 D2:1 F3:3 A2:3"),
        MusicCell(name: "hollow",
                  harmony: "4 F2 C3 F3 A3 | 3 Eb2 G2 C3 G3 | 3 D2 G2 D3 B3 | 4 A1 A2 D3 A3",
                  lead: "C4:4 G3:2 Eb3:1 D3:3 A2:4",
                  fragment: "r:4 G3:2 Eb3:1 D3:4",
                  reply: "A4:3 C5:1 G4:3 r:3 D4:3",
                  gut: "F2:2 A3:2 Eb2:1 G3:2 D2:1 B2:2 A2:4"),
        MusicCell(name: "ascent",
                  harmony: "3 D2 A2 D3 F3 | 4 Eb2 G2 Eb3 B3 | 3 F2 C3 F3 A3 | 4 G2 D3 G3 B3",
                  lead: "D3:1.5 F3:1.5 G3:1 B3:3 C4:2 A3:1 B3:2 D4:2",
                  fragment: "r:3 Eb3:4 F3:3 G3:3",
                  reply: "r:7 C5:3 D5:4",
                  gut: "D2:1 F3:2 Eb2:2 B2:2 F2:1 C3:2 G2:2 D3:2")
    ]

    static let watches = [
        [[0, 4, 0, 6, 3, 0, 4, 1], [4, 0, 6, 0, 1, 0, 3, 6], [0, 6, 4, 0, 2, 4, 0, 3]],
        [[2, 0, 4, 2, 6, 7, 2, 0], [0, 2, 5, 4, 2, 3, 7, 4], [7, 2, 0, 6, 2, 4, 5, 2]],
        [[2, 3, 7, 1, 2, 5, 3, 4], [3, 2, 6, 3, 7, 2, 1, 5], [1, 2, 4, 3, 5, 2, 7, 3]],
        [[5, 3, 6, 1, 5, 4, 3, 0], [6, 5, 1, 3, 0, 5, 7, 1], [3, 1, 5, 6, 5, 3, 4, 1]],
        [[1, 7, 3, 1, 6, 7, 1, 0], [7, 1, 0, 3, 1, 4, 7, 1], [3, 1, 7, 0, 1, 6, 7, 4]]
    ]
    static let dawnParagraph = [0, 1, 6, 1, 4, 3, 0, 1]

    static func pitch(_ name: Substring) -> Double {
        let steps: [Character: Double] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var value = steps[name.first!]!
        if name.dropFirst().first == "b" { value -= 1 }
        if name.dropFirst().first == "#" { value += 1 }
        return value + 12 * (Double(String(name.last!))! + 1)
    }

    static func notes(_ line: String, dawn: Bool = false) -> [MusicNote] {
        var beat = 0.0
        return line.split(separator: " ").compactMap { word in
            let parts = word.split(separator: ":")
            let beats = Double(String(parts[1]))!
            defer { beat += beats }
            return parts[0] == "r" ? nil : MusicNote(beat: beat, beats: beats, pitch: lifted(pitch(parts[0]), dawn))
        }
    }

    static func chords(_ text: String, dawn: Bool = false) -> [MusicChord] {
        var beat = 0.0
        return text.split(separator: "|").map { part in
            let words = part.split(separator: " ")
            let beats = Double(String(words[0]))!
            defer { beat += beats }
            return MusicChord(beat: beat, beats: beats, tones: words.dropFirst().map { lifted(pitch($0), dawn) })
        }
    }

    static func lifted(_ pitch: Double, _ dawn: Bool) -> Double {
        dawn && Int(pitch) % 12 == 3 ? pitch + 1 : pitch
    }

    static func cell(_ phrase: Int, watch: Int, seed: UInt64) -> Int {
        let paragraphs = watches[min(5, max(1, watch)) - 1]
        var dice = Dice(seed, 11, 0)
        var order = dice.index(paragraphs.count)
        var turn = dice.index(8)
        for _ in 0..<phrase / 8 {
            let last = paragraphs[order][(turn + 7) % 8]
            order = (order + 1 + dice.index(paragraphs.count - 1)) % paragraphs.count
            turn = dice.index(8)
            while paragraphs[order][turn] == last { turn = (turn + 1) % 8 }
        }
        return paragraphs[order][(turn + phrase % 8) % 8]
    }

    static func brightens(_ moment: MusicMoment) -> Bool { moment.watch >= 5 && moment.phrase % 4 == 3 }
}

private struct Dice {
    var state: UInt64

    init(_ seed: UInt64, _ a: Int, _ b: Int) {
        state = seed &* 0x9E3779B97F4A7C15 ^ UInt64(bitPattern: Int64(a)) &* 0xD1B54A32D192ED03 ^ UInt64(bitPattern: Int64(b)) &* 0x8CB92BA72F3D8DD7
        _ = next()
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / 9007199254740992 }
    mutating func index(_ count: Int) -> Int { Int(unit() * Double(count)) }
    mutating func range(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    mutating func bell() -> Double { (unit() + unit() + unit() - 1.5) * 1.1547 }
}

private enum Waves {
    static let sizes = [5, 8, 12, 18, 27, 40, 60]
    static let gut = sizes.map { table($0) { k in pow(k, -0.95) * (1 - 0.55 * exp(-pow((k - 9) / 1.4, 2))) } }
    static let gutDark = sizes.map { table($0) { k in pow(k, -1.55) } }
    static let throat = sizes.map { table($0) { k in pow(k, -1.45) } }
    static let throatDark = sizes.map { table($0) { k in pow(k, -2.15) } }

    static func table(_ harmonics: Int, _ level: (Double) -> Double) -> [Float] {
        var out = [Float](repeating: 0, count: 2049)
        for k in 1...harmonics {
            let gain = level(Double(k)) * (harmonics > 5 ? 0.5 + 0.5 * cos(.pi * Double(k) / Double(harmonics + 1)) : 1)
            for i in 0...2048 { out[i] += Float(gain * sin(2 * .pi * Double((i * k) & 2047) / 2048)) }
        }
        return out
    }

    static func slot(_ limit: Double) -> Int { sizes.lastIndex { Double($0) <= limit } ?? 0 }
}

private struct Touch {
    var players = 4
    var attack = 0.3
    var release = 0.35
    var spread = 5.0
    var lag = 0.06
    var vibrato = 11.0
    var vibratoAfter = 0.55
    var rate = 5.2
    var noise = 0.05
    var bright = 0.5
    var tremble = 0.0
    var scoop = 0.0
    var short = 0.0
    var pan = 0.0
    var width = 0.7
    var from: Double?
}

private final class Bus {
    let data: UnsafeMutablePointer<Float>
    let count: Int
    var used = false

    init(_ count: Int) {
        self.count = count
        data = .allocate(capacity: count)
        data.initialize(repeating: 0, count: count)
    }

    deinit { data.deallocate() }
}

private func curve(_ x: Double) -> Double {
    let u = min(1, max(0, x))
    return u * u * (3 - 2 * u)
}

@inline(__always) private func total(_ v: SIMD8<Float>) -> Float {
    let a = v.lowHalf + v.highHalf
    return (a.x + a.y) + (a.z + a.w)
}

private final class MusicHall {
    let rate: Double
    let count: Int
    let sway: Double
    var dice: Dice
    let strings: [Bus]
    let voices: [Bus]
    let dry: [Bus]
    let send: [Bus]
    var vowel = 0.35

    init(rate: Double, seconds: Double, dice: Dice, sway: Double) {
        self.rate = rate
        self.dice = dice
        self.sway = sway
        count = Int(rate * seconds)
        let n = count
        strings = (0..<2).map { _ in Bus(n) }
        voices = (0..<3).map { _ in Bus(n) }
        dry = (0..<2).map { _ in Bus(n) }
        send = (0..<2).map { _ in Bus(n) }
    }

    func time(_ beat: Double) -> Double {
        let s = sin(.pi * beat / MusicPlan.phraseBeats)
        return beat * 60 / MusicPlan.tempo + sway * s * s
    }

    func human(_ beat: Double, _ looseness: Double = 0.014) -> Double { max(0, time(beat) + 0.02 + looseness * dice.bell()) }

    func sing(_ note: MusicNote, _ level: Double, _ touch: Touch, choir: Bool) {
        let t = human(note.beat, touch.short > 0 ? 0.009 : 0.022)
        let length = max(0.08, time(note.beat + note.beats) - time(note.beat))
        let hz = 440 * pow(2, (note.pitch - 69) / 12)
        let slot = Waves.slot(min(rate * 0.46, choir ? 4200 : 6500) / hz)
        let dark = choir ? Waves.throatDark[slot] : Waves.gutDark[slot]
        let bright = choir ? Waves.throat[slot] : Waves.gut[slot]
        for player in 0..<touch.players {
            let detune = touch.spread * dice.bell()
            let start = Int((t + touch.lag * dice.unit()) * rate)
            let duration = length * (touch.short > 0 ? 1 : dice.range(0.97, 1.02))
            let release = touch.release * dice.range(0.8, 1.25)
            let attack = touch.attack * dice.range(0.8, 1.3)
            let end = min(count, start + Int((duration + release) * rate))
            guard end > start else { continue }
            let gain = level * dice.range(0.82, 1.12) / sqrt(Double(touch.players))
            let side = touch.players == 1 ? touch.pan : touch.pan + touch.width * (Double(player) / Double(touch.players - 1) * 2 - 1)
            let angle = (min(1, max(-1, side)) + 1) * .pi / 4
            let target = choir ? [voices[player % 3]] : strings
            for bus in target { bus.used = true }
            let left = choir ? Float(1) : Float(cos(angle))
            let right = Float(sin(angle))
            let a = target[0].data
            let b = target[target.count - 1].data
            var phase = UInt32(truncatingIfNeeded: dice.next())
            var noiseState = UInt32(truncatingIfNeeded: dice.next()) | 1
            var hiss: Float = 0, floor: Float = 0
            var walk = 0.0
            var level0: Float = 0
            var shimmer = 0.0
            var pulse = dice.unit() * 6
            let pace = touch.rate * dice.range(0.9, 1.1)
            let depth = touch.vibrato * dice.range(0.7, 1.25)
            let after = touch.vibratoAfter * dice.range(0.7, 1.5)
            let stroke = dice.range(3.1, 4.6)
            let offset = dice.range(0, 1.2)
            let tremor = dice.range(8.6, 11.2)
            var i = start
            let block = 32
            let step = Double(block) / rate
            let grit = Float(touch.noise)
            dark.withUnsafeBufferPointer { d in
                bright.withUnsafeBufferPointer { h in
                    while i < end {
                        let s = Double(i - start) / rate
                        walk = 0.985 * walk + 0.55 * dice.bell()
                        shimmer = 0.95 * shimmer + 0.022 * dice.bell()
                        pulse += 2 * .pi * pace * step * (1 + 0.12 * walk / 4)
                        var cents = detune + walk + depth * curve((s - after) / 0.9) * sin(pulse)
                        cents -= touch.scoop * exp(-s / 0.085)
                        if let from = touch.from { cents += (from - note.pitch) * 100 * (1 - curve(s / 0.17)) }
                        let increment = UInt32(hz * exp2(cents / 1200) / rate * 4294967296)
                        var swell = curve(s / attack)
                        if s > duration { swell *= curve(1 - (s - duration) / release) }
                        if touch.short > 0 {
                            swell *= exp(-s / touch.short)
                        } else {
                            swell *= 0.74 + 0.26 * sin(.pi * min(1, s / duration))
                            let turn = (s + offset).truncatingRemainder(dividingBy: stroke)
                            if s > 1.2 && duration - s > 0.6 { swell *= 1 - (choir ? 0.12 : 0.3) * exp(-pow((turn - 0.12) / 0.07, 2)) }
                        }
                        if touch.tremble > 0 {
                            let shake = abs(sin(.pi * tremor * s + walk * 0.2))
                            swell *= 1 - touch.tremble * (1 - shake)
                        }
                        let level1 = Float(gain * swell * (1 + shimmer))
                        let color = Float(min(1, touch.bright * (0.35 + 0.65 * swell) + (touch.short > 0 ? 0.25 : 0.18) * exp(-s / 0.05)))
                        let stop = min(end, i + block)
                        let slope = (level1 - level0) / Float(block)
                        var g = level0
                        var j = i
                        while j < stop {
                            phase = phase &+ increment
                            let k = Int(phase >> 21)
                            let f = Float(phase & 0x1FFFFF) * (1 / 2097152)
                            let low = d[k] + f * (d[k + 1] - d[k])
                            let high = h[k] + f * (h[k + 1] - h[k])
                            noiseState ^= noiseState << 13
                            noiseState ^= noiseState >> 17
                            noiseState ^= noiseState << 5
                            hiss += 0.5 * (Float(Int32(bitPattern: noiseState)) * (1 / 2147483648) - hiss)
                            floor += 0.13 * (hiss - floor)
                            let slip = Float(phase) * (1 / 4294967296)
                            let sound = g * (low + color * (high - low) + grit * (hiss - floor) * (0.5 + 1.3 * slip * slip))
                            g += slope
                            if j >= 0 {
                                a[j] += left * sound
                                if !choir { b[j] += right * sound }
                            }
                            j += 1
                        }
                        level0 = level1
                        i = stop
                    }
                }
            }
        }
    }

    func blow(_ line: [MusicNote], _ level: Double, pan: Double) {
        var breaths = [[MusicNote]]()
        for note in line {
            if let last = breaths.last?.last, abs(last.beat + last.beats - note.beat) < 0.01 { breaths[breaths.count - 1].append(note) } else { breaths.append([note]) }
        }
        let angle = (pan + 1) * .pi / 4
        let left = Float(cos(angle)), right = Float(sin(angle))
        for breath in breaths {
            let onsets = breath.map { human($0.beat, 0.025) }
            let finish = time(breath.last!.beat + breath.last!.beats)
            let start = Int(onsets[0] * rate)
            let end = min(count, Int((finish + 0.4) * rate))
            guard end > start else { continue }
            var phase = 0.0
            var pulse = 0.0
            var walk = 0.0
            var note = 0
            var pitch = breath[0].pitch
            var y1: Float = 0, y2: Float = 0, air: Float = 0, rumble: Float = 0, before: Float = 0, earlier: Float = 0
            var noise = UInt32(truncatingIfNeeded: dice.next()) | 1
            let pace = dice.range(4.3, 5.1)
            var level0 = 0.0
            var i = start
            while i < end {
                let t = Double(i) / rate
                while note + 1 < breath.count && t >= onsets[note + 1] { note += 1 }
                let s = t - onsets[note]
                let whole = t - onsets[0]
                pitch += (breath[note].pitch - pitch) * (1 - exp(-32 / rate / 0.022))
                walk = 0.985 * walk + 0.5 * dice.bell()
                pulse += 2 * .pi * pace * 32 / rate * (1 + walk * 0.015)
                let warm = curve((s - 0.5) / 1.1)
                let cents = walk - 46 * exp(-whole / 0.07) - 14 * exp(-s / 0.05) + 6 * warm * sin(pulse) - 25 * curve((t - finish) / 0.4)
                let hz = 440 * pow(2, (pitch - 69 + cents / 100) / 12)
                let push = curve(whole / 0.13) * curve(1 - (t - finish) / 0.38) * (0.82 + 0.18 * sin(.pi * min(1, whole / max(0.1, finish - onsets[0])))) * (1 - 0.28 * exp(-pow((s - 0.015) / 0.03, 2)) * (note > 0 ? 1 : 0))
                let level1 = level * push * (1 + 0.13 * warm * sin(pulse + 0.6) + walk * 0.008)
                let second = 0.10 + 0.16 * push * push
                let third = 0.035 + 0.05 * push
                let r = Float(exp(-.pi * 85 / rate))
                let c = Float(2 * cos(2 * .pi * hz / rate)) * r
                let chiff = Float(0.5 + 2.6 * exp(-s / 0.035) * (note == 0 ? 1 : 0.4))
                let turn = 2 * .pi * hz / rate
                let stop = min(end, i + 32)
                for j in i..<stop {
                    noise ^= noise << 13
                    noise ^= noise >> 17
                    noise ^= noise << 5
                    let white = Float(Int32(bitPattern: noise)) * (1 / 2147483648)
                    let y = (1 - r) * (white - before) + c * y1 - r * r * y2
                    before = earlier
                    earlier = white
                    y2 = y1
                    y1 = y
                    air += 0.32 * (white - air)
                    rumble += 0.19 * (air - rumble)
                    phase += turn
                    let g = Float(level0 + (level1 - level0) * Double(j - i) / 32)
                    let tone = Float(sin(phase) + second * sin(2 * phase + 0.4) + third * sin(3 * phase + 1.1))
                    let sound = g * (tone + (y * 0.62 + (air - rumble) * 0.055) * chiff)
                    dry[0].data[j] += left * sound * 0.75
                    dry[1].data[j] += right * sound * 0.75
                    send[0].data[j] += (0.4 * left + 0.12 * right) * sound
                    send[1].data[j] += (0.12 * left + 0.4 * right) * sound
                }
                level0 = level1
                i = stop
            }
        }
    }

    func pluck(_ note: MusicNote, _ level: Double, pan: Double, ring: Double = 1) {
        let hz = 440 * pow(2, (note.pitch - 69 + 0.035 * dice.bell()) / 12)
        let start = Int(human(note.beat, 0.012) * rate)
        let period = rate / hz
        let loss = 0.36 + 0.12 * dice.unit()
        let exact = period - loss
        let whole = Int(exact - 0.3)
        let part = exact - Double(whole)
        let tune = Float((1 - part) / (1 + part))
        let decay = ring * min(3.6, 2.4 * pow(147 / hz, 0.35))
        let gain = Float(pow(10, -3 * period / rate / decay))
        var line = [Float](repeating: 0, count: whole)
        var smooth: Float = 0
        let soft = Float(0.16 + 0.2 * level.squareRoot())
        for i in 0..<whole {
            smooth += soft * (Float(dice.unit() * 2 - 1) - smooth)
            line[i] = smooth
        }
        let point = max(1, Int(Double(whole) * dice.range(0.15, 0.24)))
        let source = line
        var mean: Float = 0
        for i in 0..<whole { line[i] = source[i] - 0.85 * source[(i + whole - point) % whole]; mean += line[i] }
        mean /= Float(whole)
        var power: Float = 0
        for i in 0..<whole { line[i] -= mean; power += line[i] * line[i] }
        let scale = Float(level) * 0.55 / max(0.001, (power / Float(whole)).squareRoot())
        let angle = (pan + 1) * .pi / 4
        let left = Float(cos(angle)), right = Float(sin(angle))
        let length = min(count - start, Int(rate * decay * 1.3))
        guard length > 0 else { return }
        let held = Int((time(note.beat + note.beats * 1.6) - time(note.beat)) * rate)
        strings[0].used = true
        strings[1].used = true
        var x1: Float = 0, a1: Float = 0, k = 0
        var mute: Float = 1
        let q = Float(loss)
        let ramp = Float(1 / (0.004 * rate))
        let thump = 2 * .pi * 118 / rate
        for i in 0..<length {
            let x = line[k]
            let lowpassed = (1 - q) * x + q * x1
            x1 = x
            let y = tune * lowpassed + a1
            a1 = lowpassed - tune * y
            line[k] = y * gain
            k += 1
            if k == whole { k = 0 }
            if i > held { mute *= 0.99985 }
            let near = i < 1200 ? Float(level * 0.22 * exp(-Double(i) / 260) * sin(thump * Double(i))) : 0
            let sound = (x * scale * mute + near) * min(1, Float(i) * ramp)
            let j = start + i
            strings[0].data[j] += left * sound * 0.42
            strings[1].data[j] += right * sound * 0.42
            dry[0].data[j] += left * sound * 0.42
            dry[1].data[j] += right * sound * 0.42
        }
    }

    func modes(at start: Int, _ hz: [Double], _ decay: [Double], _ level: [Double], pan: Double, bend: Double, wet: Double) {
        let angle = (pan + 1) * .pi / 4
        let left = Float(cos(angle)), right = Float(sin(angle))
        for base in stride(from: 0, to: hz.count, by: 8) {
            var re = SIMD8<Float>(repeating: 0), im = re, gain = re, fall = re
            var pitch = SIMD8<Double>(repeating: 0)
            var longest = 0.0
            for m in base..<min(hz.count, base + 8) {
                let phase = 2 * .pi * dice.unit() * 0.08
                re[m - base] = Float(cos(phase))
                im[m - base] = Float(sin(phase))
                gain[m - base] = Float(level[m])
                fall[m - base] = Float(exp(-6.91 / (decay[m] * rate)))
                pitch[m - base] = 2 * .pi * hz[m] / rate
                longest = max(longest, decay[m])
            }
            var i = start
            let end = min(count, start + Int(longest * rate))
            while i < end {
                let s = Double(i - start) / rate
                let glide = 1 + bend * exp(-s / 0.045)
                var c = SIMD8<Float>(), n = SIMD8<Float>()
                for m in 0..<8 {
                    c[m] = Float(cos(pitch[m] * glide))
                    n[m] = Float(sin(pitch[m] * glide))
                }
                c *= fall
                n *= fall
                let stop = min(end, i + (s < 0.2 ? 32 : 4096))
                for j in i..<stop {
                    let next = re * c - im * n
                    im = re * n + im * c
                    re = next
                    let sound = total(im * gain)
                    dry[0].data[j] += left * sound
                    dry[1].data[j] += right * sound
                    send[0].data[j] += left * sound * Float(wet)
                    send[1].data[j] += right * sound * Float(wet)
                }
                i = stop
            }
        }
    }

    func burst(at start: Int, _ level: Double, seconds: Double, tone: Double, pan: Double, wet: Double) {
        var low: Float = 0, lower: Float = 0
        let a = Float(1 - exp(-2 * .pi * tone / rate))
        let angle = (pan + 1) * .pi / 4
        let left = Float(cos(angle) * level), right = Float(sin(angle) * level)
        for i in 0..<min(count - start, Int(seconds * 7 * rate)) {
            let s = Double(i) / rate
            low += a * (Float(dice.unit() * 2 - 1) - low)
            lower += a * (low - lower)
            let sound = lower * Float((1 - exp(-s / 0.0018)) * exp(-s / seconds))
            dry[0].data[start + i] += left * sound
            dry[1].data[start + i] += right * sound
            send[0].data[start + i] += left * sound * Float(wet)
            send[1].data[start + i] += right * sound * Float(wet)
        }
    }

    func drum(_ beat: Double, _ level: Double, size: Double, pan: Double, wet: Double = 0.5) {
        let start = Int(human(beat, 0.008) * rate)
        guard start < count else { return }
        let force = min(1, level)
        let ratios = [1, 1.012, 1.59, 1.61, 2.14, 2.30, 2.65, 2.92, 3.16, 3.50, 3.60, 4.06, 4.23, 4.60, 5.13, 5.41]
        let strike = dice.range(0.8, 1.2)
        let tuning = size * (1 + 0.008 * dice.bell())
        let hz = ratios.map { tuning * $0 }
        let decay = ratios.map { max(0.07, (1.5 + 32 / size) * pow($0, -1.35) * dice.range(0.85, 1.15)) }
        let gains = ratios.enumerated().map { m, r in
            level * (m < 2 ? 0.5 : 0.62 * strike) * pow(r, -(1.8 - 1.1 * force)) * dice.range(0.55, 1.2)
        }
        modes(at: start, hz, decay, gains, pan: pan, bend: 0.03 + 0.07 * force, wet: wet)
        burst(at: start, level * (0.5 + 0.9 * force), seconds: 0.013, tone: 260 + 900 * force, pan: pan, wet: wet)
        burst(at: start, level * 0.24 * force, seconds: 0.045, tone: 1500, pan: pan * 0.7, wet: wet)
    }

    func bell(_ beat: Double, _ level: Double, pitch: Double, pan: Double) {
        let start = Int(human(beat, 0.01) * rate)
        guard start < count else { return }
        let prime = 440 * pow(2, (pitch - 69) / 12)
        let ratios = [0.501, 1, 1.193, 1.506, 2, 2.514, 2.662, 3.011, 4.166, 5.433]
        let tails = [13.0, 8.5, 6.2, 3.6, 4.4, 1.9, 1.5, 1.2, 0.65, 0.35]
        let strength = [0.5, 0.62, 0.3, 0.14, 0.42, 0.12, 0.1, 0.1, 0.06, 0.035]
        var hz = [Double](), decay = [Double](), gains = [Double]()
        for i in ratios.indices {
            let split = 0.0007 + 0.0011 * dice.unit()
            for sign in [-1.0, 1] {
                hz.append(prime * ratios[i] * (1 + sign * split))
                decay.append(tails[i] * dice.range(0.92, 1.08))
                gains.append(level * strength[i] * (sign > 0 ? 0.62 : 0.38))
            }
        }
        modes(at: start, hz, decay, gains, pan: pan, bend: 0, wet: 0.8)
        burst(at: start, level * 0.25, seconds: 0.006, tone: 1900, pan: pan, wet: 0.8)
    }

    func resonate(_ bus: Bus, _ hz: [Double], _ q: [Double], _ gain: [Double], direct: Float, into: [(Bus, Float)]) {
        guard bus.used else { return }
        for base in stride(from: 0, to: hz.count, by: 8) {
            var b0 = SIMD8<Float>(repeating: 0), a1 = b0, a2 = b0, g = b0
            for i in base..<min(hz.count, base + 8) {
                let w = 2 * .pi * hz[i] / rate
                let alpha = sin(w) / (2 * q[i])
                b0[i - base] = Float(alpha / (1 + alpha))
                a1[i - base] = Float(-2 * cos(w) / (1 + alpha))
                a2[i - base] = Float((1 - alpha) / (1 + alpha))
                g[i - base] = Float(gain[i])
            }
            let straight = base == 0 ? direct : 0
            let outs = into.map(\.0.data) + Array(repeating: into[0].0.data, count: 4 - into.count)
            let gains = into.map(\.1) + Array(repeating: 0, count: 4 - into.count)
            let (o0, o1, o2, o3) = (outs[0], outs[1], outs[2], outs[3])
            let (g0, g1, g2, g3) = (gains[0], gains[1], gains[2], gains[3])
            let input = bus.data
            var y1 = SIMD8<Float>(repeating: 0), y2 = y1
            var x1: Float = 0, x2: Float = 0
            let trace = SIMD8<Float>(repeating: 1e-16)
            for j in 0..<count {
                let x = input[j]
                let y = b0 * (x - x2) - a1 * y1 - a2 * y2 + trace
                x2 = x1
                x1 = x
                y2 = y1
                y1 = y
                let sound = straight * x + total(y * g)
                o0[j] += sound * g0
                o1[j] += sound * g1
                o2[j] += sound * g2
                o3[j] += sound * g3
            }
        }
    }

    func mix(_ level: Double) -> [[Float]] {
        let body = [66, 97, 128, 164, 205, 262, 318, 397, 476, 588, 702, 860, 1080, 1460, 2150, 3050.0]
        let sharp = [5, 7, 9, 10, 11, 12, 12, 13, 13, 12, 12, 10, 8, 6, 5, 4.0]
        let lift = [0.3, 0.42, 0.34, 0.46, 0.4, 0.36, 0.5, 0.4, 0.52, 0.42, 0.52, 0.42, 0.36, 0.28, 0.22, 0.13]
        for side in 0..<2 {
            let shift = side == 0 ? 0.985 : 1.017
            resonate(strings[side], body.enumerated().map { $1 * shift * ($0 % 2 == side ? 1.012 : 0.991) }, sharp, lift, direct: 0.62,
                     into: [(dry[side], 0.62), (send[side], 0.4), (send[1 - side], 0.12)])
        }
        let v = vowel
        for (n, bus) in voices.enumerated() {
            let size = [0.95, 1.0, 1.06][n]
            let formants = [330 + 290 * v, 640 + 420 * v, 2350 + 80 * v, 3150].map { $0 * size }
            let pans: [(Float, Float)] = [(0.92, 0.25), (0.62, 0.66), (0.25, 0.92)]
            resonate(bus, formants + [150 * size], [5.5, 7, 12, 12, 1.1], [1.25, 0.62 + 0.2 * v, 0.1 + 0.08 * v, 0.05, 0.62], direct: 0.03,
                     into: [(dry[0], pans[n].0 * 0.55), (dry[1], pans[n].1 * 0.55), (send[0], pans[n].0 * 0.6), (send[1], pans[n].1 * 0.6)])
        }
        hall()
        return (0..<2).map { master(dry[$0], Float(level)) }
    }

    func hall() {
        var a = Diffuser(rate, [0.0131, 0.0077, 0.0049])
        var b = Diffuser(rate, [0.0142, 0.0083, 0.0043])
        let seconds = [0.0317, 0.0371, 0.0419, 0.0473, 0.0539, 0.0611, 0.0713, 0.0839]
        let sizes = seconds.map { Int($0 * rate) }
        let mask = 4095
        precondition(sizes.max()! < mask)
        let memory = UnsafeMutablePointer<SIMD8<Float>>.allocate(capacity: mask + 1)
        memory.initialize(repeating: .init(repeating: 0), count: mask + 1)
        defer { memory.deallocate(); a.memory.deallocate(); b.memory.deallocate() }
        var keep = SIMD8<Float>()
        for i in 0..<8 { keep[i] = Float(pow(10, -3 * seconds[i] / 3.8)) }
        let damp = Float(1 - exp(-2 * .pi * 3400 / rate))
        let deep = Float(1 - exp(-2 * .pi * 95 / rate))
        var soft = SIMD8<Float>(repeating: 0), low = soft
        let lines = UnsafeMutableRawPointer(memory).assumingMemoryBound(to: Float.self)
        let offsets = SIMD8<Int>(sizes)
        var tick: Float = 1e-12
        let inL = SIMD8<Float>(1, 0, 1, 0, -1, 0, 1, 0), inR = SIMD8<Float>(0, 1, 0, -1, 0, 1, 0, 1)
        let outL = SIMD8<Float>(1, 0.3, -1, 0.2, 1, -0.3, 1, 0.2), outR = SIMD8<Float>(0.2, 1, 0.3, 1, -0.2, -1, 0.3, 1)
        let taps = [0.0113, 0.0197, 0.0291, 0.0437, 0.0603].map { Int($0 * rate) }
        let echo: [Float] = [0.3, 0.24, 0.2, 0.15, 0.11]
        let pre = Int(0.021 * rate)
        let l = send[0].data, r = send[1].data
        let outA = dry[0].data, outB = dry[1].data
        for i in 0..<count {
            var read = SIMD8<Float>()
            for n in 0..<8 { read[n] = lines[(((i &- offsets[n]) & mask) << 3) + n] }
            soft += damp * (read - soft)
            low += deep * (soft - low)
            let settled = (soft - 0.35 * low) * keep
            let sum = total(settled) * 0.25
            tick = -tick
            let x = (i >= pre ? l[i - pre] : 0) + tick
            let y = i >= pre ? r[i - pre] : 0
            let u = a.step(x), w = b.step(y)
            memory[i & mask] = settled - sum + inL * u + inR * w
            let wetL = total(settled * outL) * 0.4
            let wetR = total(settled * outR) * 0.4
            outA[i] += wetL
            outB[i] += wetR
        }
        for t in taps.indices {
            let level = echo[t]
            let (p, q) = t % 2 == 0 ? (r, l) : (l, r)
            for i in taps[t]..<count {
                outA[i] += level * p[i - taps[t]]
                outB[i] += level * q[i - taps[t]]
            }
        }
    }

    func master(_ bus: Bus, _ level: Float) -> [Float] {
        let w = 2 * .pi * 2100 / rate
        let alpha = sin(w) / (2 * 0.6)
        let dip = pow(10, -3.5 / 40)
        let a0 = 1 + alpha / dip
        let b0 = Float((1 + alpha * dip) / a0), b1 = Float(-2 * cos(w) / a0), b2 = Float((1 - alpha * dip) / a0), a2 = Float((1 - alpha / dip) / a0)
        let floor = Float(1 - exp(-2 * .pi * 27 / rate))
        let shelf = Float(1 - exp(-2 * .pi * 120 / rate))
        var deep: Float = 0
        var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0, low: Float = 0, lower: Float = 0
        var out = [Float](repeating: 0, count: count)
        let fade = Int(rate * 1.6)
        for i in 0..<count {
            var x = bus.data[i]
            low += floor * (x - low)
            x -= low
            lower += floor * (x - lower)
            x -= lower
            deep += shelf * (x - deep)
            x -= 0.42 * deep
            let y = b0 * x + b1 * x1 + b2 * x2 - b1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            out[i] = y * level * (i > count - fade ? Float(count - 1 - i) / Float(fade) : 1)
        }
        return out
    }
}

private struct Diffuser {
    let memory: UnsafeMutablePointer<Float>
    let a: Int
    let b: Int
    let c: Int
    var i = 0

    init(_ rate: Double, _ seconds: [Double]) {
        a = Int(seconds[0] * rate)
        b = Int(seconds[1] * rate)
        c = Int(seconds[2] * rate)
        memory = .allocate(capacity: 3072)
        memory.initialize(repeating: 0, count: 3072)
    }

    @inline(__always) mutating func step(_ x: Float) -> Float {
        let u = pass(x, 0, a)
        let v = pass(u, 1024, b)
        let w = pass(v, 2048, c)
        i = (i + 1) & 1023
        return w
    }

    @inline(__always) func pass(_ x: Float, _ base: Int, _ delay: Int) -> Float {
        let y = memory[base + ((i - delay) & 1023)] - 0.6 * x
        memory[base + i] = x + 0.6 * y
        return y
    }
}

private struct Arranger {
    let stage: MusicHall
    let piece: MusicPiece
    let moment: MusicMoment
    let arc: Int
    let seed: UInt64
    let cell: MusicCell
    let index: Int
    let dawn: Bool
    let chords: [MusicChord]
    let pulse: Int

    init(_ stage: MusicHall, _ piece: MusicPiece, _ moment: MusicMoment, arc: Int, seed: UInt64, cell forced: Int?) {
        self.stage = stage
        self.piece = piece
        self.moment = moment
        self.arc = arc
        self.seed = seed
        dawn = piece == .dawn || piece == .victory || MusicPlan.brightens(moment)
        index = forced ?? (piece == .dawn ? MusicPlan.dawnParagraph[arc % 8] : MusicPlan.cell(moment.phrase, watch: moment.watch, seed: seed))
        cell = MusicPlan.cells[index]
        chords = MusicPlan.chords(cell.harmony, dawn: dawn)
        var beat = Dice(seed, 900, moment.phrase)
        pulse = forced == nil ? beat.index(3) : 0
    }

    func part(_ voice: Int, _ chords: [MusicChord], shift: Double = 0) -> [MusicNote] {
        var out = [MusicNote]()
        for chord in chords {
            let pitch = chord.tones[voice] + shift
            if let last = out.last, last.pitch == pitch { out[out.count - 1].beats += chord.beats } else { out.append(MusicNote(beat: chord.beat, beats: chord.beats, pitch: pitch)) }
        }
        return out
    }

    func bowed(_ line: [MusicNote], _ level: Double, _ touch: Touch) {
        var touch = touch
        var last: MusicNote?
        for note in line {
            touch.from = nil
            if let last, abs(last.beat + last.beats - note.beat) < 0.01, abs(last.pitch - note.pitch) < 5, touch.players < 10, touch.short == 0 { touch.from = last.pitch }
            stage.sing(note, level * (1 + 0.1 * (note.beat == 0 ? 1 : 0)), touch, choir: false)
            last = note
        }
    }

    func pad(_ level: Double, voices: [Int], players: Int, bright: Double, attack: Double = 0.9, tremble: Double = 0, shift: Double = 0) {
        for (n, voice) in voices.enumerated() {
            let touch = Touch(players: players, attack: attack, release: 0.7, vibrato: voice == 0 ? 5 : 9, noise: 0.075, bright: bright, tremble: tremble, pan: [0.3, -0.35, 0.05, -0.1][voice], width: 0.5)
            bowed(part(voice, chords, shift: shift), level * (n == 0 ? 1 : 0.8), touch)
        }
    }

    func choir(_ level: Double, voices: [Int], singers: Int, vowel: Double, shift: Double = 0, chords given: [MusicChord]? = nil) {
        stage.vowel = vowel
        for voice in voices {
            for note in part(voice, given ?? chords, shift: shift) {
                stage.sing(note, level, Touch(players: singers, attack: 0.55, release: 0.6, spread: 6, lag: 0.12, vibrato: 17, vibratoAfter: 0.8, rate: 5, noise: 0.09, bright: 0.25 + 0.55 * vowel, scoop: 35), choir: true)
            }
        }
    }

    func chant(_ line: [MusicNote], _ level: Double, singers: Int, vowel: Double) {
        stage.vowel = vowel
        var last: MusicNote?
        for note in line {
            var touch = Touch(players: singers, attack: 0.3, release: 0.4, spread: 6, lag: 0.09, vibrato: 19, vibratoAfter: 0.6, rate: 5.1, noise: 0.08, bright: 0.3 + 0.5 * vowel, scoop: 30)
            if let last, abs(last.beat + last.beats - note.beat) < 0.01 { touch.from = last.pitch; touch.scoop = 0 }
            stage.sing(note, level, touch, choir: true)
            last = note
        }
    }

    func gut(_ line: [MusicNote], _ level: Double, pan: Double = -0.3) {
        for note in line { stage.pluck(note, level * (0.85 + 0.3 * stageRandom()), pan: pan, ring: min(1.4, 0.6 + note.beats * 0.25)) }
    }

    func stageRandom() -> Double { stage.dice.unit() }

    func shifted(_ line: [MusicNote], _ semitones: Double) -> [MusicNote] {
        line.map { MusicNote(beat: $0.beat, beats: $0.beats, pitch: $0.pitch + semitones) }
    }

    func lead() -> [MusicNote] {
        let hinted = moment.watch == 1 && (piece == .dread || piece == .march)
        return MusicPlan.notes(hinted ? cell.fragment : cell.lead, dawn: dawn)
    }
    func fragment() -> [MusicNote] { MusicPlan.notes(cell.fragment, dawn: dawn) }
    func reply() -> [MusicNote] { MusicPlan.notes(cell.reply, dawn: dawn) }
    func gutLine() -> [MusicNote] { MusicPlan.notes(cell.gut, dawn: dawn) }

    func chord(at beat: Double) -> MusicChord { chords.last { $0.beat <= beat + 0.001 }! }

    let solo = Touch(players: 1, attack: 0.22, release: 0.4, spread: 2, vibrato: 15, vibratoAfter: 0.5, noise: 0.085, bright: 0.5, pan: 0.22)
    let desk = Touch(players: 9, attack: 0.16, release: 0.3, vibrato: 14, noise: 0.05, bright: 0.85, pan: 0.15, width: 0.55)

    mutating func pick(_ patterns: [[Int]]) -> Int {
        let section = piece == .dawn ? arc / 8 : moment.phrase / 8
        var choice = Dice(seed, 40 + MusicPiece.allCases.firstIndex(of: piece)!, section)
        let pattern = patterns[choice.index(patterns.count)]
        return pattern[(piece == .dawn ? arc : moment.phrase) % 8]
    }

    mutating func play(variant forced: Int? = nil) {
        switch piece {
        case .council: council(forced ?? pick([[1, 2, 0, 3, 4, 0, 5, 6], [6, 1, 0, 4, 3, 0, 2, 1], [2, 6, 3, 0, 1, 5, 0, 4]]))
        case .lull: lull(forced ?? pick([[1, 0, 2, 0, 0, 3, 0, 4], [0, 3, 0, 1, 0, 4, 0, 2], [5, 0, 0, 2, 1, 0, 0, 3]]))
        case .dread: dread(forced ?? pick(moment.watch < 3 ? [[1, 2, 0, 1, 3, 1, 0, 4], [1, 0, 2, 1, 0, 3, 2, 0], [2, 1, 0, 4, 1, 0, 3, 1]] : [[2, 1, 4, 0, 3, 2, 1, 5], [1, 5, 2, 0, 4, 3, 1, 2], [4, 1, 0, 2, 5, 1, 3, 0]]))
        case .march: march(forced ?? pick([[1, 2, 1, 3, 2, 0, 1, 4], [0, 1, 2, 4, 1, 3, 2, 1], [1, 3, 2, 0, 4, 1, 2, 3]]))
        case .battle: battle(forced ?? pick([[1, 2, 3, 0, 2, 4, 1, 3], [2, 1, 0, 3, 4, 2, 3, 1], [0, 2, 3, 1, 4, 3, 0, 2]]))
        case .desperation: desperation(forced ?? pick([[1, 2, 3, 0, 1, 3, 2, 4], [2, 1, 4, 3, 0, 2, 1, 3], [3, 0, 2, 1, 4, 1, 3, 2]]))
        case .dawn: morning(forced ?? min(arc, 8 + arc % 4))
        case .victory: triumph()
        case .defeat: ruin()
        }
    }

    func council(_ kind: Int) {
        let quiet = Touch(players: 3, attack: 1.4, release: 1.2, vibrato: 4, noise: 0.1, bright: 0.22, pan: 0.1, width: 0.6)
        if kind != 0 && kind != 3 { bowed(part(0, chords), 0.1, quiet) }
        switch kind {
        case 1: gut(gutLine(), 0.3)
        case 2: gut(gutLine(), 0.24); bowed(shifted(fragment(), -12), 0.13, solo)
        case 3: stage.blow(reply(), 0.085, pan: 0.35); gut(gutLine().filter { $0.beat < 5 }, 0.22)
        case 4: bowed(index == 0 ? MusicPlan.notes(moment.army == .attackers ? MusicPlan.attackersMotif : MusicPlan.defendersMotif) : lead(), 0.17, solo)
        case 5: choir(0.1, voices: [1, 2], singers: 7, vowel: 0.08); gut(gutLine().filter { $0.beat >= 7 }, 0.22)
        case 6: gut(gutLine().filter { $0.beats >= 2 }, 0.26); stage.drum(0, 0.13, size: 46.2, pan: -0.1, wet: 0.9)
        default: break
        }
    }

    func lull(_ kind: Int) {
        let breath = Touch(players: 2, attack: 2.2, release: 1.8, vibrato: 3, noise: 0.12, bright: 0.12, pan: 0, width: 0.6)
        switch kind {
        case 1: stage.blow(reply(), 0.07, pan: 0.3); bowed([MusicNote(beat: 1, beats: 11, pitch: 38)], 0.045, breath)
        case 2: gut(gutLine().filter { $0.beat < 8 || $0.beats > 2 }, 0.19)
        case 3: bowed(fragment(), 0.1, solo)
        case 4: choir(0.075, voices: [1, 2], singers: 7, vowel: 0.03)
        case 5: gut(gutLine().filter { $0.beat < 4 }, 0.16); bowed(part(0, chords), 0.05, breath)
        default: break
        }
    }

    func dread(_ kind: Int) {
        guard kind > 0 else { return }
        let low = Touch(players: 4, attack: 1.6, release: 1.3, spread: 6, vibrato: 4, noise: 0.11, bright: 0.25, pan: 0.05, width: 0.75)
        bowed(part(0, chords), 0.17, low)
        bowed(part(1, chords), 0.085, low)
        stage.drum(0, 0.3, size: 46.2, pan: -0.15, wet: 0.95)
        if moment.watch > 1 { stage.drum(7 + (index % 2 == 0 ? 0 : 3), 0.2, size: 46.2, pan: 0.2, wet: 0.95) }
        switch kind {
        case 2: bowed(fragment(), 0.15, solo)
        case 3: stage.blow(reply(), 0.085, pan: 0.4)
        case 4: choir(0.12, voices: [1, 2], singers: 8, vowel: 0.06)
        case 5: bowed(shifted(lead(), -12), 0.2, Touch(players: 3, attack: 0.5, release: 0.6, noise: 0.09, bright: 0.4, pan: 0.2, width: 0.4)); choir(0.09, voices: [2], singers: 7, vowel: 0.1)
        default: break
        }
    }

    func tramp(_ level: Double, fill: Bool) {
        let steps: [[(Double, Double)]] = [[(2, 0.3), (3, 0.2), (3.5, 0.24), (6, 0.32)], [(1.5, 0.2), (2, 0.3), (5, 0.24), (6, 0.32)], [(2, 0.32), (6, 0.3)]]
        for bar in [0.0, 7] {
            stage.drum(bar, 0.62 * level, size: 46.2, pan: -0.12)
            stage.drum(bar + 4, 0.52 * level, size: 46.2, pan: -0.12)
            for (beat, force) in steps[pulse] { stage.drum(bar + beat, force * level, size: 69.2, pan: 0.32) }
            if fill && bar > 0 { for (beat, force) in [(5.0, 0.16), (5.5, 0.2), (6.5, 0.26)] { stage.drum(bar + beat, force * level, size: 92.3, pan: -0.42) } }
        }
    }

    func ostinato(_ level: Double, shape: [Int], every: Double, pluck: Bool) {
        var beat = 0.0
        var n = 0
        while beat < MusicPlan.phraseBeats - 0.01 {
            let tone = shape[n % shape.count]
            if tone >= 0 {
                let tones = chord(at: beat).tones
                let inBar = beat.truncatingRemainder(dividingBy: 7)
                let accent = inBar == 0 ? 1.25 : inBar == 4 ? 1.12 : 0.82
                let note = MusicNote(beat: beat, beats: every * 0.8, pitch: tones[tone % 4] + (tone >= 4 ? 12 : 0))
                if pluck {
                    stage.pluck(note, level * accent, pan: n % 2 == 0 ? -0.4 : -0.25, ring: 0.6)
                } else {
                    stage.sing(note, level * accent, Touch(players: 5, attack: 0.022, release: 0.09, spread: 6, lag: 0.018, vibrato: 0, noise: 0.13, bright: 0.6, short: 0.24, pan: 0.2, width: 0.5), choir: false)
                }
            }
            beat += every
            n += 1
        }
    }

    func march(_ kind: Int) {
        let patterns = [[0, 1, 2, 1, 0, 2, 1], [0, -1, 1, 2, 0, 1, -1], [0, 2, 1, -1, 0, 1, 2]]
        tramp(kind == 0 ? 0.72 : 0.95, fill: kind >= 3)
        if kind != 3 { ostinato(0.27, shape: patterns[(moment.phrase / 2) % 3], every: 1, pluck: true) }
        bowed(part(0, chords), 0.15, Touch(players: 4, attack: 0.5, release: 0.5, vibrato: 5, noise: 0.08, bright: 0.4, pan: 0.25, width: 0.4))
        switch kind {
        case 1: bowed(shifted(lead(), index == 2 ? 0 : -12), 0.23, desk)
        case 2: pad(0.1, voices: [1, 2], players: 3, bright: 0.35)
        case 3: bowed(lead(), 0.2, desk); choir(0.11, voices: [1], singers: 8, vowel: 0.1)
        case 4: choir(0.14, voices: [1, 2], singers: 8, vowel: 0.2)
        default: break
        }
    }

    func assault(_ level: Double, dense: Bool) {
        let accents: [(Double, Double)] = [
            [(0, 0.78), (1.5, 0.34), (2, 0.42), (3, 0.4), (4, 0.68), (5, 0.36), (5.5, 0.42), (6, 0.46), (6.5, 0.36)],
            [(0, 0.78), (1, 0.32), (2.5, 0.42), (3.5, 0.3), (4, 0.7), (4.5, 0.32), (6, 0.46)],
            [(0, 0.8), (2, 0.44), (2.5, 0.3), (4, 0.66), (5.5, 0.44), (6.5, 0.4)]
        ][pulse]
        for bar in [0.0, 7] {
            for (beat, force) in accents {
                let great = beat == 0 || beat == 4
                stage.drum(bar + beat, force * level, size: great ? 46.2 : 69.2, pan: great ? -0.08 : 0.3)
            }
            guard dense else { continue }
            for step in 0..<14 where step % 2 == 1 || step == 6 || step == 12 {
                stage.drum(bar + Double(step) / 2, (0.15 + 0.012 * Double(step)) * level, size: 92.3, pan: -0.45, wet: 0.35)
            }
        }
    }

    func battle(_ kind: Int) {
        let shapes = [[0, 0, 1, 0, 2, 0, 1, 0, 0, 1, 0, 2, 1, 1], [0, 1, 0, 2, 0, 1, 2, 0, 0, 2, 1, 0, 1, 2]]
        assault(kind == 0 ? 0.8 : 0.95, dense: kind != 0 && kind != 3)
        ostinato(0.3, shape: shapes[(moment.phrase / 2) % 2], every: 0.5, pluck: false)
        bowed(part(0, chords), 0.18, Touch(players: 4, attack: 0.25, release: 0.4, vibrato: 6, noise: 0.07, bright: 0.55, pan: 0.3, width: 0.4))
        switch kind {
        case 1: bowed(lead(), 0.27, desk); bowed(shifted(lead(), 12), 0.12, desk)
        case 2: choir(0.18, voices: [1, 2, 3], singers: 7, vowel: 0.45)
        case 3: bowed(lead(), 0.25, desk); if moment.watch > 3 { bowed(shifted(lead(), 12), 0.11, desk) }; choir(0.13, voices: [1, 2], singers: 8, vowel: 0.25)
        case 4: chant(shifted(lead(), 0), 0.24, singers: 12, vowel: 0.5); pad(0.12, voices: [1, 2], players: 3, bright: 0.5)
        default: break
        }
    }

    func desperation(_ kind: Int) {
        let heart = kind == 0 ? [0.0, 7] : [[0.0, 3.5, 7, 10.5], [0.0, 4, 7, 11], [0.0, 3.5, 10.5]][pulse]
        for bar in heart {
            stage.drum(bar, 0.8, size: 46.2, pan: -0.05, wet: 0.6)
            stage.drum(bar + 0.5, 0.48, size: 46.2, pan: 0.05, wet: 0.6)
            if kind != 0 { stage.drum(bar + 2.5, 0.34, size: 69.2, pan: 0.36); stage.drum(bar + 3, 0.42, size: 69.2, pan: -0.36) }
        }
        pad(0.13, voices: [2, 3], players: 4, bright: 0.55, attack: 0.5, tremble: 0.62, shift: 12)
        bowed(part(0, chords), 0.22, Touch(players: 5, attack: 0.3, release: 0.5, vibrato: 7, noise: 0.08, bright: 0.6, pan: 0.25, width: 0.5))
        if kind == 1 || kind == 4 { stage.bell(0, 0.2, pitch: 62, pan: -0.35) }
        switch kind {
        case 1: bowed(lead(), 0.28, desk); choir(0.16, voices: [1, 2], singers: 8, vowel: 0.5)
        case 2: chant(lead(), 0.27, singers: 12, vowel: 0.7); bowed(shifted(lead(), -12), 0.22, desk)
        case 3: choir(0.19, voices: [1, 2, 3], singers: 8, vowel: 0.75); ostinato(0.24, shape: [0, 0, 1, 0, 0, 1, 2], every: 0.5, pluck: false)
        case 4: bowed(lead(), 0.25, desk); chant(lead(), 0.2, singers: 8, vowel: 0.55)
        default: choir(0.14, voices: [1, 2], singers: 7, vowel: 0.35)
        }
    }

    func morning(_ kind: Int) {
        let glow = Touch(players: 4, attack: 1.8, release: 1.5, vibrato: 7, noise: 0.08, bright: 0.3, pan: 0, width: 0.8)
        switch kind {
        case 0:
            stage.bell(0, 0.15, pitch: 62, pan: -0.25)
            bowed([MusicNote(beat: 3, beats: 11, pitch: 50), MusicNote(beat: 5, beats: 9, pitch: 57)], 0.085, glow)
        case 1:
            stage.blow(shifted(lead(), 12), 0.095, pan: 0.3)
            bowed(part(0, chords), 0.11, glow)
        case 2:
            gut(gutLine(), 0.25)
            pad(0.075, voices: [1, 2], players: 3, bright: 0.25, attack: 1.4)
        case 3:
            bowed(lead(), 0.19, solo)
            choir(0.12, voices: [1, 2], singers: 8, vowel: 0.12)
            bowed(part(0, chords), 0.13, glow)
        case 4:
            choir(0.15, voices: [1, 2, 3], singers: 8, vowel: 0.35)
            gut(gutLine(), 0.24)
            bowed(part(0, chords), 0.15, glow)
        case 5:
            bowed(lead(), 0.24, desk)
            pad(0.12, voices: [0, 1, 2], players: 4, bright: 0.45)
            stage.bell(0, 0.17, pitch: 62, pan: -0.25)
        case 6: stage.blow(reply(), 0.08, pan: 0.3)
        case 7:
            bowed(lead(), 0.25, desk)
            choir(0.18, voices: [1, 2, 3], singers: 8, vowel: 0.55)
            bowed(part(0, chords), 0.18, glow)
            stage.bell(0, 0.18, pitch: 62, pan: -0.25)
        case 8, 10: break
        case 9: stage.blow(reply(), 0.075, pan: 0.3); gut(gutLine().filter { $0.beat < 7 }, 0.2)
        default: pad(0.09, voices: [0, 1, 2], players: 3, bright: 0.25, attack: 1.6)
        }
    }

    func triumph() {
        let end = MusicPlan.chords("2 D2 A2 D3 A3 | 2 D2 G2 D3 B3 | 2 C2 G2 E3 G3 | 8 D2 A2 D3 F#3")
        for voice in 0..<4 {
            bowed(part(voice, end), voice == 0 ? 0.24 : 0.13, Touch(players: 4, attack: 0.4, release: 0.8, vibrato: 10, noise: 0.06, bright: 0.5, pan: [0.3, -0.4, 0.1, -0.1][voice], width: 0.5))
        }
        choir(0.17, voices: [1, 2, 3], singers: 8, vowel: 0.5, chords: end)
        bowed(MusicPlan.notes(MusicPlan.victoryLine), 0.27, desk)
        stage.bell(0, 0.16, pitch: 62, pan: -0.3)
        stage.bell(6, 0.24, pitch: 62, pan: -0.3)
        for (beat, force) in [(0.0, 0.5), (4, 0.4), (5, 0.34), (5.5, 0.42), (6, 0.8)] { stage.drum(beat, force, size: 46.2, pan: 0.05, wet: 0.7) }
        gut(MusicPlan.notes("r:6 D3:1 A3:1 D4:2"), 0.24)
    }

    func ruin() {
        let end = MusicPlan.chords("3 D2 A2 D3 F3 | 3 D2 G2 D3 B3 | 5 C2 G2 C3 G3")
        for (n, note) in MusicPlan.notes(MusicPlan.defeatLine).enumerated() {
            stage.sing(note, 0.27 - 0.035 * Double(n), Touch(players: max(1, 6 - n * 2), attack: 0.3, release: 0.9, vibrato: 13, noise: 0.09, bright: 0.5, pan: 0.15, width: 0.5), choir: false)
        }
        for voice in 0..<3 { bowed(part(voice, end), voice == 0 ? 0.2 : 0.09, Touch(players: 3, attack: 0.7, release: 1.2, vibrato: 5, noise: 0.1, bright: 0.3, pan: [0.25, -0.3, 0][voice], width: 0.5)) }
        choir(0.1, voices: [1, 2], singers: 7, vowel: 0.1, chords: end)
        for (beat, force) in [(0.0, 0.6), (0.5, 0.36), (4, 0.42), (4.5, 0.25), (9, 0.24)] { stage.drum(beat, force, size: 46.2, pan: -0.05, wet: 0.8) }
        stage.blow(MusicPlan.notes("r:9.5 Eb4:1 D4:2"), 0.09, pan: 0.3)
        stage.bell(0, 0.12, pitch: 50, pan: -0.3)
    }
}

private func doubled(_ input: [Float]) -> [Float] {
    let half = 16
    let taps = (0..<half).map { i -> Float in
        let x = Double(i) + 0.5
        let window = 0.42 + 0.5 * cos(.pi * x / Double(half)) + 0.08 * cos(2 * .pi * x / Double(half))
        return Float(sin(.pi * x) / (.pi * x) * window)
    }
    let count = input.count
    let padded = [Float](repeating: 0, count: half) + input + [Float](repeating: 0, count: half + 8)
    return [Float](unsafeUninitializedCapacity: count * 2 + 16) { out, made in
        padded.withUnsafeBufferPointer { buffer in
            let x = UnsafeRawPointer(buffer.baseAddress! + half)
            var i = 0
            while i < count {
                var sum = SIMD8<Float>(repeating: 0)
                for k in 0..<half {
                    sum += taps[k] * (x.loadUnaligned(fromByteOffset: (i - k) * 4, as: SIMD8<Float>.self) + x.loadUnaligned(fromByteOffset: (i + 1 + k) * 4, as: SIMD8<Float>.self))
                }
                for n in 0..<8 {
                    out[2 * (i + n)] = buffer[half + i + n]
                    out[2 * (i + n) + 1] = sum[n]
                }
                i += 8
            }
        }
        made = count * 2
    }
}

private func rounded(_ x: Float) -> Float {
    let size = abs(x)
    guard size > 0.38 else { return x }
    let over = (size - 0.38) / 0.18
    return (x < 0 ? -1 : 1) * (0.38 + 0.18 * over / (1 + over))
}

private let tailSeconds = 8.0

private func perform(_ piece: MusicPiece, _ moment: MusicMoment, arc: Int, seed: UInt64, sampleRate: Double, cell: Int? = nil, variant: Int? = nil) -> [[Float]] {
    let double = sampleRate >= 32000
    var shared = Dice(seed, 77, moment.phrase)
    let stage = MusicHall(rate: double ? sampleRate / 2 : sampleRate, seconds: MusicPlan.phraseSeconds + tailSeconds,
                      dice: Dice(seed, 100 + MusicPiece.allCases.firstIndex(of: piece)!, moment.phrase), sway: shared.range(-0.07, 0.11))
    var arranger = Arranger(stage, piece, moment, arc: arc, seed: seed, cell: cell)
    arranger.play(variant: variant)
    let mix = stage.mix(piece == .lull || piece == .council ? 1.35 : 0.8)
    return double ? mix.map(doubled) : mix
}

struct MusicStream {
    let piece: MusicPiece
    let seed: UInt64
    let sampleRate: Double
    private var tail: [[Float]] = []
    private let origin: Int?
    private var expected = -1
    private var first = -1

    init(_ piece: MusicPiece, seed: UInt64, sampleRate: Double, origin: Int? = nil) {
        self.origin = origin
        self.piece = piece
        self.seed = seed
        self.sampleRate = sampleRate
    }

    mutating func render(_ moment: MusicMoment) -> StereoClip {
        let frames = Int((sampleRate * MusicPlan.phraseSeconds).rounded())
        if expected != moment.phrase { tail = [] }
        if first < 0 || expected != moment.phrase { first = moment.phrase }
        var sides = perform(piece, moment, arc: max(0, moment.phrase - (origin ?? first)), seed: seed, sampleRate: sampleRate)
        if !tail.isEmpty {
            for side in 0..<2 { for i in tail[side].indices { sides[side][i] += tail[side][i] } }
        }
        tail = sides.map { Array($0[frames...]) }
        expected = moment.phrase + 1
        return StereoClip(left: sides[0][..<frames].map(rounded), right: sides[1][..<frames].map(rounded), sampleRate: sampleRate)
    }

    mutating func release() -> StereoClip {
        defer { tail = []; expected = -1; first = -1 }
        return StereoClip(left: (tail.first ?? []).map(rounded), right: (tail.last ?? []).map(rounded), sampleRate: sampleRate)
    }
}

func synthesizeMusic(_ layer: ScoreLayer, sampleRate: Double) -> StereoClip {
    let choices: [ScoreLayer: Int] = [.dread: 2, .march: 1, .battle: 3, .desperation: 1]
    let ending = layer == .victory || layer == .defeat
    var sides = perform(MusicPiece(layer), MusicMoment(phrase: 1, watch: 3, army: .defenders), arc: 0, seed: 1207, sampleRate: sampleRate, cell: 1, variant: choices[layer])
    let frames = Int((sampleRate * MusicPlan.phraseSeconds).rounded())
    for side in 0..<2 {
        if !ending { for i in frames..<sides[side].count { sides[side][i - frames] += sides[side][i] } }
        sides[side].removeLast(sides[side].count - frames)
        var sum = 0.0, weight = 0.0
        func window(_ i: Int) -> Double { ending ? curve(min(Double(i) / sampleRate * 60, Double(frames - 1 - i) / sampleRate / 3.5)) : 1 }
        for i in 0..<frames {
            sides[side][i] = rounded(sides[side][i])
            let w = window(i)
            sum += Double(sides[side][i]) * w
            weight += w
        }
        for i in 0..<frames { sides[side][i] = (sides[side][i] - Float(sum / weight)) * Float(window(i)) }
    }
    return StereoClip(left: sides[0], right: sides[1], sampleRate: sampleRate)
}

enum MusicInstrument: String, CaseIterable {
    case strings, viol, choir, flute, gut, drum, bell
}

func auditionMusic(_ instrument: MusicInstrument, line: String, sampleRate: Double) -> StereoClip {
    let stage = MusicHall(rate: sampleRate >= 32000 ? sampleRate / 2 : sampleRate, seconds: MusicPlan.phraseSeconds + tailSeconds, dice: Dice(5, 5, 5), sway: 0)
    let arranger = Arranger(stage, .council, MusicMoment(phrase: 0, watch: 1, army: .defenders), arc: 0, seed: 5, cell: 0)
    let notes = MusicPlan.notes(line)
    switch instrument {
    case .strings: arranger.bowed(notes, 0.27, arranger.desk)
    case .viol: arranger.bowed(notes, 0.2, arranger.solo)
    case .choir: arranger.chant(notes, 0.24, singers: 12, vowel: 0.5)
    case .flute: stage.blow(notes, 0.09, pan: 0.3)
    case .gut: arranger.gut(notes, 0.3)
    case .drum: for note in notes { stage.drum(note.beat, 0.7, size: 46.2, pan: 0) }
    case .bell: for note in notes { stage.bell(note.beat, 0.2, pitch: note.pitch, pan: 0) }
    }
    let mix = stage.mix(1)
    let sides = sampleRate >= 32000 ? mix.map(doubled) : mix
    return StereoClip(left: sides[0].map(rounded), right: sides[1].map(rounded), sampleRate: sampleRate)
}
