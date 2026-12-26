import Foundation
import SceneKit
import simd

final class HeroPart: ScenePart {
    private struct Post {
        var home = -1
        var at = SIMD3<Float>.zero
        var heading: Float = 0
        var goal = SIMD3<Float>.zero
        var face: Float = 0
        var going = false
        var placed = false
        var act = 0
        var actedAt = 0.0
        var until = 0.0
        var nextSign = 0.0
        var nextBlow = 0.0
        var health = 1.0
        var foe: SIMD2<Float>?
        var fallen = false
        var perched = false
    }

    private let root = SCNNode()
    private var view: HeroView?
    private var posts = [Post](repeating: Post(), count: 8)
    private var clock = 100.0
    private var wall = 0.0
    private var turn = 0
    static var tent: General.Order?
    private(set) static var now = 100.0
    private static let blow = [1.5, 1.6, 1.5, 1.7, 1.9, 1.8, 1.7, 1.3]

    override func prepare() {
        let made = HeroView(root: root)
        made.ground = host.ground
        view = made
    }

    override func attach() {
        host.scene.rootNode.addChildNode(root)
        for look in view?.looks() ?? [] { Warmup.also(look.shape, [look.material], shadow: look.shadow) }
    }

    override func reset(_ m: Moment) {
        for i in posts.indices {
            posts[i] = Post()
            posts[i].nextSign = clock + 6 + Double(i) * 3.7
        }
        view?.reset()
        HeroPart.tent = nil
        HeroPart.now = clock
        wall = 0
    }

    override func update(_ m: Moment) {
        guard let view, let siege = m.siege else { return }
        let gap = wall > 0 ? min(0.1, max(0, m.wall - wall)) : 1 / 60
        wall = m.wall
        let dt = m.dt > 0 && !m.paused ? gap : 0
        clock += dt
        let size = host.viewport()
        view.quality = Double(m.quality)
        view.lens(host.eye, width: Double(size.width), height: Double(size.height), wall: m.wall)
        let night = siege.night
        turn = (turn + 1) % 32
        HeroPart.now = clock
        view.command(HeroPart.tent, time: clock)
        for captain in night.captains where posts.indices.contains(captain.id) { step(captain, night, m, dt) }
    }

    private func step(_ captain: Siege.Captain, _ night: Siege.Night, _ m: Moment, _ dt: Double) {
        guard let view else { return }
        let id = captain.id
        var p = posts[id]
        defer { posts[id] = p }
        if !p.fallen {
            if !captain.alive {
                p.fallen = true
                p.act = 5
                p.actedAt = clock
                p.going = false
                if !p.placed { return }
            } else if p.home < 0 || turn == id * 4 || !usable(p.home, m) {
                p.home = choose(captain.wing, p.home, night, m)
            }
        }
        guard p.fallen || p.home >= 0 else {
            p.placed = false
            view.hide(id)
            return
        }
        if !p.fallen {
            let f = m.stage.figures[p.home]
            if !p.placed || turn % 8 == id % 8 { aim(&p, f, id, m) }
            let away = SIMD2(p.goal.x - p.at.x, p.goal.z - p.at.z), far = simd_length(away)
            let sight = simd_dot(p.at - m.eye, m.forward) < -3 || simd_distance(p.at, m.eye) > 140
            if !p.placed || (far > 22 && sight) || far > 90 {
                p.at = p.goal
                p.heading = p.face
                p.placed = true
                p.going = false
                view.hide(id)
            }
            if far > (p.going ? 0.25 : 1.3) { p.going = true } else { p.going = false }
            if clock >= p.until { p.act = 0 }
            if p.act == 3 && far > 5 { p.act = 0 }
            let busy = p.act == 2 || p.act == 3 || p.act == 4
            if p.going && !busy && dt > 0 {
                let pace: Float = far > 5 ? 2.1 : (far > 2 ? 1.2 : 0.7)
                let move = min(far, pace * Float(dt))
                p.at += SIMD3(away.x, 0, away.y) / max(far, 1e-4) * move
                p.heading = atan2(away.y, away.x)
            } else if let foe = p.foe {
                p.heading = atan2(foe.y - p.at.z, foe.x - p.at.x)
            } else if !p.going { p.heading = p.face }
            p.perched = f.onWall != nil
            p.at.y = p.perched ? Float(f.y) : host.ground(p.at.x, p.at.z)
            react(&p, captain, f, m)
        } else if !p.perched { p.at.y = host.ground(p.at.x, p.at.z) }
        view.perch(id, p.perched)
        let acting = p.act == 0 && p.going ? 1 : p.act
        view.pose(id, x: Double(p.at.x), y: Double(p.at.y), z: Double(p.at.z), heading: Double(p.heading), acting: acting,
                  actedAt: acting > 1 ? p.actedAt : 0, hp: p.fallen ? 0 : captain.health, moving: acting == 1, time: clock)
    }

    private func usable(_ home: Int, _ m: Moment) -> Bool {
        m.stage.figures.indices.contains(home) && m.stage.figures[home].shown
    }

    private func choose(_ wing: Int, _ home: Int, _ night: Siege.Night, _ m: Moment) -> Int {
        var best = -1, score = 0.0
        for c in night.companies where c.wing == wing && usable(c.id, m) {
            let f = m.stage.figures[c.id]
            let worth = f.hp * (0.4 + f.cohesion) * (f.routed ? 0.2 : 1) * (f.foothold > 0 ? 0.5 : 1) * (c.id == home ? 1.5 : 1)
            if worth > score { score = worth; best = c.id }
        }
        return best
    }

    static func inward(_ spot: SIMD2<Float>, on wall: Int, course: Site.Course = Site.course) -> Float {
        course.measure(Site.Spot(Double(spot.x), Double(spot.y)), on: wall).run > course.lengths[wall] / 2 ? -1 : 1
    }

    static func slide(_ spot: SIMD2<Float>, _ far: Float, on wall: Int, course: Site.Course = Site.course) -> SIMD2<Float> {
        let m = course.measure(Site.Spot(Double(spot.x), Double(spot.y)), on: wall)
        let to = course.place(m.run + Double(far), m.offset, on: wall)
        return SIMD2(Float(to.x), Float(to.z))
    }

    private func aim(_ p: inout Post, _ f: Stage.Figure, _ id: Int, _ m: Moment) {
        let along = SIMD2(Float(sin(f.heading)), Float(cos(f.heading))), side = SIMD2(-along.y, along.x) * (id % 2 == 0 ? 1 : -1)
        var spot = SIMD2(Float(f.x), Float(f.z)), found = false, close: Float = 1.5
        p.foe = nil
        for s in m.soldiers {
            if Int(s.company) == f.id && s.role == Crowd.Role.officer.rawValue && !found {
                spot = SIMD2(s.x, s.z)
                found = true
            }
            guard f.fighting, p.placed, m.stage.figures.indices.contains(Int(s.company)), m.stage.figures[Int(s.company)].attacker != f.attacker else { continue }
            let d = simd_length(SIMD2(s.x - p.at.x, s.z - p.at.z))
            if d < close && abs(s.y - p.at.y) < 1 { close = d; p.foe = SIMD2(s.x, s.z) }
        }
        let way = f.onWall.map { HeroPart.inward(spot, on: $0) } ?? 1
        if let wall = f.onWall, !found {
            spot = HeroPart.slide(spot, 1.2 * way, on: wall)
        } else if f.onWall == nil {
            spot += found ? side * 0.9 - along * 0.8 : side * 1.6 - along * 5
        }
        for (i, other) in posts.enumerated() where i < id && other.placed && (f.onWall != nil) == other.perched {
            let gap = spot - SIMD2(other.goal.x, other.goal.z), near = simd_length(gap)
            guard near < 1.6 else { continue }
            if let wall = f.onWall {
                spot = HeroPart.slide(spot, (1.7 - near) * way, on: wall)
            } else { spot += (near > 0.05 ? gap / near : side) * (1.7 - near) }
        }
        p.goal = SIMD3(spot.x, 0, spot.y)
        p.face = atan2(along.y, along.x)
    }

    private func react(_ p: inout Post, _ captain: Siege.Captain, _ f: Stage.Figure, _ m: Moment) {
        let id = captain.id
        func begin(_ act: Int, _ length: Double) {
            p.act = act
            p.actedAt = clock
            p.until = clock + length
        }
        if captain.health < p.health - 0.03 && p.act != 4 { begin(4, 0.8) }
        p.health = captain.health
        guard p.act == 0 else { return }
        if p.foe != nil && clock > p.nextBlow {
            begin(2, HeroPart.blow[id])
            p.nextBlow = clock + HeroPart.blow[id] + 1.6 + 0.4 * Double((id * 7 + Int(clock)) % 5)
            return
        }
        guard p.foe == nil, !p.going, clock > p.nextSign else { return }
        let called = m.news.contains { e in
            guard e.side == captain.attacker else { return false }
            return (e.kind == .rally || e.kind == .arrival || e.kind == .break) && m.stage.figures.indices.contains(e.unit) && m.siege!.night.companies[e.unit].wing == captain.wing
        }
        if called || (f.fighting && clock > p.nextSign + 45) {
            begin(3, 2.8)
            p.nextSign = clock + 14 + Double((id * 5 + Int(clock)) % 9)
        }
    }
}
