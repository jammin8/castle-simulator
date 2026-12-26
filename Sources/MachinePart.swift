import SceneKit

final class MachinePart: ScenePart {
    private struct Hold {
        var company: Int
        var section: Int?
        var spent = false
    }

    private struct Shade {
        var wish: MachineWish
        var fade = 0.0
        var lost: Double?
    }

    private(set) static var hitches: [[MachineHitch]] = []
    private(set) static var strikes: [Strike] = []
    static var trolls: [Int: Double] = [:]
    static var grips: [Int: [SIMD3<Float>]] = [:]

    private let troupe: MachineTroupe
    private var view: MachineView?
    private let loose = SCNNode()
    private var holds: [Int: Hold] = [:]
    private var ready: [Int: (at: Double, reload: Double)] = [:]
    private var aims: [Int: SIMD3<Double>] = [:]
    private var last = -1.0
    private var shades: [Int: Shade] = [:]
    static let leaving = 2.5
    private var warm = 0

    required init(_ host: PartHost) {
        let ground = host.ground
        troupe = MachineTroupe(ground: { Double(ground(Float($0), Float($1))) })
        super.init(host)
    }

    override func prepare() {
        let made = MachineView(root: loose, roles: troupe.roles)
        made.ground = host.ground
        view = made
    }

    override func attach() {
        host.scene.rootNode.addChildNode(loose)
        warm = 4
    }

    override func reset(_ m: Moment) {
        troupe.reset()
        view?.reset()
        holds = [:]
        ready = [:]
        aims = [:]
        shades = [:]
        last = -1
        MachinePart.hitches = []
        MachinePart.strikes = []
        MachinePart.trolls = [:]
        MachinePart.grips = [:]
    }

    override func update(_ m: Moment) {
        guard let view else { return }
        if warm > 0 {
            warm -= 1
            view.rehearse(warm > 0 ? m.eye + m.forward * 40 - SIMD3(0, 14, 0) : nil)
            if warm > 0 { return }
        }
        if last >= 0 && m.stage.time < last - 0.5 { reset(m) }
        let dt = last < 0 ? 0 : max(0, m.stage.time - last)
        last = m.stage.time
        let wishes = remembered(engines(m), m) + companies(m)
        let throwing = m.stage.shells.filter { troupe.roles.indices.contains($0.engine) && $0.engine < 4 }.map { s -> MachineThrow in
            let key = Int((s.lands * 60).rounded()) &* 8 &+ s.engine
            let start = ready[s.engine].map { $0.at - $0.reload } ?? s.lands - 2
            return MachineThrow(id: key, slot: s.engine, target: SIMD3(s.x, s.y, s.z), loosed: min(m.stage.time, max(start, s.lands - 12)), lands: s.lands, speed: m.siege?.tuning.shellSpeed)
        }
        troupe.trolls = MachinePart.trolls
        view.grips = MachinePart.grips
        let sky = m.sky
        troupe.update(wishes, throwing, time: m.stage.time, dt: dt, air: Air.shared.state, wet: min(1, max(sky.wetness, sky.rain)))
        MachinePart.hitches = troupe.frame.hitches
        MachinePart.strikes = troupe.takeStrikes()
        let tall = Float(max(1, host.viewport().height)), fov = Float(host.eye.camera?.fieldOfView ?? 48) * .pi / 180
        let focal = tall / (2 * tan(fov / 2)) * (0.55 + 0.45 * m.quality), eye = m.eye
        view.pixels = { at, radius in focal / max(0.3, simd_distance(eye, at) - radius) }
        view.update(troupe.frame, time: m.stage.time)
    }

    private func remembered(_ wishes: [MachineWish], _ m: Moment) -> [MachineWish] {
        var out: [MachineWish] = []
        for w in wishes {
            var w = w
            let fade = Sight.shared.trace(engine: w.slot)?.fade ?? 0, old = shades[w.slot]
            if fade > 0 {
                w.moving = false
                w.hands = 0.3
            } else if let old, old.fade > 0 || old.lost != nil, hypot(old.wish.x - w.x, old.wish.z - w.z) > 1 {
                w.jump = true
            }
            shades[w.slot] = Shade(wish: w, fade: fade)
            out.append(w)
        }
        for (slot, s) in shades.sorted(by: { $0.key < $1.key }) where !wishes.contains(where: { $0.slot == slot }) {
            let lost = s.lost ?? m.time
            guard s.fade > 0, m.time - lost <= MachinePart.leaving, m.time >= lost else {
                shades[slot] = nil
                view?.pale(slot, 0, left: 1)
                continue
            }
            shades[slot]!.lost = lost
            var w = s.wish
            w.jump = false
            out.append(w)
        }
        for (slot, s) in shades { view?.pale(slot, Float(s.fade), left: Float(s.lost.map { 1 - min(1, (m.time - $0) / MachinePart.leaving) } ?? 1)) }
        return out
    }

    private func engines(_ m: Moment) -> [MachineWish] {
        m.stage.engines.compactMap { e in
            guard e.id < 4, troupe.roles[e.id].attacker == e.attacker else { return nil }
            if ready[e.id]?.at != e.ready {
                ready[e.id] = (e.ready, max(12, e.ready - m.stage.time))
            }
            if let s = m.stage.shells.last(where: { $0.engine == e.id }) { aims[e.id] = SIMD3(s.x, s.y, s.z) }
            var aim = aims[e.id]
            if aim == nil || !e.route.isEmpty {
                let near = MachineMap.sections.min { hypot($0.x - e.at.x, $0.z - e.at.z) < hypot($1.x - e.at.x, $1.z - e.at.z) }
                aim = e.attacker ? near.map { SIMD3($0.x, $0.base + 4, $0.z) } : SIMD3(e.at.x * 2, 0, 40)
            }
            return MachineWish(slot: e.id, x: e.at.x, z: e.at.z, health: e.health, hands: max(0.3, e.health), moving: !e.route.isEmpty, ready: e.ready, reload: ready[e.id]?.reload ?? 50, aim: aim)
        }
    }

    private func companies(_ m: Moment) -> [MachineWish] {
        let figures = m.stage.figures
        let crews = figures.filter { $0.attacker && $0.kind == 2 && !$0.gone && $0.hp > 0 && $0.inside == nil && !$0.routed }
        func geared(_ id: Int) -> Bool { m.siege.map { $0.night.companies.indices.contains(id) ? $0.night.companies[id].gear : false } ?? true }
        var taken = Set(holds.values.map(\.company))
        var out: [MachineWish] = []
        for slot in 4..<troupe.roles.count {
            let ram = troupe.roles[slot].kind == .coveredRam
            if holds[slot].map({ h in !h.spent && !crews.contains { $0.id == h.company } }) ?? true {
                let old = holds[slot] != nil && troupe.frame.all.indices.contains(slot) ? troupe.frame.all[slot] : nil
                let fit = crews.filter { c in
                    guard !taken.contains(c.id), geared(c.id) else { return false }
                    return old.map { hypot($0.x - c.x, $0.z - c.z) < 40 } ?? true
                }
                if let next = fit.first(where: { ram ? $0.job == .ram : $0.job == .sap }) ?? fit.first {
                    holds[slot] = Hold(company: next.id)
                    taken.insert(next.id)
                }
            }
            guard var hold = holds[slot] else { continue }
            defer { holds[slot] = hold }
            guard let c = figures.first(where: { $0.id == hold.company }) else { continue }
            let here = troupe.frame.all.indices.contains(slot) ? troupe.frame.all[slot] : nil
            let steady = crews.contains { $0.id == c.id }
            var wish = MachineWish(slot: slot, x: c.x, z: c.z, hands: steady ? min(1, 0.35 + c.hp) : 0.2)
            wish.health = 1
            wish.shown = c.known
            let outside = Siege.ring(Site.Spot(c.x, c.z)) == 0
            let follows = steady && outside && ![.storm, .scale, .flee, .garrison].contains(c.job)
            if c.job == .flee && outside { wish.halt = true }
            else if !follows, let here, here.x != 0 || here.z != 0 { wish.x = here.x; wish.z = here.z }
            if ram {
                let g = Site.gates[Machines.ramGate]
                let near = here.map { hypot($0.x - g.at.x, $0.z - g.at.z) < 34 } ?? false
                let ours = c.job == .ram && hypot(c.x - g.at.x, c.z - g.at.z) < 16
                if near || ours {
                    let shared = holds.contains { $0.key < slot && $0.key < 6 && !$0.value.spent && troupe.frame.all.indices.contains($0.key) && troupe.frame.all[$0.key].gate == nil && hypot(troupe.frame.all[$0.key].x - g.at.x, troupe.frame.all[$0.key].z - g.at.z) < 12 }
                    wish.gate = g.id
                    wish.working = ours && m.stage.gates[g.id] > 0 && !shared
                } else if let here, here.x != 0 || here.z != 0, Site.gates.contains(where: { $0.id != g.id && hypot($0.at.x - c.x, $0.at.z - c.z) < 18 }) {
                    wish.x = here.x
                    wish.z = here.z
                }
            } else {
                if c.job == .sap, let s = Siege.sections.min(by: { hypot($0.at.x - c.x, $0.at.z - c.z) < hypot($1.at.x - c.x, $1.at.z - c.z) }), hypot(s.at.x - c.x, s.at.z - c.z) < 9 {
                    wish.working = true
                    if m.stage.sections[s.id] > 0 { hold.section = s.id }
                    wish.aim = SIMD3(s.at.x, 0, s.at.z)
                }
                if let s = hold.section, !hold.spent, m.stage.sections[s] <= 0, let here, here.loaded, hypot(Siege.sections[s].at.x - here.x, Siege.sections[s].at.z - here.z) < 9 { hold.spent = true }
                wish.blown = hold.spent
            }
            out.append(wish)
        }
        return out
    }
}
