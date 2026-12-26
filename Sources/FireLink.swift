import Foundation

final class FireLink: SiegeFire, SiegeClock {
    typealias Point = SIMD3<Double>

    struct Conditions: Equatable {
        var rain = 0.0
        var wind = SIMD2<Double>(3, 1)
        var gust = 0.0
        var temperature = 7.0
        var damp = 0.25
    }

    struct Ember: Equatable {
        var from: Point
        var to: Point
        var born: Double
        var lands: Double

        func at(_ now: Double) -> Point {
            let t = min(1, max(0, (now - born) / max(0.01, lands - born)))
            return from + (to - from) * t
        }
    }

    struct Part: Equatable {
        var cell: Int
        var structure: Int
        var part: Fire.Part
        var stuff: Fire.Stuff
        var position: Point
        var size: Double
        var char: Double
        var glow: Double
        var lit: Double
        var fallen: Bool
        var open: Bool
    }

    struct Ruin: Equatable {
        var structure: Int
        var kind: Fire.Kind
        var position: Point
        var stage: Fire.Stage
        var burning: Double
        var flame: Double
        var roof: Double
        var frame: Double
        var smoke: Double
        var flashed: Bool
        var collapsed: Bool
    }

    struct Picture {
        var generation = 0
        var beat = 0
        var time = 0.0
        var flames = [Fire.Flame]()
        var lights = [Fire.Light]()
        var embers = [Ember]()
        var torches = [Point]()
        var parts = [Part]()
        var ruins = [Ruin]()
        var smokeRevision = 0
        var smoke = [SIMD4<Float>]()
        var wind = SIMD2<Double>(0, 0)
        var rain = 0.0
    }

    static let version = 2
    static let every = 30
    static let phase = 7
    static let first = 300.0
    static let torch = 900.0
    static let patience = 45.0
    static let pitchLimit = 3
    static let spotLimit = 40
    static let torchLimit = 6
    static let sparkLimit = 512
    static let strongest = 5000.0
    static let beat = 60
    static let most = 2000
    static let ruined = 0.35

    private struct Effort: Codable, Equatable {
        var work = 0.0
        var torches = 0
        var pitch = 0
        var tick = -1000
        var span = 1
    }

    private struct Spot: Codable, Equatable {
        var x: Double
        var z: Double
        var effort = Effort()
    }

    private struct Gear: Codable, Equatable {
        var engine: Int
        var structure: Int
        var x: Double
        var z: Double
    }

    private struct Change: Codable, Equatable {
        var due: Int
        var gates = [Int]()
        var sections = [Int]()
    }

    private struct State: Codable, Equatable {
        var ticks = 0
        var begun = false
        var air = AirState()
        var houses = [Effort](repeating: Effort(), count: Site.buildings.count)
        var spots = [Spot]()
        var poured = 0
        var open = [Bool](repeating: false, count: Site.gates.count)
        var breached = [Bool](repeating: false, count: Siege.sections.count)
        var gates = [Int](repeating: -1, count: Site.gates.count)
        var gear = [Gear]()
        var change: Change?
        var doors = [Double](repeating: 1, count: Site.gates.count)
        var mended = [Double](repeating: 0, count: Site.gates.count)
        var stood = [Double](repeating: 1, count: Site.buildings.count)
        var pulled = [Double](repeating: 0, count: Site.buildings.count)
        var razed = [Double](repeating: -1, count: Site.buildings.count)
    }

    private struct Save: Codable {
        var version: Int
        var fire: Fire
        var state: State
    }

    private(set) var fire: Fire
    private(set) var generation = 0
    var conditions: (Siege) -> Conditions = FireLink.usual
    private var state = State()
    private let seed: UInt64
    private let air = Air()
    private var houses = [Int]()
    private var beat = 0
    private var shown: Picture?
    private var events = [Fire.Event]()

    init(seed: UInt64 = 1) {
        self.seed = seed
        air.ground = { Float(Smoke.terrain(Double($0), Double($1))) }
        fire = Fire(seed: seed)
        begin()
    }

    private init(copying other: FireLink) {
        seed = other.seed
        air.ground = other.air.ground
        air.restore(other.air.state)
        let air = self.air
        fire = Fire(copying: other.fire) { air.wind(x: $0, y: $1, z: $2) }
        generation = other.generation
        conditions = other.conditions
        state = other.state
        houses = other.houses
        beat = other.beat
        shown = other.shown
        events = other.events
    }

    func twin() -> SiegeModule { FireLink(copying: self) }

    static func usual(_ siege: Siege) -> Conditions {
        let storm = siege.night.storm.isFinite ? min(1, max(0, siege.night.storm)) : 0
        let way = siege.night.wind.isFinite ? siege.night.wind : 0
        let speed = 2 + 8 * storm
        return Conditions(rain: 12 * max(0, storm - 0.35) / 0.65, wind: SIMD2(sin(way), cos(way)) * speed, gust: storm, temperature: 8 - 3 * storm, damp: 0.2 + 0.7 * storm)
    }

    private func begin() {
        for g in Site.gates where g.kind != .ramp { hang(g) }
        settle()
    }

    private func hang(_ g: Site.Gate) {
        let turned = g.side == .west || g.side == .east
        state.gates[g.id] = fire.add(.gate(g.id), x: g.at.x, z: g.at.z, heading: turned ? Double.pi / 2 : 0, size: g.width / 6.4)
    }

    private func rebuild(_ siege: Siege) {
        for g in Site.gates where state.gates[g.id] >= 0 && siege.night.gates.indices.contains(g.id) && siege.night.gates[g.id].isFinite {
            let old = state.gates[g.id], was = state.doors[g.id], now = min(1, max(0, siege.night.gates[g.id]))
            state.doors[g.id] = now
            guard fire.structures[old].startedAt >= 0 else { state.mended[g.id] = 0; continue }
            let hung = was <= 0 && now > 0
            if now > was { state.mended[g.id] = min(1, state.mended[g.id] + now - was) }
            if hung || (now > 0 && state.mended[g.id] >= 0.5 && alight(old) == 0) {
                fire.remove(old)
                hang(g)
                state.mended[g.id] = 0
            }
        }
        for b in Site.buildings.indices where houses[b] >= 0 && siege.night.places.indices.contains(b) && siege.night.places[b].standing.isFinite {
            let now = min(1, max(0, siege.night.places[b].standing)), lost = state.stood[b] - now
            state.stood[b] = now
            guard state.razed[b] < 0 else { continue }
            if lost > 0, alight(houses[b]) <= 0.02 { state.pulled[b] = min(1, state.pulled[b] + lost) }
            if now <= FireLink.ruined, state.pulled[b] >= 0.3 {
                state.razed[b] = frame(houses[b])
                fire.topple(houses[b])
            }
        }
    }

    private func settle() {
        air.restore(state.air)
        let air = self.air
        fire.wind = { air.wind(x: $0, y: $1, z: $2) }
        houses = Site.buildings.map { fire.structure(building: $0.id) ?? -1 }
        fire.smoke.warm()
        if let change = state.change { plan(change) }
        events.removeAll()
        shown = nil
        beat += 1
    }

    func restart() {
        fire = Fire(seed: seed)
        state = State()
        generation += 1
        begin()
    }

    func save() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        state.air = air.state
        return try? encoder.encode(Save(version: FireLink.version, fire: fire, state: state))
    }

    func resume(_ data: Data) {
        guard let saved = try? JSONDecoder().decode(Save.self, from: data), saved.version == FireLink.version, sound(saved) else {
            restart()
            return
        }
        fire = saved.fire
        state = saved.state
        generation += 1
        settle()
    }

    private func sound(_ s: Save) -> Bool {
        let v = s.state, pieces = s.fire.structures.indices
        func fine(_ e: Effort) -> Bool {
            (0...1e9).contains(e.work) && (0...10000).contains(e.torches) && (0...10000).contains(e.pitch) && (-1000...v.ticks).contains(e.tick) && (1...FireLink.beat).contains(e.span)
        }
        func share(_ a: [Double], _ n: Int, _ low: Double = 0) -> Bool { a.count == n && a.allSatisfy { (low...1).contains($0) } }
        func near(_ x: Double, _ z: Double) -> Bool { abs(x) <= 1e4 && abs(z) <= 1e4 }
        guard (0...(1 << 40)).contains(v.ticks), (0...FireLink.spotLimit).contains(v.poured) else { return false }
        guard v.houses.count == Site.buildings.count, v.houses.allSatisfy(fine), v.spots.count <= 64, v.spots.allSatisfy({ near($0.x, $0.z) && fine($0.effort) }) else { return false }
        guard v.open.count == Site.gates.count, v.gates.count == Site.gates.count, v.breached.count == Siege.sections.count,
              Site.gates.allSatisfy({ g in v.gates[g.id] == -1 ? g.kind == .ramp : pieces.contains(v.gates[g.id]) && s.fire.structures[v.gates[g.id]].kind == .gate(g.id) }) else { return false }
        guard v.gear.count <= 4096, Set(v.gear.map(\.engine)).count == v.gear.count, v.gear.allSatisfy({ pieces.contains($0.structure) && near($0.x, $0.z) }) else { return false }
        if let c = v.change {
            guard (v.ticks...(v.ticks + 60)).contains(c.due), Set(c.gates).count == c.gates.count, Set(c.sections).count == c.sections.count,
                  c.gates.allSatisfy(Site.gates.indices.contains), c.sections.allSatisfy(Siege.sections.indices.contains) else { return false }
        }
        guard share(v.doors, Site.gates.count), share(v.mended, Site.gates.count), share(v.stood, Site.buildings.count),
              share(v.pulled, Site.buildings.count), share(v.razed, Site.buildings.count, -1) else { return false }
        let a = v.air, wide = 2 * Air.wrap
        guard abs(a.blow.x) <= 60, abs(a.blow.y) <= 60, (0...1).contains(a.gust), (0...wide).contains(a.phase), abs(a.travel.x) <= wide, abs(a.travel.y) <= wide else { return false }
        return Site.buildings.allSatisfy { s.fire.structure(building: $0.id) != nil }
    }

    func advance(_ siege: Siege) {
        state.ticks += 1
        if !state.begun || state.ticks % 60 == 22 { follow(siege) }
        if let change = state.change, state.ticks >= change.due {
            fire.smoke.adopt()
            state.change = nil
        }
        guard state.ticks % FireLink.every == FireLink.phase else { return }
        fire.step()
        beat += 1
        let fresh = fire.drain()
        if !fresh.isEmpty {
            events += fresh
            if events.count > FireLink.sparkLimit { events.removeFirst(events.count - FireLink.sparkLimit) }
        }
    }

    private func plan(_ c: Change) {
        fire.smoke.plan(gates: Dictionary(c.gates.map { ($0, state.open[$0] ? 1 : 0) }, uniquingKeysWith: { $1 }),
                        breaches: c.sections.map { SIMD4(Siege.sections[$0].at.x, Siege.sections[$0].at.z, 5, 1) })
    }

    private func follow(_ siege: Siege) {
        let raw = conditions(siege), dt: Float = state.begun ? 1 : 1000
        func tame(_ v: Double, _ low: Double, _ high: Double, _ blank: Double) -> Double { v.isFinite ? min(high, max(low, v)) : blank }
        let blow = SIMD2<Float>(Float(tame(raw.wind.x, -40, 40, 0)), Float(tame(raw.wind.y, -40, 40, 0)))
        if state.begun {
            air.update(blow: blow, gust: Float(tame(raw.gust, 0, 1, 0)), dt: dt)
        } else {
            air.restore(AirState(blow: blow, gust: Float(tame(raw.gust, 0, 1, 0))))
        }
        let ease = state.begun ? 1.0 / 60 : 1
        fire.sky.rain += (tame(raw.rain, 0, 100, 0) - fire.sky.rain) * ease
        if fire.sky.rain < 0.01 { fire.sky.rain = 0 }
        fire.sky.temperature += (tame(raw.temperature, -30, 45, 7) - fire.sky.temperature) * ease
        fire.sky.damp += (tame(raw.damp, 0, 1, 0.25) - fire.sky.damp) * ease
        state.begun = true
        rebuild(siege)
        if state.change == nil {
            var change = Change(due: state.ticks + 60)
            for g in state.open.indices where Site.gates[g].kind != .ramp && siege.night.gates.indices.contains(g) && (siege.night.gates[g] <= 0) != state.open[g] {
                state.open[g].toggle()
                change.gates.append(g)
            }
            for s in state.breached.indices where !state.breached[s] && siege.night.sections.indices.contains(s) && siege.night.sections[s] <= 0 {
                state.breached[s] = true
                change.sections.append(s)
            }
            if !change.gates.isEmpty || !change.sections.isEmpty {
                state.change = change
                plan(change)
            }
        }
        for e in siege.night.engines where e.at.x.isFinite && e.at.z.isFinite {
            if let i = state.gear.firstIndex(where: { $0.engine == e.id }) {
                guard hypot(state.gear[i].x - e.at.x, state.gear[i].z - e.at.z) > 0.5 else { continue }
                state.gear[i].x = e.at.x
                state.gear[i].z = e.at.z
                fire.move(state.gear[i].structure, x: e.at.x, z: e.at.z, heading: 0)
            } else {
                state.gear.append(Gear(engine: e.id, structure: fire.add(.thrower, x: e.at.x, z: e.at.z), x: e.at.x, z: e.at.z))
            }
        }
    }

    func ignite(_ at: Site.Spot, heat: Double, building: Int?, _ siege: Siege) {
        guard at.x.isFinite, at.z.isFinite, heat.isFinite, heat > 0 else { return }
        let power = min(heat, FireLink.strongest)
        if let b = building {
            guard houses.indices.contains(b), houses[b] >= 0 else { return }
            var effort = state.houses[b]
            press(&effort, power, houses[b], indoors(houses[b], at))
            state.houses[b] = effort
            return
        }
        guard inside(at) else { return }
        let now = state.ticks
        state.spots.removeAll { now - $0.effort.tick > 7200 }
        var i = state.spots.firstIndex { hypot($0.x - at.x, $0.z - at.z) < 3 }
        if i == nil {
            guard state.spots.count < 64 else { return }
            state.spots.append(Spot(x: at.x, z: at.z, effort: Effort()))
            i = state.spots.count - 1
        }
        var effort = state.spots[i!].effort
        press(&effort, power, nil, ground(at, 1.2))
        state.spots[i!].effort = effort
    }

    private func press(_ e: inout Effort, _ power: Double, _ house: Int?, _ p: Point) {
        let gap = state.ticks - e.tick
        if gap > 0 { e.span = gap > FireLink.beat ? 1 : gap }
        e.tick = state.ticks
        e.work += power * Double(e.span) / Siege.rate
        let due = FireLink.first + FireLink.torch * Double(e.torches + e.pitch)
        guard e.work >= due else { return }
        e.work = due
        if let house, alight(house) > 0.1 { e.torches += 1; return }
        let near = fire.torches.filter { house != nil ? fire.cells[$0.cell].structure == house : hypot(fire.cells[$0.cell].x - p.x, fire.cells[$0.cell].z - p.z) < 5 }.count
        let tried = Double(e.torches) * FireLink.torch / 150
        let thrown = near < FireLink.torchLimit ? fire.throwTorch(at: p) : 0
        let useless = thrown == nil
        let caught = house.map { h in fire.range(h).contains { fire.cells[$0].lit > 0 } } ?? false
        if (useless || tried >= (caught ? 2 : 1) * FireLink.patience), e.pitch < (house == nil ? 1 : FireLink.pitchLimit), state.poured < FireLink.spotLimit {
            fire.throwPitch(at: house == nil ? ground(Site.Spot(p.x, p.z), 0) : p, kilograms: 4, lit: true)
            state.poured += 1
            e.pitch += 1
        } else {
            e.torches += 1
        }
    }

    private func indoors(_ s: Int, _ at: Site.Spot) -> Point {
        var best = Point(fire.structures[s].x, fire.structures[s].y + 1, fire.structures[s].z), score = Double.infinity
        for i in fire.range(s) {
            let c = fire.cells[i]
            guard c.virgin > 0.1 * c.fuel, c.part == .contents || c.part == .wall else { continue }
            let d = hypot(c.x - at.x, c.z - at.z) + (c.part == .contents ? 0 : 20) + max(0, c.y)
            if d < score { score = d; best = Point(c.x, c.h, c.z) }
        }
        return best
    }

    private func inside(_ at: Site.Spot) -> Bool {
        at.x >= Smoke.west && at.z >= Smoke.north && at.x <= Smoke.west + Double(Smoke.nx) * Smoke.cell && at.z <= Smoke.north + Double(Smoke.nz) * Smoke.cell
    }

    private func ground(_ at: Site.Spot, _ above: Double) -> Point { Point(at.x, Smoke.terrain(at.x, at.z) + above, at.z) }

    func heat(_ at: Site.Spot) -> Double { at.x.isFinite && at.z.isFinite && fire.burning ? heat(ground(at, 1.4), breath: false) : 0 }
    func smoke(_ at: Site.Spot) -> Double { at.x.isFinite && at.z.isFinite && !fire.asleep ? smoke(ground(at, 1.6)) : 0 }

    func heat(_ p: Point, breath: Bool = true) -> Double {
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return 0 }
        let r = fire.reading(at: p, breath: breath)
        return min(1, max(0, max((r.radiant - 2.5) / 17.5, (r.temperature - 60) / 140)))
    }

    func away(_ at: Site.Spot) -> Site.Spot? {
        guard at.x.isFinite, at.z.isFinite, !fire.asleep else { return nil }
        let here = heat(ground(at, 1.4))
        guard here > 0 else { return nil }
        var best = here, way: Site.Spot?
        for reach in [6.0, 15] {
            for k in 0..<8 {
                let a = Double(k) * .pi / 4, v = heat(ground(Site.Spot(at.x + sin(a) * reach, at.z + cos(a) * reach), 1.4))
                if v < best - 1e-6 { best = v; way = Site.Spot(sin(a), cos(a)) }
            }
            if way != nil { return way }
        }
        return way
    }

    func smoke(_ p: Point) -> Double {
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return 0 }
        var thick = Smoke.extinction(fire.smoke.sample(p.x, p.y, p.z))
        if let s = fire.shelter(p) { thick += fire.structures[s].murk * 6 }
        return min(1, max(0, 1 - exp(-thick * 10)))
    }

    func burning(building: Int) -> Double { houses.indices.contains(building) && houses[building] >= 0 ? alight(houses[building]) : 0 }

    func soundness(building: Int) -> Double {
        guard houses.indices.contains(building), houses[building] >= 0 else { return 1 }
        return state.razed[building] >= 0 ? state.razed[building] : frame(houses[building])
    }

    func soundness(gate: Int) -> Double { state.gates.indices.contains(gate) && state.gates[gate] >= 0 ? frame(state.gates[gate]) : 1 }

    func soundness(engine: Int) -> Double { state.gear.first { $0.engine == engine }.map { frame($0.structure) } ?? 1 }

    func add(_ kind: Fire.Kind, at: Site.Spot, heading: Double = 0, length: Double? = nil, moisture: Double? = nil) -> Int? {
        guard inside(at), heading.isFinite, abs(heading) < 1000, fire.structures.count < FireLink.most else { return nil }
        let born: Double
        switch kind {
        case .building, .gate: return nil
        case .palisade: born = 6
        case .mantlet: born = 2.4
        case .stakes, .barricade, .hedge, .gabion, .shoring: born = 3
        default: born = length ?? 1
        }
        let long = length ?? born
        guard long.isFinite, long > 0 else { return nil }
        return fire.add(kind, x: at.x, z: at.z, heading: heading, size: min(10, max(0.1, long / born)), moisture: moisture.map { $0.isFinite ? min(2, max(0, $0)) : 0.15 })
    }

    func remove(_ id: Int) {
        guard loose(id) else { return }
        fire.remove(id)
    }

    func burnt(_ id: Int) -> Double {
        guard loose(id), fire.structures[id].startedAt >= 0 else { return 0 }
        let frames = fire.range(id).contains { fire.cells[$0].part != .contents && fire.cells[$0].part != .ground && fire.cells[$0].part != .crown }
        if frames { return 1 - frame(id) }
        var have = 0.0, born = 0.0
        for i in fire.range(id) { have += fire.cells[i].virgin; born += fire.cells[i].fuel }
        return born > 0 ? min(1, max(0, 1 - have / born)) : 0
    }

    func holds(_ id: Int, at: Site.Spot) -> Bool { loose(id) && hypot(fire.structures[id].x - at.x, fire.structures[id].z - at.z) <= 0.5 }

    func burning(_ id: Int) -> Double { loose(id) ? alight(id) : 0 }

    private func loose(_ id: Int) -> Bool {
        guard fire.structures.indices.contains(id), !fire.structures[id].gone, !state.gear.contains(where: { $0.structure == id }) else { return false }
        switch fire.structures[id].kind {
        case .building, .gate: return false
        default: return true
        }
    }

    private func alight(_ s: Int) -> Double {
        let st = fire.structures[s]
        guard st.heat > 20 else { return 0 }
        return min(1, max(0.03, st.heat / (400 * st.width * st.depth)))
    }

    private func frame(_ s: Int) -> Double {
        guard fire.structures[s].startedAt >= 0 else { return 1 }
        var have = 0.0, born = 0.0
        for i in fire.range(s) {
            let c = fire.cells[i]
            guard c.part != .contents, c.part != .ground, c.part != .crown else { continue }
            let weight = c.part == .post ? 2 * c.fuel : c.fuel
            born += weight
            if !c.fallen { have += weight * min(1, max(0, c.strength)) }
        }
        return born > 0 ? min(1, have / born) : 1
    }

    func transmission(from a: Point, to b: Point) -> Double {
        let d = b - a
        guard (d * d).sum().isFinite, (d * d).sum() < 4e6 else { return 1 }
        return fire.transmission(from: a, to: b)
    }

    func douse(at p: Point, kilograms: Double, radius: Double = 1.5) {
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite, kilograms.isFinite, radius.isFinite, kilograms > 0, radius > 0 else { return }
        fire.throwWater(at: p, kilograms: min(kilograms, 5000), radius: min(radius, 20))
    }

    func dust(at p: Point, grams: Double) {
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite, grams.isFinite, grams > 0, inside(Site.Spot(p.x, p.z)) else { return }
        fire.raiseDust(at: p, grams: min(grams, 1e6))
    }

    func breathe(from: Point, direction: Point, heat: Double, duration: Double, reach: Double = 28, spread: Double = 0.16) -> Int? {
        let length = (direction * direction).sum().squareRoot()
        guard from.x.isFinite, from.y.isFinite, from.z.isFinite, length.isFinite, length > 1e-6, heat.isFinite, heat > 0,
              duration.isFinite, duration > 0, reach.isFinite, reach > 0, spread.isFinite, spread > 0, fire.breaths.count < 8 else { return nil }
        return fire.breathe(from: from, direction: direction, heat: min(heat, 1e5), duration: min(duration, 30), reach: min(reach, 80), spread: min(spread, 1))
    }

    @discardableResult
    func aimBreath(_ id: Int, from: Point, direction: Point) -> Bool {
        let length = (direction * direction).sum().squareRoot()
        guard from.x.isFinite, from.y.isFinite, from.z.isFinite, length.isFinite, length > 1e-6, fire.breaths.contains(where: { $0.id == id }) else { return false }
        fire.aimBreath(id, from: from, direction: direction)
        return true
    }

    func endBreath(_ id: Int) { fire.endBreath(id) }

    var wind: AirState { air.state }

    var now: Double { fire.time + Double((state.ticks + FireLink.every - FireLink.phase) % FireLink.every) / Siege.rate }

    func drain() -> [Fire.Event] {
        defer { events.removeAll(keepingCapacity: true) }
        return events
    }

    var picture: Picture {
        if let shown, shown.beat == beat { return shown }
        var p = Picture()
        p.generation = generation
        p.beat = beat
        p.time = fire.time
        p.wind = SIMD2(Double(air.state.blow.x), Double(air.state.blow.y))
        p.rain = fire.sky.rain
        p.smokeRevision = fire.smoke.revision
        if !fire.smoke.empty {
            if let shown, shown.smokeRevision == fire.smoke.revision, shown.generation == generation, !shown.smoke.isEmpty { p.smoke = shown.smoke } else { fire.smoke.fill(&p.smoke) }
        }
        p.flames = fire.flames()
        p.lights = fire.lights(16)
        p.embers = fire.brands.map { Ember(from: $0.from, to: $0.to, born: $0.born, lands: $0.lands) }
        p.torches = fire.torches.map { let c = fire.cells[$0.cell]; return Point(c.x, c.h, c.z) }
        for s in fire.structures where s.startedAt >= 0 && !s.gone {
            p.ruins.append(Ruin(structure: s.id, kind: s.kind, position: Point(s.x, s.y, s.z), stage: s.stage, burning: alight(s.id), flame: s.flame,
                                roof: s.roofLeft, frame: frame(s.id), smoke: s.murk, flashed: s.flashed, collapsed: s.collapsed))
            for i in fire.range(s.id) {
                let c = fire.cells[i]
                guard c.charred > 0.001 || c.lit > 0 || c.fallen || c.open else { continue }
                p.parts.append(Part(cell: i, structure: s.id, part: c.part, stuff: c.stuff, position: Point(c.x, c.h, c.z), size: c.size,
                                    char: c.charred, glow: c.lit > 0 ? c.glow : c.warmth, lit: c.lit, fallen: c.fallen, open: c.open))
            }
        }
        shown = p
        return p
    }
}
