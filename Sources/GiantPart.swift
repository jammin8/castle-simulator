import SceneKit
import simd

final class GiantPart: ScenePart {
    static var beasts: (Moment) -> [Beasts.Pose] = { _ in [] }
    static var heard: ([GiantCue], [GiantFuel]) -> Void = { _, _ in }

    private struct Mind {
        var act = GiantAct.walk
        var progress: Float = 0
        var health: Float = 1
        var hurtFor: Float = 9
        var shown: Float = 0
        var push = SIMD2<Float>.zero
        var crowded = false
        var pose: GiantPose
    }

    private(set) static weak var live: GiantPart?
    private(set) var giants: Giants?
    private var minds: [Int: Mind] = [:]
    private var opening = true
    private var turn = 0
    private var clock: Double?

    static func kind(_ kind: Beasts.Kind, _ variant: Int) -> GiantKind? {
        switch kind {
        case .troll: return [GiantKind.hauler, .breaker, .quarrier, .elder][abs(variant) % 4]
        case .warden: return [GiantKind.oak, .yew, .pine][abs(variant) % 3]
        default: return nil
        }
    }

    override func prepare() { Giants.prepare() }

    override func attach() {
        giants = Giants(root: host.scene.rootNode, ground: host.ground)
        GiantPart.live = self
        for look in giants?.looks() ?? [] { Warmup.also(look.shape, [look.material], shadow: look.shadow) }
        giants?.wind = { p in
            let a = Air.shared.wind(x: p.x, y: p.y, z: p.z)
            return SIMD3(a.x, 0, a.y)
        }
    }

    override func reset(_ m: Moment) {
        giants?.reset()
        minds.removeAll()
        opening = true
    }

    override func update(_ m: Moment) {
        guard let giants else { return }
        turn += 1
        let dt = Float(max(0, m.dt))
        giants.wet = Float(min(1, m.sky.wetness))
        let real = Float(min(0.1, max(0, m.wall - (clock ?? m.wall))))
        clock = m.wall
        var poses: [GiantPose] = []
        for b in GiantPart.beasts(m) {
            guard b.visible, let kind = GiantPart.kind(b.kind, b.variant) else { continue }
            var mind = minds[b.id] ?? Mind(health: Float(b.health), pose: GiantPose(id: b.id, kind: kind, place: SIMD3(Float(b.position.x), Float(b.position.y), Float(b.position.z))))
            if minds[b.id] == nil, opening || dt <= 0 || b.actTime > 2 { mind.shown = 1 }
            if !kind.warden, opening || (turn + b.id) % 12 == 0 { mind.crowded = crowded(b, m) }
            read(b, kind, dt, &mind)
            minds[b.id] = mind
            poses.append(mind.pose)
        }
        opening = false
        if minds.count > poses.count {
            let live = Set(poses.map(\.id))
            minds = minds.filter { live.contains($0.key) }
        }
        giants.update(poses, dt: dt, camera: host.eye, size: host.viewport(), bias: 0.5 + 0.5 * m.quality, wall: real)
        let fresh = giants.take()
        let fuel = poses.filter { $0.char > 0.02 && $0.char < 0.98 }.flatMap { p in giants.fuel(p.id).map { GiantFuel(id: p.id, place: $0.place, radius: $0.radius, heat: 4 * p.char * (1 - p.char)) } }
        if !fresh.isEmpty || !fuel.isEmpty { GiantPart.heard(fresh, fuel) }
    }

    private func read(_ b: Beasts.Pose, _ kind: GiantKind, _ dt: Float, _ mind: inout Mind) {
        let health = Float(b.health), age = Float(b.actTime)
        if health < mind.health - 0.03 { mind.hurtFor = 0 }
        mind.health = health
        mind.hurtFor += dt
        mind.shown = min(1, mind.shown + dt / 1.2)
        var act = GiantAct.walk, progress: Float = 0
        switch b.act {
        case .push: act = .haul
        case .batter, .maul: act = .batter; progress = swing(b, 0.43, kind.warden ? 0.60 : 0.558)
        case .tear: act = .tear; progress = swing(b, 0.58, kind.warden ? 0.64 : 0.63)
        case .hurl: act = .hurl; progress = swing(b, 0.585, kind.warden ? 0.71 : 0.70)
        case .dead where b.petrify > 0.4: act = .harden; progress = min(1, Float(b.petrify))
        case .dead, .downed, .fall: act = .fall; progress = min(1, age / 4.5)
        default: break
        }
        if act == .walk && mind.hurtFor < 2.6 { act = .wounded; progress = mind.hurtFor / 2.6 }
        if act == .walk && kind.warden && b.alight > 0.05 { act = .burn; progress = min(1, age / 20) }
        var p = mind.pose
        let own = Float((b.id * 7 + 3) % 11) / 11, resting = kind.warden && b.act == .asleep
        var shove = GiantPart.shove(SIMD2(Float(b.position.x), Float(b.position.z)), kind.radius)
        if resting { shove += SIMD2(sin(own * 19), cos(own * 19)) * (1 + 2 * own) }
        p.phase = own
        let step = shove - mind.push, far = simd_length(step), most = opening || dt <= 0 ? far : 0.9 * dt
        mind.push += far > most ? step * (most / far) : step
        p.place = stand(b, mind.push)
        p.heading = Float(b.yaw) + (resting ? (own - 0.5) * 2.6 : 0)
        let gate = !kind.warden && hypot(b.position.x - 8, b.position.z + 98) < 7
        let tight: Float = mind.crowded || gate ? 1 : 0
        p.tuck += opening || dt <= 0 ? tight - p.tuck : max(-dt / 1.5, min(dt / 1.5, tight - p.tuck))
        let low: Float = gate ? 1 : 0
        p.stoop += opening || dt <= 0 ? low - p.stoop : max(-dt / 2, min(dt / 2, low - p.stoop))
        p.act = act
        p.progress = progress
        p.stone = Float(b.petrify)
        p.target = b.aim.map { SIMD3(Float($0.x), Float($0.y), Float($0.z)) }
        p.wounds = min(1, max(0, 1 - health))
        if kind.warden { p.char = max(p.char, min(1, Float(b.alight))) }
        let turn = Float(b.yaw + b.headYaw)
        p.gaze = p.place + SIMD3(-sin(turn) * 20, kind.height * 0.75 + 20 * Float(tan(b.headPitch)), -cos(turn) * 20)
        p.shown = mind.shown
        mind.pose = p
    }

    private func crowded(_ b: Beasts.Pose, _ m: Moment) -> Bool {
        let x = b.position.x, z = b.position.z, at = SIMD2(Float(x), Float(z))
        if Site.walls.contains(where: { Site.distance(Site.Spot(x, z), $0.from, $0.to) < $0.thickness / 2 + 3 }) { return true }
        if GiantPart.drums.contains(where: { simd_distance(at, SIMD2($0.x, $0.y)) < $0.z + 3 }) { return true }
        return m.soldiers.contains { abs($0.x - at.x) < 3 && abs($0.z - at.y) < 3 && $0.scale > 0 }
    }

    private static let drums: [SIMD3<Float>] = Site.towers.isEmpty ? old : Site.towers.map { SIMD3(Float($0.at.x), Float($0.at.z), Float($0.radius)) }
    private static let old: [SIMD3<Float>] = [-30, 0, 30].flatMap { [SIMD3($0 - 6.65, 0, 2.9), SIMD3($0 + 6.65, 0, 2.9)] } + [
        SIMD3(-15, 0, 2.92), SIMD3(15, 0, 2.92), SIMD3(-46, 0, 4.3), SIMD3(46, 0, 4.3), SIMD3(-5.3, -33.4, 2.75), SIMD3(5.3, -33.4, 2.75),
        SIMD3(-18.6, -37, 4.15), SIMD3(56.5, -3.5, 8.65), SIMD3(66.8, -36.5, 7.2), SIMD3(-31, -49, 5.1), SIMD3(49.6, -48.6, 6.05)
    ]

    static func shove(_ at: SIMD2<Float>, _ radius: Float) -> SIMD2<Float> {
        var out = SIMD2<Float>.zero
        for d in drums {
            let away = at + out - SIMD2(d.x, d.y), gap = simd_length(away), need = d.z + radius - gap
            guard need > 0 else { continue }
            out += (gap > 0.05 ? away / gap : SIMD2(0, d.y >= -10 ? 1 : -1)) * need
        }
        let long = simd_length(out)
        return long > radius ? out * (radius / long) : out
    }

    private func stand(_ b: Beasts.Pose, _ push: SIMD2<Float>) -> SIMD3<Float> {
        let x = Float(b.position.x) + push.x, y = Float(b.position.y), z = Float(b.position.z) + push.y
        let drawn = host.ground(x, z), plan = Float(Site.height(b.position.x, b.position.z))
        let raised = min(1, max(0, abs(y - plan) - 0.5))
        return SIMD3(x, drawn + (max(y, drawn) - drawn) * raised, z)
    }

    private func swing(_ b: Beasts.Pose, _ top: Float, _ hit: Float) -> Float {
        let age = Float(b.strikeAge), every = Float(b.strikeEvery)
        guard every > 0 else { return top }
        let back = min(1.6, every * 0.35), wind = min(3.4, every - back)
        if age < back { return hit + (1 - hit) * age / back }
        return min(top, max(0, top * (1 - (every - age) / wind)))
    }
}

struct GiantFuel: Sendable {
    var id: Int
    var place: SIMD3<Float>
    var radius: Float
    var heat: Float
}
