import AVFoundation

enum ScorePhase: String, CaseIterable {
    case silent, council, night, lull, dawn, victory, defeat
}

struct ScoreStatistics {
    var phrase = 0
    var heldBytes = 0
    var peakBytes = 0
    var deepestQueue = 0
    var renders = 0
    var renderCPU = 0.0
    var slowestCPU = 0.0
    var late = 0
    var restarts = 0
}

final class ScorePlayer {
    private struct Slice {
        var slot: Int
        var start: Int
        var end: Int
        var phrase: Bool
    }

    private enum Work { case phrase, release, ending }

    private final class Stem {
        let piece: MusicPiece
        let node = AVAudioPlayerNode()
        var stream: MusicStream?
        var queued = [Slice]()
        var rendering = false
        var alive = false
        var tried = -1

        init(_ piece: MusicPiece) { self.piece = piece }
        var layer: Int? { [.dread, .march, .battle, .desperation].firstIndex(of: piece) }
        var ends: Bool { piece == .victory || piece == .defeat }
    }

    static let gain: Float = 0.55
    private static let early = 6.0
    private static let shortest = 3.0

    private let seed: UInt64
    private let lock = NSRecursiveLock()
    private let worker = DispatchQueue(label: "vesper.score", qos: .utility)
    private let stems = MusicPiece.allCases.map(Stem.init)
    private var engine: AVAudioEngine?
    private var format: AVAudioFormat?
    private var rate = 48000.0
    private var frames = 768000
    private var offline = false
    private var generation = 0
    private var base = 0
    private var furthest = 0
    private var last: Double?
    private var began: Double?
    private var lost = false
    private var phase = ScorePhase.silent
    private var watch = 1
    private var army = MusicArmy.defenders
    private var gate = 0
    private var gated = true
    private var origin = 0
    private var night = 0.0
    private var solo = [MusicPiece: Double]()
    private var awake = 0.0
    private var moments = [Int: MusicMoment]()
    private var tally = ScoreStatistics()

    init(seed: UInt64) { self.seed = seed }

    func attach(engine: AVAudioEngine, bus: AVAudioMixerNode, rate: Double) throws {
        lock.lock()
        defer { lock.unlock() }
        guard self.engine == nil, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        self.engine = engine
        self.format = format
        self.rate = rate
        frames = Int((rate * MusicPlan.phraseSeconds).rounded())
        for stem in stems {
            engine.attach(stem.node)
            if #available(macOS 27, *) {
                try engine.connectNode(stem.node, to: bus, format: format)
            } else {
                engine.connect(stem.node, to: bus, format: format)
            }
            stem.node.volume = 0
        }
    }

    func set(phase: ScorePhase, watch: Int, army: MusicArmy) {
        lock.lock()
        defer { lock.unlock() }
        self.watch = min(5, max(1, watch))
        self.army = army
        guard phase != self.phase else { return }
        self.phase = phase
        gated = false
        if phase == .victory || phase == .defeat { stems.first { $0.piece.rawValue == phase.rawValue }!.tried = -1 }
    }

    func statistics() -> ScoreStatistics {
        lock.lock()
        defer { lock.unlock() }
        var out = tally
        out.phrase = base + furthest
        return out
    }

    var isPlaying: Bool { stems.allSatisfy(\.node.isPlaying) }

    func positions() -> [Double] { stems.compactMap { position($0) } }

    func levels() -> [MusicPiece: Float] { Dictionary(uniqueKeysWithValues: stems.map { ($0.piece, $0.node.volume) }) }

    func mix(tension: Float, duck: Float, active: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard let engine, engine.isRunning else { return }
        let clock = ProcessInfo.processInfo.systemUptime
        offline = engine.isInManualRenderingMode
        guard let begun = began, !lost, isPlaying else { return begin(engine, clock) }
        guard let now = position(stems[0]), last.map({ now >= $0 - rate * 0.5 }) ?? true else {
            if !offline || last != nil, clock - begun > 1 || offline { begin(engine, clock) }
            return
        }
        let step = min(1, max(0, (now - (last ?? now)) / rate))
        last = now
        let slot = max(0, Int(floor(now / Double(frames))))
        furthest = max(furthest, slot)
        let left = (Double((slot + 1) * frames) - now) / rate
        moments = moments.filter { $0.key >= base + slot }
        choose(now, slot, left)
        fade(now, step, active)
        let place = Double(min(1, max(0, tension))) * 3
        for stem in stems {
            stem.queued.removeAll { Double($0.end) <= now }
            var level = solo[stem.piece] ?? 0
            var wanted = phase.rawValue == stem.piece.rawValue
            if let layer = stem.layer {
                let weight = max(0, 1 - abs(place - Double(layer)))
                level = sin(night * .pi / 2) * weight.squareRoot()
                wanted = (phase == .night || (phase == .dawn && slot < gate)) && weight > 0.01
            } else {
                level = sin(level * .pi / 2)
            }
            let hush = stem.ends ? 1 : Float(awake)
            stem.node.volume = Float(level) * Self.gain * duck * hush
            guard !stem.rendering else { continue }
            if stem.ends {
                if wanted && stem.tried < 0 { stem.tried = slot; begin(stem, slot, .ending) }
                continue
            }
            plan(stem, slot, left, wanted: wanted && active > 0, audible: stem.node.volume > 0.002, waiting: now < 0)
        }
        tally.heldBytes = stems.reduce(0) { $0 + $1.queued.reduce(0) { $0 + ($1.end - $1.start) * 8 } }
        tally.peakBytes = max(tally.peakBytes, tally.heldBytes)
    }

    private func choose(_ now: Double, _ slot: Int, _ left: Double) {
        guard !gated else { return }
        gated = true
        let quiet = phase != .dawn || night < 0.01
        gate = now < 0 ? 0 : slot + (left > (quiet ? 1.5 : 8.2) ? 1 : 2)
        if phase == .dawn { origin = base + gate }
    }

    private func fade(_ now: Double, _ step: Double, _ active: Float) {
        func approach(_ value: Double, _ target: Double, _ seconds: Double) -> Double {
            value < target ? min(target, value + step / seconds) : max(target, value - step / seconds)
        }
        let ended = phase == .victory || phase == .defeat
        switch phase {
        case .night: night = approach(night, 1, 6)
        case .dawn: if now >= Double(gate * frames) - rate * 8.05 { night = approach(night, 0, 8) }
        default: night = approach(night, 0, ended ? 1.5 : 5)
        }
        for stem in stems where stem.layer == nil {
            let on = stem.piece.rawValue == phase.rawValue
            solo[stem.piece] = stem.ends && on ? 1 : approach(solo[stem.piece] ?? 0, on ? 1 : 0, on ? 1.2 : ended || stem.ends ? 1.5 : 6)
        }
        awake += (Double(active) - awake) * (1 - exp(-step * 8))
        if active == 0 && awake < 0.001 { awake = 0 }
    }

    private func plan(_ stem: Stem, _ slot: Int, _ left: Double, wanted: Bool, audible: Bool, waiting: Bool) {
        func holds(_ slot: Int) -> Bool { stem.queued.contains { $0.slot == slot && $0.phrase } }
        let next = slot + 1
        if wanted {
            let joins = stem.layer != nil ? left > Self.shortest : waiting && gate == 0
            if !holds(slot) && joins && stem.tried != slot {
                stem.tried = slot
                begin(stem, slot, .phrase)
            } else if left <= Self.early && !holds(next) && stem.tried != next {
                let open = stem.layer != nil ? phase != .dawn || next < gate : next >= gate
                if open {
                    stem.tried = next
                    begin(stem, next, .phrase)
                }
            }
            if stem.layer == nil || phase != .dawn || next < gate { return }
        }
        guard stem.alive, left <= Self.early, !holds(next), !stem.rendering else { return }
        stem.alive = false
        if audible {
            begin(stem, next, .release)
        } else {
            clear(stem)
        }
    }

    private func clear(_ stem: Stem) {
        if offline { stem.stream = nil } else { worker.async { stem.stream = nil } }
    }

    private func begin(_ engine: AVAudioEngine, _ clock: Double) {
        if began != nil { tally.restarts += 1; base += furthest + 1 }
        began = clock
        lost = false
        generation += 1
        furthest = 0
        last = nil
        night = 0
        solo.removeAll()
        moments.removeAll()
        gated = false
        let start: AVAudioTime
        if offline {
            start = AVAudioTime(sampleTime: engine.manualRenderingSampleTime, atRate: rate)
        } else {
            start = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.25))
        }
        for stem in stems {
            stem.node.stop()
            stem.node.volume = 0
            stem.queued.removeAll()
            stem.rendering = false
            stem.alive = false
            stem.tried = -1
            clear(stem)
            if #available(macOS 27, *) {
                do { try stem.node.playAudio(at: start) } catch { NSLog("Vesper score failed %@", String(describing: error)) }
            } else {
                stem.node.play(at: start)
            }
        }
    }

    private func position(_ stem: Stem) -> Double? {
        guard let time = stem.node.lastRenderTime, time.isSampleTimeValid || time.isHostTimeValid,
              let mine = stem.node.playerTime(forNodeTime: time), mine.isSampleTimeValid else { return nil }
        return Double(mine.sampleTime) * rate / mine.sampleRate
    }

    private func begin(_ stem: Stem, _ slot: Int, _ work: Work) {
        stem.rendering = true
        if work == .phrase { stem.alive = true }
        let number = base + slot
        let moment = moments[number] ?? MusicMoment(phrase: number, watch: watch, army: army)
        moments[number] = moment
        let turn = generation
        let start = stem.piece == .dawn ? origin : nil
        if offline {
            render(stem, slot, work, moment, start, turn)
        } else {
            worker.async { [weak self] in self?.render(stem, slot, work, moment, start, turn) }
        }
    }

    private func render(_ stem: Stem, _ slot: Int, _ work: Work, _ moment: MusicMoment, _ origin: Int?, _ turn: Int) {
        let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let clip: StereoClip
        switch work {
        case .ending:
            clip = synthesizeMusic(stem.piece == .victory ? .victory : .defeat, sampleRate: rate)
        case .phrase:
            if stem.stream == nil { stem.stream = MusicStream(stem.piece, seed: seed, sampleRate: rate, origin: origin) }
            clip = stem.stream!.render(moment)
        case .release:
            clip = stem.stream?.release() ?? StereoClip(left: [], right: [], sampleRate: rate)
            stem.stream = nil
        }
        let cost = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1e9
        lock.lock()
        let busy = work == .ending ? 0 : stem.queued.map(\.end).max() ?? 0
        let now = position(stem)
        lock.unlock()
        let ready = max(0, Int(now ?? 0) + (now ?? 0 > 0 ? Int(rate * 0.06) : 0))
        var start = max(slot * frames, busy)
        if work == .ending {
            let beat = rate * 60 / MusicPlan.tempo
            start = Int((ceil(Double(ready) / beat) * beat).rounded())
        } else {
            start = max(start, ready > slot * frames ? ready : 0)
        }
        let skip = work == .ending ? 0 : start - slot * frames
        let pcm = clip.left.count - skip > Int(rate / 2) ? buffer(clip, from: skip) : nil
        lock.lock()
        defer { lock.unlock() }
        guard turn == generation else { return }
        stem.rendering = false
        tally.renders += 1
        tally.renderCPU += cost
        tally.slowestCPU = max(tally.slowestCPU, cost)
        guard let pcm else { return }
        if let after = position(stem), Int(after) > start { tally.late += 1 }
        let end = start + Int(pcm.frameLength)
        stem.node.scheduleBuffer(pcm, at: AVAudioTime(sampleTime: AVAudioFramePosition(start), atRate: rate), options: work == .ending ? .interrupts : [],
                                 completionCallbackType: .dataConsumed) { [weak self, weak stem] _ in
            self?.worker.async {
                guard let self, let stem else { return }
                self.lock.lock()
                defer { self.lock.unlock() }
                guard turn == self.generation, stem.queued.contains(where: { $0.end == end }) else { return }
                if let now = self.position(stem), now > Double(end) - self.rate { return }
                self.lost = true
            }
        }
        if work == .ending { stem.queued.removeAll() }
        stem.queued.append(Slice(slot: slot, start: start, end: end, phrase: work == .phrase))
        tally.deepestQueue = max(tally.deepestQueue, stem.queued.count)
    }

    private func buffer(_ clip: StereoClip, from skip: Int) -> AVAudioPCMBuffer? {
        let count = clip.left.count - skip
        guard let format, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let data = pcm.floatChannelData else { return nil }
        pcm.frameLength = AVAudioFrameCount(count)
        for (side, samples) in [clip.left, clip.right].enumerated() {
            samples.withUnsafeBufferPointer { data[side].update(from: $0.baseAddress! + skip, count: count) }
            guard skip > 0 else { continue }
            let ramp = min(count, Int(rate * 0.03))
            for i in 0..<ramp { data[side][i] *= Float(i) / Float(ramp) }
        }
        return pcm
    }
}
