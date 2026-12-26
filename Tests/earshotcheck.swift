import AVFoundation
import simd

private struct Fighter: SoundCrowdSoldier, SoundCrowdEvent {
    var x: Float
    var y: Float = 0
    var z: Float
    var company: UInt8
    var flags: UInt16 = 2
    var id: UInt32 { UInt32(company) + 1 }
    var action: UInt8 = 5
    var speed: Float = 1.6
    var stride: Float = 0
    var what: UInt8 = 0
    var force: Float = 0.8
}

enum EarshotCheck {
    static func run() {
        setbuf(stdout, nil)
        do {
            if CommandLine.arguments.contains("--night") { night() }
            if CommandLine.arguments.contains("--delay") { try delay() }
            if CommandLine.arguments.contains("--near") { try near() }
            if CommandLine.arguments.contains("--close") { try close() }
            if CommandLine.arguments.contains("--minute") { try minute() }
        } catch { print("FAULT", error); exit(1) }
    }

    static func delay() throws {
        for (distance, rate) in [(50.0, 1.0), (150, 1), (300, 1), (150, 3)] {
            let audio = Soundscape()
            try audio.offlineStart()
            let block = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!, frameCapacity: 800)!
            var stage = Stage()
            stage.figures = []
            var samples = [Float]()
            for picture in 0..<200 {
                stage.time = Double(picture) / 60 * rate
                if picture == 60 { audio.events([SoundThing(cue: .stoneImpact, point: SIMD3(0, 60, 80 - Float(distance)), gain: 1, reach: 4)]) }
                audio.update(stage: stage, eye: [0, 60, 80], forward: [0, 0, -1], lookDistance: 100, rain: 0, wind: .zero, paused: false, room: false)
                try audio.render(block)
                samples += UnsafeBufferPointer(start: block.floatChannelData![0], count: 800)
            }
            let floor = samples[24000..<47000].reduce(Float.zero) { max($0, abs($1)) }
            let first = samples[48000...].firstIndex { abs($0) > max(floor * 2, 0.004) } ?? 0
            let heard = Double(first) / 48000 - 1, want = distance / 343
            print(String(format: "delay %.0f m at speed %.0f: heard %.0f ms, due %.0f ms, error %.0f ms", distance, rate, heard * 1000, want * 1000, (heard - want) * 1000), abs(heard - want) < 0.03 ? "OK" : "FAULT")
        }
    }

    static func close() throws {
        let began = clock_gettime_nsec_np(CLOCK_MONOTONIC)
        let audio = Soundscape()
        try audio.offlineStart()
        print(String(format: "sounds made in %.2f s", Double(clock_gettime_nsec_np(CLOCK_MONOTONIC) - began) / 1e9))
        let arguments = CommandLine.arguments, out = arguments[arguments.firstIndex(of: "--close")! + 1]
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        settings[AVLinearPCMBitDepthKey] = 24
        settings[AVLinearPCMIsFloatKey] = false
        let file = try AVAudioFile(forWriting: URL(fileURLWithPath: out), settings: settings)
        let eye = SIMD3<Float>(0, groundHeight(0, 40) + 1.7, 40), front = eye + SIMD3(0, 0, -3)
        var stage = Stage()
        var man = Stage.Figure()
        man.id = 0
        man.x = 0
        man.z = 36
        man.y = Double(eye.y) - 1.7
        stage.figures = [man]
        var plan = [(Double, Int, Float)]()
        for (i, one) in [(16, Float(0.21)), (17, 0.3), (18, 0.38), (19, 0.3), (20, 0.2), (21, 0.2), (22, 0.2), (23, 0.35), (9, 0.35), (10, 0.35), (11, 0.35), (12, 0.35), (13, 0.35), (14, 0.35)].enumerated() {
            plan.append((1 + Double(i) * 2, one.0, one.1))
        }
        var dice = Siege.Dice(seed: 5)
        for picture in 0..<2700 {
            let t = Double(picture) / 60
            stage.time = t
            for p in plan where p.0 > t - 1 / 60.0 && p.0 <= t { audio.sample(p.1, .armorHit, front, p.2) }
            if t > 30, dice.next() < 0.06 {
                let kinds: [SoundAction] = [.blow, .blow, .block, .step, .step, .shout, .breath, .fall]
                audio.individual(kinds[Int(dice.next() * 8)], company: 0, at: front + SIMD3(Float(dice.next() * 3 - 1.5), 0, Float(dice.next() * 2 - 1)))
            }
            audio.update(stage: stage, eye: eye, forward: [0, 0, -1], lookDistance: 4, rain: t > 38 ? 0.6 : 0, wind: .zero, paused: false, room: false)
            try audio.render(block)
            try file.write(from: block)
        }
    }

    static func near() throws {
        for others in [0, 8, 40, 108, 140] {
            let audio = Soundscape()
            try audio.offlineStart()
            let block = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!, frameCapacity: 800)!
            let eye = SIMD3<Float>(14, 60, 40)
            var stage = Stage()
            stage.figures = []
            var rows = [String]()
            for turn in 0..<8 {
                var most: Float = 0, levels = [Float]()
                for picture in 0..<260 {
                    stage.time = Double(turn * 260 + picture) / 60
                    if picture == 10, turn > 0 { audio.events((0..<others % 100).map { SoundThing(cue: .marchArmor, point: eye + SIMD3(Float($0 % 7) - 3, 0, others > 100 ? -70 : -8), gain: 0.01) }) }
                    if picture == 150 { audio.events([SoundThing(cue: .stoneImpact, point: eye + SIMD3(8, -4, -14), gain: 1, reach: 2.6)]) }
                    audio.update(stage: stage, eye: eye, forward: [0, 0, -1], lookDistance: 100, rain: 0, wind: .zero, paused: false, room: false)
                    try audio.render(block)
                    let l = block.floatChannelData![0], r = block.floatChannelData![1]
                    for part in 0..<4 {
                        let level = (part * 200..<part * 200 + 200).reduce(Float.zero) { $0 + l[$1] * l[$1] + r[$1] * r[$1] } / 400
                        levels.append(level)
                        if picture >= 150 { most = max(most, level) }
                    }
                }
                let first = levels.indices.first { $0 >= 600 && levels[$0] > most * 0.03 } ?? 0
                rows.append(String(format: "%.1f dB %+.0f ms", 10 * log10(most), Double(first) / 0.24 - 2500 - Double(simd_length(SIMD3<Float>(8, -4, -14))) / 0.343))
            }
            print("stone 17 m after", others % 100, others > 100 ? "far voices:" : "near voices:", rows.joined(separator: ", "))
        }
    }

    static func night() {
        var sky = Weather(seed: 5)
        for attacker in [true, false] {
            sky = Weather(seed: 5)
            let made = Muster(seed: 33, attacker: attacker, difficulty: 1, ground: { Double(groundHeight(Float($0), Float($1))) }, sky: { sky.state })
            let siege = made.siege
            siege.spectating = true
            let sound = Soundscape(), ear = Earshot()
            var tally = [String: Int](), cost = [Double](), news = [Siege.Event](), kinds = [String: Int](), thunder = 0
            let began = Date()
            while siege.winner == nil, siege.clock < 3000, Date().timeIntervalSince(began) < 28 {
                for _ in 0..<6 { siege.tick() }
                sky.step(0.1)
                news = siege.drain()
                for e in news { kinds["\(e.kind)", default: 0] += 1 }
                var m = Moment()
                m.stage = Stage(siege) { Double(groundHeight(Float($0), Float($1))) }
                m.masonry = made.masonry
                m.news = news
                m.time = siege.clock
                m.beasts = made.beasts.poses(at: m.time)
                m.jets = made.beasts.jets
                m.eye = [0, 40, 60]
                let bolt = sky.thunder(at: SIMD3(m.eye))
                if bolt != nil { thunder += 1 }
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                ear.hear(m, side: attacker, thunder: bolt, sound: sound)
                cost.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1000)
                for t in ear.things { tally[t.cue.rawValue, default: 0] += 1 }
            }
            cost.sort()
            print("night, player", attacker ? "attacks" : "defends", "to", Int(siege.clock), "s; thunder", thunder)
            print("  news", kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            print("  sounds", tally.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            print(String(format: "  main thread microseconds: middle %.1f, 99th of 100 %.1f, most %.1f", cost[cost.count / 2], cost[cost.count * 99 / 100], cost.last!))
        }
    }

    static func minute() throws {
        let audio = Soundscape(), ear = Earshot()
        audio.join(ground: groundHeight)
        try audio.offlineStart()
        print("slopes that answer", audio.echoes())
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        settings[AVLinearPCMBitDepthKey] = 24
        settings[AVLinearPCMIsFloatKey] = false
        let file = try AVAudioFile(forWriting: URL(fileURLWithPath: "Build/Sound/out/minute.wav"), settings: settings)
        let eye = SIMD3<Float>(14, groundHeight(14, 40) + 9, 40), forward = simd_normalize(SIMD3<Float>(-0.35, -0.12, -1))
        var stage = Stage()
        func company(_ id: Int, _ side: Bool, _ x: Double, _ z: Double, _ foe: Int?) -> Stage.Figure {
            var f = Stage.Figure()
            f.id = id
            f.attacker = side
            f.x = x
            f.z = z
            f.y = Double(groundHeight(Float(x), Float(z)))
            f.fighting = foe != nil
            f.target = foe
            return f
        }
        stage.figures = [company(0, true, 4, 24, 1), company(1, false, 4, 20, 0), company(2, true, -32, 12, 3), company(3, false, -32, 8, 2), company(4, true, 0, 9, nil), company(5, true, 40, 14, 6), company(6, false, 42, 10, 5), company(7, true, -20, 70, nil)]
        stage.figures[7].speed = 1.2
        let wall = Siege.sections[0].at, engine = Siege.Engine(id: 0, attacker: true, at: Site.Spot(-12, 82), zone: 0)
        stage.engines = [engine]
        func shell(_ t: Double, _ flight: Double, _ x: Double, _ z: Double, _ section: Int) -> [(Double, Siege.Event)] {
            var a = Siege.Event(kind: .volley, source: .shell, side: true, target: 0, x: x, y: 5, z: z, amount: flight), b = Siege.Event(kind: .impact, source: .shell, side: true, target: 0, x: x, y: 5, z: z)
            a.tick = Int(t * 60)
            b.tick = Int((t + flight) * 60)
            b.section = section
            return [(t, a), (t + flight, b)]
        }
        var plan = shell(5, 3, wall.x, wall.z, 0) + shell(21, 3.2, wall.x + 3, wall.z, 0) + shell(31, 3, 22, 26, -1)
        var down = Siege.Event(kind: .break, source: .shell, side: true, section: 0, x: wall.x, y: Double(groundHeight(Float(wall.x), Float(wall.z))), z: wall.z)
        down.tick = 38 * 60
        var burn = Siege.Event(kind: .fire, side: true, building: 0, x: Site.buildings[0].at.x, z: Site.buildings[0].at.z)
        burn.tick = 46 * 60
        plan += [(38, down), (46, burn)]
        let blows = [12.0, 14.5, 17, 19.5, 27, 29.5], gate = Site.gates[1].at
        var bolts = [(53.0, SIMD3<Double>(-380, 0, -420)), (54.2, SIMD3<Double>(700, 0, -1000))]
        var dice = Siege.Dice(seed: 9)
        var main = [Double]()
        for picture in 0..<3600 {
            let t = Double(picture) / 60
            var m = Moment()
            stage.time = t
            if t > 46 { stage.places[0].fire = min(1, (t - 46) / 4) }
            stage.shells = plan.filter { $0.1.kind == .volley && $0.0 <= t && t < $0.0 + $0.1.amount }.map { Siege.Shell(attacker: true, engine: 0, x: $0.1.x, y: $0.1.y, z: $0.1.z, lands: $0.0 + $0.1.amount) }
            m.stage = stage
            m.time = t
            m.eye = eye
            m.forward = forward
            m.news = plan.filter { $0.0 > t - 1 / 60.0 && $0.0 <= t }.map(\.1)
            MachinePart.strikes = blows.filter { $0 > t - 1 / 60.0 && $0 <= t }.map { Strike(machine: 1, kind: .coveredRam, x: gate.x, y: (Site.gateSills[1] ?? 0) + 1, z: gate.z + 0.6, energy: 30000, radius: 0.9, time: $0, gate: 1) }
            var thunder: Thunder?
            if let bolt = bolts.first {
                let d = simd_distance(bolt.1, SIMD3(eye))
                if t >= bolt.0 + d / 343 { thunder = Thunder(position: bolt.1, delay: d / 343, gain: min(1, 190 / max(190, d)), near: d < 340); bolts.removeFirst(); print(String(format: "flash %.1f, thunder %.2f s, %.0f m", bolt.0, t, d)) }
            }
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            ear.hear(m, side: true, thunder: thunder, sound: audio)
            main.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1000)
            for s in ear.things { print(String(format: "%6.2f", t), s.cue.rawValue, String(format: "%.0f m, heard %.2f", simd_distance(s.point, eye), t + s.after + (s.arrived ? 0 : Double(simd_distance(s.point, eye)) / 343))) }
            if dice.next() < 0.055 {
                let hit = Fighter(x: 4 + Float(dice.next() * 8 - 4), y: 1, z: 22 + Float(dice.next() * 3), company: 0, what: UInt8(dice.next() * 5))
                withUnsafePointer(to: hit) { p in audio.crowd(events: UnsafeBufferPointer(start: p, count: 1), soldiers: UnsafeBufferPointer(start: p, count: 1), eye: eye) }
            }
            let gust = 7 + 3.5 * max(0, sin(t / 15 * 2 * .pi))
            audio.update(stage: stage, eye: eye, forward: forward, lookDistance: 30, rain: 0.12, wind: SIMD2(gust, 0), paused: false, room: false)
            try audio.render(block)
            try file.write(from: block)
        }
        let cost = audio.updateCPU().sorted()
        main.sort()
        print(String(format: "main thread microseconds a picture: middle %.1f, 99th of 100 %.1f, most %.1f", main[main.count / 2], main[main.count * 99 / 100], main.last!))
        print(String(format: "sound thread microseconds a picture: middle %.0f, 99th of 100 %.0f", cost[cost.count / 2], cost[cost.count * 99 / 100]), "steals", audio.diagnostics().2)
    }
}
