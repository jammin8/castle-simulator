import SceneKit

final class EscaladePart: ScenePart {
    private struct Row {
        var ladder: Siege.Ladder
        var face: Escalade.Face
        var health = 1.0
        var struck = -100.0
        var end = Escalade.Phase.idle
        var ended = 0.0
        var past = false
        var reach: Double { (face.lanes?.map(abs).max() ?? 1.47) + 0.93 }
        var over = false
        var climbers = 0.0
    }

    private struct Line {
        var wall: Int
        var along: Double
        var side: Double
        var used: Double
        var top: SIMD3<Float>
        var low: SIMD3<Float>
        var out: SIMD3<Float>
    }

    static let inset = 0.3
    static var remembered: ((Int) -> Bool)?
    static let lineRoom = 48
    static let room = 10

    private let holder = SCNNode()
    private var view: EscaladeView?
    private var rows: [Row] = []
    private var lines: [Line] = []
    private let cords = SCNNode()
    private let hemp = SCNMaterial()
    private var warm = 0
    private var clock = 0.0
    private var beat = 0
    private var walls: [Double] = []
    private var fallen: [Int: Double] = [:]

    override func prepare() {
        let ground = host.ground
        EscaladeView.land = { ground($0, $1) }
        hemp.lightingModel = .physicallyBased
        hemp.diffuse.contents = NSColor(srgbRed: 0.36, green: 0.30, blue: 0.22, alpha: 1)
        hemp.roughness.contents = 0.92
        hemp.metalness.contents = 0.0
        FlameField.shared.adopt(hemp)
        cords.name = "Escalade climbing ropes"
        holder.addChildNode(cords)
        view = EscaladeView(root: holder, capacity: EscaladePart.room, staffed: false)
    }

    override func attach() {
        host.scene.rootNode.addChildNode(holder)
        warm = 4
    }

    override func reset(_ m: Moment) {
        rows = []
        lines = []
        cords.geometry = nil
        walls = m.stage.sections
        fallen = [:]
        clock = m.time
        view?.reset()
    }

    override func update(_ m: Moment) {
        guard let view else { return }
        if warm > 0 {
            warm -= 1
            view.rehearse(warm > 0 ? m.eye + m.forward * 30 - SIMD3(0, 12, 0) : nil, fading: warm == 2)
            if warm > 0 { return }
        }
        if m.time < clock { reset(m) }
        let from = clock
        clock = m.time
        follow(m)
        beat += 1
        if beat % 8 == 0 {
            count(m)
            tie(m)
        }
        let fov = Double(host.eye.camera?.fieldOfView ?? 50) * .pi / 180
        let focal = Float(host.viewport().height / 2 / tan(fov / 2))
        let works = rows.map { work($0, m.time) }
        let look = EscaladeEye(spot: m.eye, focal: focal, bias: 0.6 + 0.4 * m.quality)
        let slices = min(5, max(1, Int(((m.time - from) / 0.1).rounded(.up))))
        for r in rows { view.pale(r.ladder.id + 1, Float(Sight.shared.trace(ladder: r.ladder.id)?.fade ?? 0)) }
        for k in 1...slices { view.update(works, rain: min(1, m.sky.wetness), time: from + (m.time - from) * Double(k) / Double(slices), eye: look) }
    }

    private func follow(_ m: Moment) {
        if walls.count == m.stage.sections.count {
            for i in walls.indices where walls[i] > 0 && m.stage.sections[i] <= 0 { fallen[i] = m.time }
        }
        walls = m.stage.sections
        for l in m.stage.ladders {
            if let i = rows.firstIndex(where: { $0.ladder.id == l.id }) {
                if l.health < rows[i].health - 1e-6 { rows[i].struck = m.time }
                rows[i].health = l.health
                rows[i].ladder = l
                rows[i].past = EscaladePart.remembered?(l.id) ?? false
            } else {
                rows.append(Row(ladder: l, face: face(l), health: l.health))
            }
        }
        for i in rows.indices where rows[i].end == .idle && !m.stage.ladders.contains(where: { $0.id == rows[i].ladder.id }) {
            let l = rows[i].ladder
            if rows[i].past {
                view?.dissolve(l.id + 1)
                rows[i].over = true
                continue
            }
            let breached = Siege.sections.contains { $0.wall == l.wall && m.time - (fallen[$0.id] ?? -100) < 1.5 && hypot($0.at.x - l.at.x, $0.at.z - l.at.z) < 6.5 }
            rows[i].end = breached ? .wrecked : m.time - rows[i].struck < 3 ? .toppling : .withdrawing
            rows[i].ended = m.time
        }
        rows.removeAll { $0.over || $0.end != .idle && m.time - $0.ended > ($0.end == .withdrawing ? 14 : 7) }
    }

    private func count(_ m: Moment) {
        guard !rows.isEmpty else { return }
        for i in rows.indices { rows[i].climbers = 0 }
        for s in m.soldiers where s.action == 17 && s.flags & 1040 == 16 {
            for i in rows.indices {
                let p = rows[i].face.local(Double(s.x), Double(s.z))
                if abs(p.s) < rows[i].reach && p.d > 0 && p.d < rows[i].face.foot + 1.5 { rows[i].climbers += 1 }
            }
        }
    }

    private func tie(_ m: Moment) {
        let before = lines.count
        lines.removeAll { m.time - $0.used > 25 || m.time < $0.used }
        var changed = lines.count != before
        for s in m.soldiers where s.flags & 1024 != 0 && s.action == 17 {
            var best: (wall: Int, leg: Site.Leg, along: Double, off: Double, far: Double)?
            let at = Site.Spot(Double(s.x), Double(s.z))
            for w in Site.walls {
                let f = Site.course.foot(at, on: w.id)
                guard f.gap < w.thickness / 2 + 1.2, f.gap < best?.far ?? 99, f.run > 0, f.run < Site.course.lengths[w.id] else { continue }
                best = (w.id, Site.course.legs[f.leg], f.run, f.offset, f.gap)
            }
            guard let best else { continue }
            let side = best.off < 0 ? -1.0 : 1.0
            if let i = lines.firstIndex(where: { $0.wall == best.wall && $0.side == side && abs($0.along - best.along) < 0.35 }) {
                lines[i].used = m.time
                continue
            }
            guard lines.count < EscaladePart.lineRoom else { continue }
            let w = Site.walls[best.wall], p = Escalade.point(w, best.along), n = best.leg.out, half = w.thickness / 2
            func spot(_ d: Double, _ y: Double) -> SIMD3<Float> { SIMD3(Float(p.x + n.x * d * side), Float(y), Float(p.z + n.z * d * side)) }
            let foot = spot(half + 0.42, 0)
            let top = spot(half + 0.05, Stage.deck(w.id, p.x, p.z) + (side > 0 ? 0.8 : 0.05))
            let low = SIMD3(foot.x, host.ground(foot.x, foot.z) + 0.03, foot.z)
            guard top.y > low.y + 1 else { continue }
            lines.append(Line(wall: best.wall, along: best.along, side: side, used: m.time, top: top, low: low, out: SIMD3(Float(n.x * side), 0, Float(n.z * side))))
            changed = true
        }
        if changed { weave() }
    }

    private func weave() {
        guard !lines.isEmpty else {
            cords.geometry = nil
            return
        }
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], indices: [Int32] = []
        func tube(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ r: Float, _ q: Float) {
            let way = simd_normalize(b - a), x = simd_normalize(simd_cross(way, abs(way.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), z = simd_cross(way, x)
            let first = Int32(points.count)
            for k in 0..<6 {
                let t = Float(k) * .pi / 3, n = x * cos(t) + z * sin(t)
                points += [SCNVector3(a + n * r), SCNVector3(b + n * q)]
                normals += [SCNVector3(n), SCNVector3(n)]
                let i = first + Int32(k) * 2, j = first + Int32((k + 1) % 6) * 2
                indices += [i, j, i + 1, j, j + 1, i + 1]
            }
        }
        for l in lines {
            let across = simd_cross(SIMD3<Float>(0, 1, 0), l.out), steps = 8
            var last = l.top
            for k in 1...steps {
                let t = Float(k) / Float(steps)
                let next = l.top + (l.low - l.top) * t + (l.out * -0.05 + across * 0.05 * sin(Float(l.along) * 7 + t * 5)) * sin(t * .pi)
                tube(last, next, 0.017, 0.017)
                last = next
            }
            tube(last, last + across * 0.5 + l.out * 0.3, 0.017, 0.015)
            for k in stride(from: Float(0.06), to: 1, by: 0.075) {
                let c = l.top + (l.low - l.top) * k + (l.out * -0.05 + across * 0.05 * sin(Float(l.along) * 7 + k * 5)) * sin(k * .pi)
                tube(c - SIMD3(0, 0.03, 0), c + SIMD3(0, 0.03, 0), 0.034, 0.03)
            }
            for s: Float in [-1, 0, 1] {
                let bend = l.top - l.out * 0.22 + across * s * 0.13 + SIMD3(0, 0.08, 0)
                tube(l.top - SIMD3(0, 0.1, 0), bend, 0.014, 0.013)
                tube(bend, bend - l.out * 0.08 - SIMD3(0, 0.16, 0), 0.013, 0.005)
            }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        g.materials = [hemp]
        cords.geometry = g
    }

    private func work(_ r: Row, _ time: Double) -> Escalade.Work {
        let raised = min(1, max(0, r.ladder.raised))
        let phase = r.end != .idle ? r.end : raised >= 1 ? .standing : raised < 0.25 ? .preparing : .raising
        return .drawn(id: r.ladder.id + 1, face: r.face, phase: phase, prepared: min(1, raised / 0.25), progress: max(0, (raised - 0.25) / 0.75),
                      climbers: min(4, r.climbers * 0.3), shove: r.end == .idle && raised >= 1 && time - r.struck < 1.5 ? 1 : 0)
    }

    private func face(_ l: Siege.Ladder) -> Escalade.Face {
        let w = Site.walls[l.wall], f = Site.course.foot(l.at, on: l.wall), n = Site.course.legs[f.leg].out, half = w.thickness / 2
        let out = half + 0.55 + w.height * 0.26 - EscaladePart.inset
        let ground = Double(host.ground(Float(l.at.x + n.x * out), Float(l.at.z + n.z * out)))
        let along = Site.course.legs[f.leg].along, turn = along.x * n.z - along.z * n.x < 0 ? -1.0 : 1.0
        let row = Escalade.lanes(wall: l.wall, at: l.at), lanes = turn < 0 ? row.reversed() : row
        let crest = max(ground + 3, Stage.deck(l.wall, l.at.x, l.at.z) + Escalade.parapet)
        return Escalade.Face(wall: l.wall, along: f.run, x: l.at.x, z: l.at.z, nx: n.x, nz: n.z, half: half,
                             crest: crest, ground: ground, foot: out - 0.15, grade: 0, run: 0, road: false, lanes: lanes.map { $0.shift * turn }, feet: lanes.map { $0.foot * turn })
    }
}
