import AVFoundation

@main
struct ScorePlayerTest {
    static let rate = 48000.0

    final class Rig {
        let engine = AVAudioEngine()
        let bus = AVAudioMixerNode()
        let score = ScorePlayer(seed: 1207)
        let block: AVAudioPCMBuffer
        var time = 0.0

        init() throws {
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            engine.attach(bus)
            engine.connect(bus, to: engine.mainMixerNode, format: format)
            try score.attach(engine: engine, bus: bus, rate: rate)
            block = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
            try engine.start()
        }

        func step(_ tension: Double, active: Float = 1, duck: Float = 1) throws {
            score.mix(tension: Float(tension), duck: duck, active: active)
            let status = try engine.renderOffline(2400, to: block)
            precondition(status == .success && block.frameLength == 2400)
            time += 0.05
        }
    }

    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let code = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return code == KERN_SUCCESS ? Double(info.phys_footprint) / 1e6 : -1
    }

    static func exact() throws {
        let rig = try Rig()
        rig.score.set(phase: .night, watch: 3, army: .attackers)
        var march = MusicStream(.march, seed: 1207, sampleRate: rate), battle = MusicStream(.battle, seed: 1207, sampleRate: rate)
        var heard = [Float](), wanted = [Float]()
        for k in 0..<4 {
            let moment = MusicMoment(phrase: k, watch: k < 2 ? 3 : 4, army: .attackers)
            let a = march.render(moment).left, b = battle.render(moment).left
            for i in a.indices { wanted.append((a[i] + b[i]) * Float(0.5).squareRoot() * ScorePlayer.gain) }
        }
        while rig.time < 63.9 {
            if rig.time > 20 { rig.score.set(phase: .night, watch: 4, army: .attackers) }
            try rig.step(0.5)
            heard += UnsafeBufferPointer(start: rig.block.floatChannelData![0], count: 2400)
        }
        var best = (shift: 0, error: Float.infinity)
        for shift in -4800...4800 where shift % 1 == 0 {
            var error: Float = 0
            for i in stride(from: 600000, to: 612000, by: 41) { error = max(error, abs(heard[i + shift] - wanted[i])) }
            if error < best.error { best = (shift, error) }
        }
        var error: Float = 0
        for i in 480000..<3050000 { error = max(error, abs(heard[i + best.shift] - wanted[i])) }
        let places = rig.score.positions()
        print("exact playback offset", best.shift, "samples, worst error", error, "node spread", places.max()! - places.min()!, rig.score.statistics())
        precondition(error < 0.0002 && places.count == 9 && places.max() == places.min())
    }

    static func hour() throws {
        let rig = try Rig()
        let begin = clock()
        var peak: Float = 0, worst = 0.0, memory = 0.0, quiet = 0, energy = 0.0
        var previous: [Float] = [0, 0], held = 0, joins = 0, mostStreams = 0
        var cpuRender = 0.0
        let baseline = footprint()
        var loud = [MusicPiece: Int]()
        var recent = [0.0, 0.0]
        for tick in 0..<72000 {
            let t = Double(tick) * 0.05
            let battle = t - 120
            let watch = min(5, max(1, Int(battle / 690) + 1))
            let inside = battle.truncatingRemainder(dividingBy: 690)
            let phase: ScorePhase = t >= 3580 ? .victory : t >= 3450 ? .dawn : battle < 0 ? .council : inside > 560 ? .lull : .night
            rig.score.set(phase: phase, watch: watch, army: .defenders)
            let wave = 0.5 - 0.5 * cos(inside / 560 * 2 * .pi)
            let tension = min(1, 0.05 + 0.08 * Double(watch) + wave * 0.6)
            let paused = (1500..<1503).contains(t) || (2000..<2060).contains(t)
            try rig.step(tension, active: paused ? 0 : 1, duck: Int(t) % 97 == 5 ? 0.34 : 1)
            var sum = 0.0
            for side in 0..<2 {
                let x = rig.block.floatChannelData![side]
                var jump: Float = 0, diff = 0.0
                let first = abs(x[0] - previous[side])
                for i in 0..<2400 {
                    let d = x[i] - previous[side]
                    previous[side] = x[i]
                    jump = max(jump, abs(d))
                    diff += Double(d * d)
                    peak = max(peak, abs(x[i]))
                    sum += Double(x[i] * x[i])
                }
                precondition(jump.isFinite)
                if tick > 0 && tick % 320 == 0 {
                    joins += 1
                    let near = sqrt((diff + recent[side]) / 4800)
                    if near > 1e-6 { worst = max(worst, Double(first) / near) }
                }
                recent[side] = diff
            }
            energy += sum
            if sum / 4800 < 1e-9 { quiet += 1 }
            let stats = rig.score.statistics()
            held = max(held, stats.heldBytes)
            precondition(stats.deepestQueue <= 2)
            let levels = rig.score.levels().filter { $0.value > 0.002 }
            mostStreams = max(mostStreams, levels.count)
            for piece in levels.keys { loud[piece, default: 0] += 1 }
            if tick % 40 == 0 { memory = max(memory, footprint()) }
            if (2030..<2059).contains(t) { precondition(sum == 0 || sum < 1e-9, "pause \(t) \(sum)") }
        }
        cpuRender = Double(clock() - begin) / Double(CLOCKS_PER_SEC)
        let stats = rig.score.statistics()
        print("hour", stats)
        print("peak", peak, "RMS dBFS", 10 * log10(energy / (72000 * 4800)), "joins", joins / 2, "largest boundary step over local RMS step", worst)
        precondition(worst < 6)
        print("held MB", Double(held) / 1e6, "footprint MB baseline", baseline, "max", memory, "most audible stems", mostStreams, "silent", Double(quiet) / 72000)
        print("CPU seconds total", cpuRender, "synthesis", stats.renderCPU, "share of one core", stats.renderCPU / 3600)
        print("seconds audible", loud.map { "\($0.key.rawValue) \($0.value / 20)" }.sorted())
        precondition(peak < 0.8 && stats.late == 0 && stats.restarts == 0 && held < 90_000_000 && memory - baseline < 120)
        precondition(Set(loud.keys).isSuperset(of: [.council, .dread, .march, .battle, .lull, .dawn, .victory]))
    }

    static func endings() throws {
        for (at, phase) in [(37.3, ScorePhase.defeat), (46.9, .victory), (12.0, .victory)] {
            let rig = try Rig()
            rig.score.set(phase: .night, watch: 1, army: .defenders)
            var first: Double?, end = 0.0, tail = 0.0
            while rig.time < at + 60 {
                if rig.time >= at && rig.time < at + 24 { rig.score.set(phase: phase, watch: 1, army: .defenders) }
                if rig.time >= at + 24 { rig.score.set(phase: .council, watch: 1, army: .defenders) }
                try rig.step(0.6, active: rig.time >= at && rig.time < at + 24 ? 0 : 1)
                let x = rig.block.floatChannelData![0]
                let power = (0..<2400).reduce(0.0) { $0 + Double(x[$1] * x[$1]) } / 2400
                let level = rig.score.levels()
                if rig.time > at + 1.8 && rig.time < at + 24 { precondition(level[.battle]! == 0 && level[.march]! == 0) }
                if rig.time > at, first == nil, rig.time > at + 1.8, power > 1e-6 { first = rig.time - at }
                if rig.time > at && rig.time < at + 23 && power > 1e-8 { end = rig.time - at }
                if rig.time > at + 26 { tail = max(tail, power) }
            }
            print("early", phase.rawValue, "at", at, "heard by", first ?? -1, "ends after", end, "council follows", tail > 1e-7, rig.score.statistics())
            precondition(first != nil && (15...18.5).contains(end) && tail > 1e-7)
        }
    }

    static func dawn() throws {
        let rig = try Rig()
        rig.score.set(phase: .night, watch: 5, army: .defenders)
        var overlap: Float = 0, started: Double?
        while rig.time < 100 {
            if rig.time >= 27 { rig.score.set(phase: .dawn, watch: 5, army: .defenders) }
            try rig.step(0.8)
            let level = rig.score.levels()
            let night = max(level[.battle]!, level[.desperation]!)
            if rig.time > 48.1 { overlap = max(overlap, night) }
            if rig.time > 27, night == 0, started == nil { started = rig.time }
        }
        print("dawn requested 27 s, night silent at", started ?? -1, "overlap after boundary 48 s", overlap, rig.score.statistics())
        precondition(started.map { (39.5...48.1).contains($0) } == true && overlap == 0)
    }

    static func live() throws {
        let engine = AVAudioEngine(), bus = AVAudioMixerNode(), score = ScorePlayer(seed: 1207)
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        engine.attach(bus)
        engine.connect(bus, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        try score.attach(engine: engine, bus: bus, rate: rate)
        let ear = NSLock()
        var power: Float = 0
        bus.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in
            let x = buffer.floatChannelData![0]
            let sum = (0..<Int(buffer.frameLength)).reduce(Float(0)) { max($0, abs(x[$1])) }
            ear.lock(); power = max(power, sum); ear.unlock()
        }
        try engine.start()
        score.set(phase: .night, watch: 2, army: .attackers)
        var cost = [Double](), spread = 0.0, resumed: Float = 0
        for tick in 0..<1500 {
            if tick == 1200 { engine.stop(); try engine.start() }
            let begin = DispatchTime.now().uptimeNanoseconds
            score.mix(tension: 0.5, duck: 1, active: 1)
            cost.append(Double(DispatchTime.now().uptimeNanoseconds - begin) / 1000)
            if tick % 60 == 59 {
                ear.lock(); print("second", tick / 60, "place", (score.positions().first ?? -1) / rate, "peak", power, "playing", score.isPlaying, "march gain", score.levels()[.march]!); if tick > 1320 { resumed = max(resumed, power) }; power = 0; ear.unlock()
                let places = score.positions()
                if places.count == 9 { spread = max(spread, places.max()! - places.min()!) }
            }
            usleep(16600)
        }
        let stats = score.statistics()
        print("live", stats, "mix us median/p99/max", cost.sorted()[750], cost.sorted()[1485], cost.max()!, "spread", spread)
        precondition(resumed > 0.01 && stats.late == 0 && stats.renders >= 6 && stats.restarts == 1 && spread < 1025 && cost.sorted()[1485] < 3000)
        engine.stop()
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        switch CommandLine.arguments.last! {
        case "exact": try exact()
        case "hour": try hour()
        case "endings": try endings()
        case "dawn": try dawn()
        case "live": try live()
        default: try exact(); try endings(); try dawn(); try hour(); try live()
        }
        print("passed", CommandLine.arguments.last!)
    }
}
