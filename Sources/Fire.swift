import Foundation

private let boltzmann = 5.67e-11
private let kelvin = 273.15
private let steamHeat = 2600.0
private let airHeat = 1.2

private func limit(_ x: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, x)) }

private func pack<T>(_ values: UnsafeBufferPointer<T>) -> Data { Data(buffer: values) }

private func unpack<T>(_ data: Data, _ blank: T) -> [T] {
    var out = [T](repeating: blank, count: data.count / MemoryLayout<T>.stride)
    _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    return out
}

final class Fire: Codable {
    typealias Wind = (Float, Float, Float) -> SIMD2<Float>
    typealias Point = SIMD3<Double>

    enum Part: Int, Codable, CaseIterable { case post, wall, floor, rafter, roof, contents, ground, crown }

    enum Stuff: Int, Codable, CaseIterable { case board, log, oak, shingle, thatch, hay, canvas, pitch, grass, foliage, bark, goods }

    enum Kind: Codable, Equatable {
        case building(Int), gate(Int)
        case tower, ram, thrower, mantlet, ladder, wagon, tent, hay, pitch, grass, palisade, tree, warden
        case stakes, barricade, hedge, gabion, shoring
    }

    enum Stage: Int, Codable { case cold, kindling, growing, full, decaying, embers, spent }

    struct Fuel {
        var ignition: Double
        var inertia: Double
        var density: Double
        var porous: Double
        var feedback: Double
        var creep: Double
        var damp: Double
        var heat: Double
        var uptake: Double
        var soot: Double
        var haze: Double
        var layer: Double
        var film: Double
        var soak: Double
        var glow: Double
        var brand: Double
        var catches: Double
        var moisture: Double
    }

    static let fuels: [Fuel] = [
        Fuel(ignition: 350, inertia: 0.30, density: 450, porous: 1.0, feedback: 25, creep: 0.0040, damp: 0.6, heat: 13900, uptake: 1.8, soot: 0.015, haze: 0.010, layer: 1.5, film: 0.3, soak: 0.10, glow: 2400, brand: 0.010, catches: 0.004, moisture: 0.14),
        Fuel(ignition: 360, inertia: 0.38, density: 480, porous: 1.0, feedback: 25, creep: 0.0028, damp: 0.6, heat: 13900, uptake: 1.8, soot: 0.015, haze: 0.012, layer: 1.8, film: 0.3, soak: 0.08, glow: 6000, brand: 0.004, catches: 0.002, moisture: 0.17),
        Fuel(ignition: 370, inertia: 0.50, density: 690, porous: 1.0, feedback: 25, creep: 0.0025, damp: 0.6, heat: 13900, uptake: 1.8, soot: 0.015, haze: 0.012, layer: 2.0, film: 0.3, soak: 0.05, glow: 7000, brand: 0.003, catches: 0.001, moisture: 0.17),
        Fuel(ignition: 345, inertia: 0.25, density: 400, porous: 1.2, feedback: 27, creep: 0.0050, damp: 0.5, heat: 13900, uptake: 1.8, soot: 0.015, haze: 0.012, layer: 1.2, film: 0.4, soak: 0.20, glow: 1800, brand: 0.030, catches: 0.010, moisture: 0.15),
        Fuel(ignition: 300, inertia: 0.10, density: 100, porous: 2.2, feedback: 34, creep: 0.0100, damp: 0.32, heat: 13500, uptake: 1.6, soot: 0.012, haze: 0.020, layer: 1.2, film: 1.2, soak: 0.60, glow: 1500, brand: 0.060, catches: 0.050, moisture: 0.13),
        Fuel(ignition: 280, inertia: 0.08, density: 70, porous: 2.6, feedback: 35, creep: 0.0130, damp: 0.32, heat: 13500, uptake: 1.6, soot: 0.012, haze: 0.025, layer: 1.0, film: 1.0, soak: 0.60, glow: 9000, brand: 0.015, catches: 0.080, moisture: 0.14),
        Fuel(ignition: 330, inertia: 0.05, density: 500, porous: 1.4, feedback: 28, creep: 0.0350, damp: 0.35, heat: 14500, uptake: 1.7, soot: 0.015, haze: 0.012, layer: 0.4, film: 0.3, soak: 0.30, glow: 200, brand: 0.030, catches: 0.020, moisture: 0.09),
        Fuel(ignition: 250, inertia: 0.40, density: 1050, porous: 4.4, feedback: 45, creep: 0.0500, damp: 9, heat: 38000, uptake: 0.8, soot: 0.070, haze: 0.010, layer: 1.0, film: 0.1, soak: 0, glow: 200, brand: 0, catches: 0.050, moisture: 0),
        Fuel(ignition: 290, inertia: 0.04, density: 5, porous: 3.0, feedback: 34, creep: 0.0200, damp: 0.24, heat: 13500, uptake: 1.6, soot: 0.010, haze: 0.020, layer: 0.3, film: 0.3, soak: 0.60, glow: 60, brand: 0.004, catches: 0.060, moisture: 0.18),
        Fuel(ignition: 320, inertia: 0.10, density: 3, porous: 2.6, feedback: 36, creep: 0.0300, damp: 0.95, heat: 14800, uptake: 1.7, soot: 0.020, haze: 0.030, layer: 0.6, film: 0.5, soak: 0.02, glow: 90, brand: 0.050, catches: 0.003, moisture: 0.95),
        Fuel(ignition: 370, inertia: 0.45, density: 550, porous: 1.0, feedback: 23, creep: 0.0025, damp: 0.7, heat: 13900, uptake: 1.8, soot: 0.015, haze: 0.020, layer: 2.0, film: 0.4, soak: 0.05, glow: 7000, brand: 0.004, catches: 0.001, moisture: 0.55),
        Fuel(ignition: 330, inertia: 0.22, density: 300, porous: 1.7, feedback: 30, creep: 0.0070, damp: 0.5, heat: 13900, uptake: 1.7, soot: 0.018, haze: 0.012, layer: 1.2, film: 0.4, soak: 0.20, glow: 3600, brand: 0.008, catches: 0.015, moisture: 0.12),
    ]

    struct Sky: Codable, Equatable {
        var rain = 0.0
        var temperature = 7.0
        var damp = 0.25
        var lapse = 0.01

        static let downpour = 15.0
        init(rain: Double = 0, temperature: Double = 7, damp: Double = 0.25, lapse: Double = 0.01) {
            self.rain = rain
            self.temperature = temperature
            self.damp = damp
            self.lapse = lapse
        }
    }

    struct Cell {
        var structure = 0
        var part = Part.wall
        var stuff = Stuff.board
        var rests = -1
        var fallen = false
        var open = false
        var u = 0.0
        var v = 0.0
        var y = 0.0
        var nu = 0.0
        var nv = 0.0
        var size = 1.0
        var area = 1.0
        var sky = 0.0
        var inside = 0.0
        var section = 0.0
        var load = 0.0
        var fuel = 1.0
        var virgin = 1.0
        var char = 0.0
        var film = 0.0
        var skin = 0.0
        var core = 0.0
        var warmth = 7.0
        var glow = 7.0
        var lit = 0.0
        var depth = 0.0
        var flux = 0.0
        var creep = 0.0
        var strength = 1.0
        var heat = 0.0
        var flame = 0.0
        var spread = 0.0
        var x = 0.0
        var z = 0.0
        var h = 0.0

        var temperature: Double { max(warmth, lit > 0 ? glow : warmth) }
        var charred: Double { limit(1 - virgin / max(fuel, 1e-9), 0, 1) }
        var moisture: Double { (core + skin + film) / max(virgin, 1e-6) }
        var burning: Bool { heat > 0.5 }

        fileprivate static let width = 36
        fileprivate var numbers: [Double] {
            [Double(structure), Double(part.rawValue), Double(stuff.rawValue), Double(rests), fallen ? 1 : 0, open ? 1 : 0,
             u, v, y, nu, nv, size, area, sky, inside, section, load, fuel, virgin, char, film, skin, core, warmth, glow, lit,
             depth, flux, creep, strength, heat, flame, spread, x, z, h]
        }
        fileprivate init() {}
        fileprivate init(_ n: ArraySlice<Double>) {
            var i = n.startIndex
            func next() -> Double { defer { i += 1 }; return n[i] }
            structure = Int(next())
            part = Part(rawValue: Int(next())) ?? .wall
            stuff = Stuff(rawValue: Int(next())) ?? .board
            rests = Int(next())
            fallen = next() > 0.5
            open = next() > 0.5
            u = next(); v = next(); y = next(); nu = next(); nv = next(); size = next(); area = next(); sky = next(); inside = next()
            section = next(); load = next(); fuel = next(); virgin = next(); char = next(); film = next(); skin = next(); core = next()
            warmth = next(); glow = next(); lit = next(); depth = next(); flux = next(); creep = next(); strength = next()
            heat = next(); flame = next(); spread = next(); x = next(); z = next(); h = next()
        }
    }

    struct Structure: Codable, Equatable {
        var id = 0
        var kind = Kind.hay
        var x = 0.0
        var y = 0.0
        var z = 0.0
        var heading = 0.0
        var width = 1.0
        var depth = 1.0
        var height = 1.0
        var first = 0
        var count = 0
        var gone = false
        var roomy = false
        var vent = 0.0
        var lining = 1.0
        var hole = 0.0
        var roofed = 0.0
        var roofLeft = 1.0
        var gas = 7.0
        var air = 1.0
        var murk = 0.0
        var heat = 0.0
        var outer = 0.0
        var flame = 0.0
        var spread = 0.0
        var peak = 0.0
        var top = 0.0
        var blow = SIMD2<Double>(0, 0)
        var stage = Stage.cold
        var awake = false
        var flashed = false
        var opened = false
        var collapsed = false
        var postsDown = false
        var startedAt = -1.0
        var steady: Bool { stage == .full || stage == .decaying || stage == .embers }
    }

    struct Event: Codable, Equatable {
        enum Kind: Int, Codable {
            case ignited, flashover, wallBurnedThrough, roofOpened, roofPieceFell, roofCollapsed, wallFell, postFell, frameFell
            case spotFire, flamesOut, spent, torchDied
        }
        var time: Double
        var kind: Kind
        var structure: Int
        var cell: Int
        var x: Double
        var y: Double
        var z: Double
        var mass: Double
    }

    struct Torch: Codable, Equatable {
        var cell: Int
        var warmth: Double
        var left: Double
        var water: Double
    }

    struct Brand: Codable, Equatable {
        var from: Point
        var to: Point
        var born: Double
        var lands: Double
        var hot: Bool
    }

    struct Breath: Codable, Equatable {
        var id: Int
        var from: Point
        var direction: Point
        var heat: Double
        var reach: Double
        var spread: Double
        var left: Double
        var trail: [Point]?
    }

    struct Ledger: Codable, Equatable {
        var fuel = 0.0
        var volatile = 0.0
        var charBurned = 0.0
        var ash = 0.0
        var chemical = 0.0
        var released = 0.0
        var unburned = 0.0
        var radiated = 0.0
        var convected = 0.0
        var breath = 0.0
        var water = 0.0
        var evaporated = 0.0
        var removed = 0.0
        var removedWater = 0.0
        var emitted = SIMD4<Double>(repeating: 0)
        var blown = SIMD4<Double>(repeating: 0)
        var settled = SIMD4<Double>(repeating: 0)
    }

    struct Reading: Equatable {
        var smoke = 0.0
        var extinction = 0.0
        var visibility = 1000.0
        var choke = 0.0
        var temperature = 7.0
        var radiant = 0.0
        var indoors: Int?
    }

    struct Flame {
        var cell: Int
        var structure: Int
        var base: Point
        var tip: Point
        var width: Double
        var height: Double
        var heat: Double
        var colour: Double
        var flicker: Double
    }

    struct Light {
        var position: Point
        var radiant: Double
        var lumens: Double
        var colour: Double
        var flicker: Double
        var radius: Double
        var structure: Int
    }

    private struct Link {
        var to: Int32
        var cross: Bool
        var gap: Float
        var dx: Float
        var dy: Float
        var dz: Float
        var far: Float
    }

    static let tick = 0.5
    static let radiantShare = 0.3
    static let volatileShare = 0.8
    static let ashShare = 0.02
    static let charHeat = 32000.0

    private(set) var time = 0.0
    private(set) var cells = [Cell]()
    private(set) var structures = [Structure]()
    private(set) var torches = [Torch]()
    private(set) var brands = [Brand]()
    private(set) var breaths = [Breath]()
    private(set) var ledger = Ledger()
    private(set) var sparks = 0.0
    private var events = [Event]()
    var sky = Sky()
    var wind: Wind = { Air.shared.wind(x: $0, y: $1, z: $2) }
    let smoke: Smoke

    private var random: UInt64
    private var steps = 0
    private var spare = 0.0
    private var serial = 0
    private var links = [Link]()
    private var starts = [Int]()
    private var stale = true
    private var incoming = [Double]()

    init(seed: UInt64, buildings: [Site.Building] = Site.buildings) {
        random = seed &+ 0x9E37_79B9_7F4A_7C15
        smoke = Smoke()
        for b in buildings { build(b) }
    }

    init(copying other: Fire, wind: @escaping Wind) {
        time = other.time
        cells = other.cells
        structures = other.structures
        torches = other.torches
        brands = other.brands
        breaths = other.breaths
        ledger = other.ledger
        sparks = other.sparks
        events = other.events
        sky = other.sky
        self.wind = wind
        smoke = Smoke(copying: other.smoke)
        random = other.random
        steps = other.steps
        spare = other.spare
        serial = other.serial
        links = other.links
        starts = other.starts
        stale = other.stale
        incoming = other.incoming
    }

    private enum Key: String, CodingKey {
        case time, cells, structures, torches, brands, breaths, ledger, sparks, events, sky, smoke, random, steps, spare, serial
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        time = try box.decode(Double.self, forKey: .time)
        let flat = unpack(try box.decode(Data.self, forKey: .cells), 0.0)
        let wide = Cell.width
        func demand(_ ok: Bool) throws {
            if !ok { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unsound fire")) }
        }
        try demand(flat.count % wide == 0 && flat.allSatisfy { abs($0) < 1e12 })
        cells = stride(from: 0, to: flat.count, by: wide).map { Cell(flat[$0..<($0 + wide)]) }
        structures = try box.decode([Structure].self, forKey: .structures)
        torches = try box.decode([Torch].self, forKey: .torches)
        brands = try box.decode([Brand].self, forKey: .brands)
        breaths = try box.decode([Breath].self, forKey: .breaths)
        ledger = try box.decode(Ledger.self, forKey: .ledger)
        sparks = try box.decode(Double.self, forKey: .sparks)
        events = try box.decode([Event].self, forKey: .events)
        sky = try box.decode(Sky.self, forKey: .sky)
        smoke = try box.decode(Smoke.self, forKey: .smoke)
        random = try box.decode(UInt64.self, forKey: .random)
        steps = try box.decode(Int.self, forKey: .steps)
        spare = try box.decode(Double.self, forKey: .spare)
        serial = try box.decode(Int.self, forKey: .serial)
        var next = 0
        for (i, s) in structures.enumerated() {
            try demand(s.id == i && s.first == next && s.count >= 0 && s.count <= cells.count - next)
            for c in s.first..<(s.first + s.count) { try demand(cells[c].structure == i && cells[c].rests >= -1 && cells[c].rests < cells.count) }
            next += s.count
        }
        try demand(next == cells.count && torches.allSatisfy { cells.indices.contains($0.cell) })
        try demand(breaths.allSatisfy { $0.spread > 0 && $0.reach > 0 && ($0.trail?.count ?? 2) == 2 })
        func fine(_ limit: Double, _ values: Double...) -> Bool { values.allSatisfy { abs($0) <= limit } }
        for s in structures {
            try demand(fine(1e4, s.x, s.y, s.z, s.heading, s.width, s.depth, s.height, s.gas, s.blow.x, s.blow.y) && s.width > 0 && s.depth > 0 && s.height > 0)
            try demand(fine(1e7, s.top, s.vent, s.lining, s.hole, s.roofed, s.roofLeft, s.air, s.murk, s.heat, s.outer, s.flame, s.spread, s.peak) && s.startedAt >= -1 && s.startedAt <= time)
        }
        for b in brands { try demand(fine(1e4, b.from.x, b.from.y, b.from.z, b.to.x, b.to.y, b.to.z) && fine(1e9, b.born, b.lands)) }
        for b in breaths { try demand(([b.from, b.direction] + (b.trail ?? [])).allSatisfy { fine(1e4, $0.x, $0.y, $0.z) } && fine(1e5, b.heat, b.left) && b.reach <= 1e3 && b.spread <= 10) }
        for t in torches { try demand(fine(1e6, t.warmth, t.left, t.water)) }
        try demand(brands.count <= 1 << 16 && torches.count <= 1 << 16 && breaths.count <= 1 << 10 && events.count <= 512 && fine(1e7, sparks))
        try demand(fine(1e3, sky.rain, sky.temperature, sky.damp, sky.lapse) && sky.rain >= 0 && time < 1e9)
        try demand(steps >= 0 && steps < 1 << 40 && spare >= 0 && spare < 1 && time >= 0 && serial >= 0 && serial < 1 << 40)
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(time, forKey: .time)
        try box.encode(cells.flatMap(\.numbers).withUnsafeBufferPointer(pack), forKey: .cells)
        try box.encode(structures, forKey: .structures)
        try box.encode(torches, forKey: .torches)
        try box.encode(brands, forKey: .brands)
        try box.encode(breaths, forKey: .breaths)
        try box.encode(ledger, forKey: .ledger)
        try box.encode(sparks, forKey: .sparks)
        try box.encode(events, forKey: .events)
        try box.encode(sky, forKey: .sky)
        try box.encode(smoke, forKey: .smoke)
        try box.encode(random, forKey: .random)
        try box.encode(steps, forKey: .steps)
        try box.encode(spare, forKey: .spare)
        try box.encode(serial, forKey: .serial)
    }

    private func roll() -> Double {
        random = random &+ 0x9E37_79B9_7F4A_7C15
        var z = random
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
    }

    var asleep: Bool { smoke.empty && torches.isEmpty && brands.isEmpty && breaths.isEmpty && !structures.contains { $0.awake } }
    var burning: Bool { structures.contains { $0.heat > 1 } }

    func advance(_ seconds: Double) {
        guard seconds > 0, seconds.isFinite else { return }
        spare += seconds
        while spare >= Fire.tick - 1e-9 {
            spare -= Fire.tick
            step()
        }
    }

    func step() {
        steps += 1
        time += Fire.tick
        if asleep {
            if steps % 20 == 0 && sky.rain > 0 { for s in structures.indices where !structures[s].gone { weather(s, 10) } }
            return
        }
        let quick = !torches.isEmpty || !breaths.isEmpty || structures.contains { $0.awake && !$0.steady }
        if steps % 2 == 0 {
            if quick || steps % 4 == 0 { couple(quick ? 1 : 2) }
        } else {
            smoke.step(1, sky, wind, &ledger)
        }
        breathe()
        kindle()
        for s in structures.indices where !structures[s].gone {
            if structures[s].awake {
                if breaths.isEmpty && structures[s].steady {
                    if steps % 2 == 0 { burn(s, 2 * Fire.tick) }
                } else {
                    burn(s, Fire.tick)
                }
            } else if steps % 20 == 0 && sky.rain > 0 { weather(s, 10) }
        }
        for i in breaths.indices {
            breaths[i].left -= Fire.tick
            breaths[i].trail = [breaths[i].from, breaths[i].direction]
        }
        breaths.removeAll { $0.left < 1e-9 }
        land()
    }

    func drain() -> [Event] {
        defer { events.removeAll(keepingCapacity: true) }
        return events
    }

    private func note(_ kind: Event.Kind, _ i: Int, _ mass: Double = 0) {
        let c = cells[i]
        events.append(Event(time: time, kind: kind, structure: c.structure, cell: i, x: c.x, y: c.h, z: c.z, mass: mass))
        if events.count > 512 { events.removeFirst(events.count - 512) }
    }
}

extension Fire {
    private func build(_ b: Site.Building) {
        var s = Structure()
        s.kind = .building(b.id)
        s.x = b.at.x
        s.z = b.at.z
        s.y = Smoke.terrain(b.at.x, b.at.z)
        s.heading = b.heading
        s.width = b.width
        s.depth = b.depth
        s.height = b.height
        s.roomy = true
        var made = [Cell]()
        let barn = b.fabric == .plank
        let logs = b.fabric == .log
        let bare = b.fabric == .stone
        let eaves = b.height * (barn ? 0.5 : bare ? 0.75 : 0.6)
        let bays = max(2, Int((b.width / 4.5).rounded()))
        let ends = max(1, Int((b.depth / 4.5).rounded()))
        let bay = b.width / Double(bays)
        let end = b.depth / Double(ends)
        s.vent = barn ? 26 : logs ? 3.2 : bare ? 2.2 : 4
        let base = made.count
        for i in 0..<bays {
            let u = (Double(i) + 0.5) * bay - b.width / 2
            for side in [-1.0, 1.0] {
                let slope = hypot(b.depth / 2, b.height - eaves)
                for row in 0..<2 {
                    let t = row == 0 ? 0.25 : 0.75
                    let v = side * b.depth / 2 * (1 - t)
                    let y = eaves + (b.height - eaves) * t
                    let face = bay * slope / 2
                    var rafter = Fire.timber(.rafter, .board, volume: face * 0.018, area: face * 0.75, section: barn ? 100 : logs ? 130 : 110)
                    rafter.u = u
                    rafter.v = v
                    rafter.y = y - 0.3
                    rafter.inside = 1
                    rafter.size = 1.3
                    rafter.load = 0.3
                    made.append(rafter)
                    let stuff: Stuff = b.thatched ? .thatch : .shingle
                    var roof = Fire.piece(.roof, stuff, mass: face * (b.thatched ? 32 : 15), area: face * 2)
                    roof.u = u
                    roof.v = v
                    roof.y = y
                    roof.nv = side * 0.7
                    roof.inside = 0.5
                    roof.size = sqrt(face) / 2
                    roof.sky = face * 0.8
                    roof.rests = base + made.count - 1
                    made.append(roof)
                    s.roofed += face
                }
            }
        }
        if !bare {
            for i in 0..<(2 * bays + 2 * ends) {
                let long = i < 2 * bays
                let side = i % 2 == 0 ? -1.0 : 1.0
                let j = Double((long ? i : i - 2 * bays) / 2)
                let u = long ? (j + 0.5) * bay - b.width / 2 : side * b.width / 2
                let v = long ? side * b.depth / 2 : (j + 0.5) * end - b.depth / 2
                let run = long ? bay : end
                for tier in 0..<2 {
                    if b.fabric == .stoneAndTimber && tier == 0 { continue }
                    let face = run * eaves / 2
                    var wall = logs
                        ? Fire.timber(.wall, .log, volume: face * 0.2, area: face * 2, section: 220)
                        : Fire.timber(.wall, .board, volume: face * (barn ? 0.028 : 0.05), area: face * 2, section: barn ? 28 : 60)
                    wall.u = u
                    wall.v = v
                    wall.y = eaves * (tier == 0 ? 0.25 : 0.75)
                    wall.nu = long ? 0 : side
                    wall.nv = long ? side : 0
                    wall.inside = 0.5
                    wall.size = sqrt(face) / 2
                    wall.sky = face * 0.12
                    wall.load = logs ? 0.3 : 0.12
                    made.append(wall)
                }
            }
        }
        if !logs && !bare {
            for i in 0...bays {
                for side in [-1.0, 1.0] {
                    let thick = barn ? 0.23 : 0.2
                    var post = Fire.timber(.post, .oak, volume: thick * thick * eaves * 1.5, area: thick * 4 * eaves * 1.3, section: thick * 1000)
                    post.u = Double(i) * bay - b.width / 2
                    post.v = side * b.depth * (barn ? 0.42 : 0.4)
                    post.y = eaves / 2
                    post.inside = 1
                    post.size = 0.8
                    post.load = 0.25
                    made.append(post)
                }
            }
        }
        for i in 0..<bays {
            let u = (Double(i) + 0.5) * bay - b.width / 2
            let face = bay * b.depth
            if !barn && !bare {
                var floor = Fire.timber(.floor, .board, volume: face * 0.045, area: face * 1.6, section: 45)
                floor.u = u
                floor.y = b.height > 6 ? eaves * 0.55 : 0.3
                floor.inside = 1
                floor.size = sqrt(face) / 2
                floor.load = 0.3
                floor.sky = face
                made.append(floor)
            }
            for side in [-1.0, 1.0] {
                var load = Fire.piece(.contents, barn ? .hay : bare ? .hay : .goods, mass: face / 2 * 52 * b.fuel, area: face / 2 * (barn ? 1.3 : 1.5) * (0.4 + 0.6 * b.fuel))
                load.u = u
                load.v = side * b.depth * 0.24
                load.y = barn ? 1.3 : 0.7
                load.inside = 1
                load.size = sqrt(face / 2) / 2
                load.sky = face / 2
                made.append(load)
            }
        }
        s.lining = 2 * (b.width + b.depth) * eaves + 2 * b.width * b.depth
        place(&s, made)
    }

    private static func piece(_ part: Part, _ stuff: Stuff, mass: Double, area: Double) -> Cell {
        var c = Cell()
        c.part = part
        c.stuff = stuff
        c.fuel = mass
        c.virgin = mass
        c.area = area
        let f = fuels[stuff.rawValue]
        let layer = min(mass, area * f.layer)
        c.skin = layer * f.moisture
        c.core = (mass - layer) * f.moisture
        return c
    }

    private static func timber(_ part: Part, _ stuff: Stuff, volume: Double, area: Double, section: Double) -> Cell {
        var c = piece(part, stuff, mass: volume * fuels[stuff.rawValue].density, area: area)
        c.section = section
        return c
    }

    private func place(_ s: inout Structure, _ made: [Cell]) {
        s.id = structures.count
        s.first = cells.count
        s.count = made.count
        s.gas = sky.temperature
        for var c in made {
            c.structure = s.id
            if c.rests >= 0 { c.rests += s.first }
            c.warmth = sky.temperature
            c.glow = sky.temperature
            ledger.fuel += c.fuel
            ledger.water += c.skin + c.core + c.film
            Fire.locate(&c, s)
            cells.append(c)
        }
        structures.append(s)
        stale = true
    }

    private static func locate(_ c: inout Cell, _ s: Structure) {
        c.x = s.x + c.u * cos(s.heading) + c.v * sin(s.heading)
        c.z = s.z - c.u * sin(s.heading) + c.v * cos(s.heading)
        c.h = s.y + c.y
    }

    @discardableResult
    func add(_ kind: Kind, x: Double, z: Double, y: Double? = nil, heading: Double = 0, size: Double = 1, moisture: Double? = nil) -> Int {
        if case .building(let id) = kind {
            if let b = Site.buildings.first(where: { $0.id == id }) { build(b) }
            return structures.count - 1
        }
        var s = Structure()
        s.kind = kind
        s.x = x
        s.z = z
        s.y = y ?? Smoke.terrain(x, z)
        s.heading = heading
        var made = [Cell]()
        func beam(_ part: Part, _ stuff: Stuff, _ u: Double, _ y: Double, _ v: Double, _ mass: Double, _ area: Double, _ section: Double, _ size: Double, _ load: Double = 0.3, _ sky: Double = 0.3) {
            var c = Fire.piece(part, stuff, mass: mass, area: area)
            c.u = u
            c.v = v
            c.y = y
            c.section = section
            c.size = size
            c.load = load
            c.sky = sky
            made.append(c)
        }
        switch kind {
        case .building: break
        case .gate:
            s.width = 6.4 * size
            s.depth = 0.4
            s.height = 5
            for side in [-1.0, 1.0] { for tier in 0..<2 {
                beam(.wall, .oak, side * s.width / 4, 1.25 + 2.5 * Double(tier), 0, s.width / 2 * 2.5 * 0.14 * 690, s.width / 2 * 2.5 * 2, 140, 1.4, 0.35, 0.5)
            } }
        case .tower:
            s.width = 5 * size
            s.depth = 6 * size
            s.height = 12 * size
            for level in 0..<4 {
                let y = (Double(level) + 0.5) * 3 * size
                for side in [-1.0, 1.0] {
                    beam(.wall, .board, 0, y, side * s.depth / 2, 15 * size * 25, 30 * size, 45, 1.6, 0.2, 1)
                    beam(.post, .oak, side * s.width * 0.42, y, 0, 420 * size, 9 * size, 200, 1.2, 0.3)
                }
                beam(.floor, .board, 0, y - 1.3 * size, 0, 24 * 22 * size, 48 * size, 50, 1.8, 0.3, level == 3 ? 24 : 2)
            }
        case .ram:
            s.width = 4 * size
            s.depth = 9 * size
            s.height = 4.5 * size
            for i in 0..<3 {
                let v = (Double(i) - 1) * 3 * size
                beam(.rafter, .oak, 0, 3.4 * size, v, 260 * size, 7 * size, 160, 1.3)
                beam(.roof, .board, 0, 3.9 * size, v, 330 * size, 26 * size, 50, 1.6, 0.15, 12)
                made[made.count - 1].rests = made.count - 2
                beam(.contents, .oak, 0, 1.6 * size, v, 520 * size, 6 * size, 500, 1.2)
            }
        case .thrower:
            s.width = 4 * size
            s.depth = 7 * size
            s.height = 8 * size
            for i in 0..<4 {
                beam(.post, .oak, (i % 2 == 0 ? -1 : 1) * 1.4 * size, 2.2 * size, (i < 2 ? -1 : 1) * 1.8 * size, 380 * size, 6 * size, 220, 1.4)
            }
            beam(.floor, .oak, 0, 0.6 * size, 0, 900 * size, 15 * size, 240, 2)
            beam(.contents, .log, 0, 5.2 * size, 0, 420 * size, 7 * size, 240, 2, 0.4)
        case .mantlet:
            s.width = 2.4 * size
            s.depth = 0.6
            s.height = 2 * size
            beam(.wall, .board, 0, 1 * size, 0, 130 * size, 9.6 * size, 45, 1.1, 0.2)
        case .ladder:
            s.width = 0.6
            s.depth = 2
            s.height = 9 * size
            for i in 0..<3 { beam(.post, .board, 0, (Double(i) + 0.5) * 3 * size, 1 - Double(i), 16 * size, 2 * size, 65, 1.4, 0.35, 0.2) }
        case .wagon:
            s.width = 1.8
            s.depth = 4
            s.height = 1.8
            beam(.floor, .board, 0, 0.9, 0, 260, 18, 50, 1.6, 0.3, 7)
            beam(.contents, .goods, 0, 1.4, 0, 240 * size, 12, 0, 1.4, 0, 6)
        case .tent:
            s.width = 5 * size
            s.depth = 5 * size
            s.height = 3 * size
            for side in [-1.0, 1.0] { beam(.roof, .canvas, side * 1.2 * size, 1.7 * size, 0, 11 * size, 34 * size, 0, 1.6, 0, 12) }
            beam(.post, .board, 0, 1.5 * size, 0, 22 * size, 2.6 * size, 90, 1.2)
            beam(.contents, .goods, 0, 0.4, 0, 120 * size, 12 * size, 0, 1.8)
            for i in 0..<2 { made[i].inside = 0.5; made[i].rests = 2 }
        case .hay:
            s.width = 3 * size
            s.depth = 3 * size
            s.height = 2.4 * size
            beam(.contents, .hay, 0, 1.1 * size, 0, 750 * size * size * size, 30 * size * size, 0, 1.6 * size, 0, 9 * size * size)
        case .pitch:
            s.width = 1.4 * size
            s.depth = 1.4 * size
            s.height = 0.1
            beam(.ground, .pitch, 0, 0.1, 0, 4 * size * size, 1.6 * size * size, 0, 0.8 * size, 0, 1.6 * size * size)
        case .grass:
            let n = max(1, Int((size / 5).rounded()))
            s.width = Double(n) * 5
            s.depth = s.width
            s.height = 0.4
            for i in 0..<n { for j in 0..<n {
                beam(.ground, .grass, (Double(i) - Double(n - 1) / 2) * 5, 0.2, (Double(j) - Double(n - 1) / 2) * 5, 25 * 0.35, 25, 0, 2.6, 0, 25)
            } }
        case .palisade:
            s.width = 6 * size
            s.depth = 0.4
            s.height = 3
            for i in 0..<2 { beam(.wall, .log, (Double(i) - 0.5) * 3 * size, 1.5, 0, 9 * size * 0.2 * 480, 18 * size, 200, 1.5, 0.3, 0.6) }
        case .stakes:
            s.width = 3 * size
            s.depth = 1
            s.height = 1.3
            for i in 0..<2 { beam(.post, .log, (Double(i) - 0.5) * 1.5 * size, 0.7, 0, 20 * size, 2.2 * size, 80, 1.1, 0.35, 0.5) }
        case .barricade:
            s.width = 3 * size
            s.depth = 0.9
            s.height = 1.3
            beam(.wall, .board, 0, 0.8, 0, 130 * size, 17 * size, 45, 1.4, 0.3, 1.8 * size)
            beam(.wall, .log, 0, 0.5, 0, 90 * size, 5 * size, 120, 1.4, 0.3, 0.5)
        case .hedge:
            s.width = 3 * size
            s.depth = 2.4
            s.height = 1.5
            beam(.wall, .foliage, 0, 0.9, 0, 45 * size, 60 * size, 0, 1.7, 0, 6 * size)
            beam(.wall, .bark, 0, 0.6, 0, 80 * size, 11 * size, 50, 1.5, 0.3, 0.5)
        case .gabion:
            s.width = 3 * size
            s.depth = 0.8
            s.height = 1.1
            beam(.wall, .shingle, 0, 0.6, 0, 40 * size, 7 * size, 0, 1.3, 0, 0.5)
        case .shoring:
            s.width = 3 * size
            s.depth = 0.4
            s.height = 1.8
            beam(.wall, .board, 0, 0.9, 0, 5.4 * 25 * size, 5.4 * size, 100, 1.4, 0.3, 0.2)
        case .tree:
            s.width = 5 * size
            s.depth = 5 * size
            s.height = 16 * size
            beam(.post, .bark, 0, 2.6 * size, 0, 620 * size, 9 * size, 400, 1.6)
            beam(.crown, .foliage, 0, 6.5 * size, 0, 42 * size, 70 * size, 0, 2.6 * size, 0, 16)
            beam(.crown, .foliage, 0, 11.5 * size, 0, 26 * size, 46 * size, 0, 2.1 * size, 0, 8)
        case .warden:
            s.width = 5 * size
            s.depth = 4 * size
            s.height = 11 * size
            for side in [-1.0, 1.0] {
                beam(.post, .bark, side * 1.1 * size, 2 * size, 0, 900 * size, 8 * size, 700, 1.6)
                beam(.wall, .bark, side * 2.4 * size, 6 * size, 0, 420 * size, 8 * size, 400, 1.7)
            }
            beam(.contents, .bark, 0, 6 * size, 0, 2600 * size, 18 * size, 1300, 2)
            beam(.crown, .foliage, 0, 10 * size, 0, 34 * size, 55 * size, 0, 2.2 * size, 0, 14)
        }
        if let moisture = moisture ?? (kind == .hedge ? 0.35 : nil) {
            for i in made.indices {
                let layer = min(made[i].virgin, made[i].area * Fire.fuels[made[i].stuff.rawValue].layer)
                made[i].skin = layer * moisture
                made[i].core = (made[i].virgin - layer) * moisture
            }
        }
        place(&s, made)
        return s.id
    }

    func remove(_ id: Int) {
        guard structures.indices.contains(id), !structures[id].gone else { return }
        structures[id].gone = true
        structures[id].awake = false
        structures[id].heat = 0
        structures[id].outer = 0
        structures[id].flame = 0
        for i in range(id) {
            ledger.removed += cells[i].virgin + cells[i].char
            ledger.removedWater += cells[i].film + cells[i].skin + cells[i].core
            cells[i].virgin = 0
            cells[i].char = 0
            cells[i].film = 0
            cells[i].skin = 0
            cells[i].core = 0
            cells[i].lit = 0
            cells[i].heat = 0
            cells[i].flame = 0
        }
        torches.removeAll { cells[$0.cell].structure == id }
        stale = true
    }

    func move(_ id: Int, x: Double, z: Double, y: Double? = nil, heading: Double) {
        guard structures.indices.contains(id), !structures[id].gone else { return }
        structures[id].x = x
        structures[id].z = z
        structures[id].y = y ?? Smoke.terrain(x, z)
        structures[id].heading = heading
        for i in range(id) { Fire.locate(&cells[i], structures[id]) }
        stale = true
    }

    func soak(_ id: Int, outer: Double, inner: Double) {
        guard structures.indices.contains(id), !structures[id].gone else { return }
        for i in range(id) {
            let before = cells[i].film + cells[i].skin + cells[i].core
            let f = Fire.fuels[cells[i].stuff.rawValue]
            let wet = cells[i].inside > 0.9 ? inner : outer
            let layer = min(cells[i].virgin, cells[i].area * f.layer)
            cells[i].skin = layer * wet
            cells[i].core = (cells[i].virgin - layer) * wet
            if cells[i].inside < 0.9 { cells[i].film = f.film * cells[i].area }
            ledger.water += cells[i].film + cells[i].skin + cells[i].core - before
        }
    }

    func range(_ id: Int) -> Range<Int> { structures[id].first..<(structures[id].first + structures[id].count) }

    func structure(building id: Int) -> Int? { structures.first { $0.kind == .building(id) && !$0.gone }?.id }
}

extension Fire {
    private func near(_ p: Point, _ reach: Double) -> Int? {
        var best = -1
        var score = reach
        let room = shelter(p)
        for s in structures where !s.gone {
            if hypot(p.x - s.x, p.z - s.z) > reach + 0.6 * hypot(s.width, s.depth) + 2 { continue }
            for i in range(s.id) where cells[i].virgin > 0.02 * cells[i].fuel {
                let c = cells[i]
                let bias = room == s.id ? (c.part == .contents ? -1 : 0) : (c.inside > 0.9 ? 1.5 : 0)
                let d = max(0, sqrt(pow(p.x - c.x, 2) + pow(p.y - c.h, 2) + pow(p.z - c.z, 2)) - c.size) + bias
                if d < score { score = d; best = i }
            }
        }
        return best < 0 ? nil : best
    }

    private func local(_ x: Double, _ z: Double, _ s: Structure) -> (u: Double, v: Double) {
        let dx = x - s.x, dz = z - s.z
        return (dx * cos(s.heading) - dz * sin(s.heading), dx * sin(s.heading) + dz * cos(s.heading))
    }

    func shelter(_ p: Point) -> Int? {
        for s in structures where s.roomy && !s.gone && !s.collapsed {
            let q = local(p.x, p.z, s)
            if abs(q.u) < s.width / 2 && abs(q.v) < s.depth / 2 && p.y > s.y - 1 && p.y < s.y + s.height * (1 - 0.9 * abs(q.v) / s.depth) { return s.id }
        }
        return nil
    }

    @discardableResult
    func throwTorch(at p: Point) -> Int? {
        guard let i = near(p, 2.5) else { return nil }
        torches.append(Torch(cell: i, warmth: cells[i].warmth, left: 420, water: (cells[i].film + cells[i].skin) / cells[i].area))
        structures[cells[i].structure].awake = true
        return i
    }

    @discardableResult
    func throwPitch(at p: Point, kilograms: Double = 4, lit: Bool = false) -> Int {
        let id = add(.pitch, x: p.x, z: p.z, y: p.y, size: sqrt(kilograms / 4))
        if lit { ignite(range(id).lowerBound) }
        return id
    }

    func throwWater(at p: Point, kilograms: Double, radius: Double = 1.5) {
        var hit = [Int]()
        var sum = 0.0
        for i in cells.indices where !structures[cells[i].structure].gone {
            let c = cells[i]
            let d = sqrt(pow(p.x - c.x, 2) + pow(p.y - c.h, 2) + pow(p.z - c.z, 2))
            if d < radius + c.size { hit.append(i); sum += c.area }
        }
        for i in hit {
            var left = kilograms * cells[i].area / sum
            ledger.water += left
            if cells[i].lit > 0 {
                let hot = max(cells[i].lit * cells[i].area, 0.01)
                let boil = min(left * 0.6, hot * 3 * max(0, cells[i].glow - 100) / steamHeat)
                cells[i].glow -= boil * steamHeat / (hot * 3)
                left -= boil
                ledger.evaporated += boil
            }
            cells[i].film += left
            for t in torches.indices where torches[t].cell == i { torches[t].left = min(torches[t].left, left > 1 ? 0 : torches[t].left) }
        }
    }

    func ignite(_ cell: Int, patch: Double = 0.3) {
        guard cells.indices.contains(cell), cells[cell].virgin > 0.02 * cells[cell].fuel else { return }
        light(cell, patch)
    }

    private func light(_ i: Int, _ patch: Double) {
        let s = cells[i].structure
        if cells[i].lit <= 0 { note(.ignited, i) }
        cells[i].lit = max(cells[i].lit, min(1, patch / cells[i].area))
        cells[i].glow = max(cells[i].glow, Fire.fuels[cells[i].stuff.rawValue].ignition + 130)
        structures[s].awake = true
        if structures[s].startedAt < 0 { structures[s].startedAt = time }
    }

    @discardableResult
    func breathe(from: Point, direction: Point, heat: Double, duration: Double, reach: Double = 28, spread: Double = 0.16) -> Int {
        let length = max(1e-6, (direction * direction).sum().squareRoot())
        serial += 1
        breaths.append(Breath(id: serial, from: from, direction: direction / length, heat: heat, reach: reach, spread: spread, left: duration))
        return serial
    }

    func endBreath(_ id: Int) { breaths.removeAll { $0.id == id } }

    func aimBreath(_ id: Int, from: Point, direction: Point) {
        guard let i = breaths.firstIndex(where: { $0.id == id }) else { return }
        breaths[i].from = from
        breaths[i].direction = direction / max(1e-6, (direction * direction).sum().squareRoot())
    }

    func raiseDust(at p: Point, grams: Double) {
        let raised = grams * pow(1 - limit(sky.damp, 0, 1), 2)
        guard raised > 0 else { return }
        smoke.emit(p.x, p.y, p.z, SIMD4(0, 0, Float(raised), 0), &ledger)
    }

    private static func jet(_ b: Breath, _ p: Point, _ size: Double = 0) -> Double {
        guard let trail = b.trail, trail.count == 2 else { return jet(b, b.from, b.direction, p, size) }
        var sum = 0.0
        for k in 0..<5 {
            let t = (Double(k) + 0.5) / 5
            let way = trail[1] + (b.direction - trail[1]) * t
            sum += jet(b, trail[0] + (b.from - trail[0]) * t, way / max(1e-6, (way * way).sum().squareRoot()), p, size)
        }
        return sum / 5
    }

    private static func jet(_ b: Breath, _ from: Point, _ way: Point, _ p: Point, _ size: Double) -> Double {
        let d = p - from
        let along = (d * way).sum()
        guard along > 0, along < b.reach else { return 0 }
        let off = d - way * along
        let wide = 0.4 + along * b.spread
        let r = max(0, (off * off).sum().squareRoot() - 0.6 * size) / wide
        return min(250, b.heat * 0.6 / (Double.pi * wide * wide)) * exp(-r * r) * (1 - 0.4 * along / b.reach) * min(1, b.left / tick)
    }

    private func breathe() {
        guard !breaths.isEmpty else { return }
        let dt = Fire.tick
        for b in breaths {
            let span = min(dt, b.left)
            ledger.breath += b.heat * span
            for s in structures where !s.gone {
                let c = Point(s.x, s.y + s.height / 2, s.z)
                let along = ((c - b.from) * b.direction).sum()
                if along > -12 - s.width && along < b.reach + 12 + s.width { structures[s.id].awake = true }
            }
            let share = 1.0 / 4
            for i in 0..<4 {
                let p = b.from + b.direction * (b.reach * (Double(i) + 0.5) * share)
                let burned = b.heat * span / 40000 * 1000
                smoke.emit(p.x, max(p.y, Smoke.terrain(p.x, p.z) + 1), p.z, SIMD4(Float(burned * 0.05 * share), 0, 0, Float(b.heat * span * 0.7 * share)), &ledger)
            }
        }
    }

    private func kindle() {
        guard !torches.isEmpty else { return }
        let dt = Fire.tick
        for t in torches.indices {
            let i = torches[t].cell
            let f = Fire.fuels[cells[i].stuff.rawValue]
            torches[t].left -= dt
            if torches[t].left <= 0 { continue }
            if cells[i].lit > 0 { continue }
            let q = 32.0 - Fire.loss(torches[t].warmth, sky.temperature, 1)
            let rain = sky.rain / 3600 * (cells[i].inside > 0.9 ? 1 - structures[cells[i].structure].roofLeft : cells[i].sky / cells[i].area)
            torches[t].water += rain * dt
            if torches[t].warmth >= 100 && torches[t].water > 0 {
                torches[t].water = max(0, torches[t].water - max(0, q) * dt / steamHeat)
            } else {
                torches[t].warmth += q * dt / Fire.mass(f, q)
                if torches[t].water > 0 { torches[t].warmth = min(100, torches[t].warmth) }
            }
            if torches[t].warmth >= f.ignition { light(i, 0.06) }
        }
        for t in torches where t.left <= 0 && cells[t.cell].lit <= 0 { note(.torchDied, t.cell) }
        torches.removeAll { $0.left <= 0 }
    }

    private static func loss(_ t: Double, _ ambient: Double, _ wind: Double) -> Double {
        let a = t + kelvin, b = ambient + kelvin
        return 0.9 * boltzmann * (a * a * a * a - b * b * b * b) + (0.008 + 0.002 * wind) * (t - ambient)
    }

    private static func mass(_ f: Fuel, _ q: Double) -> Double {
        limit(0.785 * f.inertia * (f.ignition - 20) / max(q, 1), 0.08, 3.5)
    }
}

extension Fire {
    private func relink() {
        stale = false
        links.removeAll(keepingCapacity: true)
        starts = [Int](repeating: 0, count: cells.count + 1)
        for i in cells.indices {
            starts[i] = links.count
            let a = cells[i], sa = structures[a.structure]
            if sa.gone { continue }
            for s in structures where !s.gone {
                let far = hypot(s.x - a.x, s.z - a.z) - hypot(s.width, s.depth) / 2
                if far > 5 { continue }
                for j in range(s.id) where j != i {
                    let b = cells[j]
                    let dx = b.x - a.x, dy = b.h - a.h, dz = b.z - a.z
                    let flat = hypot(dx, dz)
                    let d = sqrt(flat * flat + dy * dy)
                    let gap = max(0, d - a.size - b.size)
                    let above = dy > 0 && dy < 12 && flat < a.size + b.size + 1.5
                    if gap > 2 && !above { continue }
                    links.append(Link(to: Int32(j), cross: s.id != sa.id, gap: Float(gap), dx: Float(dx), dy: Float(dy), dz: Float(dz), far: Float(max(1, d))))
                }
            }
        }
        starts[cells.count] = links.count
    }

    private func couple(_ span: Double) {
        if stale { relink() }
        if incoming.count != cells.count { incoming = [Double](repeating: 0, count: cells.count) }
        for i in incoming.indices { incoming[i] = 0 }
        for s in structures.indices where structures[s].awake {
            let at = structures[s]
            let w = wind(Float(at.x), Float(at.y + max(2, at.height * 0.7)), Float(at.z))
            structures[s].blow = SIMD2(Double(w.x), Double(w.y))
        }
        cells.withUnsafeMutableBufferPointer { c in
            incoming.withUnsafeMutableBufferPointer { flux in
                links.withUnsafeBufferPointer { l in
                    for s in structures where s.awake {
                        let u = s.blow
                        let speed = (u * u).sum().squareRoot()
                        for i in s.first..<(s.first + s.count) where c[i].heat > 0.5 || c[i].lit > 0 {
                            let q = c[i].heat
                            let sheltered = s.roomy ? c[i].inside * s.roofLeft : 0
                            let breeze = u * (1 - 0.85 * sheltered)
                            let blow = speed * (1 - 0.85 * sheltered)
                            let wide = max(0.3, c[i].spread)
                            let tall = c[i].flame
                            let lean = Fire.tilt(blow, wide)
                            let vx = blow > 0.01 ? breeze.x / blow * lean : 0
                            let vz = blow > 0.01 ? breeze.y / blow * lean : 0
                            let creep = Fire.fuels[c[i].stuff.rawValue].creep * (c[i].lit > (c[i].stuff == .grass ? 0.1 : 0.25) ? 1 : 0)
                            for k in starts[i]..<starts[i + 1] {
                                let e = l[k]
                                let j = Int(e.to)
                                if c[j].virgin <= 0 && c[j].char <= 0 { continue }
                                let dx = Double(e.dx), dy = Double(e.dy), dz = Double(e.dz), far = Double(e.far)
                                var add = e.cross ? 0 : Fire.radiantShare * q / (12.566 * (far * far + wide * wide / 4))
                                if tall > 0.2 && dy > -1.2 {
                                    let rise = limit(dy, 0, tall)
                                    let px = dx - vx * rise, pz = dz - vz * rise
                                    let reach = wide / 2 + c[j].size * 0.7 + 0.3
                                    if px * px + pz * pz < reach * reach {
                                        let over = dy <= tall ? 1 : tall / dy * (tall / dy).squareRoot()
                                        add += 32 * over * min(1, 0.4 + wide / 2)
                                    }
                                }
                                flux[j] += add
                                if creep > 0 && e.gap < 1.2 && c[j].lit <= 0 {
                                    let along = far > 0 ? (dx * breeze.x + dz * breeze.y) / far : 0
                                    var rate = creep * (dy > 0.8 ? 3 : dy < -0.8 ? 0.3 : 1) * max(0.15, 1 + 0.3 * along)
                                    if c[j].stuff == .grass { rate = 0.02 + 0.2 * max(0.12 * blow, along) }
                                    c[j].creep += span * rate / max(0.8, c[j].size + c[i].size)
                                }
                            }
                        }
                    }
                }
            }
        }
        for s in structures where s.outer > 100 && !s.gone {
            let cx = s.x, cy = s.y + s.height * 0.4 + s.flame * 0.35, cz = s.z
            for t in structures where t.id != s.id && !t.gone {
                let away = hypot(t.x - cx, t.z - cz)
                let coarse = Fire.radiantShare * s.outer / (12.566 * max(4, away * away))
                if coarse < 0.4 || Fire.walled(cx, cy, cz, t) { continue }
                for i in range(t.id) {
                    let c = cells[i]
                    let dx = cx - c.x, dy = cy - c.h, dz = cz - c.z
                    let d2 = max(dx * dx + dy * dy + dz * dz, 0.25 * s.spread * s.spread, 4)
                    var face = 1.0
                    if c.part == .wall && t.roomy {
                        let nx = c.nu * cos(t.heading) + c.nv * sin(t.heading), nz = c.nv * cos(t.heading) - c.nu * sin(t.heading)
                        face = limit((nx * dx + nz * dz) / sqrt(d2), 0, 1)
                    } else if t.roomy {
                        face = c.inside > 0.9 ? 0.08 + 0.7 * (1 - t.roofLeft) : 0.6
                    }
                    incoming[i] += face * Fire.radiantShare * s.outer / (12.566 * d2)
                    if incoming[i] > 0.8 { structures[t.id].awake = true }
                }
            }
        }
        for i in cells.indices { cells[i].flux = min(120, incoming[i]) }
        for s in structures where s.awake && s.heat > 3000 { scatter(s, span) }
        support()
    }

    static func tilt(_ wind: Double, _ width: Double) -> Double {
        let scale = pow(9.81 * 0.03 * width / 1.2, 1.0 / 3)
        let u = wind / max(0.1, scale)
        guard u > 1 else { return 0 }
        let c = 1 / sqrt(u)
        return min(2.5, sqrt(1 - c * c) / c)
    }

    static func flameHeight(_ heat: Double, _ width: Double) -> Double {
        guard heat > 0.5 else { return 0 }
        return max(0.15 * sqrt(sqrt(heat) / 10), 0.235 * pow(heat, 0.4) - 1.02 * width)
    }

    private static func walled(_ x: Double, _ y: Double, _ z: Double, _ t: Structure) -> Bool {
        for w in Site.walls {
            let rx = t.x - x, rz = t.z - z
            let sx = w.to.x - w.from.x, sz = w.to.z - w.from.z
            let den = rx * sz - rz * sx
            if abs(den) < 1e-9 { continue }
            let a = ((w.from.x - x) * sz - (w.from.z - z) * sx) / den
            let b = ((w.from.x - x) * rz - (w.from.z - z) * rx) / den
            if a > 0 && a < 1 && b > 0 && b < 1 {
                let line = y + (t.y + t.height * 0.5 - y) * a
                if line < Smoke.terrain(x + rx * a, z + rz * a) + w.height { return true }
            }
        }
        return false
    }

    private func weather(_ s: Int, _ dt: Double) {
        let open = structures[s].roomy ? 1 - structures[s].roofLeft : 1
        for i in range(s) { wet(&cells[i], open, dt) }
    }

    @inline(__always)
    private func wet(_ c: inout Cell, _ open: Double, _ dt: Double) {
        let f = Fire.fuels[c.stuff.rawValue]
        if sky.rain > 0 && c.sky > 0 {
            let room = max(0, f.film * c.area - c.film)
            let caught = min(room, sky.rain / 3600 * c.sky * (c.inside > 0.9 ? open : 1) * dt)
            c.film += caught
            ledger.water += caught
        }
        guard c.virgin > 0 else { return }
        let layer = min(c.virgin, c.area * f.layer)
        if c.film > 0 {
            let drawn = min(c.film, f.soak * c.area * dt / 3600, max(0, layer * 1.5 - c.skin))
            c.film -= drawn
            c.skin += drawn
        }
        let rest = c.virgin - layer
        if rest > 0.05 * c.virgin {
            let slow = c.section > 0 ? 40000.0 : 7000.0
            let flow = (c.skin / max(layer, 1e-6) - c.core / rest) * layer * min(0.5, dt / slow)
            c.skin -= flow
            c.core += flow
        }
    }

    private func burn(_ index: Int, _ dt: Double) {
        var s = structures[index]
        let ambient = sky.temperature
        let open = s.roomy ? 1 - s.roofLeft : 1
        let speed = (s.blow * s.blow).sum().squareRoot()
        let gasFlux = s.roomy ? 0.9 * boltzmann * (pow(s.gas + kelvin, 4) - pow(ambient + kelvin, 4)) + 0.015 * (s.gas - ambient) : 0
        var total = 0.0, inner = 0.0, demand = 0.0, outer = 0.0, area = 0.0, dirt = 0.0, brandHeat = 0.0, hot = false
        var fuelLeft = 0.0, fuelAll = 0.0, flaming = 0.0
        let soil = Smoke.terrain(s.x, s.z)
        let ablaze = breaths, scorched = !breaths.isEmpty, lit = !torches.isEmpty
        for i in s.first..<(s.first + s.count) {
            fuelAll += cells[i].fuel
            fuelLeft += cells[i].virgin
            if cells[i].lit <= 0 && cells[i].virgin <= 0.01 * cells[i].fuel && cells[i].warmth < ambient + 1 {
                cells[i].heat = 0
                cells[i].flame = 0
                continue
            }
            var c = cells[i]
            let f = Fire.fuels[c.stuff.rawValue]
            wet(&c, open, dt)
            let high = s.flashed ? 1 : c.y > s.height * 0.45 ? 1 : 0.45
            var outside = c.flux
            if s.roomy && !c.fallen { outside += gasFlux * c.inside * high * (0.25 + 0.75 * s.roofLeft) }
            if scorched { for b in ablaze { outside += Fire.jet(b, Point(c.x, c.h, c.z), c.size) } }
            let bare = c.area * (1 - c.lit)
            if c.virgin > 0 && bare > 1e-6 {
                let q = outside - Fire.loss(c.warmth, ambient, speed * (1 - c.inside * s.roofLeft))
                let gain = q * dt * bare
                let water = (c.film + c.skin) * (1 - c.lit)
                if c.warmth >= 100 && water > 1e-6 && gain > 0 {
                    let depth = Fire.mass(f, q) / 1.7
                    var share = 1.0
                    if c.film < 1e-3 * c.area && depth < f.layer {
                        let held = c.skin / max(c.area, 1e-6), usual = min(held, f.moisture * f.layer)
                        let boil = (held - usual * (1 - depth / f.layer)) * depth / f.layer * steamHeat
                        share = boil / (boil + Fire.mass(f, q) * (f.ignition - 100))
                    }
                    let gone = min(water, share * gain / steamHeat)
                    let film = min(c.film, gone)
                    c.film -= film
                    c.skin = max(0, c.skin - (gone - film))
                    ledger.evaporated += gone
                    c.warmth += (gain - gone * steamHeat) / (Fire.mass(f, q) * bare)
                } else {
                    c.warmth += gain / ((gain > 0 ? Fire.mass(f, q) : 3.5) * bare)
                    if water > 1e-6 && gain > 0 { c.warmth = min(100, c.warmth) }
                }
                c.warmth = limit(c.warmth, ambient, f.ignition + 40)
                if c.warmth >= f.ignition && c.virgin > 0.02 * c.fuel {
                    if c.lit <= 0 { cells[i] = c; light(i, 0.1); c = cells[i]; s.startedAt = structures[index].startedAt }
                    c.lit += (1 - c.lit) * (1 - exp(-dt / 4))
                }
            }
            if c.creep >= 1 {
                c.creep = 0
                let damp = (c.core + c.skin) / max(c.virgin, 1e-6)
                if c.lit <= 0 && c.virgin > 0.02 * c.fuel && damp < f.damp && c.film < 0.15 * c.area {
                    cells[i] = c
                    light(i, 0.15)
                    c = cells[i]
                    s.startedAt = structures[index].startedAt
                }
            }
            c.heat = 0
            c.flame = 0
            if c.lit > 0 {
                let ab = max(1e-4, c.lit * c.area)
                let breath = c.fallen ? 0.55 : 1 - c.inside * (1 - s.air)
                let charFlux = c.char > 0 && c.glow > 350 ? c.char / f.glow * (c.fallen ? 0.45 : 1) * (1 + 0.06 * speed * (c.inside > 0.9 ? open : 1)) * min(1, (c.glow - 350) / 150) * (0.3 + 0.7 * breath) : 0
                let alight = c.virgin > 0.01 * c.fuel && c.glow > 300
                let damp = (c.core + c.skin) / max(c.virgin, 1e-6)
                let feed = alight ? f.feedback * limit(4 * (1 - damp / f.damp), 0, 1) * min(1, 0.55 + 0.45 * sqrt(ab)) * (0.4 + 0.6 * breath) : 0
                var q = min(150, outside + feed + charFlux * Fire.charHeat * 0.55 / ab)
                if lit { for t in torches where t.cell == i { q += 32 * min(1, 0.08 / ab) } }
                let damping = 1 / (1 + 3.35 * damp)
                var rate = 0.0
                var plume = SIMD4<Float>(0, 0, 0, 0)
                if alight { rate = 0.008 * f.porous * damping * sqrt(min(q, 100) / 50) * breath * min(1, c.virgin / (0.15 * c.fuel)) }
                let boil = min(c.film * c.lit, 0.6 * q * ab * dt / steamHeat)
                c.film -= boil
                let cooling = boil * steamHeat / (ab * dt)
                c.glow += (q - cooling - Fire.loss(c.glow, ambient, speed * (1 - c.inside * s.roofLeft)) - rate / f.porous * 1000 * (f.uptake + steamHeat / 1000 * damp)) * dt / 3
                c.glow = limit(c.glow, ambient, 1150)
                if boil > 0 { ledger.evaporated += boil }
                let lost = min(c.virgin, rate * ab * dt)
                if lost > 0 {
                    let share = lost / c.virgin
                    let steam = c.core * share + c.skin * share
                    c.core -= c.core * share
                    c.skin -= c.skin * share
                    c.virgin -= lost
                    ledger.evaporated += steam
                    let vapour = lost * Fire.volatileShare
                    c.char += lost * (1 - Fire.volatileShare - Fire.ashShare)
                    ledger.ash += lost * Fire.ashShare
                    ledger.volatile += vapour
                    let whole = vapour * f.heat
                    let good = 0.88 - 0.25 * (1 - breath)
                    ledger.chemical += whole
                    ledger.unburned += whole * (1 - good)
                    c.heat += whole * good / dt
                    let starved = 1 + 2.5 * (1 - breath)
                    let soot = vapour * 1000 * f.soot * starved
                    let haze = vapour * 1000 * f.haze * (1 + 4 * min(1, damp)) * starved
                    dirt += soot + haze
                    plume.x += Float(soot)
                    plume.y += Float(haze)
                }
                let ate = min(c.char, charFlux * dt)
                if ate > 0 {
                    c.char -= ate
                    ledger.charBurned += ate
                    ledger.chemical += ate * Fire.charHeat
                    c.heat += ate * Fire.charHeat / dt
                    let haze = ate * 1000 * (0.012 + 0.03 * min(1, damp + (c.film > 0 ? 0.5 : 0)))
                    dirt += haze
                    plume.y += Float(haze)
                }
                if c.section > 0 && alight {
                    c.depth += 1.07 / 60 * 450 / f.density * damping * sqrt(min(q, 100) / 50) * breath * dt * c.lit
                }
                if alight && c.lit < 1 {
                    let ready = f.ignition - ambient
                    let pre = min(12, pow(ready / max(20, f.ignition - c.warmth), 2))
                    let wetness = max(0, 1 - damp / f.damp) / (1 + 12 * c.film / c.area)
                    let gust = c.stuff == .grass ? 1 + 6 * speed : c.inside > 0.9 ? 1 : 1 + 0.08 * speed
                    c.lit = min(1, c.lit + 2 * f.creep * sqrt(Double.pi * c.lit / c.area) * pre * wetness * gust * dt)
                }
                if c.glow < 300 {
                    c.lit *= exp(-dt / 8)
                    c.warmth = max(c.warmth, min(c.glow, f.ignition - 60))
                }
                if c.lit * c.area < 0.01 || (c.virgin <= 0.01 * c.fuel && c.char < 0.004 * c.fuel) {
                    c.lit = 0
                    c.creep = 0
                    c.glow = ambient
                }
                if c.heat > 0 {
                    ledger.released += c.heat * dt
                    ledger.radiated += c.heat * dt * Fire.radiantShare
                    ledger.convected += c.heat * dt * (1 - Fire.radiantShare)
                    c.spread = sqrt(1.273 * ab / (c.part == .contents || c.part == .ground || c.fallen ? 1.3 : 2.5))
                    let flameHeat = rate > 0.0025 ? c.heat : 0
                    c.flame = Fire.flameHeight(flameHeat, c.spread)
                    plume.w = Float(c.heat * dt * (1 - Fire.radiantShare))
                    smoke.emit(c.x, c.h + max(0.5, 0.5 * c.flame), c.z, plume, &ledger, above: c.y + max(0.5, 0.5 * c.flame) + s.y - soil)
                    if flameHeat > 0 { flaming += c.lit * c.fuel }
                }
                hot = hot || c.lit > 0
            }
            if c.warmth > ambient + 8 || c.flux > 0.8 { hot = true }
            total += c.heat
            inner += c.heat * c.inside
            let shown = c.fallen ? 1 : 1 - c.inside * (s.roomy ? 0.75 * s.roofLeft : 0)
            outer += c.heat * shown
            if c.heat > 0 { area += c.spread * c.spread * 0.785 }
            if s.roomy && c.inside > 0 && !c.fallen && c.heat > 0 {
                let breath = 1 - c.inside * (1 - s.air)
                demand += c.heat / (13900 * 0.7 * max(0.05, breath)) * c.inside
            }
            if c.part == .roof || c.part == .crown || c.fallen { brandHeat += c.heat * f.brand }
            cells[i] = c
        }
        if s.roomy {
            let flow = (s.vent + 0.85 * s.hole) * 1.41
            s.air += (limit(0.092 * flow / max(demand, 1e-6), 0.03, 1) - s.air) * (1 - exp(-dt / 3))
            let rise = 6.85 * pow(max(0, inner) * max(0, inner) / (flow * 0.03 * s.lining), 1.0 / 3)
            let goal = ambient + min(1080, rise) * s.roofLeft
            s.gas += (goal - s.gas) * dt / (goal > s.gas ? 15 : 60)
            s.murk = dirt / dt / max(0.3, 0.5 * flow / 1.2) * s.roofLeft
            if s.gas > 600 && !s.flashed && s.roofLeft > 0.3 {
                s.flashed = true
                note(.flashover, s.first)
            }
        }
        s.heat = total
        s.outer = outer
        s.spread = min(sqrt(1.273 * max(area, 0.05)), sqrt(1.273 * s.width * s.depth))
        s.flame = flaming > 0 ? Fire.flameHeight(outer, s.spread) : 0
        s.peak = max(s.peak, total)
        s.top = brandHeat
        let left = fuelLeft / max(fuelAll, 1e-9)
        let before = s.stage
        if total < 0.5 && !hot { s.stage = s.startedAt < 0 ? .cold : .spent }
        else if flaming <= 0 && total > 0.5 { s.stage = .embers }
        else if flaming < 0.05 * fuelAll { s.stage = left < 0.5 ? .decaying : .kindling }
        else if flaming > 0.5 * fuelAll { s.stage = .full }
        else { s.stage = left < 0.5 ? .decaying : .growing }
        if s.stage != before {
            if s.stage == .embers { note(.flamesOut, s.first) }
            if s.stage == .spent { note(.spent, s.first) }
        }
        s.awake = hot || s.gas > ambient + 5 || torches.contains { $0.cell >= s.first && $0.cell < s.first + s.count }
        if index == structures.count - 1 { sparks = structures.reduce(0) { $0 + $1.top } }
        structures[index] = s
    }
}

extension Fire {
    private func drop(_ i: Int, quiet: Bool = false) {
        guard !cells[i].fallen else { return }
        let s = structures[cells[i].structure]
        cells[i].fallen = true
        cells[i].strength = 0
        cells[i].y = cells[i].part == .post || cells[i].part == .wall ? 0.35 : 0.8
        cells[i].area *= 0.45
        cells[i].inside *= 0.5
        cells[i].size *= 0.9
        Fire.locate(&cells[i], s)
        stale = true
        if quiet { return }
        let kind: Event.Kind = cells[i].part == .post ? .postFell : cells[i].part == .wall ? .wallFell : .roofPieceFell
        note(kind, i, cells[i].virgin + cells[i].char)
    }

    func topple(_ id: Int) {
        guard structures.indices.contains(id), !structures[id].gone else { return }
        for i in range(id) where [.roof, .rafter, .wall, .post].contains(cells[i].part) { drop(i, quiet: true) }
        structures[id].collapsed = true
        structures[id].postsDown = true
        structures[id].opened = true
        structures[id].roofLeft = 0
    }

    private func support() {
        for index in structures.indices where structures[index].awake && !structures[index].gone {
            let s = structures[index]
            var rafters = 0, raftersDown = 0, posts = 0, postsDown = 0, walls = 0, wallsDown = 0
            for i in range(index) {
                switch cells[i].part {
                case .rafter: rafters += 1; if cells[i].fallen { raftersDown += 1 }
                case .post: posts += 1; if cells[i].fallen { postsDown += 1 }
                case .wall: walls += 1; if cells[i].fallen { wallsDown += 1 }
                default: break
                }
            }
            let roofLost = rafters > 0 ? Double(raftersDown) / Double(rafters) : 0
            let wallLost = walls > 0 ? Double(wallsDown) / Double(walls) : 0
            let propless = posts > 0 ? postsDown * 2 >= posts : walls > 0 && s.roomy && wallsDown * 2 >= walls && isLogged(index)
            var hole = 0.0, roofOut = 0.0
            for i in range(index) where cells[i].lit > 0 || cells[i].fallen || cells[i].open || cells[i].depth > 0 || (cells[i].rests >= 0 && roofLost > 0) || propless {
                let c = cells[i]
                if c.fallen {
                    if c.part == .roof || c.part == .wall { hole += c.area / 0.9 }
                    if c.part == .roof { roofOut += c.area / 0.9 }
                    continue
                }
                if c.section > 0 {
                    let left = max(0, 1 - 2 * c.depth / c.section)
                    let keep = c.part == .post ? left * left : c.part == .wall ? left : left * left * left
                    cells[i].strength = keep
                    let share = c.part == .post ? (roofLost > 0.5 ? 0.2 : 0) + 0.1 * wallLost : 0.25 * roofLost
                    if keep < c.load + share || (c.part == .rafter && propless) { drop(i) }
                } else {
                    cells[i].strength = limit((c.virgin / c.fuel - 0.08) / 0.92, 0, 1)
                }
                if (c.part == .roof || c.part == .wall) && !c.open && c.virgin < 0.4 * c.fuel {
                    cells[i].open = true
                    note(c.part == .roof ? .roofOpened : .wallBurnedThrough, i)
                    if c.part == .roof { structures[index].opened = true }
                }
                if c.part == .roof || c.part == .crown {
                    if (c.rests >= 0 && cells[c.rests].fallen) || (c.stuff != .foliage && c.virgin < 0.06 * c.fuel) { drop(i) }
                }
                if cells[i].open || cells[i].fallen {
                    if c.part == .roof || c.part == .wall { hole += c.area / 2 }
                    if c.part == .roof { roofOut += c.area / 2 }
                }
            }
            structures[index].hole = hole
            if s.roofed > 0 { structures[index].roofLeft = limit(1 - roofOut / s.roofed, 0, 1) }
            if rafters > 0 && !s.collapsed && raftersDown * 2 >= rafters {
                structures[index].collapsed = true
                note(.roofCollapsed, s.first, range(index).reduce(0) { $0 + (cells[$1].part == .roof || cells[$1].part == .rafter ? cells[$1].virgin + cells[$1].char : 0) })
            }
            let frame = posts > 0 ? postsDown * 2 >= posts : wallsDown * 2 >= walls && walls > 0
            if frame && !s.postsDown {
                structures[index].postsDown = true
                note(.frameFell, s.first)
            }
        }
    }

    private func isLogged(_ s: Int) -> Bool { range(s).contains { cells[$0].part == .wall && cells[$0].stuff == .log } }

    private func scatter(_ s: Structure, _ span: Double) {
        guard s.top > 0, brands.count < 160 else { return }
        let expected = span * s.top / 1000 * (1 - 0.8 * min(1, sky.rain / Sky.downpour))
        var n = Int(expected)
        if roll() < expected - Double(n) { n += 1 }
        let speed = (s.blow * s.blow).sum().squareRoot()
        for _ in 0..<min(n, 12) {
            let loft = max(2, s.flame) * (0.4 + 1.6 * roll()) + s.height
            let fall = 2 + 3 * roll()
            let aloft = loft / fall + loft / 9
            let drift = speed * 1.25 * aloft
            let angle = (roll() + roll() - 1) * 0.45
            let near = 3 * (roll() + roll() - 1) * 2
            let ux = speed > 0.1 ? s.blow.x / speed : 0, uz = speed > 0.1 ? s.blow.y / speed : 0
            let dx = (ux * cos(angle) - uz * sin(angle)) * drift + near
            let dz = (ux * sin(angle) + uz * cos(angle)) * drift + 6 * (roll() - 0.5)
            let start = s.first + min(s.count - 1, Int(roll() * Double(s.count)))
            let from = Point(cells[start].x, cells[start].h, cells[start].z)
            let x = from.x + dx, z = from.z + dz
            let alive = -log(max(1e-9, roll())) * 28 > aloft
            brands.append(Brand(from: from, to: Point(x, Smoke.terrain(x, z), z), born: time, lands: time + aloft, hot: alive))
        }
    }

    private func land() {
        guard !brands.isEmpty else { return }
        for b in brands where b.lands <= time && b.hot {
            for s in structures where !s.gone {
                let q = local(b.to.x, b.to.z, s)
                guard abs(q.u) <= s.width / 2 + 0.3, abs(q.v) <= s.depth / 2 + 0.3 else { continue }
                var hit = -1, score = Double.infinity
                for i in range(s.id) where cells[i].virgin > 0.02 * cells[i].fuel {
                    let c = cells[i]
                    if s.roomy && !s.collapsed && c.part != .roof && s.roofLeft > 0.5 { continue }
                    if c.part == .rafter || c.part == .post { continue }
                    let d = hypot(c.u - q.u, c.v - q.v) - 0.1 * c.y
                    if d < score { score = d; hit = i }
                }
                guard hit >= 0, cells[hit].lit <= 0 else { break }
                let f = Fire.fuels[cells[hit].stuff.rawValue]
                let damp = cells[hit].skin / max(1e-6, min(cells[hit].virgin, cells[hit].area * f.layer))
                let odds = f.catches * max(0, 1 - damp / f.damp) * (cells[hit].film > 0.05 * cells[hit].area ? 0 : 1)
                if roll() < odds {
                    light(hit, 0.12)
                    note(.spotFire, hit)
                }
                break
            }
        }
        brands.removeAll { $0.lands <= time }
    }
}

extension Fire {
    var mass: Double { cells.reduce(0) { $0 + $1.virgin + $1.char } }
    var water: Double { cells.reduce(0) { $0 + $1.film + $1.skin + $1.core } }

    func radiation(at p: Point, breath: Bool = true) -> Double {
        var sum = 0.0
        for s in structures where s.heat > 5 && !s.gone {
            let far = hypot(p.x - s.x, p.z - s.z)
            if far > 1.5 * hypot(s.width, s.depth) + 6 {
                let dy = p.y - (s.y + s.height * 0.4 + s.flame * 0.35)
                sum += Fire.radiantShare * s.outer / (12.566 * (far * far + dy * dy))
            } else {
                for i in range(s.id) where cells[i].heat > 1 {
                    let c = cells[i]
                    let dy = p.y - c.h - c.flame * 0.4
                    let d2 = max(1, pow(p.x - c.x, 2) + dy * dy + pow(p.z - c.z, 2))
                    sum += Fire.radiantShare * c.heat / (12.566 * d2)
                }
            }
        }
        if breath { for b in breaths { sum += Fire.jet(b, p) } }
        return min(250, sum)
    }

    func reading(at p: Point, breath: Bool = true) -> Reading {
        var r = Reading()
        let air = smoke.sample(p.x, p.y, p.z)
        r.smoke = Double(air.x + air.y)
        r.extinction = Smoke.extinction(air)
        r.temperature = sky.temperature + Double(air.w)
        r.radiant = radiation(at: p, breath: breath)
        if let id = shelter(p) {
            let s = structures[id]
            r.indoors = id
            r.smoke += s.murk
            r.extinction += s.murk * 6
            r.temperature = max(r.temperature, s.flashed ? s.gas : sky.temperature + 0.35 * (s.gas - sky.temperature))
        }
        r.visibility = min(1000, 3 / max(0.003, r.extinction))
        r.choke = limit((r.smoke - 0.01) / 0.25, 0, 1)
        return r
    }

    func opticalDepth(from a: Point, to b: Point) -> Double { smoke.depth(a, b) }
    func transmission(from a: Point, to b: Point) -> Double { exp(-smoke.depth(a, b)) }

    static func colour(_ soot: Double, _ glow: Double) -> Double { limit(1650 + 0.35 * glow - 250 * soot, 1200, 2050) }

    static func efficacy(_ kelvins: Double) -> Double { pow(10, 3.55 - 6650 / kelvins) }

    func flames() -> [Flame] {
        cells.indices.compactMap { i in
            let c = cells[i]
            guard c.flame > 0.05 else { return nil }
            let s = structures[c.structure]
            let shelter = s.roomy ? c.inside * s.roofLeft : 0
            let blow = s.blow * (1 - 0.85 * shelter)
            let speed = (blow * blow).sum().squareRoot()
            let lean = Fire.tilt(speed, max(0.3, c.spread))
            let up = c.flame / sqrt(1 + lean * lean)
            let way = speed > 0.01 ? blow / speed * lean * up : SIMD2(0, 0)
            let base = Point(c.x, c.h, c.z)
            return Flame(cell: i, structure: c.structure, base: base, tip: Point(c.x + way.x, c.h + up, c.z + way.y), width: c.spread, height: c.flame,
                         heat: c.heat, colour: Fire.colour(1 - s.air, c.glow), flicker: 1.5 / sqrt(max(0.1, c.spread)))
        }
    }

    func lights(_ most: Int = 8) -> [Light] {
        var out = [Light]()
        for s in structures where s.heat > 2 && !s.gone {
            var at = Point(0, 0, 0), sum = 0.0, glow = 0.0, flame = 0.0
            for i in range(s.id) where cells[i].heat > 0 {
                let c = cells[i]
                at += Point(c.x, c.h + 0.4 * c.flame, c.z) * c.heat
                sum += c.heat
                glow += c.glow * c.heat
                if c.flame > 0 { flame += c.heat }
            }
            guard sum > 0 else { continue }
            glow /= sum
            let share = flame / sum
            let hue = share > 0.02 ? Fire.colour(1 - s.air, glow) : glow + kelvin
            let radiant = Fire.radiantShare * s.outer
            let lumens = radiant * 1000 * (share * Fire.efficacy(Fire.colour(1 - s.air, glow)) + (1 - share) * Fire.efficacy(glow + kelvin))
            out.append(Light(position: at / sum, radiant: radiant, lumens: lumens, colour: hue, flicker: 1.5 / sqrt(max(0.1, s.spread)), radius: max(0.3, s.spread / 2), structure: s.id))
        }
        for b in breaths {
            out.append(Light(position: b.from + b.direction * b.reach * 0.4, radiant: 0.3 * b.heat, lumens: 300 * b.heat * Fire.efficacy(1950), colour: 1950, flicker: 6, radius: b.reach * b.spread, structure: -1))
        }
        out.sort { $0.lumens > $1.lumens }
        return Array(out.prefix(most))
    }
}

final class Smoke: Codable {
    typealias Point = SIMD3<Double>
    private typealias Wide = SIMD8<Float>

    static let nx = 48
    static let ny = 9
    static let nz = 43
    static let cell = 6.25
    static let west = Site.west
    static let north = (Site.north + Site.south) / 2 - Double(nz) * cell / 2
    static let edges: [Double] = [0, 2.5, 6, 11, 18, 28, 43, 66, 100, 145]
    static let lid = 150.0

    fileprivate static let row = 60
    fileprivate static let rows = nz + 4
    fileprivate static let slab = row * rows
    fileprivate static let total = slab * ny

    static let ground: [Float] = {
        var out = [Float](repeating: 0, count: (nx + 1) * (nz + 1))
        for j in 0...nz { for i in 0...nx { out[j * (nx + 1) + i] = Float(Site.height(west + Double(i) * cell, north + Double(j) * cell)) } }
        return out
    }()

    static func terrain(_ x: Double, _ z: Double) -> Double {
        let fx = limit((x - west) / cell, 0, Double(nx) - 1e-6), fz = limit((z - north) / cell, 0, Double(nz) - 1e-6)
        let i = Int(fx), j = Int(fz), a = Float(fx - Double(i)), b = Float(fz - Double(j))
        let w = nx + 1
        return ground.withUnsafeBufferPointer { g in
            let low = g[j * w + i] * (1 - a) + g[j * w + i + 1] * a
            let high = g[(j + 1) * w + i] * (1 - a) + g[(j + 1) * w + i + 1] * a
            return Double(low * (1 - b) + high * b)
        }
    }

    static let bite = SIMD4<Float>(8.7, 4.5, 0.6, 0)
    static func extinction(_ s: SIMD4<Float>) -> Double { Double((s * bite).sum()) }

    private(set) var revision = 0
    private(set) var empty = true
    private var gates = Site.gates.map { $0.kind == .ramp ? 1.0 : 0.0 }
    private var breaches = [SIMD4<Double>]()

    private let q: [UnsafeMutablePointer<Float>]
    private let mask: UnsafeMutablePointer<UInt8>
    private var has = [false, false, false, false]
    private let pool: UnsafeMutablePointer<Float>
    private let fx: UnsafeMutablePointer<Float>, fz: UnsafeMutablePointer<Float>
    private let bases: [UnsafeMutablePointer<Float>]
    private let gx: UnsafeMutablePointer<Float>, gz: UnsafeMutablePointer<Float>
    private let slope: [UnsafeMutablePointer<Float>]
    private let scale: UnsafeMutablePointer<Float>, inverse: UnsafeMutablePointer<Float>
    private let blowX: UnsafeMutablePointer<Float>, blowZ: UnsafeMutablePointer<Float>
    private let scratch: UnsafeMutablePointer<Float>
    private var nodes = [SIMD2<Float>](repeating: SIMD2(0, 0), count: Smoke.nodesX * Smoke.nodesZ)
    private var primed = false
    private var fresh = false
    private var parts = [Int](repeating: 1, count: Smoke.ny)
    private var calm = 0.01
    private var speed = 0.0
    private var ready = false
    private var planned: Plan?

    private final class Plan {
        let wait = DispatchGroup()
        var next: Smoke?
    }
    fileprivate static let nodesX = 13
    fileprivate static let nodesZ = 12
    private static let blocks = 18

    private init(blank: Bool) {
        pool = .allocate(capacity: Smoke.total * Smoke.blocks)
        let p = pool
        mask = .allocate(capacity: Smoke.ny * Smoke.rows)
        func part(_ i: Int) -> UnsafeMutablePointer<Float> { p + i * Smoke.total }
        q = (0..<4).map(part)
        fx = part(4)
        fz = part(5)
        bases = (7..<13).map(part)
        gx = part(13)
        gz = part(14)
        slope = [part(15), part(15) + 2 * Smoke.slab]
        scale = part(16)
        inverse = part(16) + Smoke.slab
        blowX = part(16) + 2 * Smoke.slab
        blowZ = part(16) + 3 * Smoke.slab
        scratch = part(17)
        if blank {
            pool.initialize(repeating: 0, count: Smoke.total * Smoke.blocks)
            mask.initialize(repeating: 0, count: Smoke.ny * Smoke.rows)
        }
    }

    convenience init(copying other: Smoke) {
        self.init(blank: false)
        pool.initialize(from: other.pool, count: Smoke.total * Smoke.blocks)
        mask.initialize(from: other.mask, count: Smoke.ny * Smoke.rows)
        revision = other.revision
        empty = other.empty
        gates = other.gates
        breaches = other.breaches
        has = other.has
        nodes = other.nodes
        primed = other.primed
        fresh = other.fresh
        parts = other.parts
        calm = other.calm
        speed = other.speed
        ready = other.ready
        planned = other.planned
    }

    convenience init() {
        self.init(blank: true)
        for j in -2..<(Smoke.rows - 2) { for i in -2..<(Smoke.row - 2) {
            let g = Smoke.floor(i, j)
            let s = (Smoke.lid - g) / Smoke.lid
            scale[Smoke.flat(i, j)] = Float(s)
            inverse[Smoke.flat(i, j)] = Float(1 / s)
        } }
    }

    deinit {
        pool.deallocate()
        mask.deallocate()
    }

    private enum Key: String, CodingKey { case revision, empty, gates, breaches, grids, mask, has, nodes, primed, calm }

    convenience init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: Key.self)
        revision = try box.decode(Int.self, forKey: .revision)
        empty = try box.decode(Bool.self, forKey: .empty)
        gates = try box.decode([Double].self, forKey: .gates)
        breaches = try box.decode([SIMD4<Double>].self, forKey: .breaches)
        let bits = try box.decode(Data.self, forKey: .mask)
        has = try box.decode([Bool].self, forKey: .has)
        nodes = unpack(try box.decode(Data.self, forKey: .nodes), SIMD2<Float>(0, 0))
        let layers = try box.decode([Data].self, forKey: .grids)
        guard gates.count == Site.gates.count, bits.count == Smoke.ny * Smoke.rows, has.count == 4, nodes.count == Smoke.nodesX * Smoke.nodesZ,
              layers.count == 4, layers.allSatisfy({ $0.isEmpty || $0.count == Smoke.total * MemoryLayout<Float>.stride }), revision >= 0, revision < 1 << 40 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unsound smoke"))
        }
        for (i, m) in bits.enumerated() { mask[i] = m }
        primed = try box.decode(Bool.self, forKey: .primed)
        calm = try box.decode(Double.self, forKey: .calm)
        for (n, data) in layers.enumerated() where !data.isEmpty {
            let flat = unpack(data, Float(0))
            for i in flat.indices { q[n][i] = flat[i] }
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(revision, forKey: .revision)
        try box.encode(empty, forKey: .empty)
        try box.encode(gates, forKey: .gates)
        try box.encode(breaches, forKey: .breaches)
        try box.encode(pack(UnsafeBufferPointer(start: mask, count: Smoke.ny * Smoke.rows)), forKey: .mask)
        try box.encode(has, forKey: .has)
        try box.encode(nodes.withUnsafeBufferPointer(pack), forKey: .nodes)
        try box.encode(primed, forKey: .primed)
        try box.encode(calm, forKey: .calm)
        try box.encode((0..<4).map { has[$0] ? pack(UnsafeBufferPointer(start: q[$0], count: Smoke.total)) : Data() }, forKey: .grids)
    }

    @inline(__always) private static func flat(_ i: Int, _ j: Int) -> Int { (j + 2) * row + i + 2 }
    @inline(__always) private static func at(_ i: Int, _ j: Int, _ k: Int) -> Int { k * slab + (j + 2) * row + i + 2 }

    private static func floor(_ i: Int, _ j: Int) -> Double {
        terrain(west + (Double(i) + 0.5) * cell, north + (Double(j) + 0.5) * cell)
    }

    private static let lift: [Float] = {
        var out = [Float](repeating: 0, count: slab)
        for j in -2..<(rows - 2) { for i in -2..<(row - 2) { out[flat(i, j)] = Float(floor(i, j)) } }
        return out
    }()

    func warm() {
        if !ready { prepare() }
        fresh = false
    }

    func plan(gates: [Int: Double], breaches: [SIMD4<Double>]) {
        var doors = self.gates
        for (g, amount) in gates where doors.indices.contains(g) { doors[g] = limit(amount, 0, 1) }
        let gaps = self.breaches + breaches, plan = Plan()
        plan.wait.enter()
        planned = plan
        DispatchQueue.global(qos: .userInitiated).async { [doors] in
            let next = Smoke()
            next.gates = doors
            next.breaches = gaps
            next.prepare()
            plan.next = next
            plan.wait.leave()
        }
    }

    func adopt() {
        guard let plan = planned else { return }
        plan.wait.wait()
        planned = nil
        guard let next = plan.next else { return }
        gates = next.gates
        breaches = next.breaches
        (pool + 7 * Smoke.total).update(from: next.pool + 7 * Smoke.total, count: 9 * Smoke.total)
        ready = true
        fresh = false
    }

    func open(gate: Int, _ amount: Double) {
        guard gates.indices.contains(gate), gates[gate] != amount else { return }
        gates[gate] = limit(amount, 0, 1)
        ready = false
    }

    func breach(x: Double, z: Double, width: Double, sill: Double) {
        breaches.append(SIMD4(x, z, width, sill))
        ready = false
    }

    private static func crossing(_ ax: Double, _ az: Double, _ bx: Double, _ bz: Double, _ w: Site.Wall) -> Double? {
        let rx = bx - ax, rz = bz - az, sx = w.to.x - w.from.x, sz = w.to.z - w.from.z
        let den = rx * sz - rz * sx
        guard abs(den) > 1e-9 else { return nil }
        let a = ((w.from.x - ax) * sz - (w.from.z - az) * sx) / den
        let b = ((w.from.x - ax) * rz - (w.from.z - az) * rx) / den
        return a >= 0 && a < 1 && b >= -0.02 && b <= 1.02 ? a : nil
    }

    private static func crossed(_ di: Int, _ dj: Int) -> [[(Int, Double)]] {
        var out = [[(Int, Double)]](repeating: [], count: slab)
        for j in 0...nz { for i in 0...nx {
            let x = west + (Double(i) + 0.5) * cell, z = north + (Double(j) + 0.5) * cell
            for (n, w) in Site.walls.enumerated() {
                if let a = crossing(x - Double(di) * cell, z - Double(dj) * cell, x, z, w) { out[flat(i, j)].append((n, a)) }
            }
        } }
        return out
    }

    private static let crossedX = crossed(1, 0), crossedZ = crossed(0, 1)

    private func porosity(_ met: [(Int, Double)], _ ax: Double, _ az: Double, _ bx: Double, _ bz: Double, _ k: Int, _ scale: Double) -> Double {
        if met.isEmpty { return 1 }
        var open = 1.0
        let low = Smoke.edges[k] * scale, high = Smoke.edges[k + 1] * scale
        for (n, a) in met {
            let w = Site.walls[n]
            let x = ax + (bx - ax) * a, z = az + (bz - az) * a
            var pass = limit((high - w.height) / (high - low), 0, 1)
            for (n, g) in Site.gates.enumerated() where gates[n] > 0 && hypot(g.at.x - x, g.at.z - z) < Smoke.cell {
                let tall = limit((min(high, 5) - low) / (high - low), 0, 1)
                pass = max(pass, gates[n] * tall * min(1, g.width / Smoke.cell))
            }
            for b in breaches where hypot(b.x - x, b.y - z) < max(Smoke.cell * 0.7, b.z / 2) {
                pass = max(pass, limit((high - b.w) / (high - low), 0, 1) * min(1, b.z / Smoke.cell))
            }
            open = min(open, pass)
        }
        return open
    }

    static func profile(_ above: Double) -> Double { log(max(0.05, above) / 0.03 + 1) / log(10 / 0.03 + 1) }

    private func prepare() {
        ready = true
        let nx = Smoke.nx, ny = Smoke.ny, nz = Smoke.nz, d = Smoke.cell
        var cx = [Double](repeating: 0, count: Smoke.total), cz = cx, cy = cx
        for b in bases { b.update(repeating: 0, count: Smoke.total) }
        gx.update(repeating: 0, count: Smoke.total)
        gz.update(repeating: 0, count: Smoke.total)
        slope[0].update(repeating: 0, count: 4 * Smoke.slab)
        func centre(_ i: Int, _ j: Int) -> (Double, Double) { (Smoke.west + (Double(i) + 0.5) * d, Smoke.north + (Double(j) + 0.5) * d) }
        for k in 0..<ny {
            let thick = Smoke.edges[k + 1] - Smoke.edges[k]
            let middle = (Smoke.edges[k + 1] + Smoke.edges[k]) / 2
            for j in 0...nz { for i in 0...nx {
                let here = centre(i, j), n = Smoke.at(i, j, k)
                let s = Double(scale[Smoke.flat(i, j)])
                if j < nz {
                    let west = centre(i - 1, j)
                    let mean = (s + Double(scale[Smoke.flat(i - 1, j)])) / 2
                    let open = porosity(Smoke.crossedX[Smoke.flat(i, j)], west.0, west.1, here.0, here.1, k, mean)
                    let area = open * d * thick * mean
                    cx[n] = area / d
                    gx[n] = Float(area / d)
                    bases[0][n] = Float(area * Smoke.profile(middle * mean))
                    if k < 2 {
                        let fall = Double(Smoke.lift[Smoke.flat(i - 1, j)] - Smoke.lift[Smoke.flat(i, j)]) / d
                        slope[0][n] = Float(area * 1.3 * (fall < 0 ? -1 : 1) * min(1, sqrt(abs(fall)) * 1.2) * (k == 0 ? 1 : 0.4))
                    }
                }
                if i < nx {
                    let north = centre(i, j - 1)
                    let mean = (s + Double(scale[Smoke.flat(i, j - 1)])) / 2
                    let open = porosity(Smoke.crossedZ[Smoke.flat(i, j)], north.0, north.1, here.0, here.1, k, mean)
                    let area = open * d * thick * mean
                    cz[n] = area / d
                    gz[n] = Float(area / d)
                    bases[4][n] = Float(area * Smoke.profile(middle * mean))
                    if k < 2 {
                        let fall = Double(Smoke.lift[Smoke.flat(i, j - 1)] - Smoke.lift[Smoke.flat(i, j)]) / d
                        slope[1][n] = Float(area * 1.3 * (fall < 0 ? -1 : 1) * min(1, sqrt(abs(fall)) * 1.2) * (k == 0 ? 1 : 0.4))
                    }
                }
                if i < nx && j < nz && k < ny - 1 {
                    let up = (Smoke.edges[k + 2] - Smoke.edges[k]) / 2 * s
                    cy[n] = 0.35 * d * d / up
                }
            } }
        }
        project(0, 1, 2, cx, cz, cy)
        project(3, 4, 5, cx, cz, cy)
    }

    private func project(_ bx: Int, _ bz: Int, _ by: Int, _ cx: [Double], _ cz: [Double], _ cy: [Double]) {
        let nx = Smoke.nx, ny = Smoke.ny, nz = Smoke.nz, row = Smoke.row, slab = Smoke.slab
        let ux = bases[bx], uz = bases[bz], uy = bases[by]
        var solved = [Double](repeating: 0, count: Smoke.total)
        var weight = solved, pull = solved
        for k in 0..<ny { for j in 0..<nz { for i in 0..<nx {
            let n = Smoke.at(i, j, k)
            let sum = cx[n] + cx[n + 1] + cz[n] + cz[n + row] + cy[n] + (k > 0 ? cy[n - slab] : 0)
            weight[n] = sum > 1e-9 ? 1 / sum : 0
            pull[n] = Double(ux[n + 1] - ux[n] + uz[n + row] - uz[n])
        } } }
        solved.withUnsafeMutableBufferPointer { p in weight.withUnsafeBufferPointer { weight in pull.withUnsafeBufferPointer { pull in
        cx.withUnsafeBufferPointer { cx in cz.withUnsafeBufferPointer { cz in cy.withUnsafeBufferPointer { cy in
            for pass in 0..<120 {
                var worst = 0.0
                for colour in 0..<2 { for k in 0..<ny { for j in 0..<nz {
                    var n = Smoke.at((colour + j + k) % 2, j, k)
                    let end = Smoke.at(nx, j, k)
                    while n < end {
                        var flow = cx[n] * p[n - 1] + cx[n + 1] * p[n + 1] + cz[n] * p[n - row] + cz[n + row] * p[n + row]
                        if k < ny - 1 { flow += cy[n] * p[n + slab] }
                        if k > 0 { flow += cy[n - slab] * p[n - slab] }
                        let change = (flow - pull[n]) * weight[n] - (weight[n] > 0 ? p[n] : 0)
                        p[n] += 1.75 * change
                        worst = max(worst, abs(change))
                        n += 2
                    }
                } } }
                if worst < 0.02 && pass > 10 { break }
            }
        } } } } } }
        let p = solved
        for k in 0..<ny { for j in 0...nz { for i in 0...nx {
            let n = Smoke.at(i, j, k)
            if j < nz { ux[n] += Float(cx[n] * (p[n - 1] - p[n])) }
            if i < nx { uz[n] += Float(cz[n] * (p[n - row] - p[n])) }
            if i < nx && j < nz && k < ny - 1 { uy[n] = Float(cy[n] * (p[n] - p[n + slab])) }
        } } }
    }

    fileprivate func emit(_ x: Double, _ y: Double, _ z: Double, _ amount: SIMD4<Float>, _ ledger: inout Fire.Ledger, above: Double? = nil) {
        let i = Int(((x - Smoke.west) / Smoke.cell).rounded(.down)), j = Int(((z - Smoke.north) / Smoke.cell).rounded(.down))
        let real = SIMD4<Double>(amount)
        ledger.emitted += real
        guard i >= 0, i < Smoke.nx, j >= 0, j < Smoke.nz else {
            ledger.blown += real
            return
        }
        let f = Smoke.flat(i, j)
        let h = (above ?? y - Smoke.terrain(x, z)) * Double(inverse[f])
        var k = 0
        while k < Smoke.ny - 1 && Smoke.edges[k + 1] <= h { k += 1 }
        let n = k * Smoke.slab + f
        let volume = Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k]) * Double(scale[f])
        let per = Float(1 / volume)
        if amount.x > 0 { q[0][n] += amount.x * per; has[0] = true }
        if amount.y > 0 { q[1][n] += amount.y * per; has[1] = true }
        if amount.z > 0 { q[2][n] += amount.z * per; has[2] = true }
        if amount.w > 0 { q[3][n] += amount.w * per / Float(airHeat); has[3] = true }
        let bit = UInt8(1) << UInt8(i / 8)
        let spot = k * Smoke.rows + j + 2
        mask[spot] |= bit
        empty = false
    }

    @inline(__always) private static func load(_ p: UnsafeMutablePointer<Float>, _ i: Int) -> Wide {
        UnsafeRawPointer(p + i).loadUnaligned(as: Wide.self)
    }
    @inline(__always) private static func save(_ p: UnsafeMutablePointer<Float>, _ i: Int, _ v: Wide) {
        UnsafeMutableRawPointer(p + i).storeBytes(of: v, as: Wide.self)
    }
    @inline(__always) private static func bend(_ a: Wide, _ b: Wide) -> Wide {
        let ab = a * b
        let s = ab / (a + b) * 2
        return s.replacing(with: 0, where: ab .<= 1e-20)
    }

    private func blow(_ wind: Fire.Wind) {
        let mx = Smoke.nodesX, mz = Smoke.nodesZ
        let pitch = 4 * Smoke.cell
        for n in 0..<(mx * mz) {
            let x = Smoke.west + Double(n % mx) * pitch, z = Smoke.north + Double(n / mx) * pitch
            nodes[n] = wind(Float(x), Float(Smoke.terrain(x, z) + 10), Float(z))
        }
        primed = true
    }

    private func spread() {
        let mx = Smoke.nodesX, mz = Smoke.nodesZ
        nodes.withUnsafeBufferPointer { v in
            for j in 0...Smoke.nz {
                let fz = Float(j) / 4 + 0.125
                let b = min(mz - 2, Int(fz)), t = min(1, fz - Float(b))
                for i in 0...Smoke.nx {
                    let g = Float(i) / 4 + 0.125
                    let a = min(mx - 2, Int(g)), s = min(1, g - Float(a))
                    let n = b * mx + a
                    let w = (v[n] * (1 - s) + v[n + 1] * s) * (1 - t) + (v[n + mx] * (1 - s) + v[n + mx + 1] * s) * t
                    blowX[Smoke.flat(i, j)] = w.x
                    blowZ[Smoke.flat(i, j)] = w.y
                }
            }
        }
    }

    fileprivate func step(_ dt: Double, _ sky: Fire.Sky, _ wind: Fire.Wind, _ ledger: inout Fire.Ledger) {
        guard !empty else { return }
        if !ready {
            prepare()
            fresh = false
        }
        if !primed || revision % 2 == 0 {
            blow(wind)
            calm = sky.lapse
            fresh = false
        }
        if !fresh { flow(dt) }
        revision += 1
        let grids = (0..<4).filter { has[$0] }.map { q[$0] }
        let slots = (0..<4).filter { has[$0] }
        let rough = Float(0.4 + 0.12 * speed)
        for k in 0..<Smoke.ny {
            let m = mask + k * Smoke.rows
            var used = false
            for r in 2..<(Smoke.nz + 2) where m[r] != 0 { used = true; break }
            if !used { continue }
            let slice = Float(dt / Double(parts[k]))
            let per = Float(1 / (Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k])))
            var out = SIMD4<Float>(0, 0, 0, 0)
            for _ in 0..<parts[k] {
                sweepX(grids, m, k, slice, per, rough, &out)
                sweepZ(grids, m, k, slice, per, rough, &out)
            }
            for (n, s) in slots.enumerated() { ledger.blown[s] += Double(out[n]) * (s == 3 ? airHeat : 1) }
        }
        rise(dt, sky, &ledger)
        if revision % 2 == 0 { clean(&ledger) }
    }

    private func flow(_ dt: Double) {
        fresh = true
        spread()
        let row = Smoke.row, slab = Smoke.slab
        var mean = SIMD2<Float>(0, 0)
        for v in nodes { mean += v }
        mean /= Float(nodes.count)
        speed = Double((mean * mean).sum().squareRoot())
        let drain = Float(max(0, 1 - speed / 5) * min(1, calm / 0.01))
        let a0 = bases[0], a1 = bases[1], b0 = bases[3], b1 = bases[4], bx = blowX, bz = blowZ
        let sx = slope[0], sz = slope[1], shrink = inverse, ux = fx, uz = fz
        for k in 0..<Smoke.ny {
            var top = Wide(repeating: 0)
            for r in 2...(Smoke.nz + 2) {
                let edge = r * row + 2
                for i in stride(from: 0, to: 56, by: 8) {
                    let f = edge + i, n = k * slab + f
                    let wx = Smoke.load(bx, f), wz = Smoke.load(bz, f)
                    var x = Smoke.load(a0, n) * wx + Smoke.load(b0, n) * wz
                    var z = Smoke.load(a1, n) * wx + Smoke.load(b1, n) * wz
                    if k < 2 && drain > 0 {
                        x += Smoke.load(sx, n) * drain
                        z += Smoke.load(sz, n) * drain
                    }
                    Smoke.save(ux, n, x)
                    Smoke.save(uz, n, z)
                    let thin = Smoke.load(shrink, f)
                    let px = x * thin, pz = z * thin
                    let xx = px * px, zz = pz * pz
                    let big = xx.replacing(with: zz, where: zz .> xx)
                    top = top.replacing(with: big, where: big .> top)
                }
            }
            let volume = Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k])
            parts[k] = max(1, Int((Double(top.max().squareRoot()) * dt / volume / 0.98).rounded(.up)))
        }
    }

    private static let trace: Float = 1e-6

    private func sweepX(_ grids: [UnsafeMutablePointer<Float>], _ m: UnsafeMutablePointer<UInt8>, _ k: Int, _ dt: Float, _ per: Float, _ rough: Float, _ out: inout SIMD4<Float>) {
        let u0 = fx + k * Smoke.slab, g0 = gx + k * Smoke.slab, inv = inverse
        let turn = dt * per, zero = Wide(repeating: 0), count = grids.count
        withUnsafeTemporaryAllocation(of: Float.self, capacity: 80 * 8) { w in
            let base = w.baseAddress!
            for r in 2..<(Smoke.nz + 2) where m[r] != 0 {
                let edge = r * Smoke.row + 2, at = k * Smoke.slab + edge
                let old = m[r]
                var grown = old
                for b in 0..<6 where old & (1 << UInt8(b)) != 0 {
                    for n in 0..<count {
                        if b < 5 && grids[n][at + 8 * b + 7] > Smoke.trace { grown |= 1 << UInt8(b + 1) }
                        if b > 0 && grids[n][at + 8 * b] > Smoke.trace { grown |= 1 << UInt8(b - 1) }
                    }
                }
                for n in 0..<count {
                    let bends = base + n * 160
                    let line = grids[n] + at
                    Smoke.save(bends, 0, zero)
                    for b in 0..<7 {
                        if b < 6 && grown & (1 << UInt8(b)) != 0 {
                            let c = Smoke.load(line, 8 * b)
                            Smoke.save(bends, 8 * b + 8, Smoke.bend(c - Smoke.load(line, 8 * b - 1), Smoke.load(line, 8 * b + 1) - c))
                        } else {
                            Smoke.save(bends, 8 * b + 8, zero)
                        }
                    }
                }
                for b in 0..<7 {
                    let i = 8 * b
                    let here = b < 6 && grown & (1 << UInt8(b)) != 0
                    let left = b > 0 && grown & (1 << UInt8(b - 1)) != 0
                    guard here || (left && b == 6) else {
                        for n in 0..<count { (base + n * 160 + 80)[i] = 0 }
                        continue
                    }
                    let u = Smoke.load(u0, edge + i)
                    let back = u .< 0
                    let size = u.replacing(with: -u, where: back)
                    let room = (1 - size * turn * Smoke.load(inv, edge + i)) * 0.5
                    let stir = Smoke.load(g0, edge + i) * rough
                    for n in 0..<count {
                        let bends = base + n * 160, flux = bends + 80
                        let line = grids[n] + at
                        let l = Smoke.load(line, i - 1), c = Smoke.load(line, i)
                        let west = l + room * Smoke.load(bends, i + 7)
                        let east = c - room * Smoke.load(bends, i + 8)
                        Smoke.save(flux, i, (u * west.replacing(with: east, where: back) - stir * (c - l)) * dt)
                        if b > 0 && !left { flux[i] = 0 }
                    }
                }
                for n in 0..<count {
                    let flux = base + n * 160 + 80
                    out[n] += (grown & 32 != 0 ? flux[Smoke.nx] : 0) - (grown & 1 != 0 ? flux[0] : 0)
                }
                for b in 0..<6 where grown & (1 << UInt8(b)) != 0 {
                    let i = 8 * b
                    let scale = Smoke.load(inv, edge + i) * per
                    for n in 0..<count {
                        let flux = base + n * 160 + 80, line = grids[n] + at
                        let v = Smoke.load(line, i) + (Smoke.load(flux, i) - Smoke.load(flux, i + 1)) * scale
                        Smoke.save(line, i, v.replacing(with: 0, where: v .< 1e-12))
                    }
                }
                m[r] = grown
            }
        }
    }

    private func sweepZ(_ grids: [UnsafeMutablePointer<Float>], _ m: UnsafeMutablePointer<UInt8>, _ k: Int, _ dt: Float, _ per: Float, _ rough: Float, _ out: inout SIMD4<Float>) {
        let row = Smoke.row, slab = k * Smoke.slab
        let u0 = fz + slab, g0 = gz + slab, inv = inverse
        let turn = dt * per, zero = Wide(repeating: 0), count = grids.count
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: Smoke.rows) { spread in
            for r in 0..<Smoke.rows { spread[r] = m[r] }
            for r in 2..<(Smoke.nz + 2) where m[r] != 0 {
                let missing = m[r] & ~(m[r - 1] & m[r + 1])
                if missing == 0 { continue }
                for b in 0..<6 where missing & (1 << UInt8(b)) != 0 {
                    for n in 0..<count where any(Smoke.load(grids[n], slab + r * row + 2 + 8 * b) .> Smoke.trace) {
                        spread[r - 1] |= 1 << UInt8(b)
                        spread[r + 1] |= 1 << UInt8(b)
                        break
                    }
                }
            }
            for r in 2..<(Smoke.nz + 2) { m[r] = spread[r] }
        }
        withUnsafeTemporaryAllocation(of: Wide.self, capacity: 8) { w in
            for b in 0..<6 {
                let bit = UInt8(1) << UInt8(b)
                for i in 0..<8 { w[i] = zero }
                var previous = false
                for r in 2...(Smoke.nz + 2) {
                    let now = r < Smoke.nz + 2 && m[r] & bit != 0
                    if !previous && !now { continue }
                    let e = r * row + 2 + 8 * b
                    let moves = (previous && now) || r == 2 || r == Smoke.nz + 2
                    let u = Smoke.load(u0, e)
                    let back = u .< 0
                    let size = u.replacing(with: -u, where: back)
                    let room = (1 - size * turn * Smoke.load(inv, e)) * 0.5
                    let stir = Smoke.load(g0, e) * rough
                    let scale = Smoke.load(inv, e - row) * per
                    for n in 0..<count {
                        let a = grids[n] + slab
                        let l = Smoke.load(a, e - row), c = Smoke.load(a, e)
                        let step = c - l
                        let bent = now ? Smoke.bend(step, Smoke.load(a, e + row) - c) : zero
                        var flow = zero
                        if moves {
                            let north = l + room * w[n + 4]
                            let south = c - room * bent
                            flow = (u * north.replacing(with: south, where: back) - stir * step) * dt
                        }
                        if previous {
                            let v = l + (w[n] - flow) * scale
                            Smoke.save(a, e - row, v.replacing(with: 0, where: v .< 1e-12))
                        }
                        if r == 2 { out[n] -= flow.sum() }
                        if r == Smoke.nz + 2 { out[n] += flow.sum() }
                        w[n] = flow
                        w[n + 4] = bent
                    }
                    previous = now
                }
            }
        }
    }

    private func rise(_ dt: Double, _ sky: Fire.Sky, _ ledger: inout Fire.Ledger) {
        let ny = Smoke.ny, slab = Smoke.slab, rows = Smoke.rows
        let area = Float(Smoke.cell * Smoke.cell), step = Float(dt)
        let wash = 8.4e-5 * pow(sky.rain, 0.79)
        var keep = [SIMD4<Float>](repeating: SIMD4(1, 1, 1, 1), count: ny), mix = [Float](repeating: 0, count: ny)
        var thick = [Float](repeating: 0, count: ny)
        for k in 0..<ny {
            thick[k] = Float(Smoke.edges[k + 1] - Smoke.edges[k])
            let low = k == 0 ? 0.002 / Smoke.edges[1] : 0
            let fine = Float(exp(-(wash + low) * dt)), dusty = Float(exp(-(wash * 6 + (k == 0 ? 0.03 / Smoke.edges[1] : 0)) * dt))
            keep[k] = SIMD4(fine, fine, dusty, 1)
            if k < ny - 1 {
                let z = Smoke.edges[k + 1]
                let stir = 0.4 * 0.08 * speed * z * exp(-z / 45) / (1 + 25 * sky.lapse) + 0.08
                mix[k] = Float(stir / ((Smoke.edges[k + 2] - Smoke.edges[k]) / 2)) * area * step
            }
        }
        let settle: Float = 0.03 * area * step
        let lapse = Float(sky.lapse * dt)
        let push = Float(2 * 9.81 * 9 / (sky.temperature + kelvin))
        var gone = SIMD4<Double>(repeating: 0), lost = SIMD4<Double>(repeating: 0)
        let blank = Wide(repeating: 0)
        let heat = q[3], warm = has[3], wx = bases[2], wz = bases[5], bx = blowX, bz = blowZ, size = scale, inverse = self.inverse
        let grids = (0..<4).filter { has[$0] }
        let masks = mask
        let fades = grids.map { n in keep.map { $0[n] } }
        let bulk = thick.map { $0 * area }
        withUnsafeTemporaryAllocation(of: Wide.self, capacity: ny * 5) { w in
            let up = w.baseAddress!, down = up + ny, c = down + ny, den = c + ny, y = den + ny
            for r in 2..<(Smoke.nz + 2) {
                for b in 0..<6 {
                    let bit = UInt8(1) << UInt8(b)
                    var most = -1
                    var k = ny - 1
                    while k >= 0 { if masks[k * rows + r] & bit != 0 { most = k; break }; k -= 1 }
                    if most < 0 { continue }
                    let count = min(ny, most + 3)
                    let f = r * Smoke.row + 2 + 8 * b
                    let s = Smoke.load(size, f), inv = Smoke.load(inverse, f)
                    let gx = Smoke.load(bx, f), gz = Smoke.load(bz, f)
                    var before = blank, chill = blank
                    for k in 0..<count {
                        let n = k * slab + f
                        var v = Smoke.load(wx, n) * gx + Smoke.load(wz, n) * gz
                        if warm {
                            let hot = Smoke.load(heat, n)
                            let safe = hot.replacing(with: 0, where: hot .< 0)
                            let raw = (safe * push).squareRoot()
                            let lift = raw.replacing(with: 14, where: raw .> 14)
                            v += lift * area
                            let left = hot - lift * lapse
                            let kept = left.replacing(with: 0, where: left .< 0)
                            Smoke.save(heat, n, kept)
                            chill += (hot - kept) * bulk[k]
                        }
                        let falling = v .< 0
                        let stir = k < count - 1 ? mix[k] * inv : blank
                        let last = k == count - 1 && count < ny
                        up[k] = last ? blank : v.replacing(with: 0, where: falling) * step + stir
                        down[k] = k < count - 1 ? blank.replacing(with: -v, where: falling) * step + stir : blank
                        let volume = s * bulk[k]
                        let lower = k > 0 ? up[k - 1] : blank
                        den[k] = 1 / (volume + up[k] + (k > 0 ? down[k - 1] : blank) - lower * before)
                        c[k] = down[k] * den[k]
                        before = c[k]
                    }
                    if warm { lost.w += Double((chill * s).sum()) }
                    for (slot, n) in grids.enumerated() {
                        let g = q[n]
                        var past = blank, under = blank, shed = blank
                        for k in 0..<count {
                            let old = Smoke.load(g, k * slab + f)
                            let volume = s * bulk[k]
                            let kept = old * fades[slot][k]
                            shed += (old - kept) * volume
                            var right = kept * volume
                            if n == 2 {
                                if k > 0 { right -= under }
                                if k < count - 1 {
                                    under = Smoke.load(g, (k + 1) * slab + f) * settle
                                    right += under
                                }
                            }
                            past = (right + (k > 0 ? up[k - 1] * past : blank)) * den[k]
                            y[k] = past
                        }
                        if n < 3 { lost[n] += Double(shed.sum()) }
                        var over = blank
                        var k = count - 1
                        while k >= 0 {
                            over = y[k] + (k < count - 1 ? c[k] * over : blank)
                            Smoke.save(g, k * slab + f, over.replacing(with: 0, where: over .< 1e-12))
                            if k == ny - 1 { gone[n] += Double((over * up[k]).sum()) }
                            masks[k * rows + r] |= bit
                            k -= 1
                        }
                    }
                }
            }
        }
        gone.w *= airHeat
        lost.w *= airHeat
        ledger.blown += gone
        ledger.settled += lost
    }

    private func clean(_ ledger: inout Fire.Ledger) {
        let slots = (0..<4).filter { has[$0] }
        let size = scale
        var sum = SIMD4<Double>(repeating: 0)
        var most = SIMD4<Float>(0, 0, 0, 0)
        for k in 0..<Smoke.ny {
            let volume = Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k])
            for r in 2..<(Smoke.nz + 2) {
                let at = k * Smoke.rows + r
                let old = mask[at]
                if old == 0 { continue }
                for b in 0..<6 where old & (1 << UInt8(b)) != 0 {
                    let f = r * Smoke.row + 2 + 8 * b, n = k * Smoke.slab + f
                    var keep = false
                    for s in slots where (!keep || most[s] == 0) && any(Smoke.load(q[s], n) .>= Smoke.least[s]) {
                        keep = true
                        most[s] = 1
                    }
                    if keep { continue }
                    for s in slots {
                        sum[s] += Double((Smoke.load(q[s], n) * Smoke.load(size, f)).sum()) * volume
                        Smoke.save(q[s], n, Wide(repeating: 0))
                    }
                    mask[at] &= ~(1 << UInt8(b))
                }
            }
        }
        for s in slots where most[s] == 0 {
            for k in 0..<Smoke.ny {
                let volume = Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k])
                for r in 2..<(Smoke.nz + 2) where mask[k * Smoke.rows + r] != 0 {
                    for i in 0..<Smoke.nx {
                        let f = r * Smoke.row + 2 + i
                        sum[s] += Double(q[s][k * Smoke.slab + f] * size[f]) * volume
                        q[s][k * Smoke.slab + f] = 0
                    }
                }
            }
            has[s] = false
        }
        sum.w *= airHeat
        ledger.settled += sum
        empty = !has.contains(true)
    }

    private static let least = SIMD4<Float>(2e-5, 2e-5, 2e-5, 0.15)

    var held: SIMD4<Double> {
        var sum = SIMD4<Double>(repeating: 0)
        for n in 0..<4 where has[n] {
            for k in 0..<Smoke.ny {
                let volume = Smoke.cell * Smoke.cell * (Smoke.edges[k + 1] - Smoke.edges[k])
                for j in 0..<Smoke.nz { for i in 0..<Smoke.nx {
                    sum[n] += Double(q[n][Smoke.at(i, j, k)] * scale[Smoke.flat(i, j)]) * volume
                } }
            }
        }
        sum.w *= airHeat
        return sum
    }

    func sample(_ x: Double, _ y: Double, _ z: Double) -> SIMD4<Float> {
        if empty { return SIMD4(0, 0, 0, 0) }
        let gx = (x - Smoke.west) / Smoke.cell - 0.5, gz = (z - Smoke.north) / Smoke.cell - 0.5
        guard gx > -1, gz > -1, gx < Double(Smoke.nx), gz < Double(Smoke.nz) else { return SIMD4(0, 0, 0, 0) }
        let i = Int(gx.rounded(.down)), j = Int(gz.rounded(.down))
        let a = Float(gx - Double(i)), b = Float(gz - Double(j))
        let ground = Smoke.terrain(x, z)
        let h = max(0, (y - ground) * Smoke.lid / (Smoke.lid - ground))
        if h > 145 { return SIMD4(0, 0, 0, 0) }
        var k = 0
        while k < Smoke.ny - 1 && h > (Smoke.edges[k + 1] + Smoke.edges[k + 2 > Smoke.ny ? Smoke.ny : k + 2]) / 2 { k += 1 }
        let here = (Smoke.edges[k] + Smoke.edges[k + 1]) / 2
        var t: Float = 0
        if k < Smoke.ny - 1 {
            let above = (Smoke.edges[k + 1] + Smoke.edges[k + 2]) / 2
            t = Float(limit((h - here) / (above - here), 0, 1))
        }
        let n = Smoke.at(i, j, k)
        let wa = (1 - a) * (1 - b), wb = a * (1 - b), wc = (1 - a) * b, wd = a * b
        var out = SIMD4<Float>(0, 0, 0, 0)
        for s in 0..<4 where has[s] {
            let p = q[s]
            var v = p[n] * wa + p[n + 1] * wb + p[n + Smoke.row] * wc + p[n + Smoke.row + 1] * wd
            if t > 0 {
                let m = n + Smoke.slab
                let w = p[m] * wa + p[m + 1] * wb + p[m + Smoke.row] * wc + p[m + Smoke.row + 1] * wd
                v += (w - v) * t
            }
            out[s] = v
        }
        return out
    }

    fileprivate func depth(_ a: Point, _ b: Point) -> Double {
        if empty { return 0 }
        let d = b - a
        let length = (d * d).sum().squareRoot()
        guard length > 0 else { return 0 }
        let n = max(1, Int((length / 3).rounded(.up)))
        var sum = 0.0
        for i in 0..<n {
            let p = a + d * ((Double(i) + 0.5) / Double(n))
            sum += Smoke.extinction(sample(p.x, p.y, p.z))
        }
        return sum * length / Double(n)
    }

    func fill(_ out: inout [SIMD4<Float>]) {
        let count = Smoke.nx * Smoke.ny * Smoke.nz
        if out.count != count { out = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 0), count: count) }
        var o = 0
        for k in 0..<Smoke.ny { for j in 0..<Smoke.nz {
            var n = Smoke.at(0, j, k)
            for _ in 0..<Smoke.nx {
                out[o] = SIMD4(q[0][n], q[1][n], q[2][n], q[3][n])
                o += 1
                n += 1
            }
        } }
    }
}
