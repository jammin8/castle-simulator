import Dispatch
import Foundation

@main
struct MachineTests {
    static var failures = 0

    static func check(_ value: Bool, _ name: String) {
        print("\(value ? "ok  " : "FAIL") \(name)")
        if !value { failures += 1 }
    }

    static func fresh(_ pace: Double = 8) -> Machines {
        var t = MachineTuning.night.hurried(pace)
        t.begun = [1, 1, 1, 1, 1, 1]
        return Machines(tuning: t)
    }

    final class Place: MachineGround {
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var masonry = [Double](repeating: 1, count: MachineMap.sections.count)
        var skill = [1, 1]
        var over = false
        var machineTargets: [MachineTarget] = []
        var quivers: [Int] = []
        var harm = 0.0
        var machineTrolls: [Int: Double] = [1: 2]
        var machineFlyers: [MachineFlyer] = []
        var machineWet = 0.3
        var wounds = 0.0
        func machineWound(flyer id: Int, energy: Double) { wounds += energy }
        private var clock = 0.0
        private var ready: [Double] = []
        func add(_ attacker: Bool, _ kind: Int, _ x: Double, _ z: Double, y: Double? = nil) {
            machineTargets.append(MachineTarget(attacker: attacker, kind: kind, x: x, y: y ?? MachineMap.ground(x, z), z: z, hp: 1, fatigue: 0, engaged: false))
            quivers.append(24)
            ready.append(0)
        }
        func machineHarm(_ index: Int, _ share: Double) {
            machineTargets[index].hp = max(0, machineTargets[index].hp - share)
            harm += share
        }
        func machineArrow(_ index: Int) -> Bool {
            guard quivers[index] > 16, clock >= ready[index] else { return false }
            quivers[index] -= 1
            ready[index] = clock + 4
            return true
        }
        func pass(_ dt: Double) { clock += dt }
        func drift(_ dt: Double) {
            clock += dt
            for i in machineTargets.indices {
                let g = clock * 0.05 + Double(i)
                machineTargets[i].x += sin(g) * 0.8 * dt
                machineTargets[i].z += cos(g * 1.3) * 0.8 * dt
                machineTargets[i].y = MachineMap.ground(machineTargets[i].x, machineTargets[i].z)
                machineTargets[i].hp = min(1, machineTargets[i].hp + dt / 2400)
            }
        }
    }

    static func host(_ crowd: Bool = true) -> Place {
        let p = Place()
        guard crowd else { return p }
        for x in [-30.0, 0, 30] { p.add(true, 0, x, 32); p.add(true, 1, x + 5, 38); p.add(false, 0, x, -11); p.add(false, 1, x + 8, 0, y: 6.4) }
        p.add(true, 0, -80, -36); p.add(true, 1, 8, -130); p.add(false, 0, 6, -91)
        return p
    }

    static func quiet(_ playerAttacks: Bool = true) -> Place { host(false) }

    static func clear(_ m: Machines, _ ids: [Int]) { for i in ids { m.hit(x: m.all[i].x, z: m.all[i].z, radius: 0.5, power: 30) } }

    static func prepare(_ m: Machines, _ b: Place, _ id: Int, limit: Double = 90) -> Bool {
        let end = m.time + limit
        while m.time < end {
            if m.all[id].state == .ready { return true }
            m.step(b, dt: 1.0 / 60)
        }
        return false
    }

    static func digest(_ m: Machines, _ b: Place) -> String {
        "\(m.all.map { "\($0.x) \($0.z) \($0.heading) \($0.tension) \($0.hp) \($0.crew) \($0.ammo) \($0.state)" }) \(b.masonry) \(b.gates) \(b.machineTargets.map(\.hp)) \(m.shots.map(\.position))"
    }

    static func ballistics() {
        for (id, target) in [(0, SIMD3(15.0, 4, 2.3)), (2, SIMD3(-30.0, 10, 0.2)), (3, SIMD3(-26.0, 0.4, 30)), (4, SIMD3(0.0, 0.4, 24))] {
            let m = fresh(), b = quiet(id < 3)
            m.automatic = []
            clear(m, (0..<6).filter { ($0 < 3) != (id < 3) })
            m.step(b, dt: 0.1)
            check(m.aim(id, x: target.x, y: target.y, z: target.z), "\(m.all[id].kind) finds a firing solution")
            let path = m.trajectory(id)
            let miss = path.map { let d = $0 - target; return (d * d).sum().squareRoot() }.min() ?? 99
            check(miss < 3, "\(m.all[id].kind) path passes target, sampled miss \(String(format: "%.2f", miss)) m")
            check(prepare(m, b, id), "\(m.all[id].kind) becomes ready after \(Int(m.time)) s")
            let goal = m.all[id], spec = goal.kind.spec
            check(m.fire(id), "\(goal.kind) fires")
            check(!m.fire(id), "\(goal.kind) cannot fire twice")
            while m.shots.isEmpty && m.time < 200 { m.step(b, dt: 1.0 / 60) }
            let own = m.shots.filter { $0.machine == id }
            let v = own[0].velocity
            let speed = (v * v).sum().squareRoot()
            let output = 0.5 * spec.mass * speed * speed * Double(own.count)
            let input = spec.energy(goal.tension, goal.kind)
            check(output < input * 0.8 && output > input * 0.4, "\(goal.kind) \(Int(speed)) m/s, \(Int(output)) J from \(Int(input)) J stored")
            check(m.all[id].tension < 0.05 && m.all[id].ammo == m.tuning.ammo[goal.kind.rawValue] - 1, "\(goal.kind) spends tension and one load")
        }
        for (kind, range) in [(MachineKind.trebuchet, 75.0...100), (.springald, 130...205), (.ballista, 150...260)] {
            let v = kind.spec.speed(1, kind)
            let r = v * v / Machines.gravity
            check(range.contains(r), "\(kind) full tension vacuum range \(Int(r)) m at \(Int(v)) m/s")
        }
    }

    static func resources() {
        let m = fresh(), b = quiet()
        check(!m.fire(0) && !m.fire(99) && !m.aim(-1, x: 0, y: 0, z: 0) && !m.aim(3, x: .nan, y: 0, z: 0), "unready and invalid orders refused")
        check(!m.aim(0, x: 9.5, y: 0, z: 58) && !m.aim(3, x: -30, y: 7, z: -60) && !m.aim(5, x: 0, y: 0, z: 30), "out of arc and reach refused")
        m.automatic = []
        m.step(b, dt: 0.1)
        _ = m.aim(3, x: -28, y: 0.4, z: 30)
        m.stores[1].bolts = 8
        var fired = 0
        while m.time < 1500 && (m.all[3].ammo > 0 || m.stores[1].bolts >= 1) {
            if m.all[3].state == .ready, m.fire(3) { fired += 1 }
            m.step(b, dt: 1.0 / 60)
            if m.all[3].state == .wrecked { break }
        }
        m.step(b, dt: 1)
        check(fired == 26 && m.stores[1].bolts < 1 || m.all[3].state == .wrecked, "ballista loads are limited, \(fired) shots in \(Int(m.time)) s")
        check(!m.fire(3), "empty ballista refuses")

        let h = fresh()
        h.hit(x: 9.5, z: 57, radius: 3, power: 30)
        check(h.all[0].state == .wrecked && !h.fire(0) && !h.aim(0, x: 15, y: 4, z: 2), "destroyed trebuchet refuses orders")
        check(h.all[2].hp == 1, "blast stays local")
        h.reset()
        check(h.all[0].hp == 1 && h.time == 0 && h.shots.isEmpty && h.takeStrikes().isEmpty, "reset restores everything")

        let slow = fresh(), fast = fresh()
        for _ in 0..<40 { slow.hit(x: -9.5, z: 53.5, radius: 2, power: 0.06) }
        check(slow.all[2].crew < fast.all[2].crew || slow.all[2].hp < 1, "blasts cost crew or timber")
        let burn = fresh()
        for _ in 0..<6 { burn.hit(x: 9.5, z: 57, radius: 3, power: 0.6) }
        check(burn.all[0].heat > 0, "blasts ignite timber")
        var jammed = false
        let j = fresh(), k = host()
        while j.time < 700 { k.pass(1.0 / 60); j.step(k, dt: 1.0 / 60); jammed = jammed || j.all.contains { $0.state == .jammed } }
        check(jammed, "tired machines jam")
    }

    static func arrows() {
        let m = fresh(), b = quiet()
        m.automatic = []
        b.add(true, 1, -36, 10)
        for _ in 0..<2400 { b.pass(1.0 / 60); m.step(b, dt: 1.0 / 60) }
        check(m.all[3].crew < 4 && m.all[4].crew == 4, "archers thin the near ballista crew to \(m.all[3].crew)")
        check(b.quivers[0] < 24, "archers spend arrows, \(b.quivers[0]) left")
        let h = fresh(), c = quiet()
        h.automatic = []
        c.add(true, 1, -30, -14)
        c.machineTargets[0].y = -8
        for _ in 0..<600 { c.pass(1.0 / 60); h.step(c, dt: 1.0 / 60) }
        check(c.quivers[0] == 24, "ground and walls stop arrows")
        let f = fresh(), d = quiet()
        f.automatic = []
        d.add(false, 0, 10, 55)
        for _ in 0..<12000 { d.pass(1.0 / 60); f.step(d, dt: 1.0 / 60) }
        check(f.all[0].crew == 0 && f.all[0].hp < 1, "a sortie clears the trebuchet crew and starts breaking it, \(Int(f.all[0].hp * 100))% left")
    }

    static func pierce() {
        let m = fresh(), b = quiet()
        m.automatic = []
        for n in 0..<2 { b.add(true, 0, -30, 22 + Double(n) * 5.2) }
        m.step(b, dt: 0.1)
        _ = m.aim(3, x: -30, y: 0.5, z: 21)
        _ = prepare(m, b, 3)
        _ = m.fire(3)
        m.step(b, dt: 4)
        let lost = b.harm * 80
        check(lost > 1 && lost < 11, "one bolt fells \(String(format: "%.1f", lost)) men in line")
    }

    static func sappers() {
        let m = fresh(), b = quiet()
        m.automatic = []
        clear(m, [3, 4, 5])
        m.step(b, dt: 0.1)
        check(!m.fire(6) && !m.aim(6, x: 0, y: 0, z: 40), "a charge needs a wall")
        check(m.aim(6, x: 15, y: 0, z: 0), "sappers carry a charge to the wall")
        b.add(false, 0, 18, 5)
        while m.time < 200 && !m.fire(6) { m.step(b, dt: 1.0 / 60) }
        let lit = m.time
        while m.time < 260 && m.all[6].state != .wrecked { m.step(b, dt: 1.0 / 60); if m.all[6].state == .ready { _ = m.fire(6) } }
        let blast = m.takeStrikes().last { $0.kind == .powderCharge }
        let left = b.masonry.enumerated().filter { $0.element < 1 }.map { "\($0.offset): \(String(format: "%.2f", $0.element))" }
        check(blast?.destroyed == true, "lit at \(Int(lit)) s, blown at \(Int(blast?.time ?? 0)) s, masonry left \(left), \(Int(b.harm * 80)) men lost beside it")
        let g = fresh(), c = quiet()
        g.automatic = []
        g.step(c, dt: 0.1)
        check(g.aim(7, x: 50, y: 0, z: -26), "sappers can use the gully, \(g.trajectory(7).count) route points")
        g.hit(x: g.all[7].x, z: g.all[7].z, radius: 1, power: 0.15)
        for _ in 0..<60 where g.all[7].state != .wrecked { g.hit(x: g.all[7].x, z: g.all[7].z, radius: 1, power: 0.15); g.step(c, dt: 0.1) }
        g.step(c, dt: 0.1)
        check(g.all[7].state == .wrecked && c.masonry.allSatisfy { $0 == 1 } && g.all[6].state == .wrecked, "a charge hit in the camp blows up there and takes the next one with it")
        let o = fresh(), d = host()
        for i in 0..<8 { _ = o.assign(i, wing: i / 3) }
        for _ in 0..<18000 { d.drift(1.0 / 60); o.step(d, dt: 1.0 / 60) }
        check(o.all[6].state == .wrecked || o.all[7].state == .wrecked, "captains use their charges")
    }

    static func flyers() {
        let m = fresh(4), b = quiet()
        for i in [0, 1, 2, 6, 7] { clear(m, [i]) }
        var shots = 0, last = -100.0
        for n in 0..<7200 {
            let t = Double(n) / 60, g = t * 0.16
            b.machineFlyers = [MachineFlyer(id: 4, attacker: true, position: SIMD3(-10 + 34 * cos(g), 26 + 4 * sin(g * 2), 34 + 26 * sin(g)),
                                            velocity: SIMD3(-34 * 0.16 * sin(g), 4 * 0.32 * cos(g * 2), 26 * 0.16 * cos(g)), radius: 2.6)]
            m.step(b, dt: 1.0 / 60)
            for i in [3, 4] where m.all[i].firedAt > last { shots += 1; last = m.all[i].firedAt }
        }
        check(shots > 3 && b.wounds > 500, "ballistae loose \(shots) bolts at a flyer 30 m up and land \(Int(b.wounds)) J")
        check(m.aim(3, flyer: 4) && !m.aim(3, flyer: 9) && !m.aim(5, flyer: 4), "flyers can be named as a target")
    }

    static func hauling() {
        func reach(_ trolls: Double) -> (Double, Double) {
            let m = fresh(1), b = quiet()
            m.automatic = []
            clear(m, [3, 4, 5])
            b.machineTrolls = [1: trolls]
            m.step(b, dt: 0.1)
            _ = m.aim(1, x: 0, y: 1, z: 0)
            while m.time < 2000 && m.all[1].z > Machines.ramStop + 0.02 { m.step(b, dt: 0.1) }
            let there = m.time
            while m.time < 6000 && b.gates[1] > 0 { m.step(b, dt: 0.1); _ = m.fire(1) }
            return (there, m.time - there)
        }
        let two = reach(2), none = reach(0)
        check(two.0 < none.0 / 2 && two.1 < none.1, "two trolls bring the ram up in \(Int(two.0)) s and break the gate in \(Int(two.1)) s, men alone \(Int(none.0)) s and \(Int(none.1)) s")
        let m = Machines()
        check(m.hitches(1).map(\.role) == [.pull, .pull] && m.hitches(3).isEmpty, "the ram offers hauling points \(m.hitches(1).map { "\(String(format: "%.1f", $0.x)),\(String(format: "%.1f", $0.z))" })")
        let j = fresh(), c = quiet()
        j.automatic = []
        clear(j, [3, 4, 5])
        _ = j.aim(1, x: 0, y: 1, z: 0)
        while j.time < 400 && !(j.takeStrikes().contains { $0.kind == .coveredRam && $0.mass > 1000 && $0.velocity.z < -1 }) { j.step(c, dt: 1.0 / 60); _ = j.fire(1) }
        check(j.time < 399, "blows report mass and velocity for the masonry")
    }

    static func sway() {
        func f(_ v: Double) -> String { String(format: "%.2f", v) }
        func run(_ name: String, _ id: Int, _ seconds: Double, _ order: (Machines) -> Bool) {
            let m = fresh(1), b = quiet()
            m.automatic = []
            m.step(b, dt: 0.1)
            guard order(m) else { check(false, "\(name) takes its order"); return }
            var s = MachineSway(), real = MachineSway(), most = 0.0, seen = 0.0, slope = 0.0, jump = 0.0, last = 0.0, quick = 0.0, before = 0.0, owed = 0.0
            var bed = SIMD2<Double>()
            let from = m.time
            while m.time < from + seconds && m.all[id].state != .wrecked {
                m.step(b, dt: 1.0 / 60)
                let a = m.all[id]
                owed += 1.0 / 60
                var steps = 0
                while owed >= MachineSway.step { owed -= MachineSway.step; steps += 1 }
                bed = SIMD2()
                if a.state == .rolling || a.kind == .coveredRam {
                    let front = SIMD2(sin(a.heading), cos(a.heading)), side = SIMD2(front.y, -front.x)
                    func g(_ d: SIMD2<Double>) -> Double { MachineMap.ground(a.x + d.x, a.z + d.y) }
                    bed = SIMD2(max(-0.2, min(0.2, (g(front * 3) - g(front * -3)) / 6)), max(-0.15, min(0.15, (g(side * 1.6) - g(side * -1.6)) / 3.2)))
                }
                let after = m.time - a.firedAt - a.kind.spec.releaseDelay
                s.update(a.kind, bed: SIMD2(), shake: SIMD2(), drive: a.drive, swing: a.swing, after: after, steps: steps)
                real.update(a.kind, bed: bed, shake: SIMD2(), drive: a.drive, swing: a.swing, after: after, steps: steps)
                most = max(most, abs(s.pitch), abs(s.roll))
                seen = max(seen, abs(real.pitch), abs(real.roll))
                slope = max(slope, abs(bed.x), abs(bed.y))
                jump = max(jump, abs(real.pitch - last))
                last = real.pitch
                quick = max(quick, abs(a.drive - before) * 60)
                before = a.drive
            }
            let deg = 180 / Double.pi
            print("sway \(name): on flat ground \(f(most * deg)) deg, on the real ground \(f(seen * deg)) deg where it slopes \(f(slope * deg)) deg, sharpest drive change \(f(quick)) m/s2")
            check(most * deg < 3, "\(name) sways less than 3 degrees by itself")
            check(seen < slope * 1.3 + 3 / deg, "\(name) keeps to the slope it stands on")
            check(jump * deg * 60 < 12, "\(name) never lurches")
        }
        run("trebuchet haul", 0, 330) { $0.post(0, zone: 1) }
        run("ram approach", 1, 200) { $0.aim(1, x: 0, y: 1, z: 0) }
        run("springald haul", 2, 200) { $0.post(2, zone: 3) }
        run("trebuchet aiming", 0, 90) { $0.aim(0, x: -40, y: 5, z: 0) }
    }

    static func troupe() {
        for (label, dt) in [("60 pictures a second", 1.0 / 60), ("30", 1.0 / 30), ("fast play", 0.4)] {
            let t = MachineTroupe()
            var wishes = [MachineWish(slot: 0, x: -14, z: 44, aim: SIMD3(-14, 4, 0)), MachineWish(slot: 1, x: 14, z: 44, aim: SIMD3(14, 4, 0)), MachineWish(slot: 4, x: 0, z: 60)]
            var now = 0.0, shots: [MachineThrow] = [], was: [Machine] = [], v = [0.0, 0, 0], w = [0.0, 0, 0]
            var fast = [0.0, 0, 0], haste = 0.0, twist = 0.0, spin = 0.0, blows: [Double] = [], landed: [(Double, SIMD3<Double>)] = [], worst = 0.0, lag = 0.0, stoneJump = 0.0
            var stone: [Int: SIMD3<Double>] = [:]
            let slots = [0, 1, 4]
            while now < 420 {
                now += dt
                if now > 20 && shots.isEmpty { shots.append(MachineThrow(id: 1, slot: 0, target: SIMD3(-10, 5, 1), loosed: now, lands: now + 2)); wishes[0].ready = now + 50 }
                if now > 72 && shots.count == 1 { shots.append(MachineThrow(id: 2, slot: 0, target: SIMD3(-18, 5, 1), loosed: now, lands: now + 3.6)); wishes[0].ready = now + 50 }
                if now > 60 { wishes[1].x = min(78, 14 + (now - 60) * 0.55); wishes[1].z = max(26, 44 - (now - 60) * 0.155) }
                if now > 30 { wishes[2].z = max(5.5, 60 - (now - 30) * 1.1); wishes[2].gate = wishes[2].z < 34 ? 1 : nil; wishes[2].working = wishes[2].z < 6 && now < 300 }
                t.update(wishes, shots.filter { $0.lands > now }, time: now, dt: dt, air: AirState(), wet: 0.3)
                for s in t.takeStrikes() {
                    if s.kind == .coveredRam { blows.append(s.time) } else { landed.append((s.time, SIMD3(s.x, s.y, s.z))) }
                }
                for s in t.frame.shots where s.landed == nil {
                    if let p = stone[s.id] { let q = s.position - p; stoneJump = max(stoneJump, (q * q).sum().squareRoot() / dt) }
                    stone[s.id] = s.position
                }
                if !was.isEmpty && dt < 0.1 {
                    for (n, k) in slots.enumerated() {
                        let a = was[k], b = t.frame.all[k]
                        let v1 = hypot(a.x - b.x, a.z - b.z) / dt, w1 = remainder(b.heading - a.heading, 2 * .pi) / dt
                        if now > 0.5 {
                            fast[n] = max(fast[n], v1); spin = max(spin, abs(w1))
                            haste = max(haste, abs(v1 - v[n]) / dt); twist = max(twist, abs(w1 - w[n]) / dt)
                        }
                        v[n] = v1; w[n] = w1
                    }
                }
                was = t.frame.all
                lag = max(lag, hypot(was[1].x - wishes[1].x, was[1].z - wishes[1].z))
            }
            for (n, s) in shots.enumerated() where n < landed.count { worst = max(worst, abs(landed[n].0 - s.lands)); let d = landed[n].1 - s.target; worst = max(worst, (d * d).sum().squareRoot()) }
            func f(_ x: Double) -> String { String(format: "%.2f", x) }
            let gap = blows.count > 1 ? zip(blows.dropFirst(), blows).map { $0 - $1 }.min()! : 0
            print("troupe at \(label): engine \(f(fast[1])) m/s, ram \(f(fast[2])) m/s, change \(f(haste)) m/s2, turn \(f(spin * 180 / .pi)) deg/s, turn change \(f(twist * 180 / .pi)) deg/s2, engine at most \(f(lag)) m behind, \(blows.count) ram blows from \(Int(blows.first ?? 0)) s every \(f(gap)) s, \(landed.count) stones land within \(f(worst)) of the wish, stone at most \(f(stoneJump)) m/s")
            check(haste < 0.45 && twist < 0.06 && spin <= 0.0901, "drawn machines move with weight at \(label)")
            check(landed.count == 2 && worst < max(0.05, dt * 1.1), "stones land where and when the core says at \(label)")
            check(blows.count > 12 && gap > 5, "the ram swings at the gate at \(label)")
            check(lag < 25 && hypot(t.frame.all[1].x - 78, t.frame.all[1].z - 26) < 2.5, "the hauled engine arrives at \(label)")
            check(hypot(t.frame.all[4].x, t.frame.all[4].z - Machines.ramStop) > 6, "the ram clears the way when the gate is done at \(label)")
        }
        let t = MachineTroupe()
        t.update([MachineWish(slot: 0, x: .nan, z: 0), MachineWish(slot: 99, x: 0, z: 0), MachineWish(slot: 2, x: 0, z: -50, health: 0)], [MachineThrow(id: 1, slot: 44, target: .zero, loosed: 0, lands: 1)], time: 5, dt: 1e9, air: AirState(), wet: 0)
        check(t.frame.all[2].state == .wrecked && t.frame.hidden.contains(0), "odd wishes are ignored and a dead engine is a wreck")
    }

    static func company() {
        let engines = [MachineWish(slot: 0, x: -14, z: 44, aim: SIMD3(-14, 4, 0)), MachineWish(slot: 1, x: 14, z: 44, aim: SIMD3(14, 4, 0))]
        func walk(_ name: String, _ limit: Double, _ start: SIMD2<Double>, _ to: SIMD2<Double>, _ pace: Double, near: Double, extra: [MachineWish] = [], halt: ClosedRange<Double>? = nil) {
            let t = MachineTroupe()
            var at = start, now = 0.0, hop = 0.0, least = Double.infinity, was: [Machine] = [], strayed = 0.0
            while now < limit {
                now += 1.0 / 60
                let way = to - at, long = hypot(way.x, way.y)
                if now > 5 && long > 0.01 { at += way / long * min(long, pace / 60) }
                var ram = MachineWish(slot: 4, x: at.x, z: at.y)
                ram.halt = halt?.contains(now) ?? false
                t.update(engines + extra + [ram], [], time: now, dt: 1.0 / 60, air: AirState(), wet: 0)
                let all = t.frame.all
                if !was.isEmpty { hop = max(hop, hypot(all[4].x - was[4].x, all[4].z - was[4].z)); if ram.halt && was[4].drive == 0 { strayed = max(strayed, hypot(all[4].x - was[4].x, all[4].z - was[4].z)) } }
                if now > 5 { for w in engines + extra { least = min(least, hypot(all[4].x - all[w.slot].x, all[4].z - all[w.slot].z)) } }
                was = all
            }
            let left = hypot(was[4].x - to.x, was[4].z - to.y)
            print("company \(name): longest step \(String(format: "%.3f", hop)) m, nearest machine \(String(format: "%.2f", least)) m, ends \(String(format: "%.2f", left)) m from its men")
            check(hop < 0.04 && strayed == 0, "\(name): the ram never jumps")
            check(least > 5.6, "\(name): the ram keeps clear of the others")
            check(left < near, "\(name): the ram arrives")
        }
        walk("straight through an engine", 200, SIMD2(-14, 62), SIMD2(-14, 24), 1.15, near: 2.5)
        walk("far ahead", 260, SIMD2(0, 60), SIMD2(-95, 30), 3.4, near: 2.5)
        walk("fled and back", 400, SIMD2(0, 60), SIMD2(-95, 30), 2, near: 2.5, halt: 20...140)
        walk("into an engine", 200, SIMD2(0, 60), SIMD2(14, 44), 1.15, near: 10)
        walk("onto another ram", 200, SIMD2(0, 60), SIMD2(1, 26), 1.15, near: 8, extra: [MachineWish(slot: 5, x: 0, z: 26)])
        walk("between engine and ram", 260, SIMD2(5, 44), SIMD2(30, 45), 1.15, near: 2.5, extra: [MachineWish(slot: 5, x: 6, z: 35)])
    }

    static func motion() {
        func run(_ name: String, _ id: Int, _ limit: Double, _ start: (Machines) -> Bool) {
            let m = fresh(1), b = quiet()
            m.automatic = []
            clear(m, id == 3 ? [4, 5] : [3, 4, 5])
            m.step(b, dt: 1.0 / 60)
            guard start(m) else { check(false, "\(name) starts"); return }
            m.step(b, dt: 1.0 / 60)
            let job = m.job(id)?.remaining ?? 0, dt = 1.0 / 60, k = m.all[id].kind.rawValue, t = m.tuning
            var fast = 0.0, haste = 0.0, spin = 0.0, twist = 0.0, first = 0.0, slip = 0.0
            var was = m.all[id], v = 0.0, w = 0.0
            let from = m.time
            var full = 0.0, end = 0.0
            while m.time < from + limit {
                m.step(b, dt: dt)
                let now = m.all[id]
                let v1 = hypot(now.x - was.x, now.z - was.z) / dt, w1 = remainder(now.heading - was.heading, 2 * .pi) / dt
                if first == 0 && (v1 > 0 || w1 != 0) { first = m.time - from }
                if v1 > 0 && v == 0 { slip = max(slip, v1) }
                fast = max(fast, v1); spin = max(spin, abs(w1))
                haste = max(haste, abs(v1 - v) / dt); twist = max(twist, abs(w1 - w) / dt)
                if v1 >= fast { full = m.time - from }
                if now.state != .rolling && now.state != .winding && now.state != .traversing && now.state != .loading && end == 0 { end = m.time - from }
                if was.state == .rolling && now.state != .rolling && end == 0 { end = m.time - from }
                was = now; v = v1; w = w1
                if end > 0 && v1 == 0 && w1 == 0 { break }
            }
            func f(_ x: Double) -> String { String(format: "%.3f", x) }
            let deg = 180 / Double.pi
            print("motion \(name): top \(f(fast)) m/s, first moves at \(f(first)) s, full speed at \(Int(full)) s, change \(f(haste)) m/s2, turn \(f(spin * deg)) deg/s, turn change \(f(twist * deg)) deg/s2, done at \(Int(end)) s, promised \(Int(job)) s")
            check(haste <= max(t.launch[k], t.halt[k]) * 1.6 + 0.02 && twist <= t.twist[k] * 2 * 1.6 + 0.005, "\(name) never jerks")
            check(fast <= t.travel[k] * 1.75 && spin <= t.turn[k] * 2.01, "\(name) keeps to its top speed and turn rate")
            check(end > 0 && (job == 0 || abs(end - job) < max(12, job * 0.2)), "\(name) takes the time it promised")
        }
        run("trebuchet haul", 0, 900) { $0.post(0, zone: 1) }
        run("ram approach", 1, 600) { $0.aim(1, x: 0, y: 1, z: 0) }
        run("springald haul", 2, 900) { $0.post(2, zone: 3) }
        run("charge carry", 6, 400) { $0.aim(6, x: 15, y: 0, z: 0) }
        let m = fresh(1), b = quiet()
        m.automatic = []
        m.step(b, dt: 0.1)
        for (id, x, z) in [(0, -40.0, 0.0), (2, -46.0, 0.0), (3, -50.0, 34.0)] {
            guard m.aim(id, x: x, y: 5, z: z) else { check(false, "\(m.all[id].kind) aims round"); continue }
            let a = m.all[id].heading, from = m.time
            var last = a, w = 0.0, spin = 0.0, twist = 0.0
            while m.time < from + 200 && abs(remainder(m.all[id].goalHeading - m.all[id].heading, 2 * .pi)) > 0.0005 {
                m.step(b, dt: 1.0 / 60)
                let w1 = (m.all[id].heading - last) * 60
                spin = max(spin, abs(w1)); twist = max(twist, abs(w1 - w) * 60); w = w1; last = m.all[id].heading
            }
            print("motion \(m.all[id].kind) turns \(Int(abs(last - a) * 180 / .pi)) degrees in \(String(format: "%.1f", m.time - from)) s, top \(String(format: "%.1f", spin * 180 / .pi)) deg/s")
            check(spin <= m.tuning.turn[m.all[id].kind.rawValue] * 1.01 && twist <= m.tuning.twist[m.all[id].kind.rawValue] * 2, "\(m.all[id].kind) turns with weight")
        }
    }

    static func sides() {
        print("sections", Site.walls.map { w in "\(w.id):\(MachineMap.sections.filter { $0.wall == w.id }.count)" }.joined(separator: " "), "total", MachineMap.sections.count, "mounts", MachineMap.mounts.map { "\($0.gate) y \(String(format: "%.1f", $0.y)) facing \(Int($0.heading * 180 / .pi))" })
        let m = Machines(), b = quiet()
        m.automatic = []
        m.step(b, dt: 0.1)
        for zone in Site.zones {
            let reach = m.spot(0, zone: zone.id).flatMap { m.travelTime(0, x: $0.x, z: $0.z) }
            let small = m.spot(2, zone: zone.id).flatMap { m.travelTime(2, x: $0.x, z: $0.z) }
            if let reach { print("haul to \(zone.name): trebuchet \(Int(reach / 60)) min, springald \(small.map { "\(Int($0 / 60)) min" } ?? "none")") }
            if !zone.engines || zone.inside { check(reach == nil && (zone.inside || small == nil), "no trebuchet at \(zone.name)") }
            if zone.engines && !zone.inside { check(reach != nil, "a trebuchet can be hauled to \(zone.name)") }
        }
        check(!m.canPlace(0, x: -128, z: -28) && !m.canPlace(2, x: 128, z: -62), "no engines on the mountain")
        for (zone, wall) in [(4, 5), (1, 0), (3, 0)] {
            for id in [0, 2] {
                let f = fresh(40), p = quiet()
                f.automatic = []
                f.step(p, dt: 0.1)
                guard f.post(id, zone: zone) else { check(false, "\(f.all[id].kind) posts to \(Site.zones[zone].name)"); continue }
                var clock = 0.0
                while clock < 400 && (f.all[id].bound != nil || f.all[id].built < 1) { f.step(p, dt: 1.0 / 60); clock += 1.0 / 60 }
                let sections = MachineMap.sections.filter { $0.wall == wall }
                var hit = 0
                for s in sections { if f.aim(id, x: s.x, y: s.base + s.height * (f.all[id].y > s.base + 4 ? 0.95 : 0.6), z: s.z) { hit += 1 } }
                let gap = abs(f.all[id].y - MachineMap.ground(f.all[id].x, f.all[id].z))
                check(f.all[id].bound == nil && gap < 0.01 && hit > 0, "\(f.all[id].kind) at \(Site.zones[zone].name), height \(Int(f.all[id].y)), can strike \(hit) of \(sections.count) sections of wall \(wall)")
            }
        }
        let t = fresh(20), p = quiet()
        t.automatic = [0]
        clear(t, [3, 4, 5])
        check([6, 7, 10].allSatisfy { !t.post(0, zone: $0) && !t.post(2, zone: $0) }, "no engine road to the shoulder, the pasture or the pass")
        check(t.post(0, zone: 4), "a trebuchet goes to the Mill meadow")
        t.automatic = [0]
        while t.time < 900 && !p.masonry.contains(0) { t.step(p, dt: 1.0 / 60) }
        let broken = p.masonry.firstIndex(of: 0)
        check(broken != nil, "a trebuchet at \(Int(t.all[0].x)), \(Int(t.all[0].z)) opens the \(MachineMap.sections[broken ?? 0].side) wall, \(t.tuning.ammo[0] - t.all[0].ammo + Int(26 - t.stores[0].stones)) stones")
        let k = fresh(20), q = quiet()
        k.automatic = []
        k.step(q, dt: 0.1)
        check(k.move(3, x: 8, z: -98.2) || k.post(3, zone: 14), "a ballista can be moved inside the walls")
        var clock = 0.0
        while clock < 900 && (k.all[3].bound != nil || k.all[3].built < 1) { k.step(q, dt: 1.0 / 60); clock += 1.0 / 60 }
        let b3 = k.all[3]
        check(b3.bound == nil, "it arrives at \(Int(b3.x)), \(Int(b3.y)), \(Int(b3.z)) on gate \(b3.post.map(String.init) ?? "none") facing \(Int(b3.heading * 180 / .pi))")
        check(k.aim(3, x: 8, y: MachineMap.ground(8, -132) + 0.4, z: -132) || b3.post != 4, "it covers the pass road")
    }

    static func ramming() {
        let m = fresh(), b = quiet()
        m.automatic = []
        clear(m, [3, 4, 5])
        check(m.aim(1, x: 0, y: 1, z: 0) && !m.fire(1), "ram must reach the gate first")
        var arrived = 0.0
        while m.time < 500 && b.gates[1] > 0 {
            m.step(b, dt: 1.0 / 60)
            if m.fire(1) { arrived = m.time }
        }
        check(b.gates[1] <= 0, "ram arrives at \(Int(arrived)) s and opens the gate at \(Int(m.time)) s")
        m.step(b, dt: 75)
        check(abs(m.all[1].x) > 5, "ram clears the opened gate")
        check(!m.aim(1, x: -30, y: 1, z: 0) && !m.aim(1, x: 30, y: 1, z: 0), "the ram is too big for the West and East gates")
        check(!m.aim(1, x: 8, y: 14, z: -98) || !m.all[1].route.isEmpty, "the Pass gate needs a road")
        let c = fresh(), d = quiet()
        c.automatic = []
        clear(c, [3, 4])
        _ = c.aim(1, x: 0, y: 1, z: 0)
        while c.time < 300 && c.all[1].z > Machines.ramStop + 0.02 { c.step(d, dt: 1.0 / 60) }
        var drops = 0
        while c.time < 700 && c.all[1].state != .wrecked && c.all[5].ammo > 0 {
            _ = c.aim(5, x: 0, y: 2, z: 5.2)
            if c.fire(5) { drops += 1 }
            c.step(d, dt: 1.0 / 60)
        }
        check(c.all[1].state == .wrecked && drops > 2, "crane breaks the ram with \(drops) stones")
    }

    static func night() {
        let m = Machines(), g = Place()
        for x in [-30.0, 0, 30] { g.add(true, 0, x, 32); g.add(false, 0, x, -11) }
        for i in 0..<6 { _ = m.assign(i, wing: i / 3) }
        var built = [Double](repeating: 0, count: 6), shots = [Int](repeating: 0, count: 6), before = m.all.map(\.ammo), wall = 0.0, gate = 0.0
        var idle = [Double](repeating: 0, count: 6), repairs = Set<Int>(), last = m.all.map(\.firedAt)
        while m.time < 3000 {
            m.step(g, dt: 0.1)
            for i in 0..<6 {
                if m.all[i].built >= 1 && built[i] == 0 { built[i] = m.time }
                if m.all[i].firedAt > last[i] { shots[i] += 1; last[i] = m.all[i].firedAt }
                if m.all[i].state == .repairing { repairs.insert(i); idle[i] += 0.1 }
                before[i] = m.all[i].ammo
            }
            if wall == 0 && g.masonry.contains(0) { wall = m.time }
            if g.gates.contains(0) && gate == 0 { gate = m.time }
            for u in g.machineTargets.indices { g.machineTargets[u].hp = min(1, g.machineTargets[u].hp + 0.1 / 2400) }
        }
        print("night: built at", built.map { Int($0) }, "shots", shots, "repair seconds", idle.map { Int($0) }, "first breach", Int(wall), "sections down", g.masonry.filter { $0 <= 0 }.count, "first gate", Int(gate), "companies lost", String(format: "%.1f", g.harm))
        print("night end:", m.all.map { "\($0.kind) hp \(Int($0.hp * 100)) wear \(Int($0.wear * 100)) crew \($0.crew) tired \(Int($0.fatigue * 100)) ammo \($0.ammo)" }.joined(separator: "; "), m.stores)
        check(built[0] > 240 && built[0] < 1200 && built[1] > 60, "assembly takes minutes")
        check(shots[0] >= 6 && shots[0] <= 26, "trebuchet looses \(shots[0]) stones in a night")
        check(wall == 0 || wall > 900, "walls take sustained bombardment")
        check(gate == 0 || gate > 400, "the ram needs sustained work")
    }

    static func engineering() {
        let m = Machines(), b = quiet()
        m.automatic = []
        check(m.all[0].state != .ready && m.job(0)?.title != "Destroyed" && !m.fire(0), "unbuilt trebuchet cannot fire")
        check(!m.canPlace(0, x: 0, z: 20) && !m.canPlace(0, x: 9.5, z: 10) && !m.canPlace(3, x: 9.5, z: 57), "engines keep clear of gate roads, walls and foreign ground")
        let aided = Machines(), plain = Machines()
        _ = aided.assign(0, wing: 2)
        for _ in 0..<1200 { aided.step(b, dt: 0.1); plain.step(b, dt: 0.1) }
        check(aided.all[0].built > plain.all[0].built * 1.2 && plain.all[0].built < 0.5, "a wing speeds assembly, \(Int(aided.all[0].built * 100))% against \(Int(plain.all[0].built * 100))% after 2 min")
        check((aided.job(0)?.remaining ?? 0) > 120, "job reports time left, \(Int(aided.job(0)?.remaining ?? 0)) s")
        let f = fresh()
        f.automatic = []
        check(f.move(0, x: 12, z: 56) && f.all[0].built < 1, "moving a trebuchet means striking it down")
        for _ in 0..<2600 { f.step(b, dt: 0.1) }
        check(f.all[0].x == 12 && f.all[0].z == 56 && f.all[0].built == 1, "it travels and is raised again")
        f.hit(x: 12, z: 56, radius: 2, power: 1.4)
        let hurt = f.all[0].hp, timber = f.stores[0].timber, men = f.all[0].crew
        _ = f.assign(0, wing: 1, task: .repair)
        for _ in 0..<1500 { f.step(b, dt: 0.1) }
        check(f.all[0].hp > hurt && f.stores[0].timber < timber && f.all[0].task == .operate, "repair uses timber and ends")
        check(f.all[0].crew > men && (f.takeDrawnMen()[1] ?? 0) == f.all[0].crew - men, "replacements are drawn from the wing")
        let one = fresh(), ground = host()
        for _ in 0..<2400 { ground.drift(1.0 / 60); one.step(ground, dt: 1.0 / 60) }
        let data = try! JSONEncoder().encode(one.save())
        let two = Machines()
        two.restore(try! JSONDecoder().decode(Machines.Snapshot.self, from: data))
        let c = host(), d = host()
        for _ in 0..<3000 { c.drift(1.0 / 60); d.drift(1.0 / 60); one.step(c, dt: 1.0 / 60); two.step(d, dt: 1.0 / 60) }
        check(digest(one, c) == digest(two, d), "saved and restored nights match, \(data.count / 1024) KB")
    }

    static func determinism() {
        func play(_ dt: Double, _ still: Bool) -> String {
            let m = fresh(), b = host()
            if still { b.machineTargets.indices.filter { b.machineTargets[$0].kind == 1 }.forEach { b.machineTargets[$0].hp = 0 } }
            for _ in 0..<Int((150 / dt).rounded()) {
                if !still { b.drift(dt) }
                m.step(b, dt: dt)
            }
            return digest(m, b)
        }
        check(play(1.0 / 60, false) == play(1.0 / 60, false), "identical runs match")
        let base = play(1.0 / 60, true)
        check(base == play(1.0 / 30, true) && base == play(1.0 / 120, true) && base == play(0.25, true), "frame rate changes nothing")
        let m = fresh(), b = quiet()
        m.step(b, dt: .infinity)
        m.step(b, dt: -1)
        check(m.time == 0, "invalid time ignored")
    }

    static func main() {
        if CommandLine.arguments.contains("company") { troupe(); company(); print(failures == 0 ? "All machine checks passed" : "\(failures) failures"); return }
        if CommandLine.arguments.contains("sway") { sway(); print(failures == 0 ? "All machine checks passed" : "\(failures) failures"); return }
        ballistics()
        resources()
        arrows()
        pierce()
        ramming()
        sides()
        motion()
        sway()
        troupe()
        company()
        sappers()
        flyers()
        hauling()
        engineering()
        night()
        determinism()
        let m = fresh(), b = host()
        let start = Date()
        var worst = 0.0
        while m.time < 300 {
            b.drift(1.0 / 60)
            let t = Date()
            m.step(b, dt: 1.0 / 60)
            worst = max(worst, Date().timeIntervalSince(t))
        }
        print("machines \(String(format: "%.3f", Date().timeIntervalSince(start) / m.time / 60 * 1000)) ms per tick, worst \(String(format: "%.2f", worst * 1000)) ms")
        print(failures == 0 ? "All machine checks passed" : "\(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }
}
