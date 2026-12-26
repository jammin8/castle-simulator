import Foundation

struct Chart: Codable, Equatable, Sendable {
    typealias Spot = Site.Spot

    struct Note: Codable, Equatable, Sendable {
        fileprivate(set) var seenAt: Double
        fileprivate(set) var by: Int
        fileprivate(set) var close: Bool
        fileprivate(set) var told = false
        fileprivate(set) var measured = false
        fileprivate init(_ seenAt: Double, _ by: Int, _ close: Bool) { (self.seenAt, self.by, self.close, measured) = (seenAt, by, close, close) }
        fileprivate mutating func renew(_ other: Note) { let was = measured; self = other; measured = was || other.measured }
        fileprivate mutating func take(_ other: Note) {
            let was = measured || other.measured
            if other.seenAt > seenAt || other.seenAt == seenAt && other.close && !close { self = other; told = true }
            measured = was
        }
    }

    enum Look: Int, Codable, Sendable { case never, far, near }
    enum Through: Int, Codable, Sendable { case unknown, open, blocked }

    struct Area: Codable, Equatable, Sendable {
        let id: Int
        fileprivate(set) var note: Note
        fileprivate(set) var engines: Bool?
        fileprivate(set) var holder: Bool?
        fileprivate(set) var heldAt = -1.0
        fileprivate(set) var shut: Bool?
        fileprivate(set) var shutAt = -1.0
        fileprivate init(_ id: Int, _ note: Note) { (self.id, self.note) = (id, note) }
        var name: String { Terrain.areas[id].name }
        var at: Spot { Terrain.areas[id].at }
        var radius: Double? { note.measured ? Terrain.areas[id].radius : nil }
        var level: Int? { note.measured ? Terrain.levels[id] : nil }
        fileprivate mutating func take(_ o: Area) {
            note.take(o.note)
            engines = engines ?? o.engines
            if o.heldAt > heldAt { (holder, heldAt) = (o.holder, o.heldAt) }
            if o.shutAt > shutAt { (shut, shutAt) = (o.shut, o.shutAt) }
        }
    }

    struct Opening: Codable, Equatable, Sendable {
        let id: Int
        fileprivate(set) var note: Note
        fileprivate(set) var strength: Double?
        fileprivate(set) var open: Bool?
        fileprivate(set) var readAt = -1.0
        fileprivate(set) var sides: [Int] = []
        fileprivate init(_ id: Int, _ note: Note) { (self.id, self.note) = (id, note) }
        var name: String { Terrain.gates[id].name }
        var at: Spot { Terrain.gates[id].at }
        var out: Spot { Terrain.outs[id] }
        var width: Double? { note.measured ? Terrain.gates[id].width : nil }
        var level: Int? { note.measured ? Terrain.rings[id] : nil }
        var ramp: Bool? { note.measured ? Terrain.gates[id].kind == .ramp : nil }
        var small: Bool? { note.measured ? Terrain.small(id) : nil }
        fileprivate mutating func take(_ o: Opening) {
            note.take(o.note)
            if o.readAt > readAt { (strength, open, readAt) = (o.strength, o.open, o.readAt) }
        }
    }

    struct Stretch: Codable, Equatable, Sendable {
        let id: Int
        fileprivate(set) var note: Note
        fileprivate(set) var height: Double?
        fileprivate(set) var scalable: Bool?
        fileprivate(set) var thickness: Double?
        fileprivate(set) var strength: Double?
        fileprivate(set) var readAt = -1.0
        fileprivate init(_ id: Int, _ note: Note) { (self.id, self.note) = (id, note) }
        var wall: Int { Terrain.sections[id].wall }
        var at: Spot { Terrain.sections[id].at }
        var out: Spot { Terrain.faces[id] }
        var from: Spot? { height == nil ? nil : Terrain.ends[id].0 }
        var to: Spot? { height == nil ? nil : Terrain.ends[id].1 }
        var level: Int? { note.measured ? Terrain.sectionRings[id] : nil }
        fileprivate mutating func take(_ o: Stretch) {
            note.take(o.note)
            height = height ?? o.height
            scalable = scalable ?? o.scalable
            thickness = thickness ?? o.thickness
            if o.readAt > readAt { (strength, readAt) = (o.strength, o.readAt) }
        }
    }

    struct House: Codable, Equatable, Sendable {
        let id: Int
        fileprivate(set) var note: Note
        fileprivate(set) var holder: Bool?
        fileprivate(set) var fire: Double?
        fileprivate(set) var usable: Bool?
        fileprivate(set) var readAt = -1.0
        fileprivate init(_ id: Int, _ note: Note) { (self.id, self.note) = (id, note) }
        var name: String { Terrain.houses[id].name }
        var at: Spot { Terrain.houses[id].at }
        var radius: Double? { !note.measured ? nil : max(Terrain.houses[id].width, Terrain.houses[id].depth) / 2 }
        fileprivate mutating func take(_ o: House) {
            note.take(o.note)
            if o.readAt > readAt { (holder, fire, usable, readAt) = (o.holder, o.fire, o.usable, o.readAt) }
        }
    }

    struct Way: Equatable, Sendable {
        let id: Int
        let from: Int?
        let to: Int?
        let line: [Spot]
        let width: Double?
        let pace: Double?
        let opening: Int?
        let state: Through
        let share: Double?
    }

    struct Dead: Codable, Equatable, Sendable {
        let at: Spot
        let seenAt: Double
        let shut: Bool
        fileprivate init(_ at: Spot, _ seenAt: Double, _ shut: Bool) { (self.at, self.seenAt, self.shut) = (at, seenAt, shut) }
    }

    enum Sign: Int, Codable, Sendable { case men, many, gate, found }

    struct Signal: Codable, Equatable, Sendable {
        let sign: Sign
        let from: Spot
        let seenAt: Double
        fileprivate init(_ sign: Sign, _ from: Spot, _ seenAt: Double) { (self.sign, self.from, self.seenAt) = (sign, from, seenAt) }
    }

    struct Post: Codable, Equatable, Sendable {
        let person: Int
        let at: Spot
        fileprivate(set) var heardAt: Double
        fileprivate(set) var due: Double
        fileprivate init(_ person: Int, _ at: Spot, _ heardAt: Double, _ due: Double) { (self.person, self.at, self.heardAt, self.due) = (person, at, heardAt, due) }
    }

    struct Edge: Equatable, Sendable {
        let at: Spot
        let toward: Spot
        let trodden: Bool
        let size: Double
    }

    struct Trip: Codable, Equatable, Sendable {
        let points: [Spot]
        let seconds: Double
        let unknown: Double
        let edge: Spot?
        let openings: [Int]
    }

    static let despair = 900.0, fade = 600.0
    let attacker: Bool
    fileprivate(set) var time = 0.0
    fileprivate var near = Bits()
    fileprivate var far = Bits()
    fileprivate var held: [Area?]
    fileprivate var doors: [Opening?]
    fileprivate var walls: [Stretch?]
    fileprivate var roofs: [House?]
    fileprivate(set) var dead: [Dead] = []
    fileprivate(set) var signals: [Signal] = []
    fileprivate(set) var posts: [Post] = []
    fileprivate var looked = [Float](repeating: -1, count: Terrain.blocks)
    fileprivate(set) var stamp = 0

    fileprivate init(_ attacker: Bool) {
        self.attacker = attacker
        held = [Area?](repeating: nil, count: Terrain.areas.count)
        doors = [Opening?](repeating: nil, count: Terrain.gates.count)
        walls = [Stretch?](repeating: nil, count: Terrain.sections.count)
        roofs = [House?](repeating: nil, count: Terrain.houses.count)
    }

    var areas: [Area] { held.compactMap { $0 } }
    var openings: [Opening] {
        doors.compactMap { d in
            guard var d else { return nil }
            d.sides = d.note.measured ? Terrain.sides[d.id].filter { held[$0] != nil } : []
            return d
        }
    }
    var stretches: [Stretch] { walls.compactMap { $0 } }
    var houses: [House] { roofs.compactMap { $0 } }
    var ways: [Way] { Terrain.trails.indices.compactMap(way) }

    func area(_ id: Int) -> Area? { held.indices.contains(id) ? held[id] : nil }
    func stretch(_ id: Int) -> Stretch? { walls.indices.contains(id) ? walls[id] : nil }
    func house(_ id: Int) -> House? { roofs.indices.contains(id) ? roofs[id] : nil }
    func opening(_ id: Int) -> Opening? {
        guard doors.indices.contains(id), var d = doors[id] else { return nil }
        d.sides = d.note.measured ? Terrain.sides[id].filter { held[$0] != nil } : []
        return d
    }

    func look(_ p: Spot) -> Look { look(Terrain.cell(p.x, p.z)) }
    func seenAt(_ p: Spot) -> Double? {
        let t = looked[Int(Terrain.block[Terrain.cell(p.x, p.z)])]
        return t < 0 || look(p) == .never ? nil : Double(t)
    }
    func freshness(_ p: Spot) -> Double { seenAt(p).map { trust($0) } ?? 0 }
    func trust(_ at: Double) -> Double { at < 0 ? 0 : max(0, 1 - max(0, time - at) / Chart.fade) }
    func silent(_ post: Post) -> Bool { time > post.due }
    func height(_ p: Spot) -> Double? {
        let i = Terrain.cell(p.x, p.z)
        return look(i) == .never ? nil : Double(Terrain.map.ground[i])
    }
    func level(_ p: Spot) -> Int? {
        let i = Terrain.cell(p.x, p.z)
        return near[i] ? Int(Terrain.map.ring[i]) : nil
    }
    func footing(_ p: Spot) -> Bool? {
        let i = Terrain.cell(p.x, p.z)
        return near[i] ? free(i, []) && !Terrain.map.climb[i] : nil
    }
    func nearest(_ p: Spot) -> Area? {
        let here = level(p)
        var best: Area?, least = Double.infinity
        for case let a? in held where here == nil || a.level == nil || (a.level! > 0) == (here! > 0) {
            let d = hypot(a.at.x - p.x, a.at.z - p.z) - (a.radius ?? 0)
            if d < least { (best, least) = (a, d) }
        }
        return best
    }

    func way(_ id: Int) -> Way? {
        guard Terrain.trails.indices.contains(id) else { return nil }
        let t = Terrain.trails[id]
        var line: [Spot] = [], count = 0
        for k in t.cells.indices where far[t.cells[k]] { count += 1; line.append(t.spots[k]) }
        let share = Double(count) / Double(max(1, t.cells.count))
        guard count >= min(3, t.cells.count), share > 0.08 else { return nil }
        let a = far[t.cells.first!] ? held[t.from] : nil, b = far[t.cells.last!] ? held[t.to] : nil, door = t.gate.flatMap { doors[$0] }
        let stuck = a?.shut == true || b?.shut == true || dead.contains { d in d.shut && time - d.seenAt < Chart.despair && t.spots.contains { hypot($0.x - d.at.x, $0.z - d.at.z) < 4 } }
        let free = t.gate == nil || door?.open == true || !attacker && door != nil
        let close = t.cells.contains { near[$0] }
        return Way(id: id, from: a?.id, to: b?.id, line: line, width: close ? t.width : nil, pace: close ? t.pace : nil, opening: door?.id,
                   state: stuck ? .blocked : free && share > 0.95 && a != nil && b != nil ? .open : .unknown, share: a != nil && b != nil ? share : nil)
    }

    func edges() -> [Edge] {
        struct Heap { var n = 0, x = 0.0, z = 0.0, tx = 0.0, tz = 0.0, road = false, cells: [Int] = [] }
        let w = Terrain.columns, wide = w / 8 + 1
        var heaps = [Heap](repeating: Heap(), count: wide * (Terrain.rows / 8 + 1))
        for i in 0..<Terrain.count where far[i] && free(i, []) {
            let c = i % w, r = i / w
            guard c > 0, c < w - 1, r > 0, r < Terrain.rows - 1 else { continue }
            var tx = 0.0, tz = 0.0, open = false
            for (dc, dr) in Terrain.steps.prefix(4) where !far[i + dr * w + dc] { tx += Double(dc); tz += Double(dr); open = true }
            guard open else { continue }
            let k = (r / 8) * wide + c / 8, p = Terrain.spot(i)
            heaps[k].n += 1
            heaps[k].x += p.x
            heaps[k].z += p.z
            heaps[k].tx += tx
            heaps[k].tz += tz
            heaps[k].road = heaps[k].road || near[i] && Terrain.map.road[i]
            heaps[k].cells.append(i)
        }
        var out: [Edge] = []
        for h in heaps where h.n > 1 {
            let mid = Spot(h.x / Double(h.n), h.z / Double(h.n)), l = max(0.001, hypot(h.tx, h.tz))
            let at = h.cells.map(Terrain.spot).min { hypot($0.x - mid.x, $0.z - mid.z) < hypot($1.x - mid.x, $1.z - mid.z) }!
            out.append(Edge(at: at, toward: Spot(at.x + h.tx / l * 12, at.z + h.tz / l * 12), trodden: h.road, size: Double(h.n) * Terrain.step))
        }
        return out.sorted { ($0.trodden ? 1 : 0, $0.size, $0.at.x, $0.at.z) > ($1.trodden ? 1 : 0, $1.size, $1.at.x, $1.at.z) }
    }

    func trip(_ a: Spot, _ b: Spot, through: Set<Int> = []) -> Trip? {
        let search = Search(self, a, b, through)
        search.run(.max)
        return search.trip
    }

    fileprivate func look(_ i: Int) -> Look { near[i] ? .near : far[i] ? .far : .never }

    fileprivate func free(_ i: Int, _ through: Set<Int>) -> Bool {
        if !far[i] { return true }
        let code = Int(Terrain.map.code[i])
        if code == 0 { return true }
        if code >= Siege.Ground.sectionCode { return walls[code - Siege.Ground.sectionCode]?.strength.map { $0 <= 0 } ?? false }
        if code >= Siege.Ground.gateCode {
            let g = code - Siege.Ground.gateCode
            guard let d = doors[g] else { return false }
            return !attacker || d.open == true || through.contains(g)
        }
        return false
    }

    fileprivate mutating func change() { stamp += 1 }

    fileprivate mutating func merge(_ o: Chart) {
        if near.join(o.near) { change() }
        if far.join(o.far) { change() }
        for case let x? in o.held { take(x) }
        for case let x? in o.doors { take(x) }
        for case let x? in o.walls { take(x) }
        for case let x? in o.roofs { take(x) }
        for d in o.dead { take(d) }
        for k in looked.indices where o.looked[k] > looked[k] { looked[k] = o.looked[k] }
    }

    fileprivate mutating func take(_ o: Area) {
        if held[o.id] == nil { held[o.id] = o; held[o.id]!.note.told = true; change(); return }
        let was = held[o.id]!.shut
        held[o.id]!.take(o)
        if held[o.id]!.shut != was { change() }
    }
    fileprivate mutating func take(_ o: Opening) {
        if doors[o.id] == nil { doors[o.id] = o; doors[o.id]!.note.told = true; change(); return }
        let was = doors[o.id]!.open
        doors[o.id]!.take(o)
        if doors[o.id]!.open != was { change() }
    }
    fileprivate mutating func take(_ o: Stretch) {
        if walls[o.id] == nil { walls[o.id] = o; walls[o.id]!.note.told = true; change(); return }
        let was = walls[o.id]!.strength
        walls[o.id]!.take(o)
        if (walls[o.id]!.strength ?? 1 <= 0) != (was ?? 1 <= 0) { change() }
    }
    fileprivate mutating func take(_ o: House) {
        if roofs[o.id] == nil { roofs[o.id] = o; roofs[o.id]!.note.told = true } else { roofs[o.id]!.take(o) }
    }
    fileprivate mutating func take(_ o: Dead) {
        if let k = dead.firstIndex(where: { hypot($0.at.x - o.at.x, $0.at.z - o.at.z) < 4 }) {
            if o.seenAt > dead[k].seenAt { if o.shut != dead[k].shut { change() }; dead[k] = o }
            return
        }
        dead.append(o)
        if dead.count > 24 { dead.removeFirst() }
        change()
    }
}

struct Bits: Codable, Equatable, Sendable {
    fileprivate var words: [UInt64]
    fileprivate init() { words = [UInt64](repeating: 0, count: (Terrain.count + 63) / 64) }

    init(from decoder: Decoder) throws {
        let data = try decoder.singleValueContainer().decode(Data.self)
        words = [UInt64](repeating: 0, count: (Terrain.count + 63) / 64)
        guard data.count == words.count * 8 else { throw CocoaError(.coderReadCorrupt) }
        for (i, b) in data.enumerated() { words[i >> 3] |= UInt64(b) << UInt64(8 * (i & 7)) }
    }

    func encode(to encoder: Encoder) throws {
        var data = Data(capacity: words.count * 8)
        for w in words { for k in 0..<8 { data.append(UInt8(truncatingIfNeeded: w >> UInt64(8 * k))) } }
        var box = encoder.singleValueContainer()
        try box.encode(data)
    }

    @inline(__always) fileprivate subscript(_ i: Int) -> Bool { words[i >> 6] >> UInt64(i & 63) & 1 == 1 }

    fileprivate mutating func set(_ i: Int) { words[i >> 6] |= 1 << UInt64(i & 63) }

    fileprivate mutating func join(_ o: Bits) -> Bool {
        var new: UInt64 = 0
        for k in words.indices { new |= o.words[k] & ~words[k] }
        if new == 0 { return false }
        for k in words.indices { words[k] |= o.words[k] }
        return true
    }

    fileprivate func beyond(_ o: Bits) -> [UInt16] {
        var out: [UInt16] = []
        for k in words.indices {
            var w = words[k] & ~o.words[k]
            while w != 0 { out.append(UInt16(k * 64 + w.trailingZeroBitCount)); w &= w - 1 }
        }
        return out
    }

    fileprivate var count: Int { words.reduce(0) { $0 + $1.nonzeroBitCount } }
}

fileprivate enum Terrain {
    typealias Spot = Site.Spot
    static let areas = Site.zones, gates = Site.gates, sections = Siege.sections, houses = Site.buildings
    static let columns = Siege.Ground.columns, rows = Siege.Ground.rows, step = Siege.Ground.step
    static let count = columns * rows
    static let steps = Siege.Ground.steps
    static let wide = columns / 8 + 1, blocks = wide * (rows / 8 + 1)
    static let block: [UInt8] = (0..<count).map { UInt8($0 / columns / 8 * wide + $0 % columns / 8) }
    static let secret: Set<Int> = []
    static let levels = areas.map { Siege.ring($0.at) }
    static let outs = gates.map { Siege.outward(Siege.gateWall[$0.id]) }
    static let rings = gates.map { ring($0.ring) }
    static let faces = sections.map { Siege.outward($0.wall) }
    static let sectionRings = sections.map { ring(Site.walls[$0.wall].ring) }
    static let ends: [(Spot, Spot)] = sections.map { s in
        let w = Site.walls[s.wall], all = sections.filter { $0.wall == s.wall }.map(\.id), k = all.firstIndex(of: s.id)!
        func mid(_ o: Int) -> Spot { Spot((sections[o].at.x + s.at.x) / 2, (sections[o].at.z + s.at.z) / 2) }
        return (k == 0 ? w.from : mid(all[k - 1]), k == all.count - 1 ? w.to : mid(all[k + 1]))
    }
    static let sides: [[Int]] = gates.map { g in Array(Set(Site.paths.filter { $0.gate == g.id }.flatMap { [$0.from, $0.to] })).sorted() }

    static func ring(_ r: Site.Ring) -> Int { r == .outer ? 1 : r == .terrace ? 2 : 3 }
    static func small(_ g: Int) -> Bool { gates[g].kind == .postern || gates[g].kind == .watergate }
    static func cell(_ x: Double, _ z: Double) -> Int { Siege.Ground.cell(x, z) }
    static func spot(_ i: Int) -> Spot { Siege.Ground.spot(i) }

    struct Trail: Sendable { let from: Int, to: Int, gate: Int?, width: Double, pace: Double, cells: [Int], spots: [Spot] }

    static let trails: [Trail] = Site.paths.map { p in
        let line = Siege.line(p)
        var cells: [Int] = [], spots: [Spot] = []
        for (a, b) in zip(line, line.dropFirst()) {
            let d = hypot(b.x - a.x, b.z - a.z), n = max(1, Int(d / 3))
            for k in 0...n {
                let s = Spot(a.x + (b.x - a.x) * Double(k) / Double(n), a.z + (b.z - a.z) * Double(k) / Double(n)), i = cell(s.x, s.z)
                if cells.last != i { cells.append(i); spots.append(s) }
            }
        }
        return Trail(from: p.from, to: p.to, gate: p.gate, width: p.width, pace: p.pace, cells: cells, spots: spots)
    }

    static let map = Map()

    final class Map: Sendable {
        let code: [UInt8]
        let ground: [Float]
        let wall: [Float]
        let house: [Int8]
        let ring: [UInt8]
        let road: [Bool]
        let climb: [Bool]

        init() {
            let g = Siege.Ground.map
            code = g.code
            ground = g.height.map(Float.init)
            road = g.road
            climb = g.climb
            var wall = [Float](repeating: 0, count: Terrain.count), house = [Int8](repeating: -1, count: Terrain.count), ring = [UInt8](repeating: 0, count: Terrain.count)
            for i in 0..<Terrain.count {
                let p = Terrain.spot(i)
                ring[i] = UInt8(Siege.ring(p))
                if g.code[i] >= 2 {
                    let w = Site.walls.min { Site.distance(p, $0.from, $0.to) < Site.distance(p, $1.from, $1.to) }!
                    wall[i] = Float(w.height)
                }
                for b in Site.buildings {
                    let dx = p.x - b.at.x, dz = p.z - b.at.z, c = cos(b.heading), s = sin(b.heading)
                    if abs(dx * c - dz * s) <= b.width / 2 + 0.7, abs(dx * s + dz * c) <= b.depth / 2 + 0.7 { house[i] = Int8(b.id) }
                }
            }
            (self.wall, self.house, self.ring) = (wall, house, ring)
        }
    }
}

final class Search {
    private let chart: Chart
    private let goal: Site.Spot
    private let aim: Site.Spot
    private let through: Set<Int>
    private let even: Bool
    private let from: Int
    private let to: Int
    private var cost: [Double]
    private var came: [Int32]
    private var heap: [(f: Double, i: Int32)] = []
    private(set) var used = 0
    private(set) var over = false
    private(set) var trip: Chart.Trip?

    fileprivate init(_ chart: Chart, _ a: Site.Spot, _ b: Site.Spot, _ through: Set<Int>, even: Bool = false) {
        self.chart = chart
        self.through = through
        self.even = even
        aim = b
        let start = Terrain.cell(a.x, a.z), end = Terrain.cell(b.x, b.z)
        from = Siege.Ground.nearest(start) { chart.free($0, through) } ?? -1
        to = Siege.Ground.nearest(end) { chart.free($0, through) } ?? -1
        goal = to < 0 ? b : Terrain.spot(to)
        cost = [Double](repeating: .infinity, count: Terrain.count)
        came = [Int32](repeating: -1, count: Terrain.count)
        if from < 0 || to < 0 { over = true; return }
        cost[from] = 0
        push(0, from)
    }

    private func ahead(_ i: Int) -> Double { let p = Terrain.spot(i); return hypot(p.x - goal.x, p.z - goal.z) }

    static let guess = 0.3, trodden = 0.45, distant = 0.6

    fileprivate func pace(_ i: Int, _ j: Int, _ run: Double) -> Double {
        if !chart.far[j] { return chart.near[i] && Terrain.map.road[i] ? Search.trodden : Search.guess }
        if !chart.far[i] { return Siege.Ground.ease(j, 0) }
        let rise = Double(Terrain.map.ground[j] - Terrain.map.ground[i]) / run
        if !chart.near[j] { return Search.distant / (1 + min(0.7, max(0, rise)) * 1.4 + min(0.7, max(0, -rise)) * 0.5) }
        return Siege.Ground.ease(j, rise)
    }

    fileprivate func run(_ most: Int) {
        guard !over else { return }
        var left = most
        let w = Terrain.columns
        while left > 0 {
            guard !heap.isEmpty else { over = true; return }
            let f = heap[0].f, i = pop()
            if f > cost[i] + ahead(i) + 1e-6 { continue }
            left -= 1
            used += 1
            if i == to { finish(); return }
            let c = i % w, r = i / w
            for (dc, dr) in Terrain.steps {
                let nc = c + dc, nr = r + dr
                guard nc >= 0, nc < w, nr >= 0, nr < Terrain.rows else { continue }
                let j = nr * w + nc
                guard chart.free(j, through), !shut(j), !even || !chart.near[j] || !Terrain.map.climb[j] else { continue }
                if dc != 0, dr != 0, !chart.free(r * w + nc, through) || !chart.free(nr * w + c, through) { continue }
                let run = dc != 0 && dr != 0 ? Terrain.step * 1.41421356 : Terrain.step
                let g = cost[i] + run / pace(i, j, run)
                if g < cost[j] - 1e-9 {
                    cost[j] = g
                    came[j] = Int32(i)
                    push(g + ahead(j), j)
                }
            }
        }
    }

    private lazy var shuts: [Site.Spot] = chart.areas.filter { $0.shut == true }.map(\.at)
    private lazy var ends: [Site.Spot] = chart.dead.filter { $0.shut && chart.time - $0.seenAt < Chart.despair }.map(\.at)

    private func shut(_ j: Int) -> Bool {
        if shuts.isEmpty && ends.isEmpty { return false }
        let p = Terrain.spot(j)
        return shuts.contains { hypot($0.x - p.x, $0.z - p.z) < 8 } || ends.contains { hypot($0.x - p.x, $0.z - p.z) < 4 }
    }

    private func finish() {
        over = true
        var line = [to], i = to
        while i != from { i = Int(came[i]); line.append(i) }
        line.reverse()
        var unknown = 0.0, edge: Site.Spot?, doors: [Int] = [], out: [Site.Spot] = []
        for k in 1..<max(1, line.count) {
            let a = line[k - 1], b = line[k], p = Terrain.spot(a), q = Terrain.spot(b)
            if !chart.far[b] { unknown += hypot(q.x - p.x, q.z - p.z); if edge == nil { edge = p } }
            let code = Int(Terrain.map.code[b])
            if chart.far[b], code >= Siege.Ground.gateCode, code < Siege.Ground.sectionCode, !doors.contains(code - Siege.Ground.gateCode) { doors.append(code - Siege.Ground.gateCode) }
            if k < line.count - 1 {
                let n = Terrain.spot(line[k + 1])
                if abs((q.x - p.x) - (n.x - q.x)) < 0.01, abs((q.z - p.z) - (n.z - q.z)) < 0.01, edge != p { continue }
            }
            out.append(q)
        }
        if chart.free(Terrain.cell(aim.x, aim.z), through) { if out.isEmpty { out = [aim] } else { out[out.count - 1] = aim } }
        trip = Chart.Trip(points: out, seconds: cost[to] / 1.05, unknown: unknown, edge: edge, openings: doors)
    }

    private func push(_ f: Double, _ i: Int) {
        heap.append((f, Int32(i)))
        var k = heap.count - 1
        while k > 0 {
            let p = (k - 1) / 2
            guard heap[k].f < heap[p].f || (heap[k].f == heap[p].f && heap[k].i < heap[p].i) else { break }
            heap.swapAt(k, p)
            k = p
        }
    }

    private func pop() -> Int {
        let top = heap[0], last = heap.removeLast()
        if !heap.isEmpty {
            heap[0] = last
            var k = 0
            while true {
                var m = k
                for c in [2 * k + 1, 2 * k + 2] where c < heap.count && (heap[c].f < heap[m].f || (heap[c].f == heap[m].f && heap[c].i < heap[m].i)) { m = c }
                if m == k { break }
                heap.swapAt(k, m)
                k = m
            }
        }
        return Int(top.i)
    }
}

final class Knowledge: SiegeClock, SiegeKeeper, SiegeTwin {
    typealias Spot = Site.Spot

    struct Letter: Codable, Equatable {
        var arrives: Double
        var to: Int
        var near: [UInt16]
        var far: [UInt16]
        var areas: [Chart.Area]
        var openings: [Chart.Opening]
        var stretches: [Chart.Stretch]
        var houses: [Chart.House]
        var dead: [Chart.Dead]
        var looked: [Int: Float] = [:]
        var men: [Siege.Contact] = []
        var person: Int?
        var again = 0.0
        var empty: Bool { near.isEmpty && far.isEmpty && areas.isEmpty && openings.isEmpty && stretches.isEmpty && houses.isEmpty && dead.isEmpty && looked.isEmpty && men.isEmpty && person == nil }
    }

    struct Question: Codable, Equatable {
        var id: Int
        var from: Spot
        var to: Spot
        var through: Set<Int>
        var even = false
        var chart: Chart
        var used = 0
        var over = false
        var trip: Chart.Trip?
        var askedAt: Double
    }

    struct Scout: Codable, Equatable {
        var attacker: Bool
        var chart: Chart
        var base: Chart
        var men: [Int: Siege.Contact] = [:]
        var told: [Int: Siege.Contact] = [:]
        var post: Spot?
        var at: Spot
        var company: Int?
        var stand: Stand?
    }

    struct Stand: Codable, Equatable { var at: Spot; var eye: Double; var keen = 1.0; var veil = 1.0 }

    struct News: Equatable {
        var ground = 0.0
        var areas: [Int] = []
        var openings: [Int] = []
        var stretches: [Int] = []
        var men: [Siege.Contact] = []
        var empty: Bool { ground == 0 && areas.isEmpty && openings.isEmpty && stretches.isEmpty && men.isEmpty }
    }

    struct Route: Codable, Equatable { var ticket: Int; var goal: Spot; var even: Bool; var stamp: Int; var trip: Chart.Trip? }
    struct Man: Codable, Equatable { var chart: Chart; var company: Int; var stand: Stand? }

    struct State: Codable, Equatable {
        var mark = Site.mark
        var sides: [Chart]
        var companies: [Chart]
        var sent: [Chart]
        var waves: [Int]
        var mail: [Letter] = []
        var questions: [Question] = []
        var nextQuestion = 0
        var men: [Int: Man] = [:]
        var dice: Siege.Dice
        var begun = false
        var stood: [Spot]
        var routes: [Int: Route] = [:]
        var scouts: [Int: Scout] = [:]
        var foes: [[Siege.Contact]] = [[], []]
        var first: [Chart] = []
        var eyes: [Int: [Int]] = [:]
        var lines = [0, 0]
        var waiting: [Int] = []
        var turn = [-1, -1]
    }

    struct Rules {
        var voice = 25.0
        var wave = 45.0
        var rays = 96
        var moon = 0.55
        var secret = 6.0
        var small = 0.7
        var crowd = 64
        var camp = 60.0
        var ward = 15.0
        var nodes = 450
    }

    static let day = 260.0
    var rules = Rules()
    private var book: State
    var state: State {
        get { book }
        set { book = newValue; searches = [:]; key = []; fields = [] }
    }
    private(set) var refused = false
    private(set) var firstSeen: [String] = []
    private var searches: [Int: Search] = [:]
    private var top: [Float] = []
    private var full: [Float] = []
    private var loss: [Int16] = []
    private var losses: [Int16] = []
    private var doubts: [Bool] = []
    private var key: [Bool] = []

    init() { book = Knowledge.blank() }

    private static func blank() -> State {
        State(sides: [Chart(true), Chart(false)], companies: [], sent: [], waves: [], dice: Siege.Dice(seed: 1, stream: 153), stood: [])
    }

    func side(_ attacker: Bool) -> Chart { book.sides[attacker ? 0 : 1] }
    func company(_ id: Int) -> Chart { book.companies[id] }
    func man(_ person: Int) -> Chart? { book.men[person]?.chart }

    func restart() {
        book = Knowledge.blank()
        fields = []
        searches = [:]
        key = []
        refused = false
    }

    func save() -> Data? {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try? e.encode(book)
    }

    func resume(_ data: Data) {
        guard let s = try? PropertyListDecoder().decode(State.self, from: data), s.mark == Site.mark, s.sides.count == 2 else { refused = true; return }
        state = s
    }

    func twin() -> SiegeModule {
        let k = Knowledge()
        k.rules = rules
        k.book = book
        return k
    }

    var timed = false
    private(set) var spent = 0.0

    func advance(_ siege: Siege) {
        guard timed else { return work(siege) }
        let start = DispatchTime.now().uptimeNanoseconds
        work(siege)
        spent = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    private func work(_ siege: Siege) {
        let night = siege.night
        begin(siege)
        let now = siege.clock
        for k in 0..<2 { book.sides[k].time = now }
        if !book.mail.isEmpty { deliver(now) }
        let n = book.companies.count, every = Int(Siege.rate), beat = night.ticks % every
        let first = beat * n / every, last = (beat + 1) * n / every
        if first < last {
            refresh(siege)
            for i in first..<last { look(i, siege, night, now) }
        }
        if beat == 0 { for k in 0..<2 { book.lines[k] = max(book.lines[k], Knowledge.lost(book.sides[k])) } }
        gaze(siege)
        think()
    }

    private func turn(_ k: Int, _ ids: [Int]) -> Int? {
        guard let next = ids.filter({ $0 > book.turn[k] }).min() ?? ids.min() else { return nil }
        book.turn[k] = next
        return next
    }

    private func gaze(_ siege: Siege) {
        if !book.scouts.isEmpty, let p = turn(0, book.scouts.filter { $0.value.stand != nil }.map(\.key)), var x = book.scouts.removeValue(forKey: p), let at = x.stand {
            x.stand = nil
            gaze(p, &x.chart, &x.men, at, siege)
            x.at = at.at
            book.scouts[p] = x
        }
        if !book.men.isEmpty, let p = turn(1, book.men.filter { $0.value.stand != nil }.map(\.key)), var x = book.men.removeValue(forKey: p), let at = x.stand {
            var men: [Int: Siege.Contact] = [:]
            x.stand = nil
            gaze(p, &x.chart, &men, at, siege)
            book.men[p] = x
        }
    }

    func begin(_ siege: Siege) {
        guard !book.begun else { return }
        let night = siege.night, n = night.companies.count
        refresh(siege)
        book.dice = Siege.Dice(seed: siege.start.seed, stream: 153)
        var host = Chart(true), home = Chart(false)
        for p in [Spot(0, 90), Spot(0, 78), Spot(-16, 72), Spot(16, 72)] { daylight(&host, p, Siege.Ground.height(p.x, p.z) + 1.7) }
        for i in 0..<Terrain.count where Terrain.map.ring[i] > 0 || Terrain.map.code[i] >= 2 { home.near.set(i); home.far.set(i) }
        for a in Terrain.areas where a.inside { var x = Chart.Area(a.id, Chart.Note(0, -1, true)); x.engines = a.engines; x.holder = false; x.heldAt = 0; home.held[a.id] = x }
        for g in Terrain.gates { var x = Chart.Opening(g.id, Chart.Note(0, -1, true)); x.strength = 1; x.open = false; x.readAt = 0; home.doors[g.id] = x }
        for s in Terrain.sections {
            let w = Site.walls[s.wall]
            var x = Chart.Stretch(s.id, Chart.Note(0, -1, true))
            (x.height, x.scalable, x.thickness, x.strength, x.readAt) = (w.height, w.scalable, w.thickness, 1, 0)
            home.walls[s.id] = x
        }
        for s in Terrain.sections where Terrain.sectionRings[s.id] != 2 {
            let w = Site.walls[s.wall]
            daylight(&home, s.at, Siege.Ground.height(s.at.x, s.at.z) + w.height + 1.7)
        }
        book.sides = [host, home]
        book.first = [host, home]
        book.companies = night.companies.map { c in
            if siege.start.arrivals[c.id] != nil { return Chart(c.attacker) }
            return c.attacker ? host : home
        }
        book.sent = book.companies
        book.waiting = [Int](repeating: 0, count: n)
        book.waves = siege.units.map(\.wave)
        book.stood = [Spot](repeating: Spot(1e6, 1e6), count: n)
        book.begun = true
    }

    private func daylight(_ chart: inout Chart, _ p: Spot, _ eye: Double) {
        sweep(&chart, p.x, p.z, eye, Knowledge.day * 0.35, Knowledge.day, 720, 0)
        things(&chart, p.x, p.z, eye, Knowledge.day * 0.35, Knowledge.day, -1, 0, nil)
    }

    private func refresh(_ siege: Siege) {
        let night = siege.night
        let now = night.gates.map { $0 <= 0 } + night.sections.map { $0 <= 0 } + night.places.map(\.usable)
        if now == key { return }
        key = now
        let map = Terrain.map, gates = Terrain.gates.count, sections = Terrain.sections.count
        top = map.ground
        full = map.ground
        loss = [Int16](repeating: -1, count: Terrain.count)
        losses = now.indices.filter { $0 < gates + sections ? now[$0] : !now[$0] }.map { Int16($0) }
        for i in 0..<Terrain.count {
            let code = Int(map.code[i])
            if code >= 2, code < Siege.Ground.gateCode || code >= Siege.Ground.sectionCode || Terrain.gates[code - Siege.Ground.gateCode].kind != .ramp {
                full[i] += map.wall[i]
                if code >= Siege.Ground.sectionCode, night.sections[code - Siege.Ground.sectionCode] <= 0 { loss[i] = Int16(gates + code - Siege.Ground.sectionCode) }
                else if code >= Siege.Ground.gateCode, code < Siege.Ground.sectionCode, night.gates[code - Siege.Ground.gateCode] <= 0 { loss[i] = Int16(code - Siege.Ground.gateCode) }
                else { top[i] += map.wall[i] }
            }
            if map.house[i] >= 0 {
                let h = Int(map.house[i]), high = Float(Terrain.houses[h].height * 0.8)
                full[i] += high
                if night.places[h].usable { top[i] += high } else if loss[i] < 0 { loss[i] = Int16(gates + sections + h) }
            }
        }
    }

    private func doubted(_ c: Chart) -> [Bool] {
        let gates = Terrain.gates.count, sections = Terrain.sections.count
        var out = [Bool](repeating: false, count: gates + sections + Terrain.houses.count)
        for x in losses {
            let k = Int(x)
            out[k] = k < gates ? c.doors[k]?.open != true : k < gates + sections ? (c.walls[k - gates]?.strength ?? 1) > 0 : c.roofs[k - gates - sections]?.usable != false
        }
        return out.contains(true) ? out : []
    }

    private func reach(_ storm: Double) -> Double { max(26, 62 - 34 * min(1, 0.52 * storm) + 22 * (rules.moon - 0.55)) }

    private func look(_ i: Int, _ siege: Siege, _ night: Siege.Night, _ now: Double) {
        let u = siege.units[i], c = night.companies[i], side = c.attacker ? 0 : 1
        if u.wave != book.waves[i] {
            book.waves[i] = u.wave
            book.companies[i] = book.sides[side]
            book.sent[i] = book.sides[side]
            book.stood[i] = Spot(1e6, 1e6)
        }
        guard u.hp > 0, !c.gone, night.late[i] == nil else { return }
        let here = Spot(u.x, u.z), second = night.ticks / Int(Siege.rate)
        let eye = siege.feet(i) + 1.7 + (c.inside.map { Site.buildings[$0].height * 0.6 } ?? 0)
        let gain = 1 + min(0.7, max(-0.12, (eye - 1.7 - Double(Terrain.map.ground[Terrain.cell(u.x, u.z)])) * 0.016))
        let near = 0.84 * reach(night.storm) * gain * c.people.night * (1 - 0.7 * siege.smoke(here)), far = near * 2
        var chart = Chart(c.attacker)
        swap(&chart, &book.companies[i])
        chart.time = now
        doubts = doubted(chart)
        things(&chart, u.x, u.z, eye, near, far, i, now, siege, c.people.night)
        doubts = doubted(chart)
        let moved = hypot(here.x - book.stood[i].x, here.z - book.stood[i].z) > 1.5
        if moved || (second + i) % 4 == 0 {
            sweep(&chart, u.x, u.z, eye, near, far, rules.rays, Double((second * 5 + i) % 8) / 8)
            book.stood[i] = here
        }
        for d in chart.dead where d.shut && now - d.seenAt > 5 && hypot(d.at.x - u.x, d.at.z - u.z) < 2 { chart.take(Chart.Dead(d.at, now, false)) }
        for k in night.companies.indices where k != i && night.companies[k].attacker == c.attacker && siege.units[k].hp > 0 {
            let v = siege.units[k]
            if abs(v.x - u.x) < rules.voice, abs(v.z - u.z) < rules.voice, hypot(v.x - u.x, v.z - u.z) < rules.voice, book.companies[k].stamp != chart.stamp || (second + i) % 3 == 0 { chart.merge(book.companies[k]) }
        }
        swap(&chart, &book.companies[i])
        if (second + i) % max(1, Int(siege.tuning.reportEvery)) == 0, !c.routed { report(i, side, here, siege, now) }
    }

    private func sweep(_ chart: inout Chart, _ x: Double, _ z: Double, _ eye: Double, _ near: Double, _ far: Double, _ rays: Int, _ phase: Double) {
        let w = Terrain.columns, rows = Terrain.rows, ox = Float((x - Site.west) / Terrain.step + 0.5), oz = Float((z - Site.north) / Terrain.step + 0.5)
        let before = chart.far, own = Terrain.cell(x, z), e = Float(eye), last = Int(far / 1.5), close = Int(near / 1.5)
        for (dc, dr) in Terrain.steps + [(0, 0)] {
            let c = own % w + dc, r = own / w + dr
            if c >= 0, c < w, r >= 0, r < rows { chart.near.set(r * w + c); chart.far.set(r * w + c) }
        }
        let map = Terrain.map, now = Float(chart.time), block = Terrain.block, doubt = !doubts.isEmpty
        var looked = chart.looked
        looked[Int(block[own])] = now
        map.ground.withUnsafeBufferPointer { ground in
            top.withUnsafeBufferPointer { top in
                chart.near.words.withUnsafeMutableBufferPointer { a in
                    chart.far.words.withUnsafeMutableBufferPointer { b in
                        for k in 0..<rays {
                            let turn = (Double(k) + phase) / Double(rays) * 2 * .pi
                            let dx = Float(cos(turn)) * 0.5, dz = Float(sin(turn)) * 0.5
                            var most = -Float.infinity
                            var n = 1
                            while n <= last {
                                let u = ox + dx * Float(n), v = oz + dz * Float(n)
                                if u < 0 || v < 0 { break }
                                let c = Int(u), r = Int(v)
                                if c >= w || r >= rows { break }
                                let i = r * w + c, d = 1 / (Float(n) * 1.5), high = ((doubt && self.loss[i] >= 0 && self.doubts[Int(self.loss[i])] ? self.full[i] : top[i]) - e) * d
                                if max(high, (ground[i] + 0.4 - e) * d) >= most {
                                    let bit = UInt64(1) << UInt64(i & 63)
                                    b[i >> 6] |= bit
                                    if n <= close {
                                        a[i >> 6] |= bit
                                        if n & 3 == 0 { looked[Int(block[i])] = now }
                                    }
                                }
                                if high > most { most = high }
                                n += 1
                            }
                        }
                    }
                }
            }
        }
        chart.looked = looked
        if chart.far != before { chart.change() }
    }

    private func clear(_ x: Double, _ z: Double, _ eye: Double, _ p: Spot, _ high: Double, _ far: Double, _ skip: Double = 4) -> Bool {
        guard far > skip + 1.5 else { return true }
        let w = Terrain.columns, d = 1.5 / far, n = Int((far - skip) / 1.5)
        let slope = Float((high - eye) / far), e = Float(eye)
        let ox = Float((x - Site.west) / Terrain.step + 0.5), oz = Float((z - Site.north) / Terrain.step + 0.5)
        let dx = Float((p.x - x) / Terrain.step * d), dz = Float((p.z - z) / Terrain.step * d)
        let doubt = !doubts.isEmpty
        return top.withUnsafeBufferPointer { top in
            for k in stride(from: 1, through: n, by: 1) {
                let c = min(w - 1, max(0, Int(ox + dx * Float(k)))), r = min(Terrain.rows - 1, max(0, Int(oz + dz * Float(k))))
                let i = r * w + c, high = doubt && loss[i] >= 0 && doubts[Int(loss[i])] ? full[i] : top[i]
                if high - e > slope * Float(k) * 1.5 { return false }
            }
            return true
        }
    }

    private func things(_ chart: inout Chart, _ x: Double, _ z: Double, _ eye: Double, _ near: Double, _ far: Double, _ by: Int, _ now: Double, _ siege: Siege?, _ keen: Double = 1) {
        let night = siege?.night, ground = Terrain.map.ground, mine = Int(Terrain.map.ring[Terrain.cell(x, z)])
        func base(_ p: Spot) -> Double { Double(ground[Terrain.cell(p.x, p.z)]) }
        func faces(_ at: Spot, _ out: Spot, _ ring: Int) -> Bool { mine >= ring || (x - at.x) * out.x + (z - at.z) * out.z > 0 }
        func sure(_ p: Spot, _ d: Double) -> Bool {
            guard d <= near, let siege, let night else { return false }
            if d < 9 { return true }
            let t = siege.tuning, plain = t.sight * (1 - 0.6 * Siege.Ground.map.hide[Terrain.cell(p.x, p.z)]) * (1 - t.stormSight * night.storm)
            return d <= (plain + min(34, max(-10, (eye - base(p) - 1.7) * t.sightHeight))) * keen * (1 - 0.7 * siege.smoke(p))
        }
        for g in Terrain.gates {
            let d = hypot(g.at.x - x, g.at.z - z)
            guard d <= (Terrain.secret.contains(g.id) ? rules.secret : Terrain.small(g.id) ? min(far, near * rules.small) : far) else { continue }
            let high = base(g.at) + (g.kind == .ramp ? 1 : Site.walls[Siege.gateWall[g.id]].height * 0.7)
            guard faces(g.at, Terrain.outs[g.id], Terrain.rings[g.id]), clear(x, z, eye, g.at, high, d) else { continue }
            let note = Chart.Note(now, by, d <= near)
            if chart.doors[g.id] == nil { chart.doors[g.id] = Chart.Opening(g.id, note); chart.change() } else { chart.doors[g.id]!.note.renew(note) }
            guard let night, sure(g.at, d) else { continue }
            let true_ = night.gates[g.id], open = true_ <= 0
            if chart.doors[g.id]!.open != open { chart.change() }
            chart.doors[g.id]!.open = open
            chart.doors[g.id]!.strength = d < 20 ? true_ : open ? 0 : max(0.25, (true_ * 4).rounded() / 4)
            chart.doors[g.id]!.readAt = now
        }
        for s in Terrain.sections {
            let d = hypot(s.at.x - x, s.at.z - z)
            guard d <= far else { continue }
            let w = Site.walls[s.wall]
            guard faces(s.at, Terrain.faces[s.id], Terrain.sectionRings[s.id]), clear(x, z, eye, s.at, base(s.at) + w.height * 0.9, d) else { continue }
            let note = Chart.Note(now, by, d <= near)
            if chart.walls[s.id] == nil { chart.walls[s.id] = Chart.Stretch(s.id, note); chart.change() } else { chart.walls[s.id]!.note.renew(note) }
            guard d <= near else { continue }
            chart.walls[s.id]!.height = w.height
            chart.walls[s.id]!.scalable = w.scalable
            guard let night, sure(s.at, d) else { continue }
            let value = night.sections[s.id]
            if ((chart.walls[s.id]!.strength ?? 1) <= 0) != (value <= 0) { chart.change() }
            chart.walls[s.id]!.strength = d < 20 ? value : value <= 0 ? 0 : max(0.25, (value * 4).rounded() / 4)
            chart.walls[s.id]!.readAt = now
            if d < 15, value <= 0 || mine >= Terrain.sectionRings[s.id] { chart.walls[s.id]!.thickness = w.thickness }
        }
        for h in Terrain.houses {
            let d = hypot(h.at.x - x, h.at.z - z)
            guard d <= far, clear(x, z, eye, h.at, base(h.at) + h.height * 0.8, d, max(h.width, h.depth) / 2 + 3) else { continue }
            let note = Chart.Note(now, by, d <= near)
            if chart.roofs[h.id] == nil { chart.roofs[h.id] = Chart.House(h.id, note) } else { chart.roofs[h.id]!.note.renew(note) }
            guard let night else { continue }
            let p = night.places[h.id]
            if sure(h.at, d) { (chart.roofs[h.id]!.holder, chart.roofs[h.id]!.fire, chart.roofs[h.id]!.usable, chart.roofs[h.id]!.readAt) = (p.holder, p.fire, p.usable, now) }
            else if p.fire > 0.1 { (chart.roofs[h.id]!.fire, chart.roofs[h.id]!.readAt) = (p.fire, now) }
        }
        for a in Terrain.areas {
            guard chart.far[Terrain.cell(a.at.x, a.at.z)] else { continue }
            let d = hypot(a.at.x - x, a.at.z - z)
            if chart.held[a.id] == nil { chart.held[a.id] = Chart.Area(a.id, Chart.Note(now, by, d <= near)); chart.change() }
            guard d <= near, d < 5 || clear(x, z, eye, a.at, base(a.at) + 1.7, d, 2) else { continue }
            chart.held[a.id]!.note.renew(Chart.Note(now, by, true))
            chart.held[a.id]!.engines = a.engines
            guard let night, let siege, sure(a.at, d) else { continue }
            let shut = night.shut[a.id] != nil
            if (chart.held[a.id]!.shut ?? false) != shut { chart.change() }
            (chart.held[a.id]!.shut, chart.held[a.id]!.shutAt) = (shut, now)
            let met = d < a.radius + 4 || siege.units.contains { $0.attacker != chart.attacker && $0.hp > 0 && hypot($0.x - a.at.x, $0.z - a.at.z) < a.radius + 2 && (by < 1000 ? book.eyes[$0.id]?.contains(by) ?? false : hypot($0.x - x, $0.z - z) < near) }
            guard met else { continue }
            let c = night.control[a.id]
            (chart.held[a.id]!.holder, chart.held[a.id]!.heldAt) = (c >= 0.99 ? true : c <= -0.99 ? false : nil, now)
        }
    }

    private func letter(_ chart: Chart, beyond old: Chart, to: Int, _ arrives: Double) -> Letter {
        func new<T: Equatable>(_ a: [T?], _ b: [T?]) -> [T] { a.indices.compactMap { a[$0] != b[$0] ? a[$0] : nil } }
        return Letter(arrives: arrives, to: to, near: chart.near.beyond(old.near), far: chart.far.beyond(old.far), areas: new(chart.held, old.held), openings: new(chart.doors, old.doors),
                      stretches: new(chart.walls, old.walls), houses: new(chart.roofs, old.roofs), dead: chart.dead.filter { !old.dead.contains($0) },
                      looked: Dictionary(uniqueKeysWithValues: chart.looked.indices.filter { chart.looked[$0] > old.looked[$0] }.map { ($0, chart.looked[$0]) }))
    }

    private func report(_ i: Int, _ side: Int, _ here: Spot, _ siege: Siege, _ now: Double) {
        let late = travel(siege, here, side == 0), l = letter(book.companies[i], beyond: book.sent[i], to: -1 - side, now + late)
        guard !l.empty else { return }
        guard friendly(i, siege) else {
            book.waiting[i] = l.areas.count + l.openings.count + l.stretches.count + l.dead.count + l.far.count / 40
            return
        }
        book.waiting[i] = 0
        book.sent[i] = book.companies[i]
        if late > 5, book.dice.next() < siege.tuning.runnerLoss { return }
        book.mail.append(l)
    }

    func friendly(_ i: Int, _ siege: Siege) -> Bool {
        let side = book.companies[i].attacker, post = siege.post(side)
        func safe(_ k: Int) -> Bool {
            let p = Spot(siege.units[k].x, siege.units[k].z)
            if hypot(p.x - post.x, p.z - post.z) < rules.camp || !side && Siege.ring(p) > 0 { return true }
            return book.companies[k].held.contains { a in a.map { $0.holder == side && hypot($0.at.x - p.x, $0.at.z - p.z) < Terrain.areas[$0.id].radius + rules.ward } ?? false }
        }
        var line = [i], met: Set<Int> = [i], n = 0
        while n < line.count {
            let k = line[n]
            n += 1
            if safe(k) { return true }
            for j in siege.units.indices where !met.contains(j) && siege.units[j].attacker == side && siege.units[j].hp > 0 && siege.night.late[j] == nil && !siege.night.companies[j].routed && hypot(siege.units[j].x - siege.units[k].x, siege.units[j].z - siege.units[k].z) < rules.wave { met.insert(j); line.append(j) }
        }
        return false
    }

    private func travel(_ siege: Siege, _ to: Spot, _ attacker: Bool) -> Double {
        let t = siege.tuning, from = siege.post(attacker)
        var run = hypot(from.x - to.x, from.z - to.z)
        if run <= t.nearPost { return 0.5 }
        if attacker, Site.walls.prefix(6).contains(where: { Siege.crossing(from, to, $0.from, $0.to) != nil }), Siege.ring(to) == 0 { run *= 1.6 }
        run += abs(Siege.Ground.height(to.x, to.z) - Siege.Ground.height(from.x, from.z)) * 2
        if Siege.Ground.map.climb[Siege.Ground.cell(to.x, to.z)] || abs(to.x) > 110 { run *= t.signalClimb }
        return t.signalBase + run / t.signalSpeed * t.nightDelay * (1 + 0.3 * siege.night.storm)
    }

    private func deliver(_ now: Double) {
        guard book.mail.contains(where: { $0.arrives <= now }) else { return }
        for l in book.mail where l.arrives <= now {
            if l.to < 0 {
                let side = -1 - l.to
                Knowledge.read(l, &book.sides[side])
                hear(l.men, side)
                if let who = l.person { heard(who, side, now, l.again) }
            } else { Knowledge.read(l, &book.companies[l.to]) }
        }
        book.mail.removeAll { $0.arrives <= now }
    }

    private static func read(_ l: Letter, _ c: inout Chart) {
        if !l.far.isEmpty || !l.near.isEmpty { c.change() }
        for i in l.near { c.near.set(Int(i)) }
        for i in l.far { c.far.set(Int(i)) }
        for x in l.areas { c.take(x) }
        for x in l.openings { c.take(x) }
        for x in l.stretches { c.take(x) }
        for x in l.houses { c.take(x) }
        for x in l.dead { c.take(x) }
        for (k, t) in l.looked where t > c.looked[k] { c.looked[k] = t }
    }

    func spotted(_ foe: Int, by: [Int]) { book.eyes[foe] = by.isEmpty ? nil : by }
    func eyes(on foe: Int) -> [Int] { book.eyes[foe] ?? [] }
    func line(_ attacker: Bool) -> Int { book.lines[attacker ? 0 : 1] }

    private static func lost(_ c: Chart) -> Int {
        func held(_ z: Int) -> Bool { c.held[z]?.holder == true }
        func open(_ g: Int) -> Bool { c.doors[g]?.open == true }
        if held(18), open(8) || open(9) { return 4 }
        if held(14) || held(15) || held(18) { return 3 }
        if held(11) || held(12) || held(13) || held(16) { return 2 }
        if (5...10).contains(where: held) || c.doors.prefix(6).contains(where: { ($0?.strength ?? 1) < 0.6 }) || c.walls.prefix(13).contains(where: { ($0?.strength ?? 1) < 0.6 }) { return 1 }
        return 0
    }

    func known(_ attacker: Bool) -> Siege.Known {
        let c = book.sides[attacker ? 0 : 1]
        var k = Siege.Known()
        for case let d? in c.doors { k.gates[d.id] = d.strength ?? 1 }
        for case let w? in c.walls { k.sections[w.id] = w.strength ?? 1 }
        for case let a? in c.held where a.heldAt >= 0 { (k.control[a.id], k.seenAt[a.id]) = (a.holder.map { $0 ? 1 : -1 } ?? 0, a.heldAt) }
        for case let h? in c.roofs where h.readAt >= 0 { (k.places[h.id].holder, k.places[h.id].fire, k.places[h.id].standing) = (h.holder, h.fire ?? 0, h.usable == false ? 0 : 1) }
        return k
    }

    func brief(_ companies: [Int], from attacker: Bool, arrives: Double) {
        guard book.begun else { return }
        for i in companies where book.companies.indices.contains(i) {
            let l = letter(book.sides[attacker ? 0 : 1], beyond: book.companies[i], to: i, arrives)
            if !l.empty { book.mail.append(l) }
        }
    }

    func tried(_ company: Int, opening: Int, open: Bool) {
        guard book.companies.indices.contains(company), Terrain.gates.indices.contains(opening) else { return }
        let now = book.companies[company].time, note = Chart.Note(now, company, true)
        var d = book.companies[company].doors[opening] ?? Chart.Opening(opening, note)
        if d.open != open { book.companies[company].change() }
        d.note.renew(note)
        (d.open, d.readAt) = (open, now)
        d.strength = open ? 0 : max(0.05, d.strength ?? 1)
        book.companies[company].doors[opening] = d
    }

    func deadEnd(_ company: Int, at: Spot) {
        guard book.companies.indices.contains(company) else { return }
        book.companies[company].take(Chart.Dead(at, book.companies[company].time, true))
    }

    func ask(_ company: Int, to: Spot, from: Spot, through: Set<Int> = [], even: Bool = false) -> Int {
        let id = book.nextQuestion
        book.nextQuestion += 1
        let chart = book.companies[company]
        book.questions.append(Question(id: id, from: from, to: to, through: through, even: even, chart: chart, askedAt: chart.time))
        return id
    }

    enum Answer: Equatable { case waiting, none, way(Chart.Trip) }

    func answer(_ ticket: Int) -> Answer {
        guard let k = book.questions.firstIndex(where: { $0.id == ticket }) else { return .none }
        guard book.questions[k].over else { return .waiting }
        let trip = book.questions[k].trip
        book.questions.remove(at: k)
        return trip.map(Answer.way) ?? .none
    }

    func drop(_ ticket: Int) {
        book.questions.removeAll { $0.id == ticket }
        searches[ticket] = nil
    }

    func route(_ i: Int, from: Spot, to: Spot, even: Bool, fresh: Bool) -> Answer {
        if let r = book.routes[i], !fresh, r.trip == nil, r.even == even, hypot(r.goal.x - to.x, r.goal.z - to.z) < 3 {
            let a = answer(r.ticket)
            switch a {
            case .waiting: break
            case .none: book.routes[i] = nil
            case .way(let t): book.routes[i]!.trip = t
            }
            return a
        }
        if let r = book.routes[i], r.trip == nil { drop(r.ticket) }
        book.routes[i] = Route(ticket: ask(i, to: to, from: from, even: even), goal: to, even: even, stamp: book.companies[i].stamp)
        return .waiting
    }

    func asking(_ i: Int) -> Bool { book.routes[i].map { $0.trip == nil } ?? false }

    func stale(_ i: Int, _ path: [Spot], from: Spot) -> Bool {
        guard let r = book.routes[i], r.trip != nil, r.stamp != book.companies[i].stamp else { return false }
        book.routes[i]!.stamp = book.companies[i].stamp
        if r.trip!.unknown > 0 { return true }
        var last = from
        for p in path {
            let n = max(1, Int(hypot(p.x - last.x, p.z - last.z) / 2))
            for k in 0...n where !book.companies[i].free(Terrain.cell(last.x + (p.x - last.x) * Double(k) / Double(n), last.z + (p.z - last.z) * Double(k) / Double(n)), []) { return true }
            last = p
        }
        return false
    }

    func sure(_ i: Int, _ at: Spot) -> Bool { book.companies[i].near[Terrain.cell(at.x, at.z)] }

    func free(_ i: Int, _ cell: Int, _ attacker: Bool) -> Bool {
        let code = Int(Terrain.map.code[cell])
        if attacker != book.companies[i].attacker, code >= Siege.Ground.gateCode, code < Siege.Ground.sectionCode { return !attacker || book.companies[i].doors[code - Siege.Ground.gateCode]?.open == true }
        return book.companies[i].free(cell, [])
    }

    func seen(_ i: Int, _ cell: Int) -> Bool { book.companies[i].far[cell] }

    func label(_ i: Int, _ cell: Int) -> Int32 {
        if fields.count != book.companies.count { fields = [Field](repeating: Field(), count: book.companies.count) }
        if fields[i].stamp != book.companies[i].stamp || fields[i].label.isEmpty { fields[i] = Knowledge.field(book.companies[i]) }
        return fields[i].label[cell]
    }

    private struct Field { var stamp = -1; var label: [Int32] = [] }
    private var fields: [Field] = []

    private static func field(_ c: Chart) -> Field {
        let w = Terrain.columns, map = Terrain.map
        var gate = [Bool](repeating: false, count: Terrain.gates.count), hole = [Bool](repeating: false, count: Terrain.sections.count)
        for g in c.doors { if let g, g.open == true { gate[g.id] = true } }
        for x in c.walls { if let x, (x.strength ?? 1) <= 0 { hole[x.id] = true } }
        let shuts = c.held.compactMap { $0?.shut == true ? $0!.at : nil }
        var label = [Int32](repeating: 0, count: Terrain.count), up: [Int32] = [0]
        func root(_ a: Int32) -> Int32 {
            var a = a
            while up[Int(a)] != a { up[Int(a)] = up[Int(up[Int(a)])]; a = up[Int(a)] }
            return a
        }
        for i in 0..<Terrain.count {
            if c.far[i] {
                let code = Int(map.code[i])
                if code != 0 {
                    if code >= Siege.Ground.sectionCode { if !hole[code - Siege.Ground.sectionCode] { continue } } else if code >= Siege.Ground.gateCode { if !gate[code - Siege.Ground.gateCode] { continue } } else { continue }
                } else if !shuts.isEmpty {
                    let p = Terrain.spot(i)
                    if shuts.contains(where: { hypot($0.x - p.x, $0.z - p.z) < 8 }) { continue }
                }
            }
            let a = i % w > 0 ? label[i - 1] : 0, b = i >= w ? label[i - w] : 0
            if a == 0 && b == 0 { up.append(Int32(up.count)); label[i] = Int32(up.count - 1) } else if a == 0 || b == 0 || a == b { label[i] = max(a, b) } else {
                let x = root(a), y = root(b)
                up[Int(max(x, y))] = min(x, y)
                label[i] = min(x, y)
            }
        }
        for k in up.indices { up[k] = root(Int32(k)) }
        for i in label.indices where label[i] != 0 { label[i] = up[Int(label[i])] }
        return Field(stamp: c.stamp, label: label)
    }

    private func think() {
        var left = rules.nodes
        for k in book.questions.indices where !book.questions[k].over {
            guard left > 0 else { break }
            let q = book.questions[k]
            let s = searches[q.id] ?? {
                let s = Search(q.chart, q.from, q.to, q.through, even: q.even)
                if q.used > 0 { s.run(q.used) }
                searches[q.id] = s
                return s
            }()
            let was = s.used
            s.run(left)
            left -= max(1, s.used - was)
            book.questions[k].used = s.used
            if s.over {
                book.questions[k].over = true
                book.questions[k].trip = s.trip
                searches[q.id] = nil
            }
        }
        if book.questions.count > 48 { book.questions.removeAll { q in q.over && q.id < book.nextQuestion - 96 && !book.routes.values.contains { $0.ticket == q.id } } }
    }

    func depart(_ people: [Int], from attacker: Bool, at: Spot) {
        for p in people where book.scouts[p] == nil && book.scouts.count < 64 {
            let table = book.sides[attacker ? 0 : 1]
            book.scouts[p] = Scout(attacker: attacker, chart: table, base: table, at: at)
        }
    }

    func leave(_ person: Int, from company: Int, at: Spot, men: [Siege.Contact] = []) {
        guard book.scouts[person] == nil, book.scouts.count < 64, book.companies.indices.contains(company) else { return }
        let c = book.companies[company]
        book.scouts[person] = Scout(attacker: c.attacker, chart: c, base: book.sent[company], men: Dictionary(men.map { ($0.id, $0) }) { a, _ in a }, at: at, company: company)
        book.waiting[company] = 0
    }

    func tell(_ person: Int, _ company: Int) {
        guard let s = book.scouts[person], book.companies.indices.contains(company), book.companies[company].attacker == s.attacker else { return }
        book.companies[company].merge(s.chart)
    }

    func waiting(_ company: Int) -> Int { book.scouts.values.contains { $0.company == company } ? 0 : book.waiting[company] }

    func scout(_ person: Int) -> Chart? { book.scouts[person]?.chart }
    func sighted(_ person: Int) -> [Siege.Contact] { book.scouts[person].map { $0.men.values.sorted { $0.id < $1.id } } ?? [] }

    func watch(_ person: Int, at: Spot, eye: Double, keen: Double = 1, veil: Double = 1) { book.scouts[person]?.stand = Stand(at: at, eye: eye, keen: keen, veil: veil) }

    private func gaze(_ person: Int, _ chart: inout Chart, _ men: inout [Int: Siege.Contact], _ stand: Stand, _ siege: Siege) {
        let at = stand.at, eye = stand.eye, keen = stand.keen, veil = stand.veil
        let now = siege.clock, gain = 1 + min(0.7, max(-0.12, (eye - 1.7 - Double(Terrain.map.ground[Terrain.cell(at.x, at.z)])) * 0.016))
        let near = max(6, 0.84 * reach(siege.night.storm) * gain * keen * veil * (1 - 0.7 * siege.smoke(at)))
        refresh(siege)
        chart.time = now
        doubts = doubted(chart)
        things(&chart, at.x, at.z, eye, near, near * 2, 1000 + person, now, siege, keen * veil)
        doubts = doubted(chart)
        sweep(&chart, at.x, at.z, eye, near, near * 2, 64, Double((Int(now) * 5 + person) % 8) / 8)
        for u in siege.units where u.attacker != chart.attacker && u.hp > 0 && siege.night.late[u.id] == nil {
            let c = siege.night.companies[u.id], d = hypot(u.x - at.x, u.z - at.z)
            let bright = siege.night.wings[c.wing].intent.torches == .dark ? 0.75 : 1.3
            guard d < 9 || d <= near * bright * (c.inside == nil ? 1 : 0.4), clear(at.x, at.z, eye, Spot(u.x, u.z), siege.feet(u.id) + 1.7, d, 1.5) else { continue }
            men[u.id] = Siege.Contact(id: u.id, kind: u.kind, x: u.x, z: u.z, strength: max(0.25, (u.hp * 4).rounded() / 4), seenAt: now, wave: u.wave, perched: c.perch != nil, scouts: true)
        }
        men = men.filter { now - $0.value.seenAt < siege.tuning.forget * 4 }
    }

    func meet(_ a: Int, _ b: Int) {
        guard a != b, var x = book.scouts[a], var y = book.scouts[b], x.attacker == y.attacker else { return }
        x.chart.merge(y.chart)
        y.chart.merge(x.chart)
        x.men.merge(y.men) { $0.seenAt >= $1.seenAt ? $0 : $1 }
        y.men = x.men
        (book.scouts[a], book.scouts[b]) = (x, y)
    }

    func fallen(_ person: Int) { book.scouts[person] = nil }

    private func bag(_ s: Scout, _ arrives: Double) -> Letter {
        var l = letter(s.chart, beyond: s.base, to: s.attacker ? -1 : -2, arrives)
        l.men = s.men.filter { s.told[$0.key] != $0.value }.values.sorted { $0.id < $1.id }
        return l
    }

    func deliver(_ people: [Int], at now: Double) -> News {
        var news = News()
        for p in people {
            guard let s = book.scouts.removeValue(forKey: p) else { continue }
            let side = s.attacker ? 0 : 1, l = bag(s, now), was = book.sides[side]
            Knowledge.read(l, &book.sides[side])
            hear(l.men, side)
            if let c = s.company { book.sent[c].merge(s.chart) }
            book.sides[side].posts.removeAll { $0.person == p }
            news.ground += Double(book.sides[side].far.count - was.far.count) * Terrain.step * Terrain.step
            news.areas += l.areas.map(\.id).filter { was.held[$0] == nil }
            news.openings += l.openings.filter { was.doors[$0.id]?.open != $0.open || was.doors[$0.id] == nil }.map(\.id)
            news.stretches += l.stretches.filter { was.walls[$0.id]?.strength != $0.strength || was.walls[$0.id] == nil }.map(\.id)
            for m in l.men where !news.men.contains(where: { $0.id == m.id && $0.seenAt >= m.seenAt }) { news.men.removeAll { $0.id == m.id }; news.men.append(m) }
        }
        return news
    }

    func post(_ person: Int, at: Spot, now: Double, due: Double) {
        guard let s = book.scouts[person] else { return }
        book.scouts[person]!.post = at
        book.sides[s.attacker ? 0 : 1].posts.removeAll { $0.person == person }
        book.sides[s.attacker ? 0 : 1].posts.append(Chart.Post(person, at, now, due))
    }

    func runner(from person: Int, arrives: Double, again: Double) -> Int? {
        guard let s = book.scouts[person] else { return nil }
        var l = bag(s, arrives)
        (l.person, l.again) = (person, again)
        book.scouts[person]!.base = s.chart
        book.scouts[person]!.told = s.men
        book.mail.append(l)
        return book.mail.count
    }

    func runnerLost(from person: Int) {
        if let k = book.mail.lastIndex(where: { $0.person == person }) { book.mail.remove(at: k) }
    }

    func signal(_ sign: Chart.Sign, from person: Int, at now: Double) {
        guard let s = book.scouts[person] else { return }
        let side = s.attacker ? 0 : 1
        book.sides[side].signals.append(Chart.Signal(sign, s.post ?? s.at, now))
        if book.sides[side].signals.count > 12 { book.sides[side].signals.removeFirst() }
    }

    func signals(_ attacker: Bool) -> [Chart.Signal] { side(attacker).signals }

    func tableLost(_ attacker: Bool) {
        let side = attacker ? 0 : 1
        guard book.first.count == 2 else { return }
        var blank = book.first[side]
        blank.time = book.sides[side].time
        blank.stamp = book.sides[side].stamp + 1
        book.sides[side] = blank
        for i in book.companies.indices where book.companies[i].attacker == attacker { book.sent[i] = book.first[side] }
        book.foes[side] = []
    }

    func contacts(_ attacker: Bool) -> [Siege.Contact] {
        let side = attacker ? 0 : 1, out = book.foes[side]
        if !out.isEmpty { book.foes[side] = [] }
        return out
    }

    private func hear(_ men: [Siege.Contact], _ side: Int) {
        for m in men {
            if let k = book.foes[side].firstIndex(where: { $0.id == m.id }) { if m.seenAt > book.foes[side][k].seenAt { book.foes[side][k] = m } } else { book.foes[side].append(m) }
        }
    }

    private func heard(_ person: Int, _ side: Int, _ now: Double, _ again: Double) {
        guard let k = book.sides[side].posts.firstIndex(where: { $0.person == person }) else { return }
        (book.sides[side].posts[k].heardAt, book.sides[side].posts[k].due) = (now, now + again)
    }

    func alone(_ person: Int, of company: Int, at: Spot, eye: Double) {
        guard book.companies.indices.contains(company), book.men[person] != nil || book.men.count < rules.crowd else { return }
        var m = book.men[person] ?? Man(chart: book.companies[company], company: company)
        m.stand = Stand(at: at, eye: eye)
        book.men[person] = m
    }

    func rejoin(_ person: Int, _ company: Int) {
        guard let m = book.men.removeValue(forKey: person), book.companies.indices.contains(company) else { return }
        book.companies[company].merge(m.chart)
    }

    func known(_ chart: Chart) -> (near: Double, far: Double) { (Double(chart.near.count) / Double(Terrain.count), Double(chart.far.count) / Double(Terrain.count)) }
}
