import Foundation

protocol SiegeDigging: SiegeModule {
    func bared(wall: Int, least: Double) -> [(x: Double, z: Double, width: Double, drop: Double, soil: Double)]
}

final class MasonryLink: SiegeMasonry, SiegeClock {
    static let shellMass = 90.0
    static let shellSpeed = 45.0
    static let ramMass = 1200.0
    static let ramSpeed = 2.5
    static let ramBlows = 84.0
    static let scorch = 0.3
    static func frame(_ b: Site.Building) -> Double { b.fabric == .stone ? 2.8e6 : b.fabric == .stoneAndTimber ? 2e6 : 6.5e5 }
    static let descent = 0.45
    static let lobs = [0.45, 0.65, 0.85, 1.05, 1.2]
    static let spread = 0.9
    static let sapWidth = 8.0
    static let openWidth = 1.9
    static let openDifficulty = 0.9

    private struct State: Codable, Equatable {
        var sections = [Double](repeating: 1, count: Siege.sections.count)
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var buildings = [Double](repeating: 1, count: Site.buildings.count)
        var open = [Bool](repeating: false, count: Siege.sections.count)
        var shift = [Int](repeating: 0, count: Siege.sections.count)
        var sap = [Double](repeating: 0, count: Siege.sections.count)
        var dug = [Int](repeating: 0, count: Siege.sections.count)
        var reach = [Double](repeating: MasonryLink.sapWidth, count: Siege.sections.count)
        var ram = [Double](repeating: 0, count: Site.gates.count)
        var char = [Double](repeating: 0, count: Site.gates.count)
        var mend = [Double](repeating: 0, count: Site.gates.count)
        var unbarred = [Double](repeating: 0, count: Site.gates.count)
        var wreck = [Double](repeating: 0, count: Site.buildings.count)
        var burnt = [Double](repeating: 0, count: Site.buildings.count)
        var done = [Int](repeating: 0, count: Site.buildings.count)
        var seen: UInt32 = 0
        var ticks = 0
        var dice: Siege.Dice
    }

    private struct Save: Codable {
        var masonry: Masonry
        var state: State
    }

    private(set) var masonry: Masonry
    private(set) var generation = 0
    private(set) var last: Masonry.Strike?
    private var state: State
    private let seed: UInt64
    private static let plain = Masonry()
    private let base: Masonry
    private let sections: [Int: Double]
    private let gates: [Int: Double]
    private var walls = [Int]()
    private var marks = [Double]()
    private var houses = [Int]()
    private var whole = [Double]()

    init(seed: UInt64 = 1, ground: ((Double, Double) -> Double)? = nil, sections: [Int: Double] = [:], gates: [Int: Double] = [:]) {
        self.seed = seed
        self.sections = sections
        self.gates = gates
        base = ground.map { Masonry(ground: $0) } ?? MasonryLink.plain
        masonry = Masonry(seed: seed, base: base)
        state = State(dice: Siege.Dice(seed: seed, stream: 76))
        index()
        begin()
    }

    private func begin() {
        for (i, v) in sections.sorted(by: { $0.key < $1.key }) where state.sections.indices.contains(i) && v < 1 {
            let planned = min(1, max(0.4, v))
            masonry.age(structure: walls[i], at: marks[i], soundness: (planned - 0.05) / 0.95)
        }
        for (g, v) in gates.sorted(by: { $0.key < $1.key }) where state.gates.indices.contains(g) && v < 1 {
            masonry.wear(gate: g, soundness: min(1, max(0.4, v)))
        }
        if masonry.revision > 0 { measure() }
    }

    private static func sound(_ s: State) -> Bool {
        let n = Siege.sections.count, g = Site.gates.count, b = Site.buildings.count
        func part(_ v: [Double], _ count: Int, _ most: Double = 1) -> Bool { v.count == count && v.allSatisfy { $0 >= 0 && $0 <= most } }
        return part(s.sections, n) && part(s.gates, g) && part(s.buildings, b) && s.open.count == n && s.shift.count == n && s.shift.allSatisfy { $0 >= 0 && $0 < 1 << 40 }
            && part(s.sap, n) && s.dug.count == n && s.dug.allSatisfy { $0 >= 0 && $0 <= 10 } && part(s.reach, n, 1e5) && part(s.ram, g, 1000) && part(s.char, g)
            && part(s.mend, g, 1e6) && part(s.unbarred, g) && part(s.wreck, b) && part(s.burnt, b) && s.done.count == b && s.ticks >= 0 && s.ticks < 1 << 40
    }

    private func index() {
        walls = Siege.sections.map { masonry.structure(wall: $0.wall)! }
        marks = zip(Siege.sections, walls).map { section, s in masonry.structures[s].local(section.at.x, section.at.z).s }
        houses = Site.buildings.map { masonry.structure(building: $0.id)! }
        whole = houses.map { s in
            let st = masonry.structures[s]
            return (st.first..<(st.first + st.count)).reduce(0) { $0 + (masonry.cells[$1].material == .void ? 0 : masonry.cells[$1].material.packing * st.volume(($1 - st.first) % st.layers) * shelter(st, $1)) }
        }
    }

    private init(_ o: MasonryLink) {
        seed = o.seed; base = o.base; sections = o.sections; gates = o.gates
        masonry = Masonry(o.masonry)
        state = o.state; last = o.last; generation = o.generation
        walls = o.walls; marks = o.marks; houses = o.houses; whole = o.whole
    }

    func copy() -> MasonryLink { MasonryLink(self) }
    func twin() -> SiegeModule { copy() }

    func restart() {
        masonry = Masonry(seed: seed, base: base)
        state = State(dice: Siege.Dice(seed: seed, stream: 76))
        last = nil
        generation += 1
        index()
        begin()
    }

    func save() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(Save(masonry: masonry, state: state))
    }

    func resume(_ data: Data) {
        let decoder = JSONDecoder()
        decoder.userInfo[Masonry.groundKey] = base.ground
        decoder.userInfo[Masonry.baseKey] = base
        guard let saved = try? decoder.decode(Save.self, from: data), MasonryLink.sound(saved.state) else {
            restart()
            return
        }
        masonry = saved.masonry
        state = saved.state
        last = nil
        generation += 1
        index()
    }

    func standing(section: Int) -> Double { state.sections.indices.contains(section) ? state.sections[section] : 1 }
    func standing(gate: Int) -> Double { state.gates.indices.contains(gate) ? state.gates[gate] : 1 }
    func standing(building: Int) -> Double { state.buildings.indices.contains(building) ? state.buildings[building] : 1 }

    func advance(_ siege: Siege) {
        state.ticks += 1
        if state.ticks % 60 == 1 {
            masonry.wetness = min(1, max(0, siege.night.storm))
            for (g, v) in siege.night.braces.enumerated() { masonry.brace(gate: g, v) }
        }
        if state.ticks % 20 == 7 { undercut(state.ticks / 20 % 15, siege) }
        masonry.step()
        if state.ticks % 15 == 0, masonry.revision != state.seen { measure() }
    }

    private func undercut(_ wall: Int, _ siege: Siege) {
        guard let s = masonry.structure(wall: wall) else { return }
        for case let digging as SiegeDigging in siege.modules {
            for b in digging.bared(wall: wall, least: 0.8) { masonry.bare(structure: s, x: b.x, z: b.z, width: b.width, drop: b.drop, soil: b.soil) }
        }
    }

    private func measure() {
        state.seen = masonry.revision
        let breaches = masonry.breaches()
        for (i, s) in walls.enumerated() where masonry.structures[s].stamp > 0 {
            let st = masonry.structures[s]
            if breaches.contains(where: { b in
                b.structure == s && b.width >= MasonryLink.openWidth && b.difficulty <= MasonryLink.openDifficulty
                    && abs(st.local(b.x, b.z).s - marks[i]) <= b.width / 2 + 4
            }) { state.open[i] = true }
            state.sections[i] = state.open[i] ? 0 : soundness(st, marks[i])
        }
        for g in Site.gates.indices { measure(gate: g) }
        for (b, s) in houses.enumerated() where masonry.structures[s].stamp > 0 {
            let st = masonry.structures[s]
            var volume = 0.0, strength = 0.0
            for i in st.first..<(st.first + st.count) where masonry.cells[i].alive {
                let cell = masonry.cells[i], v = Double(cell.fill) * cell.material.packing * st.volume((i - st.first) % st.layers) * shelter(st, i)
                volume += v
                strength += v * Double(cell.strength)
            }
            state.buildings[b] = volume <= 0 ? 0 : min(1, volume / whole[b]) * (0.2 + 0.8 * strength / volume)
        }
    }

    private func measure(gate g: Int) {
        guard let v = masonry.gate(g) else { return }
        if v.integrity > 0 { state.gates[g] = state.unbarred[g] >= 1 ? 0 : max(0.01, v.integrity * (1 - state.unbarred[g])) }
        else { state.gates[g] = choked(v) ? 0.05 : 0 }
    }

    private func shelter(_ st: Masonry.Structure, _ i: Int) -> Double { 3 * st.split(i).1 < st.rows ? 0.3 : 1 }

    private func choked(_ v: Masonry.GateState) -> Bool { v.rubble >= 1.4 && v.width < 1 }

    private func soundness(_ st: Masonry.Structure, _ mark: Double) -> Double {
        let mid = Int(mark / st.length)
        var share = [Double]()
        for c in max(0, mid - 4)...min(st.columns - 1, mid + 4) {
            var have = 0.0, born = 0.0
            for r in 0..<st.walkRows { for d in 0..<st.layers {
                let cell = masonry.cells[st.at(c, r, d)]
                guard cell.material != .void else { continue }
                born += st.depths[d]
                if cell.alive { have += st.depths[d] * Double(cell.fill) * Double(1 - 0.4 * cell.crack) }
            } }
            if born > 0 { share.append(have / born) }
        }
        guard share.count >= 3 else { return 1 }
        let least = (0...(share.count - 3)).map { (share[$0] + share[$0 + 1] + share[$0 + 2]) / 3 }.min() ?? 1
        return min(1, 0.05 + 0.95 * least)
    }

    private func normal() -> Double { (-2 * log(max(1e-12, state.dice.next()))).squareRoot() * cos(2 * Double.pi * state.dice.next()) }

    func strike(_ hit: Siege.Blow, _ siege: Siege) {
        guard hit.mass.isFinite, hit.speed.isFinite, hit.damage.isFinite, hit.y.isFinite, hit.at.x.isFinite, hit.at.z.isFinite else { return }
        let hit = Siege.Blow(target: hit.target, source: hit.source, at: hit.at, y: hit.y, mass: min(5000, max(0, hit.mass)), speed: min(200, max(0, hit.speed)), damage: min(4, max(0, hit.damage)))
        switch hit.target {
        case .section(let i): if state.sections.indices.contains(i), !state.open[i] { wall(i, hit, siege) }
        case .gate(let g): if state.gates.indices.contains(g) { gate(g, hit) }
        case .building(let b): if state.buildings.indices.contains(b) { house(b, hit, siege) }
        }
    }

    private func wall(_ i: Int, _ hit: Siege.Blow, _ siege: Siege) {
        let thick = max(1, siege.night.thick.indices.contains(i) ? siege.night.thick[i] : 1)
        let st = masonry.structures[walls[i]]
        if hit.source == .sap || hit.source == .machine, hit.mass > 0, hit.speed <= 0 {
            let tamped = state.sap[i] >= 0.5
            let c = st.column(marks[i]) ?? st.columns / 2
            let p = st.point(marks[i], tamped ? st.thickness * 0.45 : -0.2)
            masonry.blast(x: p.x, y: st.bottom(c, 0) + 0.8, z: p.z, powder: hit.mass / thick, tamped: tamped)
        } else if hit.source == .shell || hit.speed > 0 {
            throwAt(st, i, mass: hit.mass > 0 ? hit.mass : MasonryLink.shellMass, speed: (hit.speed > 0 ? hit.speed : MasonryLink.shellSpeed) / thick.squareRoot())
        } else {
            sap(i, max(0, hit.damage) / thick)
        }
    }

    private func throwAt(_ st: Masonry.Structure, _ i: Int, mass: Double, speed: Double) {
        let shifts = [0.0, -1.2, 1.2, -2.2, 2.2]
        let s = min(st.span - 0.5, max(0.5, marks[i] + shifts[state.shift[i] % 5] + normal() * MasonryLink.spread))
        let p = st.point(s, 0), foot = st.bottom(st.column(s) ?? 0, 0)
        let bank = max(masonry.footing(p.x + st.ox * 1.5, p.z + st.oz * 1.5).height, masonry.footing(p.x + st.ox * 4, p.z + st.oz * 4).height - 1.5)
        let y = max(foot + 2.8 + normal() * MasonryLink.spread * 0.7, bank + 0.8)
        func path(_ a: Double) -> (x: Double, y: Double, z: Double) { (-st.ox * cos(a), -sin(a), -st.oz * cos(a)) }
        let lob = MasonryLink.lobs.first { a in
            let d = path(a)
            return masonry.trace(from: (p.x - d.x * 12, y - d.y * 12, p.z - d.z * 12), to: (p.x + d.x * 20, y + d.y * 20, p.z + d.z * 20))?.structure == st.id
        }
        if !fling((p.x, y, p.z), path(lob ?? MasonryLink.descent), mass, speed) || lob == nil { state.shift[i] += 1 }
    }

    private func fling(_ p: (x: Double, y: Double, z: Double), _ d: (x: Double, y: Double, z: Double), _ mass: Double, _ speed: Double) -> Bool {
        last = nil
        guard let hit = masonry.trace(from: (p.x - d.x * 12, p.y - d.y * 12, p.z - d.z * 12), to: (p.x + d.x * 20, p.y + d.y * 20, p.z + d.z * 20)) else { return false }
        last = masonry.impact(Masonry.Shot(mass: mass, x: hit.x, y: hit.y, z: hit.z, vx: d.x * speed, vy: d.y * speed, vz: d.z * speed))
        return hit.structure != nil
    }

    private func sap(_ i: Int, _ damage: Double) {
        guard damage > 0 else { return }
        state.sap[i] = min(1, state.sap[i] + damage)
        let step = Int(state.sap[i] * 10)
        guard step > state.dug[i] else { return }
        state.dug[i] = step
        let s = walls[i], st = masonry.structures[s], p = st.point(marks[i], 0)
        masonry.undermine(structure: s, x: p.x, z: p.z, width: state.reach[i], depth: st.thickness * Double(step) / 10 + 0.1, propped: true)
        if step >= 10 {
            masonry.burnProps(structure: s)
            state.sap[i] = 0.5
            state.dug[i] = 5
            state.reach[i] += 4
        }
    }

    private func gate(_ g: Int, _ hit: Siege.Blow) {
        guard let v = masonry.gate(g), let s = masonry.structure(gate: g) else { return }
        let st = masonry.structures[s]
        let middle = st.point(st.span / 2, 0)
        if v.integrity <= 0 {
            if choked(v), hit.damage > 0 { masonry.clearRubble(x: middle.x - st.ox, z: middle.z - st.oz, radius: 4, volume: hit.damage * 14) }
            return
        }
        if hit.source == .sap || hit.source == .machine, hit.mass > 0, hit.speed <= 0 {
            masonry.blast(x: middle.x + st.ox * 0.4, y: st.lift + 1, z: middle.z + st.oz * 0.4, powder: hit.mass, tamped: false)
        } else if hit.source == .shell {
            let q = st.point(st.span / 2 + normal() * 1.6, 0), flat = cos(MasonryLink.descent)
            _ = fling((q.x, st.lift + 2 + normal() * 0.9, q.z), (-st.ox * flat, -sin(MasonryLink.descent), -st.oz * flat),
                      hit.mass > 0 ? hit.mass : MasonryLink.shellMass, hit.speed > 0 ? hit.speed : MasonryLink.shellSpeed)
        } else if hit.source == .fire {
            let before = state.char[g]
            state.char[g] = min(1, before + max(0, hit.damage))
            if Int(before * 40) != Int(state.char[g] * 40) { for i in st.first..<(st.first + st.count) { masonry.weaken(cell: i, strength: 1 - state.char[g]) } }
        } else if hit.mass > 0, hit.speed > 0 {
            masonry.ram(gate: g, mass: hit.mass, speed: hit.speed, offset: normal() * 0.3)
        } else {
            state.ram[g] = min(4 * MasonryLink.ramBlows, state.ram[g] + max(0, hit.damage) * MasonryLink.ramBlows)
            while state.ram[g] >= 1 {
                state.ram[g] -= 1
                masonry.ram(gate: g, mass: MasonryLink.ramMass, speed: MasonryLink.ramSpeed, offset: normal() * 0.3)
            }
        }
    }

    private func house(_ b: Int, _ hit: Siege.Blow, _ siege: Siege) {
        let st = masonry.structures[houses[b]], at = Site.buildings[b].at
        if hit.source == .sap || hit.source == .machine, hit.mass > 0, hit.speed <= 0 {
            masonry.blast(x: at.x, y: st.lift + 1, z: at.z, powder: hit.mass, tamped: false)
        } else if hit.source == .shell || hit.speed > 0 {
            let from = siege.night.engines.filter { $0.health > 0 }.min { (hypot($0.at.x - at.x, $0.at.z - at.z), $0.id) < (hypot($1.at.x - at.x, $1.at.z - at.z), $1.id) }?.at ?? Site.Spot(at.x, at.z + 40)
            let l = max(0.1, hypot(at.x - from.x, at.z - from.z)), flat = cos(MasonryLink.descent)
            let dx = (at.x - from.x) / l, dz = (at.z - from.z) / l, wide = 0.9 * (st.span * abs(st.uz * dx - st.ux * dz) + st.thickness * abs(st.oz * dx - st.ox * dz))
            let deep = 0.9 * (st.span * abs(st.ux * dx + st.uz * dz) + st.thickness * abs(st.ox * dx + st.oz * dz))
            var p = (x: at.x, y: st.lift + 1, z: at.z)
            let d = (x: dx * flat, y: -sin(MasonryLink.descent), z: dz * flat)
            for _ in 0..<6 {
                let a = (state.dice.next() - 0.5) * wide, far = (state.dice.next() - 0.5) * deep
                p = (at.x - dz * a + dx * far, st.lift + (0.15 + 0.6 * state.dice.next()) * Site.buildings[b].height, at.z + dx * a + dz * far)
                if masonry.trace(from: (p.x - d.x * 12, p.y - d.y * 12, p.z - d.z * 12), to: (p.x + d.x * 20, p.y + d.y * 20, p.z + d.z * 20))?.structure == st.id { break }
            }
            let mass = hit.mass > 0 ? hit.mass : MasonryLink.shellMass, speed = hit.speed > 0 ? hit.speed : MasonryLink.shellSpeed
            guard fling(p, d, mass, speed) else { return }
            state.wreck[b] = min(1, state.wreck[b] + 0.5 * mass * speed * speed / MasonryLink.frame(Site.buildings[b]))
            unroof(b, st, last.map { ($0.x, $0.z) } ?? (p.x, p.z))
            loosen(b, st)
        } else {
            if hit.source == .fire { state.burnt[b] = min(1, state.burnt[b] + max(0, hit.damage)) } else { state.wreck[b] = min(1, state.wreck[b] + max(0, hit.damage)) }
            loosen(b, st)
        }
    }

    static func upper(_ st: Masonry.Structure, _ i: Int, _ m: Masonry.Material) -> Bool { m == .roof || 5 * st.split(i).1 >= 3 * st.rows }

    private func unroof(_ b: Int, _ st: Masonry.Structure, _ at: (x: Double, z: Double)) {
        let high = (st.first..<(st.first + st.count)).filter { masonry.cells[$0].material != .void && MasonryLink.upper(st, $0, masonry.cells[$0].material) }
        let left = high.filter { masonry.cells[$0].alive }
        let due = Int((Double(high.count) * min(1, 1.25 * state.wreck[b])).rounded(.up)) - (high.count - left.count)
        guard due > 0 else { return }
        let near = left.map { i -> (Double, Int) in
            let (c, _, d) = st.split(i), q = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
            return (hypot(q.x - at.x, q.z - at.z), i)
        }.sorted { $0 < $1 }
        masonry.drop(cells: near.prefix(due).map(\.1))
    }

    private func loosen(_ b: Int, _ st: Masonry.Structure) {
        let step = Int(state.wreck[b] * 40) * 41 + Int(state.burnt[b] * 40)
        guard step != state.done[b] else { return }
        state.done[b] = step
        for i in st.first..<(st.first + st.count) where masonry.cells[i].alive {
            masonry.weaken(cell: i, strength: (1 - state.wreck[b]) * (1 - (masonry.cells[i].material.isTimber ? 1 : MasonryLink.scorch) * state.burnt[b]))
        }
    }

    func mend(gate g: Int, by amount: Double) {
        guard state.gates.indices.contains(g), amount > 0, amount.isFinite, let v = masonry.gate(g) else { return }
        defer { measure(gate: g) }
        state.mend[g] += amount
        if state.unbarred[g] > 0 {
            state.unbarred[g] = 0
            masonry.setGate(g, open: false)
        }
        if v.integrity > 0 {
            guard state.mend[g] >= 0.01 else { return }
            masonry.repair(gate: g, amount: state.mend[g])
            state.char[g] = max(0, state.char[g] - state.mend[g])
            state.mend[g] = 0
        } else if state.mend[g] >= 0.25, !choked(v) {
            if masonry.rehang(gate: g, soundness: state.mend[g]) {
                state.mend[g] = 0
                state.char[g] = 0
                state.ram[g] = 0
            }
        }
    }

    func unbar(gate g: Int, by amount: Double) {
        guard state.gates.indices.contains(g), amount > 0, amount.isFinite, state.gates[g] > 0 else { return }
        state.unbarred[g] = min(1, state.unbarred[g] + amount)
        if state.unbarred[g] >= 1 { masonry.setGate(g, open: true) }
        measure(gate: g)
    }

    @discardableResult func shut(gate g: Int) -> Bool {
        guard state.gates.indices.contains(g), let v = masonry.gate(g), v.integrity > 0 else { return false }
        guard state.unbarred[g] > 0 else { return v.standing }
        guard v.rubble <= 0.3 else { return false }
        state.unbarred[g] = 0
        masonry.setGate(g, open: false)
        measure(gate: g)
        return true
    }

    func choked(gate g: Int) -> Bool {
        guard state.gates.indices.contains(g), state.gates[g] <= 0.05, let v = masonry.gate(g) else { return false }
        return v.integrity <= 0 && choked(v)
    }

    @discardableResult func clear(gate g: Int, by amount: Double) -> Double {
        guard state.gates.indices.contains(g) else { return 0 }
        let taken = masonry.clearRubble(gate: g, heaped: amount)
        if taken > 0 { measure(gate: g) }
        return taken
    }

    func mend(section i: Int, by amount: Double) {
        guard state.sections.indices.contains(i), !state.open[i], amount > 0, amount.isFinite else { return }
        let st = masonry.structures[walls[i]], p = st.point(marks[i], st.thickness / 2)
        masonry.repair(x: p.x, y: st.bottom(st.column(marks[i]) ?? 0, 0) + 3, z: p.z, radius: 5, amount: amount)
    }

}
