import AVFoundation
import simd

private struct Fighter: SoundCrowdSoldier, SoundCrowdEvent {
    var x: Float
    var y: Float = 0
    var z: Float = 18
    var company: UInt8
    var flags: UInt16 = 2
    var id: UInt32 { UInt32(company) + 1 }
    var action: UInt8 = 5
    var speed: Float = 2.1
    var stride: Float = 0
    var what: UInt8 = 0
    var force: Float = 1
}

@main
enum SoundscapeTest {
    static func main() throws {
        setbuf(stdout, nil)
        for voices in [24, 48] { try run(voices) }
        #if !LEGACY_AUDIO
        let passes = try (0...3).map { try zoom($0) }
        var rows = ["second,distance_m,mix_dbfs,rain_dbfs,crowd_dbfs,near_dbfs"]
        for second in 0..<16 {
            let line = [Double(second), distance(Double(second) + 0.5)] + passes.map { $0[second] }
            rows.append(line.map { String(format: "%.2f", $0) }.joined(separator: ","))
        }
        let csv = rows.joined(separator: "\n")
        try csv.write(toFile: "Build/Evidence/zoom.csv", atomically: true, encoding: .utf8)
        print(csv)
        precondition(passes[1][1] > passes[1][8] && passes[2][1] > passes[2][8])
        precondition(passes[3][8] > passes[3][1] + 12 && passes[3][8] > passes[3][15] + 12)
        #endif
    }

    #if !LEGACY_AUDIO
    static func distance(_ t: Double) -> Double {
        let u = min(1, max(0, (abs(t - 8) - 1.5) / 5))
        return 4 + 96 * u * u * (3 - 2 * u)
    }

    static func zoom(_ solo: Int) throws -> [Double] {
        let audio = Soundscape()
        try audio.offlineStart(solo: solo)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let url = URL(fileURLWithPath: "Build/Evidence/zoom.wav")
        let file = solo == 0 ? try AVAudioFile(forWriting: url, settings: settings) : nil
        var stage = Stage()
        stage.figures = (0...1).map { id in
            var f = Stage.Figure()
            f.id = id
            f.fighting = true
            f.target = 1 - id
            f.x = Double(id) * 1.6 - 0.8
            f.z = 18
            f.attacker = id == 0
            return f
        }
        var energy = [Double](repeating: 0, count: 16)
        var peak: Float = 0
        var prior = [Float](repeating: 0, count: 2)
        var edge: Float = 0
        var maxStep: Float = 0
        var caller = [Double]()
        for frame in 0..<960 {
            let t = Double(frame) / 60
            stage.time = t
            let d = distance(t)
            let focus = SIMD3<Float>(0, 1.5, 18)
            let offset = simd_normalize(SIMD3<Float>(0, Float(0.1 + 0.006 * d), 1)) * Float(d)
            let id = frame / 30 % 2
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let fighters = [Fighter(x: -0.8, company: 0, stride: Float(frame % 60) / 60),
                            Fighter(x: 0.8, company: 1, stride: Float((frame + 14) % 60) / 60)]
            var events = [Fighter(x: 0, company: 0, flags: 0, what: 2)]
            if frame % 30 == 0 || frame % 30 == 5 {
                var hit = fighters[frame % 30 == 0 ? id : 1 - id]
                hit.what = frame % 30 == 0 ? 0 : 1
                hit.y = 1.25
                events.append(hit)
            }
            events.withUnsafeBufferPointer { e in
                fighters.withUnsafeBufferPointer { s in audio.crowd(events: e, soldiers: s, eye: focus + offset) }
            }
            audio.update(stage: stage, eye: focus + offset, forward: -simd_normalize(offset),
                         lookDistance: d, rain: 0.95, wind: [6, 2], paused: false, room: false)
            caller.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1000)
            try audio.render(block)
            try file?.write(from: block)
            for channel in 0..<2 {
                let ptr = block.floatChannelData![channel]
                edge = max(edge, abs(ptr[0] - prior[channel]))
                for i in 0..<800 {
                    let x = ptr[i]
                    precondition(x.isFinite)
                    peak = max(peak, abs(x))
                    maxStep = max(maxStep, abs(x - prior[channel]))
                    prior[channel] = x
                    energy[frame / 60] += Double(x * x)
                }
            }
        }
        precondition(audio.count(.bowVolley) == 0 && audio.count(.footstepStone) > 0)
        let cpu = audio.updateCPU().sorted()
        print("zoom stem", solo, "peak", peak, "max step/block edge", maxStep, edge,
              "caller/worker CPU p95 us", caller.sorted()[912], cpu[912])
        precondition(peak > 0 && peak < 1 && edge < 0.25)
        audio.stop()
        _ = audio.diagnostics()
        return energy.map { 10 * log10(max(1e-12, $0 / 96000)) }
    }

    #endif

    static func run(_ voices: Int) throws {
        print("pool", voices)
        let audio = Soundscape()
        audio.attachPlayback { _, bus, rate in
            precondition(rate == 48000 && bus.outputVolume == 1)
        }
        audio.onMix { tension, duck, active in
            precondition((0...1).contains(tension) && (0...1).contains(duck) && (0...1).contains(active))
        }
        try audio.offlineStart(voices: voices)
        let closed = [Double](repeating: 1, count: Site.gates.count)
        precondition(audio.blocked(from: [0, 3, 9], to: [0, 2, -9], gates: closed))
        precondition(!audio.blocked(from: [0, 3, 9], to: [0, 2, -9], gates: [1, 0, 1]))
        precondition(audio.blocked(from: [-65, 9, -30], to: [-36, 2, -30], gates: closed))
        precondition(audio.blocked(from: [0, 18, -121], to: [0, 14, -90], gates: closed))
        precondition(audio.blocked(from: [77, 4, -34], to: [34, 2, -34], gates: closed))
        precondition(audio.blocked(from: [-145, 32, -48], to: [-102, 22, -10], gates: closed))
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        let folder = URL(fileURLWithPath: "Build/Evidence", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let name = voices == 48 ? "soundscape.wav" : "soundscape-24.wav"
        let wav = try AVAudioFile(forWriting: folder.appendingPathComponent(name), settings: settings)
        var renderCPU = [Double]()
        var battle = Battle(attacker: true)
        audio.setPeople(Dictionary(uniqueKeysWithValues: SoundPeople.allCases.enumerated().map { ($0.offset, $0.element) }))
        var peak: Float = 0
        var energy = 0.0
        var elapsed = [Double]()
        var costs = [Double]()
        var callerCPU = [Double]()
        var previous = [Float](repeating: 0, count: 2)
        var maxJump: Float = 0
        var windows = [Double](repeating: 0, count: 18)
        for frame in 0..<1080 {
            let paused = (420..<510).contains(frame)
            if !paused { battle.step((100..<140).contains(frame) ? 2 / 60 : 1 / 60) }
            if (100..<140).contains(frame) {
                battle.units[5].x = 0
                battle.units[5].z = 5.5
                battle.units[5].target = nil
            }
            if frame < 240 {
                let z = 76 - Float(frame) * 0.5
                audio.creature(id: 42, kind: .dragon, at: [1, 13, z], velocity: [0, 0, -30],
                               beat: frame % 90 == 0, call: frame == 3, breath: frame == 140 ? 0.7 : 0)
            }
            switch frame {
            case 5: audio.setFire(id: 1, at: [4, 3, 21], heat: 0.8)
            case 160: audio.setFire(id: 1, at: [4, 3, 21], heat: 0)
            case 25: battle.rally(1)
            case 70: audio.play(.catapultRelease, at: [-10, 3, 12], gain: 1)
            case 92:
                battle.units[1].target = 9
                battle.units[1].lastShot = Double(frame) / 60
            case 100: precondition(audio.count(.ramImpact) == 0)
            case 116: precondition(audio.count(.ramImpact) == 0)
            case 124: precondition(audio.count(.ramImpact) == 1)
            case 140: battle.units[5].z = 44
            case 150: battle.gates[1] = 0.85
            case 220: precondition(audio.count(.ramImpact) == 1)
            case 200:
                battle.units[0].x = battle.units[9].x
                battle.units[0].z = battle.units[9].z + 5.3
                battle.units[0].target = 9
            case 260: battle.units[9].hp = 0
            case 285: battle.gates[1] = 0
            case 320: audio.play(.wallCollapse, at: [-15, 3, 0], gain: 1)
            case 365: audio.play(.thunderNear, at: [5, 24, 5], gain: 1)
            case 418:
                for _ in 0..<3 { audio.handle(.thunderFar, at: [0, 4, 84], energy: 1, id: 719) }
            case 510: precondition(audio.count(.thunderFar) == 0)
            case 525:
                print("thunder events after pause", audio.count(.thunderFar), audio.inventory())
                precondition(audio.count(.thunderFar) == 1)
            case 545: battle.units[9].wave += 1; battle.units[9].hp = 1
            case 655:
                for _ in 0..<60 { audio.play(.marchArmor, at: [0, 1, -9], gain: 0.55) }
            case 657:
                for _ in 0..<15 { audio.play(.stoneImpact, at: [0, 1, -9], gain: 1) }
            case 800: battle.winner = true
            case 920: audio.reset(); battle = Battle(attacker: false)
            case 960: battle.winner = true
            default: break
            }
            let eye = SIMD3<Float>(sin(Float(frame) / 80) * 9, 4, frame < 510 ? 16 : -10)
            let began = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let start = DispatchTime.now().uptimeNanoseconds
            audio.update(battle, time: Battle.duration - battle.remaining, eye: eye, forward: simd_normalize(-eye), paused: paused, inKeep: frame >= 510)
            let sent = DispatchTime.now().uptimeNanoseconds
            callerCPU.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - began) / 1000)
            _ = audio.diagnostics()
            let done = DispatchTime.now().uptimeNanoseconds
            elapsed.append(Double(sent - start) / 1000)
            costs.append(Double(done - start) / 1000)
            let renderStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            try audio.render(block)
            renderCPU.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - renderStart) / 1000)
            precondition(block.frameLength == 800)
            try wav.write(from: block)
            for channel in 0..<2 {
                let values = block.floatChannelData![channel]
                for i in 0..<800 {
                    let value = values[i]
                    precondition(value.isFinite)
                    peak = max(peak, abs(value))
                    maxJump = max(maxJump, abs(value - previous[channel]))
                    previous[channel] = value
                    energy += Double(value * value)
                    windows[frame / 60] += Double(value * value)
                }
            }
        }
        let (fieldCount, low, high) = audio.movingDiagnostics()
        print("field samples", fieldCount, "Doppler range", low, high)
        precondition(low < 0.97 && high > 1.03)
        let (seam, cues, steals, tracks, clips) = audio.diagnostics()
        print("peak", peak, "RMS dBFS", 10 * log10(energy / (18 * 96000)), "max sample step", maxJump, "max cached loop seam", seam)
        print("seconds RMS dBFS", windows.map { Int(10 * log10(max(1e-15, $0 / 96000))) })
        print("update us median/p95", elapsed.sorted()[540], elapsed.sorted()[1026], "including queue fence us", costs.sorted()[540], costs.sorted()[1026])
        let cpu = audio.updateCPU().sorted()
        print("update CPU us median/p95 caller", callerCPU.sorted()[540], callerCPU.sorted()[1026], "worker", cpu[540], cpu[1026])
        print("render CPU us/block median/p95", renderCPU.sorted()[540], renderCPU.sorted()[1026], "sum seconds", renderCPU.reduce(0, +) / 1e6)
        print("tracks", tracks, "clips", clips, "steals", steals, "cues", cues.map(\.rawValue).sorted())
        if voices == 48 {
            audio.reset()
            audio.setAudibleUnits([])
            let distant = Battle(attacker: true)
            let prior = audio.count(.shieldImpact) + audio.count(.swordClash)
            audio.update(distant, time: 0, eye: [0, 10, -45], forward: [0, 0, -1], paused: false, inKeep: false)
            for i in 0..<8 {
                let point = Site.zones[[6, 8, 10, 2][i % 4]].at
                distant.units[i].x = point.x
                distant.units[i].z = point.z
                distant.units[i].target = 12
            }
            audio.update(distant, time: 1, eye: [0, 10, -45], forward: [0, 0, -1], paused: false, inKeep: false)
            precondition(audio.inventory().pending == 4)
            audio.advanceClock(0.4)
            precondition(audio.count(.shieldImpact) + audio.count(.swordClash) == prior + 4)
            audio.reset()
            let field = Battle(attacker: true)
            audio.update(field, time: 0, eye: [0, 8, 16], forward: [0, 0, -1], paused: false, inKeep: false)
            let horns = audio.count(.warHorn)
            var backlog = 0
            for second in 0..<3600 {
                let watch = second / 720 + 1
                let lull = second % 720 >= 560
                let approach = second < 75 ? Double(second) / 75 : nil
                audio.setPhase(watch: watch, lull: lull, approach: approach)
                let cue: SoundCue = lull ? .footstepStone : .warHorn
                for _ in 0..<2 { audio.handle(cue, at: [0, 2, 30], energy: 0.15, id: second) }
                audio.advanceClock(1)
                let state = audio.inventory()
                backlog = max(backlog, state.pending)
                precondition(state.voices == voices && state.ranges == 1 && state.pending < 16)
                if second % 720 == 719 { precondition(state.bed > 0 && state.tension <= 0.251) }
            }
            print("3600 control ticks at 1 Hz, max pending", backlog, "horns", audio.count(.warHorn) - horns)
            precondition(audio.count(.warHorn) - horns < 165)
        }
        audio.stop()
        _ = audio.diagnostics()
        precondition(peak > 0.01 && peak < 1 && seam <= 0.0051 && steals > 0)
        precondition(tracks == 5 && clips == 96)
        precondition(cues.isSuperset(of: [.oilIgnite, .bowVolley, .arrowFlight, .arrowImpact, .marchArmor, .bodyFall, .warHorn, .gateBreak, .ramImpact, .wallCollapse, .thunderNear]))
        precondition(windows[7] < windows[6])
    }
}

#if SOUNDSCAPE_TEST && !SOUNDSCAPE_EXTERNAL_SCORE
func synthesizeMusic(_ layer: ScoreLayer, sampleRate: Double) -> StereoClip {
    let silence = [Float](repeating: 0, count: Int(sampleRate))
    return StereoClip(left: silence, right: silence, sampleRate: sampleRate)
}
#endif
