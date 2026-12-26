import SceneKit
import simd

final class FlyerPart: ScenePart {
    static var source: ((Moment) -> [Beasts.Pose])? { didSet { if source != nil { current?.fetch() } } }
    private(set) static weak var current: FlyerPart?

    private struct Track {
        var act = FlyerAct.glide
        var since = 0.0
        var soot = 0.0
        var scars: [(from: SIMD3<Double>, mine: FlyerWound)] = []
    }

    private var view: FlyerView?
    private var tracks: [Int: Track] = [:]
    private var last: Double?
    private var ready = false
    private var asked = false

    override func prepare() {
        guard FlyerPart.source != nil else { return }
        load()
        ready = true
    }

    private func load() {
        FlyerView.prepare()
        for look in FlyerView.looks() { Warmup.also(look.shape, look.shape.materials, shadow: look.shadow) }
    }

    private func fetch() {
        guard !asked, !ready else { return }
        asked = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.load()
            DispatchQueue.main.async { self?.ready = true }
        }
    }

    override func attach() {
        let v = FlyerView(root: host.scene.rootNode)
        v.ground = host.ground
        view = v
        FlyerPart.current = self
        if FlyerPart.source != nil { fetch() }
    }

    override func reset(_ m: Moment) {
        view?.reset()
        tracks = [:]
        last = nil
    }

    func mouth(_ id: Int) -> simd_float4x4? { view?.mouth(id) }
    func anchor(_ id: Int, place: SIMD3<Float>) -> SIMD3<Float>? { view?.anchor(id, place: place) }

    override func update(_ m: Moment) {
        guard let view, let source = FlyerPart.source else { return }
        guard ready else { fetch(); return }
        if let last, m.time < last - 0.001 || m.time > last + 3 { view.reset(); tracks = [:] }
        let dt = min(0.1, max(0, m.time - (last ?? m.time)))
        last = m.time
        var kept: [Int: Track] = [:], out: [FlyerPose] = []
        for p in source(m) {
            guard let kind = FlyerPart.kind(p.kind), p.act != .away, p.act != .gone else { continue }
            var t = tracks[p.id] ?? Track(act: FlyerPart.act(p), since: m.time - p.actTime)
            out.append(convert(p, kind, &t, m, dt))
            kept[p.id] = t
        }
        tracks = kept
        view.update(out, time: m.time, view: DetailView(cameraNode: host.eye, drawableSize: host.viewport(), detailBias: 1, quality: m.quality))
    }

    private func convert(_ b: Beasts.Pose, _ kind: FlyerKind, _ t: inout Track, _ m: Moment, _ dt: Double) -> FlyerPose {
        let act = FlyerPart.act(b)
        if act != t.act { t.act = act; t.since = m.time }
        let burning = b.alight > 0.05
        t.soot += ((burning ? 1 : 0) - t.soot) * (1 - exp(-dt * (burning ? 0.25 : 0.01)))
        let half = simd_quatd(angle: .pi, axis: SIMD3(0, 1, 0))
        let q = simd_quatd(vector: b.orientation) * half
        let lift = b.touch * (Double(FlyerView.standHeight(kind)) - Beasts.frames[b.kind.rawValue].belly)
        let place = b.position + SIMD3(0, lift, 0)
        var p = FlyerPose(id: b.id, kind: kind, position: SIMD3<Float>(place), orientation: simd_quatf(vector: SIMD4<Float>(q.vector)))
        p.velocity = SIMD3<Float>(b.velocity)
        p.act = act
        p.actTime = Float(m.time - t.since)
        p.phase = Float(b.wingPhase)
        p.effort = Float(b.flapStrength)
        p.load = Float(b.wingLoad)
        p.jaw = Float(b.jaw)
        p.fire = Float(b.breath)
        p.wingLeft = Float(1 - b.leftWing)
        p.wingRight = Float(1 - b.rightWing)
        p.health = Float(b.health)
        p.wet = Float(min(1, 0.25 + m.sky.wetness * 0.75))
        p.soot = Float(t.soot)
        p.visible = b.visible
        p.floor = Float(b.ground)
        t.scars.removeAll { old in !b.hits.contains { $0.place == old.from } }
        for h in b.hits where !t.scars.contains(where: { $0.from == h.place }) {
            let at = FlyerView.skin(kind, near: SIMD3(Float(-h.place.x), Float(h.place.y), Float(-h.place.z)))
            t.scars.append((h.place, FlyerWound(place: at, size: FlyerView.standHeight(kind) * (0.05 + 0.12 * Float(h.size)))))
        }
        p.wounds = t.scars.map(\.mine)
        if let aim = b.aim, b.breath > 0.02 || act == .strike || act == .dive {
            p.aim = SIMD3<Float>(aim)
        } else {
            let gaze = SIMD3(sin(b.headYaw) * cos(b.headPitch), sin(b.headPitch), cos(b.headYaw) * cos(b.headPitch))
            p.aim = SIMD3<Float>(place + q.act(gaze) * 60)
        }
        return p
    }

    private static func kind(_ k: Beasts.Kind) -> FlyerKind? {
        switch k {
        case .dragon: .dragon
        case .herald: .herald
        case .eagle: .eagle
        default: nil
        }
    }

    private static func act(_ p: Beasts.Pose) -> FlyerAct {
        if p.breath > 0.3 { return .breathe }
        switch p.act {
        case .asleep, .perched, .idle, .load: return .perch
        case .downed: return p.gaitSpeed > 0.02 ? .walk : .perch
        case .walk, .push, .batter, .hurl, .maul, .tear, .panic, .run: return .walk
        case .launch: return .launch
        case .cruise, .soar, .scout, .climb:
            if p.carrying > 0 { return .carry }
            return p.flapStrength > 0.12 || p.act == .climb ? .flap : .glide
        case .dive: return .dive
        case .pass, .duel: return .strike
        case .landing: return .flare
        case .fall: return .fall
        case .dead: return .dead
        case .away, .gone: return .glide
        }
    }
}
