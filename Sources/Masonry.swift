import Foundation

final class Masonry: Codable {
    static let timeCompression = 60.0
    static let tick = 1.0 / 60.0
    static let gravity = 9.81
    static let bulking = 1.35
    static let reposeStart = 0.78
    static let reposeRest = 0.70
    static let fieldCell = 1.0
    static let stoneDensity = 2400.0
    static let timberDensity = 650.0
    static let eventMemory = 1200
    static let foundation = 1.0
    static let groundKey = CodingUserInfoKey(rawValue: "masonry.ground")!
    static let baseKey = CodingUserInfoKey(rawValue: "masonry.base")!

    enum Kind: Int, Codable, Sendable { case wall, tower, gate, building }
    enum Material: UInt8, Codable, Sendable {
        case void, facing, core, inner, parapet, arch, rubbleStone, timber, roof, door
        var isTimber: Bool { self == .timber || self == .roof || self == .door }
        var density: Double { isTimber ? Masonry.timberDensity : Masonry.stoneDensity }
        var toughness: Double {
            switch self {
            case .void: return 1
            case .facing, .inner: return 6.4e6
            case .arch: return 7e6
            case .core: return 3.4e6
            case .parapet: return 3.4e6
            case .rubbleStone: return 1.8e6
            case .timber: return 9e6
            case .roof: return 1.2e6
            case .door: return 20e6
            }
        }
        var packing: Double {
            switch self {
            case .void: return 0
            case .core: return 0.86
            case .parapet: return 0.7
            case .rubbleStone: return 0.7
            case .timber: return 0.28
            case .roof: return 0.16
            case .door: return 0.9
            default: return 0.94
            }
        }
        var bond: Float {
            switch self {
            case .core: return 0.72
            case .facing, .inner, .arch: return 0.95
            case .parapet: return 0.8
            case .rubbleStone: return 0.7
            default: return 1
            }
        }
    }

    struct Cell {
        var material: Material
        var fill: Float
        var bond: Float
        var crack: Float = 0
        var strength: Float = 1
        var strain: Float = 0
        var stamp: UInt32 = 0
        var alive: Bool { fill > 0 }
        var quality: Float { bond * (1 - 0.8 * crack) * strength * (0.3 + 0.7 * fill) }
    }

    struct Structure {
        let id: Int
        let kind: Kind
        let site: Int
        let name: String
        let x: Double, z: Double
        let ux: Double, uz: Double
        let ox: Double, oz: Double
        let lift: Double
        let columns: Int, rows: Int, layers: Int
        let length: Double, course: Double
        let depths: [Double]
        let edges: [Double]
        let steps: [Int]
        let first: Int
        let walkRows: Int
        let ends: [Int]
        let start: Double
        let door: Int
        var stamp: UInt32 = 0
        var dirty = false
        var hanging = [Int32]()
        var tip: [Float]
        var tipRow: [Int32]
        var dug: [Float]
        var propped: [Bool]
        var opened = false
        var count: Int { columns * rows * layers }
        var span: Double { Double(columns) * length }
        var thickness: Double { edges[layers] }
        func at(_ c: Int, _ r: Int, _ d: Int) -> Int { first + (c * rows + r) * layers + d }
        func split(_ i: Int) -> (Int, Int, Int) {
            let k = i - first, row = k / layers
            return (row / rows, row % rows, k % layers)
        }
        func bottom(_ c: Int, _ r: Int) -> Double { lift + Double(steps[c] + r) * course }
        func point(_ s: Double, _ w: Double) -> (x: Double, z: Double) { (x + ux * s - ox * w, z + uz * s - oz * w) }
        func local(_ px: Double, _ pz: Double) -> (s: Double, w: Double) {
            let dx = px - x, dz = pz - z
            return (dx * ux + dz * uz, -(dx * ox + dz * oz))
        }
        func column(_ s: Double) -> Int? {
            let c = Int((s / length).rounded(.down))
            return c >= 0 && c < columns ? c : nil
        }
        func layer(_ w: Double) -> Int? {
            guard w >= 0, w < edges[layers] else { return nil }
            var d = 0
            while w >= edges[d + 1] { d += 1 }
            return d
        }
        func row(_ c: Int, _ y: Double) -> Int? {
            let r = Int(((y - lift) / course).rounded(.down)) - steps[c]
            return r >= 0 && r < rows ? r : nil
        }
        func volume(_ d: Int) -> Double { length * course * depths[d] }
    }

    struct Shot: Codable, Equatable {
        var mass: Double
        var x: Double, y: Double, z: Double
        var vx: Double, vy: Double, vz: Double
        var hardness: Double
        init(mass: Double, x: Double, y: Double, z: Double, vx: Double, vy: Double, vz: Double, hardness: Double = 0.75) {
            self.mass = mass; self.x = x; self.y = y; self.z = z
            self.vx = vx; self.vy = vy; self.vz = vz; self.hardness = hardness
        }
        var energy: Double { 0.5 * mass * (vx * vx + vy * vy + vz * vz) }
        var radius: Double { cbrt(mass / 2600 * 0.75 / Double.pi) }
    }

    enum Outcome: String, Codable, Sendable { case miss, buried, bounced, glanced, shattered, lodged, punched }

    struct Strike: Equatable {
        var outcome: Outcome
        var structure: Int?
        var cell: Int?
        var x: Double, y: Double, z: Double
        var angle: Double
        var energy: Double
        var absorbed: Double
        var crushed: Double
    }

    struct Contact: Equatable {
        var structure: Int?
        var cell: Int?
        var x: Double, y: Double, z: Double
        var fraction: Double
    }

    struct Body: Codable, Equatable {
        var id: Int
        var x: Double, y: Double, z: Double
        var vx: Double, vy: Double, vz: Double
        var qx = 0.0, qy = 0.0, qz = 0.0, qw = 1.0
        var wx: Double, wy: Double, wz: Double
        var sizeX: Double, sizeY: Double, sizeZ: Double
        var volume: Double
        var material: UInt8
        var structure: Int
        var breaks: Int
        var bounces: Int
        var radius: Double { 0.5 * cbrt(sizeX * sizeY * sizeZ) }
        var mass: Double { volume * (Material(rawValue: material) ?? .core).density }
        var energy: Double { 0.5 * mass * (vx * vx + vy * vy + vz * vz) }
    }

    struct Hazard: Equatable {
        var x: Double, y: Double, z: Double
        var radius: Double
        var energy: Double
        var looming: Bool
    }

    struct Event: Codable, Equatable {
        enum Kind: String, Codable, Sendable {
            case impact, glance, shatter, lodge, bury, crack, spall, creak, fall, settle
            case ramBlow, splinter, hinge, bar, gateBurst, leafFalls, breach, blast
        }
        var number: Int
        var tick: Int
        var kind: Kind
        var structure: Int
        var x: Double, y: Double, z: Double
        var energy: Double
        var dust: Double
        var loudness: Double
        var cue: String {
            switch kind {
            case .impact, .glance, .shatter, .lodge, .bury: return "stoneImpact"
            case .crack, .spall, .settle: return "rubbleSettle"
            case .fall, .breach, .blast: return "wallCollapse"
            case .creak: return "rubbleSettle"
            case .ramBlow: return "ramImpact"
            case .splinter, .hinge, .bar: return "woodBreak"
            case .gateBurst, .leafFalls: return "gateBreak"
            }
        }
    }

    struct CellView: Equatable {
        var index: Int
        var structure: Int
        var column: Int, row: Int, layer: Int
        var material: Material
        var x: Double, y: Double, z: Double
        var sizeX: Double, sizeY: Double, sizeZ: Double
        var heading: Double
        var fill: Double
        var bond: Double
        var crack: Double
        var strength: Double
        var lean: Double
        var hanging: Bool
    }

    struct RubbleTile: Equatable {
        var x: Double, z: Double
        var size: Int
        var ground: [Double]
        var rubble: [Double]
        var solid: [Double]
    }

    struct Breach: Equatable {
        var structure: Int
        var x: Double, z: Double
        var width: Double
        var crest: Double
        var slope: Double
        var clearance: Double
        var difficulty: Double
    }

    struct Gap: Equatable {
        var structure: Int
        var fromX: Double, fromZ: Double
        var toX: Double, toZ: Double
        var width: Double
    }

    struct Footing: Equatable {
        var height: Double
        var rubble: Double
        var slope: Double
        var blocked: Bool
    }

    struct Door: Codable, Equatable {
        var gate: Int
        var structure: Int
        var size: Double
        var bar = 1.0
        var hinges = [1.0, 1, 1, 1]
        var bend = 0.0
        var brace = 1.0
        var open = false
        var burst = false
        var fallen = [false, false]
        var stamp: UInt32 = 0
    }

    struct GateState: Equatable {
        var gate: Int
        var standing: Bool
        var integrity: Double
        var bar: Double
        var hinges: [Double]
        var bend: Double
        var holes: Double
        var width: Double
        var clearance: Double
        var rubble: Double
        var slope: Double
        var passable: Bool
    }

    struct Volumes: Equatable {
        var initial = 0.0, brought = 0.0
        var standing = 0.0, falling = 0.0, queued = 0.0, heaped = 0.0, lodged = 0.0, airborne = 0.0, carted = 0.0
        var error: Double { standing + falling + queued + heaped + lodged + airborne + carted - initial - brought }
    }

    private struct Tile {
        var ox: Int, oz: Int
        var ground: [Double]
        var rubble: [Double]
        var solid: [Double]
        var owner: [Int16]
        var queued: [Bool]
        var stamp: UInt32
    }

    private struct Drop: Codable, Equatable {
        var tick: Int
        var x: Double, y: Double, z: Double
        var volume: Double
    }

    private struct Lodged: Codable, Equatable {
        var cell: Int
        var volume: Double
    }

    private struct Flash: Codable, Equatable {
        var tick: Int
        var x: Double, y: Double, z: Double
        var radius: Double
        var energy: Double
    }

    private struct Chance: Codable, Equatable {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var v = state
            v = (v ^ (v >> 30)) &* 0xBF58_476D_1CE4_E5B9
            v = (v ^ (v >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((v ^ (v >> 31)) >> 11) / 9_007_199_254_740_992
        }
        mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    }

    private(set) var structures = [Structure]()
    private(set) var cells = [Cell]()
    private(set) var bodies = [Body]()
    private(set) var doors = [Door]()
    private(set) var events = [Event]()
    private(set) var clock = 0
    private(set) var revision: UInt32 = 0
    private(set) var asleep = true
    var ground: (Double, Double) -> Double
    var debrisBudget = 240
    var wetness = 0.0

    private var tiles = [Tile]()
    private var tileMap: [Int32]
    private var early = 0
    private var queue = [Int32]()
    private var queueHead = 0
    private var drops = [Drop]()
    private var lodgings = [Lodged]()
    private var flashes = [Flash]()
    private var chance: Chance
    private var nextBody = 0
    private var nextEvent = 0
    private var brought = 0.0
    private var airborne = 0.0
    private var carted = 0.0
    private var initial = 0.0
    private var fallEnergy = 0.0
    private var fallPoint = (x: 0.0, y: 0.0, z: 0.0, n: 0.0, s: 0)
    private var held = [Bool]()
    private var breachCache: (UInt32, [Breach])?

    private static let side = 16
    private static let tilesX = Int(((Site.east - Site.west) / 16).rounded(.up))
    private static let tilesZ = Int(((Site.south - Site.north) / 16).rounded(.up))
    private static let towerHalf = 3.0

    init(seed: UInt64 = 1, ground: @escaping (Double, Double) -> Double = Site.height) {
        self.ground = ground
        chance = Chance(state: seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x51)
        tileMap = [Int32](repeating: -1, count: Masonry.tilesX * Masonry.tilesZ)
        build(nil)
        prepare()
        initial = standingVolume()
    }

    init(_ o: Masonry) {
        ground = o.ground
        structures = o.structures; cells = o.cells; bodies = o.bodies; doors = o.doors; events = o.events
        clock = o.clock; revision = o.revision; asleep = o.asleep; debrisBudget = o.debrisBudget; wetness = o.wetness
        tiles = o.tiles; tileMap = o.tileMap; early = o.early; queue = o.queue; queueHead = o.queueHead
        drops = o.drops; lodgings = o.lodgings; flashes = o.flashes; chance = o.chance; nextBody = o.nextBody; nextEvent = o.nextEvent
        brought = o.brought; airborne = o.airborne; carted = o.carted; initial = o.initial
        fallEnergy = o.fallEnergy; fallPoint = o.fallPoint; held = o.held; breachCache = o.breachCache
    }

    convenience init(seed: UInt64, base: Masonry) {
        self.init(base)
        chance = Chance(state: seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x51)
    }

    func structure(wall id: Int) -> Int? { structures.firstIndex { $0.kind == .wall && $0.site == id } }
    func structure(tower id: Int) -> Int? { structures.firstIndex { $0.kind == .tower && $0.site == id } }
    func structure(gate id: Int) -> Int? { structures.firstIndex { $0.kind == .gate && $0.site == id } }
    func structure(building id: Int) -> Int? { structures.firstIndex { $0.kind == .building && $0.site == id } }

    private struct Feet: Codable, Equatable {
        var lift: Double
        var steps: [Int]
    }

    private func build(_ feet: [Feet]?) {
        func foot(_ make: () -> Feet) -> Feet {
            if let feet { return feet[structures.count] }
            return make()
        }
        func add(kind: Kind, site: Int, name: String, x: Double, z: Double, ux: Double, uz: Double, ox: Double, oz: Double, feet: Feet,
                 columns: Int, rows: Int, length: Double, course: Double, depths: [Double], walk: Int, ends: [Int] = [-1, -1], start: Double = 0, door: Int = -1,
                 fill: (Int, Int, Int) -> Material) {
            var edges = [0.0]
            for d in depths { edges.append(edges[edges.count - 1] + d) }
            let s = Structure(id: structures.count, kind: kind, site: site, name: name, x: x, z: z, ux: ux, uz: uz, ox: ox, oz: oz, lift: feet.lift,
                              columns: columns, rows: rows, layers: depths.count, length: length, course: course, depths: depths, edges: edges, steps: feet.steps,
                              first: cells.count, walkRows: walk, ends: ends, start: start, door: door, tip: Array(repeating: 0, count: columns),
                              tipRow: Array(repeating: 0, count: columns), dug: Array(repeating: 0, count: columns), propped: Array(repeating: false, count: columns))
            structures.append(s)
            for c in 0..<columns { for r in 0..<rows { for d in 0..<depths.count {
                let m = fill(c, r, d)
                cells.append(Cell(material: m, fill: m == .void ? 0 : 1, bond: m.bond))
            } } }
        }
        func middle(_ ring: Site.Ring) -> (Double, Double) { ring == .keep ? (0, -71) : ring == .terrace ? (0, -66) : (0, -48) }
        var corners = [(Site.Ring, Site.Spot, Int)]()
        for ring in [Site.Ring.outer, .keep] {
            let walls = Site.walls.filter { $0.ring == ring }
            for spot in walls.map(\.from) + walls.map(\.to) {
                let near = walls.filter { hypot($0.from.x - spot.x, $0.from.z - spot.z) < 0.1 || hypot($0.to.x - spot.x, $0.to.z - spot.z) < 0.1 }
                guard near.count > 1, !corners.contains(where: { $0.0 == ring && hypot($0.1.x - spot.x, $0.1.z - spot.z) < 0.1 }) else { continue }
                let m = middle(ring)
                var ox = spot.x - m.0, oz = spot.z - m.1
                let l = max(hypot(ox, oz), 1e-9)
                ox /= l; oz /= l
                let half = Masonry.towerHalf, n = 5, cell = 2 * half / Double(n)
                let high = (near.map(\.height).max() ?? 8) + 3.2
                let rows = Int((high / 0.8).rounded())
                corners.append((ring, spot, structures.count))
                let ux = -oz, uz = ox
                let f = foot { Feet(lift: ground(spot.x, spot.z), steps: Array(repeating: 0, count: n)) }
                add(kind: .tower, site: corners.count - 1, name: "\(ring.rawValue) tower \(corners.count)", x: spot.x + ox * half - ux * half, z: spot.z + oz * half - uz * half,
                    ux: ux, uz: uz, ox: ox, oz: oz, feet: f, columns: n, rows: rows + 1, length: cell, course: high / Double(rows), depths: Array(repeating: cell, count: n), walk: rows) { c, r, d in
                    let edge = c == 0 || c == n - 1 || d == 0 || d == n - 1
                    if r == rows { return edge ? .parapet : .void }
                    if edge { return .facing }
                    return r < rows / 2 ? .core : r == rows - 1 ? .timber : .void
                }
            }
        }
        for w in Site.walls {
            let full = hypot(w.to.x - w.from.x, w.to.z - w.from.z)
            let ux = (w.to.x - w.from.x) / full, uz = (w.to.z - w.from.z) / full
            let m = middle(w.ring)
            var ox = -uz, oz = ux
            if ox * ((w.from.x + w.to.x) / 2 - m.0) + oz * ((w.from.z + w.to.z) / 2 - m.1) < 0 { ox = -ox; oz = -oz }
            func tower(_ p: Site.Spot) -> Int { corners.first { $0.0 == w.ring && hypot($0.1.x - p.x, $0.1.z - p.z) < 0.1 }?.2 ?? -1 }
            let ends = [tower(w.from), tower(w.to)]
            let from = ends[0] >= 0 ? Masonry.towerHalf - 0.3 : 0, to = full - (ends[1] >= 0 ? Masonry.towerHalf - 0.3 : 0)
            let columns = Int((to - from).rounded()), length = (to - from) / Double(columns)
            let walk = Int((w.height / 0.8).rounded()), course = w.height / Double(walk)
            let rest = (w.thickness - 1.2) / 2
            let sx = w.from.x + ux * from + ox * w.thickness / 2, sz = w.from.z + uz * from + oz * w.thickness / 2
            let openings = Site.gates.filter { $0.ring == w.ring && Site.distance($0.at, w.from, w.to) <= 1.5 && $0.side == w.side }.map { g -> (Site.Gate, Double, Int, Int, Int) in
                let s = (g.at.x - w.from.x) * ux + (g.at.z - w.from.z) * uz - from
                let a = max(1, Int(((s - g.width / 2) / length).rounded())), b = min(columns - 2, max(a, Int(((s + g.width / 2) / length).rounded()) - 1))
                let high = g.kind == .ramp ? walk + 2 : min(walk - 2, Int(((g.width > 3.5 ? 4.0 : 2.5) / course).rounded()))
                return (g, s, a, b, high)
            }
            let f = foot {
                var steps = (0..<columns).map { c -> Int in
                    let s = from + (Double(c) + 0.5) * length
                    return Int((ground(w.from.x + ux * s, w.from.z + uz * s) / course).rounded())
                }
                for o in openings {
                    let level = steps[(o.2 + o.3) / 2]
                    for c in max(0, o.2 - 1)...min(columns - 1, o.3 + 1) { steps[c] = level }
                }
                return Feet(lift: 0, steps: steps)
            }
            add(kind: .wall, site: w.id, name: "\(w.ring.rawValue) \(w.side.rawValue) wall", x: sx, z: sz, ux: ux, uz: uz, ox: ox, oz: oz, feet: f, columns: columns, rows: walk + 2,
                length: length, course: course, depths: [0.6, rest, rest, 0.6], walk: walk, ends: ends, start: from) { c, r, d in
                for o in openings {
                    if c >= o.2, c <= o.3, r < o.4 { return .void }
                    if o.0.kind != .ramp, r == o.4, c >= o.2 - 1, c <= o.3 + 1 { return .arch }
                }
                if r >= walk { return d == 0 && (r == walk || c % 3 != 2) ? .parapet : .void }
                return d == 0 ? .facing : d == 3 ? .inner : .core
            }
            for o in openings {
                let n = o.3 - o.2 + 1, at = Double(o.2) * length, ramp = o.0.kind == .ramp
                let f = foot { Feet(lift: Double(f.steps[o.2]) * course, steps: Array(repeating: 0, count: n)) }
                doors.append(Door(gate: o.0.id, structure: structures.count, size: (0.35 + 0.65 * min(1, o.0.width / 7)) * (ramp ? 0.45 : 1)))
                add(kind: .gate, site: o.0.id, name: o.0.name, x: sx + ux * at - ox * 0.7, z: sz + uz * at - oz * 0.7, ux: ux, uz: uz, ox: ox, oz: oz, feet: f,
                    columns: n, rows: ramp ? min(3, o.4) : o.4, length: length, course: course, depths: [0.3], walk: 0, door: doors.count - 1) { _, _, _ in .door }
            }
        }
        for b in Site.buildings {
            let ux = cos(b.heading), uz = -sin(b.heading), ox = sin(b.heading), oz = cos(b.heading)
            let n = max(3, Int(b.width.rounded())), k = max(3, Int(b.depth.rounded()))
            let rows = max(3, Int((b.height / 0.9).rounded())), course = b.height / Double(rows)
            let open = b.fabric == .stone && b.width > 10
            let eaves = open ? rows : max(2, Int((Double(rows) * 0.55).rounded()))
            let f = foot { Feet(lift: ground(b.at.x, b.at.z), steps: Array(repeating: 0, count: n)) }
            add(kind: .building, site: b.id, name: b.name, x: b.at.x + ox * b.depth / 2 - ux * b.width / 2, z: b.at.z + oz * b.depth / 2 - uz * b.width / 2, ux: ux, uz: uz, ox: ox, oz: oz, feet: f,
                columns: n, rows: rows, length: b.width / Double(n), course: course, depths: Array(repeating: b.depth / Double(k), count: k), walk: 0) { c, r, d in
                let edge = c == 0 || c == n - 1 || d == 0 || d == k - 1
                if r < eaves {
                    if !edge || (c == n / 2 && d == 0 && r < 2) { return .void }
                    switch b.fabric {
                    case .stone: return .rubbleStone
                    case .stoneAndTimber: return r < max(1, eaves / 2) ? .rubbleStone : .timber
                    default: return .timber
                    }
                }
                let half = (k + 1) / 2, e = min(d, k - 1 - d)
                let rise = eaves + e * max(1, rows - eaves) / max(1, half)
                if r == min(rows - 1, rise) { return .roof }
                return r < rise && (c == 0 || c == n - 1) ? .timber : .void
            }
        }
    }

    private func solid(_ i: Int, _ s: Int) -> Double {
        let st = structures[s]
        return Double(cells[i].fill) * cells[i].material.packing * st.volume((i - st.first) % st.layers)
    }

    private func standingVolume() -> Double {
        var total = 0.0
        for st in structures { for i in st.first..<(st.first + st.count) where cells[i].alive {
            total += Double(cells[i].fill) * cells[i].material.packing * st.volume((i - st.first) % st.layers)
        } }
        return total
    }

    var volumes: Volumes {
        var v = Volumes()
        v.initial = initial
        v.brought = brought
        v.standing = standingVolume()
        v.falling = bodies.reduce(0) { $0 + $1.volume }
        v.queued = drops.reduce(0) { $0 + $1.volume }
        for t in tiles { v.heaped += t.rubble.reduce(0, +) }
        v.heaped *= Masonry.fieldCell * Masonry.fieldCell / Masonry.bulking
        v.lodged = lodgings.reduce(0) { $0 + $1.volume }
        v.airborne = airborne
        v.carted = carted
        return v
    }

    private func touch(_ s: Int) {
        asleep = false
        structures[s].dirty = true
        structures[s].stamp = revision
    }

    private func emit(_ kind: Event.Kind, _ s: Int, _ x: Double, _ y: Double, _ z: Double, energy: Double, dust: Double = 0, loud: Double) {
        events.append(Event(number: nextEvent, tick: clock, kind: kind, structure: s, x: x, y: y, z: z, energy: energy,
                            dust: dust * (1 - 0.75 * min(1, max(0, wetness))), loudness: min(1, max(0, loud))))
        nextEvent += 1
    }

    func events(since number: Int) -> ArraySlice<Event> {
        guard let head = events.first?.number else { return [] }
        return events[min(events.count, max(0, number - head))...]
    }
    var eventCursor: Int { nextEvent }

    private func fieldIndex(_ x: Double, _ z: Double) -> Int {
        let gx = min(Masonry.tilesX * 16 - 1, max(0, Int((x - Site.west).rounded(.down))))
        let gz = min(Masonry.tilesZ * 16 - 1, max(0, Int((z - Site.north).rounded(.down))))
        return slot(gx, gz)
    }

    private func slot(_ gx: Int, _ gz: Int) -> Int {
        let key = (gz >> 4) * Masonry.tilesX + (gx >> 4)
        if tileMap[key] < 0 { raise(key) }
        return Int(tileMap[key]) * 256 + (gz & 15) * 16 + (gx & 15)
    }

    private func prepare() {
        for st in structures where st.kind != .gate {
            for a in stride(from: -4.0, through: st.span + 4, by: 4) { for b in stride(from: -4.0, through: st.thickness + 4, by: 4) {
                let p = st.point(a, b)
                _ = fieldIndex(p.x, p.z)
            } }
        }
        early = tiles.count
    }

    private func raise(_ key: Int) {
        let ox = key % Masonry.tilesX * 16, oz = key / Masonry.tilesX * 16
        var t = Tile(ox: ox, oz: oz, ground: Array(repeating: 0, count: 256), rubble: Array(repeating: 0, count: 256), solid: Array(repeating: -1e9, count: 256),
                     owner: Array(repeating: -1, count: 256), queued: Array(repeating: false, count: 256), stamp: revision)
        let mx = Site.west + Double(ox) + 8, mz = Site.north + Double(oz) + 8
        let near = structures.indices.filter { i in
            let st = structures[i]
            guard st.kind != .gate else { return false }
            let l = st.local(mx, mz)
            return l.s > -12 && l.s < st.span + 12 && l.w > -12 && l.w < st.thickness + 12
        }
        for k in 0..<256 {
            let x = Site.west + Double(ox + k % 16) + 0.5, z = Site.north + Double(oz + k / 16) + 0.5
            t.ground[k] = ground(x, z)
            for i in near {
                let l = structures[i].local(x, z)
                if let c = structures[i].column(l.s), let d = structures[i].layer(l.w) {
                    t.owner[k] = Int16(i)
                    t.solid[k] = top(i, c, d)
                    if structures[i].kind != .building { t.ground[k] = structures[i].bottom(c, 0) }
                    break
                }
            }
        }
        tileMap[key] = Int32(tiles.count)
        tiles.append(t)
    }

    private func top(_ s: Int, _ c: Int, _ d: Int) -> Double {
        let st = structures[s]
        var r = 0
        while r < st.rows, cells[st.at(c, r, d)].alive { r += 1 }
        if r == 0 {
            if d == 0, st.kind == .wall, let door = shutDoor(s, c) { return structures[door].bottom(0, structures[door].rows) }
            return -1e9
        }
        return st.bottom(c, r)
    }

    private func shutDoor(_ s: Int, _ c: Int) -> Int? {
        for d in doors where !d.open && !d.burst {
            let g = structures[d.structure], st = structures[s]
            guard g.ux == st.ux, g.uz == st.uz else { continue }
            let l = st.local(g.x, g.z)
            guard abs(l.w - 0.7) < 0.01, l.s > -0.01, l.s < st.span else { continue }
            let first = Int((l.s / st.length).rounded())
            if c >= first, c < first + g.columns { return d.structure }
        }
        return nil
    }

    private func level(_ f: Int) -> Double {
        let t = f >> 8, k = f & 255
        return max(tiles[t].ground[k], tiles[t].solid[k]) + tiles[t].rubble[k]
    }

    private func grade(_ f: Int) -> (x: Double, z: Double) {
        let p = place(f)
        func at(_ i: Int, _ j: Int) -> Double {
            level(slot(min(Masonry.tilesX * 16 - 1, max(0, p.gx + i)), min(Masonry.tilesZ * 16 - 1, max(0, p.gz + j))))
        }
        return (min(1.2, max(-1.2, (at(1, 0) - at(-1, 0)) / 2)), min(1.2, max(-1.2, (at(0, 1) - at(0, -1)) / 2)))
    }

    private func place(_ f: Int) -> (gx: Int, gz: Int) { (tiles[f >> 8].ox + (f & 15), tiles[f >> 8].oz + ((f & 255) >> 4)) }

    private func wake(_ f: Int) {
        if !tiles[f >> 8].queued[f & 255] {
            tiles[f >> 8].queued[f & 255] = true
            queue.append(Int32(f))
            asleep = false
        }
    }

    private func refoot(_ s: Int, _ c: Int, _ d: Int) {
        let st = structures[s]
        guard st.kind != .gate else { return }
        let p = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
        let gx = Int((p.x - Site.west).rounded(.down)), gz = Int((p.z - Site.north).rounded(.down))
        for i in -1...1 { for j in -1...1 {
            guard gx + i >= 0, gz + j >= 0, gx + i < Masonry.tilesX * 16, gz + j < Masonry.tilesZ * 16 else { continue }
            let f = slot(gx + i, gz + j), t = f >> 8, k = f & 255
            if Int(tiles[t].owner[k]) == s {
                let l = st.local(Site.west + Double(gx + i) + 0.5, Site.north + Double(gz + j) + 0.5)
                if let cc = st.column(l.s), let dd = st.layer(l.w), cc == c, dd == d {
                    let now = top(s, c, d)
                    if now != tiles[t].solid[k] { tiles[t].solid[k] = now; tiles[t].stamp = revision }
                }
            }
            if tiles[t].rubble[k] > 0 { wake(f) }
        } }
    }

    private func landing(_ x: Double, _ z: Double, _ y: Double) -> Int {
        let f = fieldIndex(x, z)
        let here = level(f)
        if here <= y + 0.9 { return f }
        let p = place(f)
        var best = f, low = here
        for reach in 1...3 {
            for i in -reach...reach { for j in -reach...reach where max(abs(i), abs(j)) == reach {
                let gx = p.gx + i, gz = p.gz + j
                guard gx >= 0, gz >= 0, gx < Masonry.tilesX * 16, gz < Masonry.tilesZ * 16 else { continue }
                let g = slot(gx, gz), l = level(g)
                if l < low - 1e-9 { low = l; best = g }
            } }
            if low <= y + 0.9 { break }
        }
        return best
    }

    private func heap(_ x: Double, _ z: Double, _ y: Double, _ volume: Double) {
        guard volume > 0 else { return }
        let f = landing(x, z, y)
        tiles[f >> 8].rubble[f & 255] += volume * Masonry.bulking / (Masonry.fieldCell * Masonry.fieldCell)
        tiles[f >> 8].stamp = revision
        wake(f)
    }

    private static let ring = [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, 1), (-1, -1), (1, -1)]

    private func slump(_ limit: Int) {
        var done = 0
        while queueHead < queue.count, done < limit {
            let f = Int(queue[queueHead])
            queueHead += 1
            done += 1
            let t = f >> 8, k = f & 255
            tiles[t].queued[k] = false
            let have = tiles[t].rubble[k]
            guard have > 0.001 else { continue }
            let here = level(f), p = place(f)
            var best = -1, steep = Masonry.reposeStart, run = 1.0
            for (n, o) in Masonry.ring.enumerated() {
                let gx = p.gx + o.0, gz = p.gz + o.1
                guard gx >= 0, gz >= 0, gx < Masonry.tilesX * 16, gz < Masonry.tilesZ * 16 else { continue }
                let g = slot(gx, gz), dist = n < 4 ? 1.0 : 2.0.squareRoot()
                let grade = (here - level(g)) / dist
                if grade > steep { steep = grade; best = g; run = dist }
            }
            guard best >= 0 else { continue }
            let move = min(have, 0.5 * (steep - Masonry.reposeRest) * run)
            tiles[t].rubble[k] = have - move
            tiles[best >> 8].rubble[best & 255] += move
            tiles[t].stamp = revision
            tiles[best >> 8].stamp = revision
            wake(f)
            wake(best)
            for o in Masonry.ring {
                let gx = p.gx + o.0, gz = p.gz + o.1
                guard gx >= 0, gz >= 0, gx < Masonry.tilesX * 16, gz < Masonry.tilesZ * 16 else { continue }
                let g = slot(gx, gz)
                if tiles[g >> 8].rubble[g & 255] > 0.001 { wake(g) }
            }
        }
        if queueHead == queue.count { queue.removeAll(keepingCapacity: true); queueHead = 0 }
        else if queueHead > 4096 { queue.removeFirst(queueHead); queueHead = 0 }
    }

    private func neighbour(_ st: Structure, _ c: Int, _ r: Int, _ d: Int, _ dc: Int, _ dr: Int, _ dd: Int) -> Int? {
        let nc = c + dc, nd = d + dd
        guard nc >= 0, nc < st.columns, nd >= 0, nd < st.layers else { return nil }
        let nr = r + dr + (dc == 0 ? 0 : st.steps[c] - st.steps[nc])
        guard nr >= 0, nr < st.rows else { return nil }
        return st.at(nc, nr, nd)
    }

    private func exposed(_ st: Structure, _ c: Int, _ r: Int, _ d: Int) -> (s: Double, w: Double, any: Bool) {
        var s = 0.0, w = 0.0, any = false
        func empty(_ dc: Int, _ dd: Int) -> Bool {
            if let n = neighbour(st, c, r, d, dc, 0, dd) { return !cells[n].alive }
            if dc != 0 {
                let nc = c + dc
                if nc < 0 || nc >= st.columns { return st.kind != .wall }
                return r + st.steps[c] - st.steps[nc] >= st.rows
            }
            return true
        }
        if empty(0, -1) { w -= 1; any = true }
        if empty(0, 1) { w += 1; any = true }
        if empty(-1, 0) { s -= 1; any = true }
        if empty(1, 0) { s += 1; any = true }
        return (s, w, any)
    }

    private func throwBody(_ x: Double, _ y: Double, _ z: Double, _ vx: Double, _ vy: Double, _ vz: Double, _ volume: Double, _ material: Material, _ s: Int, breaks: Int = 0, shape: (Double, Double, Double)? = nil) {
        guard volume > 0 else { return }
        asleep = false
        if bodies.count >= debrisBudget || volume < 0.0004 {
            let floor = level(landing(x, z, y))
            let fall = max(0, y - floor)
            let time = (vy + (vy * vy + 2 * Masonry.gravity * fall).squareRoot()) / Masonry.gravity
            drops.append(Drop(tick: clock + max(1, Int(time / Masonry.tick)), x: x + vx * time, y: y, z: z + vz * time, volume: volume))
            return
        }
        let real = volume / max(0.1, material.packing)
        var a = 1.0, b = 0.8, c = 0.9
        if let shape { a = shape.0; b = shape.1; c = shape.2 } else { a = chance.range(0.85, 1.35); b = chance.range(0.65, 1); c = chance.range(0.8, 1.15) }
        let k = cbrt(real / (a * b * c))
        let spin = 1.2 + 0.4 * (vx * vx + vz * vz).squareRoot()
        bodies.append(Body(id: nextBody, x: x, y: y, z: z, vx: vx, vy: vy, vz: vz, wx: chance.range(-spin, spin), wy: chance.range(-spin, spin) * 0.5, wz: chance.range(-spin, spin),
                           sizeX: a * k, sizeY: b * k, sizeZ: c * k, volume: volume, material: material.rawValue, structure: s, breaks: breaks, bounces: 0))
        nextBody += 1
    }

    private func release(_ i: Int, _ s: Int, push: Double = 0, tear: Bool = true) {
        guard cells[i].alive else { return }
        let st = structures[s], (c, r, d) = st.split(i)
        var volume = solid(i, s)
        let material = cells[i].material
        if let k = lodgings.firstIndex(where: { $0.cell == i }) { volume += lodgings[k].volume; lodgings.remove(at: k) }
        let open = exposed(st, c, r, d)
        cells[i].fill = 0
        cells[i].strain = 0
        cells[i].stamp = revision
        touch(s)
        if tear {
            for n in [neighbour(st, c, r, d, 1, 0, 0), neighbour(st, c, r, d, -1, 0, 0), neighbour(st, c, r, d, 0, 1, 0), neighbour(st, c, r, d, 0, 0, 1), neighbour(st, c, r, d, 0, 0, -1)] {
                guard let n, cells[n].alive else { continue }
                cells[n].bond *= 0.93
                cells[n].crack = min(1, cells[n].crack + 0.05)
                cells[n].stamp = revision
            }
        }
        refoot(s, c, d)
        let p = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
        let drift = chance.range(0.3, 1.3)
        var w = open.w * drift - push, a = open.s * drift * 0.5 + chance.range(-0.25, 0.25)
        if open.w == 0 { w += chance.range(-0.5, 0.5) }
        a = min(3, max(-3, a))
        throwBody(p.x, st.bottom(c, r) + st.course / 2, p.z, st.ux * a - st.ox * w, chance.range(-0.4, 0.1), st.uz * a - st.oz * w, volume, material, s,
                  shape: material.isTimber ? (2.6, 0.35, 0.5) : (st.length, st.course, st.depths[d]))
    }

    func trace(from a: (x: Double, y: Double, z: Double), to b: (x: Double, y: Double, z: Double), ground includeGround: Bool = true, skip: Int? = nil) -> Contact? {
        let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
        let length = (dx * dx + dy * dy + dz * dz).squareRoot()
        guard length > 1e-9 else { return nil }
        var best: Contact?
        for st in structures where st.id != skip {
            let p = st.local(a.x, a.z), q = st.local(b.x, b.z)
            var t0 = 0.0, t1 = best?.fraction ?? 1
            func clip(_ from: Double, _ to: Double, _ lo: Double, _ hi: Double) {
                let v = to - from
                if abs(v) < 1e-12 { if from < lo || from > hi { t1 = -1 }; return }
                let u = (lo - from) / v, k = (hi - from) / v
                t0 = max(t0, min(u, k)); t1 = min(t1, max(u, k))
            }
            clip(p.s, q.s, 0, st.span)
            if t1 < t0 { continue }
            clip(p.w, q.w, 0, st.thickness)
            if t1 < t0 { continue }
            let stride = 0.12 / length
            var t = t0 + 1e-9
            while t <= t1 {
                if let c = st.column(p.s + (q.s - p.s) * t), let d = st.layer(p.w + (q.w - p.w) * t), let r = st.row(c, a.y + dy * t) {
                    let i = st.at(c, r, d)
                    if cells[i].alive, !(st.door >= 0 && doors[st.door].open) {
                        best = Contact(structure: st.id, cell: i, x: a.x + dx * t, y: a.y + dy * t, z: a.z + dz * t, fraction: t)
                        break
                    }
                }
                t += stride
            }
        }
        if includeGround {
            let end = best?.fraction ?? 1, n = max(1, Int(length / 0.5))
            for k in 0...n {
                let t = end * Double(k) / Double(n), x = a.x + dx * t, z = a.z + dz * t, y = a.y + dy * t
                let l = surface(x, z, solid: false)
                if y < l { return Contact(structure: nil, cell: nil, x: x, y: l, z: z, fraction: t) }
            }
        }
        return best
    }

    private func surface(_ x: Double, _ z: Double, solid: Bool) -> Double {
        let gx = Int((x - Site.west).rounded(.down)), gz = Int((z - Site.north).rounded(.down))
        guard gx >= 0, gz >= 0, gx < Masonry.tilesX * 16, gz < Masonry.tilesZ * 16 else { return ground(x, z) }
        let key = tileMap[(gz >> 4) * Masonry.tilesX + (gx >> 4)]
        guard key >= 0 else { return ground(x, z) }
        let k = (gz & 15) * 16 + (gx & 15), t = tiles[Int(key)]
        if solid { return max(t.ground[k], t.solid[k]) + t.rubble[k] }
        return t.solid[k] > -1e8 ? t.ground[k] : t.ground[k] + t.rubble[k]
    }

    @discardableResult
    func impact(_ shot: Shot) -> Strike {
        let speed = (shot.vx * shot.vx + shot.vy * shot.vy + shot.vz * shot.vz).squareRoot()
        var strike = Strike(outcome: .miss, structure: nil, cell: nil, x: shot.x, y: shot.y, z: shot.z, angle: 0, energy: shot.energy, absorbed: 0, crushed: 0)
        guard shot.mass > 0, speed > 0.1, speed.isFinite, shot.mass.isFinite, shot.x.isFinite, shot.y.isFinite, shot.z.isFinite else { return strike }
        let nx = shot.vx / speed, ny = shot.vy / speed, nz = shot.vz / speed
        guard let hit = trace(from: (shot.x - nx * 0.8, shot.y - ny * 0.8, shot.z - nz * 0.8), to: (shot.x + nx * 3, shot.y + ny * 3, shot.z + nz * 3)) else { return strike }
        revision += 1
        asleep = false
        strike.x = hit.x; strike.y = hit.y; strike.z = hit.z
        let volume = shot.mass / 2600
        brought += volume
        guard let i = hit.cell, let s = hit.structure else {
            strike.outcome = .buried
            emit(.bury, -1, hit.x, hit.y, hit.z, energy: shot.energy, dust: shot.mass * 0.05, loud: 0.45)
            heap(hit.x, hit.z, hit.y, volume)
            return strike
        }
        strike.structure = s
        strike.cell = i
        let st = structures[s], (c, r, d) = st.split(i)
        let vs = shot.vx * st.ux + shot.vz * st.uz, vw = -(shot.vx * st.ox + shot.vz * st.oz), vy = shot.vy
        var axis = (0, 0, vw >= 0 ? 1 : -1), normal = abs(vw)
        let before = neighbour(st, c, r, d, 0, 0, -axis.2)
        if let before, cells[before].alive { normal = 0 }
        let side = vs >= 0 ? 1 : -1
        let beside = neighbour(st, c, r, d, -side, 0, 0)
        if abs(vs) > normal, beside.map({ !cells[$0].alive }) ?? (st.kind != .wall) { axis = (side, 0, 0); normal = abs(vs) }
        let above = neighbour(st, c, r, d, 0, 1, 0)
        if vy < 0, -vy > normal, above.map({ !cells[$0].alive }) ?? true { axis = (0, -1, 0); normal = -vy }
        if normal == 0 { normal = abs(vw) }
        strike.angle = acos(min(1, normal / speed))
        let across = 0.5 * shot.mass * normal * normal, along = max(0, shot.energy - across)
        if st.door >= 0 {
            let through = strikeDoor(st.door, c, r, mass: shot.mass, speed: normal, hardness: shot.hardness, ram: false)
            strike.outcome = through ? .punched : .bounced
            strike.absorbed = across * 0.6
            let keep = through ? 0.35 : -0.15
            throwBody(hit.x + (through ? nx * 0.6 : -nx * 0.4), hit.y, hit.z + (through ? nz * 0.6 : -nz * 0.4), shot.vx * keep, vy * 0.3, shot.vz * keep, volume, .facing, s, breaks: 2)
            return strike
        }
        let hard = min(1, max(0, shot.hardness))
        let glancing = strike.angle > 1.13
        let shatters = !glancing && normal * normal / 2 > 300 + 1700 * hard
        var coupled = across * (0.30 + 0.35 * hard) + along * 0.06
        if shatters { coupled *= 0.85 }
        if glancing { coupled *= 0.6 }
        strike.absorbed = coupled
        let soft = Double(cells[i].quality)
        let deep = cells[i].fill < 0.6 || (axis.2 != 0 && st.kind == .wall && (axis.2 > 0 ? d > 0 : d < st.layers - 1))
        let work = max(0, coupled - 5000 * soft) * Masonry.timeCompression
        strike.crushed = crush(s, c, r, d, axis, work * 0.55, shot.radius + 0.45, hit)
        crackle(s, c, r, d, work * 0.45, hit)
        shed(s, c, r, d)
        let dust = strike.crushed * Masonry.stoneDensity * 0.03 + coupled * 2e-5
        let loud = 0.35 + 0.18 * log10(max(1, coupled / 1000))
        let away = st.ox * (axis.2 > 0 ? 1 : -1), awayZ = st.oz * (axis.2 > 0 ? 1 : -1)
        let bx = hit.x - nx * 0.4, by = hit.y + 0.1, bz = hit.z - nz * 0.4
        if shatters {
            strike.outcome = .shattered
            var left = volume
            for n in 0..<4 {
                let part = n == 3 ? left : left * chance.range(0.2, 0.45)
                left -= part
                throwBody(bx, by, bz, away * chance.range(2, 9) + chance.range(-6, 6) * st.ux, chance.range(-1, 6), awayZ * chance.range(2, 9) + chance.range(-6, 6) * st.uz, part, .facing, s, breaks: 2)
            }
            emit(.shatter, s, hit.x, hit.y, hit.z, energy: coupled, dust: dust + shot.mass * 0.04, loud: loud)
        } else if glancing {
            strike.outcome = .glanced
            throwBody(bx, by, bz, shot.vx - nx * 0 + away * normal * 1.2 - vs * st.ux * 0.35, vy * 0.7, shot.vz + awayZ * normal * 1.2 - vs * st.uz * 0.35, volume, .facing, s, breaks: 2)
            emit(.glance, s, hit.x, hit.y, hit.z, energy: coupled, dust: dust, loud: loud * 0.8)
        } else if st.kind == .building, !cells[i].alive {
            strike.outcome = .punched
            throwBody(hit.x + nx * 0.6, hit.y, hit.z + nz * 0.6, shot.vx * 0.35, vy * 0.35, shot.vz * 0.35, volume, .facing, s, breaks: 2)
            emit(.splinter, s, hit.x, hit.y, hit.z, energy: coupled, dust: dust, loud: loud)
        } else if deep, cells[i].alive, strike.angle < 0.7 {
            strike.outcome = .lodged
            lodgings.append(Lodged(cell: i, volume: volume))
            emit(.lodge, s, hit.x, hit.y, hit.z, energy: coupled, dust: dust, loud: loud * 0.9)
        } else {
            strike.outcome = .bounced
            let back = 0.12 + 0.12 * hard * soft
            throwBody(bx, by, bz, away * normal * back + vs * st.ux * 0.4, vy * 0.3 + 1, awayZ * normal * back + vs * st.uz * 0.4, volume, .facing, s, breaks: 2)
            emit(.impact, s, hit.x, hit.y, hit.z, energy: coupled, dust: dust, loud: loud)
        }
        return strike
    }

    private func crush(_ s: Int, _ c: Int, _ r: Int, _ d: Int, _ axis: (Int, Int, Int), _ work: Double, _ radius: Double, _ hit: Contact) -> Double {
        let st = structures[s]
        var left = work, crushed = 0.0, spill = 0.0
        var material = cells[st.at(c, r, d)].material
        var picked = [(Int, Double)]()
        for depth in 0..<4 {
            guard left > 1000 else { break }
            picked.removeAll(keepingCapacity: true)
            var sum = 0.0
            for i in -2...2 { for j in -2...2 {
                let o = axis.0 != 0 ? (axis.0 * depth, i, j) : axis.1 != 0 ? (i, axis.1 * depth, j) : (i, j, axis.2 * depth)
                guard let n = neighbour(st, c, r, d, o.0, o.1, o.2), cells[n].alive else { continue }
                let (cc, rr, dd) = st.split(n)
                let p = st.point((Double(cc) + 0.5) * st.length, (st.edges[dd] + st.edges[dd + 1]) / 2)
                let y = st.bottom(cc, rr) + st.course / 2
                let flat = axis.2 != 0 ? abs((p.x - hit.x) * st.ux + (p.z - hit.z) * st.uz) : hypot(p.x - hit.x, p.z - hit.z)
                let far = axis.1 != 0 ? flat : hypot(flat, y - hit.y)
                let w = exp(-(far * far) / (radius * radius))
                if w > 0.02 { picked.append((n, w)); sum += w }
            } }
            guard sum > 0 else { continue }
            var spent = 0.0
            let budget = left * min(1, sum / 0.9)
            for (n, w) in picked {
                let share = budget * w / sum
                let dd = (n - st.first) % st.layers
                let m = cells[n].material, volume = st.volume(dd) * m.packing
                let tough = m.toughness * volume
                let soft = Double((1 - 0.72 * cells[n].crack) * (0.3 + 0.7 * cells[n].bond) * cells[n].strength)
                let need = tough * max(0.05, soft)
                let part = min(0.75, share / need)
                spent += part * need
                let was = solid(n, s)
                cells[n].fill -= Float(part)
                if cells[n].fill < 0.12 { cells[n].fill = 0 }
                cells[n].crack = min(1, cells[n].crack + Float(0.55 * share / tough))
                cells[n].bond = max(0, cells[n].bond - Float(0.45 * share / tough))
                cells[n].stamp = revision
                var gone = was - solid(n, s)
                crushed += gone
                if !cells[n].alive {
                    if let k = lodgings.firstIndex(where: { $0.cell == n }) { gone += lodgings[k].volume; lodgings.remove(at: k) }
                    let (cc, _, dl) = st.split(n)
                    refoot(s, cc, dl)
                    material = m
                }
                let fine = gone * 0.004
                airborne += fine
                spill += gone - fine
            }
            left = (left - spent) * 0.7
        }
        touch(s)
        let sign = axis.2 != 0 ? Double(-axis.2) : -1
        let px = -st.ox * sign, pz = -st.oz * sign
        let pieces = min(5, max(1, Int(spill / 0.12)))
        var rest = spill
        for n in 0..<pieces {
            let part = n == pieces - 1 ? rest : rest * chance.range(0.15, 0.4)
            rest -= part
            let v = chance.range(1.5, 6), a = chance.range(-2.5, 2.5)
            throwBody(hit.x + px * 0.5 + st.ux * a * 0.15, hit.y + chance.range(-0.3, 0.3), hit.z + pz * 0.5 + st.uz * a * 0.15,
                      px * v + st.ux * a, chance.range(-0.5, 3), pz * v + st.uz * a, part, material, s, breaks: 1)
        }
        return crushed
    }

    private func crackle(_ s: Int, _ c: Int, _ r: Int, _ d: Int, _ work: Double, _ hit: Contact) {
        guard work > 0 else { return }
        let st = structures[s]
        let runs = 6
        var far = 0.0
        for n in 0..<runs {
            var left = work / Double(runs)
            var at = (c, r, d)
            var heading = n % 2 == 0 ? 1 : -1
            var rise = n < 2 ? 0 : n < 4 ? 1 : -1
            for _ in 0..<14 {
                guard left > 0 else { break }
                let i = st.at(at.0, at.1, at.2)
                if cells[i].alive {
                    let m = cells[i].material
                    let resist = Double((1 - 0.6 * cells[i].crack) * (0.25 + 0.75 * cells[i].bond) * cells[i].strength)
                    let whole = m.toughness * st.volume(at.2) * m.packing * 0.55 * max(0.08, resist)
                    let grow = min(0.3, left / whole)
                    cells[i].crack = min(1, cells[i].crack + Float(grow))
                    cells[i].bond = max(0, cells[i].bond - Float(grow * 0.45))
                    cells[i].stamp = revision
                    left -= max(grow * whole, 2e4)
                }
                let roll = chance.next()
                var step = (0, 0, 0)
                if roll < 0.52 { step = (heading, 0, 0) } else if roll < 0.82 { step = (0, rise == 0 ? (chance.next() < 0.5 ? 1 : -1) : rise, 0) } else if roll < 0.94 { step = (0, 0, d < st.layers / 2 ? 1 : -1) } else { heading = -heading; rise = -rise }
                guard let next = neighbour(st, at.0, at.1, at.2, step.0, step.1, step.2) else { continue }
                at = st.split(next)
                far = max(far, hypot(Double(at.0 - c) * st.length, Double(at.1 - r) * st.course))
            }
        }
        if far > 2.5 { emit(.crack, s, hit.x, hit.y, hit.z, energy: work / Masonry.timeCompression, loud: 0.2 + 0.03 * far) }
    }

    private func shed(_ s: Int, _ c: Int, _ r: Int, _ d: Int) {
        let st = structures[s]
        var loose = [Int]()
        for i in -4...4 { for j in -4...4 { for d in 0..<st.layers {
            guard let n = neighbour(st, c, r, d, i, j, 0), cells[n].alive else { continue }
            let q = cells[n].quality
            guard q < 0.15 || cells[n].fill < 0.3 || cells[n].bond < 0.12 else { continue }
            let (cc, rr, dd) = st.split(n)
            if exposed(st, cc, rr, dd).any { loose.append(n) }
        } } }
        guard !loose.isEmpty else { return }
        for n in loose { release(n, s) }
        let p = st.point((Double(c) + 0.5) * st.length, 0)
        emit(.spall, s, p.x, st.bottom(c, r), p.z, energy: Double(loose.count) * 2e4, dust: Double(loose.count) * 4, loud: 0.25 + 0.04 * Double(loose.count))
    }

    @discardableResult
    func ram(gate: Int, mass: Double, speed: Double, offset: Double = 0, height: Double = 1.4, hardness: Double = 0.95) -> Bool {
        guard let k = doors.firstIndex(where: { $0.gate == gate }), !doors[k].burst, !doors[k].open, mass > 0, speed > 0 else { return false }
        revision += 1
        let st = structures[doors[k].structure]
        let c = min(st.columns - 1, max(0, Int((st.span / 2 + offset) / st.length)))
        let r = min(st.rows - 1, max(0, Int(height / st.course)))
        _ = strikeDoor(k, c, r, mass: mass, speed: speed, hardness: hardness, ram: true)
        return true
    }

    private func strikeDoor(_ k: Int, _ c: Int, _ r: Int, mass: Double, speed: Double, hardness: Double, ram: Bool) -> Bool {
        let s = doors[k].structure, st = structures[s]
        let p = st.point((Double(c) + 0.5) * st.length, 0), y = st.bottom(c, r) + st.course / 2
        let energy = 0.5 * mass * speed * speed
        let mean = Double((st.first..<(st.first + st.count)).reduce(Float(0)) { $0 + cells[$1].strength }) / Double(st.count)
        let shock = mass * speed * Masonry.timeCompression / (15e6 * doors[k].size * max(0.1, doors[k].brace) * max(0.05, mean))
        let centre = 1 - abs((Double(c) + 0.5) / Double(st.columns) * 2 - 1)
        let was = doors[k]
        doors[k].bar = max(0, was.bar - shock * (0.35 + 0.65 * centre))
        let leaf = 2 * c < st.columns ? 0 : 1
        let high = Double(r) / Double(max(1, st.rows - 1))
        doors[k].hinges[leaf * 2] = max(0, was.hinges[leaf * 2] - shock * (1.25 - 0.7 * centre) * (1.2 - 0.8 * high))
        doors[k].hinges[leaf * 2 + 1] = max(0, was.hinges[leaf * 2 + 1] - shock * (1.25 - 0.7 * centre) * (0.4 + 0.8 * high))
        doors[k].bend = min(0.6, 0.35 * (1 - doors[k].bar) + 0.02 * min(4, energy / 4000))
        doors[k].stamp = revision
        var through = false
        let work = energy * Masonry.timeCompression * (0.4 + 0.2 * hardness)
        for i in -1...1 { for j in -1...1 {
            guard let n = neighbour(st, c, r, 0, i, j, 0), cells[n].alive else { continue }
            let share = i == 0 && j == 0 ? 0.4 : 0.075
            let whole = Material.door.toughness * st.volume(0) * 0.9 * Double(max(0.05, cells[n].strength)) * doors[k].size
            cells[n].crack = min(1, cells[n].crack + Float(work * share / whole))
            cells[n].bond = 1 - 0.6 * cells[n].crack
            cells[n].stamp = revision
            if cells[n].crack >= 1 {
                release(n, s, push: -2, tear: false)
                through = through || (i == 0 && j == 0)
                emit(.splinter, s, p.x, y, p.z, energy: energy, dust: 0.3, loud: 0.6)
            }
        } }
        touch(s)
        emit(ram ? .ramBlow : .impact, s, p.x, y, p.z, energy: energy, dust: 0.4, loud: 0.45 + 0.12 * log10(max(1, energy / 1000)))
        if was.bar > 0.5, doors[k].bar <= 0.5 { emit(.bar, s, p.x, y, p.z, energy: energy, loud: 0.6) }
        for h in 0..<4 where was.hinges[h] > 0 && doors[k].hinges[h] <= 0 { emit(.hinge, s, p.x, y, p.z, energy: energy, loud: 0.6) }
        settleDoor(k)
        return through
    }

    private func settleDoor(_ k: Int) {
        guard !doors[k].burst else { return }
        let s = doors[k].structure, st = structures[s]
        let live = (st.first..<(st.first + st.count)).filter { cells[$0].alive }
        let mean = live.isEmpty ? 0 : Double(live.reduce(Float(0)) { $0 + cells[$1].strength }) / Double(live.count)
        let broken = 1 - Double(live.count) / Double(st.count)
        for leaf in 0..<2 where !doors[k].fallen[leaf] && (doors[k].hinges[leaf * 2] <= 0 && doors[k].hinges[leaf * 2 + 1] <= 0 || mean < 0.15) {
            doors[k].fallen[leaf] = true
            for n in live where (2 * ((n - st.first) / st.rows) < st.columns) == (leaf == 0) { release(n, s, push: -1.5, tear: false) }
            emit(.leafFalls, s, st.point(st.span / 2, 0).x, st.lift + 1, st.point(st.span / 2, 0).z, energy: 4e4, dust: 3, loud: 0.85)
        }
        if doors[k].bar <= 0 || broken > 0.5 || doors[k].fallen[0] || doors[k].fallen[1] {
            doors[k].burst = true
            doors[k].stamp = revision
            let p = st.point(st.span / 2, 0)
            emit(.gateBurst, s, p.x, st.lift + 1.5, p.z, energy: 6e4, dust: 4, loud: 1)
            reshut(k)
        }
    }

    private func reshut(_ k: Int) {
        let g = structures[doors[k].structure]
        for st in structures where st.kind == .wall && st.ux == g.ux && st.uz == g.uz {
            let l = st.local(g.x, g.z)
            guard abs(l.w - 0.7) < 0.01, l.s > -0.01, l.s < st.span else { continue }
            let first = Int((l.s / st.length).rounded())
            for c in first..<(first + g.columns) { refoot(st.id, c, 0) }
        }
    }

    @discardableResult
    func blast(x: Double, y: Double, z: Double, powder: Double, tamped: Bool) -> Double {
        guard powder > 0, powder.isFinite, x.isFinite, y.isFinite, z.isFinite else { return 0 }
        revision += 1
        let energy = 3e6 * powder * (tamped ? 0.3 : 0.07)
        let reach = max(0.8, (tamped ? 0.85 : 0.6) * cbrt(powder))
        let before = airborne
        var found = [(s: Int, i: Int, w: Double)](), sum = 0.0
        each(x, y, z, 2 * reach) { s, i in
            let st = self.structures[s], (c, r, d) = st.split(i)
            let p = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
            let dx = p.x - x, dy = st.bottom(c, r) + st.course / 2 - y, dz = p.z - z
            let w = exp(-(dx * dx + dy * dy + dz * dz) / (reach * reach)) * st.volume(d) * self.cells[i].material.packing
            if w > 1e-4 { found.append((s, i, w)); sum += w }
        }
        var freed = 0.0, loose = [(s: Int, i: Int, push: Double)]()
        for f in found {
            let st = structures[f.s], (c, _, d) = st.split(f.i), m = cells[f.i].material
            let whole = m.toughness * st.volume(d) * m.packing * max(0.08, Double((1 - 0.6 * cells[f.i].crack) * (0.3 + 0.7 * cells[f.i].bond) * cells[f.i].strength))
            let grow = energy * f.w / max(sum, reach * reach) / whole
            let split = tamped ? 4 * grow : grow
            let was = solid(f.i, f.s)
            cells[f.i].fill = max(0.13, cells[f.i].fill - Float(min(0.5, 0.2 * grow)))
            cells[f.i].crack = min(1, cells[f.i].crack + Float(0.9 * split))
            cells[f.i].bond = max(0, cells[f.i].bond - Float(0.8 * split))
            cells[f.i].stamp = revision
            let gone = was - solid(f.i, f.s)
            freed += gone
            airborne += gone * 0.02
            let p = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
            heap(p.x, p.z, y, gone * 0.98)
            touch(f.s)
            if cells[f.i].quality < 0.15 || cells[f.i].crack >= 1 { loose.append((f.s, f.i, (2 * d < st.layers ? 1 : -1) * min(14, 2 + 5 * grow))) }
        }
        for l in loose {
            freed += solid(l.i, l.s)
            release(l.i, l.s, push: l.push)
        }
        for k in doors.indices where !doors[k].burst {
            let st = structures[doors[k].structure], p = st.point(st.span / 2, 0.15)
            let far = hypot(p.x - x, p.z - z), wide = reach + 1.5
            guard far < 3 * wide, y > st.lift - 2, y < st.lift + 6 else { continue }
            let shock = energy * exp(-far * far / (wide * wide)) / (1.2e6 * doors[k].size * max(0.1, doors[k].brace))
            doors[k].bar = max(0, doors[k].bar - shock)
            for h in 0..<4 { doors[k].hinges[h] = max(0, doors[k].hinges[h] - 0.6 * shock) }
            doors[k].bend = min(0.6, 0.35 * (1 - doors[k].bar))
            doors[k].stamp = revision
            settleDoor(k)
        }
        let danger = 4 * cbrt(powder) * (tamped ? 0.5 : 1)
        flashes.append(Flash(tick: clock, x: x, y: y, z: z, radius: danger, energy: energy))
        emit(.blast, found.first?.s ?? -1, x, y, z, energy: energy, dust: powder * 0.5 + (airborne - before) * Masonry.stoneDensity * 3 + freed * 30, loud: 1)
        return freed
    }

    func age(structure s: Int, at mark: Double, soundness: Double) {
        guard structures.indices.contains(s), structures[s].kind == .wall, soundness < 1 else { return }
        revision += 1
        let st = structures[s], loss = 1 - min(1, max(0.35, soundness))
        for c in 0..<st.columns {
            let far = abs((Double(c) + 0.5) * st.length - mark), part = loss * min(1, max(0, (7 - far) / 4))
            guard part > 0.01 else { continue }
            let crack = min(0.5, part / 0.4), fill = (1 - part) / (1 - 0.4 * crack)
            for r in 0..<st.walkRows { for d in 0..<st.layers {
                let i = st.at(c, r, d)
                guard cells[i].alive else { continue }
                let was = solid(i, s)
                cells[i].crack = max(cells[i].crack, Float(crack))
                cells[i].fill = min(cells[i].fill, Float(fill))
                cells[i].stamp = revision
                brought += solid(i, s) - was
            } }
        }
        touch(s)
    }

    func wear(gate: Int, soundness: Double) {
        guard let k = doors.firstIndex(where: { $0.gate == gate }), !doors[k].burst, soundness < 1 else { return }
        revision += 1
        let v = min(1, max(0.05, soundness))
        doors[k].bar = min(doors[k].bar, v)
        for h in 0..<4 { doors[k].hinges[h] = min(doors[k].hinges[h], v) }
        doors[k].bend = max(doors[k].bend, 0.35 * (1 - v))
        doors[k].stamp = revision
        touch(doors[k].structure)
    }

    @discardableResult
    func rehang(gate: Int, soundness: Double) -> Bool {
        guard let k = doors.firstIndex(where: { $0.gate == gate }), doors[k].burst else { return false }
        revision += 1
        let s = doors[k].structure, st = structures[s]
        for i in st.first..<(st.first + st.count) {
            let was = solid(i, s)
            cells[i].fill = 1; cells[i].bond = 1; cells[i].crack = 0; cells[i].strength = 1; cells[i].strain = 0
            cells[i].stamp = revision
            brought += solid(i, s) - was
        }
        let v = min(1, max(0.05, soundness)), brace = doors[k].brace, size = doors[k].size
        doors[k] = Door(gate: gate, structure: s, size: size)
        doors[k].bar = v; doors[k].hinges = [v, v, v, v]; doors[k].brace = brace; doors[k].stamp = revision
        structures[s].stamp = revision
        reshut(k)
        return true
    }

    func setGate(_ gate: Int, open: Bool) {
        guard let k = doors.firstIndex(where: { $0.gate == gate }), !doors[k].burst, doors[k].open != open else { return }
        revision += 1
        doors[k].open = open
        doors[k].stamp = revision
        reshut(k)
    }

    func brace(gate: Int, _ amount: Double) {
        guard let k = doors.firstIndex(where: { $0.gate == gate }) else { return }
        doors[k].brace = max(0.1, amount)
    }

    func repair(gate: Int, amount: Double) {
        guard amount > 0, let k = doors.firstIndex(where: { $0.gate == gate }), !doors[k].burst else { return }
        revision += 1
        doors[k].bar = min(1, doors[k].bar + amount)
        for h in 0..<4 { doors[k].hinges[h] = min(1, doors[k].hinges[h] + amount) }
        doors[k].bend = max(0, doors[k].bend - 0.35 * amount)
        doors[k].stamp = revision
        let st = structures[doors[k].structure]
        for i in st.first..<(st.first + st.count) where cells[i].alive && (cells[i].crack > 0 || cells[i].strength < 1) {
            cells[i].crack = max(0, cells[i].crack - Float(amount))
            cells[i].strength = min(1, cells[i].strength + Float(amount))
            cells[i].bond = 1 - 0.6 * cells[i].crack
            cells[i].stamp = revision
        }
        if doors[k].bar >= 1, doors[k].hinges.allSatisfy({ $0 >= 1 }) {
            var left = max(1, Int(amount * Double(st.count)))
            for i in st.first..<(st.first + st.count) where !cells[i].alive && cells[i].material != .void && left > 0 {
                let was = solid(i, st.id)
                cells[i].fill = 1; cells[i].bond = 1; cells[i].crack = 0; cells[i].strength = 1; cells[i].strain = 0
                cells[i].stamp = revision
                brought += solid(i, st.id) - was
                left -= 1
            }
        }
        structures[st.id].stamp = revision
    }

    private func each(_ x: Double, _ y: Double?, _ z: Double, _ radius: Double, _ body: (Int, Int) -> Void) {
        for st in structures {
            let l = st.local(x, z)
            guard l.s > -radius, l.s < st.span + radius, l.w > -radius, l.w < st.thickness + radius else { continue }
            let a = max(0, Int((l.s - radius) / st.length)), b = min(st.columns - 1, Int((l.s + radius) / st.length))
            guard a <= b else { continue }
            for c in a...b { for r in 0..<st.rows { for d in 0..<st.layers {
                let i = st.at(c, r, d)
                guard cells[i].alive else { continue }
                let ds = (Double(c) + 0.5) * st.length - l.s, dw = (st.edges[d] + st.edges[d + 1]) / 2 - l.w
                let dy = y.map { st.bottom(c, r) + st.course / 2 - $0 } ?? 0
                if ds * ds + dw * dw + dy * dy <= radius * radius { body(st.id, i) }
            } } }
        }
    }

    func weaken(x: Double, y: Double, z: Double, radius: Double, strength: Double) {
        let next = Float(min(1, max(0, strength)))
        revision += 1
        each(x, y, z, radius) { s, i in self.scorch(s, i, next) }
        for k in doors.indices where structures[doors[k].structure].stamp == revision { settleDoor(k) }
    }

    func drop(cells list: [Int]) {
        guard !list.isEmpty else { return }
        revision += 1
        for i in list where cells.indices.contains(i) && cells[i].alive {
            guard let s = structures.lastIndex(where: { $0.first <= i }), structures[s].door < 0 else { continue }
            release(i, s)
        }
    }

    func weaken(cell i: Int, strength: Double) {
        guard cells.indices.contains(i), let s = structures.lastIndex(where: { $0.first <= i }) else { return }
        revision += 1
        scorch(s, i, Float(min(1, max(0, strength))))
        if structures[s].door >= 0, structures[s].stamp == revision { settleDoor(structures[s].door) }
    }

    private func scorch(_ s: Int, _ i: Int, _ next: Float) {
        guard cells[i].alive, next < cells[i].strength - 0.004 else { return }
        cells[i].strength = next
        cells[i].stamp = revision
        touch(s)
        if next < 0.05, cells[i].material.isTimber { release(i, s) }
    }

    func repair(x: Double, y: Double, z: Double, radius: Double, amount: Double) {
        guard amount > 0 else { return }
        revision += 1
        each(x, y, z, radius) { s, i in
            let cap = self.cells[i].material.bond * 0.8
            guard self.cells[i].crack > 0 || self.cells[i].bond < cap else { return }
            self.cells[i].crack = max(0, self.cells[i].crack - Float(amount))
            self.cells[i].bond = max(self.cells[i].bond, min(cap, self.cells[i].bond + Float(amount)))
            self.cells[i].stamp = self.revision
            self.touch(s)
        }
    }

    func undermine(wall: Int, x: Double, z: Double, width: Double, depth: Double, propped: Bool) {
        guard let s = structure(wall: wall) else { return }
        dig(s, x, z, width, depth, propped)
    }

    func undermine(structure s: Int, x: Double, z: Double, width: Double, depth: Double, propped: Bool) {
        guard structures.indices.contains(s) else { return }
        dig(s, x, z, width, depth, propped)
    }

    private func dig(_ s: Int, _ x: Double, _ z: Double, _ width: Double, _ depth: Double, _ propped: Bool) {
        let at = structures[s].local(x, z).s, length = structures[s].length
        let deeper = (0..<structures[s].columns).filter { abs((Double($0) + 0.5) * length - at) <= width / 2 && Float(depth) > structures[s].dug[$0] }
        guard !deeper.isEmpty else { return }
        revision += 1
        for c in deeper {
            structures[s].dug[c] = Float(depth)
            structures[s].propped[c] = propped
        }
        touch(s)
    }

    @discardableResult
    func bare(structure s: Int, x: Double, z: Double, width: Double, drop: Double, soil: Double = .infinity) -> Double {
        guard structures.indices.contains(s), structures[s].kind != .gate, x.isFinite, z.isFinite, width > 0, !drop.isNaN, !soil.isNaN else { return 0 }
        let lost = min(structures[s].thickness, 0.55 * (min(drop, soil) - Masonry.foundation))
        guard lost > 0 else { return 0 }
        dig(s, x, z, width, lost, false)
        return lost
    }

    func burnProps(structure s: Int, x: Double, z: Double, width: Double) {
        guard structures.indices.contains(s) else { return }
        let st = structures[s], at = st.local(x, z).s
        let list = (0..<st.columns).filter { st.propped[$0] && abs((Double($0) + 0.5) * st.length - at) <= width / 2 }
        guard !list.isEmpty else { return }
        revision += 1
        for c in list { structures[s].propped[c] = false }
        touch(s)
    }

    func burnProps(structure s: Int) {
        guard structures.indices.contains(s), structures[s].propped.contains(true) else { return }
        revision += 1
        for c in structures[s].propped.indices { structures[s].propped[c] = false }
        touch(s)
    }

    @discardableResult
    func clearRubble(x: Double, z: Double, radius: Double, volume: Double) -> Double {
        guard x.isFinite, z.isFinite, radius >= 0, radius <= 100, volume > 0, volume.isFinite else { return 0 }
        var left = volume
        revision += 1
        let n = Int(radius.rounded(.up))
        for i in -n...n { for j in -n...n where hypot(Double(i), Double(j)) <= radius && left > 0 {
            let f = fieldIndex(x + Double(i), z + Double(j)), t = f >> 8, k = f & 255
            let take = min(tiles[t].rubble[k], left * Masonry.bulking)
            guard take > 0 else { continue }
            tiles[t].rubble[k] -= take
            tiles[t].stamp = revision
            left -= take / Masonry.bulking
            let p = place(f)
            for o in Masonry.ring where p.gx + o.0 >= 0 && p.gz + o.1 >= 0 && p.gx + o.0 < Masonry.tilesX * 16 && p.gz + o.1 < Masonry.tilesZ * 16 { wake(slot(p.gx + o.0, p.gz + o.1)) }
        } }
        carted += volume - left
        return volume - left
    }

    func clearRubble(gate: Int, heaped: Double) -> Double {
        guard heaped > 0, heaped.isFinite, let door = doors.first(where: { $0.gate == gate }) else { return 0 }
        let st = structures[door.structure]
        var spots = Set<Int>()
        for a in 0..<max(1, Int((2 * st.span).rounded(.up))) {
            for b in 0...24 {
                let p = st.point(min(st.span, (Double(a) + 0.5) / 2), Double(b) / 2 - 5)
                if rubble(p.x, p.z) > 0 { spots.insert(fieldIndex(p.x, p.z)) }
            }
        }
        let piles = spots.sorted().map { f -> (f: Int, top: Double, deep: Double) in
            let t = tiles[f >> 8], k = f & 255
            return (f, max(t.ground[k], t.solid[k]) + t.rubble[k], t.rubble[k])
        }
        let whole = piles.reduce(0) { $0 + $1.deep }
        guard whole > 0 else { return 0 }
        func above(_ level: Double) -> Double { piles.reduce(0) { $0 + min($1.deep, max(0, $1.top - level)) } }
        var low = piles.map { $0.top - $0.deep }.min()!, high = piles.map(\.top).max()!
        if heaped < whole { for _ in 0..<48 { let mid = (low + high) / 2; if above(mid) > heaped { low = mid } else { high = mid } } } else { high = low }
        revision += 1
        var taken = 0.0
        for pile in piles {
            let take = min(pile.deep, max(0, pile.top - high)), t = pile.f >> 8, k = pile.f & 255
            guard take > 0 else { continue }
            tiles[t].rubble[k] -= take
            tiles[t].stamp = revision
            taken += take
            let p = place(pile.f)
            for o in Masonry.ring where p.gx + o.0 >= 0 && p.gz + o.1 >= 0 && p.gx + o.0 < Masonry.tilesX * 16 && p.gz + o.1 < Masonry.tilesZ * 16 { wake(slot(p.gx + o.0, p.gz + o.1)) }
        }
        carted += taken / Masonry.bulking
        return taken
    }

    private func survey(_ s: Int) {
        let st = structures[s]
        structures[s].dirty = false
        if st.kind == .gate { return }
        let total = st.count
        if held.count < total { held = Array(repeating: false, count: total) }
        for k in 0..<total { held[k] = false }
        let first = st.first, rows = st.rows, layers = st.layers, columns = st.columns
        let low = st.steps.min() ?? 0, high = (st.steps.max() ?? 0) + rows - 1
        let sound = st.ends.map { e -> Bool in
            guard e >= 0 else { return false }
            let t = structures[e]
            var n = 0, have = 0
            for i in t.first..<(t.first + t.count) where cells[i].material != .void { n += 1; if cells[i].alive { have += 1 } }
            return 2 * have > n
        }
        func support(_ c: Int, _ a: Int, _ d: Int) -> (Bool, Float) {
            if c < 0 { return (sound[0], 0.8) }
            if c >= columns { return (sound[1], 0.8) }
            let r = a - st.steps[c]
            if r < 0 { return (true, 0.9) }
            if r >= rows { return (false, 0) }
            let k = (c * rows + r) * layers + d
            return (held[k], cells[first + k].quality)
        }
        cells.withUnsafeBufferPointer { cells in
            for a in low...high {
                var open = false
                for c in 0..<columns {
                    let r = a - st.steps[c]
                    guard r >= 0, r < rows else { continue }
                    for d in 0..<layers {
                        let k = (c * rows + r) * layers + d
                        guard cells[first + k].alive else { continue }
                        var ok = false
                        if r == 0 { ok = st.propped[c] || Double(st.dug[c]) < (st.edges[d] + st.edges[d + 1]) / 2 }
                        else {
                            ok = held[k - layers] && cells[first + k - layers].quality > 0.03
                            if !ok, cells[first + k].material == .roof {
                                if d > 0, held[k - 1 - layers] || held[k - 1] { ok = true }
                                if d < layers - 1, held[k + 1 - layers] { ok = true }
                            }
                        }
                        held[k] = ok
                        if !ok { open = true }
                    }
                }
                guard open else { continue }
                for d in 0..<layers {
                    var c = 0
                    while c < columns {
                        let r = a - st.steps[c]
                        guard r >= 0, r < rows else { c += 1; continue }
                        let k = (c * rows + r) * layers + d
                        guard cells[first + k].alive, !held[k] else { c += 1; continue }
                        var e = c, sum: Float = 0, arches = 0
                        let timber = cells[first + k].material.isTimber
                        while e < columns {
                            let rr = a - st.steps[e]
                            guard rr >= 0, rr < rows else { break }
                            let kk = (e * rows + rr) * layers + d
                            guard cells[first + kk].alive, !held[kk] else { break }
                            sum += cells[first + kk].quality
                            if cells[first + kk].material == .arch { arches += 1 }
                            e += 1
                        }
                        let n = e - c, left = support(c - 1, a, d), right = support(e, a, d)
                        let l = left.0 && left.1 > 0.1, g = right.0 && right.1 > 0.1
                        let q = Double((sum + (l ? left.1 : 0) + (g ? right.1 : 0)) / Float(n + (l ? 1 : 0) + (g ? 1 : 0)))
                        let width = Double(n) * st.length
                        var limit = 0.0
                        if l && g {
                            if timber { limit = 6 * q }
                            else if arches * 2 >= n { limit = 11 * q }
                            else {
                                let mid = (c + e) / 2, base = a - st.steps[mid]
                                var rise = 0
                                while base + rise < rows, cells[first + (mid * rows + base + rise) * layers + d].alive { rise += 1 }
                                limit = Double(rise) * st.course >= 0.35 * width ? 4.6 * q : 1.6 * q
                            }
                        }
                        let reach = (timber ? 2.4 : 1.1) * q
                        for i in c..<e {
                            let kk = (i * rows + a - st.steps[i]) * layers + d
                            if width <= limit || (l && Double(i - c + 1) * st.length <= reach) || (g && Double(e - i) * st.length <= reach) { held[kk] = true }
                        }
                        c = e
                    }
                }
                for c in 0..<columns {
                    let r = a - st.steps[c]
                    guard r >= 0, r < rows else { continue }
                    let base = (c * rows + r) * layers
                    var d = 0
                    while d < layers {
                        guard cells[first + base + d].alive, !held[base + d] else { d += 1; continue }
                        var e = d, sum: Float = 0, width = 0.0
                        let timber = cells[first + base + d].material.isTimber
                        while e < layers, cells[first + base + e].alive, !held[base + e] { sum += cells[first + base + e].quality; width += st.depths[e]; e += 1 }
                        let l = d > 0 && held[base + d - 1], g = e < layers && held[base + e]
                        let q = Double(sum) / Double(e - d)
                        let reach = (timber ? 2.4 : 1.1) * q
                        if l && g && width <= (timber ? 6 : 2.6) * q { for i in d..<e { held[base + i] = true } }
                        else {
                            if l { var w = 0.0; for i in d..<e { w += st.depths[i]; if w <= reach { held[base + i] = true } } }
                            if g { var w = 0.0; for i in stride(from: e - 1, through: d, by: -1) { w += st.depths[i]; if w <= reach { held[base + i] = true } } }
                        }
                        d = e
                    }
                }
            }
        }
        for c in 0..<columns { structures[s].tip[c] = 0; structures[s].tipRow[c] = 0 }
        if st.kind == .wall {
            var sign = [Float](repeating: 0, count: columns), row = [Int32](repeating: 0, count: columns), weak = [Float](repeating: 0, count: columns)
            for c in 0..<columns {
                var weight = 0.0, moment = 0.0, tall = 0
                for r in stride(from: rows - 1, through: 0, by: -1) {
                    var w0 = 1e9, w1 = -1e9, area = 0.0, q: Float = 0, n: Float = 0
                    for d in 0..<layers {
                        let k = (c * rows + r) * layers + d
                        let cell = cells[first + k]
                        guard cell.alive else { continue }
                        let m = Double(cell.fill) * cell.material.packing * st.volume(d) * Masonry.stoneDensity
                        weight += m
                        moment += m * (st.edges[d] + st.edges[d + 1]) / 2
                        guard held[k], r > 0 || st.propped[c] || Double(st.dug[c]) < (st.edges[d] + st.edges[d + 1]) / 2 else { continue }
                        w0 = min(w0, st.edges[d]); w1 = max(w1, st.edges[d + 1])
                        area += st.depths[d] * st.length * Double(cell.fill)
                        q += cell.quality; n += 1
                    }
                    if weight > 0 { tall += 1 }
                    guard area > 0, r < rows - 2, weight > 4000 else { continue }
                    let mean = weight > 0 ? moment / weight : 0, wide = w1 - w0
                    q /= n
                    let crush = weight * Masonry.gravity / area > 2.4e6 * Double(q * q) + 1e4
                    let slender = Double(tall) * st.course > wide * 9 * Double(0.35 + 0.65 * q)
                    if mean < w0 + 0.04 * wide || mean > w1 - 0.04 * wide || crush || slender {
                        sign[c] = mean < (w0 + w1) / 2 ? 1 : -1
                        row[c] = Int32(r)
                        weak[c] = q
                    }
                }
            }
            var c = 0
            while c < columns {
                guard sign[c] != 0 else { c += 1; continue }
                var e = c, q: Float = 0
                while e < columns, sign[e] != 0 { q += weak[e]; e += 1 }
                if Double(e - c) * st.length > 1.6 + 1.8 * Double(q) / Double(e - c) {
                    for i in c..<e {
                        structures[s].tip[i] = sign[i]
                        structures[s].tipRow[i] = row[i]
                        for r in Int(row[i])..<rows { for d in 0..<layers { held[(i * rows + r) * layers + d] = false } }
                    }
                }
                c = e
            }
        }
        var hanging = [Int32]()
        for k in 0..<total {
            let i = first + k
            guard cells[i].alive else { continue }
            var loose = !held[k]
            if !loose, k % (rows * layers) >= layers, !cells[i - layers].alive, cells[i].quality < 0.12 { loose = true }
            if loose { hanging.append(Int32(i)) } else if cells[i].strain > 0 { cells[i].strain = 0; cells[i].stamp = revision }
        }
        if !hanging.isEmpty, structures[s].hanging.isEmpty {
            let (c, r, _) = st.split(Int(hanging[0]))
            let p = st.point((Double(c) + 0.5) * st.length, 0)
            emit(.creak, s, p.x, st.bottom(c, r), p.z, energy: Double(hanging.count) * 500, dust: 0.5, loud: min(0.6, 0.15 + 0.01 * Double(hanging.count)))
        }
        structures[s].hanging = hanging
    }

    private func sag(_ s: Int) {
        let st = structures[s]
        var ready = [Int]()
        let haste = 1 + Double(st.hanging.count) / 200
        for h in st.hanging {
            let i = Int(h)
            guard cells[i].alive else { continue }
            let (c, r, d) = st.split(i)
            let noise = Double((UInt64(i) &* 0x9E37_79B9_7F4A_7C15) >> 54) / 1024
            let time = (0.6 + 6 * Double(cells[i].quality)) * (0.75 + 0.5 * noise)
            let was = cells[i].strain
            var now = was + Float(Masonry.tick * haste / time)
            if let n = neighbour(st, c, r, d, 0, -1, 0) { now = max(now, cells[n].alive ? cells[n].strain - 0.015 : now) }
            if let n = neighbour(st, c, r, d, -1, 0, 0), cells[n].alive { now = max(now, cells[n].strain - 0.05) }
            if let n = neighbour(st, c, r, d, 1, 0, 0), cells[n].alive { now = max(now, cells[n].strain - 0.05) }
            if let n = neighbour(st, c, r, d, 0, 0, -1), cells[n].alive { now = max(now, cells[n].strain - 0.03) }
            if let n = neighbour(st, c, r, d, 0, 0, 1), cells[n].alive { now = max(now, cells[n].strain - 0.03) }
            cells[i].strain = min(1, now)
            if Int(was * 20) != Int(now * 20) { cells[i].stamp = revision; structures[s].stamp = revision }
            if now >= 1 { ready.append(i) }
        }
        guard !ready.isEmpty else { return }
        var mass = 0.0, x = 0.0, y = 0.0, z = 0.0
        for i in ready.prefix(48) {
            let (c, r, d) = st.split(i)
            let tip = Double(st.tip[c]) * 0.5 * Double(r - Int(st.tipRow[c])) * st.course
            let m = solid(i, s) * cells[i].material.density
            let p = st.point((Double(c) + 0.5) * st.length, st.edges[d])
            mass += m; x += p.x * m; y += st.bottom(c, r) * m; z += p.z * m
            release(i, s, push: tip)
            for side in [-1, 1] {
                guard let n = neighbour(st, c, r, d, side, 0, 0), cells[n].alive, cells[n].strain == 0, chance.next() < 0.1 else { continue }
                cells[n].crack = min(1, cells[n].crack + 0.6)
                cells[n].bond *= 0.35
                cells[n].stamp = revision
                if cells[n].quality < 0.2 { release(n, s, push: tip * 0.5) }
            }
        }
        if mass > 0 { emit(.fall, s, x / mass, y / mass, z / mass, energy: mass * Masonry.gravity * 3, dust: mass * 0.006, loud: 0.35 + 0.15 * log10(max(1, mass / 500))) }
    }

    private func pound(_ x: Double, _ y: Double, _ z: Double, _ f: Int, _ energy: Double) {
        let s = Int(tiles[f >> 8].owner[f & 255])
        guard s >= 0, energy > 3000, tiles[f >> 8].solid[f & 255] > -1e8, tiles[f >> 8].rubble[f & 255] < 0.4 else { return }
        let st = structures[s], p = place(f)
        let l = st.local(Site.west + Double(p.gx) + 0.5, Site.north + Double(p.gz) + 0.5)
        guard let c = st.column(l.s), let d = st.layer(l.w) else { return }
        var r = 0
        while r < st.rows, cells[st.at(c, r, d)].alive { r += 1 }
        guard r > 0 else { return }
        let i = st.at(c, r - 1, d)
        let whole = cells[i].material.toughness * st.volume(d) * cells[i].material.packing * (cells[i].material.isTimber ? 0.25 : 1)
        let grow = Float(energy / whole)
        guard grow > 0.002 else { return }
        cells[i].crack = min(1, cells[i].crack + grow)
        cells[i].bond = max(0, cells[i].bond - 0.5 * grow)
        cells[i].stamp = revision
        touch(s)
        if cells[i].quality < 0.15 { release(i, s) }
    }

    private func fly() {
        let dt = Masonry.tick
        var keep = 0
        let n = bodies.count
        for i in 0..<n {
            var b = bodies[i]
            let px = b.x, pz = b.z, py = b.y
            b.vy -= Masonry.gravity * dt
            b.x += b.vx * dt; b.y += b.vy * dt; b.z += b.vz * dt
            b.x = min(Site.east - 0.5, max(Site.west + 0.5, b.x)); b.z = min(Site.south - 0.5, max(Site.north + 0.5, b.z))
            let ax = b.wx * dt / 2, ay = b.wy * dt / 2, az = b.wz * dt / 2
            let x = b.qx + ax * b.qw + ay * b.qz - az * b.qy, y = b.qy + ay * b.qw + az * b.qx - ax * b.qz
            let z = b.qz + az * b.qw + ax * b.qy - ay * b.qx, w = b.qw - ax * b.qx - ay * b.qy - az * b.qz
            let norm = 1 / (x * x + y * y + z * z + w * w).squareRoot()
            b.qx = x * norm; b.qy = y * norm; b.qz = z * norm; b.qw = w * norm
            var f = fieldIndex(b.x, b.z)
            let owner = Int(tiles[f >> 8].owner[f & 255])
            if owner >= 0 {
                let l = structures[owner].local(b.x, b.z)
                if let c = structures[owner].column(l.s), let d = structures[owner].layer(l.w), let r = structures[owner].row(c, b.y), cells[structures[owner].at(c, r, d)].alive,
                   structures[owner].row(c, py).map({ cells[structures[owner].at(c, $0, d)].alive }) ?? false {
                    b.x = px; b.z = pz
                    let st = structures[owner], out = b.vx * st.ox + b.vz * st.oz
                    b.vx -= 1.25 * out * st.ox; b.vz -= 1.25 * out * st.oz
                    f = fieldIndex(b.x, b.z)
                }
            }
            var floor = level(f)
            if floor > b.y + 0.9 { f = landing(b.x, b.z, b.y); floor = level(f) }
            let rest = b.radius * 0.6
            var done = false
            if b.y - rest < floor, b.vy < 0 {
                let speed = (b.vx * b.vx + b.vy * b.vy + b.vz * b.vz).squareRoot()
                let energy = b.energy
                if energy > 200 {
                    fallEnergy += energy
                    fallPoint.x += b.x * energy; fallPoint.y += floor * energy; fallPoint.z += b.z * energy; fallPoint.n += energy
                    fallPoint.s = b.structure
                }
                pound(b.x, b.y, b.z, f, energy)
                b.y = floor + rest
                let g = grade(f)
                let up = 1 / (1 + g.x * g.x + g.z * g.z).squareRoot(), nx = -g.x * up, nz = -g.z * up
                let into = b.vx * nx + b.vy * up + b.vz * nz
                if into < 0 {
                    b.vx = (b.vx - into * nx) * 0.72 - 0.18 * into * nx
                    b.vy = (b.vy - into * up) * 0.72 - 0.18 * into * up
                    b.vz = (b.vz - into * nz) * 0.72 - 0.18 * into * nz
                }
                b.wx *= 0.6; b.wy *= 0.6; b.wz *= 0.6
                b.bounces += 1
                if speed > 5, b.volume > 0.08, b.breaks < 2, bodies.count < debrisBudget {
                    let part = chance.range(0.25, 0.5)
                    let piece = b.volume * part, k = cbrt(1 - part), j = cbrt(part)
                    let kick = 0.12 * speed
                    b.volume -= piece
                    b.breaks += 1
                    var other = b
                    other.id = nextBody
                    nextBody += 1
                    other.volume = piece
                    other.sizeX *= j; other.sizeY *= j; other.sizeZ *= j
                    b.sizeX *= k; b.sizeY *= k; b.sizeZ *= k
                    let ex = chance.range(-kick, kick), ez = chance.range(-kick, kick)
                    other.vx += ex; other.vz += ez; other.vy += 0.3 * kick
                    b.vx -= ex * 0.5; b.vz -= ez * 0.5
                    bodies.append(other)
                } else if speed < 1.4 || b.bounces > 9 { done = true }
            }
            if done { heap(b.x, b.z, b.y, b.volume) } else { bodies[keep] = b; keep += 1 }
        }
        if keep < n { bodies.removeSubrange(keep..<n) }
    }

    func step() {
        clock += 1
        if let first = events.first, clock - first.tick > Masonry.eventMemory {
            let cut = events.firstIndex { clock - $0.tick <= Masonry.eventMemory } ?? events.count
            events.removeFirst(cut)
        }
        if !flashes.isEmpty { flashes.removeAll { clock - $0.tick >= 6 } }
        guard !asleep else { return }
        revision += 1
        for s in structures.indices {
            if structures[s].dirty { survey(s) }
            if !structures[s].hanging.isEmpty { sag(s) }
        }
        if !bodies.isEmpty { fly() }
        if !drops.isEmpty {
            var keep = 0
            for i in drops.indices {
                if drops[i].tick <= clock { heap(drops[i].x, drops[i].z, drops[i].y, drops[i].volume) } else { drops[keep] = drops[i]; keep += 1 }
            }
            drops.removeSubrange(keep...)
        }
        if queueHead < queue.count { slump(900) }
        if clock % 8 == 0, fallEnergy > 0 {
            let n = max(1, fallPoint.n)
            emit(.settle, fallPoint.s, fallPoint.x / n, fallPoint.y / n, fallPoint.z / n, energy: fallEnergy, dust: fallEnergy * 6e-5, loud: 0.15 + 0.16 * log10(max(1, fallEnergy / 2000)))
            fallEnergy = 0
            fallPoint = (0, 0, 0, 0, 0)
        }
        if clock % 15 == 0 {
            for b in breaches() where !structures[b.structure].opened {
                structures[b.structure].opened = true
                emit(.breach, b.structure, b.x, b.crest, b.z, energy: 1e5, loud: 0.9)
            }
        }
        if bodies.isEmpty, drops.isEmpty, queueHead >= queue.count, fallEnergy == 0, clock % 15 == 0,
           !structures.contains(where: { $0.dirty || !$0.hanging.isEmpty }) { asleep = true }
    }

    func view(cell i: Int, in s: Int) -> CellView {
        let st = structures[s], (c, r, d) = st.split(i), cell = cells[i]
        let p = st.point((Double(c) + 0.5) * st.length, (st.edges[d] + st.edges[d + 1]) / 2)
        let tip = st.tip[c] == 0 ? 1 : Double(st.tip[c])
        return CellView(index: i, structure: s, column: c, row: r, layer: d, material: cell.material, x: p.x, y: st.bottom(c, r) + st.course / 2, z: p.z,
                        sizeX: st.length, sizeY: st.course, sizeZ: st.depths[d], heading: atan2(-st.uz, st.ux), fill: Double(cell.fill), bond: Double(cell.bond),
                        crack: Double(cell.crack), strength: Double(cell.strength), lean: Double(cell.strain) * 0.12 * tip, hanging: cell.strain > 0)
    }

    func changes(since stamp: UInt32) -> [CellView] {
        var out = [CellView]()
        for st in structures where st.stamp > stamp {
            for i in st.first..<(st.first + st.count) where cells[i].stamp > stamp { out.append(view(cell: i, in: st.id)) }
        }
        return out
    }

    func layout(structure s: Int) -> [CellView] {
        let st = structures[s]
        return (st.first..<(st.first + st.count)).filter { cells[$0].material != .void }.map { view(cell: $0, in: s) }
    }

    func rubble(since stamp: UInt32) -> [RubbleTile] {
        tiles.filter { $0.stamp > stamp }.map { RubbleTile(x: Site.west + Double($0.ox), z: Site.north + Double($0.oz), size: 16, ground: $0.ground, rubble: $0.rubble, solid: $0.solid) }
    }

    func rubble(_ x: Double, _ z: Double) -> Double {
        let gx = Int((x - Site.west).rounded(.down)), gz = Int((z - Site.north).rounded(.down))
        guard gx >= 0, gz >= 0, gx < Masonry.tilesX * 16, gz < Masonry.tilesZ * 16 else { return 0 }
        let t = tileMap[(gz >> 4) * Masonry.tilesX + (gx >> 4)]
        return t < 0 ? 0 : tiles[Int(t)].rubble[(gz & 15) * 16 + (gx & 15)]
    }

    func footing(_ x: Double, _ z: Double) -> Footing {
        let here = surface(x, z, solid: true)
        let a = surface(x + 1, z, solid: true) - surface(x - 1, z, solid: true), b = surface(x, z + 1, solid: true) - surface(x, z - 1, solid: true)
        let slope = hypot(a, b) / 2
        return Footing(height: here, rubble: rubble(x, z), slope: slope, blocked: slope > 1.4)
    }

    private func crossing(_ st: Structure, _ c: Int) -> (difficulty: Double, crest: Double, slope: Double, clear: Double)? {
        let s = (Double(c) + 0.5) * st.length
        var last: Double?, crest = -1e9, slope = 0.0, clear = 99.0, base = 0.0
        var w = -8.0
        while w <= st.thickness + 8 {
            let p = st.point(s, w)
            let y = surface(p.x, p.z, solid: true)
            if let last { slope = max(slope, abs(y - last)) } else { base = y }
            last = y
            crest = max(crest, y)
            if let d = st.layer(w) {
                var r = max(0, Int(((y - st.lift) / st.course).rounded(.up)) - st.steps[c])
                while r < st.rows, !cells[st.at(c, r, d)].alive { r += 1 }
                if r < st.rows { clear = min(clear, st.bottom(c, r) - y) }
            }
            w += 1
        }
        guard clear >= 1.4 else { return nil }
        let hard = max(0, (slope - 0.3) / 1.3) * 0.75 + max(0, crest - base) * 0.05 + (clear < 1.9 ? 0.15 : 0)
        return hard >= 1 || slope > 1.6 ? nil : (hard, crest, slope, clear)
    }

    func breaches() -> [Breach] {
        if let breachCache, breachCache.0 == revision { return breachCache.1 }
        var out = [Breach]()
        for st in structures where st.kind == .wall && st.stamp > 0 {
            var run = [(Int, Double, Double, Double, Double)]()
            func close() {
                defer { run.removeAll() }
                guard Double(run.count) * st.length >= 1.4 else { return }
                let n = Double(run.count)
                let p = st.point((Double(run[0].0 + run[run.count - 1].0) / 2 + 0.5) * st.length, st.thickness / 2)
                out.append(Breach(structure: st.id, x: p.x, z: p.z, width: n * st.length, crest: run.reduce(0) { $0 + $1.2 } / n, slope: run.reduce(0) { $0 + $1.3 } / n,
                                  clearance: run.map(\.4).min() ?? 0, difficulty: run.reduce(0) { $0 + $1.1 } / n))
            }
            for c in 0..<st.columns {
                var born = 0, have = 0
                for i in st.at(c, 0, 0)..<st.at(c, 0, 0) + st.walkRows * st.layers where cells[i].material != .void { born += 1; if cells[i].alive { have += 1 } }
                if born > 0, cells[st.at(c, 0, 0)].material != .void, 4 * have <= 3 * born, let x = crossing(st, c) { run.append((c, x.difficulty, x.crest, x.slope, x.clear)) } else { close() }
            }
            close()
        }
        breachCache = (revision, out)
        return out
    }

    func walkGaps(structure s: Int) -> [Gap] {
        let st = structures[s]
        guard st.kind == .wall else { return [] }
        var out = [Gap](), from: Int?
        for c in 0...st.columns {
            var whole = true
            if c < st.columns, cells[st.at(c, st.walkRows - 1, 1)].material != .void {
                let n = (0..<st.layers).filter { let x = cells[st.at(c, st.walkRows - 1, $0)]; return x.alive && x.strain < 0.5 }.count
                whole = 2 * n >= st.layers
            }
            if !whole { if from == nil { from = c } } else if let a = from {
                let p = st.point(Double(a) * st.length, st.thickness / 2), q = st.point(Double(c) * st.length, st.thickness / 2)
                out.append(Gap(structure: s, fromX: p.x, fromZ: p.z, toX: q.x, toZ: q.z, width: Double(c - a) * st.length))
                from = nil
            }
        }
        return out
    }

    func gate(_ id: Int) -> GateState? {
        guard let door = doors.first(where: { $0.gate == id }) else { return nil }
        let st = structures[door.structure]
        let alive = (st.first..<(st.first + st.count)).reduce(0) { $0 + (cells[$1].alive ? 1 : 0) }
        let holes = 1 - Double(alive) / Double(st.count)
        let sound = alive == 0 ? 0 : (st.first..<(st.first + st.count)).reduce(0.0) { $0 + (cells[$1].alive ? Double(cells[$1].strength) : 0) } / Double(alive)
        let shut = !door.open && !door.burst
        var clear = 99.0, depth = 0.0, slope = 0.0, wide = 0.0
        for c in 0..<st.columns {
            let s = (Double(c) + 0.5) * st.length
            var last: Double?, low = 99.0, steep = 0.0
            for k in 0...12 {
                let p = st.point(s, Double(k) - 5)
                let y = shut && k >= 3 && k <= 5 ? st.lift + rubble(p.x, p.z) : surface(p.x, p.z, solid: true)
                if k >= 4, k <= 9 { low = min(low, Site.gates[id].kind == .ramp ? 99 : st.lift + Double(st.rows) * st.course - y); depth = max(depth, rubble(p.x, p.z)) }
                if let last { steep = max(steep, abs(y - last)) }
                last = y
            }
            if low >= 1.4, steep <= 1.6 { wide += st.length; clear = min(clear, low); slope = max(slope, steep) }
        }
        let parts = min(door.bar, min((door.hinges[0] + door.hinges[1]) / 2, (door.hinges[2] + door.hinges[3]) / 2))
        return GateState(gate: id, standing: shut, integrity: door.burst ? 0 : max(0, parts * (1 - holes) * sound), bar: door.bar, hinges: door.hinges, bend: door.bend, holes: holes,
                         width: wide, clearance: wide > 0 ? clear : 0, rubble: depth, slope: slope, passable: !shut && wide >= 1)
    }

    func weakest(structure s: Int) -> (x: Double, y: Double, z: Double, remaining: Double)? {
        let st = structures[s]
        guard st.kind == .wall || st.kind == .tower else { return nil }
        var best = 2.0, column = 0, row = 0
        for c in 1..<(st.columns - 1) { for r in 1..<max(2, st.walkRows - 1) {
            var sum = 0.0, n = 0.0
            for i in -1...1 { for j in -1...1 { for d in 0..<st.layers {
                guard let k = neighbour(st, c, r, d, i, j, 0), cells[k].material != .void else { continue }
                sum += Double(cells[k].fill * cells[k].quality / cells[k].material.bond) * st.depths[d]
                n += st.depths[d]
            } } }
            if n > 0, sum / n < best - 1e-9 { best = sum / n; column = c; row = r }
        } }
        guard best <= 1.5 else { return nil }
        let p = st.point((Double(column) + 0.5) * st.length, 0)
        return (p.x, st.bottom(column, row) + st.course / 2, p.z, best)
    }

    var hazards: [Hazard] {
        var out = [Hazard]()
        for b in bodies where b.energy > 50 { out.append(Hazard(x: b.x, y: b.y, z: b.z, radius: b.radius + 0.35, energy: b.energy, looming: false)) }
        for d in drops where d.tick - clock < 12 { out.append(Hazard(x: d.x, y: surface(d.x, d.z, solid: true) + 0.5, z: d.z, radius: 0.6 + 0.5 * cbrt(d.volume), energy: weight(d), looming: false)) }
        for f in flashes where clock - f.tick < 6 { out.append(Hazard(x: f.x, y: f.y, z: f.z, radius: f.radius, energy: f.energy, looming: false)) }
        for st in structures where !st.hanging.isEmpty {
            var last = -9
            for h in st.hanging where cells[Int(h)].strain > 0.25 {
                let (c, r, _) = st.split(Int(h))
                guard c >= last + 3 else { continue }
                last = c
                let p = st.point((Double(c) + 0.5) * st.length, -1.5 * (st.tip[c] < 0 ? -1 : 1))
                out.append(Hazard(x: p.x, y: st.bottom(c, r), z: p.z, radius: 3, energy: 0, looming: true))
            }
        }
        return out
    }

    private func weight(_ d: Drop) -> Double {
        d.volume * Masonry.stoneDensity * Masonry.gravity * max(0.5, d.y - surface(d.x, d.z, solid: true))
    }

    func harm(x: Double, y: Double, z: Double) -> Double {
        var safe = 1.0
        for b in bodies where abs(b.x - x) < 2 && abs(b.z - z) < 2 && b.y > y - 0.5 && b.y < y + 2.2 {
            guard hypot(b.x - x, b.z - z) < b.radius + 0.35 else { continue }
            safe *= exp(-max(0, b.energy - 40) / 400)
        }
        for d in drops where d.tick - clock < 12 && hypot(d.x - x, d.z - z) < 0.6 + 0.5 * cbrt(d.volume) && y < d.y {
            safe *= exp(-max(0, weight(d) - 40) / 400)
        }
        for f in flashes where clock - f.tick < 6 {
            let d = max(0.5, hypot(f.x - x, f.z - z))
            if d < f.radius { safe *= exp(-1.2 * (f.radius / d - 1)) }
        }
        return 1 - safe
    }

    var digest: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ v: UInt64) { h = (h ^ v) &* 0x0000_0100_0000_01B3 }
        for c in cells where c.stamp > 0 || c.strain > 0 {
            mix(UInt64(c.fill.bitPattern)); mix(UInt64(c.bond.bitPattern)); mix(UInt64(c.crack.bitPattern)); mix(UInt64(c.strain.bitPattern)); mix(UInt64(c.strength.bitPattern)); mix(UInt64(c.stamp))
        }
        for b in bodies { for v in [b.x, b.y, b.z, b.vx, b.vy, b.vz, b.qx, b.qy, b.qz, b.qw, b.wx, b.volume, b.sizeX] { mix(v.bitPattern) }; mix(UInt64(b.id)) }
        for t in tiles { for v in t.rubble { mix(v.bitPattern) }; for v in t.solid { mix(v.bitPattern) } }
        for d in drops { mix(d.volume.bitPattern); mix(UInt64(d.tick)) }
        for d in doors { mix(d.bar.bitPattern); for v in d.hinges { mix(v.bitPattern) }; mix(d.burst ? 1 : 0) }
        for q in queue[queueHead...] { mix(UInt64(q)) }
        mix(chance.state); mix(UInt64(clock)); mix(UInt64(nextEvent)); mix(UInt64(nextBody)); mix(asleep ? 1 : 0)
        return h
    }

    private struct Changes: Codable {
        var cells: Data
        var values: Data
        var stamps: Data
    }

    private static func pack<T>(_ v: [T]) -> Data { v.withUnsafeBytes { Data($0) } }

    private static func unpack<T>(_ d: Data, _ blank: T) -> [T]? {
        let wide = MemoryLayout<T>.stride
        guard d.count % wide == 0 else { return nil }
        var out = [T](repeating: blank, count: d.count / wide)
        _ = out.withUnsafeMutableBytes { d.copyBytes(to: $0) }
        return out
    }

    private struct Part: Codable {
        var id: Int
        var stamp: UInt32
        var dirty: Bool
        var hanging: [Int32]
        var tip: [Float]
        var tipRow: [Int32]
        var dug: [Float]
        var propped: [Bool]
        var opened: Bool
    }
    private struct SavedTile: Codable {
        var at: Int
        var ox: Int
        var oz: Int
        var stamp: UInt32
        var ground: Data?
        var rubble: Data
        var solid: Data
        var queued: Data
    }
    private struct State: Codable {
        var feet: [Feet]
        var changes: Changes
        var parts: [Part]
        var bodies: [Body]
        var doors: [Door]
        var events: [Event]
        var clock: Int
        var revision: UInt32
        var asleep: Bool
        var budget: Int
        var wetness: Double
        var tiles: [SavedTile]
        var queue: [Int32]
        var drops: [Drop]
        var lodgings: [Lodged]
        var flashes: [Flash]
        var chance: Chance
        var counters: [Int]
        var ledger: [Double]
        var fall: [Double]
    }

    func encode(to encoder: Encoder) throws {
        let touched = cells.indices.filter { cells[$0].stamp > 0 || cells[$0].strain > 0 }
        var values = [Float]()
        values.reserveCapacity(touched.count * 5)
        for i in touched { let c = cells[i]; values.append(c.fill); values.append(c.bond); values.append(c.crack); values.append(c.strength); values.append(c.strain) }
        let s = State(feet: structures.map { Feet(lift: $0.lift, steps: $0.steps) },
                      changes: Changes(cells: Masonry.pack(touched.map { Int32($0) }), values: Masonry.pack(values), stamps: Masonry.pack(touched.map { cells[$0].stamp })),
                      parts: structures.filter { $0.stamp > 0 || $0.dirty }.map { Part(id: $0.id, stamp: $0.stamp, dirty: $0.dirty, hanging: $0.hanging, tip: $0.tip, tipRow: $0.tipRow, dug: $0.dug, propped: $0.propped, opened: $0.opened) },
                      bodies: bodies, doors: doors, events: events, clock: clock, revision: revision, asleep: asleep, budget: debrisBudget, wetness: wetness, tiles: tiles.indices.filter { $0 >= early || tiles[$0].stamp > 0 }.map { i in
                          let t = tiles[i]
                          return SavedTile(at: i, ox: t.ox, oz: t.oz, stamp: t.stamp, ground: i < early ? nil : Masonry.pack(t.ground), rubble: Masonry.pack(t.rubble), solid: Masonry.pack(t.solid), queued: Data(t.queued.map { $0 ? 1 : 0 }))
                      },
                      queue: Array(queue[queueHead...]), drops: drops, lodgings: lodgings, flashes: flashes, chance: chance, counters: [nextBody, nextEvent],
                      ledger: [brought, airborne, carted, initial], fall: [fallEnergy, fallPoint.x, fallPoint.y, fallPoint.z, fallPoint.n, Double(fallPoint.s)])
        try s.encode(to: encoder)
    }

    init(from decoder: Decoder) throws {
        let s = try State(from: decoder)
        ground = decoder.userInfo[Masonry.groundKey] as? (Double, Double) -> Double ?? Site.height
        chance = s.chance
        tileMap = [Int32](repeating: -1, count: Masonry.tilesX * Masonry.tilesZ)
        let unsound = DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unsound masonry"))
        func demand(_ ok: Bool) throws {
            if !ok { throw unsound }
        }
        func fine(_ v: Double...) -> Bool { v.allSatisfy { abs($0) < 1e12 } }
        func whole(_ v: Float) -> Bool { v >= 0 && v <= 1 }
        if let base = decoder.userInfo[Masonry.baseKey] as? Masonry, base.revision == 0, s.feet == base.structures.map({ Feet(lift: $0.lift, steps: $0.steps) }) {
            structures = base.structures; cells = base.cells; doors = base.doors; tiles = base.tiles; tileMap = base.tileMap; early = base.early
        } else {
            build(nil)
            try demand(s.feet.count == structures.count && zip(s.feet, structures).allSatisfy { f, st in abs(f.lift) < 1e4 && f.steps.count == st.columns && f.steps.allSatisfy { $0 > -5000 && $0 < 5000 } })
            structures.removeAll()
            cells.removeAll()
            doors.removeAll()
            build(s.feet)
            prepare()
        }
        try demand(s.clock >= 0 && s.clock < 1 << 40 && s.revision < 1 << 31 && s.budget >= 0 && s.budget <= 10000 && abs(s.wetness) <= 1)
        try demand(s.counters.count == 2 && s.counters.allSatisfy { $0 >= 0 && $0 < 1 << 40 } && s.ledger.count == 4 && s.ledger.allSatisfy { fine($0) })
        try demand(s.fall.count == 6 && s.fall.allSatisfy { fine($0) } && s.fall[5] >= 0 && s.fall[5] < Double(structures.count))
        guard let touched = Masonry.unpack(s.changes.cells, Int32(0)), let values = Masonry.unpack(s.changes.values, Float(0)), let stamps = Masonry.unpack(s.changes.stamps, UInt32(0)) else { throw unsound }
        try demand(values.count == touched.count * 5 && stamps.count == touched.count && touched.allSatisfy { $0 >= 0 && Int($0) < cells.count })
        for k in touched.indices {
            let v = k * 5
            try demand(whole(values[v]) && whole(values[v + 1]) && whole(values[v + 2]) && whole(values[v + 3]) && values[v + 4] >= 0 && values[v + 4] < 1e6)
        }
        for p in s.parts {
            try demand(structures.indices.contains(p.id))
            let st = structures[p.id], n = st.columns
            try demand(p.tip.count == n && p.tipRow.count == n && p.dug.count == n && p.propped.count == n)
            try demand(p.tip.allSatisfy { $0 >= -1 && $0 <= 1 } && p.tipRow.allSatisfy { $0 >= 0 && $0 < st.rows } && p.dug.allSatisfy { $0 >= 0 && $0 < 1000 })
            try demand(p.hanging.allSatisfy { Int($0) >= st.first && Int($0) < st.first + st.count })
        }
        try demand(s.bodies.count <= 20000 && s.bodies.allSatisfy { b in
            [b.x, b.y, b.z, b.vx, b.vy, b.vz, b.wx, b.wy, b.wz].allSatisfy { abs($0) < 1e5 } && [b.qx, b.qy, b.qz, b.qw].allSatisfy { abs($0) <= 1.01 }
                && [b.sizeX, b.sizeY, b.sizeZ, b.volume].allSatisfy { $0 >= 0 && $0 < 1000 } && Material(rawValue: b.material) != nil && b.structure >= -1 && b.structure < structures.count
                && b.breaks >= 0 && b.breaks < 1000 && b.bounces >= 0 && b.bounces < 1 << 40
        })
        try demand(s.doors.count == doors.count && zip(s.doors, doors).allSatisfy { a, b in
            a.gate == b.gate && a.structure == b.structure && a.size == b.size && a.hinges.count == 4 && a.fallen.count == 2 && a.hinges.allSatisfy { $0 >= 0 && $0 <= 1 }
                && a.bar >= 0 && a.bar <= 1 && a.bend >= 0 && a.bend <= 1 && a.brace > 0 && a.brace < 1e6
        })
        try demand(s.events.allSatisfy { fine($0.x, $0.y, $0.z, $0.energy, $0.dust, $0.loudness) && $0.tick >= 0 && $0.tick <= s.clock && $0.structure >= -1 && $0.structure < structures.count })
        try demand(s.drops.allSatisfy { fine($0.x, $0.y, $0.z) && $0.volume >= 0 && $0.volume < 1e6 && $0.tick >= 0 && $0.tick < 1 << 41 })
        try demand(s.lodgings.allSatisfy { cells.indices.contains($0.cell) && $0.volume >= 0 && $0.volume < 1e6 })
        try demand(s.flashes.allSatisfy { fine($0.x, $0.y, $0.z, $0.energy) && $0.radius >= 0 && $0.radius < 1e4 && $0.tick >= 0 && $0.tick <= s.clock })
        for (k, i) in touched.enumerated() {
            let c = Int(i), v = k * 5
            cells[c].fill = values[v]; cells[c].bond = values[v + 1]; cells[c].crack = values[v + 2]; cells[c].strength = values[v + 3]; cells[c].strain = values[v + 4]
            cells[c].stamp = stamps[k]
        }
        for p in s.parts {
            structures[p.id].stamp = p.stamp; structures[p.id].dirty = p.dirty; structures[p.id].hanging = p.hanging
            structures[p.id].tip = p.tip; structures[p.id].tipRow = p.tipRow; structures[p.id].dug = p.dug; structures[p.id].propped = p.propped; structures[p.id].opened = p.opened
        }
        bodies = s.bodies; doors = s.doors; events = s.events; clock = s.clock; revision = s.revision; asleep = s.asleep
        debrisBudget = s.budget; wetness = s.wetness; queue = s.queue; drops = s.drops; lodgings = s.lodgings; flashes = s.flashes
        nextBody = s.counters[0]; nextEvent = s.counters[1]
        brought = s.ledger[0]; airborne = s.ledger[1]; carted = s.ledger[2]; initial = s.ledger[3]
        fallEnergy = s.fall[0]
        fallPoint = (s.fall[1], s.fall[2], s.fall[3], s.fall[4], Int(s.fall[5]))
        for t in s.tiles {
            try demand(t.ox >= 0 && t.oz >= 0 && t.ox & 15 == 0 && t.oz & 15 == 0 && t.ox >> 4 < Masonry.tilesX && t.oz >> 4 < Masonry.tilesZ && t.at >= 0 && t.at <= tiles.count)
            let key = (t.oz >> 4) * Masonry.tilesX + (t.ox >> 4)
            if t.at == tiles.count {
                try demand(tileMap[key] < 0)
                raise(key)
            }
            try demand(tiles[t.at].ox == t.ox && tiles[t.at].oz == t.oz)
            guard let rubble = Masonry.unpack(t.rubble, 0.0), let solid = Masonry.unpack(t.solid, 0.0), let ground = t.ground.map({ Masonry.unpack($0, 0.0) }) ?? tiles[t.at].ground else { throw unsound }
            try demand(rubble.count == 256 && solid.count == 256 && ground.count == 256 && t.queued.count == 256)
            try demand(ground.allSatisfy { abs($0) < 1e5 } && rubble.allSatisfy { $0 >= 0 && $0 < 1e5 } && solid.allSatisfy { $0 >= -1e9 && $0 < 1e5 })
            tiles[t.at].ground = ground; tiles[t.at].rubble = rubble; tiles[t.at].solid = solid; tiles[t.at].stamp = t.stamp
            tiles[t.at].queued = t.queued.map { $0 != 0 }
        }
        try demand(queue.allSatisfy { $0 >= 0 && Int($0) < tiles.count * 256 })
        for f in queue { tiles[Int(f) >> 8].queued[Int(f) & 255] = true }
    }
}
