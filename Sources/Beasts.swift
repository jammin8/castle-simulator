import Foundation

final class Beasts {
    typealias Vec = SIMD3<Double>
    typealias Spot = Site.Spot

    static let rate = 60.0
    static let dt = 1.0 / rate
    static let gravity = 9.81
    static let air = 1.2
    static let edge = 380.0
    static let bounds = 300.0
    static let gap = 4.0

    enum Kind: Int, Codable, CaseIterable, Sendable {
        case dragon, herald, eagle, troll, warden
        var flies: Bool { self == .dragon || self == .herald || self == .eagle }
    }

    enum Side: Int, Codable, Sendable { case ember, tide, wild }

    enum Act: Int, Codable, CaseIterable, Sendable {
        case away, asleep, perched, launch, cruise, soar, scout, dive, pass, climb, duel, landing, run, load, fall, downed
        case idle, walk, push, batter, hurl, maul, tear, panic, dead, gone
        var airborne: Bool { [.cruise, .soar, .scout, .dive, .pass, .climb, .duel, .landing, .fall].contains(self) }
        var present: Bool { self != .away && self != .gone }
        var active: Bool { present && self != .dead && self != .asleep }
    }

    enum Aim: Codable, Equatable {
        case scout(Spot), protect(Spot), harass(Spot), burn(Spot), snatch(Spot), tear(engine: Int), wreck(wall: Int, at: Spot)
        case hunt(Int), carry(from: Spot, to: Spot), push(engine: Int, to: Spot), batter(gate: Int), hurl(Spot), march(Spot), rest, leave
    }

    enum Target: Codable, Equatable { case body(Int), building(Int), engine(Int), wall(Int), gate(Int), beast(Int) }

    enum Reason: String, Codable, Sendable { case willing, unwilling, tired, hurt, afraid, proud, danger, weather, sunlight, cannot, absent, neutral, pestered }

    enum Progress: Codable, Equatable { case sent, delayed(until: Double), accepted, done, refused(Reason), left, replaced }

    enum Missile: Int, Codable, CaseIterable, Sendable { case arrow, fireArrow, bolt, net }

    struct Frame {
        var mass, span, area, lift, drag, efficiency, power, flap, loadMax, bankMax, roll, beat, stamina: Double
        var belly, stand, reach, dive, orbit, tough, back, under, nerve, retreats, bodyArea, height, radius, pace, strength, sight: Double
        var aspect: Double { span * span / max(area, 1e-9) }
        var induced: Double { 1 / (.pi * efficiency * max(aspect, 1e-9)) }
        var stall: Double { (2 * mass * Beasts.gravity / (Beasts.air * area * lift)).squareRoot() }
        var glideSpeed: Double { (2 * mass * Beasts.gravity / (Beasts.air * area) * (induced / drag).squareRoot()).squareRoot() }
        var glide: Double { 0.5 / (drag * induced).squareRoot() }
    }

    static let frames: [Frame] = [
        Frame(mass: 2600, span: 24, area: 78, lift: 1.9, drag: 0.034, efficiency: 0.82, power: 150_000, flap: 14, loadMax: 2.6, bankMax: 0.96, roll: 0.9, beat: 0.75, stamina: 170,
              belly: 1.6, stand: 2.2, reach: 7, dive: 38, orbit: 85, tough: 34_000, back: 95, under: 42, nerve: 0.8, retreats: 2, bodyArea: 11, height: 4.5, radius: 3, pace: 2.2, strength: 0.12, sight: 260),
        Frame(mass: 420, span: 12, area: 22, lift: 1.8, drag: 0.036, efficiency: 0.8, power: 23_000, flap: 15.5, loadMax: 3, bankMax: 1.05, roll: 1.6, beat: 1.2, stamina: 260,
              belly: 0.9, stand: 1.4, reach: 4.5, dive: 38, orbit: 52, tough: 4200, back: 22, under: 14, nerve: 0.62, retreats: 2, bodyArea: 3.2, height: 2.8, radius: 1.5, pace: 1.6, strength: 0.06, sight: 190),
        Frame(mass: 210, span: 9.6, area: 13.6, lift: 1.65, drag: 0.037, efficiency: 0.86, power: 11_500, flap: 16, loadMax: 3.6, bankMax: 1.12, roll: 2.3, beat: 1.55, stamina: 240,
              belly: 0.7, stand: 1.1, reach: 3.6, dive: 46, orbit: 46, tough: 2600, back: 9, under: 8, nerve: 0.55, retreats: 2, bodyArea: 1.7, height: 2.2, radius: 1.1, pace: 1.2, strength: 0.05, sight: 300),
        Frame(mass: 1100, span: 0, area: 0, lift: 0, drag: 0, efficiency: 0, power: 6000, flap: 0, loadMax: 0, bankMax: 0, roll: 0, beat: 0, stamina: 420,
              belly: 0, stand: 0, reach: 4.2, dive: 0, orbit: 0, tough: 16_000, back: 40, under: 34, nerve: 0.7, retreats: 2, bodyArea: 5.5, height: 3.9, radius: 1.4, pace: 1.7, strength: 0.09, sight: 60),
        Frame(mass: 9000, span: 0, area: 0, lift: 0, drag: 0, efficiency: 0, power: 14_000, flap: 0, loadMax: 0, bankMax: 0, roll: 0, beat: 0, stamina: 1500,
              belly: 0, stand: 0, reach: 6.5, dive: 0, orbit: 0, tough: 120_000, back: 230, under: 230, nerve: 0.85, retreats: 1, bodyArea: 26, height: 11, radius: 2.2, pace: 1.05, strength: 0.2, sight: 80),
    ]

    struct Body: Codable, Equatable {
        var id: Int
        var ember: Bool
        var x: Double
        var z: Double
        var men: Double
        var up = 0.0
        var radius = 6.0
        var cover = 0.0
        var spears = 0.3
        var bows = 0.0
        var spread = 0.0
    }

    struct Engine: Codable, Equatable {
        var id: Int
        var ember: Bool
        var x: Double
        var z: Double
        var mass = 3000.0
        var height = 4.0
        var shoots = false
    }

    struct Flame: Codable, Equatable {
        var x: Double
        var z: Double
        var radius: Double
        var heat: Double
    }

    struct Field {
        var wind = Vec(4, 0, 2)
        var gust = 0.3
        var rain = 0.0
        var dark = 0.7
        var sun = 0.0
        var storm = 0.0
        var night = 0.0
        var bodies: [Body] = []
        var engines: [Engine] = []
        var fires: [Flame] = []
        var walls = [Double](repeating: 1, count: Site.walls.count)
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var breaches: [Spot] = []
        var flow: ((Vec) -> SIMD2<Double>)? = nil
    }

    struct Scar: Codable, Equatable {
        var place: Vec
        var size: Double
    }

    struct Gait {
        var go, stop, turn, twist, head: Double
    }

    static let gaits = [
        Gait(go: 5.5, stop: 5, turn: 0.7, twist: 1.2, head: 1.6), Gait(go: 5.5, stop: 5, turn: 1.3, twist: 3, head: 2.6), Gait(go: 5.5, stop: 5, turn: 1.8, twist: 5, head: 3.4),
        Gait(go: 0.75, stop: 1, turn: 0.75, twist: 1.5, head: 1.6), Gait(go: 0.46, stop: 0.62, turn: 0.23, twist: 0.3, head: 0.5),
    ]

    struct Tower: Codable, Equatable {
        var x: Double
        var z: Double
        var radius: Double
        var height: Double
    }

    struct Envoy: Codable, Equatable {
        var name: String
        var skill: Double
        var x: Double
        var z: Double
    }

    struct Petition: Codable, Equatable {
        var id: Int
        var beast: Int
        var aim: Aim
        var skill: Double
        var side: Side
        var sentAt: Double
        var arrives: Double
        var progress = Progress.sent
    }

    struct Creature: Codable, Equatable {
        var id: Int
        var kind: Kind
        var name: String
        var side: Side
        var position = Vec(0, 0, 0)
        var velocity = Vec(0, 0, 0)
        var yaw = 0.0
        var pitch = 0.0
        var bank = 0.0
        var lift = 0.0
        var effort = 0.0
        var tuck = 0.0
        var brake = 0.0
        var load = 1.0
        var phase = 0.0
        var gait = 0.0
        var headYaw = 0.0
        var headPitch = 0.0
        var health = 1.0
        var left = 0.0
        var right = 0.0
        var net = 0.0
        var alight = 0.0
        var fatigue = 0.0
        var breath = 1.0
        var jet = 0.0
        var fear = 0.0
        var temper = 0.5
        var trust = 0.5
        var act = Act.away
        var since = 0.0
        var aim: Aim? = nil
        var petition: Int? = nil
        var home = Vec(0, 0, 0)
        var goal = Vec(0, 0, 0)
        var heading = Vec(0, 0, -1)
        var stage = 0
        var passes = 0
        var turn = 1.0
        var mark: Target? = nil
        var foe: Int? = nil
        var cargo = 0
        var cargoBody: Int? = nil
        var ready = 0.0
        var strikeAt = 0.0
        var whimAt = 0.0
        var veer = 0.0
        var veerUntil = 0.0
        var sinkLimit = -99.0
        var slow = 0.0
        var stalled = false
        var routs = 0
        var leaving = false
        var arrives = 0.0
        var warned = false
        var routAt = -99.0
        var stageAt = 0.0
        var shaken = 0.0
        var line = Vec(0, 0, -1)
        var landingStage = 0
        var exit = Vec(0, 0, 0)
        var way = Vec(0, 0, 0)
        var spin = 0.0
        var sag = 0.0
        var give = 0.0
        var rolling = 0.0
        var spiral = false
        var tookOff = -99.0
        var lineAt = -99.0
        var lookYaw = 0.0
        var lookPitch = 0.0
        var flame = 0.0
        var jaw = 0.0
        var touch = 0.0
        var spread = 0.0
        var sunk = false
        var stone = 0.0
        var scars: [Scar] = []

        var fit: Bool { act.active && health > 0 }
        var wing: Double { 1 - 0.325 * (left + right) }
    }

    struct Event: Codable, Equatable {
        enum Kind: Int, Codable, CaseIterable, Sendable {
            case omen, arrival, accepted, delayed, refused, left, roused, cry, wash, scatter, snatch, drop, lift, deliver, spears
            case engineHit, wallHit, gateHit, push, flameStart, flameEnd, scorch, stoneThrown, stoneLands, clash, wounded
            case stall, crash, takeoff, landing, driven, netted, panic, killed, sunburn, burning, report
        }
        var serial = 0
        var tick = 0
        var kind: Kind
        var beast: Int
        var position: Vec
        var direction = Vec(0, 0, 0)
        var mass = 0.0
        var speed = 0.0
        var men = 0.0
        var shock = 0.0
        var radius = 0.0
        var target: Target? = nil
        var reason: Reason? = nil
        var time: Double { Double(tick) * Beasts.dt }
        var momentum: Double { mass * speed }
        var energy: Double { 0.5 * mass * speed * speed }
    }

    struct Sighting: Codable, Equatable {
        var body: Int
        var x: Double
        var z: Double
        var men: Double
        var confidence: Double
    }

    struct Report: Codable, Equatable {
        var beast: Int
        var side: Side
        var seenAt: Double
        var sightings: [Sighting]
    }

    struct Shot: Codable, Equatable {
        var missile: Missile
        var beast: Int
        var from: Vec
        var aimed: Vec
        var count: Int
        var skill: Double
        var lands: Double
    }

    struct Stone: Codable, Equatable {
        var beast: Int
        var from: Vec
        var velocity: Vec
        var born: Double
        var mass: Double
        func position(_ time: Double) -> Vec {
            let t = max(0, time - born)
            return from + velocity * t - Vec(0, 0.5 * Beasts.gravity * t * t, 0)
        }
    }

    struct Light: Codable, Equatable {
        var position: Vec
        var radius: Double
        var power: Double
        var until: Double
    }

    struct Wood: Codable, Equatable {
        var anger = [0.0, 0.0]
        var favour = [0.0, 0.0]
        var foe: Side? = nil
        var wakes: Double? = nil
    }

    enum Deed { case burned(by: Side, share: Double), felled(by: Side, share: Double), spared(by: Side, minutes: Double), addressed(by: Side, skill: Double) }

    struct Jet {
        var beast: Int
        var position: Vec
        var direction: Vec
        var halfAngle: Double
        var reach: Double
        var heat: Double
        var remaining: Double
    }

    struct Wash {
        var beast: Int
        var position: Vec
        var radius: Double
        var speed: Double
        var dust: Double
    }

    struct Push {
        var beast: Int
        var engine: Int
        var force: Vec
    }

    struct Pose {
        var id: Int
        var kind: Kind
        var act: Act
        var actTime: Double
        var visible: Bool
        var position: Vec
        var velocity: Vec
        var orientation: SIMD4<Double>
        var yaw, pitch, bank: Double
        var wingPhase, wingLoad, wingSpread, flapStrength: Double
        var gaitPhase, gaitSpeed: Double
        var headYaw, headPitch, jaw: Double
        var leftWing, rightWing, health, net, alight, fatigue: Double
        var carrying: Int
        var stalled: Bool
        var breath = 0.0
        var ground = 0.0
        var touch = 0.0
        var aim: Vec? = nil
        var hits: [Scar] = []
        var strikeAge = 99.0
        var strikeEvery = 0.0
        var petrify = 0.0
        var variant = 0
    }

    struct Odds {
        var chance: Double
        var time: Double
        var energy: Double
        var distance: Double
    }

    struct State: Codable, Equatable {
        var tick = 0
        var dice: UInt64
        var gustSeed: Double
        var creatures: [Creature] = []
        var petitions: [Petition] = []
        var nextPetition = 1
        var shots: [Shot] = []
        var stones: [Stone] = []
        var lights: [Light] = []
        var wood = Wood()
        var events: [Event] = []
        var reports: [Report] = []
        var serial = 0
        var walls = [Double](repeating: 1, count: Site.walls.count)
        var breaches: [Spot] = []
    }

    struct Entry: Codable, Equatable {
        var kind: Kind
        var name: String
        var arrives: Double
        var temper: Double
        var trust: Double
    }

    static let roster: [Entry] = [
        Entry(kind: .dragon, name: "Old Skarn", arrives: 1500, temper: 0.75, trust: 0.4),
        Entry(kind: .herald, name: "First Herald", arrives: 700, temper: 0.6, trust: 0.75),
        Entry(kind: .herald, name: "Second Herald", arrives: 706, temper: 0.5, trust: 0.75),
        Entry(kind: .herald, name: "Third Herald", arrives: 712, temper: 0.55, trust: 0.75),
        Entry(kind: .eagle, name: "Ardry", arrives: 1300, temper: 0.65, trust: 0.55),
        Entry(kind: .eagle, name: "Keth", arrives: 1304, temper: 0.55, trust: 0.55),
        Entry(kind: .eagle, name: "Morrow", arrives: 1308, temper: 0.6, trust: 0.5),
        Entry(kind: .troll, name: "Drub", arrives: 60, temper: 0.6, trust: 0.6),
        Entry(kind: .troll, name: "Mott", arrives: 62, temper: 0.5, trust: 0.6),
        Entry(kind: .troll, name: "Skell", arrives: 64, temper: 0.7, trust: 0.55),
        Entry(kind: .troll, name: "Hod", arrives: 66, temper: 0.45, trust: 0.65),
        Entry(kind: .warden, name: "Old Hornbeam", arrives: 0, temper: 0.35, trust: 0.4),
        Entry(kind: .warden, name: "Black Alder", arrives: 0, temper: 0.5, trust: 0.35),
        Entry(kind: .warden, name: "Bent Yew", arrives: 0, temper: 0.4, trust: 0.4),
    ]

    static let roosts = [Spot(-62, 86), Spot(60, 88), Spot(-12, -150), Spot(-128, -28), Spot(128, -62), Spot(-200, 60), Spot(200, 40), Spot(0, 190), Spot(0, -240)]
    static let oldWood = Spot(-104, 44)

    private(set) var state: State
    let relief: Relief
    private let seed: UInt64
    private let entries: [Entry]
    private var field = Field()
    private var gliding = false

    init(seed: UInt64, roster: [Entry] = Beasts.roster, relief: Relief = Relief()) {
        self.seed = seed
        self.relief = relief
        entries = roster
        state = State(dice: seed, gustSeed: 0)
        restart()
    }

    private init(_ o: Beasts) {
        seed = o.seed
        relief = o.relief.twin()
        entries = o.entries
        state = o.state
        field = o.field
        field.flow = nil
    }

    func twin() -> Beasts { Beasts(self) }

    var time: Double { Double(state.tick) * Beasts.dt }
    var creatures: [Creature] { state.creatures }
}

extension Beasts {
    final class Relief {
        private static let siteGrid = Grid(Site.height)
        private let grid: Grid
        private var solid: [Float]
        private var peaks: [Float] = []
        private static let cell = 6
        private static let wide = Grid.columns / cell + 1, deep = Grid.rows / cell + 1
        private let towers: [Tower]
        private let raise: Bool

        struct Grid {
            static let west = Int(Site.west), north = Int(Site.north)
            static let columns = Int(Site.east - Site.west) + 1, rows = Int(Site.south - Site.north) + 1
            static let far = 520.0, step = 5.0, side = 209
            var near: [Float]
            var wide: [Float]
            let height: (Double, Double) -> Double
            init(_ height: @escaping (Double, Double) -> Double) {
                self.height = height
                near = []
                wide = []
                near.reserveCapacity(Grid.columns * Grid.rows)
                for j in 0..<Grid.rows { for i in 0..<Grid.columns { near.append(Float(height(Double(Grid.west + i), Double(Grid.north + j)))) } }
                for j in 0..<Grid.side { for i in 0..<Grid.side { wide.append(Float(height(-Grid.far + Double(i) * Grid.step, -Grid.far + Double(j) * Grid.step))) } }
            }
        }

        static let towers: [Tower] = {
            var out = [Tower]()
            for w in Site.walls where w.ring == .outer { out.append(Tower(x: w.from.x, z: w.from.z, radius: 5, height: w.height + 6)) }
            for g in Site.gates where g.kind == .gate && g.ring == .outer {
                for s in [-1.0, 1] { out.append(Tower(x: g.at.x + s * (g.width / 2 + 3.4), z: g.at.z, radius: 3.2, height: 12)) }
            }
            return out
        }()

        init(height: ((Double, Double) -> Double)? = nil, towers: [Tower] = Relief.towers, keepHeight: Double = 26) {
            grid = height.map { Grid($0) } ?? Relief.siteGrid
            self.towers = towers
            raise = keepHeight > 0
            solid = grid.near
            keep = keepHeight
            build([Double](repeating: 1, count: Site.walls.count))
        }

        private let keep: Double

        private init(_ o: Relief) {
            grid = o.grid
            solid = o.solid
            peaks = o.peaks
            towers = o.towers
            raise = o.raise
            keep = o.keep
        }

        func twin() -> Relief { Relief(self) }

        func build(_ standing: [Double]) {
            solid = grid.near
            func paint(_ x0: Double, _ z0: Double, _ x1: Double, _ z1: Double, _ value: (Double, Double) -> Double?) {
                let a = max(0, Int(x0) - Grid.west - 1), b = min(Grid.columns - 1, Int(x1) - Grid.west + 1)
                let c = max(0, Int(z0) - Grid.north - 1), d = min(Grid.rows - 1, Int(z1) - Grid.north + 1)
                guard a <= b, c <= d else { return }
                for j in c...d { for i in a...b {
                    if let v = value(Double(Grid.west + i), Double(Grid.north + j)) { solid[j * Grid.columns + i] = max(solid[j * Grid.columns + i], Float(v)) }
                } }
            }
            for w in Site.walls {
                let share = standing.indices.contains(w.id) ? standing[w.id] : 1
                guard share > 0.05 else { continue }
                let half = w.thickness / 2 + 1.6
                paint(min(w.from.x, w.to.x) - half, min(w.from.z, w.to.z) - half, max(w.from.x, w.to.x) + half, max(w.from.z, w.to.z) + half) { x, z in
                    guard Site.distance(Spot(x, z), w.from, w.to) <= half else { return nil }
                    let p = Relief.nearest(x, z, w)
                    return self.ground(p.x, p.z) + w.height * share + 0.4
                }
            }
            for t in towers {
                let base = ground(t.x, t.z)
                paint(t.x - t.radius - 1, t.z - t.radius - 1, t.x + t.radius + 1, t.z + t.radius + 1) { x, z in hypot(x - t.x, z - t.z) <= t.radius + 1.5 ? base + t.height : nil }
            }
            for b in Site.buildings {
                let r = hypot(b.width, b.depth) / 2 + 1, base = ground(b.at.x, b.at.z)
                paint(b.at.x - r, b.at.z - r, b.at.x + r, b.at.z + r) { x, z in
                    let dx = x - b.at.x, dz = z - b.at.z, s = sin(b.heading), c = cos(b.heading)
                    return abs(dx * c - dz * s) <= b.width / 2 + 1.5 && abs(dx * s + dz * c) <= b.depth / 2 + 1.5 ? base + b.height : nil
                }
            }
            if raise { paint(-13, -83, 13, -73) { x, z in abs(x) <= 14 && z <= -72 && z >= -84 ? self.ground(0, -78) + self.keep : nil } }
            peaks = [Float](repeating: -99, count: Relief.wide * Relief.deep)
            for j in 0..<Grid.rows { for i in 0..<Grid.columns {
                let n = j / Relief.cell * Relief.wide + i / Relief.cell
                peaks[n] = max(peaks[n], solid[j * Grid.columns + i])
            } }
        }

        static func nearest(_ x: Double, _ z: Double, _ w: Site.Wall) -> Spot {
            let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z
            let t = min(1, max(0, ((x - w.from.x) * dx + (z - w.from.z) * dz) / max(dx * dx + dz * dz, 1e-9)))
            return Spot(w.from.x + t * dx, w.from.z + t * dz)
        }

        private func sample(_ data: [Float], _ x: Double, _ z: Double, _ columns: Int, _ rows: Int) -> Double {
            let u = min(Double(columns - 1) - 1e-6, max(0, x)), v = min(Double(rows - 1) - 1e-6, max(0, z))
            let i = Int(u), j = Int(v), fu = u - Double(i), fv = v - Double(j), n = j * columns + i
            let a = Double(data[n]), b = Double(data[n + 1]), c = Double(data[n + columns]), d = Double(data[n + columns + 1])
            return (a + (b - a) * fu) * (1 - fv) + (c + (d - c) * fu) * fv
        }

        private func inside(_ x: Double, _ z: Double) -> Bool { x >= Site.west && x <= Site.east && z >= Site.north && z <= Site.south }

        func ground(_ x: Double, _ z: Double) -> Double {
            inside(x, z) ? sample(grid.near, x - Double(Grid.west), z - Double(Grid.north), Grid.columns, Grid.rows)
                : sample(grid.wide, (x + Grid.far) / Grid.step, (z + Grid.far) / Grid.step, Grid.side, Grid.side)
        }

        func top(_ x: Double, _ z: Double) -> Double {
            inside(x, z) ? sample(solid, x - Double(Grid.west), z - Double(Grid.north), Grid.columns, Grid.rows)
                : sample(grid.wide, (x + Grid.far) / Grid.step, (z + Grid.far) / Grid.step, Grid.side, Grid.side)
        }

        func peak(_ x: Double, _ z: Double) -> Double {
            guard inside(x, z) else { return top(x, z) }
            return Double(peaks[(Int(z) - Grid.north) / Relief.cell * Relief.wide + (Int(x) - Grid.west) / Relief.cell])
        }

        func clear(_ a: Vec, _ b: Vec) -> Bool {
            let d = hypot(b.x - a.x, b.z - a.z), n = min(40, max(3, Int(d / 4)))
            for i in 1..<n {
                let p = a + (b - a) * (Double(i) / Double(n))
                if d * Double(i) / Double(n) > 5, d * Double(n - i) / Double(n) > 5, p.y < top(p.x, p.z) { return false }
            }
            return true
        }
    }
}

private func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
private func norm(_ a: SIMD3<Double>) -> Double { dot(a, a).squareRoot() }
private func unit(_ a: SIMD3<Double>, _ fallback: SIMD3<Double> = SIMD3(0, 0, -1)) -> SIMD3<Double> { let l = norm(a); return l > 1e-9 ? a / l : fallback }
private func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
private func flat(_ a: SIMD3<Double>) -> SIMD3<Double> { SIMD3(a.x, 0, a.z) }
private func span(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { hypot(a.x - b.x, a.z - b.z) }
private func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { v < a ? a : v > b ? b : v }
private func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }

extension Beasts {
    private func roll() -> Double {
        state.dice &+= 0x9E37_79B9_7F4A_7C15
        var z = state.dice
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
    }

    private func frame(_ c: Creature) -> Frame { Beasts.frames[c.kind.rawValue] }

    func restart() {
        state = State(dice: seed &* 0xD1B5_4A32_D192_ED03 ^ 0xBEA5, gustSeed: 0)
        state.gustSeed = roll() * 1000
        relief.build(state.walls)
        var counts = [Int](repeating: 0, count: Kind.allCases.count)
        for (id, e) in entries.enumerated() {
            let n = counts[e.kind.rawValue]
            counts[e.kind.rawValue] += 1
            var c = Creature(id: id, kind: e.kind, name: e.name, side: e.kind == .eagle ? .tide : e.kind == .warden ? .wild : .ember)
            c.temper = e.temper
            c.trust = e.trust
            c.arrives = e.arrives
            c.turn = id % 2 == 0 ? 1 : -1
            c.whimAt = e.arrives + 30 + Double(id) * 7
            let a = Double(n) * 2.4, s = Vec(sin(a), 0, cos(a)) * (n == 0 ? 0 : 5.5)
            switch e.kind {
            case .dragon: c.home = Vec(-128, 0, -28)
            case .herald: c.home = Vec(-62 + Double(n) * 11, 0, 86)
            case .eagle: c.home = Vec(128, 0, -62) + s
            case .troll: c.home = Vec(Double(n) * 9 - 14, 0, 82)
            case .warden: c.home = Vec(Beasts.oldWood.x, 0, Beasts.oldWood.z) + s * 1.8
            }
            c.home.y = relief.top(c.home.x, c.home.z)
            if e.kind == .warden {
                c.act = .asleep
                c.position = c.home
            }
            state.creatures.append(c)
        }
    }

    func save() -> Data? {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try? e.encode(state)
    }

    func resume(_ data: Data) {
        guard let s = try? JSONDecoder().decode(State.self, from: data), s.creatures.count == entries.count else { return }
        state = s
        relief.build(s.walls)
    }

    func drain() -> [Event] {
        defer { state.events.removeAll(keepingCapacity: true) }
        return state.events
    }

    func drainReports() -> [Report] {
        defer { state.reports.removeAll(keepingCapacity: true) }
        return state.reports
    }

    private func emit(_ kind: Event.Kind, _ c: Creature, at: Vec? = nil, direction: Vec = Vec(0, 0, 0), mass: Double = 0, speed: Double = 0, men: Double = 0, shock: Double = 0, radius: Double = 0, target: Target? = nil, reason: Reason? = nil) {
        state.serial += 1
        state.events.append(Event(serial: state.serial, tick: state.tick, kind: kind, beast: c.id, position: at ?? c.position, direction: direction, mass: mass, speed: speed, men: men, shock: shock, radius: radius, target: target, reason: reason))
    }

    static func delay(from: Spot, to: Spot, noise: Bool = false, broken: Bool = false) -> Double {
        let far = hypot(from.x - to.x, from.z - to.z)
        return far <= 14 ? 0.5 : 3 + far / 5 * 1.4 * (noise ? 1.3 : 1) * (broken ? 2 : 1)
    }

    func summon(_ beast: Int, in seconds: Double) {
        guard state.creatures.indices.contains(beast), state.creatures[beast].act == .away else { return }
        state.creatures[beast].arrives = time + max(0, seconds)
        state.creatures[beast].whimAt = state.creatures[beast].arrives + 30
    }

    func dismiss(_ beast: Int) {
        guard state.creatures.indices.contains(beast), state.creatures[beast].act == .away else { return }
        state.creatures[beast].act = .gone
    }

    @discardableResult
    func ask(_ beast: Int, _ aim: Aim, by side: Side, envoy: Envoy, delay: Double? = nil) -> Int? {
        guard state.creatures.indices.contains(beast), Beasts.sane(aim), envoy.x.isFinite, envoy.z.isFinite, envoy.skill.isFinite, (delay ?? 0).isFinite else { return nil }
        let c = state.creatures[beast]
        let wait = delay ?? Beasts.delay(from: Spot(envoy.x, envoy.z), to: c.act.present ? Spot(c.position.x, c.position.z) : Spot(c.home.x, c.home.z))
        let id = state.nextPetition
        state.nextPetition += 1
        for i in state.petitions.indices where state.petitions[i].beast == beast && state.petitions[i].side == side {
            switch state.petitions[i].progress { case .sent, .delayed: state.petitions[i].progress = .replaced; default: break }
        }
        state.petitions.append(Petition(id: id, beast: beast, aim: aim, skill: clamp(envoy.skill), side: side, sentAt: time, arrives: time + max(0, wait)))
        if state.petitions.count > 80 { state.petitions.removeFirst() }
        return id
    }

    static func sane(_ aim: Aim) -> Bool {
        func ok(_ s: Spot) -> Bool { abs(s.x) <= bounds && abs(s.z) <= bounds }
        switch aim {
        case .scout(let s), .protect(let s), .harass(let s), .burn(let s), .snatch(let s), .hurl(let s), .march(let s), .wreck(_, let s), .push(_, let s): return ok(s)
        case .carry(let a, let b): return ok(a) && ok(b)
        case .tear, .hunt, .batter, .rest, .leave: return true
        }
    }

    func petition(_ id: Int) -> Petition? { state.petitions.first { $0.id == id } }

    func forecast(_ beast: Int, _ aim: Aim, by side: Side, skill: Double) -> (chance: Double, reason: Reason) {
        guard state.creatures.indices.contains(beast) else { return (0, .absent) }
        let (score, reason) = weigh(state.creatures[beast], aim, side, skill)
        return (clamp((score + 0.2 - 0.5) / 0.4), reason)
    }

    func wood(_ deed: Deed) {
        func slot(_ s: Side) -> Int? { s == .ember ? 0 : s == .tide ? 1 : nil }
        switch deed {
        case .burned(let s, let share): if let i = slot(s) { state.wood.anger[i] += share * 4 }
        case .felled(let s, let share): if let i = slot(s) { state.wood.anger[i] += share * 2.2 }
        case .spared(let s, let minutes): if let i = slot(s) { state.wood.favour[i] += minutes * 0.008 }
        case .addressed(let s, let skill): if let i = slot(s) { state.wood.favour[i] += 0.15 + 0.35 * clamp(skill) }
        }
    }

    private func peril(_ x: Double, _ z: Double, _ side: Side) -> Double {
        var p = 0.0
        for b in field.bodies where hostile(b.ember, side) && b.bows > 0 {
            let d = hypot(b.x - x, b.z - z)
            if d < 90 { p += b.bows * b.men / 60 * (1 - d / 110) * 0.28 }
        }
        for e in field.engines where e.shoots && hostile(e.ember, side) {
            let d = hypot(e.x - x, e.z - z)
            if d < 180 { p += 0.22 * (1 - d / 240) }
        }
        return min(1.5, p)
    }

    private func hostile(_ ember: Bool, _ side: Side) -> Bool {
        switch side {
        case .ember: return !ember
        case .tide: return ember
        case .wild: return state.wood.foe.map { ($0 == .ember) == ember } ?? false
        }
    }

    private func hostile(_ a: Creature, _ b: Creature) -> Bool {
        if a.id == b.id { return false }
        if a.side == .wild { return state.wood.foe == b.side }
        if b.side == .wild { return state.wood.foe == a.side }
        return a.side != b.side
    }

    private func place(_ aim: Aim) -> Spot? {
        switch aim {
        case .scout(let s), .protect(let s), .harass(let s), .burn(let s), .snatch(let s), .hurl(let s), .march(let s), .wreck(_, let s), .carry(let s, _), .push(_, let s): return s
        case .tear(let e): return field.engines.first { $0.id == e }.map { Spot($0.x, $0.z) }
        case .batter(let g): return Site.gates.indices.contains(g) ? Site.gates[g].at : nil
        case .hunt(let b): return state.creatures.indices.contains(b) ? Spot(state.creatures[b].position.x, state.creatures[b].position.z) : nil
        case .rest, .leave: return nil
        }
    }

    private func liking(_ kind: Kind, _ aim: Aim) -> Double? {
        switch (kind, aim) {
        case (_, .rest), (_, .leave): return 0.3
        case (.dragon, .burn): return 0.18
        case (.dragon, .harass), (.dragon, .hunt): return 0.1
        case (.dragon, .tear), (.dragon, .wreck), (.dragon, .snatch): return 0.05
        case (.dragon, .scout), (.dragon, .protect): return -0.2
        case (.herald, .harass), (.herald, .snatch): return 0.18
        case (.herald, .scout), (.herald, .protect): return 0.12
        case (.herald, .tear), (.herald, .hunt): return 0
        case (.eagle, .scout), (.eagle, .hunt): return 0.2
        case (.eagle, .protect), (.eagle, .snatch): return 0.1
        case (.eagle, .harass): return 0.05
        case (.eagle, .tear), (.eagle, .carry): return -0.05
        case (.troll, .push), (.troll, .batter): return 0.15
        case (.troll, .hurl), (.troll, .march), (.troll, .tear): return 0.1
        case (.troll, .wreck): return 0
        case (.warden, .march), (.warden, .wreck), (.warden, .tear): return 0.05
        case (.warden, .batter), (.warden, .hurl): return -0.05
        default: return nil
        }
    }

    private func weigh(_ c: Creature, _ aim: Aim, _ side: Side, _ skill: Double) -> (Double, Reason) {
        guard c.act.present, c.act != .dead, !c.leaving else { return (-1, .absent) }
        guard c.health > 0, let taste = liking(c.kind, aim) else { return (-1, .cannot) }
        if c.kind == .warden {
            guard c.act != .asleep, let foe = state.wood.foe, foe != side, side != .wild else { return (-1, .neutral) }
        } else if c.side != side { return (-1, .unwilling) }
        if c.kind.flies, c.wing < 0.72, aim != .rest, aim != .leave { return (-1, .hurt) }
        if case .hunt(let b) = aim, !(state.creatures.indices.contains(b) && state.creatures[b].fit && hostile(c, state.creatures[b])) { return (-1, .cannot) }
        if case .burn = aim, c.breath < 0.25 { return (0.1, .tired) }
        if case .batter(let g) = aim, !Site.gates.indices.contains(g) { return (-1, .cannot) }
        var parts: [(Double, Reason)] = []
        let bold = 0.6 + 0.8 * (1 - c.temper)
        parts.append((-0.6 * c.fear * bold, .afraid))
        parts.append((-0.7 * max(0, c.fatigue - 0.3), .tired))
        parts.append((-0.7 * (1 - c.health) - 0.8 * (1 - c.wing), .hurt))
        if aim != .rest, aim != .leave {
            if let p = place(aim) { parts.append((-0.2 * bold * peril(p.x, p.z, c.side), .danger)) }
            if c.kind.flies { parts.append((-0.22 * field.rain - 0.3 * field.storm, .weather)) }
            if c.kind == .troll { parts.append((-0.9 * field.sun, .sunlight)) }
        }
        let recent = state.petitions.filter { $0.beast == c.id && $0.progress != .sent && $0.progress != .replaced && time - $0.sentAt < 90 }.count
        parts.append((-0.09 * Double(max(0, recent - 1)), .pestered))
        parts.append((0.6 * (c.trust - 0.5) + 0.35 * (skill - 0.5) + min(0, taste), c.kind == .dragon ? .proud : .unwilling))
        let score = 0.62 + max(0, taste) + parts.reduce(0) { $0 + $1.0 }
        let worst = parts.min { $0.0 < $1.0 }!
        return (score, score >= 0.5 ? .willing : worst.1)
    }

    private func hear() {
        for i in state.petitions.indices {
            var p = state.petitions[i]
            let due: Bool, second: Bool
            switch p.progress {
            case .sent: due = p.arrives <= time; second = false
            case .delayed(let until): due = until <= time; second = true
            default: continue
            }
            guard due else { continue }
            var c = state.creatures[p.beast]
            var (score, reason) = weigh(c, p.aim, p.side, p.skill)
            let chance = roll()
            if score > -0.9 { score += (chance - 0.5) * 0.4 + (second ? 0.08 : 0) }
            if score >= 0.5 {
                if let old = c.petition, let j = state.petitions.firstIndex(where: { $0.id == old }), state.petitions[j].progress == .accepted { state.petitions[j].progress = .replaced }
                p.progress = .accepted
                c.petition = p.id
                take(&c, p.aim)
                emit(.accepted, c)
            } else if score >= 0.32, !second {
                let wait = 15 + 40 * roll()
                p.progress = .delayed(until: time + wait)
                emit(.delayed, c, reason: reason)
            } else {
                if reason == .willing { reason = .unwilling }
                p.progress = .refused(reason)
                if score > -0.9 { c.trust = max(0, c.trust - 0.03) }
                if score > -0.9, c.kind != .warden, score < 0.02 || c.trust < 0.12 {
                    p.progress = .left
                    c.leaving = true
                    take(&c, .leave)
                    emit(.left, c, reason: reason)
                } else { emit(.refused, c, reason: reason) }
            }
            state.creatures[p.beast] = c
            state.petitions[i] = p
        }
    }

    private func take(_ c: inout Creature, _ aim: Aim?) {
        c.aim = aim
        c.stage = 0
        c.stageAt = time
        c.passes = 0
        c.mark = nil
        c.foe = nil
        c.whimAt = time + 45
        if c.kind.flies {
            if c.act.airborne { if c.act != .fall { set(&c, .cruise) } }
        } else if c.act != .asleep, c.act != .panic { set(&c, .idle) }
    }

    private func set(_ c: inout Creature, _ act: Act) {
        guard c.act != act else { return }
        c.act = act
        c.since = time
    }

    private func finish(_ c: inout Creature, _ good: Bool) {
        if let id = c.petition, let i = state.petitions.firstIndex(where: { $0.id == id }), state.petitions[i].progress == .accepted {
            state.petitions[i].progress = good ? .done : .refused(c.fear > 0.4 ? .afraid : c.fatigue > 0.7 ? .tired : .hurt)
        }
        if good, c.petition != nil { c.trust = min(1, c.trust + 0.04) }
        c.petition = nil
        take(&c, nil)
    }

    func breeze(_ p: Vec) -> Vec {
        let h = max(0, p.y - relief.ground(p.x, p.z))
        let w = flat(field.wind)
        let speed = norm(w), t = time, s = state.gustSeed
        let g = field.gust * speed * 0.3
        var out = w * (0.55 + 0.45 * min(1, h / 40))
        if let flow = field.flow { let a = flow(p); out = Vec(a.x, 0, a.y) } else {
        out.x += g * (sin(t * 0.83 + p.x * 0.043 + s) + 0.5 * sin(t * 2.1 + p.z * 0.09 + s * 1.7))
        out.z += g * (sin(t * 0.71 + p.z * 0.039 + s * 2.3) + 0.5 * sin(t * 1.9 + p.x * 0.08 + s * 0.6))
        }
        out.y += g * 0.45 * sin(t * 1.3 + (p.x + p.z) * 0.06 + s * 3.1)
        if h < 160 {
            let e = 8.0
            let gx = (relief.ground(p.x + e, p.z) - relief.ground(p.x - e, p.z)) / (2 * e), gz = (relief.ground(p.x, p.z + e) - relief.ground(p.x, p.z - e)) / (2 * e)
            out.y += clamp((w.x * gx + w.z * gz) * 0.8, -3, 6) * exp(-h / 50)
        }
        for f in field.fires {
            let d = hypot(f.x - p.x, f.z - p.z)
            if d < f.radius * 2 + 6 { out.y += clamp(f.heat, 0, 4) * exp(-d * d / (f.radius * f.radius + 30)) * exp(-h / 70) }
        }
        return out
    }

    private func look(_ c: inout Creature, _ f: Frame, _ speed: Double, _ clearance: Double, final: Bool, _ limit: Double) {
        let v = flat(c.velocity), vg = max(4, norm(v)), d = unit(v, flat(c.heading)), y = c.position.y
        let right = Vec(-d.z, 0, d.x)
        let zoom = max(0, speed * speed - pow(1.15 * f.stall, 2)) / (2 * Beasts.gravity) * 0.7
        let lift = f.power * (1 - 0.32 * c.fatigue) * c.wing * 0.7 / (f.mass * Beasts.gravity) - vg / max(4, f.glide)
        let times: [Double] = final ? Beasts.nearTimes : Beasts.farTimes
        let height = y - relief.top(c.position.x, c.position.z) - f.belly
        let margin = min(clearance, max(0.8, height * 0.7))
        func arc(_ omega: Double) -> (floor: Double, lack: Double) {
            var floor = -99.0, lack = -99.0
            for t in times {
                let a = omega * min(t, 3.5) * 0.5
                let q = c.position + (d * cos(a) + right * sin(a)) * (vg * t)
                let r = right * (f.span * 0.5)
                let need = max(final ? relief.top(q.x, q.z) : relief.peak(q.x, q.z), final ? -99 : max(relief.top(q.x + r.x, q.z + r.z), relief.top(q.x - r.x, q.z - r.z))) + margin + f.belly
                let pull = c.velocity.y * t + 0.5 * 6 * t * t
                let reach = min(pull, zoom + max(-1, lift) * t)
                floor = max(floor, (need + (clearance - margin) * min(1, t / 3) - y) / t)
                lack = max(lack, need - y - reach)
            }
            return (floor, lack)
        }
        let omega = Beasts.gravity * tan(c.bank) / vg
        let ahead = arc(omega)
        c.sinkLimit = ahead.floor
        if ahead.lack > 0, !final {
            let hard = Beasts.gravity * tan(limit) / vg
            let l = arc(-hard), r = arc(hard)
            var pick = l.lack < r.lack ? -1.0 : 1.0
            if c.veer != 0, time < c.veerUntil + 0.5, abs(l.lack - r.lack) < 4 { pick = c.veer }
            if min(l.lack, r.lack) < ahead.lack {
                c.veer = pick
                c.veerUntil = time + 0.7
            }
        }
    }

    private static let farTimes = [0.35, 0.65, 0.95, 1.3, 1.7, 2.1, 2.6, 3.2, 4.0, 5.0]
    private static let nearTimes = [0.4]

    private func fly(_ c: inout Creature, _ target: Vec, _ wanted: Double, clearance: Double, direct: Bool = false, final: Bool = false, dive: Bool = false, rate: Double? = nil) {
        let f = frame(c), dt = Beasts.dt, g = Beasts.gravity
        let mass = f.mass + Double(c.cargo) * 90, weight = mass * g
        let wind = breeze(c.position)
        let through = c.velocity - wind
        let v = max(0.5, norm(through)), dir = v > 1 ? unit(through) : c.heading
        c.tuck += ((dive && v < wanted + 6 ? 0.8 : 0) - c.tuck) * dt * 2
        let area = f.area * c.wing * (1 - 0.5 * c.tuck) * (1 - 0.5 * c.net)
        let most = f.lift * (1 - 0.06 * field.rain) * (c.stalled ? 0.72 : 1)
        let q = 0.5 * Beasts.air * area
        let stall = (weight / (q * f.lift)).squareRoot()
        let power = f.power * (1 - 0.32 * c.fatigue) * c.wing * (1 - 0.7 * c.net) * 0.85 * (gliding ? 1e-6 : 1)
        var goal = target
        if max(abs(c.position.x), abs(c.position.z)) > 260, !c.leaving, !final { goal = Vec(goal.x * 0.2, max(goal.y, c.position.y, relief.top(c.position.x, c.position.z) + 70), goal.z * 0.2) }
        if time - c.tookOff < 9, !final, !direct, norm(c.exit) > 0.5, c.position.y - relief.peak(c.position.x, c.position.z) - f.belly < 14 { goal = c.position + c.exit * 120 + Vec(0, 30, 0) }
        let ground = flat(c.velocity), vg = max(3, norm(ground)), course = unit(ground, flat(c.heading))
        let right = Vec(-course.z, 0, course.x)
        let to = goal - c.position, away = hypot(to.x, to.z)
        let error = away > 0.5 ? atan2(to.x * right.x + to.z * right.z, to.x * course.x + to.z * course.z) : 0
        let load = clamp(q * v * v * most / weight * 0.82, 1.03, f.loadMax)
        let limit = min(f.bankMax, acos(1 / load))
        if (state.tick + c.id) % 3 == 0 {
            look(&c, f, v, clearance, final: final, limit)
            if direct || dive || final || max(abs(c.position.x), abs(c.position.z)) > 230 { c.spiral = false } else {
                let best = f.power * (1 - 0.32 * c.fatigue) * c.wing * 0.7 / weight - v / f.glide
                var steep = -9.0
                for s in [60.0, 100, 150, 210] where s < away + 30 {
                    let k = min(1, s / max(1, away)), q = Vec(c.position.x + to.x * k, 0, c.position.z + to.z * k)
                    steep = max(steep, (relief.top(q.x, q.z) + min(clearance, 8) + f.belly - c.position.y) * vg / s)
                }
                if steep > max(0.6, best * 0.9) { c.spiral = true } else if steep < max(0.4, best * 0.6) { c.spiral = false }
            }
        }
        var bank = clamp(atan(vg * clamp(error * 1.3, -1.2, 1.2) / g), -limit, limit)
        if c.spiral { bank = (c.turn < 0 ? -1 : 1) * min(limit, 0.6) }
        if time < c.veerUntil { bank = c.veer * limit } else { c.veer = 0 }
        if c.stalled { bank *= 0.2 }
        bank += (c.right - c.left) * 0.25
        c.rolling += clamp(clamp((bank - c.bank) * 4, -f.roll, f.roll) - c.rolling, -f.roll * 6 * dt, f.roll * 6 * dt)
        c.bank += c.rolling * dt
        let height = max(0, c.position.y - relief.top(c.position.x, c.position.z) - f.belly)
        var climb = direct ? to.y / max(0.5, away / vg) : clamp(to.y * 0.35, -7, 7)
        if let rate { climb = rate }
        if c.spiral { climb = max(climb, 5) }
        climb = max(climb, c.sinkLimit, -(2 * 7 * height).squareRoot() - 0.4)
        let turning = stall / max(0.3, cos(c.bank)).squareRoot()
        let coefficient = f.drag + f.induced * c.lift * c.lift
        let spare = (power * 0.95 - q * v * v * coefficient * v) / weight
        if !final {
            let pace = max(0.3 + 0.7 * clamp((v / turning - 1.15) / 0.3), clamp((30 - height) / 10))
            climb = min(climb, spare > 0 ? max(spare * pace, min(spare, c.sinkLimit)) + max(0, v - 1.2 * turning) * 0.7 + wind.y : spare + max(0, v - 1.2 * turning) * 0.7 + wind.y)
            if v < 1.1 * turning { climb = min(climb, (v - 1.1 * turning) * 1.5 + max(0, spare)) }
        }
        if c.stalled { climb = -7 }
        let vertical = clamp((climb - c.velocity.y) * 1.8, -g * 0.9, g * (f.loadMax - 1))
        let slope = max(0.5, (1 - dir.y * dir.y).squareRoot())
        let needed = mass * (g + vertical) / max(0.4, cos(c.bank)) / slope
        let taper = max(0, 1 - v / (1.6 * stall))
        let speedNeed = needed / (q * most * 0.95)
        var beat = 0.0
        if speedNeed > v * v, taper > 0, !gliding { beat = ((speedNeed - v * v) / taper).squareRoot() / f.flap }
        let helped = v * v + pow(f.flap * c.effort * (1 - 0.4 * c.fatigue) * (1 - 0.6 * c.net) * c.wing, 2) * taper
        let coefficientWanted = needed / (q * helped)
        c.lift += clamp(clamp(coefficientWanted, -0.4, most) - c.lift, -9 * dt, 9 * dt)
        if coefficientWanted > most * 1.05, v < turning * 1.02, !final { c.slow += dt } else { c.slow = max(0, c.slow - dt * 2) }
        if c.slow > 0.5, !c.stalled {
            c.stalled = true
            emit(.stall, c, speed: v)
        }
        if c.stalled, v > 1.15 * stall {
            c.stalled = false
            c.slow = 0
        }
        let drag = q * (v * v + (helped - v * v) * 0.15) * (f.drag * (1 + 0.25 * field.rain) * (1 - 0.3 * c.tuck) + f.induced * c.lift * c.lift + (final ? 0.45 : 0.16) * c.brake + (c.stalled ? 0.12 : 0) + 0.01 * Double(c.cargo) + 0.05 * c.net)
        let airClimb = c.velocity.y - wind.y
        let thrust = drag + mass * clamp((wanted - v) * 0.6, -5, 4) + weight * airClimb / v
        let brake = thrust < 0 ? clamp(-thrust / (q * v * v * (final ? 0.45 : 0.16) + 1)) : 0
        c.brake += (brake - c.brake) * dt * 4
        if final, !gliding, thrust < 0 { beat = max(beat, min(0.8, (-thrust - q * v * v * 0.45) * v / max(power, 1) / 0.4)) }
        let effort = clamp(max(thrust * v / max(power, 1), beat))
        c.effort += clamp(effort - c.effort, -4 * dt, 4 * dt)
        let available = power * c.effort / max(v, 0.6 * stall)
        let force = clamp(thrust, -0.4 * available, available)
        let side = unit(cross(dir, Vec(0, 1, 0)), right)
        let up = cross(side, dir)
        let lift = q * helped * c.lift
        c.load = lift / weight
        var push = (up * cos(c.bank) + side * sin(c.bank)) * lift
        push += dir * (force - drag)
        c.velocity += (push / mass - Vec(0, g, 0)) * dt
        settle(&c, f, final: final)
        if c.effort > 0.02 { c.phase = (c.phase + dt * f.beat * (0.65 + 0.5 * c.effort)).truncatingRemainder(dividingBy: 1) }
        let burn = pow(c.effort, 1.4) / f.stamina
        let ease = c.effort < 0.3 ? (0.3 - c.effort) / f.stamina * 0.6 : 0
        c.fatigue = clamp(c.fatigue + (burn - ease) * dt * (1 + 0.5 * field.rain))
        let facing = unit(c.velocity - wind, c.heading)
        c.heading = unit(c.heading + (facing - c.heading) * (dt * 5), facing)
        c.yaw = wrap(c.yaw + clamp(wrap(atan2(-c.heading.x, -c.heading.z) - c.yaw) * 6 * min(1, hypot(c.heading.x, c.heading.z) * 2), -2.4, 2.4) * dt)
        c.spin = 0
        c.pitch += clamp((clamp(asin(clamp(facing.y, -1, 1)) + c.lift * 0.09 + 0.35 * c.brake, -1.2, 1) - c.pitch) * 4, -2, 2) * dt
    }

    private func settle(_ c: inout Creature, _ f: Frame, final: Bool) {
        let old = c.position
        var next = old + c.velocity * Beasts.dt
        let was = relief.top(old.x, old.z), floor = relief.top(next.x, next.z) + f.belly
        if next.y < floor {
            let rise = floor - f.belly - was, run = max(1e-6, span(next, old))
            let steep = rise / run > 1.6 && floor - next.y > 0.02
            if steep {
                let e = 1.5
                var n = Vec(relief.top(old.x - e, old.z) - relief.top(old.x + e, old.z), 0, relief.top(old.x, old.z - e) - relief.top(old.x, old.z + e))
                n = unit(n, flat(c.velocity) * -1)
                let into = -min(0, dot(c.velocity, n))
                if into > 3 { bruise(&c, f, into) }
                c.velocity += n * (into * 1.3)
                c.velocity.y = max(c.velocity.y, 1.5)
                next = old + Vec(0, 0.03, 0)
                next.y = max(next.y, was + f.belly)
            } else {
                if c.velocity.y < -7, !final { bruise(&c, f, -c.velocity.y) }
                let slope = max(0, rise / run)
                if time - c.tookOff > 2, slope < 0.6, c.health > 0, c.act.airborne, c.act != .fall, hypot(c.velocity.x, c.velocity.z) < f.stall * 1.35 {
                    c.position = Vec(next.x, max(next.y, floor - 0.3), next.z)
                    touch(&c, f)
                    return
                }
                next.y = floor
                c.velocity.x /= 1 + slope * 0.05
                c.velocity.z /= 1 + slope * 0.05
                c.velocity.y = max(c.velocity.y, min(4, slope * hypot(c.velocity.x, c.velocity.z)))
            }
        }
        if next.y > 260 { next.y = 260; c.velocity.y = min(0, c.velocity.y) }
        c.position = next
    }

    private func bruise(_ c: inout Creature, _ f: Frame, _ speed: Double) {
        guard time > c.shaken else { return }
        c.shaken = time + 1
        let harm = clamp(pow(speed / 26, 2) * 0.6, 0, 1)
        emit(.crash, c, direction: unit(c.velocity), mass: f.mass, speed: speed, shock: clamp(speed / 20), radius: f.radius * 2)
        hurt(&c, harm, wing: harm * 0.5, fear: harm)
        if harm > 0.03, c.fit, c.act.airborne, let aim = c.aim, aim != .rest, aim != .leave { finish(&c, false); take(&c, .rest) }
    }

    private func hurt(_ c: inout Creature, _ amount: Double, wing: Double = 0, fear: Double = 0) {
        guard c.act != .dead, c.act != .gone, c.act != .away else { return }
        let old = c.health
        c.health = max(0, c.health - amount)
        if wing > 0 { if roll() < 0.5 { c.left = clamp(c.left + wing) } else { c.right = clamp(c.right + wing) } }
        c.fear = min(1.5, c.fear + fear + 1.1 * amount + 0.5 * wing)
        if amount + wing > 0.002 { emit(.wounded, c, shock: amount + wing) }
        if old > 0, c.health <= 0 {
            c.jet = 0
            c.aim = nil
            drop(&c)
            emit(.killed, c)
            if c.act.airborne || c.act == .launch { set(&c, .fall) } else { set(&c, .dead); if c.kind.flies { c.velocity = Vec(0, 0, 0) }; c.effort = 0 }
        }
    }

    private func drop(_ c: inout Creature, gentle: Bool = false) {
        guard c.cargo > 0 else { return }
        let h = c.position.y - relief.top(c.position.x, c.position.z)
        emit(gentle ? .deliver : .drop, c, direction: unit(c.velocity), mass: 90, speed: gentle ? 0 : (2 * Beasts.gravity * max(0, h)).squareRoot(), men: Double(c.cargo), target: c.cargoBody.map { .body($0) })
        c.cargo = 0
        c.cargoBody = nil
    }
}

extension Beasts {
    func drill(_ id: Int, toward target: Vec, speed: Double, gliding: Bool = false, held: Bool = false, in now: Field) {
        field = now
        self.gliding = gliding
        state.tick += 1
        var c = state.creatures[id]
        fly(&c, target, speed, clearance: 5, direct: held, final: held)
        state.creatures[id] = c
        self.gliding = false
    }

    func step(_ now: Field) {
        field = now
        if field.walls.count != Site.walls.count { field.walls = state.walls }
        if field.gates.count != Site.gates.count { field.gates = [Double](repeating: 1, count: Site.gates.count) }
        state.tick += 1
        if state.tick % 30 == 0 {
            var changed = false
            state.breaches = field.breaches
            for i in field.walls.indices where abs(field.walls[i] - state.walls[i]) > 0.08 || (field.walls[i] <= 0.3) != (state.walls[i] <= 0.3) {
                state.walls[i] = field.walls[i]
                changed = true
            }
            if changed { relief.build(state.walls) }
            stirWood()
            let now = time
            state.lights.removeAll { $0.until < now }
        }
        if state.tick % 10 == 0 { hear() }
        land()
        for i in state.creatures.indices {
            let act = state.creatures[i].act
            if act == .gone { continue }
            if act == .dead {
                if time - state.creatures[i].since < 5 { var c = state.creatures[i]; cool(&c); state.creatures[i] = c }
                continue
            }
            var c = state.creatures[i]
            if act == .away { arrive(&c) } else if act != .asleep {
                if (state.tick + i * 3) % 10 == 0 { feel(&c) }
                if c.act == .gone || c.act == .dead { state.creatures[i] = c; continue }
                if c.kind.flies { wingstep(&c) } else { footstep(&c) }
                breathe(&c)
                bearing(&c)
            }
            state.creatures[i] = c
        }
    }

    private func cool(_ c: inout Creature) {
        let f = frame(c), dt = Beasts.dt
        if c.sunk { c.stone = min(1, c.stone + dt / 3) }
        c.bank -= clamp(c.bank * 3, -1.5, 1.5) * dt
        c.pitch -= clamp(c.pitch * 3, -1.5, 1.5) * dt
        c.flame = max(0, c.flame - dt / 0.3)
        c.jaw += (0.2 - c.jaw) * dt * 3
        c.spread += clamp(0.5 - c.spread, -dt, dt)
        c.touch = min(1, c.touch + dt * 3)
        if !c.kind.flies { halt(&c, f) }
    }

    private func bearing(_ c: inout Creature) {
        let f = frame(c), g = Beasts.gaits[c.kind.rawValue], dt = Beasts.dt
        c.headYaw += clamp((c.lookYaw - c.headYaw) * 4, -g.head, g.head) * dt
        c.headPitch += clamp((c.lookPitch - c.headPitch) * 4, -g.head, g.head) * dt
        c.flame += clamp((c.jet > 0 ? 1 : 0) - c.flame, -dt / 0.3, dt / 0.3)
        let jaw = c.jet > 0 ? 1 : c.act == .maul || c.act == .dive ? 0.5 : c.act == .perched ? 0.05 : 0.15
        c.jaw += clamp(jaw - c.jaw, -4 * dt, 4 * dt)
        guard c.kind.flies else { c.touch = 1; return }
        let open = c.act == .fall ? 0.7 : c.act.airborne || c.act == .launch ? 1 - 0.6 * c.tuck : c.act == .run ? 0.9 : 0
        c.spread += clamp(open - c.spread, -1.8 * dt, 2.5 * dt)
        var near = c.act.airborne ? 0.0 : 1.0
        var grabs = false
        if case .snatch? = c.aim { grabs = c.act == .pass || c.act == .dive }
        if c.act == .landing || grabs || time - c.tookOff < 2 { near = max(near, clamp(1 - (c.position.y - relief.top(c.position.x, c.position.z) - f.belly) / (f.span * 0.35))) }
        c.touch += clamp(near - c.touch, -3 * dt, 3 * dt)
    }

    private func turn(_ c: inout Creature, _ way: Vec) {
        let g = Beasts.gaits[c.kind.rawValue], dt = Beasts.dt
        let error = wrap(atan2(-way.x, -way.z) - c.yaw), size = abs(error)
        let want = min(g.turn, (2 * g.twist * 0.7 * size).squareRoot(), size * 6) * (error < 0 ? -1 : 1)
        c.spin += clamp(want - c.spin, -g.twist * dt, g.twist * dt)
        c.yaw = wrap(c.yaw + c.spin * dt)
        c.heading = Vec(-sin(c.yaw), 0, -cos(c.yaw))
    }

    private func drive(_ c: inout Creature, _ wanted: Vec) {
        let g = Beasts.gaits[c.kind.rawValue], now = flat(c.velocity), gap = wanted - now, size = norm(gap)
        let most = ((norm(wanted) > norm(now) ? g.go : g.stop) + norm(now) * abs(c.spin)) * Beasts.dt
        c.velocity = size <= most ? wanted : now + gap * (most / size)
    }

    private func halt(_ c: inout Creature, _ f: Frame) {
        if c.spin != 0 {
            let g = Beasts.gaits[c.kind.rawValue]
            c.spin -= clamp(c.spin, -g.twist * Beasts.dt, g.twist * Beasts.dt)
            c.yaw = wrap(c.yaw + c.spin * Beasts.dt)
            c.heading = Vec(-sin(c.yaw), 0, -cos(c.yaw))
        }
        stay(&c, f)
    }

    private func stay(_ c: inout Creature, _ f: Frame) {
        guard norm(c.velocity) > 0 else { return }
        drive(&c, Vec(0, 0, 0))
        advance(&c, f)
    }

    private func interval(_ c: Creature) -> Double {
        switch c.act {
        case .tear, .batter: return (c.kind == .warden ? 5.5 : 3.6) / (1 - 0.4 * c.fatigue)
        case .hurl: return 9 + 5 * c.fatigue
        case .maul: return c.kind == .warden ? 4.6 : 2.6
        case .push: return 1
        default: return 0
        }
    }

    private func ready(_ c: inout Creature, _ act: Act) {
        guard c.act != act else { return }
        set(&c, act)
        c.strikeAt = max(c.strikeAt, time - interval(c) + (c.kind == .warden ? 2.2 : 1.3))
    }

    private func arrive(_ c: inout Creature) {
        let from: Vec
        switch c.kind {
        case .dragon: from = Vec(-250, 0, -300)
        case .herald: from = Vec(-240, 0, 230)
        case .eagle: from = Vec(300, 0, -170)
        default: from = c.home
        }
        if !c.warned, time >= c.arrives - 14 {
            c.warned = true
            emit(.omen, c, at: from + Vec(0, 90, 0), direction: unit(c.home - from))
        }
        guard time >= c.arrives else { return }
        c.position = from
        if c.kind.flies {
            c.position += Vec(Double(c.id % 4) * 14, 0, Double(c.id % 3) * 14)
            c.position.y = max(relief.top(c.position.x, c.position.z), c.home.y) + 60
            c.heading = unit(flat(c.home - c.position))
            c.velocity = c.heading * (frame(c).stall * 1.4)
            c.yaw = atan2(-c.heading.x, -c.heading.z)
            set(&c, .cruise)
        } else {
            c.touch = 1
            c.position.y = relief.ground(c.position.x, c.position.z)
            set(&c, .idle)
        }
        emit(.arrival, c)
    }

    private func stirWood() {
        guard state.wood.foe == nil else { return }
        if state.wood.wakes == nil {
            let e = state.wood.anger[0] + (field.night > 0.55 ? min(0.45, state.wood.favour[1]) + (state.wood.anger[0] > 0 ? 0.15 : 0) : 0) - 0.4 * state.wood.favour[0]
            let t = state.wood.anger[1] + (field.night > 0.55 ? min(0.45, state.wood.favour[0]) * 0.6 : 0) - 0.4 * state.wood.favour[1]
            if max(e, t) >= 0.4 { state.wood.wakes = time + 120 + 60 * roll() }
            return
        }
        guard let wakes = state.wood.wakes, time >= wakes else { return }
        let e = state.wood.anger[0] + min(0.45, state.wood.favour[1]), t = state.wood.anger[1] + min(0.45, state.wood.favour[0]) * 0.6
        state.wood.foe = e >= t ? .ember : .tide
        for i in state.creatures.indices where state.creatures[i].act == .asleep {
            var c = state.creatures[i]
            set(&c, .idle)
            c.whimAt = time + 5
            state.creatures[i] = c
            emit(.roused, c)
        }
    }

    private func feel(_ c: inout Creature) {
        let f = frame(c), dt = 10 * Beasts.dt
        c.fear = max(0, c.fear - dt / 110 * (c.act == .perched || c.act == .idle ? 2 : 1))
        c.breath = min(1, c.breath + dt / 420)
        c.net = max(0, c.net - f.strength * dt * (c.act.airborne ? 0.6 : 1))
        if c.act == .perched || c.act == .idle || c.act == .downed { c.fatigue = max(0, c.fatigue - dt / (f.stamina * 1.6)) }
        let middle = c.position + Vec(0, f.height * 0.5, 0)
        if c.side != .tide, c.kind != .warden {
            for l in state.lights where norm(l.position - middle) < l.radius && relief.clear(l.position, middle) {
                let share = l.power * dt * (1 - 0.5 * norm(l.position - middle) / l.radius)
                c.fear += share * (c.kind == .herald ? 0.16 : c.kind == .troll ? 0.05 : 0.035)
                if c.kind == .herald { hurt(&c, share * 0.012) }
            }
        }
        if field.storm > 0.6, c.act.airborne, c.position.y - relief.ground(c.position.x, c.position.z) > 90 { c.fear += 0.01 * dt * field.storm }
        if c.kind == .troll, field.sun > 0.03 {
            let shade = Site.buildings.contains { hypot($0.at.x - c.position.x, $0.at.z - c.position.z) < max($0.width, $0.depth) * 0.5 + 4 } ? 0.25 : 1
            let burn = field.sun * shade * dt
            hurt(&c, burn * 0.004, fear: burn * 0.03)
            if c.health <= 0 { c.sunk = true } else { c.stone = min(0.4, c.stone + burn * 0.0016) }
            if state.tick % 120 < 10 { emit(.sunburn, c, shock: field.sun) }
        }
        var heat = 0.0
        for flame in field.fires {
            let d = hypot(flame.x - c.position.x, flame.z - c.position.z) - flame.radius
            if d < 14, middle.y - relief.ground(flame.x, flame.z) < 14 { heat += flame.heat * clamp(1 - d / 14) }
        }
        for j in state.creatures where j.jet > 0 && j.id != c.id { if inCone(j, middle, f.radius) { heat += 5 } }
        if heat > 0, c.kind != .dragon {
            if c.kind == .warden {
                c.fear += 0.05 * heat * dt
                if heat > 1.2 { c.alight = min(1, c.alight + 0.05 * (heat - 1) * dt * (1 - 0.7 * field.rain)) }
            } else {
                c.fear += 0.015 * heat * dt
                if heat > 2.5 { hurt(&c, 0.006 * heat * dt * 4200 / f.tough, wing: c.kind.flies ? 0.01 * dt * heat : 0) }
            }
        }
        if c.alight > 0 {
            let fuel = c.kind == .warden ? 1.0 : 0.3
            c.alight = clamp(c.alight + (c.alight > 0.25 && c.kind == .warden ? 0.012 : -0.03) * dt - (0.03 + 0.04 * field.rain) * dt * (c.act == .panic ? 1 : 0.5))
            if c.kind == .dragon { c.alight = 0 }
            hurt(&c, c.alight * 0.011 * fuel * dt, fear: c.alight * 0.05 * dt)
            if state.tick % 180 < 10 { emit(.burning, c, shock: c.alight) }
        }
        guard c.act != .dead, c.health > 0 else { return }
        jostle(&c, f, dt)
        guard c.act != .dead, c.health > 0 else { return }
        if c.kind.flies, !c.leaving, c.act == .perched, c.routs >= 1, c.health < 0.62, time - c.routAt > 240 {
            finish(&c, false)
            c.leaving = true
            c.routAt = time
            c.routs += 1
            take(&c, .leave)
            emit(.driven, c, reason: .hurt)
        }
        let broken = c.fear > f.nerve * (0.8 + 0.4 * c.temper) || c.health < 0.35 || (c.kind.flies && c.wing < 0.72)
        if broken, !c.leaving, c.act != .panic, c.act != .fall, time - c.routAt > 25 {
            c.routAt = time
            c.routs += 1
            finish(&c, false)
            let gone = Double(c.routs) >= f.retreats || c.health < 0.35 || c.wing < 0.6
            c.leaving = gone
            take(&c, gone ? .leave : .rest)
            drop(&c)
            emit(.driven, c, reason: c.health < 0.35 ? .hurt : .afraid)
            c.fear = min(c.fear, f.nerve * 0.6)
            if c.kind == .troll {
                set(&c, .panic)
                emit(.panic, c)
            }
        }
        if c.leaving, abs(c.position.x) > Beasts.edge * 0.95 || abs(c.position.z) > Beasts.edge * 0.95 || (!c.kind.flies && c.act != .panic && atRest(c)) {
            set(&c, .gone)
            c.velocity = Vec(0, 0, 0)
            emit(.left, c)
        }
        aimHead(&c, f)
    }

    private func atRest(_ c: Creature) -> Bool { span(c.position, c.home) < 7 }

    private func jostle(_ c: inout Creature, _ f: Frame, _ dt: Double) {
        guard !c.act.airborne else { return }
        for b in field.bodies where hostile(b.ember, c.side) {
            let d = hypot(b.x - c.position.x, b.z - c.position.z)
            guard d < b.radius + f.radius + 1, abs(relief.ground(b.x, b.z) + b.up - c.position.y) < 4 else { continue }
            let front = min(b.men, 14) * (0.35 + 0.65 * b.spears)
            let bite = max(0, 150 - f.under * 0.7) / f.tough
            hurt(&c, front * 0.06 * bite * dt, wing: c.kind.flies ? front * 0.0004 * dt : 0, fear: 0.0012 * front * dt)
            if c.health <= 0 { return }
        }
    }

    private func aimHead(_ c: inout Creature, _ f: Frame) {
        var at: Vec?
        switch c.mark {
        case .body(let id): at = field.bodies.first { $0.id == id }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.up + 1, $0.z) }
        case .engine(let id): at = field.engines.first { $0.id == id }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.height * 0.5, $0.z) }
        case .gate(let id): at = Vec(Site.gates[id].at.x, c.position.y + 2, Site.gates[id].at.z)
        case .beast(let id): at = state.creatures[id].position
        default: at = nil
        }
        if at == nil, c.act == .perched || c.act == .idle || c.act == .soar {
            var best = f.sight * 0.5
            for b in field.bodies where hostile(b.ember, c.side) {
                let d = hypot(b.x - c.position.x, b.z - c.position.z)
                if d < best { best = d; at = Vec(b.x, relief.ground(b.x, b.z) + b.up + 1, b.z) }
            }
        }
        var yaw = 0.0, pitch = 0.0
        if let at {
            let d = at - (c.position + Vec(0, f.height * 0.8, 0))
            yaw = clamp(wrap(atan2(-d.x, -d.z) - c.yaw), -1.4, 1.4)
            pitch = clamp(atan2(d.y, hypot(d.x, d.z)) - c.pitch, -1.1, 0.9)
        }
        c.lookYaw = yaw
        c.lookPitch = pitch
    }

    private func body(near s: Spot, _ side: Side, within: Double, _ from: Vec? = nil) -> Body? {
        var best = within, out: Body?
        for b in field.bodies where hostile(b.ember, side) && b.men >= 1 {
            let d = hypot(b.x - s.x, b.z - s.z)
            if d < best { best = d; out = b }
        }
        return out
    }

    private func wingstep(_ c: inout Creature) {
        let f = frame(c)
        let grounded = !c.act.airborne
        if grounded, c.act != .launch, c.act != .run { rest(&c, f); return }
        if c.act == .fall { tumble(&c, f); return }
        if c.act.airborne, time - c.tookOff > 3, c.velocity.y <= 0.2, c.position.y - relief.top(c.position.x, c.position.z) - f.belly < 0.3, norm(c.velocity - breeze(c.position)) < f.stall * 0.97 {
            touch(&c, f)
            return
        }
        if c.act == .launch { launch(&c, f); return }
        if c.act == .run { roll(&c, f); return }
        if c.wing < 0.5 || c.net > 0.75 {
            if c.act != .landing || c.landingStage != 9 { set(&c, .landing); c.landingStage = 9 }
            forced(&c, f)
            return
        }
        if c.act == .landing, c.landingStage == 9 { if c.fatigue > 0.6 { forced(&c, f); return }; set(&c, .cruise) }
        if c.act == .landing { approach(&c, f, c.goal); return }
        if c.leaving || c.aim == .leave {
            drop(&c)
            set(&c, .cruise)
            let out = unit(flat(c.position - Vec(0, 0, -50)), Vec(0, 0, 1))
            fly(&c, c.position + out * 150 + Vec(0, 70 + 20 - (c.position.y - relief.ground(c.position.x, c.position.z)), 0), f.glideSpeed * 1.15, clearance: 14)
            return
        }
        if c.fatigue > (c.act == .duel ? 0.85 : 0.72), c.aim != .rest { finish(&c, false); take(&c, .rest) }
        if c.cargo > 0, case .carry? = c.aim {} else if c.cargo > 0, time - c.strikeAt > 7 { drop(&c) }
        switch c.aim {
        case .rest?:
            let agl = c.position.y - relief.top(c.position.x, c.position.z)
            if c.fatigue > 0.92, agl < 25, ahead(c, 70) < 3 { set(&c, .landing); c.landingStage = 9; forced(&c, f); return }
            c.goal = roost(c)
            startLanding(&c, f)
        case .scout(let s)?: scout(&c, f, s)
        case .protect(let s)?: protect(&c, f, s)
        case .harass(let s)?, .burn(let s)?, .snatch(let s)?: attack(&c, f, s)
        case .wreck(_, let s)?: attack(&c, f, s)
        case .tear(let e)?:
            if let t = field.engines.first(where: { $0.id == e }) { attack(&c, f, Spot(t.x, t.z)) } else { finish(&c, false) }
        case .hunt(let b)?: hunt(&c, f, b)
        case .carry(let a, let b)?:
            let s = c.stage < 2 ? a : b
            c.goal = Vec(s.x, relief.top(s.x, s.z), s.z)
            startLanding(&c, f)
        default: loiter(&c, f)
        }
    }

    private func orbit(_ c: inout Creature, _ f: Frame, _ s: Vec, _ radius: Double, _ height: Double, _ speed: Double) {
        let d = flat(c.position - s), a = atan2(d.x, d.z) + c.turn * (norm(d) > radius * 2 ? 0.15 : 0.65)
        let p = s + Vec(sin(a), 0, cos(a)) * radius
        fly(&c, Vec(p.x, height, p.z), speed, clearance: 10)
    }

    private func loiter(_ c: inout Creature, _ f: Frame) {
        if time >= c.whimAt {
            c.whimAt = time + 40 + 40 * roll()
            let pick = roll(), nerve = c.fear < 0.3 && c.fatigue < 0.45
            if nerve, pick < 0.25 + 0.5 * (c.temper - 0.5), let b = body(near: Spot(c.position.x, c.position.z), c.side, within: 170), peril(b.x, b.z, c.side) < 0.7 * c.temper {
                let s = Spot(b.x, b.z)
                take(&c, c.kind == .dragon && c.breath > 0.4 ? .burn(s) : c.kind == .eagle ? .scout(s) : .harass(s))
                return
            }
            if pick > 0.6 || c.fatigue > 0.4 { take(&c, .rest); return }
            var best = -99.0, spot = c.home
            for k in 0..<8 {
                let a = Double(k) * .pi / 4, q = c.home + Vec(sin(a), 0, cos(a)) * 30
                let p = Vec(q.x, relief.top(q.x, q.z) + 35, q.z), lift = breeze(p).y
                if lift > best { best = lift; spot = p }
            }
            c.goal = spot
        }
        if c.goal == Vec(0, 0, 0) { c.goal = c.home }
        set(&c, .soar)
        let s = c.goal
        orbit(&c, f, s, f.orbit, max(relief.top(s.x, s.z), c.home.y) + 38 + Double(c.id % 4) * 7, f.glideSpeed)
    }

    private func scout(_ c: inout Creature, _ f: Frame, _ s: Spot) {
        let centre = Vec(s.x, 0, s.z), base = relief.top(s.x, s.z)
        let near = span(c.position, centre) < f.orbit * 1.4
        set(&c, near ? .scout : .cruise)
        orbit(&c, f, centre, f.orbit, max(base + 60, 62) + Double(c.id % 3) * 8, f.glideSpeed * 1.05)
        guard near else { return }
        if c.strikeAt < c.since || time - c.strikeAt > 12 {
            c.strikeAt = time
            report(c, f)
            c.passes += 1
            if c.passes >= 5 { finish(&c, true) }
        }
    }

    private func report(_ c: Creature, _ f: Frame) {
        var seen = [Sighting]()
        let eyes = f.sight * (1 - (c.kind == .herald ? 0.2 : 0.45) * field.dark) * (1 - 0.35 * field.rain)
        for b in field.bodies where hostile(b.ember, c.side) {
            let p = Vec(b.x, relief.ground(b.x, b.z) + b.up + 1.5, b.z), d = norm(p - c.position)
            guard d < eyes, relief.clear(c.position, p) else { continue }
            let sure = clamp((1 - d / eyes) * 1.3 * (1 - 0.6 * b.cover), 0.05, 0.95)
            guard roll() < sure + 0.25 else { continue }
            let blur = (1 - sure) * 12
            seen.append(Sighting(body: b.id, x: b.x + (roll() - 0.5) * blur, z: b.z + (roll() - 0.5) * blur, men: max(1, (b.men * (1 + (roll() - 0.5) * (1 - sure))).rounded()), confidence: sure))
        }
        state.reports.append(Report(beast: c.id, side: c.side, seenAt: time, sightings: seen))
        if state.reports.count > 40 { state.reports.removeFirst() }
        emit(.report, c, men: Double(seen.count))
    }

    private func rival(_ c: Creature, _ s: Vec, _ within: Double) -> Int? {
        var best = within, out: Int?
        for o in state.creatures where o.fit && o.act.airborne && o.kind.flies && hostile(c, o) && !o.leaving {
            let d = norm(o.position - s)
            if d < best { best = d; out = o.id }
        }
        return out
    }

    private func protect(_ c: inout Creature, _ f: Frame, _ s: Spot) {
        let centre = Vec(s.x, 0, s.z)
        if (state.tick + c.id) % 30 == 0, c.foe == nil, let o = rival(c, centre + Vec(0, 40, 0), 130), c.kind != .eagle || state.creatures[o].kind != .dragon || allies(c, 120) >= 2 { c.foe = o }
        if let o = c.foe {
            let t = state.creatures[o]
            if t.fit, t.act.airborne, !t.leaving, span(t.position, centre) < 190 { chase(&c, f, t); return }
            c.foe = nil
        }
        set(&c, .soar)
        orbit(&c, f, centre, f.orbit * 1.1, max(relief.top(s.x, s.z) + 55, 58) + Double(c.id % 3) * 8, f.glideSpeed)
        if time - c.since > 420 { finish(&c, true) }
    }

    private func allies(_ c: Creature, _ within: Double) -> Int {
        state.creatures.filter { $0.id != c.id && $0.side == c.side && $0.fit && $0.act.airborne && norm($0.position - c.position) < within }.count
    }

    private func hunt(_ c: inout Creature, _ f: Frame, _ b: Int) {
        let t = state.creatures[b]
        if max(abs(c.position.x), abs(c.position.z)) > 280 { finish(&c, false); take(&c, .rest); return }
        if !t.fit || t.leaving { finish(&c, t.health <= 0 || t.leaving || t.act == .gone); return }
        if !t.act.airborne {
            set(&c, .soar)
            orbit(&c, f, t.position, f.orbit * 1.2, t.position.y + 50, f.glideSpeed)
            if time - c.since > 60 { finish(&c, true) }
            return
        }
        chase(&c, f, t)
    }

    private func chase(_ c: inout Creature, _ f: Frame, _ t: Creature) {
        if max(abs(c.position.x), abs(c.position.z)) > 280 { finish(&c, false); take(&c, .rest); set(&c, .cruise); fly(&c, c.home + Vec(0, 60, 0), f.glideSpeed * 1.1, clearance: 12); return }
        set(&c, .duel)
        c.mark = .beast(t.id)
        let g = frame(t), d = norm(t.position - c.position)
        if time < c.ready {
            let out = unit(flat(c.velocity), c.heading)
            fly(&c, c.position + out * 60 + Vec(0, 22, 0), f.glideSpeed * 1.2, clearance: 6)
            return
        }
        let lead = min(3, d / max(10, norm(c.velocity)))
        let above = d > 45 ? min(18, d * 0.2) : 0.5
        fly(&c, t.position + t.velocity * lead + Vec(0, above, 0), min(f.dive, f.glideSpeed * (c.position.y > t.position.y + 5 ? 1.9 : 1.35)), clearance: 5, direct: d < 60, dive: c.position.y > t.position.y + 12)
        guard d < (f.span + g.span) * 0.32 + 1 else { return }
        c.ready = time + 4 + 2 * roll()
        c.passes += 1
        let closing = norm(c.velocity - t.velocity)
        let claw = (f.mass * 1.4 + 260) * (0.35 + closing / 22), facing = dot(t.heading, unit(c.position - t.position))
        let answer = (g.mass * 1.4 + 260) * (0.35 + closing / 30) * clamp(0.35 + 0.5 * facing, 0.08, 0.85)
        let mine = clamp(answer / f.tough * 0.55 * (0.5 + roll()), 0, 0.4), theirs = clamp(claw / g.tough * 0.55 * (0.5 + roll()), 0, 0.4)
        emit(.clash, c, at: (c.position + t.position) * 0.5, direction: unit(c.velocity), mass: f.mass, speed: closing, target: .beast(t.id))
        var other = state.creatures[t.id]
        hurt(&other, theirs * 0.6, wing: theirs * 0.5, fear: 0.05)
        let shove = unit(c.velocity) * (closing * 0.35 * f.mass / (f.mass + g.mass))
        other.velocity += shove
        if other.fit, other.foe == nil, other.fear < 0.35, other.aim == nil { take(&other, .hunt(c.id)) }
        state.creatures[t.id] = other
        c.velocity -= unit(c.velocity) * (closing * 0.35 * g.mass / (f.mass + g.mass))
        hurt(&c, mine * 0.6, wing: mine * 0.5)
    }

    private func attack(_ c: inout Creature, _ f: Frame, _ s: Spot) {
        var point = Vec(s.x, relief.top(s.x, s.z), s.z), motion = 0.0
        var reach = f.reach
        switch c.aim {
        case .tear(let e)?:
            c.mark = .engine(e)
            if let t = field.engines.first(where: { $0.id == e }) { point.y += t.height * 0.6; reach += 1.5 }
        case .wreck(let w, _)?:
            c.mark = .wall(w)
            reach += 2
        case .burn? where Beasts.house(at: s) != nil:
            let b = Site.buildings[Beasts.house(at: s)!]
            c.mark = .building(b.id)
            point = Vec(b.at.x, relief.top(b.at.x, b.at.z), b.at.z)
        default:
            if c.mark == nil || c.stage == 0 {
                guard let b = body(near: s, c.side, within: 50) else { finish(&c, c.passes > 0); return }
                c.mark = .body(b.id)
            }
            guard case .body(let id)? = c.mark, let b = field.bodies.first(where: { $0.id == id }), b.men >= 1 else { c.mark = nil; c.stage = 0; loiter(&c, f); return }
            point = Vec(b.x, max(relief.ground(b.x, b.z) + b.up, relief.ground(b.x, b.z)), b.z)
            reach += b.radius
            motion = b.men
        }
        let burning = { if case .burn? = c.aim { return true }; return false }()
        let far = span(c.position, point)
        let over = relief.top(point.x, point.z) + f.belly + (burning ? 13 : 1.2)
        switch c.stage {
        case 0:
            set(&c, .cruise)
            if time == c.stageAt || c.stageAt + 1.5 * Beasts.dt > time { c.line = runIn(c, point, slow: burning) }
            let out = c.line * -1, far0 = burning ? 150.0 : c.kind == .dragon ? 125 : 90, beside = dot(unit(flat(point - c.position)), c.line) > 0.75
            if far > far0 && (beside || time - c.stageAt > 40) && c.position.y > point.y + 22 { c.stage = 1; c.stageAt = time }
            else { fly(&c, point + out * (burning ? 195 : 165) + Vec(0, burning ? 40 : 48, 0), f.glideSpeed * (burning ? 1.05 : 1.25), clearance: 8) }
            if time - c.stageAt > 90 { finish(&c, false) }
        case 1:
            set(&c, .dive)
            let aligned = dot(unit(flat(c.velocity), c.heading), unit(flat(point - c.position)))
            let high = far > 80 ? point.y + 34 : over
            if burning {
                let path = over + max(0, far - 50) * 0.2, closing = dot(flat(c.velocity), unit(flat(point - c.position)))
                fly(&c, Vec(point.x, path, point.z), f.stall * 1.22, clearance: 5, rate: clamp((path - c.position.y) * 0.9, -6, 4) - (far > 50 ? 0.2 * closing : 0))
            } else { fly(&c, Vec(point.x, max(high, over), point.z), far > 80 ? f.glideSpeed * 1.4 : f.dive, clearance: far > 60 ? 6 : 0.8, direct: far <= 80, dive: far <= 80 && c.position.y > over + 8) }
            if burning, aligned > 0.8, let at = aimed(c), norm(at - mouth(c)) < 33, c.jet <= 0, c.breath >= 0.25, time > c.ready {
                c.jet = 2.4
                c.ready = time + 12
                emit(.flameStart, c, at: mouth(c), direction: jetAim(c), radius: 34)
            }
            let gap = norm(c.position - (point + Vec(0, 1, 0)))
            if !burning, gap < reach + f.belly { strike(&c, f, point, motion) ; c.stage = 2; c.stageAt = time; set(&c, .pass) }
            else if far < 14 || (far < 60 && aligned < -0.2) || time - c.stageAt > (burning ? 34 : 26) { c.stage = 2; c.stageAt = time; set(&c, .pass) }
            if far < 30, time - c.strikeAt > 6, c.position.y - relief.top(c.position.x, c.position.z) < f.span { c.strikeAt = time; pass(c, f) }
        default:
            let old = time - c.stageAt
            set(&c, old < 1.2 ? .pass : .climb)
            let ahead = unit(flat(c.velocity), c.heading)
            if burning, c.jet > 0 {
                fly(&c, c.position + ahead * 80, f.stall * 1.22, clearance: 6, rate: clamp((relief.top(c.position.x, c.position.z) + f.belly + 12 - c.position.y) * 0.9, -2, 4))
                return
            }
            fly(&c, Vec(c.position.x + ahead.x * 80, max(point.y + 48, c.position.y + 6), c.position.z + ahead.z * 80), f.glideSpeed * 1.2, clearance: 8)
            if far > 95 || time - c.stageAt > 9 {
                c.stage = 0
                c.stageAt = time
                c.passes += 1
                if c.passes >= 3 || (burning && c.breath < 0.25) || c.fatigue > 0.7 { finish(&c, true) }
            }
        }
    }

    private func runIn(_ c: Creature, _ p: Vec, slow: Bool = false) -> Vec {
        let from = unit(flat(p - c.position), c.heading)
        var best = 1e9, out = from
        for k in 0..<12 {
            let a = Double(k) * .pi / 6, h = Vec(sin(a), 0, cos(a))
            var worst = 0.0
            for s in stride(from: -70.0, through: 70, by: 10) { worst = max(worst, relief.top(p.x + h.x * s, p.z + h.z * s) - p.y - max(0, abs(s) - 8) * 0.28) }
            let cost = worst * 0.12 - dot(h, from) * 0.6 + (slow ? dot(h, flat(field.wind)) * 0.06 : 0)
            if cost < best { best = cost; out = h }
        }
        return out
    }

    private func pass(_ c: Creature, _ f: Frame) {
        let w = wash(c, f)
        emit(.wash, c, direction: unit(c.velocity), mass: f.mass, speed: w.speed, shock: clamp(w.speed / 14), radius: w.radius)
        emit(.cry, c)
    }

    private func strike(_ c: inout Creature, _ f: Frame, _ point: Vec, _ men: Double) {
        let v = norm(c.velocity), along = unit(c.velocity)
        c.strikeAt = time
        pass(c, f)
        switch c.mark {
        case .engine(let e)?:
            let grip = min(5, v * 0.25)
            emit(.engineHit, c, at: point, direction: along, mass: f.mass, speed: grip, target: .engine(e))
            c.velocity -= along * grip
            hurt(&c, 0.012, wing: 0.008)
        case .wall(let w)?:
            let grip = min(6, v * 0.25)
            emit(.wallHit, c, at: point, direction: along, mass: f.mass, speed: grip, target: .wall(w))
            c.velocity -= along * grip
            hurt(&c, c.kind == .dragon ? 0.01 : 0.05, wing: 0.01)
        case .body(let id)?:
            guard let b = field.bodies.first(where: { $0.id == id }) else { return }
            let open = (1 - b.cover) * (1 - 0.55 * b.spears) * (1 - 0.4 * b.spread)
            var taken = 0.0
            if case .snatch? = c.aim {
                let most = c.kind == .dragon ? 3.0 : 1
                taken = min(b.men, roll() < 0.35 + 0.6 * open ? (c.kind == .dragon ? (1 + 2 * roll()).rounded() : 1) : 0, most)
                if taken > 0 {
                    c.cargo = Int(taken)
                    c.cargoBody = id
                    c.velocity *= f.mass / (f.mass + 90 * taken)
                    emit(.snatch, c, at: point, direction: along, men: taken, shock: 0.12, target: .body(id))
                }
            }
            let struck = min(b.men - taken, (c.kind == .dragon ? 7 : c.kind == .herald ? 2.2 : 1.6) * open * (0.5 + roll()))
            emit(.scatter, c, at: point, direction: along, mass: f.mass, speed: v, men: max(0, struck), shock: (c.kind == .dragon ? 0.3 : 0.14) * (1 - 0.5 * b.spears) * (1 - 0.6 * b.cover), radius: b.radius, target: .body(id))
            let thrusts = min(b.men, 20) * b.spears * 0.22 * (0.5 + roll())
            if thrusts > 0.2 {
                let bite = max(0, 260 - f.under) / f.tough
                emit(.spears, c, at: point, men: thrusts, target: .body(id))
                hurt(&c, thrusts * bite * 0.45, wing: thrusts * (c.kind == .dragon ? 0.002 : 0.012), fear: 0.015 * thrusts)
            }
        default: break
        }
    }

    private func ahead(_ c: Creature, _ distance: Double) -> Double {
        let d = unit(flat(c.velocity), c.heading), here = relief.top(c.position.x, c.position.z)
        var most = -99.0
        for k in 1...5 { let q = c.position + d * (distance * Double(k) / 5); most = max(most, relief.top(q.x, q.z) - here) }
        return most
    }

    private func roost(_ c: Creature) -> Vec {
        guard c.fatigue > 0.78 || c.wing < 0.85 else { return c.home }
        func cost(_ p: Vec) -> Double { span(c.position, p) + 9 * max(0, p.y + 14 - c.position.y) }
        var best = cost(c.home) * 0.7, out = c.home
        for s in Beasts.roosts {
            let p = Vec(s.x, relief.top(s.x, s.z), s.z), k = cost(p)
            if k < best, !field.bodies.contains(where: { hostile($0.ember, c.side) && hypot($0.x - p.x, $0.z - p.z) < 60 }) { best = k; out = p }
        }
        return out
    }

    private func startLanding(_ c: inout Creature, _ f: Frame) {
        let d = span(c.position, c.goal)
        if d > 170 {
            set(&c, .cruise)
            fly(&c, Vec(c.goal.x, max(c.goal.y + 32, c.goal.y + d * 0.1, 56), c.goal.z), f.glideSpeed * 1.1, clearance: 12)
            return
        }
        let away = unit(flat(c.goal - c.position)), wind = flat(field.wind)
        var best = -99.0, pick = away
        for k in 0..<12 {
            let a = Double(k) * .pi / 6, h = Vec(sin(a), 0, cos(a))
            var worst = 0.0
            for s in [12.0, 24, 40, 60, 80] { worst = max(worst, relief.top(c.goal.x - h.x * s, c.goal.z - h.z * s) - c.goal.y - s * 0.12) }
            let past = max(0, relief.top(c.goal.x + h.x * 14, c.goal.z + h.z * 14) - c.goal.y - 1)
            let score = -worst * 0.6 - past * 0.4 - dot(h, wind) * 0.22 + dot(h, away) * 0.4
            if score > best { best = score; pick = h }
        }
        c.mark = nil
        c.line = pick
        c.landingStage = 0
        set(&c, .landing)
        approach(&c, f, c.goal)
    }

    private func approach(_ c: inout Creature, _ f: Frame, _ spot: Vec) {
        let h = c.line, stall = f.stall
        if c.landingStage == 0 {
            let gate = spot - h * 78 + Vec(0, 16, 0)
            fly(&c, gate + Vec(0, clamp((span(c.position, gate) - 40) * 0.3, 0, 45), 0), f.glideSpeed * 1.12, clearance: 9)
            let aligned = dot(unit(flat(c.velocity), c.heading), h)
            if span(c.position, gate) < 26, aligned > 0.55 { c.landingStage = 1 }
            else if span(c.position, gate) < 26 || time - c.since > 45 {
                c.landingStage = 2
                c.since = time
            }
            return
        }
        if c.landingStage == 2 {
            fly(&c, spot - h * 140 + Vec(0, 34, 0), f.glideSpeed, clearance: 8)
            if span(c.position, spot - h * 140) < 45 || time - c.since > 20 {
                c.since = time
                if c.act == .landing { set(&c, .cruise) }
            }
            return
        }
        let s = dot(flat(spot - c.position), h)
        let line = spot - h * s
        let look = line + h * max(18, norm(c.velocity) * 1.4)
        let slow = max(c.kind == .dragon ? stall * 0.68 : 3.5, (2 * 2.6 * max(0, s)).squareRoot() - dot(flat(breeze(c.position)), h))
        let y = spot.y + f.belly - 0.3 + max(0, s) * 0.17
        let close = s < 40, along = dot(flat(c.velocity), h)
        let rate = clamp((y - c.position.y) * 0.9, close ? -2.6 : -3, 2.5) - (s > 0 ? 0.17 * along : 0)
        fly(&c, Vec(look.x, y, look.z), min(stall * 1.25, slow), clearance: close ? -f.belly : 1.5, direct: close, final: close, rate: rate)
        let height = c.position.y - relief.top(c.position.x, c.position.z) - f.belly
        if close, height < 0.12, c.act == .landing {
            if hypot(c.velocity.x, c.velocity.z) < stall * 1.35 { touch(&c, f) } else { c.landingStage = 2; c.since = time }
        } else if s < -22 { c.landingStage = 2; c.since = time; c.passes += 1 }
    }

    private func touch(_ c: inout Creature, _ f: Frame) {
        let speed = hypot(c.velocity.x, c.velocity.z)
        emit(.landing, c, direction: unit(c.velocity), mass: f.mass, speed: speed)
        c.give = clamp(c.velocity.y, -5, 0)
        c.sag = clamp(c.position.y - relief.top(c.position.x, c.position.z) - f.belly, -0.3, 0.35)
        c.velocity.y = c.give
        c.stalled = false
        c.slow = 0
        set(&c, .run)
    }

    private func forced(_ c: inout Creature, _ f: Frame) {
        let ahead = max(abs(c.position.x), abs(c.position.z)) > 200 ? unit(flat(c.home - c.position), c.heading) : unit(flat(c.velocity), c.heading)
        let height = c.position.y - relief.top(c.position.x, c.position.z) - f.belly
        fly(&c, c.position + ahead * 30, f.stall * (height > 6 ? 1.2 : 0.75), clearance: height > 8 ? 1 : -f.belly, final: height < 8, rate: height > 8 ? -3.2 : -0.5 - height * 0.25)
        if c.act == .landing, height < 0.15 {
            if c.velocity.y < -3.5 || norm(c.velocity - breeze(c.position)) > f.stall * 1.15 { bruise(&c, f, min(14, norm(c.velocity) * 0.5)) }
            if c.health > 0 { touch(&c, f) }
        }
    }

    private func roll(_ c: inout Creature, _ f: Frame) {
        let speed = hypot(c.velocity.x, c.velocity.z), next = max(0, speed - 5 * Beasts.dt)
        slide(&c, f, next)
        guard c.act == .run else { return }
        c.effort = max(0, c.effort - Beasts.dt)
        c.brake = clamp(next / 8)
        c.gait = (c.gait + next * Beasts.dt / (f.height * 1.3)).truncatingRemainder(dividingBy: 1)
        if next < 0.2 {
            c.velocity = Vec(0, 0, 0)
            c.brake = 0
            set(&c, .perched)
        }
    }

    private func crouch(_ c: inout Creature) {
        guard c.sag != 0 || c.give != 0 else { return }
        c.give += (-25 * c.sag - 10 * c.give) * Beasts.dt
        c.sag += c.give * Beasts.dt
        if abs(c.sag) < 1e-4, abs(c.give) < 1e-3 { c.sag = 0; c.give = 0 }
    }

    private func slide(_ c: inout Creature, _ f: Frame, _ speed: Double) {
        crouch(&c)
        let ahead = unit(flat(c.velocity), flat(c.heading))
        let old = relief.top(c.position.x, c.position.z), rising = c.velocity.y, high = c.position.y
        var p = c.position + ahead * (speed * Beasts.dt)
        let probe = c.position + ahead * f.belly
        let fallen = old - relief.top(p.x, p.z) > 0.35
        if fallen, c.act == .launch || speed > 4 {
            c.velocity = ahead * speed
            c.position = p
            c.position.y = old + f.belly + c.sag
            c.tookOff = time
            set(&c, .cruise)
            turn(&c, ahead)
            return
        }
        if fallen || relief.top(probe.x, probe.z) - old > f.belly * 1.5 || relief.top(p.x, p.z) - old > 0.12 + speed * Beasts.dt * 1.4 {
            c.velocity = ahead * 0.01
            p = c.position
        } else { c.velocity = ahead * speed }
        p.y = relief.top(p.x, p.z) + f.belly + c.sag
        c.velocity.y = rising + clamp((p.y - high) / Beasts.dt - rising, -0.6, 0.6)
        c.position = p
        c.bank *= 0.95
        c.pitch *= 0.95
        c.lift *= 0.95
        c.load = 1
        c.tuck *= 0.95
        c.rolling = 0
        turn(&c, ahead)
    }

    private func rest(_ c: inout Creature, _ f: Frame) {
        c.effort = max(0, c.effort - Beasts.dt)
        crouch(&c)
        c.velocity = Vec(0, c.give, 0)
        c.load = 1
        c.position.y = relief.top(c.position.x, c.position.z) + f.belly + c.sag
        c.bank *= 0.95
        c.pitch *= 0.95
        let able = c.wing >= 0.62 && c.net < 0.3 && c.fatigue < 0.75
        if c.act == .load {
            guard time - c.since > 6 else { return }
            if case .carry(let a, _)? = c.aim {
                if c.stage < 2 {
                    if let b = field.bodies.first(where: { hostile($0.ember, c.side) == false && hypot($0.x - a.x, $0.z - a.z) < 14 }) {
                        c.cargo = 1
                        c.cargoBody = b.id
                        c.stage = 2
                        emit(.lift, c, men: 1, target: .body(b.id))
                    } else { finish(&c, false) }
                } else {
                    drop(&c, gentle: true)
                    finish(&c, true)
                }
            }
            set(&c, .perched)
            return
        }
        if case .carry(let a, let b)? = c.aim, c.act == .perched {
            let s = c.stage < 2 ? a : b
            if hypot(c.position.x - s.x, c.position.z - s.z) < 26 { set(&c, .load); return }
        }
        if !able, c.wing < 0.62 || c.act == .downed {
            set(&c, .downed)
            if c.wing < 0.62 { crawl(&c, f) }
            if able { set(&c, .perched) }
            return
        }
        guard able else { return }
        if c.aim == .rest {
            if c.fatigue < 0.15, c.fear < 0.15 { finish(&c, true); c.whimAt = time + 30 + 60 * roll() }
            return
        }
        if c.landingStage != 7 {
        if c.aim == nil {
            guard time >= c.whimAt else { return }
            c.whimAt = time + 40 + 40 * roll()
            guard c.fatigue < 0.3, roll() < 0.5 else { return }
        }
        c.landingStage = 7
        }
        if c.lineAt > time - 6 {
            turn(&c, c.line)
            guard dot(c.heading, c.line) > 0.985 else { return }
            c.velocity = c.heading * 0.05
            c.landingStage = 0
            c.exit = c.line
            c.lineAt = -99
            c.spin = 0
            set(&c, .launch)
            emit(.takeoff, c)
            return
        }
        let far = max(abs(c.position.x), abs(c.position.z)) > 260, inward = unit(flat(c.position) * -1)
        var best = 1e9, pick = c.heading
        for k in 0..<16 {
            let a = Double(k) * .pi / 8, h = Vec(sin(a), 0, cos(a))
            var cost = 0.0
            let across = Vec(-h.z, 0, h.x) * (f.span * 0.45)
            for s in [4.0, 9, 16, 24, 34, 46, 60, 80, 105, 135] {
                let q = c.position + h * s, wide = s > 20
                let floor = max(relief.top(q.x, q.z), wide ? relief.top(q.x + across.x, q.z + across.z) : -99, wide ? relief.top(q.x - across.x, q.z - across.z) : -99)
                cost = max(cost, floor - c.position.y + (wide ? 3 : 0) - max(s * 0.03, (s - 20) * 0.13))
            }
            cost += dot(h, flat(field.wind)) * 0.12 - (far ? 3 * dot(h, inward) : 0)
            if cost < best { best = cost; pick = h }
        }
        c.line = pick
        c.lineAt = time
    }

    private func launch(_ c: inout Creature, _ f: Frame) {
        let speed = hypot(c.velocity.x, c.velocity.z), next = speed + 5.5 * Beasts.dt
        c.effort = min(1, c.effort + 3 * Beasts.dt)
        c.phase = (c.phase + Beasts.dt * f.beat * 1.15).truncatingRemainder(dividingBy: 1)
        if c.landingStage == 8 {
            c.velocity += Vec(0, 13 * Beasts.dt, 0) + unit(flat(c.velocity), c.heading) * (3 * Beasts.dt)
            settle(&c, f, final: true)
            if c.velocity.y > 3.2 { c.landingStage = 0; c.tookOff = time; set(&c, .cruise) }
            return
        }
        slide(&c, f, next)
        guard c.act == .launch else { return }
        c.gait = (c.gait + next * Beasts.dt / (f.height * 1.6)).truncatingRemainder(dividingBy: 1)
        c.fatigue = clamp(c.fatigue + Beasts.dt / f.stamina)
        let wind = dot(unit(c.velocity), flat(field.wind)), v = max(0, next - wind)
        let area = f.area * c.wing, stall = f.stall / c.wing.squareRoot()
        let helped = v * v + pow(f.flap * (1 - 0.4 * c.fatigue) * c.wing, 2) * max(0, 1 - v / (1.6 * stall))
        let ready = 0.5 * Beasts.air * area * f.lift * 0.95 * helped > f.mass * Beasts.gravity * 1.08 && time - c.since > 0.5
        let stuck = speed < 0.5 && time - c.since > 0.6
        if ready || stuck || time - c.since > 9 {
            if stuck { c.velocity = c.heading * 0.5 }
            c.landingStage = 8
            c.tookOff = time
        }
    }

    private func crawl(_ c: inout Creature, _ f: Frame) {
        c.leaving = true
        let out = Vec(c.position.x > 60 ? 380 : c.position.x < -60 ? -380 : c.position.x, 0, c.position.x > 60 || c.position.x < -60 ? c.position.z : c.position.z < -45 ? -380 : 380)
        turn(&c, unit(flat(out - c.position)))
        c.velocity = c.heading * 0.01
        let before = c.position
        slide(&c, f, f.pace * (1 - 0.5 * c.fatigue))
        c.gait = (c.gait + span(before, c.position) / (f.height * 1.1)).truncatingRemainder(dividingBy: 1)
        c.velocity = Vec(0, 0, 0)
        if time - c.since > 240 { c.act = .gone; emit(.left, c, reason: .hurt) }
    }

    private func tumble(_ c: inout Creature, _ f: Frame) {
        let v = norm(c.velocity)
        c.velocity -= unit(c.velocity) * min(v, 0.5 * Beasts.air * v * v * f.area * 0.35 / f.mass * Beasts.dt)
        c.velocity.y -= Beasts.gravity * Beasts.dt
        c.effort = 0
        c.bank += 1.1 * Beasts.dt * c.turn
        c.pitch = max(-1.1, c.pitch - 0.7 * Beasts.dt)
        var next = c.position + c.velocity * Beasts.dt
        let was = relief.top(c.position.x, c.position.z)
        var floor = relief.top(next.x, next.z)
        if floor > next.y - f.belly, floor - was > 1.5 * max(0.2, span(next, c.position)) {
            c.velocity = Vec(c.velocity.x * -0.2, c.velocity.y, c.velocity.z * -0.2)
            next = Vec(c.position.x, next.y, c.position.z)
            floor = was
        }
        if next.y <= floor + f.belly * 0.6 {
            next.y = floor + f.belly * 0.6
            emit(.crash, c, at: next, direction: unit(c.velocity), mass: f.mass, speed: norm(c.velocity), men: 0, shock: 0.4, radius: f.span * 0.3)
            c.velocity = Vec(0, 0, 0)
            set(&c, .dead)
        }
        c.position = next
    }
}


extension Beasts {
    private func open(_ gate: Int) -> Bool { Site.gates[gate].kind == .ramp || field.gates[gate] <= 0.05 }

    private func solid(_ w: Site.Wall) -> Bool { state.walls[w.id] > 0.3 }

    private func throat(_ x: Double, _ z: Double, _ radius: Double) -> Bool {
        for g in Site.gates where open(g.id) && g.width >= radius * 2.2 && hypot(g.at.x - x, g.at.z - z) < g.width / 2 - radius * 0.7 + 0.6 { return true }
        for g in Site.gates where open(g.id) && g.width >= radius * 2.2 {
            guard let w = Site.walls.first(where: { $0.ring == g.ring && Site.distance(g.at, $0.from, $0.to) < 1.6 }) else { continue }
            let d = unit(Vec(w.to.x - w.from.x, 0, w.to.z - w.from.z)), to = Vec(x - g.at.x, 0, z - g.at.z)
            if abs(dot(to, d)) < g.width / 2 - radius * 0.7, abs(to.x * -d.z + to.z * d.x) < w.thickness / 2 + radius + 1 { return true }
        }
        for b in state.breaches {
            guard hypot(x - b.x, z - b.z) < 14, let w = Site.walls.first(where: { Site.distance(b, $0.from, $0.to) < 1.6 }) else { continue }
            let d = unit(Vec(w.to.x - w.from.x, 0, w.to.z - w.from.z)), to = Vec(x - b.x, 0, z - b.z)
            if abs(dot(to, d)) < Beasts.gap - radius * 0.7, abs(to.x * -d.z + to.z * d.x) < w.thickness / 2 + radius + 1 { return true }
        }
        return false
    }

    private func blocked(_ a: Vec, _ b: Vec, _ radius: Double) -> Bool {
        for w in Site.walls where solid(w) {
            let r = Vec(b.x - a.x, 0, b.z - a.z), s = Vec(w.to.x - w.from.x, 0, w.to.z - w.from.z)
            let det = r.x * s.z - r.z * s.x
            guard abs(det) > 1e-9 else { continue }
            let ox = w.from.x - a.x, oz = w.from.z - a.z
            let t = (ox * s.z - oz * s.x) / det, u = (ox * r.z - oz * r.x) / det
            if t >= 0, t <= 1, u >= -0.03, u <= 1.03 {
                if !throat(a.x + r.x * t, a.z + r.z * t, radius) { return true }
            }
        }
        return false
    }

    private func route(_ c: Creature, _ goal: Vec, _ radius: Double) -> Vec {
        if !blocked(c.position, goal, radius) { return goal }
        let n = Site.zones.count
        var cost = [Double](repeating: .infinity, count: n), next = [Int](repeating: -1, count: n), done = [Bool](repeating: false, count: n)
        for z in Site.zones {
            let p = Vec(z.at.x, 0, z.at.z)
            let d = span(p, goal)
            if d < 90, !blocked(p, goal, radius) { cost[z.id] = d }
        }
        for _ in 0..<n {
            var at = -1
            for i in 0..<n where !done[i] && cost[i].isFinite && (at < 0 || cost[i] < cost[at]) { at = i }
            if at < 0 { break }
            done[at] = true
            for p in Site.paths where p.from == at || p.to == at {
                if let g = p.gate, !(open(g) && Site.gates[g].width >= radius * 2.2) { continue }
                let o = p.from == at ? p.to : p.from
                let d = cost[at] + hypot(Site.zones[at].at.x - Site.zones[o].at.x, Site.zones[at].at.z - Site.zones[o].at.z) / max(0.2, p.pace)
                if d < cost[o] { cost[o] = d; next[o] = at }
            }
        }
        var best = Double.infinity, out: Vec?
        for z in Site.zones where cost[z.id].isFinite {
            let p = Vec(z.at.x, 0, z.at.z), d = span(p, c.position)
            if d + cost[z.id] < best, !blocked(c.position, p, radius) {
                best = d + cost[z.id]
                out = p
                if d < 5, next[z.id] >= 0 {
                    let q = Vec(Site.zones[next[z.id]].at.x, 0, Site.zones[next[z.id]].at.z)
                    if !blocked(c.position, q, radius) { out = q } else if let g = Site.paths.first(where: { ($0.from == z.id && $0.to == next[z.id]) || ($0.to == z.id && $0.from == next[z.id]) })?.gate { out = Vec(Site.gates[g].at.x, 0, Site.gates[g].at.z) }
                }
            }
        }
        for b in state.breaches {
            guard let w = Site.walls.first(where: { Site.distance(b, $0.from, $0.to) < 1.6 }) else { continue }
            let d = unit(Vec(w.to.x - w.from.x, 0, w.to.z - w.from.z)), n = Vec(-d.z, 0, d.x) * (w.thickness / 2 + radius + 2), at = Vec(b.x, 0, b.z)
            for side in [1.0, -1] {
                let p = at + n * side, q = at - n * side
                guard dot(flat(c.position) - at, n) * side > 0, !blocked(c.position, p, radius), !blocked(p, q, radius) else { continue }
                var on = blocked(q, goal, radius) ? Double.infinity : span(q, goal)
                for z in Site.zones where cost[z.id].isFinite {
                    let k = Vec(z.at.x, 0, z.at.z), e = span(q, k) + cost[z.id]
                    if e < on, !blocked(q, k, radius) { on = e }
                }
                let total = span(c.position, p) + span(p, q) + on
                if total < best { best = total; out = span(c.position, p) < 2.5 ? q : p }
            }
        }
        return out ?? goal
    }

    private func reachable(_ c: Creature, _ goal: Vec) -> Bool {
        let r = frame(c).radius
        return !blocked(c.position, goal, r) || route(c, goal, r) != goal
    }

    @discardableResult
    private func walk(_ c: inout Creature, _ goal: Vec, _ pace: Double, near: Double) -> Bool {
        let f = frame(c), dt = Beasts.dt
        if span(c.position, goal) < near { halt(&c, f); return true }
        if (state.tick + c.id * 7) % 60 == 0 || c.way == Vec(0, 0, 0) || span(c.way, c.position) < 1.5 { c.way = route(c, goal, f.radius) }
        var d = unit(flat(c.way - c.position), c.heading)
        if c.kind == .warden, c.act != .panic {
            for flame in field.fires {
                let away = Vec(c.position.x - flame.x, 0, c.position.z - flame.z), gap = norm(away) - flame.radius - f.radius
                if gap < 9 { d = unit(d + unit(away) * (1.4 * (1 - gap / 9) + 0.4)) }
            }
        }
        let slope = (relief.ground(c.position.x + d.x * 1.5, c.position.z + d.z * 1.5) - relief.ground(c.position.x, c.position.z)) / 1.5
        let speed = pace * (1 - 0.45 * c.fatigue) * (1 - 0.8 * c.net) * (0.55 + 0.45 * c.health) / (1 + max(0, slope) * 1.6 + max(0, -slope) * 0.5) * (1 - 0.15 * field.rain)
        turn(&c, d)
        let straight = clamp((dot(d, c.heading) - 0.2) / 0.75), coast = (2 * 0.8 * Beasts.gaits[c.kind.rawValue].stop * max(0, span(c.position, goal) - near) + 0.05).squareRoot()
        drive(&c, c.heading * min(speed * straight, coast))
        advance(&c, f)
        c.fatigue = clamp(c.fatigue + dt * pow(max(0, speed / f.pace), 1.5) * (0.4 + max(0, slope)) / f.stamina * 0.7)
        return false
    }

    private func advance(_ c: inout Creature, _ f: Frame) {
        let old = c.position
        var p = old + c.velocity * Beasts.dt
        for w in Site.walls where solid(w) {
            let near = w.thickness / 2 + f.radius
            let q = Relief.nearest(p.x, p.z, w)
            let d = hypot(p.x - q.x, p.z - q.z)
            guard d < near, !throat(p.x, p.z, f.radius) else { continue }
            let was = Relief.nearest(old.x, old.z, w)
            let n = unit(Vec(old.x - was.x, 0, old.z - was.z))
            p.x = q.x + n.x * near
            p.z = q.z + n.z * near
        }
        let stride = Vec(p.x - old.x, 0, p.z - old.z), most = max(0.03, norm(c.velocity) * Beasts.dt * 1.5)
        if norm(stride) > most { p = old + unit(stride) * most }
        if blocked(old, p, f.radius) { p = old; c.velocity = Vec(0, 0, 0) }
        p.x = clamp(p.x, Site.west + 2, Site.east - 2)
        p.z = clamp(p.z, Site.north + 2, Site.south - 2)
        c.gait = (c.gait + span(old, p) / (f.height * 0.85)).truncatingRemainder(dividingBy: 1)
        p.y = relief.ground(p.x, p.z)
        c.position = p
        c.load = 1
    }

    private func footstep(_ c: inout Creature) {
        let f = frame(c)
        c.position.y = relief.ground(c.position.x, c.position.z)
        if c.act == .panic {
            let run = c.home
            walk(&c, run, f.pace * 1.9, near: 5)
            if time - c.strikeAt > 1.4 {
                for b in field.bodies where hypot(b.x - c.position.x, b.z - c.position.z) < b.radius + f.radius {
                    c.strikeAt = time
                    emit(.scatter, c, direction: c.heading, mass: f.mass, speed: norm(c.velocity), men: 1.2 * roll(), shock: 0.12, radius: b.radius, target: .body(b.id))
                }
            }
            if span(c.position, c.home) < 6 || time - c.since > 100 { set(&c, c.leaving ? .walk : .idle); c.fear *= 0.5 }
            return
        }
        if c.leaving {
            set(&c, .walk)
            walk(&c, c.home, f.pace, near: 5)
            return
        }
        if c.net > 0.85 { halt(&c, f); return }
        if brawl(&c, f) { return }
        switch c.aim {
        case .push(let e, let s)?: shove(&c, f, e, s)
        case .batter(let g)?: ramGate(&c, f, g)
        case .hurl(let s)?: hurl(&c, f, s)
        case .march(let s)?:
            set(&c, .walk)
            if walk(&c, Vec(s.x, 0, s.z), f.pace, near: 4) { finish(&c, true) }
            else if time - c.since > 900 { finish(&c, false) }
        case .tear(let e)?:
            guard let t = field.engines.first(where: { $0.id == e }) else { finish(&c, true); return }
            smash(&c, f, Vec(t.x, 0, t.z), 1.8 + f.radius, .engine(e), .engineHit)
        case .wreck(let w, let s)?:
            guard Site.walls.indices.contains(w), solid(Site.walls[w]) else { finish(&c, true); return }
            let wall = Site.walls[w], q = Relief.nearest(s.x, s.z, wall), here = Relief.nearest(c.position.x, c.position.z, wall)
            let n = unit(Vec(c.position.x - here.x, 0, c.position.z - here.z))
            smash(&c, f, Vec(q.x, 0, q.z) + n * (wall.thickness / 2 + f.radius + 0.4), 1.6, .wall(w), .wallHit)
        case .rest?:
            set(&c, .walk)
            if walk(&c, c.home, f.pace, near: 6) {
                set(&c, .idle)
                if c.fatigue < 0.15, c.fear < 0.2 { finish(&c, true) }
            }
        case .leave?: c.leaving = true
        default: idle(&c, f)
        }
    }

    private func idle(_ c: inout Creature, _ f: Frame) {
        halt(&c, f)
        set(&c, .idle)
        guard time >= c.whimAt else { return }
        c.whimAt = time + 20 + 20 * roll()
        guard c.fear < 0.35, c.fatigue < 0.6 else { if span(c.position, c.home) > 14 { take(&c, .rest) }; return }
        let here = Spot(c.position.x, c.position.z)
        if c.kind == .warden {
            var best = 260.0, engine: Int?
            for e in field.engines where hostile(e.ember, .wild) {
                let d = hypot(e.x - here.x, e.z - here.z)
                if d < best { best = d; engine = e.id }
            }
            if let e = engine, roll() < 0.6 { take(&c, .tear(engine: e)); return }
            if let b = body(near: here, .wild, within: 240) { take(&c, .march(Spot(b.x, b.z))) }
        } else if let b = body(near: here, c.side, within: 25 + 25 * c.temper), reachable(c, Vec(b.x, 0, b.z)) {
            take(&c, .march(Spot(b.x, b.z)))
        }
    }

    private func brawl(_ c: inout Creature, _ f: Frame) -> Bool {
        var best = 99.0, foe: Body?
        for b in field.bodies where hostile(b.ember, c.side) && b.men >= 1 && b.up < 4 {
            let d = hypot(b.x - c.position.x, b.z - c.position.z) - b.radius
            if d < best, d < f.reach, abs(relief.ground(b.x, b.z) - c.position.y) < 4 { best = d; foe = b }
        }
        guard let b = foe else { return false }
        if case .batter? = c.aim, time - c.strikeAt < 2.5 { return false }
        let at = Vec(b.x, 0, b.z)
        if blocked(c.position, at, 0.3) { return false }
        ready(&c, .maul)
        c.mark = .body(b.id)
        let d = unit(flat(at - c.position), c.heading)
        turn(&c, d)
        stay(&c, f)
        c.fatigue = clamp(c.fatigue + Beasts.dt / f.stamina * 0.8)
        if time - c.strikeAt > interval(c), dot(d, c.heading) > 0.6 {
            c.strikeAt = time
            let sweep = (c.kind == .warden ? 4.5 : 1.7) * (1 - 0.35 * b.spears) * (1 - 0.4 * b.spread) * (0.5 + roll()) * (1 - 0.4 * c.fatigue)
            emit(.scatter, c, at: at, direction: d, mass: c.kind == .warden ? 700 : 90, speed: 6, men: min(b.men, sweep), shock: c.kind == .warden ? 0.09 : 0.035, radius: 3, target: .body(b.id))
        }
        return true
    }

    private func shove(_ c: inout Creature, _ f: Frame, _ e: Int, _ s: Spot) {
        guard let t = field.engines.first(where: { $0.id == e }) else { finish(&c, false); return }
        c.mark = .engine(e)
        let at = Vec(t.x, 0, t.z), to = Vec(s.x, 0, s.z)
        if span(at, to) < 4 { finish(&c, true); return }
        let d = unit(flat(to - at)), side = Vec(-d.z, 0, d.x) * (Double(c.id % 2) * 2 - 1) * 1.6
        let spot = at - d * (1.8 + f.radius) + side
        if span(c.position, spot) > 1.4 { set(&c, .walk); walk(&c, spot, f.pace * 1.15, near: 0.6) }
        else {
            set(&c, .push)
            turn(&c, d)
            drive(&c, flat(spot - c.position) * 1.2)
            advance(&c, f)
            c.fatigue = clamp(c.fatigue + Beasts.dt / f.stamina * 0.7)
            if time - c.strikeAt > 1 { c.strikeAt = time; emit(.push, c, direction: d, mass: f.mass, speed: 0, target: .engine(e)) }
        }
        if c.fatigue > 0.92 { finish(&c, false); take(&c, .rest) }
    }

    private func ramGate(_ c: inout Creature, _ f: Frame, _ g: Int) {
        let gate = Site.gates[g]
        guard !open(g) else { finish(&c, true); return }
        guard let w = Site.walls.first(where: { $0.ring == gate.ring && Site.distance(gate.at, $0.from, $0.to) < 1.6 }) else { finish(&c, false); return }
        let here = Relief.nearest(c.position.x, c.position.z, w)
        var n = unit(Vec(-(w.to.z - w.from.z), 0, w.to.x - w.from.x))
        if dot(n, Vec(c.position.x - here.x, 0, c.position.z - here.z)) < 0 { n *= -1 }
        smash(&c, f, Vec(gate.at.x, 0, gate.at.z) + n * (w.thickness / 2 + f.radius + 0.3) + Vec(-n.z, 0, n.x) * (Double(c.id % 3) - 1) * 1.3, 1.2, .gate(g), .gateHit)
        if c.act == .maul { set(&c, .batter) }
    }

    private func smash(_ c: inout Creature, _ f: Frame, _ spot: Vec, _ near: Double, _ target: Target, _ kind: Event.Kind) {
        c.mark = target
        if span(c.position, spot) > near {
            if c.act != .walk, time - c.strikeAt > 1 { set(&c, .walk) }
            walk(&c, spot, f.pace, near: near * 0.7)
            if c.act == .walk, time - c.since > 900 { finish(&c, false) }
            return
        }
        stay(&c, f)
        if c.act != .tear, c.act != .batter { ready(&c, c.kind == .warden || kind == .wallHit || kind == .engineHit ? .tear : .batter) }
        let at: Vec
        switch target {
        case .gate(let g): at = Vec(Site.gates[g].at.x, c.position.y + 2.2, Site.gates[g].at.z)
        case .wall(let w): let q = Relief.nearest(c.position.x, c.position.z, Site.walls[w]); at = Vec(q.x, c.position.y + (c.kind == .warden ? 6 : 2.2), q.z)
        case .engine(let e): at = field.engines.first { $0.id == e }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.height * 0.5, $0.z) } ?? spot
        default: at = spot
        }
        let d = unit(flat(at - c.position), c.heading)
        turn(&c, d)
        c.fatigue = clamp(c.fatigue + Beasts.dt / f.stamina * 0.7)
        if time - c.strikeAt > interval(c), dot(d, c.heading) > 0.85 {
            c.strikeAt = time
            emit(kind, c, at: at, direction: d, mass: c.kind == .warden ? 650 : 190, speed: (c.kind == .warden ? 6.5 : 5.5) * (1 - 0.3 * c.fatigue), target: target)
        }
        if c.fatigue > 0.92 { finish(&c, false); take(&c, .rest) }
    }

    private func hurl(_ c: inout Creature, _ f: Frame, _ s: Spot) {
        let to = Vec(s.x, relief.ground(s.x, s.z) + 1, s.z), d = span(c.position, to), v = 19.0
        if d > 30 { set(&c, .walk); walk(&c, to, f.pace, near: 29); if time - c.since > 600 { finish(&c, false) }; return }
        stay(&c, f)
        ready(&c, .hurl)
        let h = unit(flat(to - c.position), c.heading)
        turn(&c, h)
        guard time - c.strikeAt > interval(c), dot(h, c.heading) > 0.97 else { return }
        c.strikeAt = time
        let hand = c.position + Vec(0, f.height * 0.95, 0), y = to.y - hand.y, g = Beasts.gravity
        let root = pow(v, 4) - g * (g * d * d + 2 * y * v * v)
        guard root > 0 else { finish(&c, false); return }
        let angle = atan((v * v - root.squareRoot()) / (g * max(1, d))) + (roll() - 0.5) * 0.06
        let sway = (roll() - 0.5) * 0.1, a = Vec(h.x * cos(sway) - h.z * sin(sway), 0, h.x * sin(sway) + h.z * cos(sway))
        let mass = 35 + 25 * roll()
        state.stones.append(Stone(beast: c.id, from: hand, velocity: a * (v * cos(angle)) + Vec(0, v * sin(angle), 0), born: time, mass: mass))
        c.fatigue = clamp(c.fatigue + 0.025)
        c.passes += 1
        emit(.stoneThrown, c, at: hand, direction: a, mass: mass, speed: v)
        if c.passes >= 14 || c.fatigue > 0.9 { finish(&c, true); if c.fatigue > 0.6 { take(&c, .rest) } }
    }

    private func land() {
        if !state.stones.isEmpty {
            let flying = state.stones
            state.stones = flying.filter { s in
                let p = s.position(time), floor = relief.top(p.x, p.z)
                guard p.y <= floor || time - s.born > 12 else { return true }
                let v = s.velocity - Vec(0, Beasts.gravity * (time - s.born), 0)
                var target: Target?
                if floor - relief.ground(p.x, p.z) > 1 { target = Site.walls.min { Site.distance(Spot(p.x, p.z), $0.from, $0.to) < Site.distance(Spot(p.x, p.z), $1.from, $1.to) }.map { .wall($0.id) } }
                let c = state.creatures[s.beast]
                emit(.stoneLands, c, at: p, direction: unit(v), mass: s.mass, speed: norm(v), radius: 2.5, target: target)
                if target == nil {
                    for b in field.bodies where hypot(b.x - p.x, b.z - p.z) < b.radius + 1.5 && abs(relief.ground(b.x, b.z) + b.up - p.y) < 5 {
                        emit(.scatter, c, at: p, direction: unit(v), mass: s.mass, speed: norm(v), men: min(b.men, 1.8 * (1 - 0.7 * b.cover) * (1 - 0.5 * b.spread) * (0.4 + roll())), shock: 0.05, radius: 2.5, target: .body(b.id))
                    }
                }
                return false
            }
        }
        guard !state.shots.isEmpty else { return }
        let now = time, due = state.shots.filter { $0.lands <= now }
        if due.isEmpty { return }
        state.shots.removeAll { $0.lands <= now }
        for s in due { resolve(s) }
    }

    private static func flight(_ m: Missile) -> (speed: Double, drag: Double, mass: Double, spread: Double, reach: Double) {
        switch m {
        case .arrow: return (55, 0.0022, 0.055, 0.024, 170)
        case .fireArrow: return (44, 0.0035, 0.075, 0.034, 110)
        case .bolt: return (72, 0.0011, 1.1, 0.009, 320)
        case .net: return (24, 0.01, 9, 0.055, 34)
        }
    }

    private func target(_ c: Creature) -> Vec { c.position + Vec(0, c.kind.flies ? 0 : frame(c).height * 0.55, 0) }

    private func areas(_ c: Creature, _ d: Vec) -> (wing: Double, body: Double) {
        let f = frame(c)
        guard c.kind.flies else { return (0, f.bodyArea) }
        let up = Vec(0, cos(c.bank), 0) + unit(cross(c.heading, Vec(0, 1, 0)), Vec(1, 0, 0)) * sin(c.bank)
        return (f.area * (c.act.airborne ? 0.75 * (1 - 0.5 * c.tuck) : 0.1) * max(0.08, abs(dot(d, up))), f.bodyArea)
    }

    private func spread(_ m: Missile, _ skill: Double) -> Double {
        Beasts.flight(m).spread * (1.7 - skill) * (1 + 0.9 * field.dark) * (1 + 0.4 * field.rain + 0.5 * field.gust)
    }

    func odds(_ missile: Missile, from: Vec, at beast: Int, skill: Double = 0.6) -> Odds? {
        guard state.creatures.indices.contains(beast), state.creatures[beast].fit else { return nil }
        let c = state.creatures[beast], k = Beasts.flight(missile), to = target(c), d = to - from, r = norm(d)
        guard r < k.reach, r > 0.5 else { return nil }
        let square = k.speed * k.speed * exp(-2 * k.drag * r) - 2 * Beasts.gravity * d.y
        guard square > 170, relief.clear(from, to) else { return nil }
        let end = square.squareRoot(), t = 2 * r / (k.speed + end)
        let a = areas(c, d / r), size = (a.wing + a.body) / .pi, s = spread(missile, skill) * r
        let miss = c.act.airborne ? 0.5 * 2.2 * t * t : 0.3 * norm(c.velocity) * t
        return Odds(chance: size / (size + 2 * s * s) * exp(-miss * miss / (size + 2 * s * s)), time: t, energy: 0.5 * k.mass * square, distance: r)
    }

    @discardableResult
    func loose(_ missile: Missile, from: Vec, count: Int, at beast: Int, skill: Double = 0.6) -> Odds? {
        guard count > 0, let o = odds(missile, from: from, at: beast, skill: skill) else { return nil }
        let c = state.creatures[beast]
        state.shots.append(Shot(missile: missile, beast: beast, from: from, aimed: target(c) + c.velocity * o.time, count: count, skill: skill, lands: time + o.time))
        return o
    }

    private func resolve(_ s: Shot) {
        var c = state.creatures[s.beast]
        guard c.fit else { return }
        let f = frame(c), k = Beasts.flight(s.missile), at = target(c), d = at - s.from, r = max(1, norm(d)), dir = d / r
        let off = at - s.aimed, miss = norm(off - dir * dot(off, dir))
        let a = areas(c, dir), size = (a.wing + a.body) / .pi, sway = spread(s.missile, s.skill) * r, wide = size + 2 * sway * sway
        let hits = (Double(s.count) * size / wide * exp(-miss * miss / wide) + roll()).rounded(.down)
        guard hits >= 1 else { return }
        let relative = c.velocity - dir * k.speed * exp(-k.drag * r)
        let square = max(0, dot(relative, relative) - 2 * Beasts.gravity * max(0, d.y))
        let energy = 0.5 * k.mass * square
        let wingHits = c.act.airborne ? hits * a.wing / (a.wing + a.body) : 0, bodyHits = hits - wingHits
        let hide = dir.y > 0.25 ? f.under : f.back
        switch s.missile {
        case .net:
            let was = c.net
            c.net = min(1, c.net + hits * 9 / (f.strength * 130 + 4) * (c.kind == .warden ? 0.3 : 1))
            c.fear += 0.04
            if was < 0.5, c.net >= 0.5 { emit(.netted, c) }
        case .arrow, .fireArrow, .bolt:
            let rip = (s.missile == .bolt ? 1.6 : 0.075) / f.area.squareRoot() * 0.1 * 2.2
            let harm = bodyHits * max(0, energy - hide) / f.tough
            let nick = c.kind.flies ? wingHits * rip : 0
            let left = c.left
            hurt(&c, harm, wing: min(0.35, nick), fear: 0.0008 * hits + (s.missile == .bolt ? 0.05 : 0))
            if harm + nick > 0.004 {
                let side = Vec(cos(c.yaw), 0, -sin(c.yaw)), front = Vec(-sin(c.yaw), 0, -cos(c.yaw)), size = c.kind.flies ? f.belly * 0.8 : f.radius * 0.7
                let shift = Double((s.beast * 7 + Int(s.lands * 60)) % 11) / 11 - 0.5
                var place = Vec(-dot(dir, side) * size, -dir.y * size, dot(dir, front) * size) + Vec(0, shift * size, shift * size * 1.6)
                if !c.kind.flies { place.y += f.height * 0.6 }
                if nick > harm { place = Vec((c.left > left ? -1 : 1) * f.span * (0.27 + 0.2 * shift), 0.1, shift * 0.8) }
                c.scars.append(Scar(place: place, size: clamp((harm + nick) * 3, 0.1, 1)))
                if c.scars.count > 4 { c.scars.removeFirst() }
            }
            if s.missile == .fireArrow, c.kind != .dragon {
                let catches = c.kind == .warden ? 0.012 : 0.003
                c.alight = min(1, c.alight + hits * catches * (1 - 0.7 * field.rain))
                c.fear += hits * (c.kind == .warden ? 0.004 : 0.001)
            }
        }
        state.creatures[s.beast] = c
    }

    func kindle(x: Double, y: Double, z: Double, radius: Double, power: Double, seconds: Double) {
        guard (x + y + z + radius + power + seconds).isFinite else { return }
        state.lights.append(Light(position: Vec(x, y, z), radius: radius, power: clamp(power), until: time + seconds))
    }

    private func mouth(_ c: Creature) -> Vec { c.position + c.heading * (frame(c).span * 0.28) + Vec(0, 0.4, 0) }

    static func house(at s: Spot) -> Int? { Site.buildings.first { hypot($0.at.x - s.x, $0.at.z - s.z) < 5 }?.id }

    private func aimed(_ c: Creature) -> Vec? {
        switch c.mark {
        case .body(let id)?: return field.bodies.first { $0.id == id }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.up + 1, $0.z) }
        case .building(let id)?: let b = Site.buildings[id]; return Vec(b.at.x, relief.ground(b.at.x, b.at.z) + b.height * 0.8, b.at.z)
        default: return nil
        }
    }

    private func jetAim(_ c: Creature) -> Vec {
        let ahead = unit(c.heading + Vec(0, -0.45, 0))
        guard let at = aimed(c) else { return ahead }
        let d = unit(at - mouth(c))
        let cosine = dot(d, c.heading)
        return cosine > 0.7 ? d : unit(ahead * 0.8 + d * 0.2, ahead)
    }

    private func inCone(_ c: Creature, _ p: Vec, _ radius: Double) -> Bool {
        let m = mouth(c), d = p - m, r = norm(d)
        guard r < 34 else { return false }
        return dot(d, jetAim(c)) > r * cos(min(1.4, 0.16 + atan(radius * 0.7 / max(1, r))))
    }

    private func breathe(_ c: inout Creature) {
        guard c.jet > 0 else { return }
        c.jet = max(0, c.jet - Beasts.dt)
        c.breath = max(0, c.breath - Beasts.dt * 0.13)
        if state.tick % 12 == 0 {
            for b in field.bodies {
                let p = Vec(b.x, relief.ground(b.x, b.z) + b.up + 1, b.z)
                guard inCone(c, p, b.radius), relief.clear(mouth(c), p) else { continue }
                let men = min(b.men, 1.5 * (1 - 0.85 * b.cover) * (1 - 0.5 * b.spread) * (1 - 0.35 * field.rain) * (0.5 + roll()))
                emit(.scorch, c, at: p, direction: jetAim(c), men: men, shock: 0.05, radius: b.radius, target: .body(b.id))
            }
        }
        if c.jet == 0 || c.breath == 0 || !c.act.airborne || c.health <= 0 {
            c.jet = 0
            emit(.flameEnd, c)
        }
    }

    var jets: [Jet] {
        state.creatures.filter { $0.jet > 0 && $0.fit }.map { Jet(beast: $0.id, position: mouth($0), direction: jetAim($0), halfAngle: 0.16, reach: 34, heat: 14_000 * min(1, $0.breath * 4 + 0.2), remaining: $0.jet) }
    }

    var pushes: [Push] {
        state.creatures.compactMap { c in
            guard c.act == .push, case .engine(let e)? = c.mark else { return nil }
            return Push(beast: c.id, engine: e, force: c.heading * (6500 * (1 - 0.5 * c.fatigue)))
        }
    }

    private func wash(_ c: Creature, _ f: Frame) -> Wash {
        let v = max(6, norm(c.velocity)), h = max(0, c.position.y - relief.top(c.position.x, c.position.z))
        let down = f.mass * Beasts.gravity * max(0.4, c.load) / (Beasts.air * .pi * f.span * f.span / 4 * v)
        let speed = down * (2.6 + 1.8 * c.effort) * (1 + v / 40) * exp(-h / f.span)
        return Wash(beast: c.id, position: Vec(c.position.x, c.position.y - h, c.position.z), radius: f.span * 0.7 + h * 0.3, speed: speed, dust: clamp((speed - 2.5) / 8) * (1 - field.rain))
    }

    var washes: [Wash] {
        state.creatures.compactMap { c in
            guard c.fit, c.kind.flies, c.act.airborne || c.act == .launch else { return nil }
            let w = wash(c, frame(c))
            return w.speed > 0.8 ? w : nil
        }
    }

    func mood(x: Double, z: Double, up: Double = 0, ember: Bool) -> Double {
        let p = Vec(x, relief.ground(x, z) + up + 1.6, z)
        var dread = 0.0, heart = 0.0
        for c in state.creatures where c.fit {
            let d = norm(c.position - p)
            guard d < 170 else { continue }
            let foe = hostile(ember, c.side), friend = !foe && (c.side == .ember) == ember && c.side != .wild
            let seen = relief.clear(c.position + Vec(0, 1, 0), p) ? clamp(1.25 - d / (190 * (1 - 0.6 * field.dark) * (1 - 0.35 * field.rain))) : 0
            switch c.kind {
            case .dragon: dread += (foe ? 0.9 : 0.12) * clamp(1.3 - d / 110) * (0.25 + 0.75 * seen)
            case .herald: dread += (foe ? 0.6 : friend && d < 18 ? 0.2 : 0) * clamp(1.2 - d / 85) * (0.55 + 0.45 * seen)
            case .eagle: if foe { dread += 0.12 * clamp(1 - d / 60) * seen } else { heart += 0.22 * clamp(1.2 - d / 120) * seen }
            case .troll: if foe { dread += 0.4 * clamp(1 - d / 32) * (0.3 + 0.7 * seen) } else if friend { dread += c.act == .panic ? 0.35 * clamp(1 - d / 25) : 0; heart += c.act == .panic ? 0 : 0.06 * clamp(1 - d / 40) * seen }
            case .warden: if foe { dread += 0.6 * clamp(1.1 - d / 55) * (0.3 + 0.7 * seen) } else if state.wood.foe != nil { heart += 0.2 * clamp(1.2 - d / 80) * seen }
            }
        }
        if !ember {
            for l in state.lights where l.until > time {
                let d = norm(l.position - p)
                if d < l.radius, relief.clear(l.position, p) { dread *= 1 - 0.75 * l.power; heart += 0.25 * l.power }
            }
        }
        return clamp(dread - heart, -0.8, 1.5)
    }

    func nearest(to p: Vec, hostileTo ember: Bool, within: Double) -> Int? {
        var best = within, out: Int?
        for c in state.creatures where c.fit && hostile(ember, c.side) {
            let d = norm(target(c) - p)
            if d < best { best = d; out = c.id }
        }
        return out
    }

    func pose(_ id: Int) -> Pose { pose(state.creatures[id]) }
    var poses: [Pose] { state.creatures.map { pose($0) } }

    private func pose(_ c: Creature) -> Pose {
        let y = c.yaw / 2, p = c.pitch / 2, b = -c.bank / 2
        let sy = sin(y), cy = cos(y), sp = sin(p), cp = cos(p), sb = sin(b), cb = cos(b)
        let q = SIMD4(cy * sp * cb + sy * cp * sb, sy * cp * cb - cy * sp * sb, cy * cp * sb - sy * sp * cb, cy * cp * cb + sy * sp * sb)
        let f = frame(c)
        return Pose(id: c.id, kind: c.kind, act: c.act, actTime: time - c.since, visible: c.act.present, position: c.position, velocity: c.velocity, orientation: q, yaw: c.yaw, pitch: c.pitch, bank: c.bank,
                    wingPhase: c.phase, wingLoad: c.load, wingSpread: c.spread, flapStrength: c.effort, gaitPhase: c.gait, gaitSpeed: c.act.airborne ? 0 : hypot(c.velocity.x, c.velocity.z) / max(0.1, f.pace),
                    headYaw: c.headYaw, headPitch: c.headPitch, jaw: c.jaw, leftWing: c.left, rightWing: c.right, health: c.health, net: c.net, alight: c.alight, fatigue: c.fatigue, carrying: c.cargo, stalled: c.stalled,
                    breath: c.flame, ground: relief.top(c.position.x, c.position.z), touch: c.kind.flies ? c.touch : 1, aim: point(c), hits: c.scars, strikeAge: time - c.strikeAt, strikeEvery: interval(c), petrify: c.stone, variant: c.id)
    }

    private func point(_ c: Creature) -> Vec? {
        if case .hurl(let s)? = c.aim { return Vec(s.x, relief.ground(s.x, s.z) + 1, s.z) }
        switch c.mark {
        case .body(let id)?: return field.bodies.first { $0.id == id }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.up + 1, $0.z) }
        case .engine(let id)?: return field.engines.first { $0.id == id }.map { Vec($0.x, relief.ground($0.x, $0.z) + $0.height * 0.5, $0.z) }
        case .gate(let id)?: return Vec(Site.gates[id].at.x, relief.ground(Site.gates[id].at.x, Site.gates[id].at.z) + 2.2, Site.gates[id].at.z)
        case .building(let id)?: return Vec(Site.buildings[id].at.x, relief.top(Site.buildings[id].at.x, Site.buildings[id].at.z), Site.buildings[id].at.z)
        case .wall(let id)?: let q = Relief.nearest(c.position.x, c.position.z, Site.walls[id]); return Vec(q.x, c.position.y + (c.kind == .warden ? 6 : 2.2), q.z)
        case .beast(let id)?: return state.creatures[id].position
        case nil: return nil
        }
    }
}
