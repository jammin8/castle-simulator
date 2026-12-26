import Foundation

struct EscaladeTuning: Codable, Equatable {
    var prepareLadders = 80.0
    var prepareLight = 40.0
    var prepareTower = 200.0
    var raise = 38.0
    var raiseLight = 24.0
    var kettle = 75.0
    var roll = 270.0
    var withdraw = 35.0
    var foothold = 105.0
    var lost = 45.0
    var fill = 0.17
    var relief = 25.0
    var push = 14.0
    var pushWait = 80.0
    var burn = 42.0
    var pitchWait = 160.0
    var fall = 2.6
    var wreck = 7.0
    var regroup = 150.0
    var patience = 170.0
    var mend = 420.0
    var think = 9.0
    var scorchLadders = 0.0125
    var scorchTower = 0.0072
    var shotLoss = 0.052
    var pitchLoss = 0.55
    var desert = 0.11
    var exposure = 0.00075
    var burnHarm = 0.0045
    var guardHarm = 0.00045
    var fallHarm = 0.01
    var workFatigue = 1.0 / 600
    var climbFatigue = 1.0 / 210
    var crossFatigue = 1.0 / 90
    var crossPace = 0.3
    var steepWork = 1.6
    var steepRoll = 2.0
    var steepest = 0.3
    var tallest = 12.0
    var tallestLight = 9.5
    var tallestTower = 15.0
    var ladders = 8
    var lights = 5
    var towers = 2
    var pots = 4
    var flankPots = 2
    var fronts = 4
    var freeTower = 50.0
    var freeLadders = 16.0
    var strength = 1.45

    static let night = EscaladeTuning()

    func hurried(_ factor: Double) -> EscaladeTuning {
        var t = self
        for path in [\EscaladeTuning.prepareLadders, \.prepareLight, \.prepareTower, \.raise, \.raiseLight, \.kettle, \.freeTower, \.freeLadders, \.roll, \.withdraw, \.foothold, \.lost, \.relief, \.push, \.pushWait,
                     \.burn, \.pitchWait, \.regroup, \.patience, \.mend, \.think] { t[keyPath: path] /= factor }
        for path in [\EscaladeTuning.fill, \.scorchLadders, \.scorchTower, \.shotLoss, \.pitchLoss, \.desert, \.exposure, \.burnHarm, \.guardHarm,
                     \.workFatigue, \.climbFatigue, \.crossFatigue] { t[keyPath: path] *= factor }
        return t
    }
}

final class Escalade: Codable {
    enum Gear: Int, Codable { case none, ladders, tower, light }
    enum Phase: Int, Codable { case idle, preparing, raising, standing, withdrawing, toppling, wrecked }
    enum Report: Int, Codable { case preparing, raised, stalled, reinforced, relieved, held, lost, calledOff, poured, pushed, toppled, wrecked, jammed, freed }
    enum Fault: Int, Codable { case noWall, gate, opening, tooTall, noRoad, tooSteep, taken, resting, noGear, noCrew, tooMany }

    struct Notice: Codable, Equatable {
        var time: Double
        var work: Int
        var wall: Int
        var x: Double
        var z: Double
        var report: Report
    }

    struct Troop: Codable, Equatable {
        var id: Int
        var attacker: Bool
        var kind: Int
        var x: Double
        var z: Double
        var hp: Double
        var fatigue = 0.0
        var spirit = 1.0
        var engaged = false
        var armed = true
        var light = false
        var strong = false
    }

    struct Ground: Codable, Equatable {
        var troops: [Troop] = []
        var openings: [Site.Spot] = []
    }

    struct Face: Codable, Equatable {
        var wall: Int
        var along: Double
        var x: Double
        var z: Double
        var nx: Double
        var nz: Double
        var half: Double
        var crest: Double
        var ground: Double
        var foot: Double
        var grade: Double
        var run: Double
        var road: Bool
        var lanes: [Double]?
        var feet: [Double]?

        var rise: Double { crest - ground }
        func local(_ px: Double, _ pz: Double) -> (s: Double, d: Double) {
            let dx = px - x, dz = pz - z
            return (dx * nz - dz * nx, dx * nx + dz * nz)
        }
        func world(_ s: Double, _ d: Double) -> Site.Spot { Site.Spot(x + s * nz + d * nx, z - s * nx + d * nz) }
    }

    struct Crossing: Codable, Equatable {
        var work: Int
        var wall: Int
        var outside: Site.Spot
        var walk: Site.Spot
        var inside: Site.Spot
        var height: Double
    }

    struct Captain: Codable, Equatable {
        var boldness = 0.5
        var mayStart = true
        var mayAct = true
    }

    struct Work: Codable, Equatable {
        fileprivate(set) var id = 0
        fileprivate(set) var face: Face
        fileprivate(set) var gear = Gear.none
        fileprivate(set) var phase = Phase.idle
        fileprivate(set) var prepared = 0.0
        fileprivate(set) var progress = 0.0
        fileprivate(set) var health = 1.0
        fileprivate(set) var climbers = 0.0
        fileprivate(set) var tilt = 0.0
        fileprivate(set) var shove = 0.0
        fileprivate(set) var foothold = 0.0
        fileprivate(set) var held = false
        fileprivate(set) var stalled = false
        fileprivate(set) var heat = 0.0
        fileprivate(set) var burning = 0.0
        fileprivate(set) var kettle = 0.0
        fileprivate(set) var pitchWait = 0.0
        fileprivate(set) var pushWait = 0.0
        fileprivate(set) var rest = 0.0
        fileprivate(set) var age = 0.0
        fileprivate(set) var pours = 0
        fileprivate(set) var guardPower = 0.0
        fileprivate(set) var spirit = 1.0
        fileprivate(set) var crew: Int?
        fileprivate(set) var strong = false
        fileprivate(set) var jam = 0.0
        fileprivate var snag = 2.0
        fileprivate(set) var support: Int?
        fileprivate var spare: Int?
        fileprivate var shock = 0.0
        fileprivate var occupied = false
        fileprivate var mark = 0.0
        fileprivate var markAge = 0.0
        fileprivate var reliefWait = 0.0

        static func resting(_ id: Int) -> Work {
            var w = Work(face: Face(wall: 0, along: 0, x: 0, z: 0, nx: 0, nz: 1, half: 2, crest: 8, ground: 0, foot: 5, grade: 0, run: 0, road: false))
            w.id = id
            return w
        }

        static func drawn(id: Int, face: Face, phase: Phase, prepared: Double, progress: Double, climbers: Double, shove: Double) -> Work {
            var w = Work(face: face)
            w.id = id
            w.gear = .ladders
            w.phase = phase
            w.prepared = prepared
            w.progress = progress
            w.climbers = climbers
            w.shove = shove
            return w
        }

        var capacity: Double { gear == .tower ? 18 : gear == .light ? 5 : 12 }
        var tall: Double { min(1.6, max(0.45, face.rise / 8)) }
        var tower: Double { 27 - 18.6 * min(1, max(0, progress)) }
        var active: Bool { phase == .preparing || phase == .raising || phase == .standing }
    }

    static let guardReach = 12.0
    static let parapet = 1.6
    static var spacing: Double { gaps.isEmpty ? 8 : 8.8 }

    static var land: (Double, Double) -> Double = { Site.height($0, $1) } { didSet { spots = survey() } }
    static var walk: (Site.Wall, Double) -> Double = { wall, along in
        let n = outward(wall, along), p = point(wall, along), d = wall.thickness * 0.5 + 1
        if Site.course.legs[Site.course.leg(at: along, on: wall.id)].walk != nil { return Site.deck(p, on: wall.id) }
        return max(land(p.x, p.z), land(p.x + n.x * d, p.z + n.z * d)) + wall.height
    } { didSet { spots = survey() } }
    private(set) static var spots: [Face] = survey()

    let tuning: EscaladeTuning
    private(set) var works: [Work] = []
    private(set) var ladders = 0
    private(set) var lights = 0
    private(set) var towers = 0
    private(set) var pots: [Int] = []
    private(set) var falls: [Int] = []
    private(set) var notices: [Notice] = []
    var captains = [Captain(), Captain()]
    var rain = 1.0

    private static let tick = 1.0 / 60
    private var pending = 0.0
    private var clock = 0.0
    private var thinkIn = 0.0
    private var named = 0
    private var harm: [Double] = []
    private var toil: [Double] = []
    private var last = Ground()

    let seed: UInt64

    init(tuning: EscaladeTuning = .night, seed: UInt64 = 1) {
        self.tuning = tuning
        self.seed = seed
        reset()
    }

    func reset() {
        works = []
        ladders = tuning.ladders
        lights = tuning.lights
        towers = tuning.towers
        pots = Site.walls.map { $0.scalable ? ($0.side == .south ? tuning.pots : tuning.flankPots) : 0 }
        falls = Site.walls.map { _ in 0 }
        notices = []
        pending = 0
        clock = 0
        thinkIn = tuning.think
        named = 0
        harm = []
        toil = []
        last = Ground()
    }

    static let corner = 1.8

    static func legs(_ w: Site.Wall) -> ArraySlice<Site.Leg> { w.legs }

    static func leg(_ legs: ArraySlice<Site.Leg>, near p: Site.Spot) -> Site.Leg { Site.course.legs[Site.course.foot(p, on: legs[legs.startIndex].wall).leg] }

    static func outward(_ w: Site.Wall, _ along: Double) -> Site.Spot { Site.course.legs[Site.course.leg(at: along, on: w.id)].out }

    struct Lane: Equatable {
        var run: Double
        var shift: Double
        var gap: Int?
        var slot: Int
        var foot = 0.0
    }

    static var gaps: [Int: [(run: Double, width: Double)]] = [:] { didSet { spots = survey() } }
    static let laneStep = 0.98
    static let laneReach = 2.3
    static let slide = 3.0

    static func lanes(wall: Int, at p: Site.Spot) -> [Lane] {
        let f = Site.course.foot(p, on: wall), own = (0..<4).map { (Double($0) - 1.5) * laneStep }
        guard let list = gaps[wall] else { return own.enumerated().map { Lane(run: f.run + $1, shift: $1, gap: nil, slot: $0) } }
        let g = Site.course.legs[f.leg], here = Site.deck(f.at, on: wall)
        let open = list.indices.filter { i in
            let r = list[i].run
            return list[i].width >= 0.6 && abs(r - f.run) <= 1.5 * laneStep + laneReach && r > g.start + 0.4 && r < g.start + g.length - 0.4 && (g.walk == nil || abs(Site.deck(Site.course.place(r, on: wall), on: wall) - here) < 0.02)
        }.sorted { list[$0].run < list[$1].run }
        var best: [Lane] = [], low = 40.0
        func choose(_ row: [Lane], _ slot: Int, _ cost: Double) {
            guard cost < low - 1e-9 else { return }
            guard slot < 4 else { return (best, low) = (row, cost) }
            for i in open where list[i].run >= (row.last?.run ?? -.infinity) + 0.9 {
                let shift = list[i].run - f.run, move = abs(shift - own[slot])
                if move <= laneReach { choose(row + [Lane(run: list[i].run, shift: shift, gap: i, slot: slot)], slot + 1, cost + move) }
            }
            choose(row, slot + 1, cost + 10)
        }
        choose([], 0, 0)
        for k in best.indices {
            let beside = min(k > 0 ? best[k].run - best[k - 1].run : 9, k + 1 < best.count ? best[k + 1].run - best[k].run : 9)
            var dice = UInt64(wall + 1) &* 0x9E3779B97F4A7C15 ^ UInt64((best[k].run * 100).rounded()) &* 0xBF58476D1CE4E5B9
            dice = (dice ^ dice >> 30) &* 0x94D049BB133111EB
            dice ^= dice >> 31
            let size = min(0.18 + 0.2 * Double(dice >> 40 & 1023) / 1023, max(0, (beside - 0.6) / 2))
            best[k].foot = dice & 1 == 0 ? size : -size
        }
        return best
    }

    static func level(_ w: Site.Wall, _ along: Double) -> Bool {
        guard Site.course.legs[Site.course.leg(at: along, on: w.id)].walk != nil else { return true }
        let here = Site.deck(point(w, along), on: w.id)
        return stride(from: -1.5, through: 1.5, by: 0.25).allSatisfy { abs(Site.deck(point(w, min(length(w), max(0, along + $0))), on: w.id) - here) < 0.02 }
    }

    static func length(_ w: Site.Wall) -> Double { Site.course.lengths[w.id] }

    static func point(_ w: Site.Wall, _ along: Double) -> Site.Spot { Site.course.place(along, on: w.id) }

    static func face(wall: Int, along: Double) -> Face? {
        guard Site.walls.indices.contains(wall), along.isFinite else { return nil }
        let w = Site.walls[wall]
        guard w.scalable, along >= 3, along <= length(w) - 3 else { return nil }
        let g = Site.course.legs[Site.course.leg(at: along, on: wall)], p = point(w, along), n = g.out, half = w.thickness * 0.5
        guard g.first || along >= g.start + corner, g.last || along <= g.start + g.length - corner, level(w, along) else { return nil }
        var f = Face(wall: wall, along: along, x: p.x, z: p.z, nx: n.x, nz: n.z, half: half, crest: walk(w, along) + parapet, ground: 0, foot: 0, grade: 0, run: 0, road: false)
        func ground(_ d: Double) -> Double {
            let q = f.world(0, d)
            return land(q.x, q.z)
        }
        var reach = 2.8
        for _ in 0..<12 { reach += (min(4.4, max(0.9, (f.crest - ground(half + reach)) * 0.345)) - reach) * 0.6 }
        f.foot = half + reach
        f.ground = min(f.crest - 2.5, ground(f.foot))
        f.grade = min(1.2, abs(ground(f.foot + 8) - ground(f.foot)) / 8)
        f.run = abs(ground(half + 25) - ground(half + 6.4)) / 18.6
        let far = f.world(0, half + 25)
        f.road = w.ring == .outer && Site.zones.contains { $0.engines && !$0.inside && hypot(far.x - $0.at.x, far.z - $0.at.z) < $0.radius + 14 }
        return f
    }

    static func nearest(x: Double, z: Double, within reach: Double = 24) -> Face? {
        guard x.isFinite, z.isFinite else { return nil }
        var best: (Double, Int, Double)?
        for w in Site.walls where w.scalable {
            for g in w.legs {
                let low = g.first ? 3 : corner, high = g.length - (g.last ? 3 : corner)
                guard low <= high || g.first && g.last else { continue }
                let along = g.start + min(high, max(low, g.share(Site.Spot(x, z)) * g.length)), p = point(w, along)
                let d = hypot(x - p.x, z - p.z)
                if d <= reach, d < best?.0 ?? .infinity { best = (d, w.id, along) }
            }
        }
        guard let best else { return nil }
        for step in 0..<14 {
            for sign in [1.0, -1.0] {
                if let f = face(wall: best.1, along: best.2 + sign * Double(step)), blocked(f, []) == nil {
                    let g = settled(f)
                    if gaps[g.wall] == nil || !lanes(wall: g.wall, at: Site.Spot(g.x, g.z)).isEmpty { return g }
                }
            }
        }
        return nil
    }

    private static func survey() -> [Face] {
        Site.walls.filter(\.scalable).flatMap { w in
            stride(from: 3.0, through: length(w) - 3, by: 4).compactMap { face(wall: w.id, along: $0) }.filter { blocked($0, []) == nil }
        }
    }

    static func settled(_ f: Face) -> Face {
        guard gaps[f.wall] != nil else { return f }
        let leg = Site.course.leg(at: f.along, on: f.wall)
        var best = f, low = Double.infinity
        for k in 0...Int(slide / 0.25) {
            for sign in k == 0 ? [1.0] : [1.0, -1.0] {
                let away = Double(k) * 0.25, along = f.along + sign * away
                guard Site.course.leg(at: along, on: f.wall) == leg, let g = face(wall: f.wall, along: along), blocked(g, []) == nil else { continue }
                let row = lanes(wall: f.wall, at: Site.Spot(g.x, g.z))
                let cost = row.reduce(away * 0.5 + 10 * Double(4 - row.count)) { $0 + abs($1.shift - (Double($1.slot) - 1.5) * laneStep) }
                if cost < low - 1e-9 { (best, low) = (g, cost) }
            }
        }
        return best
    }

    private static func blocked(_ f: Face, _ openings: [Site.Spot]) -> Fault? {
        let ring = Site.walls[f.wall].ring
        if Site.gates.contains(where: { $0.ring == ring && hypot($0.at.x - f.x, $0.at.z - f.z) < max(5, $0.width * 1.5) }) { return .gate }
        return openings.contains { hypot($0.x - f.x, $0.z - f.z) < 6 } ? .opening : nil
    }

    func fault(_ gear: Gear, wall: Int, along: Double) -> Fault? {
        guard let f = Escalade.face(wall: wall, along: along) else { return .noWall }
        return fault(gear, f, last)
    }

    private func fault(_ gear: Gear, _ f: Face, _ ground: Ground) -> Fault? {
        if let blocked = Escalade.blocked(f, ground.openings) { return blocked }
        if f.rise > (gear == .light ? tuning.tallestLight : gear == .tower ? tuning.tallestTower : tuning.tallest) { return .tooTall }
        if gear == .tower {
            if !f.road { return .noRoad }
            if f.run > tuning.steepest { return .tooSteep }
        }
        if let near = works.first(where: { $0.face.wall == f.wall && abs($0.face.along - f.along) < Escalade.spacing }) { return near.phase == .idle ? .resting : .taken }
        if (gear == .tower ? towers : gear == .light ? lights : ladders) <= 0 { return .noGear }
        if works.filter(\.active).count >= tuning.fronts { return .tooMany }
        return hands(f, gear, ground).isEmpty ? .noCrew : nil
    }

    func work(_ id: Int) -> Work? { works.first { $0.id == id } }

    func takeNotices() -> [Notice] {
        defer { notices = [] }
        return notices
    }

    var crossings: [Crossing] {
        works.filter { $0.held && $0.phase == .standing }.map {
            let f = $0.face
            return Crossing(work: $0.id, wall: f.wall, outside: f.world(0, f.half + 5), walk: f.world(0, 0), inside: f.world(0, -f.half - 7), height: f.crest - Escalade.parapet)
        }
    }

    private func span(_ x: Double, _ z: Double) -> Int? {
        works.firstIndex {
            let p = $0.face.local(x, z)
            return abs(p.s) <= 1.6 && abs(p.d) < $0.face.half + 1.6
        }
    }

    func landing(x: Double, z: Double) -> Crossing? {
        guard let i = span(x, z), works[i].occupied || works[i].held else { return nil }
        let f = works[i].face
        return Crossing(work: works[i].id, wall: f.wall, outside: f.world(0, f.half + 5), walk: f.world(0, 0), inside: f.world(0, -f.half - 7), height: f.crest - Escalade.parapet)
    }

    func aloft(attacker: Bool, x: Double, z: Double) -> Bool { attacker && span(x, z) != nil }

    func pace(attacker: Bool, x: Double, z: Double) -> Double { aloft(attacker: attacker, x: x, z: z) ? tuning.crossPace : 1 }

    func muster(_ u: Troop) -> Site.Spot? {
        guard u.attacker, u.hp > 0 else { return nil }
        for w in works where w.occupied || w.held {
            let p = w.face.local(u.x, u.z)
            if abs(p.s) <= 1.6 && p.d < w.face.half + 1.6 && p.d > -w.face.half - 6.5 { return w.face.world(0, -w.face.half - 7) }
        }
        guard let w = works.first(where: { $0.active && ($0.crew == u.id || $0.support == u.id) }) else { return nil }
        let f = w.face, p = f.local(u.x, u.z)
        guard p.d > -f.half - 1.6 else { return nil }
        if w.crew == u.id {
            if w.phase == .standing && w.held { return abs(p.s) <= 1.2 ? f.world(0, -f.half - 7) : f.world(0, f.half + 5) }
            return f.world(0, post(w))
        }
        return f.world(1.5, post(w) + 6.5)
    }

    func harm(id: Int) -> Double { harm.indices.contains(id) ? harm[id] : 0 }
    func toil(id: Int) -> Double { toil.indices.contains(id) ? toil[id] : 0 }

    @discardableResult
    func raise(wall: Int, along: Double, light: Bool? = nil) -> Int? {
        guard let f = Escalade.face(wall: wall, along: along) else { return nil }
        for gear in light.map({ [$0 ? Gear.light : .ladders] }) ?? [.ladders, .light] where fault(gear, f, last) == nil { return begin(f, gear) }
        return nil
    }

    @discardableResult
    func roll(wall: Int, along: Double) -> Int? {
        guard let f = Escalade.face(wall: wall, along: along), fault(.tower, f, last) == nil else { return nil }
        return begin(f, .tower)
    }

    func push(_ id: Int) -> Bool {
        guard let i = works.firstIndex(where: { $0.id == id }) else { return false }
        let w = works[i]
        guard w.gear == .ladders || w.gear == .light, w.phase == .standing || (w.phase == .raising && w.progress >= 0.45),
              w.pushWait <= 0, w.guardPower >= 0.35 else { return false }
        works[i].shove = tuning.push
        works[i].pushWait = tuning.pushWait
        tell(works[i], .pushed)
        return true
    }

    func reinforce(_ id: Int) -> Bool {
        guard let i = works.firstIndex(where: { $0.id == id }), works[i].active, works[i].support == nil, let spare = works[i].spare else { return false }
        works[i].support = spare
        works[i].stalled = false
        works[i].mark = works[i].foothold
        works[i].markAge = 0
        tell(works[i], .reinforced)
        return true
    }

    private func restore(_ gear: Gear) {
        switch gear {
        case .tower: towers += 1
        case .ladders: ladders += 1
        case .light: lights += 1
        case .none: break
        }
    }

    func callOff(_ id: Int) -> Bool {
        guard let i = works.firstIndex(where: { $0.id == id }), works[i].active, !works[i].occupied else { return false }
        tell(works[i], .calledOff)
        if works[i].phase == .preparing {
            restore(works[i].gear)
            settle(&works[i], tuning.regroup * 0.2)
        } else {
            if works[i].health > 0.5 { restore(works[i].gear) }
            works[i].phase = .withdrawing
            works[i].age = 0
            works[i].held = false
            works[i].shove = 0
        }
        return true
    }

    func pour(_ id: Int) -> Bool {
        guard let i = works.firstIndex(where: { $0.id == id }) else { return false }
        let w = works[i]
        guard pots[w.face.wall] > 0, w.kettle >= 1, w.pitchWait <= 0, w.guardPower >= 0.35, !w.held,
              w.phase == .raising || w.phase == .standing else { return false }
        pots[w.face.wall] -= 1
        works[i].pours += 1
        works[i].pitchWait = tuning.pitchWait
        works[i].burning = tuning.burn
        tell(works[i], .poured)
        return true
    }

    func resupply(wall: Int, pots more: Int) {
        guard pots.indices.contains(wall), Site.walls[wall].scalable, more > 0 else { return }
        pots[wall] = min(tuning.pots, pots[wall] + more)
    }

    func strike(x: Double, z: Double) -> Int? {
        guard x.isFinite, z.isFinite else { return nil }
        for i in works.indices where works[i].active {
            let f = works[i].face, p = f.local(x, z)
            let place = f.half - 2 + (works[i].phase == .preparing || works[i].gear == .tower ? works[i].tower : 5)
            let d = hypot(p.s, p.d - place)
            guard d < 6 else { continue }
            let force = 1 - 0.5 * max(0, d - 1.5) / 4
            works[i].health = max(0, works[i].health - (works[i].gear == .tower ? 0.4 : 0.6) * force)
            works[i].climbers *= 1 - 0.6 * force
            works[i].shock = max(works[i].shock, 0.03 * force)
            return works[i].id
        }
        return nil
    }

    func step(_ ground: Ground, dt: Double) {
        guard dt.isFinite, dt > 0 else { return }
        last = ground
        pending += dt
        while pending + 1e-9 >= Escalade.tick {
            pending = max(0, pending - Escalade.tick)
            advance(ground)
        }
    }

    private var tick: Double { Escalade.tick }

    private func post(_ w: Work) -> Double {
        w.face.half - 2 + (w.gear == .tower && w.phase != .standing ? w.tower + 7 : 11)
    }

    private func tell(_ w: Work, _ report: Report) {
        notices.append(Notice(time: clock, work: w.id, wall: w.face.wall, x: w.face.x, z: w.face.z, report: report))
        if notices.count > 64 { notices.removeFirst(notices.count - 64) }
    }

    private func begin(_ f: Face, _ gear: Gear) -> Int? {
        guard let crew = hands(f, gear, last).first else { return nil }
        switch gear {
        case .tower: towers -= 1
        case .light: lights -= 1
        default: ladders -= 1
        }
        named += 1
        var w = Work(face: f)
        w.id = named
        w.gear = gear
        w.phase = .preparing
        w.crew = crew.id
        w.kettle = Site.walls[f.wall].side == .south && Site.walls[f.wall].ring == .outer ? 1 : 0
        w.guardPower = watch(f, last)
        works.append(w)
        tell(w, .preparing)
        return w.id
    }

    private func luck(_ id: Int, _ draw: UInt64) -> Double {
        var h = UInt64(truncatingIfNeeded: id) &* 0x9E37_79B9_7F4A_7C15 &+ draw &* 0xBF58_476D_1CE4_E5B9 &+ seed &* 0xD6E8_FEB8_6659_FD93
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((h ^ (h >> 31)) >> 11) / Double(1 << 53)
    }

    private func vigour(_ u: Troop) -> Double {
        u.hp * (1 - 0.45 * u.fatigue) * u.spirit
    }

    private func hands(_ f: Face, _ gear: Gear, _ ground: Ground, except own: Int? = nil) -> [Troop] {
        var found: [(troop: Troop, far: Double)] = []
        for u in ground.troops where u.attacker && u.hp > 0.05 && !u.engaged && u.kind != 1 {
            if gear == .tower && (u.kind != 2 || u.light) || gear == .ladders && u.light || vigour(u) <= 0.42 { continue }
            let p = f.local(u.x, u.z)
            guard p.d > f.half + 1.6, p.d < 40, abs(p.s) <= 24, !works.contains(where: { $0.id != own && $0.active && ($0.crew == u.id || $0.support == u.id) }) else { continue }
            let handicap = gear != .tower && u.kind == 2 ? 40.0 : 0
            found.append((u, hypot(p.s, p.d - 9) + handicap))
        }
        found.sort { $0.far == $1.far ? $0.troop.id < $1.troop.id : $0.far < $1.far }
        return found.map(\.troop)
    }

    private func watch(_ f: Face, _ ground: Ground) -> Double {
        var cover = 0.0, sum = 0.0
        for u in ground.troops where u.hp > 0 {
            let p = f.local(u.x, u.z)
            if u.attacker {
                if u.kind == 1 && u.armed && !u.engaged && p.d > f.half + 1.6 && p.d < 24 && abs(p.s) <= 26 { cover += u.hp }
            } else if posted(p, f) {
                sum += [1.0, 0.8, 0.9][min(2, max(0, u.kind))] * vigour(u) * (u.engaged ? 0.45 : 1)
            }
        }
        return (1 - min(0.5, 0.27 * cover)) * sum
    }

    private func posted(_ p: (s: Double, d: Double), _ f: Face) -> Bool { abs(p.s) <= Escalade.guardReach && p.d > -f.half - 19 && p.d < f.half + 0.5 }

    private func advance(_ ground: Ground) {
        clock += tick
        let size = (ground.troops.map(\.id).max() ?? -1) + 1
        harm = [Double](repeating: 0, count: size)
        toil = harm
        for i in works.indices { observe(i, ground) }
        thinkIn -= tick
        if thinkIn <= 0 {
            thinkIn += tuning.think
            if captains[1].mayAct { defend() }
            if captains[0].mayAct { lead(ground) }
        }
        for i in works.indices { progress(i, ground) }
        works.removeAll { $0.phase == .idle && $0.rest <= 0 }
    }

    private func observe(_ i: Int, _ ground: Ground) {
        var w = works[i]
        defer { works[i] = w }
        let f = w.face
        w.occupied = ground.troops.contains { u in
            guard u.attacker, u.hp > 0 else { return false }
            let p = f.local(u.x, u.z)
            return abs(p.s) <= 1.6 && abs(p.d) < f.half + 1.6
        }
        w.guardPower = watch(f, ground)
        guard w.active else {
            w.crew = nil
            w.support = nil
            w.spare = nil
            return
        }
        if w.phase != .preparing { w.kettle = min(1, w.kettle + min(1.5, w.guardPower) / tuning.kettle * tick) }
        func fit(_ id: Int?) -> Troop? {
            ground.troops.first { u in
                guard u.id == id, u.attacker, u.hp > 0.05 else { return false }
                let p = f.local(u.x, u.z)
                return p.d > f.half + 1.6 && p.d < 48 && abs(p.s) <= 28
            }
        }
        let ready = hands(f, w.gear, ground, except: w.id)
        let any = w.gear == .tower ? hands(f, .light, ground, except: w.id) : ready
        if fit(w.support) == nil { w.support = nil }
        if fit(w.crew) == nil {
            w.crew = w.support ?? (w.phase == .standing ? any : ready).first?.id
            w.support = nil
        }
        w.spirit = fit(w.crew)?.spirit ?? 1
        w.strong = fit(w.crew)?.strong ?? false
        w.spare = any.first { $0.id != w.crew && $0.id != w.support }?.id
    }

    private func progress(_ i: Int, _ ground: Ground) {
        var w = works[i]
        defer { works[i] = w }
        let t = tuning, f = w.face
        w.age += tick
        w.pitchWait = max(0, w.pitchWait - tick)
        w.pushWait = max(0, w.pushWait - tick)
        w.reliefWait = max(0, w.reliefWait - tick)
        w.rest = max(0, w.rest - tick)
        w.burning = max(0, w.burning - tick * (1 + 0.45 * min(1, max(0, rain))))
        w.heat = min(1, w.burning / (t.burn * 0.2))
        func hand(_ id: Int?, _ d: Double) -> Troop? {
            ground.troops.first { u in
                guard u.id == id, !u.engaged, u.hp > 0 else { return false }
                let p = f.local(u.x, u.z)
                return hypot(p.s, p.d - d) <= 9
            }
        }
        let crew = hand(w.crew, post(w)), support = hand(w.support, post(w) + 6.5)
        let power = (crew.map(vigour) ?? 0) + 0.55 * (support.map(vigour) ?? 0), haul = power * (w.strong ? t.strength : 1)

        if w.shock > 0 {
            if let c = w.crew { harm[c] += t.fallHarm }
            w.shock = max(0, w.shock - t.fallHarm * tick)
        }
        for u in ground.troops where u.hp > 0 && u.attacker {
            let p = f.local(u.x, u.z)
            guard abs(p.s) <= 1.6, abs(p.d) < f.half + 1.6 else { continue }
            harm[u.id] += t.exposure * 2 * w.guardPower + t.burnHarm * w.heat
            toil[u.id] += t.crossFatigue
        }

        let slow = 1 + (w.gear == .tower ? t.steepRoll * f.run : t.steepWork * f.grade)
        let prepare = (w.gear == .tower ? t.prepareTower : w.gear == .light ? t.prepareLight : t.prepareLadders) * (0.6 + 0.4 * w.tall) * (w.gear == .tower ? 1 : slow)
        let lift = (w.gear == .tower ? t.roll : (w.gear == .light ? t.raiseLight : t.raise) * w.tall) * slow

        switch w.phase {
        case .idle:
            break
        case .preparing:
            if let c = crew {
                w.prepared = min(1, w.prepared + power / prepare * tick)
                toil[c.id] += t.workFatigue
            }
            if w.health <= 0 { fall(i, &w, .wrecked) }
            if w.prepared >= 1 && w.phase == .preparing {
                w.phase = .raising
                w.age = 0
                let chance = w.gear == .tower ? 0.2 + 0.3 * min(1, max(0, rain)) + 1.2 * f.run : 0.06 + 0.12 * w.tall
                w.snag = luck(w.id, 1) < chance ? 0.25 + 0.5 * luck(w.id, 2) : 2
            }
        case .raising:
            if let c = crew {
                if w.jam > 0 {
                    w.jam = max(0, w.jam - haul / (w.gear == .tower ? t.freeTower : t.freeLadders) * tick)
                    if w.jam <= 0 { tell(w, .freed) }
                } else {
                    w.progress = min(1, w.progress + haul / lift * tick)
                    if w.progress >= w.snag {
                        w.snag = 2
                        w.jam = 1
                        tell(w, .jammed)
                    }
                }
                toil[c.id] += t.climbFatigue * 0.7
                harm[c.id] += t.exposure * 0.5 * w.guardPower + (w.progress > 0.8 ? t.burnHarm * 0.5 * w.heat : 0)
            } else if w.gear != .tower {
                w.progress = max(0, w.progress - tick / (lift * 1.5))
            }
            scorch(i, &w, w.progress > 0.8 ? w.heat : 0)
            if w.phase == .raising && w.progress >= 1 {
                w.phase = .standing
                w.age = 0
                w.mark = 0
                w.markAge = 0
                tell(w, .raised)
            }
            if w.phase == .raising { lean(i, &w) }
        case .standing:
            stand(i, &w, ground, crew, support, power)
        case .withdrawing:
            w.climbers = max(0, w.climbers - w.capacity / (t.withdraw * 0.5) * tick)
            w.foothold = max(0, w.foothold - tick / t.lost)
            if w.gear == .tower { w.progress = max(0, w.progress - tick / t.withdraw) }
            scorch(i, &w, w.heat)
            if w.phase == .withdrawing && w.age >= t.withdraw { settle(&w, t.regroup * 0.5) }
        case .toppling, .wrecked:
            w.climbers = max(0, w.climbers - 9 * tick)
            w.foothold = max(0, w.foothold - tick / t.lost)
            if w.age >= (w.phase == .toppling ? t.fall : t.wreck) { settle(&w, t.regroup) }
        }
    }

    private func stand(_ i: Int, _ w: inout Work, _ ground: Ground, _ crew: Troop?, _ support: Troop?, _ power: Double) {
        let t = tuning, f = w.face
        w.climbers += t.fill * (w.gear == .light ? 0.5 : 1) / (0.5 + 0.5 * w.tall) * power * (1 - 0.92 * w.heat) * tick
        w.climbers -= w.climbers / w.capacity * (t.shotLoss * w.guardPower + t.pitchLoss * w.heat) * tick
        w.climbers = min(w.capacity, max(0, w.climbers - (crew == nil ? t.desert * tick : 0)))
        let share = w.climbers / w.capacity
        for (u, part) in [(crew, 1.0), (support, 0.35)] {
            guard let u else { continue }
            toil[u.id] += t.climbFatigue * share * part
            harm[u.id] += share * part * (t.exposure * w.guardPower + t.burnHarm * w.heat)
        }
        let inside = ground.troops.reduce(0.0) { sum, u in
            guard u.attacker, u.hp > 0 else { return sum }
            let p = f.local(u.x, u.z)
            return sum + (p.d <= -f.half - 1.6 && posted(p, f) ? 0.45 * u.hp : 0)
        }
        let assault = share * (w.gear == .tower ? 1.3 : w.gear == .light ? 0.6 : 1) * w.spirit * (support == nil ? 1 : 1.2) + inside
        let edge = assault - 0.6 * w.guardPower - 0.35 * w.heat
        w.foothold = min(1, max(0, w.foothold + max(-1, edge) / t.foothold * tick - (assault < 0.05 ? tick / t.lost : 0)))
        if w.foothold >= 1 && !w.held {
            w.held = true
            w.stalled = false
            tell(w, .held)
        }
        if w.foothold < 0.35 && w.held {
            w.held = false
            w.mark = w.foothold
            w.markAge = 0
            tell(w, .lost)
        }
        w.markAge += tick
        if w.held || w.foothold > w.mark + 0.15 {
            w.mark = w.foothold
            w.markAge = 0
            w.stalled = false
        } else if w.markAge >= t.patience * 0.5 && !w.stalled {
            w.stalled = true
            tell(w, .stalled)
        }
        for u in ground.troops where !u.attacker && u.hp > 0 && posted(f.local(u.x, u.z), f) {
            harm[u.id] += t.guardHarm * share * (w.gear == .tower ? 1.4 : 1)
        }
        scorch(i, &w, w.heat)
        guard w.phase == .standing else { return }
        if w.heat <= 0 && crew != nil { w.health = min(1, w.health + (1 - 0.6 * share) * tick / t.mend) }
        lean(i, &w)
    }

    private func scorch(_ i: Int, _ w: inout Work, _ heat: Double) {
        w.health = max(0, w.health - heat * (w.gear == .tower ? tuning.scorchTower : tuning.scorchLadders) * tick)
        if w.health <= 0 { fall(i, &w, .wrecked) }
    }

    private func resist(_ w: Work) -> Double {
        (w.gear == .light ? 0.08 : 0.16) - 0.12 * min(1, w.face.grade) + 0.75 * w.climbers / w.capacity + 0.35 * w.foothold + 0.6 * max(0, w.spirit - 1)
    }

    private func lean(_ i: Int, _ w: inout Work) {
        guard w.gear != .tower else { return }
        if w.shove > 0 {
            w.shove = max(0, w.shove - tick)
            w.tilt += (0.62 * min(2, w.guardPower) - resist(w)) * 2.4 / tuning.push * tick
        } else {
            w.tilt -= 1.2 / tuning.push * tick
        }
        w.tilt = max(0, w.tilt)
        if w.tilt >= 1 { fall(i, &w, .toppling) }
    }

    private func fall(_ i: Int, _ w: inout Work, _ phase: Phase) {
        w.phase = phase
        w.age = 0
        w.held = false
        w.stalled = false
        w.shove = 0
        falls[w.face.wall] += 1
        w.shock = 0.02 + 0.12 * w.climbers / w.capacity
        tell(w, phase == .toppling ? .toppled : .wrecked)
    }

    private func settle(_ w: inout Work, _ rest: Double) {
        var next = Work(face: w.face)
        next.id = w.id
        next.pours = w.pours
        next.kettle = w.kettle
        next.guardPower = w.guardPower
        next.occupied = w.occupied
        next.rest = rest
        w = next
    }

    private func defend() {
        for w in works where w.phase == .raising || w.phase == .standing {
            let share = w.climbers / w.capacity
            if w.gear != .tower && w.progress > 0.85 && w.pushWait <= 0 && w.burning <= 0 &&
                2.4 * (0.62 * min(2, w.guardPower) - resist(w)) > 1.25 - 0.4 * captains[1].boldness {
                if push(w.id) { continue }
            }
            if w.phase == .standing && w.burning <= 0 && (share > 0.55 || w.foothold > 0.3) { _ = pour(w.id) }
        }
    }

    private func lead(_ ground: Ground) {
        let bold = captains[0].boldness
        for i in works.indices where works[i].active {
            let w = works[i]
            let crew = ground.troops.first { $0.id == w.crew }
            if let crew, let support = w.support, let fresh = ground.troops.first(where: { $0.id == support }),
               w.reliefWait <= 0, vigour(crew) < 0.75 * vigour(fresh), !w.held {
                works[i].crew = support
                works[i].support = crew.hp > 0.35 ? crew.id : nil
                works[i].reliefWait = tuning.relief * 3
                tell(w, .relieved)
                continue
            }
            if w.phase == .standing && !w.held && w.support == nil && (w.stalled || w.guardPower > 0.9) && reinforce(w.id) { continue }
            let hopeless = w.phase == .standing && !w.held && w.stalled && w.foothold < 0.4 && w.markAge > tuning.patience * (0.7 + bold)
            let spent = (crew.map(vigour) ?? 0) < 0.36 - 0.16 * bold && w.support == nil && !w.held && w.age > tuning.relief
            if spent, w.phase == .standing || w.gear != .tower, let spare = w.spare {
                works[i].crew = spare
                works[i].reliefWait = tuning.relief * 3
                tell(w, .relieved)
                continue
            }
            if hopeless || spent { _ = callOff(w.id) }
        }
        guard captains[0].mayStart, works.filter(\.active).count < tuning.fronts else { return }
        let free = ground.troops.filter { u in u.attacker && u.hp > 0.05 && u.kind != 1 && !u.engaged && !works.contains { $0.active && ($0.crew == u.id || $0.support == u.id) } }
        guard !free.isEmpty else { return }
        var best: (score: Double, face: Face, gear: Gear)?
        for f in Escalade.spots {
            guard free.contains(where: { u in let p = f.local(u.x, u.z); return p.d > f.half + 1.6 && p.d < 40 && abs(p.s) <= 24 }),
                  !works.contains(where: { $0.active && $0.face.wall == f.wall && abs($0.face.along - f.along) < 26 }),
                  !ground.openings.contains(where: { hypot($0.x - f.x, $0.z - f.z) < 18 }) else { continue }
            let hold = watch(f, ground), lost = Double(min(3, falls[f.wall]))
            for gear in [Gear.ladders, .light, .tower] {
                let limit = gear == .tower ? 3.2 + bold : gear == .light ? 0.45 + 0.4 * bold : 1.8 + bold - 0.35 * lost
                guard hold < limit, gear != .tower || lost > 0 || hold > 1.9 - 0.5 * bold, let u = hands(f, gear, ground).first, gear != .light || u.light, fault(gear, f, ground) == nil else { continue }
                let p = f.local(u.x, u.z)
                let score = hold + 0.05 * f.rise + 0.5 * f.grade + 0.03 * hypot(p.s, p.d - 11) + (gear == .tower ? 0.2 - 0.3 * lost : 0)
                if best == nil || score < best!.score - 1e-9 { best = (score, f, gear) }
            }
        }
        if let best { _ = begin(best.face, best.gear) }
    }
}
