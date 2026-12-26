import Foundation

@main
struct EscaladeTests {
    typealias Troop = Escalade.Troop
    typealias Ground = Escalade.Ground
    typealias Face = Escalade.Face
    static var failures = 0
    static let front = Escalade.face(wall: 0, along: 44 - 15)!

    static func check(_ value: Bool, _ name: String) {
        print("\(value ? "ok  " : "FAIL") \(name)")
        if !value { failures += 1 }
    }

    static func foot(_ id: Int, _ f: Face = front, d: Double = 24, kind: Int = 0, light: Bool = false) -> Troop {
        let p = f.world(0, d)
        return Troop(id: id, attacker: true, kind: kind, x: p.x, z: p.z, hp: 1, light: light)
    }

    static func guarded(_ n: Int, _ f: Face = front) -> [Troop] {
        (0..<n).map { i in
            let p = f.world(3.6 * Double(i % 3) - 3, -9 - 4 * Double(i / 3))
            return Troop(id: 10 + i, attacker: false, kind: i % 2, x: p.x, z: p.z, hp: 1)
        }
    }

    final class Stage {
        var ground: Ground
        let e: Escalade
        let f: Face
        var id = 0
        init(_ troops: [Troop], _ f: Face = front, captains: Bool = false, tuning: EscaladeTuning = .night, seed: UInt64 = 1) {
            ground = Ground(troops: troops)
            self.f = f
            e = Escalade(tuning: tuning, seed: seed)
            for i in 0..<2 { e.captains[i].mayAct = captains; e.captains[i].mayStart = captains }
            run(0.1)
        }
        @discardableResult
        func raise(light: Bool? = nil) -> Bool {
            id = e.raise(wall: f.wall, along: f.along, light: light) ?? 0
            return id > 0
        }
        @discardableResult
        func roll() -> Bool {
            id = e.roll(wall: f.wall, along: f.along) ?? 0
            return id > 0
        }
        @discardableResult
        func run(_ seconds: Double, frame: Double = 1.0 / 60, until: () -> Bool = { false }) -> Double {
            var t = 0.0
            while t < seconds - 1e-9 && !until() {
                e.step(ground, dt: frame)
                for i in ground.troops.indices {
                    let u = ground.troops[i]
                    guard u.hp > 0 else { continue }
                    ground.troops[i].hp = max(0, u.hp - e.harm(id: u.id) * frame)
                    ground.troops[i].fatigue = min(1, max(0, u.fatigue + (e.toil(id: u.id) - 1.0 / 420) * frame))
                    if let goal = e.muster(u) {
                        let dx = goal.x - u.x, dz = goal.z - u.z, d = hypot(dx, dz)
                        let travel = min(d, 1.7 * e.pace(attacker: true, x: u.x, z: u.z) * frame)
                        if d > 0.01 { ground.troops[i].x += dx / d * travel; ground.troops[i].z += dz / d * travel }
                    }
                }
                t += frame
            }
            return t
        }
        var w: Escalade.Work { e.work(id) ?? e.works.last ?? Escalade.Work(face: f) }
        var phase: Escalade.Phase { e.work(id)?.phase ?? .idle }
        var held: Bool { !e.crossings.isEmpty }
    }

    static func place() {
        check(Site.faults().isEmpty, "site plan is sound")
        let spots = Escalade.spots
        for wall in Site.walls {
            let here = spots.filter { $0.wall == wall.id }
            guard wall.scalable else { check(here.isEmpty && Escalade.face(wall: wall.id, along: 8) == nil, "wall \(wall.id) cannot be scaled"); continue }
            let rise = here.map(\.rise)
            check(!here.isEmpty, "wall \(wall.id) \(wall.side): \(here.count) spots, climb \(String(format: "%.1f to %.1f", rise.min() ?? 0, rise.max() ?? 0)) m, tower spots \(here.filter { $0.road && $0.run <= EscaladeTuning.night.steepest }.count)")
        }
        check(spots.allSatisfy { f in Site.gates.allSatisfy { hypot($0.at.x - f.x, $0.at.z - f.z) >= 5 } }, "no ladders on gates")
        check(spots.allSatisfy { abs(hypot($0.nx, $0.nz) - 1) < 1e-9 && $0.foot > $0.half + 0.8 && $0.rise >= 2.5 }, "unit normals and sane geometry")
        check(spots.allSatisfy { f in let p = f.world(3, 7), q = f.local(p.x, p.z); return abs(q.s - 3) < 1e-9 && abs(q.d - 7) < 1e-9 }, "local and world agree")
        for f in spots.filter({ Site.walls[$0.wall].ring == .outer }) {
            let out = f.world(0, 12), deep = f.world(0, -12)
            if hypot(out.x, out.z + 50) < hypot(deep.x, deep.z + 50) { check(false, "wall \(f.wall) faces inward") }
        }
        let near = Escalade.nearest(x: -70, z: -48)
        check(near.map { Site.walls[$0.wall].side == .west } == true, "nearest wall from the west shoulder")
        check(Escalade.nearest(x: -30, z: 9).map { abs($0.x + 30) > 10 } == true, "slides clear of a gate")
        check(Escalade.nearest(x: 0, z: 90) == nil && Escalade.nearest(x: .nan, z: 0) == nil, "nothing in reach")
    }

    static func sides() {
        for wall in Site.walls where wall.scalable {
            guard let f = Escalade.spots.filter({ $0.wall == wall.id }).min(by: { abs($0.along - Escalade.length(wall) / 2) < abs($1.along - Escalade.length(wall) / 2) }) else { continue }
            let s = Stage([foot(0, f, d: 16)], f)
            guard s.raise() else { check(false, "wall \(wall.id): \(String(describing: s.e.fault(.ladders, wall: f.wall, along: f.along)))"); continue }
            let t = s.run(1500) { s.held }
            s.run(200) { f.local(s.ground.troops[0].x, s.ground.troops[0].z).d < -f.half - 2 }
            check(s.held && f.local(s.ground.troops[0].x, s.ground.troops[0].z).d < -f.half - 2, "wall \(wall.id) \(wall.side) falls undefended in \(Int(t)) s and is crossed (climb \(String(format: "%.1f", f.rise)) m, grade \(String(format: "%.2f", f.grade)))")
        }
        let west = Escalade.spots.filter { Site.walls[$0.wall].side == .west }, steep = west.max { $0.run < $1.run }!
        let s = Stage([foot(2, steep, d: 16, kind: 2)], steep)
        check(!s.roll() && s.e.fault(.tower, wall: steep.wall, along: steep.along) == (steep.road ? .tooSteep : .noRoad), "no tower on a slope")
        let east = Escalade.spots.first { Site.walls[$0.wall].side == .east && !$0.road }!
        let g = Stage([foot(2, east, d: 16, kind: 2)], east)
        check(!g.roll() && g.e.fault(.tower, wall: east.wall, along: east.along) == .noRoad, "no tower without a road")
        check(Escalade.spots.contains { Site.walls[$0.wall].side == .south && Site.walls[$0.wall].ring == .outer && $0.road && $0.run <= EscaladeTuning.night.steepest }, "a tower can reach the south")
        for side in [Site.Side.west, .north] {
            let faces = Escalade.spots.filter { Site.walls[$0.wall].side == side && Site.walls[$0.wall].ring == .outer }
            let refused = faces.allSatisfy { f in
                let s = Stage([foot(2, f, d: 16, kind: 2)], f)
                return !s.roll() && s.e.fault(.tower, wall: f.wall, along: f.along) == .noRoad
            }
            check(!faces.isEmpty && refused, "no engine road to the \(side), so no tower at any of \(faces.count) spots")
        }
        let north = Escalade.spots.first { Site.walls[$0.wall].side == .north }!
        let m = Stage([foot(0, north, d: 14, light: true)], north)
        check(m.e.fault(.ladders, wall: north.wall, along: north.along) == .noCrew, "a mountain column has no heavy ladders")
        check(m.raise() && m.w.gear == .light && m.w.kettle == 0, "it uses light ladders and ropes")
        let t = m.run(900) { m.held }
        check(m.held, "surprise takes an empty wall in \(Int(t)) s")
        let k = Stage([foot(0, north, d: 14, light: true)] + guarded(2, north), north)
        k.raise()
        k.run(900)
        check(!k.held, "light gear fails against a real guard")
        let many = Stage(Escalade.spots.enumerated().filter { $0.offset % 9 == 0 }.prefix(6).enumerated().map { foot($0.offset, $0.element.element, d: 14) }, captains: true)
        many.run(60)
        let walls = Set(many.e.works.map(\.face.wall))
        check(walls.count >= 3 && many.e.works.count <= EscaladeTuning.night.fronts, "captains assault \(many.e.works.count) places on \(walls.count) walls at once")
    }

    static func rules() {
        let s = Stage([foot(0), foot(1, d: 30), foot(2, d: 34, kind: 1)])
        let e = s.e
        check(e.raise(wall: 4, along: 20) == nil && e.raise(wall: 99, along: 9) == nil && e.raise(wall: 0, along: .nan) == nil && e.raise(wall: 0, along: 44) == nil, "needs a real, scalable place")
        check(e.roll(wall: 0, along: front.along) == nil && !e.reinforce(1) && !e.callOff(1) && !e.pour(1) && !e.push(1), "no orders without an assault")
        check(s.raise() && e.raise(wall: 0, along: front.along + 3) == nil && e.fault(.ladders, wall: 0, along: front.along) == .taken, "one assault per place")
        check(s.phase == .preparing, "ladders are prepared first")
        let ready = s.run(400) { s.phase == .raising }
        let up = s.run(200) { s.phase == .standing }
        check(ready > 60 && ready < 130 && up > 25 && up < 80, "preparing \(Int(ready)) s, raising \(Int(up)) s")
        let held = s.run(900) { s.held }
        check(held > 120 && held < 420, "an undefended wall still takes minutes (\(Int(held)) s)")
        check(s.ground.troops[0].fatigue > 0.1, "climbing tires the company")
        let over = s.run(120) { s.ground.troops[0].z <= -3.6 }
        check(over > 15 && over < 90, "a company crosses in \(Int(over)) s")
        check(!e.notices.contains { $0.report == .lost } && e.notices.contains { $0.report == .held }, "reports")
        let shut = Stage([foot(0)])
        shut.ground.openings = [Site.Spot(front.x + 2, 0)]
        shut.run(0.1)
        check(!shut.raise() && shut.e.fault(.ladders, wall: 0, along: front.along) == .opening, "no ladders on a breach")
        e.reset()
        check(e.ladders == EscaladeTuning.night.ladders && e.works.isEmpty && e.notices.isEmpty, "reset")
    }

    static func defence() {
        let s = Stage([foot(0)] + guarded(2))
        s.raise()
        s.run(400) { s.phase == .standing }
        s.run(400)
        check(!s.held && s.w.stalled, "two companies stall one without any orders")
        check(s.e.harm(id: 0) > 0 && s.e.harm(id: 10) > 0 && s.e.harm(id: 99) == 0, "both sides bleed")
        check(s.ground.troops[0].hp > 0.4, "stalling is costly, not fatal (\(s.ground.troops[0].hp))")

        let p = Stage([foot(0)] + guarded(2))
        p.raise()
        p.run(400) { p.phase == .standing }
        check(p.e.push(p.id) && !p.e.push(p.id), "push has a cooldown")
        let t = p.run(20) { p.phase == .toppling }
        check(p.phase == .toppling && t > 3, "an early push topples in \(Int(t)) s")
        p.run(10)
        check(p.phase == .idle && !p.raise() && p.e.fault(.ladders, wall: 0, along: front.along) == .resting, "attackers must regroup")
        p.run(150)
        check(p.raise() && p.e.ladders == EscaladeTuning.night.ladders - 2, "then try again from limited ladders")

        let f = Stage([foot(0)] + guarded(1))
        f.raise()
        f.run(700) { f.w.climbers > 8 }
        _ = f.e.push(f.id)
        f.run(16)
        check(f.phase == .standing, "a late push fails against loaded ladders")
        let men = f.w.climbers, health = f.w.health
        check(f.e.pour(f.id) && !f.e.pour(f.id), "pitch has a cooldown")
        f.run(25)
        check(f.w.climbers < men * 0.5 && f.w.health < health - 0.15, "pitch clears and burns (\(Int(men)) to \(Int(f.w.climbers)))")
        for _ in 0..<900 { _ = f.e.pour(f.id); f.run(1) }
        check(f.e.pots[0] >= 0 && f.e.pots[0] < EscaladeTuning.night.pots, "pitch is limited (\(f.e.pots[0]) left)")
        f.e.resupply(wall: 0, pots: 9)
        check(f.e.pots[0] == EscaladeTuning.night.pots && f.e.pots[4] == 0, "pitch can be resupplied")

        let east = Escalade.spots.first { $0.wall == 5 && $0.rise < 11 }!
        let q = Stage([foot(0, east, d: 15)] + guarded(1, east), east)
        check(q.raise(), "a flank wall can be assaulted")
        q.run(500) { q.phase == .standing }
        check(!q.e.pour(q.id), "flank walls need time to bring up pitch")
        q.run(200) { q.w.kettle >= 1 }
        check(q.e.pour(q.id), "then can use it")
    }

    static func command() {
        let alone = Stage([foot(0)] + guarded(1)), backed = Stage([foot(0), foot(1, d: 30)] + guarded(1))
        for s in [alone, backed] {
            s.raise()
            s.run(400) { s.phase == .standing }
        }
        check(!alone.e.reinforce(alone.id) && backed.e.reinforce(backed.id) && !backed.e.reinforce(backed.id), "reinforcement needs a spare company")
        for s in [alone, backed] { s.run(150) }
        check(backed.w.foothold > alone.w.foothold + 0.1, "reinforcement helps (\(alone.w.foothold) against \(backed.w.foothold))")
        let stock = backed.e.ladders
        check(backed.e.callOff(backed.id) && backed.phase == .withdrawing, "called off")
        backed.run(60)
        check(backed.phase == .idle && backed.e.ladders == stock + 1 && backed.ground.troops[0].hp > 0.5, "sound ladders are carried back")

        let c = Stage([foot(0), foot(1, d: 30)] + guarded(2), captains: true)
        c.run(1500)
        let told = Set(c.e.notices.map(\.report))
        check(told.contains(.preparing) && (told.contains(.toppled) || told.contains(.poured)), "captains on both sides act alone")
        check(told.contains(.calledOff) || c.e.falls[0] > 0, "a losing assault ends")
        let shy = Stage([foot(0)], captains: true)
        shy.e.captains[0].mayStart = false
        shy.run(120)
        check(shy.e.works.isEmpty, "no assault starts without leave")
        let line = stride(from: -42.0, through: 42, by: 7).enumerated().flatMap { n, x in (0..<4).map { Troop(id: 20 + n * 4 + $0, attacker: false, kind: 0, x: x, z: -6 - 3 * Double($0), hp: 1) } }
        let wary = Stage([foot(0)] + line, captains: true)
        wary.run(300)
        check(wary.e.works.isEmpty, "a captain refuses a hopeless wall")
    }

    static func tower() {
        let s = Stage([foot(0), foot(2, d: 28, kind: 2)] + guarded(1))
        check(s.roll(), "tower ordered")
        let made = s.run(500) { s.phase == .raising }
        let rolled = s.run(700) { s.phase == .standing }
        check(made > 150 && rolled > 200, "tower built in \(Int(made)) s and rolled in \(Int(rolled)) s")
        check(!s.e.push(s.id), "tower cannot be pushed")
        let t = s.run(900) { s.held }
        check(s.held && t > 100, "tower beats one tiring company in \(Int(t)) s")
        s.ground.troops += guarded(4).dropFirst().map { var u = $0; u.id += 5; return u }
        s.run(600) { !s.held }
        check(!s.held, "fresh companies retake the wall")

        let k = Stage([foot(2, kind: 2)] + guarded(1))
        k.roll()
        k.run(700) { k.w.progress > 0.4 }
        let hit = front.world(0, k.w.tower)
        check(k.e.strike(x: 30, z: 40) == nil && k.e.strike(x: hit.x, z: hit.z) == k.id && k.phase == .raising, "a direct hit is survivable")
        _ = k.e.strike(x: hit.x, z: hit.z)
        _ = k.e.strike(x: hit.x, z: hit.z)
        k.run(0.1)
        check(k.phase == .wrecked, "the third wrecks it")
        k.run(200)
        check(k.roll(), "a second tower can follow")
        k.e.callOff(k.id) ? () : check(false, "tower called off")
        check(k.e.towers == 1, "towers are limited")
    }

    static func snags() {
        var jams = 0, freed = 0, times: [Bool: [Double]] = [:]
        for strong in [false, true] {
            for n in 0..<8 {
                let f = Escalade.spots.filter { $0.wall == 0 }[n % 6]
                var u = foot(2, f, kind: 2)
                u.strong = strong
                let s = Stage([u], f, seed: UInt64(n + 1))
                s.roll()
                s.run(500) { s.phase == .raising }
                times[strong, default: []].append(s.run(900) { s.phase == .standing })
                jams += s.e.notices.filter { $0.report == .jammed }.count
                freed += s.e.notices.filter { $0.report == .freed }.count
            }
        }
        let men = times[false]!.reduce(0, +) / 8, trolls = times[true]!.reduce(0, +) / 8
        check(jams > 0 && jams < 16 && jams == freed, "towers jam now and then and are freed (\(jams) of 16)")
        check(trolls < men * 0.85, "trolls haul faster (\(Int(trolls)) s against \(Int(men)) s)")
    }

    static func state() {
        let north = Escalade.spots.filter { $0.wall == 3 }[4]
        func play(_ frame: Double, save: Bool = false) -> Data {
            let own = guarded(1, north).map { u in var u = u; u.id = 14; return u }
            let g = Ground(troops: [foot(0, d: 26), foot(1, d: 30), foot(3, north, d: 15), foot(4, north, d: 20, light: true)] + guarded(2) + own)
            var e = Escalade(tuning: .night.hurried(4))
            let coder = JSONEncoder()
            coder.outputFormatting = .sortedKeys
            var step = 0
            while Double(step) * frame < 200 - 1e-9 {
                e.step(g, dt: frame)
                step += 1
                if save && step % 1700 == 0 { e = try! JSONDecoder().decode(Escalade.self, from: coder.encode(e)) }
            }
            return try! coder.encode(e.works) + coder.encode(e.notices)
        }
        let base = play(1.0 / 60)
        check(base.count > 900 && base == play(1.0 / 60), "deterministic")
        check(base == play(1.0 / 30) && base == play(0.1) && base == play(1.0 / 120), "frame rate independent")
        check(base == play(1.0 / 60, save: true), "saving and resuming changes nothing")
        let e = Escalade()
        for dt in [Double.nan, -1, 0, .infinity] { e.step(Ground(troops: [foot(0)]), dt: dt) }
        check(e.works.isEmpty && e.notices.isEmpty, "invalid steps ignored")
        let fast = EscaladeTuning.night.hurried(8)
        check(abs(fast.roll * 8 - EscaladeTuning.night.roll) < 1e-9 && fast.fall == EscaladeTuning.night.fall, "tuning scales")
        let clock = Date()
        let crowd = Ground(troops: (0..<40).map { foot($0, Escalade.spots[$0 * 7 % Escalade.spots.count], d: 14) } + (0..<30).map { var u = guarded(1, Escalade.spots[$0 * 5 % Escalade.spots.count])[0]; u.id = 40 + $0; return u })
        let big = Escalade()
        for _ in 0..<36000 { big.step(crowd, dt: 1.0 / 60) }
        print("     cost with 70 companies and \(big.works.count) assaults: \(String(format: "%.4f", Date().timeIntervalSince(clock) / 36)) ms a tick")
    }

    static func night() {
        for (name, guards, bold) in [("empty wall", 0, 0.5), ("light guard", 1, 0.5), ("even", 2, 0.5), ("even, bold", 2, 0.9), ("strong guard", 4, 0.5)] {
            let s = Stage([foot(0), foot(1, d: 30), foot(2, d: 35, kind: 2), foot(3, d: 18, kind: 1)] + guarded(guards), captains: true)
            s.e.captains[0].boldness = bold
            s.e.captains[0].mayStart = false
            s.raise()
            let t = s.run(3000) { if s.phase == .idle { if s.e.falls[0] < 2 || !s.roll() { s.raise() } }; return s.held }
            print("     night, \(name): \(s.held ? "foothold at \(Int(t)) s" : "held for \(Int(t)) s"), falls \(s.e.falls[0]), pots left \(s.e.pots[0]), attackers \(s.ground.troops.prefix(3).map { Int($0.hp * 100) }), \(s.e.notices.suffix(12).map { "\($0.report)" }.joined(separator: " "))")
            if guards == 0 { check(s.held, "an empty wall falls") }
            if guards == 4 { check(!s.held, "a strong guard holds") }
        }
    }

    static func bends() {
        var worst = 0.0
        for w in Site.walls where w.legs.count == 1 {
            let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z, l = hypot(dx, dz)
            let side: (Double, Double) = w.side == .south ? (0, 1) : w.side == .north ? (0, -1) : w.side == .west ? (-1, 0) : (1, 0)
            let sign = dz * side.0 - dx * side.1 < 0 ? -1.0 : 1.0
            worst = max(worst, abs(Escalade.length(w) - l))
            for along in stride(from: 0, through: l, by: 0.37) {
                let p = Escalade.point(w, along), n = Escalade.outward(w, along)
                worst = max(worst, hypot(p.x - w.from.x - dx * along / l, p.z - w.from.z - dz * along / l), hypot(n.x - dz / l * sign, n.z + dx / l * sign))
            }
        }
        check(worst < 1e-9, "straight walls give the old numbers, worst difference \(worst) m")
        check(Escalade.spots.allSatisfy { f in
            let g = Site.course.legs[Site.course.leg(at: f.along, on: f.wall)]
            return (g.first || f.along >= g.start + Escalade.corner) && (g.last || f.along <= g.start + g.length - Escalade.corner) && abs(g.offset(Site.Spot(f.x, f.z))) < 1e-9 && f.nx == g.out.x && f.nz == g.out.z
        }, "every ladder place lies on its own leg, clear of bends")
        check(Escalade.spots.allSatisfy { Escalade.level(Site.walls[$0.wall], $0.along) }, "every ladder place lands on level ground")
        let clear = Escalade.spots.filter { f in
            let p = Site.Spot(f.x + f.nx * 3, f.z + f.nz * 3)
            return Site.walls.allSatisfy { $0.id == f.wall || !$0.scalable || $0.gap(p) > 3 }
        }
        check(clear.count >= Escalade.spots.count - 1 && clear.allSatisfy { f in Escalade.nearest(x: f.x + f.nx * 3, z: f.z + f.nz * 3).map { hypot($0.x - f.x, $0.z - f.z) < 3 } ?? false }, "a place in front finds its own spot, unless another wall is closer")
    }

    static func gaps() {
        let plain = Escalade.spots.map { f in Escalade.lanes(wall: f.wall, at: Site.Spot(f.x, f.z)) }
        check(plain.allSatisfy { $0.map(\.shift) == [-1.5 * 0.98, -0.5 * 0.98, 0.5 * 0.98, 1.5 * 0.98] && $0.allSatisfy { $0.foot == 0 && $0.gap == nil } }, "no table, ladders stand as today")
        var state: UInt64 = 7
        func roll(_ a: Double, _ b: Double) -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return a + (b - a) * Double(state >> 33) / Double(1 << 31)
        }
        var total = 0, inside = 0, moved = 0.0, far = 0.0, close = 99.0, twice = 0, wrong = 0, idle = 0, worst = 0.0, lean = 0.0, feet = 99.0
        for _ in 0..<40 {
            Escalade.gaps = [:]
            for w in Site.walls where w.scalable {
                var s = roll(0, 0.5), list: [(run: Double, width: Double)] = []
                while s < Escalade.length(w) - 0.5 {
                    s += roll(0.85, 2.3)
                    let wide = roll(0.58, 0.92)
                    list.append((s + wide / 2, wide))
                    s += wide
                }
                Escalade.gaps[w.id] = list
            }
            for f in Escalade.spots {
                let list = Escalade.gaps[f.wall]!, clock = Date()
                let row = Escalade.lanes(wall: f.wall, at: Site.Spot(f.x, f.z))
                worst = max(worst, Date().timeIntervalSince(clock) * 1000)
                total += 4
                inside += row.count
                for (k, l) in row.enumerated() {
                    let own = (Double(l.slot) - 1.5) * 0.98
                    moved += abs(l.shift - own)
                    far = max(far, abs(l.shift - own))
                    lean = max(lean, abs(l.foot))
                    if k > 0 { close = min(close, l.shift - row[k - 1].shift); feet = min(feet, l.shift + l.foot - row[k - 1].shift - row[k - 1].foot) }
                    guard let g = l.gap, list[g].width >= 0.6, abs(list[g].run - l.run) < 1e-9 else { wrong += 1; continue }
                    if row.filter({ $0.gap == g }).count > 1 { twice += 1 }
                }
                let g = Site.course.legs[Site.course.leg(at: f.along, on: f.wall)]
                let free = list.filter { o in o.width >= 0.6 && o.run > g.start + 0.4 && o.run < g.start + g.length - 0.4 && row.allSatisfy { abs($0.run - o.run) >= 0.9 } }
                for slot in 0..<4 where !row.contains(where: { $0.slot == slot }) {
                    let own = f.along + (Double(slot) - 1.5) * 0.98
                    if free.contains(where: { o in abs(o.run - own) <= Escalade.laneReach && row.allSatisfy { ($0.slot < slot) == ($0.run < o.run) } }) { idle += 1 }
                }
            }
        }
        Escalade.gaps = [:]
        print("     \(total) ladders on 40 random wall tops: \(inside * 100 / total)% in a gap, moved \(String(format: "%.2f", moved / Double(inside))) m on average, \(String(format: "%.2f", far)) m at most, closest pair \(String(format: "%.2f", close)) m, slowest \(String(format: "%.2f", worst)) ms")
        check(wrong == 0 && far <= Escalade.laneReach + 1e-9, "a ladder stands in a wide enough gap within 2.3 m, or is left out")
        check(close >= 0.9 - 1e-9 && twice == 0, "ladders stay apart, never two in one gap")
        check(idle == 0, "no ladder is left out with a free gap in reach")
        check(lean > 0.2 && lean <= 0.38 + 1e-9 && feet >= 0.6 - 1e-9, "feet stand up to 0.38 m aside, ladders never cross, closest feet \((feet * 100).rounded() / 100) m")
        Escalade.gaps = Dictionary(uniqueKeysWithValues: Site.walls.filter(\.scalable).map { w in (w.id, stride(from: 1.4, to: Escalade.length(w) - 1, by: 2.25).map { (run: $0, width: 0.7) }) })
        let set = Escalade.spots.map(Escalade.settled)
        func row(_ f: Face) -> [Escalade.Lane] { Escalade.lanes(wall: f.wall, at: Site.Spot(f.x, f.z)) }
        let short = zip(Escalade.spots, set).filter { row($0.1).count < 4 }.map(\.0)
        let hemmed = short.filter { f in stride(from: -Escalade.slide, through: Escalade.slide, by: 0.25).contains { d in Escalade.face(wall: f.wall, along: f.along + d).map { g in Site.gates.contains { $0.ring == Site.walls[f.wall].ring && hypot($0.at.x - g.x, $0.at.z - g.z) < max(5, $0.width * 1.5) } } ?? true } }
        print("     \(set.count - short.count) of \(set.count) sets find four gaps, the others: \(short.map { "wall \($0.wall) at \($0.along)" })")
        check(short.count == hemmed.count, "gaps every 2.25 m, every set finds four of them unless a gate or the wall's end is in its way")
        check(zip(Escalade.spots, set).allSatisfy { abs($0.along - $1.along) <= Escalade.slide + 1e-9 && $0.wall == $1.wall }, "a set moves at most 3 m to find them")
        var nearest = 99.0
        for w in Site.walls where w.scalable {
            let rows = stride(from: 3.0, through: Escalade.length(w) - 3, by: 0.25).compactMap { Escalade.face(wall: w.id, along: $0) }.map { ($0.along, row($0)) }
            for a in rows { for b in rows where b.0 - a.0 >= Escalade.spacing - 1e-9 { if let p = a.1.last, let q = b.1.first { nearest = min(nearest, q.run - p.run) } } }
        }
        check(nearest >= 0.9 - 1e-9, "two sets \(Escalade.spacing) m apart never share a gap, closest ladders \((nearest * 100).rounded() / 100) m")
        Escalade.gaps = Dictionary(uniqueKeysWithValues: Site.walls.map { ($0.id, [(run: 44, width: 0.7)]) })
        check(row(Escalade.settled(Escalade.face(wall: 0, along: 29)!)).isEmpty && Escalade.lanes(wall: 0, at: Escalade.point(Site.walls[0], 44.5)).count == 1, "one gap takes one ladder, none takes none")
        Escalade.gaps = [:]
        check(Escalade.spots.allSatisfy { Escalade.settled($0) == $0 } && Escalade.spacing == 8, "no table, places and spacing stay as today")
    }

    static func main() {
        let parts: [(String, () -> Void)] = [("place", place), ("sides", sides), ("rules", rules), ("defence", defence), ("command", command), ("tower", tower), ("snags", snags), ("state", state), ("night", night), ("bends", bends), ("gaps", gaps)]
        let wanted = CommandLine.arguments.dropFirst()
        for (name, part) in parts where wanted.isEmpty || wanted.contains(name) { part() }
        print(failures == 0 ? "all checks passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
