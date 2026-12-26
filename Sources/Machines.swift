import Foundation

private func square(_ v: SIMD3<Double>) -> Double { (v * v).sum() }
private func length(_ v: SIMD3<Double>) -> Double { square(v).squareRoot() }
private func span(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { length(a - b) }

enum MachineKind: Int, CaseIterable, Codable {
    case trebuchet, coveredRam, springald, ballista, dropCrane, powderCharge
}

enum MachineState: Int, Codable {
    case winding, loading, traversing, ready, firing, rolling, jammed, burning, abandoned, spent, wrecked, assembling, repairing
}

enum MachineTask: Int, Codable {
    case rest, operate, repair
}

struct MachineTuning: Codable, Equatable {
    var pace = 1.0
    var manPower = 34.0
    var trollPower = 650.0
    var trollHaul = 0.35
    var unhitched = 0.4
    var ramEffort = 0.5
    var assembly = [540.0, 420, 220, 160, 240, 660]
    var begun = [0.0, 0.2, 0.1, 0.45, 0.35, 0]
    var packed = [0.35, 1, 1, 1, 1, 1]
    var load = [45.0, 0, 26, 13, 20, 50]
    var ammo = [6, 150, 8, 18, 10, 1]
    var restock = [110.0, 0, 90, 60, 75, 1]
    var travel = [0.35, 0.22, 0.45, 0.3, 0.25, 0.5]
    var turn = [0.012, 0.05, 0.06, 0.2, 0.08, 0.6]
    var launch = [0.03, 0.025, 0.06, 0.05, 0.05, 0.35]
    var halt = [0.06, 0.05, 0.12, 0.1, 0.1, 0.7]
    var twist = [0.003, 0.01, 0.02, 0.12, 0.03, 0.8]
    var strain = [4.0, 5, 2.5, 1.5, 1.5, 0.4]
    var wearPerShot = [0.03, 0.005, 0.016, 0.012, 0.012, 0]
    var repairTime = 420.0
    var repairTimber = [18.0, 12, 6, 4, 7, 1]
    var fuse = 22.0
    var dampFuse = [0.05, 0.4]
    var powder = 1900000.0
    var blastReach = 10.0
    var blastMen = 34.0
    var clearJam = [40.0, 80]
    var jamChance = [0.015, 0.05, 0.12]
    var toil = 1.0 / 1500
    var ease = 1.0 / 420
    var replacement = 50.0
    var unaidedHands = 0.35
    var relief = 0.5
    var boltOnTimber = 0.35
    var roofDeflection = 0.55
    var arrowHarm = 0.36
    var meleeHarm = 1.0 / 90
    var burnRate = 1.0 / 140
    var fireGrowth = 0.004
    var fireFight = 0.011
    var gateStrength = 620000.0
    var masonryStrength = 700000.0
    var think = [9.0, 4, 2]
    var sabotage = 1.0 / 90
    var roadWidth = [8.0, 7, 5, 4, 4, 2.4]
    var roadPace = 0.2
    var climb = 2.5
    var sight = 22.0
    var sightPerMetre = 0.5
    var stores = [MachineStores(timber: 60, stones: 26, bolts: 60), MachineStores(timber: 40, stones: 26, bolts: 70)]

    static let night = MachineTuning()

    func hurried(_ factor: Double) -> MachineTuning {
        var t = self
        t.pace *= factor
        return t
    }
}

struct MachineStores: Codable, Equatable {
    var timber: Double
    var stones: Double
    var bolts: Double
}

struct MachineJob {
    var machine: Int
    var wing: Int?
    var title: String
    var progress: Double
    var remaining: Double
    var blocked: String?
}

struct MachineTarget {
    var attacker: Bool
    var kind: Int
    var x: Double
    var y: Double
    var z: Double
    var hp: Double
    var fatigue: Double
    var engaged: Bool
}

struct MachineFlyer {
    var id: Int
    var attacker: Bool
    var position: SIMD3<Double>
    var velocity: SIMD3<Double>
    var radius: Double
}

struct MachineHitch {
    enum Role: Int { case pull, push, swing }
    var role: Role
    var x: Double
    var y: Double
    var z: Double
    var heading: Double
}

protocol MachineGround: AnyObject {
    var gates: [Double] { get set }
    var masonry: [Double] { get set }
    var skill: [Int] { get }
    var over: Bool { get }
    var machineTargets: [MachineTarget] { get }
    func machineHarm(_ index: Int, _ share: Double)
    func machineArrow(_ index: Int) -> Bool
    var machineOwnsWalls: Bool { get }
    var machineAir: AirState { get }
    var machineWet: Double { get }
    var machineTrolls: [Int: Double] { get }
    var machineFlyers: [MachineFlyer] { get }
    func machineWound(flyer id: Int, energy: Double)
}

extension MachineGround {
    var machineOwnsWalls: Bool { true }
    var machineAir: AirState { AirState() }
    var machineWet: Double { 0.3 }
    var machineTrolls: [Int: Double] { [1: 2] }
    var machineFlyers: [MachineFlyer] { [] }
    func machineWound(flyer id: Int, energy: Double) {}
}

struct MachineSection: Codable, Equatable {
    var id: Int
    var wall: Int
    var ring: Site.Ring
    var side: Site.Side
    var from: Site.Spot
    var to: Site.Spot
    var base: Double
    var height: Double
    var thickness: Double

    var x: Double { (from.x + to.x) / 2 }
    var z: Double { (from.z + to.z) / 2 }
}

struct MachineMount {
    let gate: Int
    let x: Double
    let y: Double
    let z: Double
    let heading: Double
}

enum MachineMap {
    fileprivate struct Line {
        let id: Int
        let a: SIMD2<Double>
        let along: SIMD2<Double>
        let long: Double
        let half: Double
        let low: SIMD2<Double>
        let high: SIMD2<Double>
        let sections: [(from: Double, to: Double, id: Int)]
        let gates: [(from: Double, to: Double, id: Int, base: Double, lintel: Double)]
        let fallback: (base: Double, height: Double)
    }

    static let step = 2.0
    private static let wide = Int((Site.east - Site.west) / step) + 1
    private static let deep = Int((Site.south - Site.north) / step) + 1
    private static let relief: [Double] = {
        var grid: [Double] = []
        grid.reserveCapacity(wide * deep)
        for j in 0..<deep { for i in 0..<wide { grid.append(Site.height(Site.west + Double(i) * step, Site.north + Double(j) * step)) } }
        return grid
    }()

    static func ground(_ x: Double, _ z: Double) -> Double {
        let u = max(0, min(Double(wide) - 1.001, (x - Site.west) / step)), v = max(0, min(Double(deep) - 1.001, (z - Site.north) / step))
        let i = Int(u), j = Int(v)
        let s = u - Double(i), t = v - Double(j), k = j * wide + i
        return relief.withUnsafeBufferPointer { g in
            (g[k] * (1 - s) + g[k + 1] * s) * (1 - t) + (g[k + wide] * (1 - s) + g[k + wide + 1] * s) * t
        }
    }

    private static let plan: (sections: [MachineSection], lines: [Line]) = {
        var sections: [MachineSection] = [], lines: [Line] = []
        for wall in Site.walls {
            for leg in wall.legs {
                let a = SIMD2(leg.from.x, leg.from.z), b = SIMD2(leg.to.x, leg.to.z)
                let long = leg.length, along = SIMD2(leg.along.x, leg.along.z)
                var doors: [(from: Double, to: Double, id: Int, base: Double, lintel: Double)] = []
                for gate in Site.gates where Site.course.legs[Site.course.gates[gate.id]] == leg && leg.gap(gate.at) < 2 {
                    let t = ((SIMD2(gate.at.x, gate.at.z) - a) * along).sum()
                    doors.append((t - gate.width / 2, t + gate.width / 2, gate.id, Site.gateSills[gate.id] ?? ground(gate.at.x, gate.at.z), Site.gateHeights[gate.id] ?? (gate.kind == .gate ? 6 : gate.kind == .ramp ? 0 : 3)))
                }
                doors.sort { $0.from < $1.from }
                var pieces: [(from: Double, to: Double, id: Int)] = []
                var at = 0.0
                for end in doors.map({ ($0.from - 1, $0.to + 1) }) + [(long, long)] {
                    let free = end.0 - at
                    if wall.breakable && free > 4 {
                        let count = max(1, Int((free / 11).rounded()))
                        for k in 0..<count {
                            let t0 = at + free * Double(k) / Double(count), t1 = at + free * Double(k + 1) / Double(count)
                            let p = a + along * t0, q = a + along * t1
                            pieces.append((t0, t1, sections.count))
                            sections.append(MachineSection(id: sections.count, wall: wall.id, ring: wall.ring, side: wall.side, from: Site.Spot(p.x, p.y), to: Site.Spot(q.x, q.y),
                                                           base: ground((p.x + q.x) / 2, (p.y + q.y) / 2), height: wall.height, thickness: wall.thickness))
                        }
                    }
                    at = end.1
                }
                let half = wall.thickness / 2
                lines.append(Line(id: wall.id, a: a, along: along, long: long, half: half,
                                  low: SIMD2(min(a.x, b.x) - half, min(a.y, b.y) - half), high: SIMD2(max(a.x, b.x) + half, max(a.y, b.y) + half),
                                  sections: pieces, gates: doors, fallback: (ground((a.x + b.x) / 2, (a.y + b.y) / 2), wall.height)))
            }
        }
        return (sections, lines)
    }()

    static var sections: [MachineSection] { plan.sections }
    fileprivate static var lines: [Line] { plan.lines }

    static let summit: Double = (plan.sections.map { $0.base + $0.height }.max() ?? 20) + 4

    static func outward(_ gate: Int) -> SIMD2<Double> {
        let out = Site.course.legs[Site.course.gates[gate]].out
        return SIMD2(out.x + 0, out.z + 0)
    }

    static let mounts: [MachineMount] = Site.gates.filter { $0.kind == .gate && $0.ring == .outer }.map { g in
        let n = outward(g.id)
        return MachineMount(gate: g.id, x: g.at.x + n.x * 0.2, y: ground(g.at.x, g.at.z) + Machines.deck, z: g.at.z + n.y * 0.2, heading: atan2(n.x, n.y))
    }

    static func zone(_ x: Double, _ z: Double) -> Int {
        Site.zones.min { hypot($0.at.x - x, $0.at.z - z) - $0.radius < hypot($1.at.x - x, $1.at.z - z) - $1.radius }?.id ?? 0
    }

    static func slope(_ x: Double, _ z: Double, _ reach: Double = 2, ground: (Double, Double) -> Double = MachineMap.ground) -> Double {
        hypot(ground(x + reach, z) - ground(x - reach, z), ground(x, z + reach) - ground(x, z - reach)) / (2 * reach)
    }

    static func wallGap(_ x: Double, _ z: Double) -> Double {
        Site.course.legs.map { $0.gap(Site.Spot(x, z)) }.min() ?? 100
    }
}

struct Machine: Codable {
    let id: Int
    let kind: MachineKind
    let attacker: Bool
    var x: Double
    var y: Double
    var z: Double
    var heading: Double
    var elevation: Double
    var tension = 0.0
    var hp = 1.0
    var crew: Int
    var ammo: Int
    var reload = 0.0
    var state = MachineState.winding
    var firedAt = -100.0
    var fatigue = 0.0
    var heat = 0.0
    var loaded = false
    var loading = 0.0
    var travel = 0.0
    var brokenAt = -100.0
    var aimed = false
    var built = 1.0
    var wear = 0.0
    var wing: Int? = nil
    var task = MachineTask.operate
    var stock = 0.0
    var bound: SIMD2<Double>? = nil
    var post: Int? = nil
    var home = Double.pi
    fileprivate(set) var drive = 0.0
    fileprivate(set) var swing = 0.0
    fileprivate(set) var lift = 0.0
    fileprivate(set) var strain = 0.0
    fileprivate(set) var goalHeading: Double
    fileprivate(set) var goalElevation: Double
    fileprivate(set) var goalTension = 0.8
    fileprivate var release: Double? = nil
    fileprivate var jam = 0.0
    fileprivate var wounds = 0.0
    fileprivate var engaged = false
    fileprivate(set) var gate: Int? = nil
    fileprivate(set) var section: Int? = nil
    fileprivate(set) var quarry: Int? = nil
    fileprivate(set) var route: [SIMD2<Double>] = []
    fileprivate var idle = 0
    fileprivate var think = 0.0
    fileprivate var dice: UInt64
}

struct Strike: Codable {
    var machine: Int
    var kind: MachineKind
    var x: Double
    var y: Double
    var z: Double
    var energy: Double
    var radius: Double
    var time: Double
    var section: Int? = nil
    var gate: Int? = nil
    var destroyed = false
    var mass = 0.0
    var velocity = SIMD3<Double>()
}

struct MachineShot: Codable {
    let id: Int
    let machine: Int
    let kind: MachineKind
    let born: Double
    let mass: Double
    var position: SIMD3<Double>
    var velocity: SIMD3<Double>
    var landed: Double? = nil
    var dead = false
    fileprivate var bounces = 0
    fileprivate var pierced: [Int] = []
}

struct MachineSpec {
    let crew: Int
    let mass: Double
    let bolts: Int
    let stored: Double
    let efficiency: Double
    let drag: Double
    let releaseDelay: Double
    let arc: Double
    let elevation: ClosedRange<Double>
    let leastTension: Double
    let scatter: Double
    let toughness: Double
    let size: Double
    let center: Double
    let cover: Double
    let scale: Double

    static let all: [MachineSpec] = [
        MachineSpec(crew: 14, mass: 250, bolts: 1, stored: 4700 * 9.81 * 3.4, efficiency: 0.68, drag: 0.00029,
                    releaseDelay: 1.75, arc: 0.56, elevation: 0.6...1.02, leastTension: 0.12, scatter: 0.011,
                    toughness: 130000, size: 2.6, center: 3, cover: 0.6, scale: 1.35),
        MachineSpec(crew: 12, mass: 3200, bolts: 1, stored: 3200 * 9.81 * 0.72, efficiency: 0.94, drag: 0,
                    releaseDelay: 0.8, arc: .pi, elevation: 0...0, leastTension: 1, scatter: 0,
                    toughness: 125000, size: 3, center: 2.2, cover: 0.12, scale: 1.6),
        MachineSpec(crew: 6, mass: 1.9, bolts: 5, stored: 15500, efficiency: 0.6, drag: 0.00025,
                    releaseDelay: 0.05, arc: 0.9, elevation: -0.4...1.0, leastTension: 0.3, scatter: 0.0085,
                    toughness: 40000, size: 1.3, center: 1.65, cover: 0.6, scale: 1.4),
        MachineSpec(crew: 4, mass: 2.4, bolts: 1, stored: 5000, efficiency: 0.6, drag: 0.00024,
                    releaseDelay: 0.05, arc: 1.17, elevation: -0.52...1.2, leastTension: 0.3, scatter: 0.0075,
                    toughness: 18000, size: 1.0, center: 1.4, cover: 0.4, scale: 1.15),
        MachineSpec(crew: 4, mass: 260, bolts: 1, stored: 260 * 9.81 * 2.1, efficiency: 1, drag: 0.00029,
                    releaseDelay: 0.1, arc: 1.08, elevation: 0.36...1.07, leastTension: 1, scatter: 0.012,
                    toughness: 26000, size: 1.1, center: 1.5, cover: 0.4, scale: 1),
        MachineSpec(crew: 6, mass: 60, bolts: 1, stored: 1, efficiency: 1, drag: 0,
                    releaseDelay: 22, arc: .pi, elevation: 0...0, leastTension: 0, scatter: 0,
                    toughness: 3000, size: 0.5, center: 0.4, cover: 0.9, scale: 1)
    ]

    func energy(_ tension: Double, _ kind: MachineKind) -> Double {
        kind == .springald || kind == .ballista ? stored * tension * tension : stored * tension
    }

    func tension(_ energy: Double, _ kind: MachineKind) -> Double {
        let share = max(0, energy / stored)
        return kind == .springald || kind == .ballista ? share.squareRoot() : share
    }

    func speed(_ tension: Double, _ kind: MachineKind) -> Double {
        (2 * efficiency * energy(tension, kind) / (mass * Double(bolts))).squareRoot()
    }
}

extension MachineKind {
    var spec: MachineSpec { MachineSpec.all[rawValue] }
}

final class Machines {
    static let gravity = 9.81
    static let deck = 8.82
    static let boom = 6.0
    static let mast = 2.4
    static let hang = 1.2
    static let axle = 5.2
    static let longArm = 5.0
    static let sling = 3.2
    static let armRelease = 0.35
    static let ramStop = 6.8
    static let ramGate = 1
    static let company = 80.0

    struct Snapshot: Codable {
        var tuning: MachineTuning
        var all: [Machine]
        var shots: [MachineShot]
        var time: Double
        var air: AirState
        var automatic: [Int]
        var stores: [MachineStores]
        var hands: [Int: Double]
        var pending: Double
        var serial: Int
        var strikes: [Strike]
        var drawn: [Int: Int]
    }

    private(set) var tuning: MachineTuning
    private(set) var all: [Machine] = []
    private(set) var shots: [MachineShot] = []
    private(set) var time = 0.0
    var automatic: Set<Int> = []
    var stores: [MachineStores] = []
    var hands: [Int: Double] = [:]

    private let tick = 1.0 / 60
    private var pending = 0.0
    private var strikes: [Strike] = []
    private var drawn: [Int: Int] = [:]
    private var foes: [MachineTarget] = []
    private var serial = 0
    private var open = [Bool](repeating: false, count: Site.gates.count)
    private(set) var air = AirState()
    private(set) var trolls: [Int: Double] = [1: 2]
    private(set) var wet = 0.3
    private var ownsWalls = true
    private var flyers: [MachineFlyer] = []
    private var fallen = [Bool](repeating: false, count: MachineMap.sections.count)

    init(tuning: MachineTuning = .night) {
        self.tuning = tuning
        reset()
    }

    func save() -> Snapshot {
        Snapshot(tuning: tuning, all: all, shots: shots, time: time, air: air, automatic: automatic.sorted(), stores: stores, hands: hands,
                 pending: pending, serial: serial, strikes: strikes, drawn: drawn)
    }

    func restore(_ s: Snapshot) {
        guard s.all.count == all.count, s.stores.count == 2 else { return }
        tuning = s.tuning
        all = s.all
        shots = s.shots
        time = s.time
        air = s.air
        automatic = Set(s.automatic)
        stores = s.stores
        hands = s.hands
        pending = s.pending
        serial = s.serial
        strikes = s.strikes
        drawn = s.drawn
    }

    func takeDrawnMen() -> [Int: Int] {
        defer { drawn = [:] }
        return drawn
    }

    func assign(_ id: Int, wing: Int?, task: MachineTask = .operate) -> Bool {
        guard all.indices.contains(id), all[id].state != .wrecked else { return false }
        all[id].wing = wing
        all[id].task = task
        return true
    }

    func entrust(_ id: Int) {
        if all.indices.contains(id) { automatic.insert(id) }
    }

    func canPlace(_ id: Int, x: Double, z: Double) -> Bool {
        guard all.indices.contains(id), x.isFinite, z.isFinite else { return false }
        let m = all[id]
        let ballista = m.kind == .ballista
        if ballista || m.kind == .dropCrane {
            if let mount = mount(near: x, z) { return !all.contains { $0.id != id && ($0.post == mount.gate || $0.bound == SIMD2(mount.x, mount.z)) } }
        }
        guard ballista || m.kind == .trebuchet || m.kind == .springald else { return false }
        let wide = m.kind == .trebuchet ? 3.5 : 2.0
        guard let zone = Site.zones.first(where: { $0.engines && hypot($0.at.x - x, $0.at.z - z) < $0.radius }), zone.inside || m.attacker, !(m.kind == .trebuchet && zone.inside) else { return false }
        guard MachineMap.wallGap(x, z) > (zone.inside ? 3 + wide : 14), MachineMap.slope(x, z, 3) < 0.16 else { return false }
        for path in Site.paths {
            guard let door = path.gate else { continue }
            let near = Site.gates[door].at
            for end in [path.from, path.to] where Site.zones[end].inside == zone.inside && Site.distance(Site.Spot(x, z), Site.zones[end].at, near) < 4.5 + wide && !zone.inside { return false }
        }
        return !all.contains { other in
            guard other.id != id, other.attacker == m.attacker, other.kind != .coveredRam else { return false }
            let at = other.bound ?? SIMD2(other.x, other.z)
            return hypot(at.x - x, at.y - z) < (other.kind == .powderCharge ? 2 : 8)
        }
    }

    private func mount(near x: Double, _ z: Double) -> MachineMount? { MachineMap.mounts.first { hypot($0.x - x, $0.z - z) < 2 } }

    func move(_ id: Int, x: Double, z: Double) -> Bool {
        guard send(id, x, z) else { return false }
        automatic.remove(id)
        return true
    }

    func spot(_ id: Int, zone: Int) -> Site.Spot? {
        guard all.indices.contains(id), Site.zones.indices.contains(zone) else { return nil }
        let z = Site.zones[zone]
        if z.inside && all[id].kind == .coveredRam { return nil }
        for ring in [0.0, 0.25, 0.45, 0.65, 0.85] {
            for k in 0..<(ring == 0 ? 1 : 12) {
                let g = Double(k) / 12 * 2 * .pi + 0.26
                let at = Site.Spot(z.at.x + sin(g) * ring * z.radius, z.at.z + cos(g) * ring * z.radius)
                if canPlace(id, x: at.x, z: at.z) { return at }
            }
        }
        return nil
    }

    func post(_ id: Int, zone: Int) -> Bool {
        guard let at = spot(id, zone: zone) else { return false }
        return move(id, x: at.x, z: at.z)
    }

    func travelTime(_ id: Int, x: Double, z: Double) -> Double? {
        guard all.indices.contains(id), let route = road(all[id], to: SIMD2(x, z)) else { return nil }
        return haul(all[id], route)
    }

    private func send(_ id: Int, _ x: Double, _ z: Double) -> Bool {
        guard canPlace(id, x: x, z: z), usable(all[id]) else { return false }
        let goal = mount(near: x, z).flatMap { all[id].attacker ? nil : SIMD2($0.x, $0.z) } ?? SIMD2(x, z)
        guard let route = road(all[id], to: goal) else { return false }
        relocate(id, goal, route)
        return true
    }

    private func haul(_ m: Machine, _ route: [SIMD2<Double>]) -> Double {
        let kind = m.kind.rawValue, rate = speed(m), top = tuning.turn[kind] * vigor(m) * 2
        var at = SIMD2(m.x, m.z), total = 0.0, heading = m.heading
        var extra = (1 - m.strain) * tuning.strain[kind] / max(0.1, vigor(m))
        for (n, next) in route.enumerated() {
            let long = hypot(next.x - at.x, next.y - at.y), parts = max(1, Int(long / 4))
            guard long > 0.01 else { continue }
            for k in 0..<parts {
                let p = at + (next - at) * ((Double(k) + 0.5) / Double(parts))
                total += long / Double(parts) / grade(p.x, p.y)
            }
            let course = atan2(next.x - at.x, next.y - at.y), off = abs(turn(heading, course))
            let bend = off > 1.8 && long < 30 ? .pi - off : off
            if bend > 0.1 || n == 0 { extra += rate / 2 * (1 / tuning.launch[kind] + 1 / tuning.halt[kind]) }
            if bend > 0.12 { extra += bend / max(0.001, top) + min((bend / tuning.twist[kind] / 2).squareRoot(), top / tuning.twist[kind] / 2) }
            heading = bend == off ? course : course + .pi
            at = next
        }
        if m.bound != nil {
            var there = m
            there.x = at.x
            there.z = at.y
            let bend = abs(turn(heading, (m.attacker ? nil : mount(near: at.x, at.y))?.heading ?? outlook(there)))
            if bend > 0.01 { extra += bend / max(0.001, top / 2) + min((bend / tuning.twist[kind]).squareRoot(), top / 2 / tuning.twist[kind]) }
        }
        return (total / max(0.001, rate) + extra) / tuning.pace
    }

    private func speed(_ m: Machine) -> Double {
        let hauled = trolls[m.id] ?? 0
        let pull = m.kind == .coveredRam && hauled < 0.5 ? tuning.unhitched : 1 + tuning.trollHaul * hauled
        return tuning.travel[m.kind.rawValue] * pull * (0.35 + 0.65 * vigor(m)) * (1 - 0.25 * m.fatigue)
    }

    func hitches(_ id: Int) -> [MachineHitch] { all.indices.contains(id) ? Machines.hitches(all[id]) : [] }

    var frame: MachineFrame {
        MachineFrame(all: all, shots: shots, time: time, load: tuning.load, air: air, wet: wet, trolls: trolls, hitches: all.map { $0.kind == .coveredRam ? Machines.hitches($0) : [] })
    }

    static func hitches(_ m: Machine, ground: (Double, Double) -> Double = MachineMap.ground) -> [MachineHitch] {
        let k = m.kind.spec.scale
        let front = SIMD2(sin(m.heading), cos(m.heading)), side = SIMD2(front.y, -front.x)
        func hitch(_ role: MachineHitch.Role, _ along: Double, _ across: Double, _ turned: Double = 0) -> MachineHitch {
            let p = SIMD2(m.x, m.z) + front * along * k + side * across * k
            return MachineHitch(role: role, x: p.x, y: ground(p.x, p.y), z: p.y, heading: m.heading + turned)
        }
        switch m.kind {
        case .coveredRam:
            let left = m.route.first.map { hypot($0.x - m.x, $0.y - m.z) } ?? 0
            if m.gate != nil && m.route.count <= 1 && left < 9 {
                let role: MachineHitch.Role = m.route.isEmpty ? .swing : .push
                return [hitch(role, -4.1, -1.05), hitch(role, -4.1, 1.05)]
            }
            return [hitch(.pull, 6.2, -1.05), hitch(.pull, 6.2, 1.05)]
        case .trebuchet where m.bound != nil: return [hitch(.pull, 6.4, -1.2), hitch(.pull, 6.4, 1.2)]
        case .springald where m.bound != nil: return [hitch(.pull, 3.6, 0)]
        default: return []
        }
    }

    private func grade(_ x: Double, _ z: Double) -> Double { max(0.3, 1 - tuning.climb * MachineMap.slope(x, z)) }

    private func passable(_ m: Machine, _ path: Site.Path) -> Bool {
        guard path.width >= tuning.roadWidth[m.kind.rawValue], m.kind == .powderCharge ? path.pace >= 0.2 && max(Site.zones[path.from].height, Site.zones[path.to].height) < 30 : path.pace >= tuning.roadPace && path.hidden <= 0.5 else { return false }
        let inside = Site.zones[path.from].inside && Site.zones[path.to].inside
        if !m.attacker { return inside }
        guard let gate = path.gate else { return true }
        return open[gate]
    }

    private func roads(_ m: Machine, from start: Int) -> (cost: [Double], prior: [Int?]) {
        var cost = [Double](repeating: .infinity, count: Site.zones.count)
        var prior = [Int?](repeating: nil, count: Site.zones.count)
        var left = Set(Site.zones.indices)
        cost[start] = 0
        while let at = left.min(by: { (cost[$0], $0) < (cost[$1], $1) }), cost[at] < .infinity {
            left.remove(at)
            for (n, path) in Site.paths.enumerated() where path.from == at || path.to == at {
                guard passable(m, path) else { continue }
                let next = path.from == at ? path.to : path.from
                let far = cost[at] + hypot(Site.zones[at].at.x - Site.zones[next].at.x, Site.zones[at].at.z - Site.zones[next].at.z) / path.pace
                if far < cost[next] { cost[next] = far; prior[next] = n }
            }
        }
        return (cost, prior)
    }

    private func start(_ m: Machine) -> Int {
        guard let post = m.post, let path = Site.paths.first(where: { $0.gate == post }) else { return MachineMap.zone(m.x, m.z) }
        return Site.zones[path.from].inside ? path.from : path.to
    }

    private func road(_ m: Machine, to goal: SIMD2<Double>, zone: Int? = nil) -> [SIMD2<Double>]? {
        let first = start(m)
        var last = zone ?? MachineMap.zone(goal.x, goal.y)
        if zone == nil, !m.attacker, let mount = mount(near: goal.x, goal.y), let path = Site.paths.first(where: { $0.gate == mount.gate }) {
            last = Site.zones[path.from].inside ? path.from : path.to
        }
        guard tuning.travel[m.kind.rawValue] > 0 else { return nil }
        if first == last { return [goal] }
        let (cost, prior) = roads(m, from: first)
        guard cost[last] < .infinity else { return nil }
        var points = [goal], at = last
        while at != first, let n = prior[at] {
            let path = Site.paths[n], before = path.from == at ? path.to : path.from
            if let gate = path.gate {
                let g = Site.gates[gate].at, n = MachineMap.outward(gate)
                let toward = SIMD2(Site.zones[at].at.x - g.x, Site.zones[at].at.z - g.z)
                let way = (toward * n).sum() < 0 ? -n : n
                points.append(SIMD2(g.x, g.z) + way * 6)
                points.append(SIMD2(g.x, g.z) - way * 6)
            }
            if before != first { points.append(SIMD2(Site.zones[before].at.x, Site.zones[before].at.z)) }
            at = before
        }
        return points.reversed()
    }

    func job(_ id: Int) -> MachineJob? {
        guard all.indices.contains(id) else { return nil }
        let m = all[id]
        let help = labour(m) * tuning.pace
        func left(_ share: Double, _ span: Double) -> Double { help > 0 ? share * span / help : .infinity }
        var job = MachineJob(machine: id, wing: m.wing, title: "Ready", progress: 1, remaining: 0, blocked: nil)
        let kind = m.kind.rawValue
        switch m.state {
        case .wrecked: job.title = m.kind == .powderCharge && m.ammo == 0 ? "Fired" : "Destroyed"; job.progress = 0
        case .loading where m.kind == .powderCharge: job.title = "Setting the charge"; job.remaining = m.reload; job.progress = m.loading / tuning.load[kind]
        case .firing where m.kind == .powderCharge: job.title = "Fuse burning"; job.remaining = max(0, (m.release ?? time) - time)
        case .ready where m.kind == .powderCharge && m.section == nil: job.title = "Waiting for a wall"; job.progress = 0
        case .abandoned: job.title = "No crew"; job.progress = 0; job.blocked = m.wing == nil ? "Assign a wing" : nil
        case .burning: job.title = "Fighting fire"; job.progress = 1 - m.heat
        case .assembling:
            job.title = m.kind == .powderCharge ? "Packing powder" : "Assembling"
            job.progress = m.built
            job.remaining = left(1 - m.built, tuning.assembly[kind])
        case .repairing:
            job.title = "Repairing"
            job.progress = min(m.hp, 1 - m.wear)
            job.remaining = left(max(1 - m.hp, m.wear), tuning.repairTime)
            if stores[m.attacker ? 0 : 1].timber < 0.05 { job.blocked = "No timber" }
        case .rolling:
            job.title = "Moving"
            job.remaining = haul(m, m.route)
            job.progress = 0
        case .jammed: job.title = "Clearing a jam"; job.remaining = m.jam / max(0.01, vigor(m) * tuning.pace); job.progress = 0
        case .spent: job.title = "Out of ammunition"; job.progress = 0; job.blocked = supply(m) < 1 ? "Stores are empty" : nil
        case .winding, .loading, .traversing: job.title = "Making ready"; job.remaining = m.reload; job.progress = m.tension / max(0.01, m.goalTension)
        default: break
        }
        return job
    }

    func reset() {
        all = []
        shots = []
        strikes = []
        time = 0
        pending = 0
        serial = 0
        stores = tuning.stores
        hands = [:]
        drawn = [:]
        open = [Bool](repeating: false, count: Site.gates.count)
        fallen = [Bool](repeating: false, count: MachineMap.sections.count)
        air = AirState()
        flyers = []
        automatic = Set(0..<8)
        let mounts = Dictionary(uniqueKeysWithValues: MachineMap.mounts.map { ($0.gate, $0) })
        let posts: [(MachineKind, Double, Double, Int?)] = [
            (.trebuchet, 9.5, 57, nil), (.coveredRam, 0, 36, nil), (.springald, -9.5, 53.5, nil), (.ballista, 0, 0, 0), (.ballista, 0, 0, 2), (.dropCrane, 0, 0, 1),
            (.powderCharge, -14, 66, nil), (.powderCharge, -17, 68, nil)
        ]
        for (kind, px, pz, gate) in posts {
            let attacker = gate == nil
            let mount = gate.flatMap { mounts[$0] }
            let x = mount?.x ?? px, z = mount?.z ?? pz, y = mount?.y ?? MachineMap.ground(px, pz)
            let spec = kind.spec
            let home = mount?.heading ?? .pi
            let rise = kind == .trebuchet ? 0.8 : (kind == .dropCrane ? 0.8 : 0)
            var m = Machine(id: all.count, kind: kind, attacker: attacker, x: x, y: y, z: z, heading: home, elevation: rise,
                            crew: spec.crew, ammo: tuning.ammo[kind.rawValue], goalHeading: home, goalElevation: rise,
                            dice: 0x5E5BE4 &* UInt64(all.count + 3) &+ 0x9E3779B97F4A7C15)
            m.goalTension = kind == .trebuchet ? 0.7 : kind == .powderCharge ? 0 : 1
            m.loaded = kind == .coveredRam
            m.built = tuning.begun[kind.rawValue]
            m.think = 1 + Double(all.count) * 0.37
            m.post = gate
            m.home = home
            all.append(m)
        }
    }

    var wind: SIMD3<Double> { SIMD3(Double(air.blow.x), 0, Double(air.blow.y)) }

    private func breeze(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let w = Air.wind(air, x: Float(p.x), z: Float(p.z), above: Float(max(0.1, p.y - MachineMap.ground(p.x, p.z))))
        return SIMD3(Double(w.x), 0, Double(w.y))
    }

    func aim(_ id: Int, flyer: Int) -> Bool {
        guard all.indices.contains(id), all[id].kind == .ballista || all[id].kind == .springald, track(id, flyer) else { return false }
        automatic.remove(id)
        return true
    }

    private func track(_ id: Int, _ flyer: Int) -> Bool {
        guard usable(all[id]), let quarry = flyers.first(where: { $0.id == flyer }) else { return false }
        let m = all[id], v = m.kind.spec.speed(1, m.kind) * 0.94
        let from = SIMD3(m.x, m.y + 1.9, m.z)
        var point = quarry.position
        for _ in 0..<4 { point = quarry.position + quarry.velocity * (span(from, point) / v + m.kind.spec.releaseDelay) }
        guard span(from, point) < 170, let plan = solve(m, point, sky: true) else { return false }
        all[id].goalHeading = plan.heading
        all[id].goalElevation = plan.elevation
        all[id].goalTension = plan.tension
        all[id].quarry = flyer
        all[id].aimed = true
        if m.state == .ready { refresh(id) }
        return true
    }

    func takeStrikes() -> [Strike] {
        defer { strikes = [] }
        return strikes
    }

    func aim(_ id: Int, x: Double, y: Double, z: Double) -> Bool {
        guard lay(id, x, y, z) else { return false }
        all[id].quarry = nil
        automatic.remove(id)
        return true
    }

    func fire(_ id: Int) -> Bool {
        guard loose(id) else { return false }
        automatic.remove(id)
        return true
    }

    private func lay(_ id: Int, _ x: Double, _ y: Double, _ z: Double) -> Bool {
        guard all.indices.contains(id), x.isFinite, y.isFinite, z.isFinite, usable(all[id]) else { return false }
        let m = all[id]
        let target = SIMD3(x, y, z)
        switch m.kind {
        case .coveredRam:
            guard m.built >= 1, let gate = rammable(near: x, z), !open[gate] else { return false }
            if m.gate != gate || (m.route.isEmpty && !atGate(m)) {
                guard let route = approach(m, gate) else { return false }
                all[id].route = route
                all[id].gate = gate
                all[id].engaged = false
                all[id].tension = 0
            }
            all[id].aimed = true
            return true
        case .powderCharge:
            guard m.ammo > 0, let plan = undermine(m, x, z) else { return false }
            if m.section != plan.section || (m.route.isEmpty && hypot(m.x - plan.route[plan.route.count - 1].x, m.z - plan.route[plan.route.count - 1].y) > 0.1) {
                all[id].section = plan.section
                all[id].route = plan.route
                all[id].loaded = false
                all[id].loading = 0
            }
        case .dropCrane:
            let dx = x - m.x, dz = z - m.z
            let reach = hypot(dx, dz), angle = atan2(dx, dz)
            let luff = acos(min(1, reach / Machines.boom))
            guard m.kind.spec.elevation.contains(luff), abs(turn(m.home, angle)) <= m.kind.spec.arc, cos(turn(m.home, angle)) * reach >= 2.1 else { return false }
            all[id].goalHeading = m.heading + turn(m.heading, angle)
            all[id].goalElevation = luff
        default:
            guard let plan = solve(m, target) else { return false }
            all[id].goalHeading = plan.heading
            all[id].goalElevation = plan.elevation
            all[id].goalTension = plan.tension
        }
        all[id].aimed = true
        if m.state == .ready { refresh(id) }
        return true
    }

    private func loose(_ id: Int) -> Bool {
        guard all.indices.contains(id), usable(all[id]), all[id].built >= 1, all[id].ammo > 0 else { return false }
        if all[id].kind == .coveredRam {
            guard atGate(all[id]), !all[id].engaged, let gate = all[id].gate, !open[gate] else { return false }
            all[id].engaged = true
            return true
        }
        if all[id].kind == .powderCharge { guard all[id].section != nil, all[id].route.isEmpty, all[id].loaded else { return false } }
        refresh(id)
        guard all[id].state == .ready else { return false }
        all[id].firedAt = time
        all[id].release = time + (all[id].kind == .powderCharge ? tuning.fuse / tuning.pace.squareRoot() : all[id].kind.spec.releaseDelay)
        all[id].state = .firing
        all[id].reload = estimate(all[id])
        return true
    }

    func hit(x: Double, z: Double, radius: Double, power: Double) {
        guard x.isFinite, z.isFinite, radius.isFinite, power.isFinite, radius > 0, power > 0 else { return }
        for i in all.indices where all[i].state != .wrecked {
            let gap = max(0, hypot(all[i].x - x, all[i].z - z) - all[i].kind.spec.size)
            guard gap < radius else { continue }
            let force = power * (1 - gap / radius)
            damage(i, energy: force * 15000, flame: force * 0.3)
        }
    }

    func step(_ b: any MachineGround, dt: Double) {
        guard dt.isFinite, dt > 0 else { return }
        pending += dt
        while pending + 1e-9 >= tick {
            pending = max(0, pending - tick)
            time += tick
            for gate in open.indices { open[gate] = b.gates[gate] <= 0 }
            for section in fallen.indices { fallen[section] = b.masonry[section] <= 0 }
            foes = b.machineTargets
            flyers = b.machineFlyers
            air = b.machineAir
            wet = b.machineWet
            trolls = b.machineTrolls
            ownsWalls = b.machineOwnsWalls
            harass(b)
            for i in all.indices {
                operate(i, b)
                if let quarry = all[i].quarry { follow(i, quarry) }
                if automatic.contains(i) { command(i, b) }
            }
            fly(b)
        }
    }

    func trajectory(_ id: Int) -> [SIMD3<Double>] {
        guard all.indices.contains(id), all[id].state != .wrecked else { return [] }
        let m = all[id]
        if m.kind == .coveredRam || m.bound != nil {
            var line = [SIMD3(m.x, m.y + 0.1, m.z)]
            var at = SIMD2(m.x, m.z)
            for next in m.route {
                let n = max(1, Int(hypot(next.x - at.x, next.y - at.y) / 3))
                for k in 1...n {
                    let p = at + (next - at) * (Double(k) / Double(n))
                    line.append(SIMD3(p.x, MachineMap.ground(p.x, p.y) + 0.1, p.y))
                }
                at = next
            }
            return line
        }
        return path(m, m.goalHeading, m.goalElevation, m.goalTension).points
    }

    static func muzzle(_ m: Machine, heading: Double, elevation: Double, bolt: Int = 0, scale: Double? = nil) -> SIMD3<Double> {
        let forward = SIMD3(sin(heading), 0, cos(heading))
        let base = SIMD3(m.x, m.y, m.z)
        switch m.kind {
        case .trebuchet:
            let k = scale ?? m.kind.spec.scale
            let back = longArm * sin(armRelease) + sling * sin(elevation)
            let rise = axle + longArm * cos(armRelease) + sling * cos(elevation)
            return base - forward * (back * k) + SIMD3(0, rise * k, 0)
        case .dropCrane:
            return base + forward * (boom * cos(elevation)) + SIMD3(0, mast + boom * sin(elevation) - hang, 0)
        case .coveredRam:
            return base + forward * 5 + SIMD3(0, 1.8, 0)
        case .powderCharge:
            return base + SIMD3(0, 0.4, 0)
        default:
            let k = m.kind.spec.scale
            let side = SIMD3(cos(heading), 0, -sin(heading))
            let reach = (m.kind == .springald ? 1.5 : 1.0) * k
            let offset = m.kind == .springald ? Double(bolt - 2) * 0.17 * k : 0
            return base + forward * (reach * cos(elevation)) + side * offset + SIMD3(0, 1.48 * k + reach * sin(elevation), 0)
        }
    }

    private func follow(_ i: Int, _ quarry: Int) {
        guard flyers.contains(where: { $0.id == quarry }), all[i].release == nil else {
            if all[i].release == nil { all[i].quarry = nil }
            return
        }
        if automatic.contains(i), all[i].state == .ready, loose(i) { return }
        guard Int((time * 60).rounded()) % 15 == i else { return }
        if !track(i, quarry) { all[i].quarry = nil }
    }

    private func undermine(_ m: Machine, _ x: Double, _ z: Double) -> (section: Int, route: [SIMD2<Double>])? {
        let near = MachineMap.sections.filter { !fallen[$0.id] }.map { ($0, Site.distance(Site.Spot(x, z), $0.from, $0.to)) }.min { $0.1 < $1.1 }
        guard let (section, gap) = near, gap < 9 else { return nil }
        let costs = roads(m, from: start(m)).cost
        let along = SIMD2(section.to.x - section.from.x, section.to.z - section.from.z), n = SIMD2(along.y, -along.x) / hypot(along.x, along.y)
        let middle = SIMD2(section.x, section.z)
        var best: (cost: Double, route: [SIMD2<Double>])?
        for way in [n, -n] {
            let foot = middle + way * (section.thickness / 2 + 0.8)
            for zone in Site.zones where costs[zone.id] < .infinity {
                let from = SIMD2(zone.at.x, zone.at.z), far = hypot(from.x - foot.x, from.y - foot.y)
                guard far < 62, open(from, foot) else { continue }
                let cost = costs[zone.id] + far * 1.3
                if cost < best?.cost ?? .infinity {
                    let direct = open(SIMD2(m.x, m.z), foot) && hypot(m.x - foot.x, m.z - foot.y) < 70
                    if let route = direct ? [foot] : road(m, to: from, zone: zone.id).map({ $0 + [foot] }) { best = (cost, route) }
                }
            }
        }
        return best.map { (section.id, $0.route) }
    }

    private func open(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Bool {
        for wall in Site.walls {
            let p = SIMD2(wall.from.x, wall.from.z), q = SIMD2(wall.to.x, wall.to.z)
            func side(_ u: SIMD2<Double>, _ v: SIMD2<Double>, _ w: SIMD2<Double>) -> Double { (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) }
            if side(p, q, a) * side(p, q, b) < 0 && side(a, b, p) * side(a, b, q) < 0 { return false }
        }
        return true
    }

    private func usable(_ m: Machine) -> Bool {
        m.state != .wrecked && m.crew > 0 && m.release == nil
    }

    private func vigor(_ m: Machine) -> Double { Double(m.crew) / Double(m.kind.spec.crew) }

    private func labour(_ m: Machine) -> Double {
        let share = m.wing.map { max(0, min(1.5, hands[$0] ?? 1)) } ?? tuning.unaidedHands
        return vigor(m) * (1 - 0.35 * m.fatigue) * (0.4 + 0.6 * share)
    }

    private func supply(_ m: Machine) -> Double {
        let store = stores[m.attacker ? 0 : 1]
        switch m.kind {
        case .trebuchet, .dropCrane: return store.stones
        case .springald: return store.bolts / 5
        case .ballista: return store.bolts
        case .coveredRam, .powderCharge: return 0
        }
    }

    private func relocate(_ i: Int, _ to: SIMD2<Double>, _ route: [SIMD2<Double>]) {
        all[i].bound = to
        all[i].route = route
        all[i].post = nil
        all[i].idle = 0
        all[i].tension = 0
        if all[i].loaded { all[i].loaded = false }
        all[i].loading = 0
        all[i].aimed = false
        all[i].built = min(all[i].built, tuning.packed[all[i].kind.rawValue])
        refresh(i)
    }

    private func roll(_ i: Int) -> Double {
        all[i].dice = all[i].dice &+ 0x9E3779B97F4A7C15
        var z = all[i].dice
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
    }

    private func normal(_ i: Int) -> Double {
        let a = max(1e-9, roll(i)), b = roll(i)
        return max(-2.6, min(2.6, (-2 * log(a)).squareRoot() * cos(2 * .pi * b)))
    }

    private func turn(_ from: Double, _ to: Double) -> Double { remainder(to - from, 2 * .pi) }

    private func aligned(_ m: Machine) -> Bool {
        abs(turn(m.heading, m.goalHeading)) < 0.002 && abs(m.goalElevation - m.elevation) < 0.002
    }

    private func atGate(_ m: Machine) -> Bool {
        guard let gate = m.gate, m.route.isEmpty else { return false }
        let at = Site.gates[gate].at
        return abs(hypot(m.x - at.x, m.z - at.z) - Machines.ramStop) < 0.1 && abs(turn(m.heading, atan2(at.x - m.x, at.z - m.z))) < 0.02
    }

    private func rammable(near x: Double, _ z: Double) -> Int? {
        Site.gates.filter { $0.id == Machines.ramGate && hypot($0.at.x - x, $0.at.z - z) <= 5 }.min { hypot($0.at.x - x, $0.at.z - z) < hypot($1.at.x - x, $1.at.z - z) }?.id
    }

    private func approach(_ m: Machine, _ gate: Int) -> [SIMD2<Double>]? {
        guard let path = Site.paths.first(where: { $0.gate == gate }) else { return nil }
        let costs = roads(m, from: start(m)).cost
        guard let zone = [path.from, path.to].filter({ costs[$0] < .infinity }).min(by: { costs[$0] < costs[$1] }) else { return nil }
        let at = SIMD2(Site.gates[gate].at.x, Site.gates[gate].at.z), middle = SIMD2(Site.zones[zone].at.x, Site.zones[zone].at.z)
        let n = MachineMap.outward(gate)
        let way = ((middle - at) * n).sum() < 0 ? -n : n
        let pre = at + way * min(26, max(7.5, ((middle - at) * way).sum()))
        guard let route = road(m, to: pre, zone: zone) else { return nil }
        let own = SIMD2(m.x, m.z) - at, along = (own * way).sum(), side = abs((own * SIMD2(way.y, -way.x)).sum())
        if route.count == 1 && side < 0.05 && along > Machines.ramStop { return [at + way * Machines.ramStop] }
        if route.count == 1 && along < 20 && side >= 0.05 { return [SIMD2(m.x, m.z) + way * max(0, min(26, hypot(pre.x - at.x, pre.y - at.y)) - along), pre, at + way * Machines.ramStop] }
        return route + [at + way * Machines.ramStop]
    }

    private func power(_ m: Machine) -> Double {
        (Double(m.crew) * tuning.manPower + (m.kind == .coveredRam ? (trolls[m.id] ?? 0) * tuning.trollPower : 0)) * tuning.pace * (1 - 0.35 * m.fatigue) / (m.kind == .coveredRam ? tuning.ramEffort : 1)
    }

    private func estimate(_ m: Machine) -> Double {
        guard m.crew > 0, m.state != .wrecked else { return 0 }
        let spec = m.kind.spec
        let held = m.release == nil ? m.tension : 0
        let work = max(0, spec.energy(m.goalTension, m.kind) - spec.energy(held, m.kind)) / power(m)
        let load = m.loaded && m.release == nil ? 0 : (tuning.load[m.kind.rawValue] - (m.release == nil ? m.loading : 0)) / (vigor(m) * tuning.pace)
        let swing = max(abs(turn(m.heading, m.goalHeading)), abs(m.goalElevation - m.elevation)) / (tuning.turn[m.kind.rawValue] * tuning.pace * vigor(m))
        return m.jam / (vigor(m) * tuning.pace) + max(work + load, swing)
    }

    private func refresh(_ i: Int) {
        let m = all[i]
        guard m.release == nil, m.state != .wrecked else { return }
        if m.crew <= 0 { all[i].state = .abandoned }
        else if m.heat > 0 { all[i].state = .burning }
        else if m.bound != nil { all[i].state = .rolling }
        else if m.built < 1 { all[i].state = .assembling }
        else if m.task == .repair { all[i].state = .repairing }
        else if m.jam > 0 { all[i].state = .jammed }
        else if (m.kind == .coveredRam || m.kind == .powderCharge) && !m.route.isEmpty { all[i].state = .rolling }
        else if m.ammo <= 0 { all[i].state = .spent }
        else if abs(m.tension - m.goalTension) > 1e-6 && !(m.kind == .coveredRam && !m.engaged) { all[i].state = .winding }
        else if m.kind == .powderCharge { all[i].state = m.section != nil && !m.loaded ? .loading : .ready }
        else if !m.loaded { all[i].state = .loading }
        else if !aligned(m) && m.kind != .coveredRam { all[i].state = .traversing }
        else { all[i].state = .ready }
        all[i].reload = all[i].state == .ready || all[i].state == .spent ? 0 : estimate(m)
        if m.state != all[i].state && all[i].state == .winding && m.task == .rest { all[i].task = .operate }
    }

    private func operate(_ i: Int, _ b: any MachineGround) {
        guard all[i].state != .wrecked else { return }
        let spec = all[i].kind.spec
        if let release = all[i].release {
            if time + 1e-9 >= release { discharge(i, b) }
            return
        }
        if all[i].kind == .powderCharge, all[i].heat > 0 { explode(i, b); return }
        if all[i].heat > 0 {
            all[i].hp -= all[i].heat * tuning.burnRate * tuning.pace * tick
            all[i].heat = min(1, all[i].heat + (tuning.fireGrowth - tuning.fireFight * vigor(all[i])) * tuning.pace * tick)
            if all[i].heat < 0 { all[i].heat = 0 }
            if all[i].hp <= 0 { wreck(i); return }
        }
        refresh(i)
        let kindIndex = all[i].kind.rawValue
        let vigor = vigor(all[i]) * tuning.pace
        let aid = labour(all[i]) * tuning.pace
        let side = all[i].attacker ? 0 : 1
        var toil = -tuning.ease
        if let wing = all[i].wing, all[i].crew < spec.crew, (hands[wing] ?? 1) > 0 {
            all[i].wounds -= tuning.pace * tick / tuning.replacement
            if all[i].wounds <= -1 {
                all[i].wounds = 0
                all[i].crew += 1
                drawn[wing, default: 0] += 1
            }
        }
        if all[i].kind != .coveredRam && all[i].ammo < tuning.ammo[kindIndex] && all[i].built >= 1 && all[i].bound == nil && all[i].crew > 0 && supply(all[i]) >= 1 {
            all[i].stock += aid * tick / tuning.restock[kindIndex]
            if all[i].stock >= 1 {
                all[i].stock = 0
                all[i].ammo += 1
                switch all[i].kind {
                case .springald: stores[side].bolts -= 5
                case .ballista: stores[side].bolts -= 1
                default: stores[side].stones -= 1
                }
            }
        }
        switch all[i].state {
        case .jammed:
            toil = tuning.toil * 0.5
            all[i].jam = max(0, all[i].jam - vigor * tick)
        case .assembling:
            toil = tuning.toil * 0.5
            all[i].built = min(1, all[i].built + aid * tick / tuning.assembly[kindIndex])
        case .repairing:
            toil = tuning.toil * 0.4
            let work = min(stores[side].timber / max(0.01, tuning.repairTimber[kindIndex]), aid * tick / tuning.repairTime)
            let worn = max(1 - all[i].hp, all[i].wear)
            all[i].hp = min(1, all[i].hp + work)
            all[i].wear = max(0, all[i].wear - work)
            if worn > 0 { stores[side].timber = max(0, stores[side].timber - work * tuning.repairTimber[kindIndex]) }
            if all[i].hp >= 1 && all[i].wear <= 0 { all[i].task = .operate }
        case .winding:
            toil = tuning.toil
            let kind = all[i].kind
            if all[i].tension > all[i].goalTension {
                all[i].tension = max(all[i].goalTension, all[i].tension - 0.04 * tuning.pace * tick)
            } else {
                let stored = spec.energy(all[i].tension, kind) + power(all[i]) * tick
                all[i].tension = min(all[i].goalTension, spec.tension(stored, kind))
            }
        case .loading:
            toil = tuning.toil * 0.5
            all[i].loading += vigor * tick
            if all[i].loading >= tuning.load[kindIndex] { all[i].loaded = true; all[i].loading = 0 }
        case .rolling:
            toil = tuning.toil * 0.7
            travel(i, b)
        case .ready where all[i].kind == .coveredRam && all[i].engaged:
            if let gate = all[i].gate, open[gate] {
                all[i].engaged = false
                withdraw(i, gate)
            } else if all[i].tension >= 1 {
                all[i].firedAt = time
                all[i].release = time + spec.releaseDelay
                all[i].state = .firing
            }
        default: break
        }
        all[i].fatigue = max(0, min(1, all[i].fatigue + toil * (toil > 0 && all[i].wing != nil ? tuning.relief : 1) * tuning.pace * tick))
        if ![.burning, .jammed, .abandoned, .spent, .assembling, .repairing, .rolling].contains(all[i].state), all[i].kind != .coveredRam {
            let top = tuning.turn[kindIndex] * vigor, pull = tuning.twist[kindIndex] * tuning.pace * tuning.pace
            all[i].heading += glide(&all[i].swing, turn(all[i].heading, all[i].goalHeading), top, pull, pull)
            all[i].elevation += glide(&all[i].lift, all[i].goalElevation - all[i].elevation, top, pull, pull)
        } else if all[i].state != .rolling {
            all[i].heading += glide(&all[i].swing, 0, 0, 0, tuning.twist[kindIndex] * tuning.pace * tuning.pace)
            all[i].elevation += glide(&all[i].lift, 0, 0, 0, tuning.twist[kindIndex] * tuning.pace * tuning.pace)
        }
        if all[i].state != .rolling {
            all[i].strain = 0
            coast(i)
        }
        refresh(i)
        if all[i].kind == .coveredRam, let gate = all[i].gate, open[gate], all[i].release == nil {
            all[i].engaged = false
            withdraw(i, gate)
        }
    }

    private func withdraw(_ i: Int, _ gate: Int) {
        let at = SIMD2(Site.gates[gate].at.x, Site.gates[gate].at.z), own = SIMD2(all[i].x, all[i].z)
        let n = MachineMap.outward(gate)
        let way = ((own - at) * n).sum() < 0 ? -n : n
        let along = ((own - at) * way).sum()
        all[i].gate = nil
        all[i].tension = 0
        all[i].aimed = false
        guard along < 24 else { all[i].route = []; return }
        let room = Site.gates[gate].ring == .outer ? 26.0 : 7.5
        let side = SIMD2(way.y, -way.x)
        let sign: Double = ((SIMD2(0, at.y) - at) * side).sum() < 0 ? -1 : 1
        all[i].route = [at + way * room, at + way * (room + 1) + side * sign * 10.2]
    }

    private func glide(_ rate: inout Double, _ gap: Double, _ top: Double, _ up: Double, _ down: Double) -> Double {
        let want = max(-1, min(1, gap * 1e9)) * min(top, (2 * down * abs(gap)).squareRoot() * 0.92)
        let limit = (rate * want >= 0 && abs(want) > abs(rate) ? up : down) * tick
        rate += max(-limit, min(limit, want - rate))
        let step = rate * tick
        if step * gap > 0 && abs(step) >= abs(gap) { rate = 0; return gap }
        return step
    }

    private func coast(_ i: Int) {
        guard all[i].drive != 0 else { return }
        let step = glide(&all[i].drive, 0, 0, 0, tuning.halt[all[i].kind.rawValue] * tuning.pace * tuning.pace)
        all[i].x += sin(all[i].heading) * step
        all[i].z += cos(all[i].heading) * step
        all[i].y = level(all[i])
        all[i].travel += step
    }

    private func travel(_ i: Int, _ b: any MachineGround) {
        guard let goal = all[i].route.first else { coast(i); return }
        let kind = all[i].kind.rawValue
        let gap = goal - SIMD2(all[i].x, all[i].z)
        let distance = hypot(gap.x, gap.y)
        let vigor = vigor(all[i])
        if all[i].strain < 1 && all[i].drive == 0 && all[i].swing == 0 {
            all[i].strain = min(1, all[i].strain + vigor * tuning.pace * tick / tuning.strain[kind])
            return
        }
        let top = tuning.turn[kind] * vigor * tuning.pace, twist = tuning.twist[kind] * tuning.pace * tuning.pace
        let launch = tuning.launch[kind] * tuning.pace * tuning.pace, halt = tuning.halt[kind] * tuning.pace * tuning.pace
        let last = all[i].route.count == 1
        if distance > 1e-6 {
            let course = atan2(gap.x, gap.y)
            let back = abs(turn(all[i].heading, course)) > 1.8 && distance < 30
            let off = distance > 0.15 ? turn(all[i].heading, back ? course + .pi : course) : 0
            all[i].heading += glide(&all[i].swing, off, top * 2, twist * 2, twist * 2)
            let nose = SIMD2(all[i].x, all[i].z) + gap / distance * 4
            let sign: Double = back ? -1 : 1
            if abs(off) > 0.12 || all[i].drive * sign < 0 || foes.contains(where: { $0.hp > 0 && $0.attacker != all[i].attacker && abs($0.x - nose.x) < 3.4 && abs($0.z - nose.y) < 3 && abs($0.y - all[i].y) < 3 }) {
                coast(i)
                return
            }
            var room = distance
            if !last {
                let next = all[i].route[1] - goal
                if abs(turn(course, atan2(next.x, next.y))) < 0.1 {
                    room += hypot(next.x, next.y)
                    if distance < 0.3 { all[i].route.removeFirst() }
                }
            }
            let cap = speed(all[i]) * (back ? 0.8 : 1) * grade(all[i].x, all[i].z) * tuning.pace
            let pace = min(distance, abs(glide(&all[i].drive, room * sign, cap, launch, halt)))
            let way = distance > 1 ? SIMD2(sin(all[i].heading), cos(all[i].heading)) * sign : gap / distance
            all[i].x += way.x * pace
            all[i].z += way.y * pace
            all[i].y = level(all[i])
            all[i].travel += pace * sign
            return
        }
        all[i].x = goal.x
        all[i].z = goal.y
        all[i].y = level(all[i])
        guard last, all[i].gate != nil || all[i].bound != nil || all[i].section != nil else { all[i].route.removeFirst(); return }
        all[i].drive = 0
        let mount = all[i].attacker ? nil : mount(near: goal.x, goal.y)
        let facing: Double
        if let gate = all[i].gate { facing = atan2(Site.gates[gate].at.x - goal.x, Site.gates[gate].at.z - goal.y) }
        else if let section = all[i].section { facing = atan2(MachineMap.sections[section].x - goal.x, MachineMap.sections[section].z - goal.y) }
        else { facing = mount?.heading ?? outlook(all[i]) }
        let off = turn(all[i].heading, facing)
        if abs(off) > 1e-6 || abs(all[i].swing) > 2 * twist * tick {
            all[i].heading += glide(&all[i].swing, off, top, twist, twist)
            return
        }
        all[i].swing = 0
        all[i].heading = facing
        all[i].home = facing
        if all[i].bound != nil { all[i].post = mount?.gate }
        all[i].goalHeading = facing
        all[i].bound = nil
        all[i].route.removeFirst()
    }

    private func level(_ m: Machine) -> Double {
        let ground = MachineMap.ground(m.x, m.z)
        guard !m.attacker, let mount = MachineMap.mounts.min(by: { hypot($0.x - m.x, $0.z - m.z) < hypot($1.x - m.x, $1.z - m.z) }) else { return ground }
        let near = hypot(mount.x - m.x, mount.z - m.z)
        return near < 4 ? mount.y + (ground - mount.y) * (near / 4) : ground
    }

    private func outlook(_ m: Machine) -> Double {
        if m.attacker {
            let near = MachineMap.sections.filter { !fallen[$0.id] }.min { hypot($0.x - m.x, $0.z - m.z) < hypot($1.x - m.x, $1.z - m.z) }
            return near.map { atan2($0.x - m.x, $0.z - m.z) } ?? .pi
        }
        return atan2(m.x, m.z + 60)
    }

    private func discharge(_ i: Int, _ b: any MachineGround) {
        let m = all[i]
        let spec = m.kind.spec
        all[i].release = nil
        if m.kind == .powderCharge {
            if roll(i) < tuning.dampFuse[0] + tuning.dampFuse[1] * max(0, wet - 0.3) {
                all[i].loaded = false
                all[i].loading = tuning.load[m.kind.rawValue] * 0.6
                refresh(i)
            } else { explode(i, b) }
            return
        }
        all[i].ammo -= 1
        if m.kind == .coveredRam {
            let energy = spec.efficiency * spec.stored * m.tension * (0.55 + 0.45 * vigor(m))
            if let gate = m.gate, b.gates[gate] > 0 {
                if ownsWalls { b.gates[gate] = max(0, b.gates[gate] - energy / tuning.gateStrength) }
                open[gate] = b.gates[gate] <= 0
                note(Strike(machine: i, kind: m.kind, x: m.x + sin(m.heading) * 6.8, y: m.y + 1.8, z: m.z + cos(m.heading) * 6.8, energy: energy, radius: 0.9, time: time,
                            gate: gate, destroyed: open[gate], mass: spec.mass, velocity: direction(m.heading, 0) * (2 * energy / spec.mass).squareRoot()))
            }
        } else {
            let spread = spec.scatter * (1 + 1.6 * m.fatigue) * (2 - vigor(m)) * (1 + 0.6 * (1 - m.hp) + 0.5 * m.wear)
            let lay = normal(i) * spread, lift = normal(i) * spread, pull = 1 + normal(i) * spread
            for bolt in 0..<spec.bolts {
                let fan = spec.bolts > 1 ? Double(bolt - 2) * 0.007 : 0
                let own = spec.bolts > 1 ? spread * 0.6 : 0
                let heading = m.heading + lay + fan + normal(i) * own
                let elevation = m.elevation + lift + normal(i) * own
                var velocity = SIMD3<Double>.zero
                let muzzle = Machines.muzzle(m, heading: m.heading, elevation: m.elevation, bolt: bolt)
                if m.kind == .dropCrane {
                    velocity = SIMD3(lay * 14, 0, lift * 14)
                } else {
                    velocity = direction(heading, elevation) * spec.speed(m.tension, m.kind) * pull * (1 - 0.04 * m.wear)
                }
                shots.append(MachineShot(id: serial, machine: i, kind: m.kind, born: time, mass: spec.mass, position: muzzle, velocity: velocity))
                serial += 1
            }
        }
        all[i].tension = 0
        all[i].loaded = m.kind == .coveredRam
        all[i].loading = 0
        all[i].wear = min(1, m.wear + tuning.wearPerShot[m.kind.rawValue])
        let trouble = tuning.jamChance[0] + tuning.jamChance[1] * m.fatigue + tuning.jamChance[2] * max(m.wear, 1 - m.hp)
        if roll(i) < (m.kind == .coveredRam ? trouble * 0.15 : trouble) { all[i].jam = tuning.clearJam[0] + (tuning.clearJam[1] - tuning.clearJam[0]) * roll(i) }
        if m.wear > 0.7 && roll(i) < (m.wear - 0.7) * 0.5 { all[i].hp -= 0.2 }
        if m.hp < 0.3 && m.kind != .coveredRam && roll(i) < (0.3 - m.hp) * 0.8 { all[i].hp = 0 }
        if all[i].hp <= 0 { wreck(i) } else { all[i].state = .winding; refresh(i) }
    }

    private func explode(_ i: Int, _ b: any MachineGround) {
        let m = all[i]
        let at = SIMD3(m.x, m.y + 0.4, m.z)
        all[i].ammo = 0
        all[i].crew = 0
        wreck(i)
        var result = Strike(machine: i, kind: m.kind, x: at.x, y: at.y, z: at.z, energy: tuning.powder, radius: tuning.blastReach / 2, time: time, mass: m.kind.spec.mass)
        for section in MachineMap.sections where !fallen[section.id] {
            let gap = max(0, Site.distance(Site.Spot(at.x, at.z), section.from, section.to) - section.thickness / 2 - 0.8)
            guard gap < tuning.blastReach, abs(at.y - section.base) < 4 else { continue }
            let touch = 1 - gap / tuning.blastReach
            let share = (section.id == m.section && m.route.isEmpty ? 1 : 0.35) * touch * touch * touch
            if section.id == m.section { result.section = section.id }
            guard ownsWalls else { continue }
            b.masonry[section.id] = max(0, b.masonry[section.id] - tuning.powder * share * 4 / (tuning.masonryStrength * 2 * section.thickness))
            if b.masonry[section.id] <= 0 {
                fallen[section.id] = true
                result.section = section.id
                result.destroyed = true
            }
        }
        note(result)
        for u in foes.indices where foes[u].hp > 0 {
            let gap = span(SIMD3(foes[u].x, foes[u].y, foes[u].z), at)
            guard gap < tuning.blastReach else { continue }
            harm(u, tuning.blastMen * foes[u].hp * (1 - gap / tuning.blastReach), b)
        }
        for k in all.indices where k != i && all[k].state != .wrecked {
            let gap = max(0, span(SIMD3(all[k].x, all[k].y, all[k].z), at) - all[k].kind.spec.size)
            if gap < tuning.blastReach * 0.6, all[k].kind == .powderCharge { all[k].heat = 1; continue }
            if gap < tuning.blastReach { damage(k, energy: 90000 * (1 - gap / tuning.blastReach), flame: 0.5 * (1 - gap / tuning.blastReach)) }
        }
    }

    private func direction(_ heading: Double, _ elevation: Double) -> SIMD3<Double> {
        SIMD3(sin(heading) * cos(elevation), sin(elevation), cos(heading) * cos(elevation))
    }

    private func note(_ s: Strike) {
        strikes.append(s)
        if strikes.count > 256 { strikes.removeFirst(strikes.count - 256) }
    }

    private func damage(_ i: Int, energy: Double, flame: Double = 0) {
        guard all[i].state != .wrecked else { return }
        let spec = all[i].kind.spec
        let shelter = all[i].kind == .coveredRam ? 0.35 : 1
        all[i].hp -= energy / spec.toughness
        let toll = min(4, energy / 3500) * shelter
        var lost = Int(toll)
        if roll(i) < toll - Double(lost) { lost += 1 }
        all[i].crew = max(0, all[i].crew - lost)
        if flame > 0, roll(i) < flame * (all[i].kind == .coveredRam ? 0.4 : 1) { all[i].heat = max(all[i].heat, 0.35) }
        if all[i].hp <= 0, flame > 0, all[i].kind == .powderCharge, all[i].built > 0.5 { all[i].hp = 0.01; all[i].heat = 1 }
        if all[i].hp <= 0 { wreck(i) }
    }

    private func wreck(_ i: Int) {
        all[i].drive = 0
        all[i].swing = 0
        all[i].lift = 0
        all[i].hp = 0
        all[i].heat = 0
        all[i].release = nil
        all[i].state = .wrecked
        all[i].brokenAt = time
        all[i].reload = 0
        all[i].route = []
        all[i].engaged = false
        all[i].aimed = false
        all[i].bound = nil
        all[i].built = max(0.05, all[i].built)
    }

    private func harass(_ b: any MachineGround) {
        for u in foes.indices {
            let unit = foes[u]
            guard unit.hp > 0 else { continue }
            for i in all.indices where all[i].attacker != unit.attacker && all[i].state != .wrecked {
                let gap = SIMD2(unit.x - all[i].x, unit.z - all[i].z), near = hypot(gap.x, gap.y)
                guard near < 12 else { continue }
                let below = all[i].post != nil && (gap * SIMD2(sin(all[i].home), cos(all[i].home))).sum() < -2
                guard below ? near < 12 : near < 4.5 && abs(unit.y - all[i].y) < 3 else { continue }
                if all[i].crew > 0 { bleed(i, tuning.meleeHarm * tuning.pace * unit.hp * tick) }
                else if !below {
                    all[i].hp -= tuning.sabotage * tuning.pace * unit.hp * tick
                    if all[i].hp <= 0 { wreck(i) }
                }
            }
            guard unit.kind == 1, !unit.engaged else { continue }
            var best: Int? = nil
            var near = 1.0
            for i in all.indices where all[i].attacker != unit.attacker && all[i].crew > 0 && all[i].state != .wrecked {
                let range = max(8, tuning.sight - unit.fatigue * 2 + (unit.y - all[i].y) * tuning.sightPerMetre)
                let d = hypot(all[i].x - unit.x, all[i].z - unit.z) / range
                if d < near { near = d; best = i }
            }
            if let best, sees(unit, all[best]), b.machineArrow(u) { bleed(best, tuning.arrowHarm * unit.hp * all[best].kind.spec.cover * (1.25 - near * 0.55)) }
        }
    }

    private func sees(_ unit: MachineTarget, _ m: Machine) -> Bool {
        let from = SIMD3(unit.x, unit.y + 1.6, unit.z), to = SIMD3(m.x, m.y + 1.4, m.z)
        let long = span(from, to)
        guard long > 6 else { return true }
        let rise = long * 0.12
        for k in 1..<12 {
            let t = Double(k) / 12
            guard t * long > 3, (1 - t) * long > 2.6 else { continue }
            if contact(from + (to - from) * t + SIMD3(0, rise * 4 * t * (1 - t), 0)) != nil { return false }
        }
        return true
    }

    private func bleed(_ i: Int, _ amount: Double) {
        all[i].wounds += amount
        while all[i].wounds >= 1, all[i].crew > 0 {
            all[i].wounds -= 1
            all[i].crew = max(0, all[i].crew - 1)
        }
    }

    private enum Contact {
        case ground, stone(Int?), gate(Int)
    }

    private func contact(_ p: SIMD3<Double>) -> Contact? {
        if p.y > MachineMap.summit { return p.y < 60 && p.y <= MachineMap.ground(p.x, p.z) ? .ground : nil }
        for line in MachineMap.lines {
            guard p.x > line.low.x, p.x < line.high.x, p.z > line.low.y, p.z < line.high.y else { continue }
            let d = SIMD2(p.x, p.z) - line.a
            let along = (d * line.along).sum(), off = abs(d.x * line.along.y - d.y * line.along.x)
            guard off < line.half, along > -line.half, along < line.long + line.half else { continue }
            if let door = line.gates.first(where: { along > $0.from && along < $0.to }) {
                let rise = p.y - door.base
                if rise < 0 { return .ground }
                if door.lintel > 0 && rise >= door.lintel { if rise < 8.7 { return .stone(nil) } else { continue } }
                if !open[door.id] && off < 0.6 && rise < 6 { return .gate(door.id) }
                continue
            }
            if let piece = line.sections.first(where: { along >= $0.from && along <= $0.to }) {
                let section = MachineMap.sections[piece.id], rise = p.y - section.base
                if rise < (fallen[piece.id] ? 1.1 : section.height) { return .stone(fallen[piece.id] ? nil : piece.id) }
                continue
            }
            if p.y < line.fallback.base + line.fallback.height { return .stone(nil) }
        }
        return p.y <= MachineMap.ground(p.x, p.z) ? .ground : nil
    }

    private func glide(_ p: inout SIMD3<Double>, _ v: inout SIMD3<Double>, _ drag: Double, _ air: SIMD3<Double>, _ h: Double) {
        func pull(_ v: SIMD3<Double>) -> SIMD3<Double> {
            let slip = v - air
            return SIMD3(0, -Machines.gravity, 0) - slip * (drag * length(slip))
        }
        let middle = v + pull(v) * (h / 2)
        p += middle * h
        v += pull(middle) * h
    }

    private func fly(_ b: any MachineGround) {
        let h = tick / 2
        for s in shots.indices where shots[s].landed == nil {
            let drag = shots[s].kind.spec.drag, air = breeze(shots[s].position)
            for _ in 0..<2 where shots[s].landed == nil {
                let before = shots[s].position
                var p = before, v = shots[s].velocity
                glide(&p, &v, drag, air, h)
                shots[s].position = p
                shots[s].velocity = v
                strike(s, b, before)
            }
            if time - shots[s].born > 14 { shots[s].landed = time }
        }
        shots.removeAll { $0.landed.map { time - $0 > 18 } ?? false }
        if shots.count > 60 { shots.removeFirst(shots.count - 60) }
    }

    private func strike(_ s: Int, _ b: any MachineGround, _ before: SIMD3<Double>) {
        let shot = shots[s]
        let heavy = shot.mass > 20
        let p = shot.position
        let energy = 0.5 * shot.mass * square(shot.velocity)
        if !shot.dead {
            for flyer in flyers where flyer.attacker != all[shot.machine].attacker {
                let step = p - before, t = max(0, min(1, ((flyer.position - before) * step).sum() / max(1e-9, square(step))))
                guard span(before + step * t, flyer.position) < flyer.radius else { continue }
                b.machineWound(flyer: flyer.id, energy: energy)
                note(Strike(machine: shot.machine, kind: shot.kind, x: p.x, y: p.y, z: p.z, energy: energy, radius: 0.3, time: time, mass: shot.mass, velocity: shot.velocity))
                shots[s].dead = true
                shots[s].velocity *= 0.1
                return
            }
            for i in all.indices where i != shot.machine && all[i].state != .wrecked {
                let spec = all[i].kind.spec
                let gap = p - SIMD3(all[i].x, all[i].y + spec.center, all[i].z)
                guard length(gap) < spec.size else { continue }
                damage(i, energy: energy * (heavy ? (all[i].kind == .coveredRam ? tuning.roofDeflection : 1) : tuning.boltOnTimber), flame: all[i].kind == .powderCharge ? 0.12 : 0)
                note(Strike(machine: shot.machine, kind: shot.kind, x: p.x, y: p.y, z: p.z, energy: energy, radius: 0.5, time: time,
                            destroyed: all[i].state == .wrecked, mass: shot.mass, velocity: shot.velocity))
                shots[s].dead = true
                shots[s].velocity *= heavy ? 0.25 : 0.04
                return
            }
            if !heavy { pierce(s, b, span(before, p)) }
        }
        guard let contact = contact(p) else { return }
        let force = 0.5 * shot.mass * square(shots[s].velocity)
        var result = Strike(machine: shot.machine, kind: shot.kind, x: p.x, y: max(MachineMap.ground(p.x, p.z), p.y), z: p.z, energy: force, radius: heavy ? 1.15 : 0.25, time: time, mass: shot.mass, velocity: shots[s].velocity)
        if case .ground = contact {
            shots[s].position.y = MachineMap.ground(p.x, p.z)
            if heavy && !shot.dead && force > 900 { crush(b, p, force, result.radius) }
            if !shot.dead && force > 60 { note(result) }
            if heavy && shot.bounces < 3 && length(shots[s].velocity) > 3 {
                shots[s].bounces += 1
                shots[s].velocity *= SIMD3(0.5, -0.22, 0.5)
            } else {
                shots[s].landed = time
            }
            return
        }
        switch contact {
        case .gate(let gate):
            if !shot.dead {
                if ownsWalls { b.gates[gate] = max(0, b.gates[gate] - force * (heavy ? 1 : 0.25) / tuning.gateStrength) }
                open[gate] = b.gates[gate] <= 0
                result.gate = gate
                result.destroyed = open[gate]
            }
        case .stone(let index):
            result.section = index
            if let index, heavy, !shot.dead, ownsWalls, b.masonry[index] > 0 {
                b.masonry[index] = max(0, b.masonry[index] - force * 4 / (tuning.masonryStrength * MachineMap.sections[index].thickness))
                if b.masonry[index] <= 0 {
                    fallen[index] = true
                    result.destroyed = true
                }
            }
        case .ground: break
        }
        if !shot.dead { note(result) }
        shots[s].position = before
        if heavy {
            shots[s].dead = true
            shots[s].velocity *= SIMD3(-0.12, 0.05, -0.12)
            if self.contact(before) != nil { shots[s].landed = time }
        } else {
            shots[s].landed = time
        }
    }

    private func pierce(_ s: Int, _ b: any MachineGround, _ stretch: Double) {
        let p = shots[s].position
        for u in foes.indices where foes[u].hp > 0 {
            guard abs(foes[u].x - p.x) < 2.75, abs(foes[u].z - p.z) < 2.3, p.y - foes[u].y > -0.4, p.y - foes[u].y < 0.95 else { continue }
            let energy = 0.5 * shots[s].mass * square(shots[s].velocity)
            guard energy > 40 else { return }
            let crowd = Machines.company * foes[u].hp / (5.5 * 4.6)
            let men = min(energy / 200, crowd * 0.34 * stretch)
            harm(u, men, b)
            shots[s].velocity *= max(0, 1 - men * 200 / energy).squareRoot()
            if !shots[s].pierced.contains(u) {
                shots[s].pierced.append(u)
                note(Strike(machine: shots[s].machine, kind: shots[s].kind, x: p.x, y: p.y, z: p.z, energy: energy, radius: 0.25, time: time))
            }
            return
        }
    }

    private func harm(_ u: Int, _ men: Double, _ b: any MachineGround) {
        let share = men / Machines.company
        foes[u].hp = max(0, foes[u].hp - share)
        b.machineHarm(u, share)
    }

    private func crush(_ b: any MachineGround, _ p: SIMD3<Double>, _ energy: Double, _ radius: Double) {
        for u in foes.indices where foes[u].hp > 0 {
            let ox = min(p.x + radius, foes[u].x + 2.75) - max(p.x - radius, foes[u].x - 2.75)
            let oz = min(p.z + radius, foes[u].z + 2.3) - max(p.z - radius, foes[u].z - 2.3)
            guard ox > 0, oz > 0, abs(foes[u].y - p.y) < 2 else { continue }
            let crowd = Machines.company * foes[u].hp / (5.5 * 4.6)
            let men = min(energy / 1200, crowd * ox * oz * .pi / 4)
            harm(u, men, b)
        }
    }

    private func path(_ m: Machine, _ heading: Double, _ elevation: Double, _ tension: Double) -> (points: [SIMD3<Double>], hit: Bool) {
        var p = Machines.muzzle(m, heading: heading, elevation: elevation, bolt: 2)
        var v = m.kind == .dropCrane ? .zero : direction(heading, elevation) * m.kind.spec.speed(tension, m.kind)
        var points = [p]
        let air = wind
        for n in 1...900 {
            glide(&p, &v, m.kind.spec.drag, air, tick / 2)
            let end = contact(p) != nil
            if n % 6 == 0 || end { points.append(p) }
            if end { return (points, true) }
        }
        return (points, false)
    }

    private func cross(_ m: Machine, _ heading: Double, _ elevation: Double, _ tension: Double, _ target: SIMD3<Double>) -> (height: Double, side: Double) {
        var p = Machines.muzzle(m, heading: heading, elevation: elevation, bolt: 2)
        var v = direction(heading, elevation) * m.kind.spec.speed(tension, m.kind)
        let distance = hypot(target.x - m.x, target.z - m.z)
        let line = SIMD2((target.x - m.x) / distance, (target.z - m.z) / distance)
        let air = wind
        let h = tick
        for _ in 0..<480 {
            let old = p
            glide(&p, &v, m.kind.spec.drag, air, h)
            let flat = SIMD2(p.x - m.x, p.z - m.z), was = SIMD2(old.x - m.x, old.z - m.z)
            let along = (flat * line).sum(), prior = (was * line).sum()
            if along >= distance {
                let q = old + (p - old) * ((distance - prior) / max(1e-9, along - prior))
                return (q.y, (q.x - m.x) * line.y - (q.z - m.z) * line.x)
            }
            if p.y < -30 { break }
        }
        return (-100, 0)
    }

    private func solve(_ m: Machine, _ target: SIMD3<Double>, sky: Bool = false) -> (heading: Double, elevation: Double, tension: Double)? {
        let spec = m.kind.spec
        let home = m.home, arc = m.post == nil ? Double.pi : spec.arc
        let distance = hypot(target.x - m.x, target.z - m.z)
        guard distance > 4 else { return nil }
        let bearing = atan2(target.x - m.x, target.z - m.z)
        guard abs(turn(home, bearing)) <= arc else { return nil }
        let torsion = m.kind != .trebuchet
        var options: [(elevation: Double?, tension: Double)] = []
        if torsion { options = [(nil, 1), (nil, 0.75), (0.7, 0), (0.86, 0), (0.55, 0)] }
        else { options = [(0.78, 0), (0.9, 0), (0.68, 0), (1.0, 0)] }
        if sky { options = [(nil, 1)] }
        for option in options {
            if let e = option.elevation, !spec.elevation.contains(e) { continue }
            var heading = bearing, elevation = option.elevation ?? 0, tension = option.tension
            var reached = true
            for pass in 0..<2 {
                var low = option.elevation == nil ? spec.elevation.lowerBound : spec.leastTension
                var high = option.elevation == nil ? min(sky ? 1.2 : 0.62, spec.elevation.upperBound) : 1
                func test(_ value: Double) -> (height: Double, side: Double) {
                    option.elevation == nil ? cross(m, heading, value, tension, target) : cross(m, heading, elevation, value, target)
                }
                if test(high).height < target.y || test(low).height > target.y { reached = false; break }
                for _ in 0..<(pass == 0 ? 9 : 13) {
                    let mid = (low + high) / 2
                    if test(mid).height < target.y { low = mid } else { high = mid }
                }
                let value = (low + high) / 2
                if option.elevation == nil { elevation = value } else { tension = value }
                heading -= atan2(test(value).side, distance)
            }
            guard reached, abs(turn(home, heading)) <= arc else { continue }
            if sky { return (m.heading + turn(m.heading, heading), elevation, tension) }
            let track = path(m, heading, elevation, tension)
            let loose = torsion ? 3.0 : 5
            guard track.hit, let end = track.points.last else { continue }
            let close = track.points.contains { span($0, target) < loose }
            if close && span(end, target) < max(loose + 1, distance * 0.2) { return (m.heading + turn(m.heading, heading), elevation, tension) }
        }
        return nil
    }

    private func command(_ i: Int, _ b: any MachineGround) {
        guard usable(all[i]), !b.over else { return }
        all[i].think -= tick
        guard all[i].think <= 0 else { return }
        let ready = all[i].state == .ready
        let slack = tuning.think[max(0, min(2, b.skill[all[i].attacker ? 0 : 1]))]
        all[i].think = (ready ? slack * 0.5 : slack) / tuning.pace
        let need = max(all[i].wear, 1 - all[i].hp)
        if all[i].task != .repair && need > 0.45 && all[i].built >= 1 && stores[all[i].attacker ? 0 : 1].timber > 3 && !(all[i].kind == .coveredRam && all[i].gate != nil) {
            all[i].task = .repair
            return
        }
        if all[i].task == .repair && need < 0.12 { all[i].task = .operate }
        guard all[i].task == .operate, all[i].built >= 1, all[i].bound == nil, all[i].ammo > 0 else { return }
        if all[i].kind == .powderCharge { sap(i, b); return }
        if all[i].kind == .ballista || all[i].kind == .springald {
            if all[i].quarry != nil { return }
            let near = flyers.filter { $0.attacker != all[i].attacker && span($0.position, SIMD3(all[i].x, all[i].y, all[i].z)) < 120 }
                .min { span($0.position, SIMD3(all[i].x, all[i].y, all[i].z)) < span($1.position, SIMD3(all[i].x, all[i].y, all[i].z)) }
            if let near, track(i, near.id) { return }
        }
        if all[i].kind == .coveredRam {
            if let gate = all[i].gate, need > 0.55 { withdraw(i, gate); return }
            if atGate(all[i]) { _ = loose(i); return }
            guard all[i].gate == nil, all[i].route.isEmpty else { return }
            let costs = roads(all[i], from: start(all[i])).cost
            var pick: (score: Double, gate: Int)?
            for gate in Site.gates where gate.kind == .gate && b.gates[gate.id] > 0 {
                guard let path = Site.paths.first(where: { $0.gate == gate.id }) else { continue }
                let cost = min(costs[path.from], costs[path.to])
                guard cost < .infinity else { continue }
                let near = foes.reduce(0.0) { $0 + ($1.hp > 0 && $1.attacker && hypot($1.x - gate.at.x, $1.z - gate.at.z) < 38 ? $1.hp : 0) }
                let score = min(3, near) - cost * 0.012 + (1 - b.gates[gate.id]) * 2 + (gate.ring == .keep ? 1.5 : 0)
                if score > pick?.score ?? -.infinity { pick = (score, gate.id) }
            }
            if let pick { _ = lay(i, Site.gates[pick.gate].at.x, 1, Site.gates[pick.gate].at.z) }
            return
        }
        for target in targets(i, b).prefix(3) {
            if lay(i, target.x, target.y, target.z) {
                all[i].idle = 0
                if all[i].state == .ready { _ = loose(i) }
                return
            }
        }
        all[i].idle += 1
        if all[i].idle >= 6, all[i].attacker, all[i].kind == .trebuchet || all[i].kind == .springald { wander(i) }
    }

    private func sap(_ i: Int, _ b: any MachineGround) {
        if all[i].section != nil {
            if all[i].route.isEmpty && all[i].loaded { _ = loose(i) }
            return
        }
        var pick: (score: Double, x: Double, z: Double)?
        for section in MachineMap.sections where !fallen[section.id] && section.ring == .outer && !all.contains(where: { $0.section == section.id && $0.state != .wrecked }) {
            var friends = 0.0, enemies = 0.0
            for u in foes where u.hp > 0 {
                let far = hypot(u.x - section.x, u.z - section.z)
                if u.attacker == all[i].attacker { if far < 42 { friends += u.hp } } else if far < 13 { enemies += u.hp }
            }
            guard friends > 0.5 else { continue }
            let score = min(3, friends) * 0.5 - enemies * 1.5 + (1 - b.masonry[section.id]) * 2 - hypot(section.x - all[i].x, section.z - all[i].z) * 0.015
            if score > pick?.score ?? -.infinity { pick = (score, section.x, section.z) }
        }
        if let pick { _ = lay(i, pick.x, 0, pick.z) }
    }

    private func wander(_ i: Int) {
        all[i].idle = 0
        let costs = roads(all[i], from: start(all[i])).cost
        let here = MachineMap.zone(all[i].x, all[i].z)
        var list: [(score: Double, zone: Int)] = []
        for zone in Site.zones where zone.engines && zone.id != here && costs[zone.id] < .infinity {
            let friends = foes.reduce(0.0) { $0 + ($1.hp > 0 && $1.attacker == all[i].attacker && hypot($1.x - zone.at.x, $1.z - zone.at.z) < 40 ? $1.hp : 0) }
            let walls = MachineMap.sections.contains { !fallen[$0.id] && hypot($0.x - zone.at.x, $0.z - zone.at.z) < 60 }
            if friends > 0.5 && walls { list.append((min(4, friends) - costs[zone.id] * 0.01, zone.id)) }
        }
        for option in list.sorted(by: { ($0.score, $1.zone) > ($1.score, $0.zone) }).prefix(3) {
            if let at = spot(i, zone: option.zone), send(i, at.x, at.z) { return }
        }
    }

    private func targets(_ i: Int, _ b: any MachineGround) -> [SIMD3<Double>] {
        let m = all[i]
        var list: [(score: Double, point: SIMD3<Double>)] = []
        let way = SIMD2(sin(m.home), cos(m.home)), across = SIMD2(way.y, -way.x)
        if m.kind == .trebuchet {
            for section in MachineMap.sections where !fallen[section.id] {
                let gap = SIMD2(m.x - section.x, m.z - section.z), far = hypot(gap.x, gap.y)
                guard far < 74 else { continue }
                let friends = foes.reduce(0.0) { $0 + ($1.hp > 0 && $1.attacker == m.attacker && hypot($1.x - section.x, $1.z - section.z) < 32 ? $1.hp : 0) }
                let along = SIMD2(section.to.x - section.from.x, section.to.z - section.from.z)
                var n = SIMD2(along.y, -along.x) / hypot(along.x, along.y)
                if (n * gap).sum() < 0 { n = -n }
                let face = SIMD2(section.x, section.z) + n * (section.thickness / 2 + 0.3)
                list.append((8 - b.masonry[section.id] * 4 - far * 0.03 + min(2, friends * 0.4) - (section.ring == .outer ? 0 : 2), SIMD3(face.x, section.base + section.height * (m.y > section.base + 4 ? 0.95 : 0.6), face.y)))
            }
            for gate in Site.gates where b.gates[gate.id] > 0 && gate.kind == .gate {
                let crowded = foes.contains { $0.attacker && $0.hp > 0 && hypot($0.x - gate.at.x, $0.z - gate.at.z) < 9 } || all.contains { $0.gate == gate.id && $0.state != .wrecked }
                let n = MachineMap.outward(gate.id)
                if !crowded && hypot(gate.at.x - m.x, gate.at.z - m.z) < 74 {
                    list.append((4 - b.gates[gate.id], SIMD3(gate.at.x + n.x * 0.6, MachineMap.ground(gate.at.x, gate.at.z) + 2.6, gate.at.z + n.y * 0.6)))
                }
            }
        }
        if m.kind == .springald || m.kind == .ballista {
            for foe in all where foe.attacker != m.attacker && foe.crew > 0 && foe.state != .wrecked && foe.kind != .coveredRam && !(foe.kind == .powderCharge && foe.section == nil) {
                let worth = foe.kind == .powderCharge ? 0.9 : m.attacker ? 0.6 : (foe.kind == .springald ? 0.34 : 0.24)
                list.append((worth, SIMD3(foe.x, foe.y + foe.kind.spec.center, foe.z)))
            }
        }
        for u in foes where u.hp > 0 && u.attacker != m.attacker {
            if m.kind == .dropCrane {
                let d = SIMD2(u.x - m.x, u.z - m.z), ahead = (d * way).sum(), side = (d * across).sum()
                let x = max(-3.5, min(3.5, side)), z = max(3.2, min(5.3, ahead))
                if abs(x - side) < 2.2 && abs(z - ahead) < 1.8 && u.y < m.y - 4 {
                    let at = SIMD2(m.x, m.z) + way * z + across * x
                    list.append((u.hp * 0.8, SIMD3(at.x, u.y, at.y)))
                }
                continue
            }
            let far = hypot(u.x - m.x, u.z - m.z)
            if far > 150 { continue }
            let risk = foes.contains { $0.attacker == m.attacker && $0.hp > 0 && hypot($0.x - u.x, $0.z - u.z) < 7.5 }
            if risk { continue }
            list.append((u.hp * 0.5 + (u.engaged ? 0.25 : 0) - far * 0.006, SIMD3(u.x, u.y + 0.4, u.z)))
        }
        if m.kind == .dropCrane {
            for foe in all where foe.kind == .coveredRam && foe.state != .wrecked && foe.gate == m.post && foe.route.isEmpty {
                list.append((3, SIMD3(m.x, foe.y + 2, m.z) + SIMD3(way.x, 0, way.y) * 5.2))
            }
        }
        return list.sorted { $0.score > $1.score }.map { $0.point }
    }
}

struct MachineFrame {
    var all: [Machine] = []
    var shots: [MachineShot] = []
    var time = 0.0
    var load = MachineTuning.night.load
    var air = AirState()
    var wet = 0.3
    var trolls: [Int: Double] = [:]
    var hitches: [[MachineHitch]] = []
    var hidden: Set<Int> = []
}

struct MachineWish {
    var slot: Int
    var x: Double
    var z: Double
    var health = 1.0
    var hands = 1.0
    var shown = true
    var moving = false
    var ready = 0.0
    var reload = 50.0
    var aim: SIMD3<Double>? = nil
    var gate: Int? = nil
    var working = false
    var blown = false
    var jump = false
    var halt = false
    var bearing: Double? = nil
}

struct MachineThrow {
    var id: Int
    var slot: Int
    var target: SIMD3<Double>
    var loosed: Double
    var lands: Double
    var speed: Double? = nil
    var swing: Double? = nil
}

struct MachineSway {
    var pitch = 0.0, roll = 0.0
    private var pitching = 0.0, rolling = 0.0
    private var drive = 0.0, swing = 0.0
    private var pull = 0.0, twist = 0.0
    private var lean = SIMD2<Double>()
    private var known = false
    static let step = 1.0 / 90
    static let reach = 0.022

    init() {}

    mutating func update(_ kind: MachineKind, bed: SIMD2<Double>, shake: SIMD2<Double>, drive now: Double, swing turn: Double, after: Double, steps: Int) {
        if !known { known = true; lean = bed; pitch = bed.x + shake.x; roll = bed.y + shake.y; drive = now; swing = turn }
        guard steps > 0 else { return }
        let h = MachineSway.step, span = Double(steps) * h
        let rate = kind == .trebuchet ? 4.6 : kind == .coveredRam ? 6.5 : 8.5, ease = 0.13
        let push = max(-0.4, min(0.4, (now - drive) / span)), wrench = max(-0.4, min(0.4, (turn - swing) / span))
        drive = now
        swing = turn
        let tap = kind == .trebuchet ? 0.085 : kind == .springald ? 0.11 : 0.07
        let soft = h / 0.25, settle = h / 1.2, limit = MachineSway.reach
        for k in 0..<min(steps, 180) {
            let q = after - Double(min(steps, 180) - k) * h
            if q > 0 && q < 0.09 { pitching += (kind == .springald ? tap : -tap) / 8 }
            pull += (push - pull) * soft
            twist += (wrench - twist) * soft
            lean += (bed - lean) * settle
            let x = lean.x + shake.x + max(-limit, min(limit, pull * 0.22)), y = lean.y + shake.y - max(-limit, min(limit, twist * 0.3))
            pitching += (rate * rate * (x - pitch) - 2 * ease * rate * pitching) * h
            rolling += (rate * rate * (y - roll) - 2 * ease * rate * rolling) * h
            pitch += pitching * h
            roll += rolling * h
        }
    }
}

final class MachineTroupe {
    struct Role { let kind: MachineKind; let attacker: Bool; let scale: Double }
    private struct Actor {
        var machine: Machine
        var trail: [SIMD2<Double>] = []
        var mark = SIMD2<Double>()
        var known = false
        var aim: SIMD3<Double>?
        var since = 1000.0
        var rush = 1.0
        var pending: MachineThrow?
        var loosedAt = -1000.0
        var gate: Int?
        var beat = 0.0
        var way: [SIMD2<Double>] = []
        var think = 0.0
    }
    private struct Stone { var shot: MachineShot; let from: SIMD3<Double>; let speed: SIMD3<Double>; let mark: MachineThrow; var fall: SIMD3<Double>? }

    static let siege: [Role] = [Role(kind: .trebuchet, attacker: true, scale: 1.35), Role(kind: .trebuchet, attacker: true, scale: 1.35),
                                Role(kind: .trebuchet, attacker: false, scale: 0.95), Role(kind: .trebuchet, attacker: false, scale: 0.95),
                                Role(kind: .coveredRam, attacker: true, scale: 1.6), Role(kind: .coveredRam, attacker: true, scale: 1.6),
                                Role(kind: .powderCharge, attacker: true, scale: 1), Role(kind: .powderCharge, attacker: true, scale: 1)]

    static let topSpeed = [0.75, 0.85, 0.7, 0.5, 0, 1.2]
    static let launch = [0.05, 0.05, 0.08, 0.06, 0.05, 0.35]
    static let halt = [0.09, 0.08, 0.14, 0.1, 0.1, 0.7]
    static let topTurn = [0.05, 0.09, 0.12, 0.2, 0.08, 0.9]
    static let twist = [0.012, 0.02, 0.04, 0.12, 0.03, 0.9]
    static let strain = [3.0, 3.5, 2, 1.5, 1.5, 0.4]
    static let haste = 1.45
    static let step = 1.0 / 60

    let roles: [Role]
    var ground: (Double, Double) -> Double
    private var actors: [Actor] = []
    private var stones: [Stone] = []
    private var seen: Set<Int> = []
    private var remainder = 0.0
    private(set) var strikes: [Strike] = []
    private(set) var frame = MachineFrame()
    var trolls: [Int: Double] = [:]
    private var drawn: Set<Int> = []
    private var gone: Set<Int> = []

    init(_ roles: [Role] = MachineTroupe.siege, ground: @escaping (Double, Double) -> Double = { MachineMap.ground($0, $1) }) {
        self.roles = roles
        self.ground = ground
        reset()
    }

    func reset() {
        actors = roles.enumerated().map { i, role in
            var m = Machine(id: i, kind: role.kind, attacker: role.attacker, x: 0, y: 0, z: 0, heading: role.attacker ? .pi : 0, elevation: role.kind == .trebuchet ? 0.8 : 0,
                            crew: role.kind.spec.crew, ammo: 1, goalHeading: role.attacker ? .pi : 0, goalElevation: role.kind == .trebuchet ? 0.8 : 0, dice: UInt64(i + 1))
            m.goalTension = role.kind == .trebuchet ? 0.7 : 1
            m.loaded = role.kind != .powderCharge
            m.state = .ready
            return Actor(machine: m)
        }
        stones = []
        seen = []
        strikes = []
        remainder = 0
        drawn = []
        gone = Set(roles.indices)
        frame = MachineFrame(hidden: Set(roles.indices))
    }

    func takeStrikes() -> [Strike] {
        defer { strikes = [] }
        return strikes
    }

    func update(_ wishes: [MachineWish], _ throwing: [MachineThrow], time: Double, dt: Double, air: AirState, wet: Double) {
        var hidden = Set(roles.indices)
        for w in wishes where actors.indices.contains(w.slot) && w.x.isFinite && w.z.isFinite {
            if w.shown { hidden.remove(w.slot) }
            follow(w, dt > 20)
        }
        for t in throwing where !seen.contains(t.id) && actors.indices.contains(t.slot) {
            seen.insert(t.id)
            take(t, time)
        }
        gone.subtract(wishes.map(\.slot))
        remainder = min(20, remainder + max(0, dt))
        var start = time - remainder
        while remainder >= MachineTroupe.step {
            remainder -= MachineTroupe.step
            start += MachineTroupe.step
            for w in wishes where actors.indices.contains(w.slot) { act(w, start) }
        }
        let now = time - remainder
        fly(now)
        frame.all = actors.map(\.machine)
        frame.shots = stones.map(\.shot)
        frame.time = now
        frame.air = air
        frame.wet = wet
        frame.trolls = trolls
        frame.hitches = frame.all.map { $0.kind == .coveredRam ? Machines.hitches($0, ground: ground) : [] }
        frame.hidden = hidden
        drawn = Set(roles.indices).subtracting(hidden)
    }

    private func follow(_ w: MachineWish, _ skipped: Bool) {
        let at = SIMD2(w.x, w.z)
        let i = w.slot
        let here = SIMD2(actors[i].machine.x, actors[i].machine.z), gap = hypot(at.x - here.x, at.y - here.y)
        if !actors[i].known || w.jump || gap > 90 && (skipped || !w.shown && !drawn.contains(i)) {
            actors[i].known = true
            actors[i].trail = []
            actors[i].mark = at
            actors[i].machine.x = at.x
            actors[i].machine.z = at.y
            actors[i].machine.y = ground(at.x, at.y)
            actors[i].machine.drive = 0
            actors[i].machine.swing = 0
            if let bearing = w.bearing { actors[i].machine.heading = bearing }
            else if let aim = w.aim { actors[i].machine.heading = atan2(aim.x - at.x, aim.z - at.y) }
        } else {
            let step = hypot(at.x - actors[i].mark.x, at.y - actors[i].mark.y)
            if step > 1.5 && (step < 15 || gap < 15 || open(here, at)) {
                if step >= 15 && gap >= 15 { actors[i].trail = [] }
                if gap < 2.5 { actors[i].trail = [] }
                else if let back = actors[i].trail.firstIndex(where: { hypot($0.x - at.x, $0.y - at.y) < 1.4 }) { actors[i].trail.removeSubrange(back...) }
                actors[i].trail.append(at)
                actors[i].mark = at
            }
        }
        if let aim = w.aim, actors[i].pending == nil { actors[i].aim = aim }
    }

    private func open(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Bool {
        func side(_ p: SIMD2<Double>, _ q: SIMD2<Double>, _ r: SIMD2<Double>) -> Double { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        return !Site.walls.contains { w in
            let p = SIMD2(w.from.x, w.from.z), q = SIMD2(w.to.x, w.to.z)
            return side(a, b, p) * side(a, b, q) < 0 && side(p, q, a) * side(p, q, b) < 0
        }
    }

    private func clear(_ i: Int, _ j: Int) -> Double {
        let size = [5.0, 3, 3, 3, 3, 1.2]
        return size[roles[i].kind.rawValue] + size[roles[j].kind.rawValue]
    }

    private func others(_ i: Int) -> [(at: SIMD2<Double>, clear: Double, moving: Bool, slot: Int)] {
        actors.indices.filter { $0 != i && actors[$0].known && !gone.contains($0) }.map { j in
            (SIMD2(actors[j].machine.x, actors[j].machine.z), clear(i, j), abs(actors[j].machine.drive) > 0.02, j)
        }
    }

    private func aside(_ p: SIMD2<Double>, _ all: [(at: SIMD2<Double>, clear: Double, moving: Bool, slot: Int)], _ from: SIMD2<Double>) -> SIMD2<Double> {
        var p = p
        for _ in 0..<4 {
            guard let o = all.first(where: { hypot(p.x - $0.at.x, p.y - $0.at.y) < $0.clear }) else { break }
            var out = p - o.at
            if hypot(out.x, out.y) < 0.5 { out = from - o.at }
            let long = hypot(out.x, out.y)
            out = long < 0.01 ? SIMD2(1, 0) : out / long
            p = o.at + out * (o.clear + 0.4)
        }
        return p
    }

    private typealias Block = (at: SIMD2<Double>, clear: Double, moving: Bool, slot: Int)

    private func passes(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ all: [Block]) -> Bool {
        let way = b - a, long = max(1e-6, (way * way).sum())
        return all.allSatisfy { o in
            let t = max(0, min(1, ((o.at - a) * way).sum() / long)), gap = a + way * t - o.at
            return (gap * gap).sum() >= o.clear * o.clear
        }
    }

    private func around(_ from: SIMD2<Double>, _ to: SIMD2<Double>, _ all: [Block], _ way: inout [SIMD2<Double>], _ think: inout Double) -> SIMD2<Double>? {
        let near = all.map { o -> Block in
            let least = min(hypot(o.at.x - from.x, o.at.y - from.y), hypot(o.at.x - to.x, o.at.y - to.y))
            return (o.at, min(o.clear, least - 0.05), o.moving, o.slot)
        }
        if passes(from, to, near) { way = []; return to }
        while let p = way.first, hypot(p.x - from.x, p.y - from.y) < 0.8 { way.removeFirst() }
        if !way.isEmpty {
            var at = from, good = true
            for p in way + [to] { good = good && passes(at, p, near); at = p }
            if good { return way[0] }
        }
        think -= MachineTroupe.step
        if think > 0 { return way.first }
        think = 1
        var spots = [from, to]
        for o in all {
            for k in 0..<10 {
                let turn = Double(k) * .pi / 5, p = o.at + SIMD2(sin(turn), cos(turn)) * (o.clear + 1.2)
                if near.allSatisfy({ hypot($0.at.x - p.x, $0.at.y - p.y) > $0.clear }) { spots.append(p) }
            }
        }
        var cost = [Double](repeating: .infinity, count: spots.count), came = [Int](repeating: -1, count: spots.count), left = Set(spots.indices)
        cost[0] = 0
        while let k = left.min(by: { (cost[$0], $0) < (cost[$1], $1) }), cost[k] < .infinity, k != 1 {
            left.remove(k)
            for n in left {
                let sum = cost[k] + hypot(spots[n].x - spots[k].x, spots[n].y - spots[k].y)
                if sum < cost[n], passes(spots[k], spots[n], near), open(spots[k], spots[n]) { cost[n] = sum; came[n] = k }
            }
        }
        way = []
        guard cost[1] < .infinity else { return nil }
        var k = came[1]
        while k > 0 { way.insert(spots[k], at: 0); k = came[k] }
        return way.first ?? to
    }

    private func take(_ t: MachineThrow, _ time: Double) {
        guard t.lands > time - 0.5 else { return }
        actors[t.slot].aim = t.target
        actors[t.slot].pending = t
        actors[t.slot].since = max(0, time - t.loosed)
        let delay = actors[t.slot].machine.kind.spec.releaseDelay
        let span = t.lands - t.loosed, m = actors[t.slot].machine
        let flight = t.swing.map { max(0.3, span - $0) } ?? t.speed.map { max(0.3, hypot(t.target.x - m.x, t.target.z - m.z) / max(1, $0)) } ?? span
        actors[t.slot].rush = max(1, delay / max(0.45, min(delay, max(span * 0.42, span - flight))))
        actors[t.slot].machine.firedAt = time - actors[t.slot].since
        actors[t.slot].machine.tension = actors[t.slot].machine.goalTension
        actors[t.slot].machine.loaded = true
    }

    private func turn(_ a: Double, _ b: Double) -> Double { (b - a).remainder(dividingBy: 2 * .pi) }

    private func glide(_ rate: inout Double, _ gap: Double, _ top: Double, _ up: Double, _ down: Double) -> Double {
        let h = MachineTroupe.step
        let want = max(-1, min(1, gap * 1e9)) * min(top, (2 * down * abs(gap)).squareRoot() * 0.92)
        let limit = (rate * want >= 0 && abs(want) > abs(rate) ? up : down) * h
        rate += max(-limit, min(limit, want - rate))
        let step = rate * h
        if step * gap > 0 && abs(step) >= abs(gap) && abs(rate) <= down * h * 4 { rate = 0; return gap }
        return step
    }

    private func act(_ w: MachineWish, _ now: Double) {
        let i = w.slot, h = MachineTroupe.step
        var a = actors[i]
        let k = a.machine.kind, kind = k.rawValue
        a.machine.hp = max(0, min(1, w.health))
        a.machine.crew = w.health <= 0 ? 0 : max(2, min(k.spec.crew, Int((Double(k.spec.crew) * w.hands).rounded(.up))))
        if w.health <= 0 || w.blown {
            if a.machine.state != .wrecked {
                a.machine.state = .wrecked
                a.machine.brokenAt = now
                a.machine.ammo = w.blown ? 0 : 1
                a.pending = nil
                a.machine.drive = 0
                a.machine.swing = 0
            }
            actors[i] = a
            return
        }
        if a.machine.state == .wrecked { actors[i] = a; return }
        let place = SIMD2(a.machine.x, a.machine.z)
        var goal = a.trail.last ?? SIMD2(w.x, w.z), facing: Double?
        if k == .coveredRam, let gate = w.gate {
            let g = Site.gates[gate].at, n = MachineMap.outward(gate), side = SIMD2(n.y, -n.x)
            let own = place - SIMD2(g.x, g.z), out = (own * n).sum()
            let post = SIMD2(g.x, g.z) + n * (w.working ? Machines.ramStop : 17) + side * (w.working ? 0 : ((own * side).sum() < 0 ? -10 : 10))
            if w.working && abs((own * side).sum()) > 0.6 && out < 20 && a.gate != gate { goal = SIMD2(g.x, g.z) + n * 22 }
            else if w.working || a.gate == gate { goal = post; facing = w.working ? atan2(-n.x, -n.y) : nil }
            if a.gate != gate { if (own * own).sum() < 28 * 28 && abs((own * side).sum()) <= 0.6 { a.gate = gate } } 
            if hypot(own.x, own.y) < 34 { a.trail = [goal] }
        } else if let aim = a.aim, k != .coveredRam {
            facing = atan2(aim.x - place.x, aim.z - place.y)
        }
        let exact = k == .coveredRam && a.gate != nil, free = i >= 4 && !exact, all = free ? others(i) : []
        if free, let k = a.trail.dropLast().prefix(14).lastIndex(where: { c in all.contains { hypot($0.at.x - c.x, $0.at.y - c.y) < $0.clear + 0.5 } }) { a.trail.removeSubrange(0...k) }
        let end = free ? aside(a.trail.last ?? goal, all, place) : goal
        while a.trail.count > 1, hypot(a.trail[0].x - place.x, a.trail[0].y - place.y) < 1.2 { a.trail.removeFirst() }
        var next = a.trail.first ?? goal
        if free {
            if a.trail.count < 2 { next = end }
            if hypot(next.x - place.x, next.y - place.y) > 1.2 { next = around(place, next, all, &a.way, &a.think) ?? place }
        }
        let gap = next - place, distance = hypot(gap.x, gap.y)
        var room = distance, at = next
        for (n, c) in a.trail.enumerated().dropFirst() { let p = free && n == a.trail.count - 1 ? end : c; room += hypot(p.x - at.x, p.y - at.y); at = p }
        let start = exact ? 0.02 : 1.2
        let swinging = a.pending != nil || a.since < k.spec.releaseDelay
        let ahead = SIMD2(sin(a.machine.heading), cos(a.machine.heading)) * (a.machine.drive < 0 ? -1 : 1)
        let waits = all.contains { o in o.moving && o.slot < i && hypot(o.at.x - place.x, o.at.y - place.y) < o.clear + 3 && ((o.at - place) * ahead).sum() > 0 }
        let going = !w.halt && !waits && !swinging && (a.machine.drive != 0 || room > start) && room > 1e-6
        if going {
            if a.machine.strain < 1 && a.machine.drive == 0 && a.machine.swing == 0 {
                a.machine.strain = min(1, a.machine.strain + h / MachineTroupe.strain[kind])
            } else {
                let course = atan2(gap.x, gap.y)
                let back = abs(turn(a.machine.heading, course)) > (k == .coveredRam ? 2.2 : 1.7)
                let sign: Double = back ? -1 : 1
                let off = distance > 0.3 ? turn(a.machine.heading, back ? course + .pi : course) : 0
                a.machine.heading += glide(&a.machine.swing, off, MachineTroupe.topTurn[kind], MachineTroupe.twist[kind], MachineTroupe.twist[kind])
                if abs(off) > 0.2 || a.machine.drive * sign < 0 {
                    let step = glide(&a.machine.drive, 0, 0, 0, MachineTroupe.halt[kind])
                    a.machine.x += sin(a.machine.heading) * step
                    a.machine.z += cos(a.machine.heading) * step
                    a.machine.travel += step
                } else {
                    let climb = max(0.4, 1 - 2.5 * MachineMap.slope(place.x, place.y, ground: ground))
                    let pace = min(distance, abs(glide(&a.machine.drive, room * sign, min(a.way.isEmpty ? 9 : max(0.25, (1.6 * MachineTroupe.halt[kind] * distance).squareRoot()), free ? MachineTroupe.topSpeed[kind] + max(0, MachineTroupe.haste - MachineTroupe.topSpeed[kind]) * max(0, min(1, (room - 8) / 20)) : MachineTroupe.topSpeed[kind]) * climb, MachineTroupe.launch[kind], MachineTroupe.halt[kind])))
                    let way = distance > 1 ? SIMD2(sin(a.machine.heading), cos(a.machine.heading)) * sign : gap / max(1e-9, distance)
                    a.machine.x += way.x * pace
                    a.machine.z += way.y * pace
                    a.machine.travel += pace * sign
                }
            }
            a.machine.state = .rolling
        } else {
            if a.machine.drive != 0 {
                let step = glide(&a.machine.drive, 0, 0, 0, MachineTroupe.halt[kind])
                a.machine.x += sin(a.machine.heading) * step
                a.machine.z += cos(a.machine.heading) * step
                a.machine.travel += step
            }
            a.machine.strain = 0
            let slow = k == .trebuchet ? (w.bearing == nil ? 0.5 : 0.8) : 1.0
            let off = facing.map { turn(a.machine.heading, $0) } ?? 0
            let wanted = swinging || (abs(off) < 0.004 && a.machine.swing == 0) ? 0 : off
            a.machine.heading += glide(&a.machine.swing, wanted, MachineTroupe.topTurn[kind] * slow, MachineTroupe.twist[kind], MachineTroupe.twist[kind])
            a.machine.goalHeading = facing ?? a.machine.heading
        }
        a.machine.y = ground(a.machine.x, a.machine.z)
        a.machine.home = a.machine.heading
        let delay = k.spec.releaseDelay, before = a.since
        a.since += h * (before < delay ? a.rush : 1)
        a.machine.firedAt = now - a.since
        switch k {
        case .trebuchet: load(&a, w, i, now, before)
        case .coveredRam: ram(&a, w, i, now, before, going)
        default:
            let set = !going && w.working
            a.beat = set ? a.beat + h : 0
            a.machine.loaded = a.beat > 12
            if !going { a.machine.state = set && a.beat <= 12 ? .loading : .ready }
            a.machine.loading = min(12, a.beat)
            a.machine.firedAt = -100
        }
        actors[i] = a
    }

    private func load(_ a: inout Actor, _ w: MachineWish, _ i: Int, _ now: Double, _ before: Double) {
        let delay = a.machine.kind.spec.releaseDelay
        if a.since < delay { a.machine.state = .firing; return }
        if let t = a.pending {
            a.pending = nil
            a.rush = 1
            a.loosedAt = now
            a.machine.tension = 0
            a.machine.loaded = false
            a.machine.loading = 0
            let from = Machines.muzzle(a.machine, heading: a.machine.heading, elevation: 0.8, scale: roles[i].scale)
            let span = max(0.3, t.lands - now)
            let speed = (t.target - from) / span + SIMD3(0, 9.81 * span / 2, 0)
            stones.append(Stone(shot: MachineShot(id: t.id, machine: i, kind: .trebuchet, born: now, mass: a.machine.kind.spec.mass, position: from, velocity: speed), from: from, speed: speed, mark: t, fall: nil))
            if stones.count > 8 { stones.removeFirst() }
        }
        let left = max(0, w.ready - now), reload = max(12, w.reload)
        let calm = 7 / reload, done = max(0, min(1, 1 - left / reload))
        let wound = left <= 0 ? 1 : max(0, min(1, (done - calm) / (0.74 - calm)))
        let rate = MachineTroupe.step / 9
        let target = a.machine.goalTension * wound
        a.machine.tension += max(-rate, min(a.since < 7 ? 0 : rate, target - a.machine.tension))
        let bay = left <= 0 ? 1 : max(0, min(1, (done - 0.74) / 0.26))
        a.machine.loading = MachineTuning.night.load[0] * bay
        if a.machine.tension >= a.machine.goalTension * 0.98 && bay >= 1 { a.machine.loaded = true }
        if a.machine.drive != 0 || a.machine.state == .rolling && a.machine.strain > 0 { return }
        a.machine.state = a.machine.loaded ? (abs(a.machine.swing) > 0.0005 ? .traversing : .ready) : a.machine.tension < a.machine.goalTension * 0.98 ? .winding : .loading
    }

    private func ram(_ a: inout Actor, _ w: MachineWish, _ i: Int, _ now: Double, _ before: Double, _ going: Bool) {
        let delay = a.machine.kind.spec.releaseDelay, h = MachineTroupe.step
        a.machine.loaded = true
        if before < delay && a.since >= delay {
            a.machine.tension = 0
            let k = roles[i].scale, n = SIMD2(sin(a.machine.heading), cos(a.machine.heading)), energy = 32000.0 * w.hands
            strikes.append(Strike(machine: i, kind: .coveredRam, x: a.machine.x + n.x * 3.95 * k, y: a.machine.y + 1.8, z: a.machine.z + n.y * 3.95 * k, energy: energy, radius: 0.9, time: now,
                                  gate: w.gate, mass: a.machine.kind.spec.mass, velocity: SIMD3(n.x, 0, n.y) * (2 * energy / a.machine.kind.spec.mass).squareRoot()))
        }
        if a.since < delay { a.machine.state = .firing; return }
        let aligned = w.gate.map { g in
            let n = MachineMap.outward(g), at = Site.gates[g].at
            return hypot(at.x + n.x * Machines.ramStop - a.machine.x, at.z + n.y * Machines.ramStop - a.machine.z) < 0.1 && abs(turn(a.machine.heading, atan2(-n.x, -n.y))) < 0.02
        } ?? false
        if w.working && aligned && !going {
            if a.since > delay + 1.2 { a.machine.tension = min(1, a.machine.tension + h / (5.2 / max(0.4, w.hands))) }
            a.machine.state = .winding
            if a.machine.tension >= 1 {
                a.since = 0
                a.rush = 1
                a.machine.firedAt = now
                a.machine.state = .firing
            }
        } else {
            a.machine.tension = max(0, a.machine.tension - h / 3)
            if !going { a.machine.state = .ready }
        }
    }

    private func fly(_ now: Double) {
        for i in stones.indices {
            let t = now - stones[i].shot.born
            if now < stones[i].mark.lands {
                stones[i].shot.position = stones[i].from + stones[i].speed * t - SIMD3(0, 4.905 * t * t, 0)
                stones[i].shot.velocity = stones[i].speed - SIMD3(0, 9.81 * t, 0)
                continue
            }
            let after = now - stones[i].mark.lands, mark = stones[i].mark.target
            if stones[i].shot.landed == nil {
                let v = stones[i].speed - SIMD3(0, 9.81 * (stones[i].mark.lands - stones[i].shot.born), 0)
                stones[i].shot.landed = stones[i].mark.lands
                stones[i].fall = SIMD3(-v.x * 0.08, min(2, -v.y * 0.05), -v.z * 0.08)
                strikes.append(Strike(machine: stones[i].mark.slot, kind: .trebuchet, x: mark.x, y: mark.y, z: mark.z, energy: stones[i].shot.mass * (v * v).sum() / 2, radius: 1, time: now,
                                      mass: stones[i].shot.mass, velocity: v))
            }
            guard let fall = stones[i].fall else { continue }
            let high = max(0, mark.y - ground(mark.x, mark.z)), down = (fall.y + (fall.y * fall.y + 2 * 9.81 * high).squareRoot()) / 9.81
            let u = min(after, down), roll = min(1.6, max(0, after - down)), slide = u + roll * (1 - roll / 3.2) * 0.8
            let x = mark.x + fall.x * slide, z = mark.z + fall.z * slide
            stones[i].shot.position = SIMD3(x, after < down ? mark.y + fall.y * u - 4.905 * u * u : ground(x, z), z)
            stones[i].shot.velocity = .zero
        }
    }
}
