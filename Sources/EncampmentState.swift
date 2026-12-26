import Foundation

enum CampKind: Int, CaseIterable, Codable {
    case tent, wagon, barrel, timber, campfire, standard, mantlet, palisade, stakes, pitch, cart, brazier, stones, tree

    var toughness: Double { [0.45, 0.9, 0.35, 1.1, 0.4, 0.3, 0.6, 0.85, 0.5, 0.22, 0.75, 0.4, 1.3, 1.0][rawValue] }
    var fuel: Double { [26, 48, 40, 80, 0, 14, 34, 55, 40, 30, 44, 0, 0, 60][rawValue] }
    var flammability: Double { [1.3, 0.55, 0.5, 0.3, 0, 0.9, 0.6, 0.4, 0.4, 3.0, 0.55, 0, 0, 0.35][rawValue] }
    var output: Double { [1.0, 1.0, 0.7, 1.2, 0, 0.45, 0.8, 0.9, 0.6, 1.6, 0.9, 0, 0, 1.1][rawValue] }
    var controlled: Bool { self == .campfire || self == .brazier }
    var labour: Double { [900, 300, 60, 800, 200, 60, 600, 3600, 1200, 90, 200, 120, 1500, 0][rawValue] }
    var steepest: Double { [0.22, 0.2, 0.25, 0.25, 0.25, 0.9, 0.4, 0.5, 0.6, 0.25, 0.2, 0.3, 0.5, 0.9][rawValue] }
    var span: Double { [0, 1.3, 0, 1.4, 0, 0, 1.1, 2, 0, 0, 0.9, 0, 0.9, 0.3][rawValue] }
    var screen: Double { [0, 0.6, 0, 0.65, 0, 0, 0.92, 1, 0, 0, 0.5, 0, 0.55, 0.5][rawValue] }
    var spares: Int { [6, 1, 6, 2, 3, 4, 12, 10, 10, 6, 1, 5, 4, 0][rawValue] }

    var discs: [(Double, Double)] {
        switch self {
        case .tent: [(0, 1.75)]
        case .wagon: [(-0.75, 0.95), (0.75, 0.95)]
        case .barrel, .pitch: [(0, 0.42)]
        case .timber: [(-0.9, 0.75), (0, 0.75), (0.9, 0.75)]
        case .campfire: [(0, 0.8)]
        case .standard: [(0, 0.22)]
        case .mantlet: [(-0.65, 0.5), (0.65, 0.5)]
        case .palisade: [(-1.6, 0.42), (-0.8, 0.42), (0, 0.42), (0.8, 0.42), (1.6, 0.42)]
        case .stakes: [(-1, 0.65), (0, 0.65), (1, 0.65)]
        case .cart: [(-0.45, 0.85), (0.55, 0.8)]
        case .brazier: [(0, 0.42)]
        case .stones: [(0, 0.95)]
        case .tree: [(0, 0.4)]
        }
    }
}

enum CampOwner: String, Codable { case attacker, defender }

enum CampFault: String, Codable, Error { case outside, wall, gate, building, steep, occupied, spent, unknown }

enum CampTask: String, Codable { case build, burn, wreck, douse }

enum CampDesign: String, Codable, CaseIterable {
    case post, screen, barrier, battery

    var parts: [(kind: CampKind, side: Double, back: Double, turn: Double)] {
        switch self {
        case .post: [(.palisade, -2.3, 0, 0.12), (.palisade, 2.3, 0.1, -0.1), (.stakes, -1.4, -2.7, 0.05), (.stakes, 2.3, -2.9, -0.08), (.brazier, 0.4, 3.1, 0), (.standard, -3.9, 2.3, 0), (.barrel, 3.6, 2.5, 0), (.tent, -1.6, 6.3, 1.7)]
        case .screen: [(.mantlet, -3.1, 0.4, 0.14), (.mantlet, -0.1, 0, -0.03), (.mantlet, 3, 0.5, -0.16)]
        case .barrier: [(.stakes, -4.3, 0.3, 0.1), (.stakes, 0, 0, -0.04), (.stakes, 4.2, 0.4, -0.12), (.palisade, -2.2, 2.9, 0.05), (.palisade, 2.5, 3, -0.06)]
        case .battery: [(.mantlet, -3.6, 0, 0.1), (.mantlet, 3.6, 0, -0.1), (.stones, -4.4, 5, 0), (.timber, 5, 6, 1.5), (.barrel, -5.6, 2.8, 0)]
        }
    }
}

struct CampDisc: Codable, Equatable {
    var x: Double
    var z: Double
    var radius: Double
}

struct CampNear {
    var index: Int
    var gap: Double
    var x: Double
    var z: Double
}

struct CampBlow: Codable {
    let thing: Int
    let x: Double
    let z: Double
    let radius: Double
    let power: Double
    let broken: Bool
    let time: Double
}

struct CampThing: Codable {
    let kind: CampKind
    private(set) var x = 0.0
    private(set) var z = 0.0
    private(set) var yaw = 0.0
    private(set) var radius = 0.0
    private(set) var blocks: [CampDisc] = []
    var owner = CampOwner.attacker
    var placed = false
    var built = 1.0
    var health = 1.0
    var heat = 0.0
    var flame = 0.0
    var fuel = 0.0
    var burning = false
    var felled = -1.0
    var last: CampBlow?
    var neighbors: [CampNear] = []

    enum CodingKeys: String, CodingKey { case kind, x, z, yaw, radius, blocks, owner, placed, built, health, heat, flame, fuel, burning, felled, last }

    var intact: Bool { placed && health > 0 }
    var standing: Bool { intact && built > 0.4 }
    var scorch: Double { placed && kind.fuel > 0 ? 1 - fuel / kind.fuel : 0 }

    init(_ kind: CampKind) {
        self.kind = kind
        fuel = kind.fuel
    }

    mutating func seat(_ x: Double, _ z: Double, _ yaw: Double, _ owner: CampOwner, built: Double) {
        self = CampThing(kind)
        self.x = x
        self.z = z
        self.yaw = yaw
        self.owner = owner
        self.built = built
        placed = true
        let c = cos(yaw), s = sin(yaw)
        blocks = kind.discs.map { CampDisc(x: x + $0.0 * c, z: z - $0.0 * s, radius: $0.1) }
        radius = kind.discs.map { abs($0.0) + $0.1 }.max()!
    }

    func gap(_ px: Double, _ pz: Double) -> Double {
        var best = Double.infinity
        for b in blocks { best = min(best, hypot(px - b.x, pz - b.z) - b.radius) }
        return max(0, best)
    }

    func shelter(_ px: Double, _ pz: Double) -> Double {
        let span = kind.span
        guard span > 0, standing, kind != .tree else { return 0 }
        let c = cos(yaw), s = sin(yaw)
        let dx = px - x, dz = pz - z
        let side = abs(dx * c - dz * s), depth = dx * s + dz * c
        let lateral = 1 - min(1, max(0, (side - span) / 2.4))
        let along = depth < 0 ? 0.3 * max(0, 1 + depth / 2) : min(1, 0.3 + depth) * min(1, max(0, (6 - depth) / 2))
        return 0.5 * lateral * along * strength
    }

    func shelter(_ px: Double, _ pz: Double, from sx: Double, _ sz: Double) -> Double {
        let span = kind.span
        guard span > 0, standing else { return 0 }
        let dx = sx - px, dz = sz - pz, far = hypot(dx, dz)
        guard far > 0.5 else { return 0 }
        let ux = dx / far, uz = dz / far, c = cos(yaw), s = sin(yaw)
        let ox = x - px, oz = z - pz
        let facing = ux * s + uz * c
        var ahead = 0.0, side = 0.0
        if abs(facing) > 0.25 {
            ahead = (ox * s + oz * c) / facing
            side = abs((ox - ux * ahead) * c - (oz - uz * ahead) * s)
        } else {
            ahead = ox * ux + oz * uz
            side = span + abs(ox * uz - oz * ux)
        }
        guard ahead > -0.3, ahead < far else { return 0 }
        let reach = min(1, max(0, (6.5 - ahead) / 2.5))
        return 0.5 * (1 - min(1, max(0, (side - span) / 1.2))) * reach * strength
    }

    private var strength: Double { (0.5 + 0.5 * health) * kind.screen * min(1, built) }
}

struct CampPool: Codable {
    let x: Double
    let z: Double
    let goal: Double
    let pitch: Bool
    let born: Double
    var radius: Double
    var life: Double
    var lit: Bool
    var flame = 0.0
    var spent = false
}

struct CampCrew: Codable {
    let thing: Int
    let owner: CampOwner
    let task: CampTask
    var men: Double
}

struct CampFire {
    let x: Double
    let z: Double
    let radius: Double
    let power: Double
    let thing: Int?
}

final class CampState: Codable {
    static let tick = 0.1
    private static let cell = 8.0
    private static let columns = Int((Site.east - Site.west) / cell) + 1
    private static let rows = Int((Site.south - Site.north) / cell) + 1

    private(set) var things: [CampThing] = []
    private(set) var pools: [CampPool] = []
    private(set) var crews: [CampCrew] = []
    private(set) var time = 0.0
    var rain = 0.7
    var windX = 3.0
    var windZ = 1.0
    var pace = 1.0
    private var ticks = 0
    private var stocked = true
    private var pending: [CampBlow] = []

    var blows: [CampBlow] = []
    var moves: [Int] = []
    var ground: (Double, Double) -> Double = Site.height
    private(set) var obstacles: [(x: Double, z: Double, radius: Double)] = []
    private var shields: [[Int]] = []
    private var blockers: [[CampDisc]] = []
    private var hot: [Int] = []

    enum CodingKeys: String, CodingKey { case things, pools, crews, time, rain, windX, windZ, pace, ticks, pending }

    init(empty: Bool = false, stocked: Bool = true) {
        self.stocked = stocked
        things = stocked ? CampState.roster : CampState.layout()
        if empty { for i in things.indices { things[i] = CampThing(things[i].kind) } }
        link()
        refresh()
    }

    func reset() {
        things = stocked ? CampState.roster : CampState.layout()
        pools = []
        crews = []
        blows = []
        moves = []
        pending = []
        ticks = 0
        time = 0
        link()
        refresh()
    }

    @discardableResult
    func survey(_ real: @escaping (Double, Double) -> Double) -> Int {
        ground = real
        var dropped = 0
        for i in things.indices where things[i].placed && things[i].kind != .tree {
            let t = things[i], e = max(0.8, t.radius)
            let slope = hypot(real(t.x + e, t.z) - real(t.x - e, t.z), real(t.x, t.z + e) - real(t.x, t.z - e)) / (2 * e)
            if !slope.isFinite || slope > t.kind.steepest {
                things[i] = CampThing(t.kind)
                moves.append(i)
                search: for ring in 1...6 {
                    for turn in 0..<12 {
                        let a = Double(turn) / 6 * .pi, x = t.x + cos(a) * Double(ring), z = t.z + sin(a) * Double(ring)
                        if fault(t.kind, x: x, z: z, yaw: t.yaw) == nil {
                            things[i].seat(x, z, t.yaw, t.owner, built: t.built)
                            break search
                        }
                    }
                }
                if things[i].placed { continue }
                dropped += 1
            }
        }
        crews.removeAll { !things[$0.thing].placed }
        resume()
        return dropped
    }

    func resume() {
        link()
        refresh()
    }

    func copy(_ other: CampState) {
        things = other.things
        pools = other.pools
        crews = other.crews
        time = other.time
        rain = other.rain
        windX = other.windX
        windZ = other.windZ
        pace = other.pace
        ticks = other.ticks
        pending = other.pending
        blows = []
        moves = []
        resume()
    }

    static let roster: [CampThing] = {
        var list = layout()
        for kind in CampKind.allCases { for _ in 0..<kind.spares { list.append(CampThing(kind)) } }
        return list
    }()

    static func layout() -> [CampThing] {
        var list: [CampThing] = []
        func add(_ kind: CampKind, _ x: Double, _ z: Double, _ yaw: Double, _ owner: CampOwner) {
            var t = CampThing(kind)
            t.seat(x, z, yaw, owner, built: 1)
            list.append(t)
        }
        func place(_ kind: CampKind, _ owner: CampOwner, _ spots: [(Double, Double, Double)]) { for s in spots { add(kind, s.0, s.1, s.2, owner) } }

        place(.tent, .attacker, [(11.2, 68.1, 0.12), (16.2, 79.0, -0.2), (26.6, 69.6, 0.31), (-10.4, 77.6, 2.9), (-15.4, 78.6, 0.4), (-20.6, 69.3, -0.25), (-39.6, 63.4, 1.5), (-44.4, 70.2, 1.9), (45.4, 60.8, 1.42), (40.2, 67.6, 1.75)])
        place(.wagon, .attacker, [(7.9, 62.6, 0.25), (-6.6, 63.9, -0.42), (-36.2, 55.2, 0.9), (36.3, 56.8, -0.3)])
        place(.barrel, .attacker, [(12.1, 62.2, 1), (13.0, 62.7, 2), (12.4, 63.5, 3), (-24.6, 67.6, 4), (-25.3, 66.8, 5), (35.2, 62.3, 1), (-35.0, 66.9, 2)])
        place(.pitch, .attacker, [(33.6, 75.4, 0.5), (34.3, 76.1, 1.5), (-23.8, 73.4, 2.5), (-15.4, 28.6, 1), (16.9, 24.2, 2), (39.0, 27.6, 3)])
        place(.timber, .attacker, [(28.4, 73.4, 0.1), (-29.6, 74.6, -0.2), (41.8, 76.2, 1.2)])
        place(.campfire, .attacker, [(22.0, 76.2, 0), (-17.6, 73.2, 1), (-40.2, 68.4, 2)])
        place(.standard, .attacker, [(5.2, 57.4, 0), (-5.6, 58.6, 0.2), (27.0, 62.4, -0.1), (-34.4, 60.6, 0.15)])
        place(.mantlet, .attacker, [(7.8, 19.4, 0.08), (11.1, 20.1, -0.06), (-9.6, 21.8, 0.12), (-12.9, 20.7, 0.02), (21.4, 17.3, -0.12), (24.5, 18.2, 0.09), (-22.4, 18.8, 0.05), (-36.4, 21.4, -0.15), (36.4, 19.8, 0.1), (-19.0, 26.8, 0.18)])
        place(.cart, .attacker, [(31.4, 79.2, 2.3)])
        place(.stones, .attacker, [(-28.0, 63.4, 1), (24.2, 52.6, 2)])

        place(.stakes, .defender, [(7.3, 33.8, 0.06), (22.6, 36.6, -0.1), (-9.4, 36.2, -0.05), (-21.7, 33.4, 0.12), (36.2, 34.4, 0.1), (-36.0, 35.8, -0.14), (9.6, 11.6, 0.1), (-21.9, 10.8, -0.08)])
        place(.palisade, .defender, [(8.4, 28.6, 3.1), (22.0, 29.8, 3.25), (-8.0, 30.6, 3.05), (-22.8, 28.2, 3.2), (37.0, 40.4, 3.3)])

        place(.tent, .attacker, [(64.6, 25.0, 0.5), (71.6, 17.4, 0.2)])
        place(.campfire, .attacker, [(69.4, 22.4, 0)])
        place(.wagon, .attacker, [(81.4, 33.6, 1.2)])
        place(.palisade, .attacker, [(63.6, 20.2, 1.75), (64.6, 14.6, 1.6)])
        place(.stakes, .defender, [(60.4, 9.4, 2.1), (70.6, 5.0, 2.8)])
        place(.standard, .attacker, [(66.0, 21.2, 0.3)])
        place(.barrel, .attacker, [(73.6, 30.2, 1), (74.3, 29.7, 2)])
        place(.timber, .attacker, [(86.4, 33.4, 0.7)])

        place(.stakes, .defender, [(-71.8, 27.6, -2.5), (-86.6, 5.4, -2.7)])
        place(.mantlet, .defender, [(-66.4, 13.8, -2.4)])
        place(.timber, .defender, [(-80.4, 24.2, 0.9)])
        place(.stones, .defender, [(-87.8, 12.2, 2)])

        place(.palisade, .defender, [(-91.4, -21.8, 2.9), (-91.0, -16.4, 3.2), (-95.4, -38.4, 1.45), (-94.8, -43.2, 1.62)])
        place(.stakes, .defender, [(-95.4, -12.6, 2.95), (-77.4, -20.6, -2.8)])
        place(.brazier, .defender, [(-87.4, -28.4, 0)])
        place(.tent, .defender, [(-77.2, -41.6, 0.7)])
        place(.standard, .defender, [(-91.2, -29.8, 0.4)])
        place(.stones, .defender, [(-90.2, -44.2, 1)])
        place(.barrel, .defender, [(-79.6, -29.0, 1)])
        place(.pitch, .defender, [(-78.8, -28.0, 2)])

        place(.stakes, .defender, [(-90.0, -78.6, 1.9), (-72.6, -99.6, -0.6)])
        place(.campfire, .defender, [(-85.4, -86.2, 1)])
        place(.timber, .defender, [(-70.8, -82.4, 0.4)])

        place(.stakes, .defender, [(74.4, -23.6, 2.9), (85.2, -44.6, -0.3)])
        place(.stones, .defender, [(74.6, -38.4, 0)])

        place(.palisade, .defender, [(1.2, -137.6, 0.1), (15.6, -138.4, -0.12), (20.6, -137.0, -0.3)])
        place(.stakes, .defender, [(0.4, -143.2, 0.05), (15.8, -144.0, -0.06)])
        place(.brazier, .defender, [(3.4, -124.6, 0), (18.2, -119.8, 1)])
        place(.cart, .defender, [(-2.6, -121.4, 0.5)])
        place(.standard, .defender, [(12.8, -123.8, 0)])
        place(.barrel, .defender, [(18.6, -133.2, 0)])
        place(.pitch, .defender, [(17.8, -132.2, 1)])

        place(.cart, .defender, [(39.2, -9.4, 1.3), (-38.4, -8.2, 0.4), (-11.6, -27.4, 2.2)])
        place(.brazier, .defender, [(6.6, -8.4, 0), (-7.0, -9.2, 1), (24.4, -8.0, 2), (-23.6, -7.8, 3), (36.8, -14.6, 4), (-36.6, -15.2, 5)])
        place(.stones, .defender, [(20.4, -9.6, 1), (-18.2, -8.6, 2), (43.0, -16.8, 3)])
        place(.barrel, .defender, [(39.6, -13.2, 2), (-41.2, -12.4, 3), (-40.4, -13.1, 1)])
        place(.mantlet, .defender, [(3.9, -13.6, 3.0), (-4.4, -14.2, 3.3)])
        place(.tent, .defender, [(12.4, -28.2, 1.2)])

        place(.brazier, .defender, [(-31.6, -57.6, 0), (31.8, -57.2, 1)])
        place(.stones, .defender, [(-41.0, -62.6, 1), (42.6, -63.4, 2)])
        place(.timber, .defender, [(43.0, -72.4, 1.4)])
        place(.barrel, .defender, [(-41.8, -69.2, 0), (-42.4, -68.2, 1)])

        place(.tree, .attacker, [(45.0, 17.4, 1), (46.2, 24.8, 2), (-45.6, 13.8, 3), (-46.6, 22.6, 4), (-44.0, 30.8, 5), (44.6, 49.8, 6), (-71.4, 3.6, 7), (-94.4, 10.6, 1.4), (58.6, 35.2, 2.4), (90.6, 25.4, 3.4), (-96.4, -46.8, 4.4), (-64.8, -91.6, 5.4), (90.0, -30.2, 6.4), (71.6, -29.4, 0.4), (-10.8, -141.6, 1.1), (28.6, -128.0, 2.2)])
        return list
    }

    private func buckets(_ x: Double, _ z: Double, _ reach: Double, _ body: (Int) -> Void) {
        let a = max(0, Int((x - reach - Site.west) / Self.cell)), b = min(Self.columns - 1, Int(max(0, x + reach - Site.west) / Self.cell))
        let c = max(0, Int((z - reach - Site.north) / Self.cell)), d = min(Self.rows - 1, Int(max(0, z + reach - Site.north) / Self.cell))
        guard a <= b, c <= d else { return }
        for j in c...d { for i in a...b { body(j * Self.columns + i) } }
    }

    private func bucket(_ x: Double, _ z: Double) -> Int? {
        guard x >= Site.west, x <= Site.east, z >= Site.north, z <= Site.south else { return nil }
        return Int((z - Site.north) / Self.cell) * Self.columns + Int((x - Site.west) / Self.cell)
    }

    private func link() {
        for i in things.indices { things[i].neighbors = [] }
        for i in things.indices where things[i].placed { for j in 0..<i where things[j].placed { join(i, j) } }
    }

    private func join(_ i: Int, _ j: Int) {
        let a = things[i], b = things[j]
        let dx = b.x - a.x, dz = b.z - a.z, far = hypot(dx, dz)
        guard far < a.radius + b.radius + 4 else { return }
        let gap = max(0, a.blocks.map { b.gap($0.x, $0.z) - $0.radius }.min()!)
        guard gap < 3.4 else { return }
        let ux = dx / max(far, 0.01), uz = dz / max(far, 0.01)
        things[i].neighbors.append(CampNear(index: j, gap: gap, x: ux, z: uz))
        things[j].neighbors.append(CampNear(index: i, gap: gap, x: -ux, z: -uz))
    }

    private func refresh() {
        obstacles = []
        hot = []
        shields = [[Int]](repeating: [], count: Self.columns * Self.rows)
        blockers = [[CampDisc]](repeating: [], count: Self.columns * Self.rows)
        for (i, t) in things.enumerated() where t.placed {
            if t.burning || (t.intact && t.kind.controlled && t.built >= 1) { hot.append(i) }
            guard t.standing else { continue }
            for b in t.blocks {
                obstacles.append((b.x, b.z, b.radius))
                if let k = bucket(b.x, b.z) { blockers[k].append(b) }
            }
            if t.kind.span > 0 { buckets(t.x, t.z, t.kind.span + 7) { shields[$0].append(i) } }
        }
    }

    func obstacles(near x: Double, _ z: Double, within reach: Double) -> [CampDisc] {
        var out: [CampDisc] = []
        guard x.isFinite, z.isFinite, reach.isFinite, reach >= 0 else { return out }
        buckets(x, z, reach + 1) { k in
            for b in blockers[k] where hypot(b.x - x, b.z - z) < reach + b.radius { out.append(b) }
        }
        return out
    }

    func fault(_ kind: CampKind, x: Double, z: Double, yaw: Double) -> CampFault? {
        guard x.isFinite, z.isFinite, yaw.isFinite else { return .outside }
        var probe = CampThing(kind)
        probe.seat(x, z, yaw, .attacker, built: 1)
        let r = probe.radius
        if x < Site.west + r + 2 || x > Site.east - r - 2 || z < Site.north + r + 2 || z > Site.south - r - 2 { return .outside }
        for g in Site.gates where hypot(g.at.x - x, g.at.z - z) < g.width / 2 + 3 + r { return .gate }
        for b in probe.blocks {
            for w in Site.walls where w.gap(Site.Spot(b.x, b.z)) < w.thickness / 2 + b.radius + 0.4 { return .wall }
            for h in Site.buildings {
                let c = cos(h.heading), s = sin(h.heading), dx = b.x - h.at.x, dz = b.z - h.at.z
                if hypot(max(0, abs(dx * c - dz * s) - h.width / 2), max(0, abs(dx * s + dz * c) - h.depth / 2)) < b.radius + 0.5 { return .building }
            }
        }
        for t in things where t.intact && hypot(t.x - x, t.z - z) < t.radius + r + 0.3 {
            for b in probe.blocks where t.gap(b.x, b.z) < b.radius + 0.1 { return .occupied }
        }
        let e = max(0.8, r)
        let gx = (ground(x + e, z) - ground(x - e, z)) / (2 * e), gz = (ground(x, z + e) - ground(x, z - e)) / (2 * e)
        if hypot(gx, gz) > kind.steepest { return .steep }
        return nil
    }

    private func spare(_ kind: CampKind) -> Int? {
        if let i = things.indices.first(where: { things[$0].kind == kind && !things[$0].placed }) { return i }
        return things.indices.filter { things[$0].kind == kind && !things[$0].intact && !things[$0].burning && time - things[$0].felled > 300 }.min { things[$0].felled < things[$1].felled }
    }

    func build(_ kind: CampKind, x: Double, z: Double, yaw: Double, owner: CampOwner, men: Double = 0, ready: Bool = false) -> Result<Int, CampFault> {
        if let f = fault(kind, x: x, z: z, yaw: yaw) { return .failure(f) }
        guard kind != .tree, let i = spare(kind) else { return .failure(.spent) }
        for n in things[i].neighbors { things[n.index].neighbors.removeAll { $0.index == i } }
        crews.removeAll { $0.thing == i }
        things[i].seat(x, z, yaw, owner, built: ready ? 1 : 0)
        for j in things.indices where j != i && things[j].placed { join(i, j) }
        moves.append(i)
        refresh()
        if !ready { assign(.build, to: i, men: men, by: owner) }
        return .success(i)
    }

    func plan(_ design: CampDesign, x: Double, z: Double, facing: (x: Double, z: Double), owner: CampOwner, men: Double = 0, ready: Bool = false) -> [Result<Int, CampFault>] {
        guard x.isFinite, z.isFinite, facing.x.isFinite, facing.z.isFinite else { return design.parts.map { _ in .failure(.outside) } }
        let yaw = atan2(-facing.x, -facing.z), c = cos(yaw), s = sin(yaw)
        let total = design.parts.reduce(0) { $0 + $1.kind.labour }
        return design.parts.map { p in
            build(p.kind, x: x + p.side * c + p.back * s, z: z - p.side * s + p.back * c, yaw: yaw + p.turn, owner: owner, men: men * p.kind.labour / total, ready: ready)
        }
    }

    @discardableResult
    func assign(_ task: CampTask, to thing: Int, men: Double, by owner: CampOwner) -> CampFault? {
        guard things.indices.contains(thing), things[thing].placed, men.isFinite else { return .unknown }
        crews.removeAll { $0.thing == thing && $0.owner == owner }
        guard men > 0 else { return nil }
        guard things[thing].intact || task == .douse else { return .spent }
        crews.append(CampCrew(thing: thing, owner: owner, task: task, men: min(men, 60)))
        return nil
    }

    func raid(x: Double, z: Double, radius: Double, men: Double, by owner: CampOwner, task: CampTask = .burn) -> [Int] {
        guard x.isFinite, z.isFinite, radius > 0, radius.isFinite, men > 0, men.isFinite else { return [] }
        let targets = things.indices.filter { i in
            let t = things[i]
            return t.intact && t.owner != owner && !t.burning && t.gap(x, z) < radius && (task != .burn || t.kind.fuel > 0)
        }
        for i in targets { assign(task, to: i, men: men / Double(targets.count), by: owner) }
        return targets
    }

    func recall(_ owner: CampOwner, x: Double, z: Double, radius: Double) {
        crews.removeAll { $0.owner == owner && things[$0.thing].gap(x, z) < radius }
    }

    func seize(_ thing: Int, by owner: CampOwner) {
        guard things.indices.contains(thing), things[thing].intact else { return }
        things[thing].owner = owner
    }

    var fires: [CampFire] {
        var out: [CampFire] = []
        for i in hot {
            let t = things[i]
            out.append(CampFire(x: t.x, z: t.z, radius: t.radius, power: t.burning ? t.flame * t.kind.output : 0.3, thing: i))
        }
        for p in pools where p.lit && !p.spent { out.append(CampFire(x: p.x, z: p.z, radius: p.radius, power: p.flame * (p.pitch ? 1.6 : 0.4), thing: nil)) }
        return out
    }

    func strike(x: Double, z: Double, radius: Double, power: Double, fire: Bool, time: Double) {
        guard x.isFinite, z.isFinite, radius.isFinite, power.isFinite, time.isFinite, radius > 0, power > 0 else { return }
        advance(to: time)
        apply(x, z, min(radius, 30), min(power, 10), fire)
        settle()
    }

    private func apply(_ x: Double, _ z: Double, _ radius: Double, _ power: Double, _ fire: Bool) {
        for i in things.indices where things[i].placed {
            if abs(things[i].x - x) > radius + things[i].radius || abs(things[i].z - z) > radius + things[i].radius { continue }
            let gap = things[i].gap(x, z)
            guard gap < radius else { continue }
            let share = power * (1 - 0.85 * pow(gap / radius, 1.5))
            if fire, things[i].fuel > 0 {
                things[i].heat += share * 1.7 * things[i].kind.flammability * (1 - 0.25 * rain)
                if things[i].heat >= 1 { ignite(i) }
            }
            damage(i, share / things[i].kind.toughness, x, z, radius, share)
        }
        if fire { for k in pools.indices where pools[k].pitch && hypot(pools[k].x - x, pools[k].z - z) < radius + pools[k].radius { pools[k].lit = true } }
        refresh()
    }

    private func damage(_ i: Int, _ amount: Double, _ x: Double, _ z: Double, _ radius: Double, _ power: Double) {
        let stood = things[i].health > 0
        if stood {
            things[i].health = max(0, things[i].health - amount / max(0.25, min(1, things[i].built)))
            if things[i].health < 0.04 { things[i].health = 0 }
        }
        blow(i, x, z, radius, power, stood && things[i].health <= 0)
    }

    private func blow(_ i: Int, _ x: Double, _ z: Double, _ radius: Double, _ power: Double, _ broken: Bool) {
        let b = CampBlow(thing: i, x: x, z: z, radius: radius, power: power, broken: broken, time: time)
        blows.append(b)
        if broken {
            things[i].last = b
            things[i].felled = time
            crews.removeAll { $0.thing == i && $0.task != .douse }
            ruin(i)
        }
    }

    private func ruin(_ i: Int) {
        let t = things[i]
        guard t.built >= 1 else { return }
        if t.kind == .pitch {
            pools.append(CampPool(x: t.x, z: t.z, goal: 2.7, pitch: true, born: time, radius: 0.5, life: 26, lit: t.burning))
            things[i].fuel = min(things[i].fuel, 9)
        }
        if t.kind.controlled {
            pools.append(CampPool(x: t.x, z: t.z, goal: 0.9, pitch: false, born: time, radius: 0.5, life: 9, lit: true, flame: 0.6))
        }
    }

    private func ignite(_ i: Int) {
        guard !things[i].burning, things[i].fuel > 0 else { return }
        things[i].burning = true
        things[i].flame = max(things[i].flame, 0.32)
    }

    private func settle() {
        var guardrail = 0
        while !pending.isEmpty, guardrail < 64 {
            let p = pending.removeFirst()
            apply(p.x, p.z, p.radius, p.power, true)
            guardrail += 1
        }
    }

    func advance(to target: Double) {
        guard target.isFinite, target > time else { return }
        time = target
        let goal = Int((target / CampState.tick + 1e-6).rounded(.down))
        if goal - ticks > 6000 { ticks = goal - 6000 }
        while ticks < goal {
            ticks += 1
            step()
        }
    }

    private func labour(_ dt: Double, _ damp: Double) -> Bool {
        var changed = false
        for c in crews {
            let i = c.thing, t = things[i], work = c.men * dt * pace
            switch c.task {
            case .build:
                if t.burning || !t.intact { continue }
                if t.built < 1 {
                    things[i].built = min(1, t.built + work / max(1, t.kind.labour))
                    if (t.built <= 0.4) != (things[i].built <= 0.4) || things[i].built >= 1 { changed = true }
                } else { things[i].health = min(1, t.health + work / max(1, t.kind.labour)) }
            case .burn:
                if t.fuel > 0, !t.burning { things[i].heat += min(c.men, 12) * dt * 0.035 * t.kind.flammability.squareRoot() * damp + 0.06 * dt }
            case .wreck:
                guard t.intact else { continue }
                things[i].health = max(0, t.health - work * 0.0045 / t.kind.toughness)
                if things[i].health <= 0 { blow(i, t.x + 0.4, t.z, 1, 0.25, true); changed = true }
            case .douse:
                if t.burning { things[i].flame = max(0, t.flame - min(c.men, 20) * 0.02 * dt) } else { things[i].heat = max(0, t.heat - 0.2 * dt) }
            }
        }
        crews.removeAll { c in
            let t = things[c.thing]
            return (c.task == .build && t.built >= 1 && t.health >= 1) || (c.task == .burn && (t.burning || t.fuel <= 0)) || (c.task == .douse && !t.burning && t.heat <= 0)
        }
        return changed
    }

    private func step() {
        let dt = CampState.tick
        let wet = min(1, max(0, rain))
        let damp = 1 - 0.65 * wet
        let scale = 1 / max(7.5, hypot(windX, windZ) / 1.5)
        let wx = windX * scale, wz = windZ * scale
        var changed = crews.isEmpty ? false : labour(dt, damp)
        for i in things.indices where things[i].heat > 0 && !things[i].burning {
            if things[i].heat >= 1 { ignite(i); changed = true } else { things[i].heat *= 1 - 0.06 * (1 + wet) * dt }
        }
        for i in hot where things[i].burning {
            let t = things[i]
            let growth = 0.62 * t.kind.flammability.squareRoot() * damp
            let loss = t.kind == .pitch ? 0.0 : 0.16 * wet
            things[i].flame = min(1, t.flame + (growth * t.flame * (1 - t.flame) - loss * t.flame) * dt)
            things[i].fuel = max(0, t.fuel - (0.25 + 0.75 * t.flame) * (1 - 0.35 * wet) * dt)
            if things[i].fuel <= 0 || things[i].flame < 0.1 {
                things[i].burning = false
                things[i].flame = 0
                things[i].heat = 0
                changed = true
            }
            if t.health > 0 {
                things[i].health = max(0, t.health - t.flame * dt / (t.kind.fuel * (t.kind == .pitch ? 0.09 : 0.42)))
                if things[i].health <= 0 {
                    blow(i, t.x, t.z, 1, t.kind == .pitch ? 0.8 : 0.12, true)
                    changed = true
                    if t.kind == .pitch { pending.append(CampBlow(thing: i, x: t.x, z: t.z, radius: 2.6, power: 0.3, broken: false, time: time)) }
                }
            }
            for n in t.neighbors where things[n.index].fuel > 0 {
                let lean = min(1.8, max(0.35, 1 + 0.7 * (n.x * wx + n.z * wz)))
                things[n.index].heat += t.flame * t.kind.output * max(0, 1 - n.gap / 3.2) * things[n.index].kind.flammability * damp * lean * 0.8 * dt
            }
        }
        for k in pools.indices where !pools[k].spent {
            let p = pools[k]
            pools[k].radius = min(p.goal, p.radius + (p.lit ? 0.42 * damp : 0.16) * dt)
            if p.lit {
                pools[k].flame = min(1, p.flame + 0.9 * damp * dt)
                pools[k].life = p.life - dt
                if p.life <= 4 { pools[k].flame = min(pools[k].flame, max(0, p.life / 4)) }
                if p.life <= 0 { pools[k].spent = true; pools[k].flame = 0; continue }
                for i in things.indices where things[i].fuel > 0 && things[i].placed && abs(things[i].x - p.x) < 7 && abs(things[i].z - p.z) < 7 {
                    let gap = things[i].gap(p.x, p.z) - p.radius
                    if gap < 1.6 {
                        things[i].heat += pools[k].flame * (p.pitch ? 1.5 : 0.7) * min(1, 1 - gap / 1.6) * things[i].kind.flammability * damp * 0.8 * dt
                    }
                }
                for j in pools.indices where pools[j].pitch && !pools[j].lit && hypot(p.x - pools[j].x, p.z - pools[j].z) < p.radius + pools[j].radius { pools[j].lit = true }
            } else {
                for i in hot where things[i].gap(p.x, p.z) < p.radius { pools[k].lit = true }
            }
        }
        if changed { refresh() }
        settle()
    }

    func cover(_ x: Double, _ z: Double) -> Double {
        guard let k = bucket(x, z) else { return 0 }
        var best = 0.0
        for i in shields[k] { best = max(best, things[i].shelter(x, z)) }
        return min(0.5, max(0, best))
    }

    func cover(_ x: Double, _ z: Double, from sx: Double, _ sz: Double) -> Double {
        guard let k = bucket(x, z), sx.isFinite, sz.isFinite else { return 0 }
        var open = 1.0
        for i in shields[k] { open *= 1 - things[i].shelter(x, z, from: sx, sz) * 1.6 }
        return min(0.5, max(0, (1 - open) / 1.6))
    }

    func hazard(_ x: Double, _ z: Double) -> Double {
        var safe = 1.0
        for i in hot {
            let t = things[i]
            if abs(t.x - x) > 5 || abs(t.z - z) > 5 { continue }
            if t.burning { safe *= 1 - t.flame * max(0, 1 - t.gap(x, z) / 1.5) } else { safe *= 1 - 0.35 * max(0, 1 - t.gap(x, z) / 0.5) }
        }
        for p in pools where p.lit && !p.spent {
            let edge = hypot(x - p.x, z - p.z) - p.radius
            safe *= 1 - p.flame * (p.pitch ? 1 : 0.5) * min(1, max(0, 1 - edge / 0.9))
        }
        return min(1, max(0, 1 - safe))
    }
}
