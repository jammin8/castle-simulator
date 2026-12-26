import AVFoundation
import simd

private extension AVAudioEngine {
    func route(_ source: AVAudioNode, to destination: AVAudioNode, format: AVAudioFormat) throws {
        if #available(macOS 27, *) {
            try connectNode(source, to: destination, format: format)
        } else {
            connect(source, to: destination, format: format)
        }
    }
}

private extension AVAudioPlayerNode {
    func resumePlayback() {
        if #available(macOS 27, *) {
            do { try playAudio() } catch { NSLog("Vesper playback failed %@", String(describing: error)) }
        } else {
            play()
        }
    }
}

enum SoundPeople: Int, CaseIterable {
    case orc, goblin, hillClan, men, elf, dwarf

    var gait: (rate: Float, mass: Float, period: Double, gear: SoundCue) {
        switch self {
        case .orc: return (0.81, 1.22, 1.13, .shieldImpact)
        case .goblin: return (1.36, 0.54, 0.72, .armorHit)
        case .hillClan: return (1.07, 0.85, 0.93, .footstepStone)
        case .men: return (1, 1, 1, .marchArmor)
        case .elf: return (1.22, 0.38, 0.89, .bowVolley)
        case .dwarf: return (0.91, 1.25, 0.84, .armorHit)
        }
    }
}

enum SoundCreature: CaseIterable {
    case dragon, herald, wingedBeast, eagle, troll, warden

    fileprivate var sample: Int {
        switch self {
        case .dragon: return 0
        case .herald: return 3
        case .wingedBeast: return 4
        case .eagle: return 5
        case .troll: return 7
        case .warden: return 8
        }
    }
}

private typealias Point = SIMD3<Float>

private extension SIMD3 where Scalar == Float {
    var audioPoint: AVAudio3DPoint { AVAudio3DPoint(x: x, y: y, z: z) }
}

protocol SoundCrowdPoint {
    var x: Float { get }
    var y: Float { get }
    var z: Float { get }
    var flags: UInt16 { get }
    var company: UInt8 { get }
}

protocol SoundCrowdEvent: SoundCrowdPoint {
    var what: UInt8 { get }
    var force: Float { get }
}

protocol SoundCrowdSoldier: SoundCrowdPoint {
    var id: UInt32 { get }
    var stride: Float { get }
    var speed: Float { get }
    var action: UInt8 { get }
}

enum SoundAction {
    case blow, block, shot, fall, shout, stumble, step, breath
}

private struct CloseAction {
    let action: SoundAction
    let company: Int
    let point: Point
    let energy: Float
}

private func blend(_ value: Float, _ low: Float, _ high: Float) -> Float {
    let t = min(1, max(0, (value - low) / (high - low)))
    return t * t * (3 - 2 * t)
}

private struct Hearing {
    var units: [Unit]
    var gates: [Double]
    var breaches: [Bool]
    var capture: Double
    var remaining: Double
    var won: Bool?
    var eye: Point
    var forward: Point
    var paused: Bool
    var keep: Bool
    var time: Double
    var look: Float = 30
    var rain: Float = 1
    var wind: Float = 6
    var length = Battle.duration
    #if !LEGACY_AUDIO
    var stage: Stage?
    #endif

    var altitude: Float { max(0, eye.y - TerrainSound.height(eye.x, eye.z)) }
    var high: Float { blend(altitude, 16, 96) }
    var far: Float { blend(max(look, altitude), 12, 95) }
    func focus(_ source: Point) -> Float {
        let vector = source - eye
        let distance = simd_length(vector)
        let cosine = simd_dot(vector, forward) / max(0.01, distance * simd_length(forward))
        return (1 - blend(distance, 4, 36)) * (0.24 + 0.76 * blend(cosine, 0.1, 0.95))
    }

    func obstructed(_ source: Point) -> Bool {
        let delta = source - eye
        let steps = min(100, Int(simd_length(delta) / 3))
        if steps > 1 {
            for i in 1..<steps {
                let p = eye + delta * (Float(i) / Float(steps))
                if p.y + 0.45 < TerrainSound.height(p.x, p.z) { return true }
            }
        }
        for wall in Site.walls {
            let dx = Float(wall.to.x - wall.from.x)
            let dz = Float(wall.to.z - wall.from.z)
            let determinant = delta.x * dz - delta.z * dx
            if abs(determinant) < 0.0001 { continue }
            let x = Float(wall.from.x) - eye.x
            let z = Float(wall.from.z) - eye.z
            let t = (x * dz - z * dx) / determinant
            let u = (x * delta.z - z * delta.x) / determinant
            guard t > 0.001, t < 0.999, (0...1).contains(u) else { continue }
            let hit = eye + delta * t
            let height = hit.y - TerrainSound.height(hit.x, hit.z)
            if height > Float(wall.height) { continue }
            #if !LEGACY_AUDIO
            if let stage, Siege.sections.contains(where: {
                $0.wall == wall.id && stage.sections.indices.contains($0.id) && stage.sections[$0.id] <= 0 &&
                hypot(Double(hit.x) - $0.at.x, Double(hit.z) - $0.at.z) < 5
            }) { continue }
            #endif
            if wall.id == 0 && breaches.indices.contains(where: { i in
                breaches[i] && Battle.breachX.indices.contains(i) &&
                abs(hit.x - Float(Battle.breachX[i])) < Float(Battle.breachWidth / 2)
            }) { continue }
            if Site.gates.contains(where: { gate in
                guard gate.ring == wall.ring, gate.side == wall.side,
                      gate.kind == .ramp || (gates.indices.contains(gate.id) && gates[gate.id] <= 0) else { return false }
                let distance = hypot(hit.x - Float(gate.at.x), hit.z - Float(gate.at.z))
                return distance <= Float(gate.width * 0.5) && height < 5.5
            }) { continue }
            return true
        }
        return false
    }
}

private enum TerrainSound {
    static let width = Int((Site.east - Site.west) / 2) + 1
    static let rows = Int((Site.south - Site.north) / 2) + 2
    static let grid: [Float] = (0..<(width * rows)).map { i in
        Float(Site.height(Site.west + Double(i % width) * 2, Site.north + Double(i / width) * 2))
    }

    static func height(_ x: Float, _ z: Float) -> Float {
        let column = min(width - 1, max(0, Int(((x - Float(Site.west)) / 2).rounded())))
        let row = min(rows - 1, max(0, Int(((z - Float(Site.north)) / 2).rounded())))
        return grid[row * width + column]
    }
}

private extension Unit {
    var location: Point { Point(Float(x), TerrainSound.height(Float(x), Float(z)) + 1, Float(z)) }
}

private struct FireSource {
    var point: Point
    var heat: Float
    var next: Double
}

private struct DistantGroup {
    var energy: Float = 0
    var strongest: Float = 0
    var point = Point.zero
}

private extension SoundCue {
    var importance: Float {
        switch self {
        case .gateBreak, .wallCollapse, .thunderNear, .stoneImpact: return 5
        case .warHorn, .ramImpact, .catapultRelease, .thunderFar: return 4
        case .marchArmor, .footstepStone, .arrowFlight: return 1
        default: return 2
        }
    }
}

private struct CreatureMotion {
    let kind: SoundCreature
    var point: Point
    var velocity: Point
    var beat: Bool
    var call: Bool
    var breath: Float
    var updated: Double
    var wingAt = 0.0
    var callAt = 0.0
    var breathAt = 0.0
    var wakeAt = 0.0
}

private struct Arrival {
    let cue: SoundCue
    let point: Point
    let gain: Float
    let due: Double
    var fragment: AVAudioPCMBuffer? = nil
    var pitch: Float = 1
    var moving: Int? = nil
    var stem = 0
}

private final class Voice {
    let player = AVAudioPlayerNode()
    let pitch = AVAudioUnitVarispeed()
    let filter = AVAudioUnitEQ(numberOfBands: 1)
    var until = 0.0
    var priority: Float = 0
    var point = Point.zero
    var gain: Float = 0
    var blocked = false
    var cutoff: Float = 0
    var lastEye = Point.zero
    var near = false
    var moving: Int?
    var baseRate: Float = 1
    var doppler: Float = 1
    var lastPoint = Point.zero
    var detail = false
    var level: Float = 0

    init(_ engine: AVAudioEngine, _ environment: AVAudioEnvironmentNode, _ mono: AVAudioFormat) throws {
        for node in [player, pitch, filter] as [AVAudioNode] { engine.attach(node) }
        try engine.route(player, to: pitch, format: mono)
        try engine.route(pitch, to: filter, format: mono)
        try engine.route(filter, to: environment, format: mono)
        filter.bands[0].filterType = .lowPass
        filter.bands[0].bypass = false
    }

    func position(_ frame: Hearing, fresh: Bool) {
        if detail {
            let target = gain * frame.focus(point) * (blocked ? 0.34 : 1)
            level = fresh ? target : level + (target - level) * 0.24
            player.volume = min(1, level)
        }
        if !fresh && simd_distance_squared(frame.eye, lastEye) < 0.64 && simd_distance_squared(point, lastPoint) < 0.64 { return }
        lastPoint = point
        lastEye = frame.eye
        let distance = simd_distance(frame.eye, point)
        if fresh {
            near = distance < 42
            player.renderingAlgorithm = near ? .HRTF : .equalPowerPanning
        }
        let hidden = frame.obstructed(point)
        let frequency = min(hidden ? 1350 : 19500, 20000 / (1 + distance * 0.018))
        if fresh || abs(frequency - cutoff) > 180 {
            filter.bands[0].frequency = frequency
            cutoff = frequency
        }
        if fresh || hidden != blocked {
            if !detail { player.volume = min(1, gain * (hidden ? 0.34 : 1)) }
            blocked = hidden
        }
    }
}

private final class Track {
    let player = AVAudioPlayerNode()
    let motion = AVAudioUnitVarispeed()
    let tone = AVAudioUnitEQ(numberOfBands: 1)
    let buffer: AVAudioPCMBuffer
    var drift: Float = 1
    var target: Float = 1
    var nextChange = 0.0
    var level: Float = 0

    init(_ buffer: AVAudioPCMBuffer, engine: AVAudioEngine, bus: AVAudioMixerNode) throws {
        self.buffer = buffer
        engine.attach(player)
        engine.attach(motion)
        try engine.route(player, to: motion, format: buffer.format)
        engine.attach(tone)
        try engine.route(motion, to: tone, format: buffer.format)
        try engine.route(tone, to: bus, format: buffer.format)
        tone.bands[0].filterType = .lowPass
        tone.bands[0].frequency = 19500
        tone.bands[0].bypass = false
        player.volume = 0
    }

    func begin(loop: Bool) {
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: loop ? .loops : [])
        player.resumePlayback()
    }

    func wander(_ time: Double, random: () -> Double) {
        guard time >= nextChange else { return }
        nextChange = time + 0.25
        if abs(target - drift) < 0.002 { target = Float(0.938 + random() * 0.124) }
        drift += (target - drift) * 0.055
        motion.rate = drift
    }

    func fade(_ target: Float, _ amount: Float) {
        level += (target - level) * amount
        player.volume = level
    }
}

private final class Mix {
    let engine = AVAudioEngine()
    let scene = AVAudioEnvironmentNode()
    let delay = AVAudioUnitDelay()
    let room = AVAudioUnitReverb()
    let bus = AVAudioMixerNode()
    let rate = 48000.0
    var voices = [Voice]()
    var sounds = [SoundCue: [AVAudioPCMBuffer]]()
    var beds = [AmbientBed: Track]()
    var attachment: ((AVAudioEngine, AVAudioMixerNode, Double) throws -> Void)?
    var mixObserver: ((Float, Float, Float) -> Void)?
    var visible: Set<Int>?
    var fires = [Int: FireSource]()
    var embers = [AVAudioPCMBuffer]()
    var nextDistant = [Int: Double]()
    var groups = [Int: DistantGroup]()
    var mountain: Float = 0
    var details = [CloseAction]()
    var closeFighter: Point?
    var nextDrop = 0.0
    var nextBreath = 0.0
    var groupAt = 0.0
    var roar: Float = 0
    var delayed = [(time: Double, level: Float)]()
    var solo = 0
    var stageMode = false
    var people = [Int: SoundPeople]()
    var creatures = [Int: CreatureMotion]()
    var field = [Int: AVAudioPCMBuffer]()
    var listenerVelocity = Point.zero
    #if SOUNDSCAPE_TEST
    var dopplerLow: Float = 1
    var dopplerHigh: Float = 1
    #endif
    var variants = [SoundCue: Int]()
    var pending = [Arrival]()
    var previous: Hearing?
    var now = 0.0
    var playback = 0.0
    var nextStrike = [Int: Double]()
    var nextStep = [Int: Double]()
    var handled = IndexSet()
    var watch = 1
    var lull = false
    var approach: Double?
    var soundedApproach = false
    var nextCamp = 0.0
    var nextSignal = [SoundCue: Double]()
    var nextVolley = [Int: Double]()
    var nextRam = [Int: Double]()
    var nightAir: Float = 1
    var camp: Float = 0
    var speed = 1.0
    var explicit = Set<SoundCue>()
    var incoming = [(SoundCue, Point, Float)]()
    var seed: UInt64 = 742049
    var voiceCount = 48

    func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 32) / 4294967296
    }

    func index(_ count: Int) -> Int { Int(random() * Double(count)) }

    func receive(_ cue: SoundCue, _ point: Point, _ energy: Float, id: Int?) {
        guard running else { return }
        if cue == .ramImpact { explicit.insert(cue) }
        if let id {
            guard !handled.contains(id) else { return }
            handled.insert(id)
            explicit.insert(cue)
        }
        incoming.append((cue, point, energy))
    }
    var duckUntil = 0.0
    var duck: Float = 1
    var combat: Float = 0
    var enclosure: Float = 0
    var tension: Float = 0
    var observer: NSObjectProtocol?
    var running = false
    var master: Float = 1
    var timestamp: Double?
    var ready = false
    var seam: Float = 0
    #if SOUNDSCAPE_TEST
    var played = Set<SoundCue>()
    var counts = [SoundCue: Int]()
    var steals = 0
    var cpu = [Double]()
    #endif

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }

    func buffer(_ channels: [[Float]], _ format: AVAudioFormat, loop: Bool) -> AVAudioPCMBuffer? {
        guard let count = channels.first?.count, count > 1,
              channels.allSatisfy({ $0.count == count && $0.allSatisfy(\.isFinite) }),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let data = pcm.floatChannelData else { return nil }
        pcm.frameLength = pcm.frameCapacity
        for (i, samples) in channels.enumerated() {
            data[i].update(from: samples, count: count)
            if loop {
                let gap = samples[0] - samples[count - 1]
                if abs(gap) > 0.005 {
                    let width = min(count / 2, 480)
                    for j in 0..<width {
                        let correction = gap * 0.25 * (1 + cos(.pi * Float(j) / Float(width)))
                        data[i][j] -= correction
                        data[i][count - 1 - j] += correction
                    }
                }
                seam = max(seam, abs(data[i][0] - data[i][count - 1]))
            }
        }
        return pcm
    }

    func loadField(_ mono: AVAudioFormat, name: String, seconds: Double, slots: Range<Int>) {
        let assets = URL(fileURLWithPath: "Assets/Audio/\(name).wav")
        let local = URL(fileURLWithPath: "Build/Evidence/\(name).wav")
        let url = Bundle.main.url(forResource: name, withExtension: "wav") ??
            (FileManager.default.fileExists(atPath: assets.path) ? assets : local)
        guard let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == rate, file.processingFormat.channelCount == 2,
              let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(rate * seconds)),
              let channels = chunk.floatChannelData else { return }
        for slot in slots {
            do { try file.read(into: chunk, frameCount: chunk.frameCapacity) } catch { return }
            guard chunk.frameLength == chunk.frameCapacity else { return }
            var samples = (0..<Int(chunk.frameLength)).map { (channels[0][$0] + channels[1][$0]) * 0.5 }
            let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
            guard peak > 0.012, let first = samples.firstIndex(where: { abs($0) > peak * 0.06 }),
                  let last = samples.lastIndex(where: { abs($0) > peak * 0.01 }) else { continue }
            let a = max(0, first - 720), b = min(samples.count - 1, last + 2400)
            guard b > a else { continue }
            for i in a...b {
                let fade = min(1, Float(i - a) / 720, Float(b - i) / 3200)
                samples[i] *= fade * min(slot >= 16 ? 24 : 6, 0.72 / peak)
            }
            field[slot] = buffer([Array(samples[a...b])], mono, loop: false)
        }
    }

    func prepare(offline: Bool) throws {
        guard !ready else { return }
        _ = TerrainSound.grid
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        if offline { try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 1024) }
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        for node in [scene, delay, room, bus, limiter] as [AVAudioNode] { engine.attach(node) }
        try engine.route(scene, to: delay, format: stereo)
        try engine.route(delay, to: room, format: stereo)
        try engine.route(room, to: bus, format: stereo)
        try engine.route(bus, to: limiter, format: stereo)
        try engine.route(limiter, to: engine.mainMixerNode, format: stereo)
        scene.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        scene.distanceAttenuationParameters.referenceDistance = 9
        scene.distanceAttenuationParameters.rolloffFactor = 0.48
        scene.distanceAttenuationParameters.maximumDistance = 350
        delay.delayTime = 0.285
        delay.feedback = 24
        delay.lowPassCutoff = 3200
        delay.wetDryMix = 14
        room.loadFactoryPreset(.largeChamber)
        room.wetDryMix = 6
        voices = try (0..<voiceCount).map { _ in try Voice(engine, scene, mono) }
        for cue in SoundCue.allCases {
            sounds[cue] = (0..<4).compactMap {
                buffer([synthesizeCue(cue, variant: $0, sampleRate: rate)], mono, loop: false)
            }
        }
        for bed in AmbientBed.allCases {
            let clip = synthesizeBed(bed, sampleRate: rate)
            if let pcm = buffer([clip.left, clip.right], stereo, loop: true) {
                beds[bed] = try Track(pcm, engine: engine, bus: bus)
            }
        }
        if let fire = beds[.torchFire]?.buffer, let wind = beds[.wind]?.buffer,
           let crackle = fire.floatChannelData, let roar = wind.floatChannelData {
            let length = Int(rate * 2)
            for fragment in 0..<8 {
                var samples = [Float](repeating: 0, count: length)
                for j in 0..<length {
                    let offset = fragment * length + j
                    let edge = Float(min(j, length - j - 1)) / Float(length)
                    let envelope = min(1, edge * 3.5)
                    let hiss = crackle[fragment % 2][offset % Int(fire.frameLength)]
                    let rumble = roar[fragment % 2][offset % Int(wind.frameLength)]
                    samples[j] = envelope * (hiss * 0.86 + rumble * 0.52)
                }
                if let pcm = buffer([samples], mono, loop: false) { embers.append(pcm) }
            }
        }
        loadField(mono, name: "VesperField", seconds: 4, slots: 0..<15)
        loadField(mono, name: "VesperClose", seconds: 3, slots: 16..<24)
        try attachment?(engine, bus, rate)
        ready = true
    }

    func start() throws {
        guard !engine.isRunning else { return }
        engine.mainMixerNode.outputVolume = master * 0.88
        engine.prepare()
        try engine.start()
        running = true
        timestamp = nil
        for track in beds.values { track.begin(loop: true) }
    }

    func stop() {
        running = false
        engine.stop()
        for track in beds.values { track.player.stop() }
        reset()
    }

    func reset() {
        for voice in voices { voice.player.stop(); voice.until = 0 }
        details.removeAll()
        closeFighter = nil
        delayed.removeAll()
        nextDrop = 0
        nextBreath = 0
        groupAt = 0
        roar = 0
        fires.removeAll()
        people.removeAll()
        creatures.removeAll()
        listenerVelocity = .zero
        nextDistant.removeAll()
        groups.removeAll()
        visible = nil
        previous = nil
        pending.removeAll(keepingCapacity: true)
        nextStrike.removeAll()
        nextStep.removeAll()
        incoming.removeAll()
        handled.removeAll()
        nextSignal.removeAll()
        nextVolley.removeAll()
        nextRam.removeAll()
        watch = 1
        lull = false
        approach = nil
        soundedApproach = false
        nextCamp = now + 4
        camp = 0
        nightAir = 1
        speed = 1
        explicit.removeAll()
        variants.removeAll()
        seed = 742049
        duckUntil = 0
        duck = 1
        tension = 0
        combat = 0
        timestamp = nil
    }

    func emit(_ cue: SoundCue, _ point: Point, _ gain: Float, after: Double = 0, pitch: Float = 1, sample: Int? = nil, moving: Int? = nil, stem: Int = 0) {
        guard running, gain > 0, gain.isFinite else { return }
        let spacing: Double
        switch cue {
        case _ where moving != nil || stem == 3: spacing = 0
        case .warHorn: spacing = 22
        case .warCry: spacing = 5.5
        case .painCry: spacing = 2.5
        default: spacing = 0
        }
        if spacing > 0 {
            guard now >= nextSignal[cue, default: 0] else { return }
            nextSignal[cue] = now + spacing * (1 + 0.6 * random())
        }
        let distance = simd_distance(previous?.eye ?? point, point)
        guard distance.isFinite else { return }
        pending.append(Arrival(cue: cue, point: point, gain: gain, due: now + after + Double(distance) / 343,
                               fragment: sample.flatMap { field[$0] }, pitch: pitch, moving: moving, stem: stem))
    }

    func trigger(_ event: Arrival, _ frame: Hearing) {
        guard let clips = sounds[event.cue], !clips.isEmpty else { return }
        let range = simd_distance(frame.eye, event.point)
        let priority = (event.moving == nil ? event.cue.importance : 3.5) + min(event.gain, 1) / (1 + range / 30)
        let voice: Voice
        if let free = voices.first(where: { $0.until <= playback }) {
            voice = free
        } else if let low = voices.min(by: { $0.priority < $1.priority }), low.priority < priority {
            voice = low
            #if SOUNDSCAPE_TEST
            steals += 1
            #endif
        } else { return }
        let index = ((variants[event.cue] ?? self.index(clips.count)) + 1 + self.index(max(1, clips.count - 1))) % clips.count
        variants[event.cue] = index
        let clip = event.fragment ?? clips[index]
        let speed = event.pitch * Float(0.93 + random() * 0.14)
        voice.player.stop()
        voice.pitch.rate = speed
        voice.moving = event.moving
        voice.baseRate = speed
        voice.doppler = 1
        voice.point = event.point
        voice.priority = priority
        voice.detail = event.stem == 3
        voice.gain = event.gain * Float(0.82 + random() * 0.18)
        if solo != 0 && solo != event.stem { voice.gain = 0 }
        voice.until = playback + Double(clip.frameLength) / rate / Double(speed) + 0.025
        voice.player.position = event.point.audioPoint
        voice.position(frame, fresh: true)
        voice.player.scheduleBuffer(clip)
        voice.player.resumePlayback()
        #if SOUNDSCAPE_TEST
        played.insert(event.cue)
        counts[event.cue, default: 0] += 1
        #endif
        if event.cue.importance >= 5 { duckUntil = now + 0.48 }
    }

    func events(_ frame: Hearing, _ old: Hearing) {
        var signaled = Set<Bool>()
        groups.removeAll(keepingCapacity: true)
        for i in frame.units.indices {
            let u = frame.units[i], before = old.units[i]
            let point = u.location
            let strength = sqrt(Float(max(0, u.hp)))
            let folk = people[u.id]
            let hidden = visible.map { !$0.contains(u.id) } ?? false
            let range = simd_distance(point, frame.eye)
            if hidden || range > 78 {
                if u.hp > 0 && (u.target != nil || u.lastShot > before.lastShot || u.hp < before.hp) {
                    let delta = point - Point(0, 0, -46)
                    let side = abs(delta.x) > abs(delta.z) ? (delta.x < 0 ? 0 : 1) : (delta.z < 0 ? 2 : 3)
                    let centers: [Point] = [Point(-82, 15, -46), Point(82, 8, -46), Point(0, 18, -130), Point(0, 2, 32)]
                    let source = hidden ? centers[side] : point
                    let audibility = strength / (1 + simd_distance(source, frame.eye) / 42) * (frame.obstructed(source) ? 0.38 : 1)
                    var group = groups[side, default: DistantGroup()]
                    group.energy += audibility * audibility
                    if audibility > group.strongest { group.strongest = audibility; group.point = source }
                    groups[side] = group
                }
                if hidden || (u.wave == before.wave && u.rallied <= before.rallied && u.lastShot <= before.lastShot && u.hp > 0) { continue }
            }
            if u.wave != before.wave || u.rallied > before.rallied {
                if !explicit.contains(.warHorn), signaled.insert(u.attacker).inserted { emit(.warHorn, point, 0.75) }
                if !explicit.contains(.warCry) { emit(.warCry, point, 0.52, after: 0.16 + random() * 0.39, pitch: folk?.gait.rate ?? 1, sample: folk.map { $0.rawValue + 9 }) }
            }
            if u.wave == before.wave && Int(u.hp * Double(Battle.companySize)) < Int(before.hp * Double(Battle.companySize)) {
                if !explicit.contains(.bodyFall) { emit(.bodyFall, point, u.hp <= 0 ? 0.65 : 0.24) }
                if !explicit.contains(.painCry), u.hp <= 0 || index(6) == 0 { emit(.painCry, point, 0.35, pitch: folk?.gait.rate ?? 1) }
            }
            guard u.hp > 0 else { continue }
            if let target = u.target ?? before.target, frame.units.indices.contains(target) {
                guard visible?.contains(frame.units[target].id) != false else { continue }
                let foe = frame.units[target].location
                let middle = (point + foe) / 2
                if u.lastShot > before.lastShot, now >= nextVolley[i, default: 0] {
                    nextVolley[i] = now + 1.8
                    let height: Float = point.z * foe.z < 0 ? 16 : simd_distance(point, foe) / 4
                    let duration = sqrt(Double(height) / 6.5) / speed
                    if !explicit.contains(.bowVolley) { emit(.bowVolley, point, 0.64 * strength) }
                    emit(.arrowFlight, middle + Point(0, height, 0), 0.43 * strength, after: duration * 0.42)
                    emit(.arrowImpact, foe, 0.59 * strength, after: duration)
                }
                if u.target != nil && abs(point.x - foe.x) <= 7.2 && abs(point.z - foe.z) <= 6.2,
                   now >= nextStrike[i, default: 0] {
                    let scatter = Point(Float(random() * 4 - 2), 0, Float(random() * 2 - 1))
                    let choices: [SoundCue] = [.swordClash, .shieldImpact, .armorHit]
                    emit(choices[index(choices.count)], middle + scatter, 0.33 + 0.23 * strength)
                    nextStrike[i] = now + (0.18 + random() * 0.27) / Double(max(0.2, strength))
                    continue
                }
            }
            if simd_distance(point, before.location) > 0.001 && now >= nextStep[i, default: 0] {
                let gait = (folk ?? .men).gait
                emit(.marchArmor, point, 0.29 * strength * gait.mass, after: random() * 0.12, pitch: gait.rate)
                if let folk, range < 40 {
                    emit(.footstepStone, point, 0.25 * gait.mass * strength, pitch: gait.rate)
                    if index(3) == 0 && folk != .men {
                        emit(gait.gear, point, 0.11 * gait.mass, after: 0.07, pitch: gait.rate)
                    }
                }
                nextStep[i] = now + gait.period * (0.42 + random() * 0.23) / Double(max(0.25, strength))
            }
        }
        for side in 0..<4 {
            guard let group = groups[side], now >= nextDistant[side, default: 0] else { continue }
            let strength = min(1, sqrt(group.energy))
            nextDistant[side] = now + (0.28 + random() * 0.47) / Double(0.35 + strength)
            emit(index(2) == 0 ? .shieldImpact : .swordClash, group.point, 0.46 + strength * 0.44)
        }
        let cycle = 2 * Double.pi / 3.5
        let crossing = floor(frame.time / cycle - 0.25) > floor(old.time / cycle - 0.25)
        for i in frame.gates.indices {
            guard let gate = Site.gates.first(where: { $0.id == i }) else { continue }
            let x = Float(gate.at.x), z = Float(gate.at.z)
            let at = Point(x, TerrainSound.height(x, z) + 2, z)
            if frame.gates[i] <= 0 && old.gates[i] > 0 {
                if !explicit.contains(.gateBreak) { emit(.gateBreak, at, 1) }
                emit(.woodBreak, at, 0.75, after: 0.18)
            } else if crossing, frame.gates[i] > 0, now >= nextRam[i, default: 0], !explicit.contains(.ramImpact),
                      !(gate.side == .south && i != 1 && frame.breaches.indices.contains(i / 2) && frame.breaches[i / 2]),
                      frame.units.contains(where: {
                          $0.attacker && $0.kind == 2 && $0.hp > 0 && $0.target == nil &&
                          visible?.contains($0.id) != false && hypot($0.x - gate.at.x, $0.z - gate.at.z) < 7
                      }) {
                nextRam[i] = now + 1.25
                emit(.ramImpact, at, 0.85)
            }
        }
    }

    func movingSources(_ frame: Hearing) {
        for id in creatures.keys.sorted() {
            guard var source = creatures[id] else { continue }
            if now - source.updated > 0.6 { creatures.removeValue(forKey: id); continue }
            let p = source.point
            if source.call && now >= source.callAt {
                emit(.warCry, p, 0.94, pitch: source.kind == .dragon ? 0.86 : 1, sample: source.kind.sample, moving: id)
                source.callAt = now + 4.5 + random() * 6
            }
            if source.beat && now >= source.wingAt {
                switch source.kind {
                case .troll, .warden:
                    emit(.bodyFall, p, 0.83, pitch: 0.62, moving: id)
                    if source.kind == .warden { emit(.catapultCreak, p, 0.56, sample: 8, moving: id) }
                    source.wingAt = now + 0.62
                case .dragon, .herald, .wingedBeast, .eagle:
                    let massive = source.kind == .dragon
                    let eagle = source.kind == .eagle
                    emit(.boulderFlight, p, massive ? 0.9 : 0.51, pitch: massive ? 0.76 : (eagle ? 1.35 : 1.05),
                         sample: eagle ? 6 : 2, moving: id)
                    if massive { emit(.bodyFall, p, 0.32, after: 0.06, pitch: 0.55, moving: id) }
                    source.wingAt = now + (massive ? 1.15 : 0.65)
                }
            }
            if source.breath > 0 && now >= source.breathAt {
                emit(.oilIgnite, p, source.breath, pitch: 0.82, moving: id)
                source.breathAt = now + 1.9
            }
            let speed = simd_length(source.velocity)
            if speed > 9, simd_distance(p, frame.eye) < 34, now >= source.wakeAt {
                emit(.boulderFlight, p, min(0.74, speed / 65), pitch: 0.76, moving: id)
                source.wakeAt = now + 1.5
            }
            source.beat = false
            source.call = false
            creatures[id] = source
        }
    }

    func follow(_ voice: Voice, _ frame: Hearing, _ dt: Double) {
        guard let id = voice.moving, let source = creatures[id] else { return }
        let displacement = source.point - frame.eye
        let distance = max(0.1, simd_length(displacement))
        let direction = displacement / distance
        let listener = simd_dot(listenerVelocity, direction)
        let radial = simd_dot(source.velocity, direction)
        let ratio = min(1.45, max(0.68, (343 + listener) / max(200, 343 + radial)))
        voice.doppler += (ratio - voice.doppler) * Float(1 - exp(-dt * 18))
        voice.pitch.rate = voice.baseRate * voice.doppler
        voice.point = source.point - source.velocity * (distance / 343)
        voice.player.position = voice.point.audioPoint
        #if SOUNDSCAPE_TEST
        dopplerLow = min(dopplerLow, voice.doppler)
        dopplerHigh = max(dopplerHigh, voice.doppler)
        #endif
    }

    func background(_ frame: Hearing) {
        movingSources(frame)
        if !embers.isEmpty {
            for id in fires.keys.sorted() {
                guard var fire = fires[id], now >= fire.next else { continue }
                let distance = Double(simd_distance(frame.eye, fire.point))
                let fragment = embers[index(embers.count)]
                pending.append(Arrival(cue: .oilIgnite, point: fire.point, gain: 0.78 * sqrt(fire.heat),
                                       due: now + distance / 343, fragment: fragment))
                fire.next = now + 1.35 - Double(fire.heat) * 0.36 + random() * 0.15
                fires[id] = fire
            }
        }
        if let approach {
            if !soundedApproach && approach >= 0.82 {
                soundedApproach = true
                emit(.warHorn, Point(0, 3, 38), 0.85)
            }
            if now >= nextCamp {
                nextCamp = now + 0.45 + random() * 0.27
                let x = Float(random() * 62 - 31)
                emit(.marchArmor, Point(x, 1, Float(65 - 23 * approach)), Float(0.18 + approach * 0.45))
            }
        } else if lull && now >= nextCamp {
            nextCamp = now + 6 + random() * 16
            let point = Point(Float(random() * 62 - 31), 1, random() > 0.5 ? -12 : 35)
            switch index(4) {
            case 0: emit(.painCry, point, 0.13)
            case 1:
                for n in 0...index(4) {
                    emit(.armorHit, point, 0.14, after: Double(n) * (0.48 + random() * 0.09))
                }
            case 2: emit(.footstepStone, point, 0.15)
            default: emit(.catapultCreak, point, 0.11)
            }
        }
    }

    #if !LEGACY_AUDIO
    func perspective(_ frame: Hearing, _ stage: Stage, _ old: Hearing?) {
        watch = stage.watch
        lull = stage.lull
        defer { details.removeAll(keepingCapacity: true); closeFighter = nil }
        guard !frame.paused && stage.winner == nil else { return }
        let available = Set(stage.figures.lazy.filter { $0.shown }.map { $0.id })
        var intensity: Float = 0
        var distance: Float = 0
        for f in stage.figures where f.hp > 0 && !f.gone && f.fighting {
            let point = Point(Float(f.x), Float(f.y) + 1, Float(f.z))
            let range = f.shown ? simd_distance(frame.eye, point) : 100
            let weight = Float(f.hp) * (f.shown && frame.obstructed(point) ? 0.35 : 1)
            intensity += weight
            distance += weight * range
        }
        if now >= groupAt {
            let range = distance / max(0.01, intensity)
            let strength = min(1, sqrt(intensity / 8))
            delayed.append((now + Double(range) / 343, strength))
            groupAt = now + 0.08
        }
        while let start = delayed.first, start.time <= now {
            roar = start.level
            delayed.removeFirst()
        }
        let selected = details.filter { available.contains($0.company) && frame.focus($0.point) > 0.001 }
            .sorted {
                let a = frame.focus($0.point) * $0.energy * ($0.action == .step ? 0.28 : 1)
                let b = frame.focus($1.point) * $1.energy * ($1.action == .step ? 0.28 : 1)
                return a > b
            }
        for event in selected.prefix(10) {
            let p = event.point
            let gain = min(1, event.energy)
            switch event.action {
            case .blow:
                emit(.swordClash, p, 0.65 * gain, stem: 3)
                if random() < 0.45 { emit(.painCry, p, 0.23 * gain, after: 0.045, sample: 17, stem: 3) }
            case .block: emit(.shieldImpact, p, 0.65 * gain, stem: 3)
            case .shot: emit(.bowVolley, p, 0.5 * gain, stem: 3)
            case .fall: emit(.bodyFall, p, 0.6 * gain, stem: 3)
            case .shout: emit(.warCry, p, 0.35 * gain, sample: 23, stem: 3)
            case .breath: emit(.painCry, p, 0.21 * gain, sample: 16, stem: 3)
            case .stumble, .step:
                emit(.footstepStone, p, 0.38 * gain, pitch: 1 - frame.rain * 0.2, sample: frame.rain > 0.4 ? 18 : nil, stem: 3)
                emit(.marchArmor, p, 0.23 * gain, after: 0.041, sample: 19, stem: 3)
            }
        }
        if let p = closeFighter ?? selected.first?.point, frame.focus(p) > 0 {
            if now >= nextBreath {
                emit(.painCry, p, 0.19, sample: 16, stem: 3)
                nextBreath = now + 1.5 + random()
            }
            if now >= nextDrop && frame.rain > 0 {
                let material = index(3)
                emit(.armorHit, p + Point(0, material == 0 ? 0.5 : -0.85, 0), 0.15 * frame.rain,
                     sample: 20 + material, stem: 1)
                nextDrop = now + 0.42 + random() * 0.48
            }
        }
        guard let before = old?.stage else { return }
        for gate in Site.gates where before.gates.indices.contains(gate.id) && stage.gates.indices.contains(gate.id) {
            if before.gates[gate.id] > 0 && stage.gates[gate.id] <= 0 && !explicit.contains(.gateBreak) {
                emit(.gateBreak, Point(Float(gate.at.x), Float(Site.height(gate.at.x, gate.at.z)) + 2, Float(gate.at.z)), 1)
            }
        }
        guard !lull, approach == nil else { return }
        for f in stage.figures where f.shown {
            let p = Point(Float(f.x), Float(f.y) + 1, Float(f.z))
            let range = simd_distance(p, frame.eye)
            let middle = blend(range, 5, 30) * (1 - blend(range, 42, 110))
            if let prior = before.figures.first(where: { $0.id == f.id }), f.lastShot > prior.lastShot {
                emit(.bowVolley, p, middle * 0.72, stem: 2)
            }
            if middle > 0 && f.fighting && now >= nextStrike[f.id, default: 0] {
                emit(index(2) == 0 ? .shieldImpact : .swordClash, p, 0.5 * middle, stem: 2)
                if random() < 0.15 { emit(.warCry, p, 0.45 * middle, sample: 9 + f.people.rawValue, stem: 2) }
                nextStrike[f.id] = now + 0.33 + random() * 0.46
            }
            if middle > 0 && f.speed > 0.1 && now >= nextStep[f.id, default: 0] {
                let gait = SoundPeople(rawValue: f.people.rawValue)?.gait ?? SoundPeople.men.gait
                emit(.marchArmor, p, 0.32 * gait.mass * middle, pitch: gait.rate, stem: 2)
                nextStep[f.id] = now + 0.48 * gait.period
            }
        }
    }
    #endif

    func update(_ frame: Hearing, clock: Double) {
        guard running else { return }
        let dt = max(0, clock - (timestamp ?? clock - 1 / 60))
        timestamp = clock
        playback += dt
        if !frame.paused && previous?.paused != true { now += dt }
        let old = previous
        previous = frame
        if let old, dt > 0 {
            let velocity = (frame.eye - old.eye) / Float(dt)
            let target = simd_length(velocity) < 150 ? velocity : .zero
            listenerVelocity += (target - listenerVelocity) * Float(1 - exp(-dt * 12))
        }
        for (cue, point, gain) in incoming { emit(cue, point, gain) }
        incoming.removeAll(keepingCapacity: true)
        defer { explicit.removeAll(keepingCapacity: true) }
        scene.listenerPosition = frame.eye.audioPoint
        if simd_length_squared(frame.forward) > 0.0001 {
            let front = simd_normalize(frame.forward)
            let axis = abs(front.y) > 0.9999 ? Point(0, 0, 1) : Point(0, 1, 0)
            let up = simd_normalize(axis - front * simd_dot(front, axis))
            scene.listenerVectorOrientation = AVAudio3DVectorOrientation(forward: front.audioPoint, up: up.audioPoint)
        }
        #if !LEGACY_AUDIO
        stageMode = frame.stage != nil
        if let stage = frame.stage { perspective(frame, stage, old) }
        #endif
        if !frame.paused, frame.won == nil {
            background(frame)
            if !stageMode, !lull, approach == nil, let old, old.units.count == frame.units.count, frame.time >= old.time {
                if dt > 0 { speed = min(4, max(1, (frame.time - old.time) / dt)) }
                events(frame, old)
            }
        }
        let changed = old?.gates.map { $0 <= 0 } != frame.gates.map { $0 <= 0 } || old?.breaches != frame.breaches
        for voice in voices where voice.until > playback {
            if !frame.paused { follow(voice, frame, dt) }
            voice.position(frame, fresh: changed)
        }
        if !frame.paused {
            pending.removeAll { event in
                guard event.due <= now else { return false }
                trigger(event, frame)
                return true
            }
        }
        let fast = Float(1 - exp(-dt * 10))
        let slow = Float(1 - exp(-dt * 1.8))
        let active: Float = frame.paused || frame.won != nil ? 0 : 1
        combat += (active - combat) * fast
        scene.outputVolume = combat
        enclosure += ((frame.keep ? 1 : 0) - enclosure) * slow
        let highGround = min(1, max(0, (TerrainSound.height(frame.eye.x, frame.eye.z) - 4) / 24))
        mountain += (highGround - mountain) * slow
        delay.feedback = 24 + 17 * mountain
        delay.wetDryMix = (14 + 11 * mountain) * (1 - 0.88 * enclosure)
        room.wetDryMix = 6 + 28 * enclosure
        duck += ((now < duckUntil ? 0.34 : 1) - duck) * (now < duckUntil ? fast : slow)
        let count = stageMode ? Double(roar) * 12 : frame.units.reduce(0.0) { $0 + ($1.target != nil ? $1.hp : 0) }
        let soldiers = frame.units.reduce(0.0) { $0 + $1.hp } * Double(Battle.companySize)
        let density = Float(sqrt(soldiers / Double(max(1, frame.units.count * Battle.companySize))))
        let damage = 1 - (frame.gates.min() ?? 1)
        let progress = 1 - frame.remaining / max(1, frame.length)
        let urgency = max(frame.capture, max(0, (progress - 0.8) * 5))
        let pressure = min(1, 0.07 * Double(watch) + count / 23 + damage * 0.17 + urgency * 0.28)
        let desired = approach.map { 0.08 + $0 * 0.23 } ?? (lull ? pressure * 0.25 : pressure)
        if !frame.paused {
            tension += (Float(desired) - tension) * Float(1 - exp(-dt / (lull ? 5 : 18)))
        }
        camp += ((lull ? 1 : 0) - camp) * Float(1 - exp(-dt / 1.4))
        let outside = 1 - enclosure * 0.8
        let air: Float = (frame.paused ? 0.24 : 1) * duck * (1 - 0.56 * camp)
        let rain = Float(approach ?? 1) * frame.rain
        nightAir = Float(0.88 + 0.12 * sin(playback / 11.71) + 0.09 * sin(playback / 29.93))
        for bed in AmbientBed.allCases { beds[bed]?.wander(playback, random: random) }
        let width = frame.far
        let high = frame.high
        let weather: Float = solo == 0 || solo == 1 ? 1 : 0
        let rainGain: Float = stageMode ? 0.095 + 0.27 * width + 0.17 * high : 0.29
        beds[.rain]?.fade(rainGain * rain * outside * air * nightAir * weather, fast)
        let windGain: Float = stageMode ? (0.08 + 0.21 * width + 0.24 * high) * frame.wind / 9 : 0.25
        beds[.wind]?.fade(solo == 0 ? windGain * outside * air * (1.85 - nightAir) : 0, fast)
        beds[.torchFire]?.fade(solo == 0 ? (0.04 + enclosure * 0.22) * air : 0, fast)
        beds[.keepInterior]?.fade(0.32 * enclosure * air, fast)
        let distant = approach == nil ? (0.13 + tension * 0.26) * (1 - camp) + 0.015 * camp : 0
        let wash = (0.09 + width * 0.76) * (1 - 0.86 * high) * roar * (1 - camp)
        let battleGain = stageMode ? wash : distant * density
        beds[.distantBattle]?.tone.bands[0].frequency = 8500 - width * 6900 - high * 700
        beds[.distantBattle]?.fade(solo == 0 || solo == 2 ? battleGain * outside * active * duck : 0, fast)
        mixObserver?(tension, duck, active)
    }
}

final class Soundscape {
    private let queue = DispatchQueue(label: "vesper.audio", qos: .userInitiated)
    private let mix = Mix()
    private var heels = [UInt32: Bool]()
    var volume: Float = 1 {
        didSet {
            let value = min(1, max(0, volume))
            queue.async { [mix] in
                mix.master = value
                if mix.running { mix.engine.mainMixerNode.outputVolume = value * 0.88 }
            }
        }
    }

    func start() {
        queue.async { [mix, queue] in
            do {
                try mix.prepare(offline: false)
                if mix.observer == nil {
                    mix.observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: mix.engine, queue: nil) { [weak mix] _ in
                        queue.async { [weak mix] in
                            guard let mix, mix.running, !mix.engine.isRunning else { return }
                            do { try mix.start() } catch { NSLog("Vesper audio restart failed %@", String(describing: error)) }
                        }
                    }
                }
                try mix.start()
            } catch { NSLog("Vesper audio unavailable %@", String(describing: error)) }
        }
    }

    func stop() { queue.async { [mix] in mix.stop() } }
    func reset() {
        heels.removeAll()
        queue.async { [mix] in mix.reset() }
    }

    func attachPlayback(_ attach: @escaping (AVAudioEngine, AVAudioMixerNode, Double) throws -> Void) {
        queue.async { [mix] in mix.attachment = attach }
    }

    func onMix(_ observer: @escaping (Float, Float, Float) -> Void) {
        queue.async { [mix] in mix.mixObserver = observer }
    }

    func setAudibleUnits(_ visible: Set<Int>?) {
        queue.async { [mix] in mix.visible = visible }
    }

    func setPeople(_ mapping: [Int: SoundPeople]) {
        queue.async { [mix] in mix.people = mapping }
    }

    func creature(id: Int, kind: SoundCreature, at point: SIMD3<Float>, velocity: SIMD3<Float>,
                  beat: Bool = false, call: Bool = false, breath: Float = 0) {
        guard simd_length_squared(point).isFinite, simd_length_squared(velocity).isFinite else { return }
        queue.async { [mix] in
            var state = mix.creatures[id] ?? CreatureMotion(kind: kind, point: point, velocity: velocity,
                                                            beat: false, call: false, breath: 0, updated: mix.now)
            state.point = point
            state.velocity = velocity
            state.updated = mix.now
            state.beat = state.beat || beat
            state.call = state.call || call
            state.breath = max(0, min(1, breath))
            mix.creatures[id] = state
        }
    }

    func setFire(id: Int, at point: SIMD3<Float>, heat: Float) {
        queue.async { [mix] in
            guard heat > 0, heat.isFinite, simd_length_squared(point).isFinite else {
                mix.fires.removeValue(forKey: id)
                return
            }
            let next = mix.fires[id]?.next ?? mix.now
            mix.fires[id] = FireSource(point: point, heat: min(1, heat), next: next)
        }
    }

    func setPhase(watch: Int, lull: Bool, approach: Double? = nil) {
        queue.async { [mix] in
            mix.watch = min(5, max(1, watch))
            if mix.lull != lull || (mix.approach == nil) != (approach == nil) { mix.nextCamp = mix.now }
            mix.lull = lull
            mix.approach = approach.map { min(1, max(0, $0)) }
        }
    }

    func play(_ cue: SoundCue, at point: SIMD3<Float>, gain: Float) {
        queue.async { [mix] in mix.receive(cue, point, gain, id: nil) }
    }

    func handle(_ cue: SoundCue, at point: SIMD3<Float>, energy: Float, id: Int) {
        queue.async { [mix] in mix.receive(cue, point, energy, id: id) }
    }

    func update(_ battle: Battle, time: Double, eye: SIMD3<Float>, forward: SIMD3<Float>, paused: Bool, inKeep: Bool) {
        let frame = Hearing(units: battle.units, gates: battle.gates, breaches: battle.breaches,
                            capture: battle.capture, remaining: battle.remaining, won: battle.winner.map { $0 == battle.playerAttacks },
                            eye: eye, forward: forward, paused: paused, keep: inKeep, time: time)
        submit(frame)
    }

    func crowd<E: SoundCrowdEvent, S: SoundCrowdSoldier>(events: UnsafeBufferPointer<E>,
                                                        soldiers: UnsafeBufferPointer<S>, eye: SIMD3<Float>) {
        let kinds: [SoundAction] = [.blow, .block, .shot, .fall, .shout, .stumble]
        var actions = [CloseAction]()
        for event in events where event.flags & 2 != 0 && Int(event.what) < kinds.count {
            let point = Point(event.x, event.y, event.z)
            guard simd_distance_squared(point, eye) < 1296 else { continue }
            actions.append(CloseAction(action: kinds[Int(event.what)], company: Int(event.company),
                                       point: point, energy: 0.32 + min(1, max(0, event.force)) * 0.68))
        }
        var next = [UInt32: Bool]()
        var nearest: Point?
        var range: Float = 225
        for soldier in soldiers where soldier.flags & 6 == 2 {
            let point = Point(soldier.x, soldier.y, soldier.z)
            let d = simd_distance_squared(point, eye)
            guard d < 324 else { continue }
            if d < range && (5...10).contains(soldier.action) {
                nearest = point + Point(0, 1.45, 0)
                range = d
            }
            guard soldier.speed > 0.15 else { continue }
            let heel = soldier.stride >= 0.5
            next[soldier.id] = heel
            if let before = heels[soldier.id], before != heel {
                actions.append(CloseAction(action: .step, company: Int(soldier.company), point: point,
                                           energy: min(1, soldier.speed * 0.4)))
            }
        }
        heels = next
        queue.async { [mix, actions, nearest] in
            guard mix.running else { return }
            mix.details.append(contentsOf: actions)
            mix.closeFighter = nearest
        }
    }

    func individual(_ action: SoundAction, company: Int, at point: SIMD3<Float>, energy: Float = 1) {
        queue.async { [mix] in
            guard mix.running else { return }
            mix.details.append(CloseAction(action: action, company: company, point: point, energy: energy))
        }
    }

    #if !LEGACY_AUDIO
    func update(stage: Stage, eye: SIMD3<Float>, forward: SIMD3<Float>, lookDistance: Double, rain: Double,
                wind: SIMD2<Double>, paused: Bool, room: Bool) {
        var frame = Hearing(units: [], gates: stage.gates, breaches: [], capture: 0, remaining: stage.remaining,
                            won: stage.winner.map { $0 == stage.playerAttacks }, eye: eye, forward: forward,
                            paused: paused, keep: room, time: stage.time)
        frame.look = Float(max(0, lookDistance))
        frame.rain = Float(min(1, max(0, rain)))
        frame.wind = Float(min(18, simd_length(wind)))
        frame.length = stage.length
        frame.stage = stage
        submit(frame)
    }
    #endif

    private func submit(_ frame: Hearing) {
        let clock = ProcessInfo.processInfo.systemUptime
        queue.async { [mix] in
            #if SOUNDSCAPE_TEST
            let began = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            defer { mix.cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - began) / 1000) }
            #endif
            mix.update(frame, clock: mix.engine.isInManualRenderingMode ? Double(mix.engine.manualRenderingSampleTime) / mix.rate : clock)
        }
    }

    #if SOUNDSCAPE_TEST
    func offlineStart(voices: Int = 48, solo: Int = 0) throws {
        queue.sync { mix.solo = solo }
        try queue.sync {
            mix.voiceCount = voices
            try mix.prepare(offline: true)
            try mix.start()
        }
    }

    func render(_ output: AVAudioPCMBuffer) throws {
        try queue.sync {
            for _ in 0..<8 {
                let status = try mix.engine.renderOffline(output.frameCapacity, to: output)
                if status == .success { return }
                if status != .cannotDoInCurrentContext { break }
            }
            throw CocoaError(.fileReadUnknown)
        }
    }

    func movingDiagnostics() -> (Int, Float, Float) {
        queue.sync { (mix.field.count, mix.dopplerLow, mix.dopplerHigh) }
    }

    func blocked(from eye: SIMD3<Float>, to source: SIMD3<Float>, gates: [Double]) -> Bool {
        let frame = Hearing(units: [], gates: gates, breaches: [], capture: 0, remaining: 0, won: nil,
                            eye: eye, forward: [0, 0, -1], paused: false, keep: false, time: 0)
        return frame.obstructed(source)
    }

    func advanceClock(_ seconds: Double) {
        queue.sync {
            guard let frame = mix.previous else { return }
            mix.update(frame, clock: (mix.timestamp ?? 0) + seconds)
        }
    }

    func inventory() -> (voices: Int, pending: Int, ranges: Int, bed: Float, tension: Float) {
        queue.sync {
            (mix.voices.count, mix.pending.count, mix.handled.rangeView.count,
             mix.beds[.rain]?.level ?? 0, mix.tension)
        }
    }

    func count(_ cue: SoundCue) -> Int { queue.sync { mix.counts[cue, default: 0] } }

    func updateCPU() -> [Double] { queue.sync { mix.cpu } }

    func diagnostics() -> (Float, Set<SoundCue>, Int, Int, Int) {
        queue.sync { (mix.seam, mix.played, mix.steals, mix.beds.count, mix.sounds.values.reduce(0) { $0 + $1.count }) }
    }
    #endif
}
