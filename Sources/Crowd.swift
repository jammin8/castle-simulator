import Foundation

protocol Thinking: AnyObject {
    func reset(seed: UInt64)
    func company(_ c: Int, _ now: Crowd.Outlook)
    func join(slot: Int, id: UInt32, seed: UInt32, company: Int, people: Int, kind: Int, role: Crowd.Role)
    func leave(slot: Int)
    func decide(_ me: Crowd.Sense, _ near: UnsafeBufferPointer<Crowd.Near>, _ crowd: Crowd) -> Crowd.Wish
}

final class Crowd {
    static let perCompany = Siege.companySize
    static let companies = 30
    static let capacity = perCompany * companies

    enum Role: UInt8, CaseIterable { case soldier, officer, standard, drummer }
    enum Action: UInt8, CaseIterable {
        case stand, sit, walk, run, guardWalk, ready, strike, block, recoil, shove, breathe, help, cower, stumble, draw, loose, work, climb, shout, drum, rise, crouch, creep, press, search
        var once: Bool {
            switch self {
            case .strike, .block, .recoil, .shove, .stumble, .draw, .loose, .shout, .rise: true
            default: false
            }
        }
    }
    enum What: UInt8, CaseIterable { case blow, block, shot, fall, shout, stumble, takeup, drum }
    enum Cause: UInt8 { case blade, arrow, stone, other }

    struct Flags: OptionSet {
        let rawValue: UInt16
        static let attacker = Flags(rawValue: 1)
        static let known = Flags(rawValue: 2)
        static let indoors = Flags(rawValue: 4)
        static let onWall = Flags(rawValue: 8)
        static let climbing = Flags(rawValue: 16)
        static let routed = Flags(rawValue: 32)
        static let limping = Flags(rawValue: 64)
        static let shield = Flags(rawValue: 128)
        static let coarse = Flags(rawValue: 256)
        static let descending = Flags(rawValue: 512)
        static let rope = Flags(rawValue: 1024)
    }

    struct Soldier {
        var x: Float = 0, y: Float = 0, z: Float = 0, heading: Float = 0
        var vx: Float = 0, vy: Float = 0, vz: Float = 0, look: Float = 0
        var stride: Float = 0, phase: Float = 0, fatigue: Float = 0, scale: Float = 1
        var id: UInt32 = 0, opponent: UInt32 = 0, seed: UInt32 = 0, opponentIndex: Int32 = -1
        var speed: Float = 0, girth: Float = 1
        var company: UInt8 = 0, kind: UInt8 = 0, people: UInt8 = 0, role: UInt8 = 0
        var action: UInt8 = 0, form: UInt8 = 0, flags: UInt16 = 0
    }

    struct Event {
        var time = 0.0
        var x: Float = 0, y: Float = 0, z: Float = 0, heading: Float = 0
        var dx: Float = 0, dz: Float = 0, force: Float = 0
        var id: UInt32 = 0, other: UInt32 = 0, seed: UInt32 = 0
        var scale: Float = 1
        var company: UInt8 = 0, kind: UInt8 = 0, people: UInt8 = 0, role: UInt8 = 0
        var what: UInt8 = 0, cause: UInt8 = 0, flags: UInt16 = 0
        var girth: Float = 1
    }

    struct Eye: Equatable {
        var x: Double, y: Double, z: Double
        var near = 70.0
        var middle = 160.0
        init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
    }

    struct Squad: Equatable {
        var company = 0
        var officer: UInt32 = 0, standard: UInt32 = 0, drummer: UInt32 = 0
        var form: Float = 0
        var x: Float = 0, z: Float = 0
        var spread: Float = 0
        var count = 0
        var contact = false
    }

    enum Order: UInt8 { case hold, march, contact, rout }
    enum Act: UInt8 { case keep, go, follow, stay, fight, help }
    enum Posture: UInt8 { case upright, crouch, shield, press, search }

    struct Outlook {
        var order = Order.hold, job = Siege.Job.hold
        var attacker = false, people = 0, kind = 0, live = 0, wall = -1, inside = -1
        var x: Float = 0, z: Float = 0, heading: Float = 0, vx: Float = 0, vz: Float = 0, spread: Float = 0
        var foe = -1, foeX: Float = 0, foeZ: Float = 0, foeDistance: Float = 999
        var morale: Float = 1, cohesion: Float = 1, fatigue: Float = 0, form: Float = 0
        var officer: Int32 = -1, standard: Int32 = -1, drummer: Int32 = -1
        var shotAt = -100.0, impactAt = -100.0, impactX: Float = 0, impactZ: Float = 0
        var routedAt = -100.0, ralliedAt = -100.0
    }

    struct Sense {
        var time = 0.0
        var slot: Int32 = 0, foe: Int32 = -1, id: UInt32 = 0
        var x: Float = 0, y: Float = 0, z: Float = 0, heading: Float = 0, vx: Float = 0, vz: Float = 0
        var placeX: Float = 0, placeZ: Float = 0, stamina: Float = 1, danger: Float = 0
        var company = 0, foes = 0, side = 0
        var order = Order.hold
        var onWall = false, indoors = false, hurt = false, blind = false
    }

    struct Near {
        var slot: Int32 = 0
        var x: Float = 0, z: Float = 0, vx: Float = 0, vz: Float = 0, distance: Float = 0
        var company: UInt8 = 0
        var enemy = false
    }

    struct Wish {
        var act = Act.keep
        var x: Float = 0, z: Float = 0, pace: Float = 1.3
        var posture = Posture.upright
        var who: Int32 = -1
        var face: Float?
        var next: Float = 0.6
    }

    struct Stair: Equatable {
        var wall: Int
        var foot: Site.Spot
        var top: Site.Spot
        var lanes = 2
    }

    private enum Mode: UInt8 { case hold, march, contact, rout }
    private enum Mood: UInt8 { case along, rest, freeze, help, hurt }

    private struct Body {
        var x: Float = 0, z: Float = 0, vx: Float = 0, vz: Float = 0, ax: Float = 0, az: Float = 0
        var px: Float = 0, pz: Float = 0, pvx: Float = 0, pvz: Float = 0, pax: Float = 0, paz: Float = 0
        var y: Float = 0, py: Float = 0, vy: Float = 0, lift: Float = 0, liftP: Float = 0
        var h: Float = 0, ph: Float = 0, w: Float = 0, pw: Float = 0
        var gx: Float = 0, gz: Float = 0, gvx: Float = 0, gvz: Float = 0, wx: Float = 0, wz: Float = 0
        var stride: Float = 0, strideP: Float = 0
        var actT: Float = 0, actD: Float = 1
        var think: Float = 0, cool: Float = 0, stamina: Float = 1, danger: Float = 0, react: Float = -1
        var look: Float = 0, lookP: Float = 0, lookTo: Float = 0
        var bold: Float = 0.5, pace: Float = 1, power: Float = 1, radius: Float = 0.25, scale: Float = 1, girth: Float = 1
        var su: Float = 0, sv: Float = 0, sw: Float = 0, drift: Float = 0
        var spin: Float = 1, shootIn: Float = -1, flinch: Float = -1, moodT: Float = 0, stuck: Float = 0
        var pushX: Float = 0, pushZ: Float = 0, pushT: Float = 0, dodge: Float = 0, fresh: Float = 0, face: Float = 0, slow: Float = 1
        var fx0: Float = 0, fz0: Float = 0, fy0: Float = 0, fx1: Float = 0, fz1: Float = 0, fy1: Float = 0
        var lt: Float = 0, ltP: Float = 0, lv: Float = 0, lvP: Float = 0, long: Float = 1
        var opp: Int32 = -1, oppId: UInt32 = 0
        var id: UInt32 = 0, seed: UInt32 = 0, rng: UInt32 = 1
        var toil: Float = 0, pacing: Float = 0, turned: Float = .infinity, next: Float = 0.6, who: Int32 = -1
        var act = Act.keep, posture = Posture.upright
        var k: Int16 = 0, layer: Int16 = -1, layerP: Int16 = -1, lane: Int16 = -1, want: Int16 = -1, goal: Int16 = -1
        var company: UInt8 = 0, role: UInt8 = 0, action: UInt8 = 0, foes: UInt8 = 0
        var mood = Mood.along, mode = Mode.hold, coming = Mode.hold
        var alive = false, going = false, climbing = false, climbingP = false, up = true, air = false, strafe = false, blind = false, crew = false, formed = false, indoors = false
    }

    private struct Troop {
        var on = false, attacker = false, routed = false, contact = false, known = true, volley = false, moving = false, needField = false, hasField = false, near = false
        var mode = Mode.hold
        var job = Siege.Job.hold
        var kind = 0, people = 0, side = 0, live = 0, pending = 0, want = 0, wall = -1, inside = -1, foe = -1, every = 1, aim = -1
        var px: Float = 0, pz: Float = 0, py: Float = 0, vx: Float = 0, vz: Float = 0, ax: Float = 0, az: Float = 0
        var tx = 0.0, tz = 0.0
        var facing: Float = 0, lay: Float = 0
        var foeD: Float = 99, fx: Float = 0, fz: Float = 1, mx: Float = 0, mz: Float = 0
        var form: Float = 0.7, cohesion: Float = 1, morale: Float = 1, fatigue: Float = 0
        var bx: Float = 0, bz: Float = 0, cx: Float = 0, cz: Float = 0, spread: Float = 0
        var left: Float = 5, right: Float = 5, probe: Float = 0
        var calm: Float = 0, still: Float = 0
        var t0 = 0.0, t1 = 0.0, routedAt = -100.0, ralliedAt = -100.0, lastShot = -100.0, killAt = 0.0, fieldAt = -100.0
        var officer: Int32 = -1, standard: Int32 = -1, drummer: Int32 = -1
        var officerDue = 0.0, standardDue = 0.0, drummerDue = 0.0, shoutDue = 0.0, beat = 0.0
        var trailN = 0, trailHead = 0
        var files = 5, rows = 16, groups = 16
        var length: Float = 20
        var fox = 0, foz = 0
        var hp = 0.0
        var shotFrom: Int = -1, shotAt = -100.0
        var impactX: Float = 0, impactZ: Float = 0, impactAt = -100.0
        var kills = 0
        var comfort: Float = 0.9
        var crowded: Float = 1
        var shields = false, dirty = true, engineNear = false, bent = false
        var plain = 80, strengthTo = 0
        var engaged = -100.0, pendSince = -1.0, probeAt = -1.0, riseAt = 0.0, driftClock = 0.0
        var fallX: Float = 0, fallZ: Float = 0, shown: Float = 0, mirror: Float = 1, pitch: Float = 1.35
        var solo = true
        var hurt = 0, fieldTopology = -1
        var fieldScale: Float = 1
    }

    private struct Link {
        var on = false
        var ladder = false
        var id = -1
        var wall = 0
        var fx: Float = 0, fz: Float = 0, fy: Float = 0, tx: Float = 0, tz: Float = 0, ty: Float = 0
        var sx: Float = 0, sz: Float = 0
        var length: Float = 1
        var lanes = 1
        var first = 0
    }

    private struct Deck {
        var x: Float = 0, z: Float = 0, ux: Float = 0, uz: Float = 0, nx: Float = 0, nz: Float = 0
        var length: Float = 0, half: Float = 1, lo: Float = 0, hi: Float = 0, thick: Float = 3, height: Float = 6
        var first = 0
    }

    private struct Mate { var x: Float = 0, z: Float = 0, y: Float = 0, vx: Float = 0, vz: Float = 0, r: Float = 0; var slot: Int32 = 0; var company: UInt8 = 0, still = false, hostile = false, spare = false }

    private struct Pair { var a: Int32; var b: Int32; var rest: Float; var wa: Float; var wb: Float; var nx: Float; var nz: Float; var gap: Float }

    private struct Edge { var slot: Int32 = 0; var nx: Float = 0, nz: Float = 0, most: Float = 0 }

    private static let cols = Int(Site.east - Site.west) * 2
    private static let rows = Int(Site.south - Site.north) * 2
    private static let hcols = Int(Site.east - Site.west) + 1
    private static let hrows = Int(Site.south - Site.north) + 1
    private static let west = Float(Site.west), north = Float(Site.north), east = Float(Site.east), south = Float(Site.south)
    private static let gcell: Float = 1.3
    private static let gcols = Int(Float(Site.east - Site.west) / 1.3) + 2
    private static let grows = Int(Float(Site.south - Site.north) / 1.3) + 2
    private static let window = 128
    private static let trail = 160
    private static let nearRoom = 96
    private static let laneRoom = 12
    private static let dynamic = 20
    private static let cliff: UInt8 = 1, wall: UInt8 = 2, gate: UInt8 = 10, section: UInt8 = 30, building: UInt8 = 100
    private static let far: UInt16 = 65535
    private static let pairRoom = capacity * 10
    private static let eventRoom = 4096

    private static let height: [Float] = [1.05, 0.79, 1.02, 1.0, 1.05, 0.77]
    private static let build: [Float] = [1.1, 0.92, 1.03, 1.0, 0.92, 1.12]
    static let body: [Float] = [0.285, 0.215, 0.265, 0.255, 0.24, 0.265]
    private static let courage: [Float] = [0.66, 0.36, 0.6, 0.5, 0.46, 0.62]
    private static let drill: [Float] = [0.72, 0.4, 0.42, 1.0, 0.8, 0.95]
    private static let swarm: [UInt8] = [2, 4, 3, 2, 2, 2]
    private static let ascent: [Float] = Siege.People.allCases.map { Float($0.climb).squareRoot() }
    private static let measure: [Float] = [1.25, 1.15, 1.3, 1.25, 1.5, 1.05]

    static let siteHeights: [Float] = {
        var out = [Float](repeating: 0, count: hcols * hrows)
        for r in 0..<hrows { for c in 0..<hcols { out[r * hcols + c] = Float(Site.height(Site.west + Double(c), Site.north + Double(r))) } }
        return out
    }()

    var eye: Eye?
    var minds: Thinking? { didSet { minds?.reset(seed: seed); for n in 0..<count { join(Int(order[n])) } } }
    var toil: ((Double, Double, Int, Double, Double) -> Double)?
    var stairs: [Stair] { didSet { lay() } }
    private(set) var squads: [Squad] = []
    private(set) var ajar = [Float](repeating: 0, count: Site.gates.count)
    private(set) var time = 0.0
    private(set) var strays = 0
    private(set) var solves = 0
    private(set) var fault: String?

    private let ground: ((Double, Double) -> Double)?
    private let walkable: ((Double, Double) -> Bool)?
    private let slope: ((Double, Double) -> Double)?

    private let bodies: UnsafeMutablePointer<Body>
    private let troops: UnsafeMutablePointer<Troop>
    private let out: UnsafeMutablePointer<Soldier>
    private let news: UnsafeMutablePointer<Event>
    private let order: UnsafeMutablePointer<Int32>
    private let place: UnsafeMutablePointer<Int32>
    private let code: UnsafeMutablePointer<UInt8>
    private let heights: UnsafeMutablePointer<Float>
    private let steep: UnsafeMutablePointer<Float>
    private let room: UnsafeMutablePointer<Float>
    private let open: UnsafeMutablePointer<Bool>
    private let start: UnsafeMutablePointer<Int32>
    private let mates: UnsafeMutablePointer<Mate>
    private let cellOf: UnsafeMutablePointer<Int32>
    private let pairs: UnsafeMutablePointer<Pair>
    private let edges: UnsafeMutablePointer<Edge>
    private let nearby: UnsafeMutablePointer<Near>
    private let ox: UnsafeMutablePointer<Float>
    private let oz: UnsafeMutablePointer<Float>
    private let trailX: UnsafeMutablePointer<Float>
    private let trailZ: UnsafeMutablePointer<Float>
    private let field: UnsafeMutablePointer<UInt16>
    private let bucket: UnsafeMutablePointer<UInt16>
    private let bucketN: UnsafeMutablePointer<Int32>
    private let price: UnsafeMutablePointer<UInt8>
    private let decks: UnsafeMutablePointer<Deck>
    private let deckY: UnsafeMutablePointer<Float>
    private let links: UnsafeMutablePointer<Link>
    private let occupants: UnsafeMutablePointer<Int32>
    private let laneN: UnsafeMutablePointer<Int32>
    private let laneUp: UnsafeMutablePointer<Bool>
    private let scores: UnsafeMutablePointer<Int32>

    private var seed: UInt64
    private var nextId: UInt32 = 1
    private var count = 0
    private var newsCount = 0
    private var pairCount = 0
    private var wallCount = 0
    private var stairCount = 0
    private var linkCount = 0
    private var troopCount = 0
    private var tickAt = 0.0
    private var primed = false
    private var stageTime = 0.0
    private var broken = [Bool](repeating: false, count: Siege.sections.count)
    private var ajarUntil = [Double](repeating: -1, count: Site.gates.count)
    private var shellMarks = [Double](repeating: -1, count: 8)
    private var engineX = [Float](repeating: 0, count: 8)
    private var engineZ = [Float](repeating: 0, count: 8)
    private var engineCount = 0
    private var topology = 0
    private var seenGates = [UInt8](repeating: 9, count: Site.gates.count)
    private var anyBroken = false
    private(set) var badGround: String?
    private var linkWait = [Int32](repeating: 0, count: 90)
    private var movers = 0
    private var fieldTurn = 0

    private static let linkRoom = 90
    private static let laneTotal = linkRoom * 4
    private static let bucketRoom = 4096

    var soldiers: UnsafeBufferPointer<Soldier> { UnsafeBufferPointer(start: out, count: count) }
    var events: UnsafeBufferPointer<Event> { UnsafeBufferPointer(start: news, count: newsCount) }

    init(seed: UInt64 = 1, ground: ((Double, Double) -> Double)? = nil, walkable: ((Double, Double) -> Bool)? = nil, slope: ((Double, Double) -> Double)? = nil) {
        func make<T>(_ n: Int, _ v: T) -> UnsafeMutablePointer<T> {
            let p = UnsafeMutablePointer<T>.allocate(capacity: n)
            p.initialize(repeating: v, count: n)
            return p
        }
        self.seed = seed
        self.ground = ground
        self.walkable = walkable
        self.slope = slope
        let n = Crowd.capacity
        bodies = make(n, Body())
        troops = make(Crowd.companies, Troop())
        out = make(n, Soldier())
        news = make(Crowd.eventRoom, Event())
        order = make(n, 0)
        place = make(n, -1)
        code = make(Crowd.cols * Crowd.rows, 0)
        heights = make(Crowd.hcols * Crowd.hrows, 0)
        room = make(2 * Crowd.cols * Crowd.rows, 2)
        steep = make(Crowd.hcols * Crowd.hrows, 0)
        open = make(512, false)
        start = make(Crowd.gcols * Crowd.grows + 2, 0)
        mates = make(n, Mate())
        cellOf = make(n, 0)
        pairs = make(Crowd.pairRoom, Pair(a: 0, b: 0, rest: 0, wa: 0, wb: 0, nx: 0, nz: 0, gap: 0))
        edges = make(n, Edge())
        nearby = make(Crowd.nearRoom, Near())
        ox = make(n, 0)
        oz = make(n, 0)
        trailX = make(Crowd.companies * Crowd.trail, 0)
        trailZ = make(Crowd.companies * Crowd.trail, 0)
        field = make(Crowd.companies * Crowd.window * Crowd.window, Crowd.far)
        bucket = make(32 * Crowd.bucketRoom, 0)
        bucketN = make(32, 0)
        price = make(Crowd.window * Crowd.window, 0)
        decks = make(Site.walls.count, Deck())
        deckY = make(Site.walls.count * 140, 0)
        links = make(Crowd.linkRoom, Link())
        occupants = make(Crowd.laneTotal * Crowd.laneRoom, -1)
        laneN = make(Crowd.laneTotal, 0)
        laneUp = make(Crowd.laneTotal, true)
        scores = make(Crowd.perCompany, 0)
        stairs = Crowd.usualStairs()
        squads.reserveCapacity(Crowd.companies)
        bake()
        lay()
        reset(seed: seed)
    }

    deinit {
        bodies.deallocate(); troops.deallocate(); out.deallocate(); news.deallocate(); order.deallocate(); place.deallocate()
        code.deallocate(); heights.deallocate(); steep.deallocate(); room.deallocate(); open.deallocate(); start.deallocate()
        mates.deallocate(); cellOf.deallocate(); pairs.deallocate(); edges.deallocate(); nearby.deallocate(); ox.deallocate(); oz.deallocate()
        trailX.deallocate(); trailZ.deallocate(); field.deallocate(); bucket.deallocate(); bucketN.deallocate(); price.deallocate()
        decks.deallocate(); deckY.deallocate(); links.deallocate(); occupants.deallocate(); laneN.deallocate(); laneUp.deallocate(); scores.deallocate()
    }

    func reset(seed: UInt64) {
        self.seed = seed
        nextId = 1
        count = 0
        newsCount = 0
        time = 0
        tickAt = 0
        primed = false
        troopCount = 0
        strays = 0
        solves = 0
        fault = nil
        topology = 0
        fieldTurn = 0
        squads.removeAll(keepingCapacity: true)
        for i in 0..<Crowd.capacity { bodies[i] = Body(); place[i] = -1 }
        for i in 0..<Crowd.companies { troops[i] = Troop() }
        for i in 0..<Crowd.laneTotal { laneN[i] = 0; laneUp[i] = true }
        for i in stairCount..<Crowd.linkRoom { links[i].on = false; links[i].id = -1 }
        for i in broken.indices { broken[i] = false }
        anyBroken = false
        for i in seenGates.indices { seenGates[i] = 9 }
        for i in ajar.indices { ajar[i] = 0; ajarUntil[i] = -1 }
        for i in shellMarks.indices { shellMarks[i] = -1 }
        minds?.reset(seed: seed)
        openings(nil)
        clearance(0, 0, Crowd.cols - 1, Crowd.rows - 1)
    }

    func index(of id: UInt32) -> Int? {
        var lo = 0, hi = count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2, v = out[mid].id
            if v == id { return mid }
            if v < id { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }
}

extension Crowd {
    static func usualStairs() -> [Stair] {
        var list: [Stair] = []
        for w in Site.walls {
            let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z, long = hypot(dx, dz), ux = dx / long, uz = dz / long
            let n = Siege.outward(w.id), run = w.height * 1.05
            var shut: [(Double, Double)] = Site.gates.filter { Siege.gateWall[$0.id] == w.id }.map {
                let a = ($0.at.x - w.from.x) * ux + ($0.at.z - w.from.z) * uz
                return (a - $0.width / 2 - 1, a + $0.width / 2 + 1)
            }
            shut += Siege.sections.filter { $0.wall == w.id }.map {
                let a = ($0.at.x - w.from.x) * ux + ($0.at.z - w.from.z) * uz
                return (a - 4.5, a + 4.5)
            }
            if w.ring == .terrace { shut += [(-9, 6), (long - 6, long + 9)] }
            var a = 4.6, last = -99.0
            while a + run < long - 4.6 {
                if a - last > 9, !shut.contains(where: { a < $0.1 && a + run > $0.0 }) {
                    let off = w.thickness / 2 + 1.05
                    func at(_ s: Double, _ o: Double) -> Site.Spot { Site.Spot(w.from.x + ux * s - n.x * o, w.from.z + uz * s - n.z * o) }
                    list.append(Stair(wall: w.id, foot: at(a, off), top: at(a + run, off)))
                    last = a + run
                    a += run
                }
                a += 0.5
            }
        }
        return list
    }

    private func bake() {
        for r in 0..<Crowd.hrows {
            for c in 0..<Crowd.hcols {
                heights[r * Crowd.hcols + c] = land(c, r)
            }
        }
        lean(0, 0, Crowd.hcols - 1, Crowd.hrows - 1)
        for w in Site.walls {
            let long = hypot(w.to.x - w.from.x, w.to.z - w.from.z), n = Siege.outward(w.id)
            var d = Deck()
            d.x = Float(w.from.x)
            d.z = Float(w.from.z)
            d.ux = Float((w.to.x - w.from.x) / long)
            d.uz = Float((w.to.z - w.from.z) / long)
            d.nx = Float(n.x)
            d.nz = Float(n.z)
            d.length = Float(long)
            d.thick = Float(w.thickness)
            d.height = Float(w.height)
            d.half = Float(w.thickness / 2 - 0.55)
            d.lo = w.ring == .terrace ? 2 : 3
            d.hi = Float(long) - d.lo
            d.first = w.id * 140
            for k in 0..<140 {
                let a = min(long, Double(k))
                deckY[d.first + k] = Float(Site.height(w.from.x + Double(d.ux) * a, w.from.z + Double(d.uz) * a) + w.height)
            }
            decks[w.id] = d
        }
    }

    private func land(_ c: Int, _ r: Int) -> Float {
        let x = Site.west + Double(c), z = Site.north + Double(r)
        guard let ground else { return Crowd.siteHeights[r * Crowd.hcols + c] }
        let y = Float(ground(x, z))
        if y.isFinite, abs(y) < 5000 { return y }
        if badGround == nil { badGround = "ground is \(y) at \(x), \(z)" }
        return Crowd.siteHeights[r * Crowd.hcols + c]
    }

    private func lean(_ c0: Int, _ r0: Int, _ c1: Int, _ r1: Int) {
        let w = Crowd.hcols
        for r in max(0, r0)...min(Crowd.hrows - 1, r1) {
            for c in max(0, c0)...min(w - 1, c1) {
                if let slope { steep[r * w + c] = Float(slope(Site.west + Double(c), Site.north + Double(r))); continue }
                let a = heights[r * w + min(w - 1, c + 1)] - heights[r * w + max(0, c - 1)]
                let b = heights[min(Crowd.hrows - 1, r + 1) * w + c] - heights[max(0, r - 1) * w + c]
                steep[r * w + c] = (a * a + b * b).squareRoot() / 2
            }
        }
    }

    private func paint(_ c0: Int, _ r0: Int, _ c1: Int, _ r1: Int) {
        let corners = Site.walls.filter { $0.ring != .terrace }.flatMap { [$0.from, $0.to] }
        let marks = Site.gates.map { g -> (Int, Double, Double) in
            let w = Site.walls[Siege.gateWall[g.id]], long = hypot(w.to.x - w.from.x, w.to.z - w.from.z)
            return (w.id, ((g.at.x - w.from.x) * (w.to.x - w.from.x) + (g.at.z - w.from.z) * (w.to.z - w.from.z)) / long, g.width / 2)
        }
        for r in max(0, r0)...min(Crowd.rows - 1, r1) {
            for c in max(0, c0)...min(Crowd.cols - 1, c1) {
                let x = Site.west + (Double(c) + 0.5) / 2, z = Site.north + (Double(r) + 0.5) / 2, p = Site.Spot(x, z)
                var v: UInt8 = 0
                if let walkable { if !walkable(x, z) { v = Crowd.cliff } } else if Siege.Ground.map.code[Siege.Ground.cell(x, z)] == 1 { v = Crowd.cliff }
                for b in Site.buildings where abs(x - b.at.x) < 14 && abs(z - b.at.z) < 14 {
                    let dx = x - b.at.x, dz = z - b.at.z, s = sin(b.heading), k = cos(b.heading)
                    if abs(dx * k - dz * s) < b.width / 2 + 0.25, abs(dx * s + dz * k) < b.depth / 2 + 0.25 { v = Crowd.building + UInt8(b.id) }
                }
                for s in stairs {
                    let dx = s.top.x - s.foot.x, dz = s.top.z - s.foot.z, l = hypot(dx, dz), a = ((x - s.foot.x) * dx + (z - s.foot.z) * dz) / l, o = abs((x - s.foot.x) * dz - (z - s.foot.z) * dx) / l
                    if a > 0.6, a < l + 0.4, o < 0.95 { v = 3 }
                }
                for w in Site.walls {
                    let far = Site.distance(p, w.from, w.to)
                    guard far < w.thickness / 2 + 0.3 else { continue }
                    v = Crowd.wall
                    let long = hypot(w.to.x - w.from.x, w.to.z - w.from.z), a = ((x - w.from.x) * (w.to.x - w.from.x) + (z - w.from.z) * (w.to.z - w.from.z)) / long
                    for s in Siege.sections where s.wall == w.id {
                        let at = ((s.at.x - w.from.x) * (w.to.x - w.from.x) + (s.at.z - w.from.z) * (w.to.z - w.from.z)) / long
                        if abs(a - at) < 4 { v = Crowd.section + UInt8(s.id) }
                    }
                    for (g, m) in marks.enumerated() where m.0 == w.id && abs(a - m.1) < m.2 - 0.25 { v = Crowd.gate + UInt8(g) }
                    if v >= Crowd.gate { break }
                }
                if v == 0 || v == 3 || v == Crowd.wall { for q in corners where abs(q.x - x) < 3.3 && abs(q.z - z) < 3.3 { v = Crowd.wall } }
                code[r * Crowd.cols + c] = v
            }
        }
    }

    func rebake(x: Double, z: Double, radius: Double) {
        let c0 = Int((x - radius - Site.west).rounded(.down)), c1 = Int((x + radius - Site.west).rounded(.up))
        let r0 = Int((z - radius - Site.north).rounded(.down)), r1 = Int((z + radius - Site.north).rounded(.up))
        guard c1 >= 0, r1 >= 0, c0 < Crowd.hcols, r0 < Crowd.hrows, ground != nil else {
            if walkable != nil, c1 >= 0, r1 >= 0, c0 < Crowd.hcols, r0 < Crowd.hrows { paint(c0 * 2, r0 * 2, c1 * 2, r1 * 2); clearance(c0 * 2 - 4, r0 * 2 - 4, c1 * 2 + 4, r1 * 2 + 4); topology += 1 }
            return
        }
        for r in max(0, r0)...min(Crowd.hrows - 1, r1) { for c in max(0, c0)...min(Crowd.hcols - 1, c1) { heights[r * Crowd.hcols + c] = land(c, r) } }
        lean(c0, r0, c1, r1)
        paint(c0 * 2, r0 * 2, c1 * 2, r1 * 2)
        clearance(c0 * 2 - 4, r0 * 2 - 4, c1 * 2 + 4, r1 * 2 + 4)
        topology += 1
    }

    private func lay() {
        stairCount = 0
        for s in stairs.prefix(Crowd.linkRoom - Crowd.dynamic) {
            let d = decks[s.wall]
            var l = Link()
            l.on = true
            l.wall = s.wall
            l.fx = Float(s.foot.x)
            l.fz = Float(s.foot.z)
            l.fy = height(l.fx, l.fz)
            l.tx = Float(s.top.x)
            l.tz = Float(s.top.z)
            l.ty = deckHeight(s.wall, (l.tx - d.x) * d.ux + (l.tz - d.z) * d.uz)
            l.sx = d.nx * 0.62
            l.sz = d.nz * 0.62
            l.lanes = min(4, max(1, s.lanes))
            measure(&l)
            l.first = stairCount * 4
            links[stairCount] = l
            stairCount += 1
        }
        linkCount = stairCount + Crowd.dynamic
        for i in stairCount..<Crowd.linkRoom { links[i] = Link(); links[i].first = i * 4 }
        paint(0, 0, Crowd.cols - 1, Crowd.rows - 1)
        clearance(0, 0, Crowd.cols - 1, Crowd.rows - 1)
        topology += 1
    }

    private func measure(_ l: inout Link) {
        let dx = l.tx - l.fx, dy = l.ty - l.fy, dz = l.tz - l.fz
        l.length = max(1, (dx * dx + dy * dy + dz * dz).squareRoot())
    }

    private func openings(_ stage: Stage?) {
        for side in 0..<2 {
            let o = open + side * 256
            for i in 0..<256 { o[i] = false }
            o[0] = true
            for g in Site.gates.indices { o[Int(Crowd.gate) + g] = (stage?.gates[g] ?? 1) <= 0 || (side == 1 && ajarUntil[g] > tickAt) }
            for s in Siege.sections.indices { o[Int(Crowd.section) + s] = (stage?.sections[s] ?? 1) <= 0 }
        }
    }

    @inline(__always) private func height(_ x: Float, _ z: Float) -> Float {
        let fx = min(Float(Crowd.hcols) - 1.01, max(0, x - Crowd.west)), fz = min(Float(Crowd.hrows) - 1.01, max(0, z - Crowd.north))
        let c = Int(fx), r = Int(fz), u = fx - Float(c), v = fz - Float(r), p = heights + (r * Crowd.hcols + c)
        let a = p[0] + (p[1] - p[0]) * u, b = p[Crowd.hcols] + (p[Crowd.hcols + 1] - p[Crowd.hcols]) * u
        return a + (b - a) * v
    }

    @inline(__always) private func tilt(_ x: Float, _ z: Float) -> Float {
        let c = min(Crowd.hcols - 1, max(0, Int(x - Crowd.west + 0.5))), r = min(Crowd.hrows - 1, max(0, Int(z - Crowd.north + 0.5)))
        return steep[r * Crowd.hcols + c]
    }

    @inline(__always) private func deckHeight(_ w: Int, _ a: Float) -> Float {
        let f = min(138, max(0, min(decks[w].length, a))), k = Int(f), p = deckY + (w * 140 + k)
        return p[0] + (p[1] - p[0]) * (f - Float(k))
    }

    @inline(__always) private func cell(_ x: Float, _ z: Float) -> UInt8 {
        let c = Int((x - Crowd.west) * 2), r = Int((z - Crowd.north) * 2)
        guard c >= 0, r >= 0, c < Crowd.cols, r < Crowd.rows, x >= Crowd.west, z >= Crowd.north else { return Crowd.cliff }
        return code[r * Crowd.cols + c]
    }

    @inline(__always) private func free(_ x: Float, _ z: Float, _ side: Int, _ inside: Int) -> Bool {
        let v = Int(cell(x, z))
        return open[side * 256 + v] || (inside >= 0 && v == Int(Crowd.building) + inside)
    }

    private func clear(_ ax: Float, _ az: Float, _ bx: Float, _ bz: Float, _ side: Int, _ inside: Int) -> Float {
        let dx = bx - ax, dz = bz - az, d = (dx * dx + dz * dz).squareRoot()
        if d < 0.3 { return 1 }
        let n = Int(d * 2.2) + 1, s = 1 / Float(n)
        var k = 1
        while k <= n {
            let t = Float(k) * s
            if !free(ax + dx * t, az + dz * t, side, inside) { return max(0, Float(k - 1) * s) }
            k += 1
        }
        return 1
    }

    @inline(__always) private func roll(_ b: UnsafeMutablePointer<Body>) -> Float {
        var v = b.pointee.rng
        v ^= v << 13
        v ^= v >> 17
        v ^= v << 5
        b.pointee.rng = v
        return Float(v >> 8) * (1 / 16_777_216)
    }

    @inline(__always) private static func wrap(_ a: Float) -> Float {
        var a = a
        while a > .pi { a -= 2 * .pi }
        while a < -.pi { a += 2 * .pi }
        return a
    }

    private func deckRange(_ w: Int, _ a: Float) -> (lo: Float, hi: Float, gap: Bool) {
        let d = decks[w]
        var lo = d.lo, hi = d.hi, gap = false
        for s in Siege.sections where s.wall == w && broken[s.id] {
            let at = (Float(s.at.x) - d.x) * d.ux + (Float(s.at.z) - d.z) * d.uz
            if abs(a - at) < 3.8 { gap = true }
            if a >= at { lo = max(lo, at + 4) } else { hi = min(hi, at - 4) }
        }
        return (lo, max(lo + 0.5, hi), gap)
    }
}

extension Crowd {
    private func clearance(_ c0: Int, _ r0: Int, _ c1: Int, _ r1: Int) {
        let w = Crowd.cols, reach = 4
        for side in 0..<2 {
            let o = open + side * 256, to = room + side * w * Crowd.rows
            for r in max(0, r0)...min(Crowd.rows - 1, r1) {
                for c in max(0, c0)...min(w - 1, c1) {
                    let mine = o[Int(code[r * w + c])]
                    var best = 100
                    for ring in 1...reach {
                        if ring * ring >= best { break }
                        for dr in -ring...ring {
                            let rr = r + dr, step = abs(dr) == ring ? 1 : 2 * ring
                            var dc = -ring
                            while dc <= ring {
                                let cc = c + dc, d = dr * dr + dc * dc
                                if d < best {
                                    let other = rr >= 0 && cc >= 0 && rr < Crowd.rows && cc < w ? o[Int(code[rr * w + cc])] : false
                                    if other != mine { best = d }
                                }
                                dc += step
                            }
                        }
                    }
                    let d = best == 100 ? 2 : min(2, Float(best).squareRoot() * 0.5 - 0.25)
                    to[r * w + c] = mine ? d : -d
                }
            }
        }
    }

    @inline(__always) private func gap(_ x: Float, _ z: Float, _ side: Int) -> (d: Float, nx: Float, nz: Float) {
        let fx = (x - Crowd.west) * 2 - 0.5, fz = (z - Crowd.north) * 2 - 0.5
        guard fx >= 0, fz >= 0, fx < Float(Crowd.cols - 1), fz < Float(Crowd.rows - 1) else {
            let cx = min(Crowd.east - 1, max(Crowd.west + 1, x)), cz = min(Crowd.south - 1, max(Crowd.north + 1, z))
            let dx = cx - x, dz = cz - z, l = max(0.001, (dx * dx + dz * dz).squareRoot())
            return (0.7 - l, dx / l, dz / l)
        }
        let c = Int(fx), r = Int(fz), u = fx - Float(c), v = fz - Float(r), p = room + (side * Crowd.cols * Crowd.rows + r * Crowd.cols + c)
        let a = p[0], b = p[1], e = p[Crowd.cols], f = p[Crowd.cols + 1]
        let top = a + (b - a) * u, low = e + (f - e) * u, d = top + (low - top) * v
        if d > 1.9 { return (2, 0, 0) }
        let gx = (b - a) * (1 - v) + (f - e) * v, gz = low - top, l = (gx * gx + gz * gz).squareRoot()
        return l < 0.001 ? (d, 0, 0) : (d, gx / l, gz / l)
    }

    private func refresh(_ stage: Stage) {
        openings(stage)
        for g in Site.gates.indices {
            let v = open[Int(Crowd.gate) + g], u = open[256 + Int(Crowd.gate) + g], state: UInt8 = (v ? 1 : 0) | (u ? 2 : 0)
            if seenGates[g] != state {
                seenGates[g] = state
                around(Site.gates[g].at, Site.gates[g].width / 2 + 4)
            }
        }
        for s in Siege.sections {
            let now = stage.sections[s.id] <= 0
            if broken[s.id] != now {
                broken[s.id] = now
                around(s.at, 7.5)
            }
        }
        anyBroken = broken.contains(true)
    }

    private func around(_ p: Site.Spot, _ r: Double) {
        let c = Int((p.x - Site.west) * 2), q = Int((p.z - Site.north) * 2), n = Int(r * 2)
        clearance(c - n, q - n, c + n, q + n)
        topology += 1
    }

    private func emit(_ what: What, _ b: UnsafeMutablePointer<Body>, _ dx: Float, _ dz: Float, _ force: Float, other: UInt32 = 0, lift: Float = 0, cause: Cause = .other) {
        guard newsCount < Crowd.eventRoom else { return }
        let q = b.pointee, t = troops + Int(q.company)
        var e = Event()
        e.time = max(time, t.pointee.t0)
        e.x = q.x
        e.y = q.y + lift * q.scale
        e.z = q.z
        e.heading = q.h
        let l = max(0.001, (dx * dx + dz * dz).squareRoot())
        e.dx = dx / l
        e.dz = dz / l
        e.force = min(1, max(0, force))
        e.id = q.id
        e.other = other
        e.seed = q.seed
        e.scale = q.scale
        e.girth = q.girth
        e.company = q.company
        e.kind = UInt8(t.pointee.kind)
        e.people = UInt8(t.pointee.people)
        e.role = q.role
        e.what = what.rawValue
        e.cause = cause.rawValue
        e.flags = mark(b, t)
        news[newsCount] = e
        newsCount += 1
    }

    @inline(__always) private func mark(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> UInt16 {
        var f: UInt16 = 0
        if t.pointee.attacker { f |= 1 }
        if t.pointee.known { f |= 2 }
        if b.pointee.indoors { f |= 4 }
        if b.pointee.layer >= 0 { f |= 8 }
        if b.pointee.climbing { f |= (b.pointee.up ? 16 : 528) | (b.pointee.lane < 0 ? 1024 : 0) }
        if b.pointee.mode == .rout { f |= 32 }
        if b.pointee.mood == .hurt { f |= 64 }
        if t.pointee.shields, t.pointee.kind != 1, b.pointee.mode != .rout { f |= 128 }
        if t.pointee.every > 1 { f |= 256 }
        return f
    }

    private func born(_ c: Int, _ x: Float, _ z: Float, _ h: Float) -> Int? {
        let t = troops + c, base = c * Crowd.perCompany
        guard count < Crowd.capacity, let slot = (base..<base + Crowd.perCompany).first(where: { !bodies[$0].alive }) else { return nil }
        var b = Body()
        let id = nextId
        nextId += 1
        var s = seed &* 0x9E37_79B9_7F4A_7C15 ^ (UInt64(id) &* 0xD1B5_4A32_D192_ED03)
        func next() -> Float {
            s &+= 0x9E37_79B9_7F4A_7C15
            var v = s
            v = (v ^ (v >> 30)) &* 0xBF58_476D_1CE4_E5B9
            v = (v ^ (v >> 27)) &* 0x94D0_49BB_1331_11EB
            return Float((v ^ (v >> 31)) >> 40) / 16_777_216
        }
        let p = t.pointee.people
        b.id = id
        b.seed = UInt32(truncatingIfNeeded: s ^ (s >> 32)) | 1
        b.rng = b.seed ^ 0xA5A5_1234 | 1
        b.alive = true
        b.company = UInt8(c)
        b.scale = Crowd.height[p] * (1 + (next() + next() - 1) * 0.085)
        b.girth = min(1.2, max(0.84, Crowd.build[p] * (1 + (next() - 0.5) * 0.16)))
        b.radius = Crowd.body[p] * (0.94 + 0.12 * next())
        b.bold = min(1, max(0, Crowd.courage[p] + (next() + next() - 1) * 0.42))
        b.pace = 0.9 + 0.2 * next()
        b.power = (0.84 + 0.32 * next()) * (t.pointee.kind == 0 ? 0.95 : t.pointee.kind == 1 ? 1.05 : 0.82)
        b.su = next() * 2 - 1
        b.sv = next() * 2 - 1
        b.sw = next()
        b.drift = next() * 6.2831
        b.spin = next() < 0.5 ? -1 : 1
        b.stride = next()
        b.strideP = b.stride
        b.stamina = 0.5 + 0.5 * next()
        b.think = next() * 0.5
        b.actT = next() * 3
        b.actD = 3 + next() * 2
        b.x = x
        b.z = z
        b.px = x
        b.pz = z
        b.gx = x
        b.gz = z
        b.h = h
        b.ph = h
        b.mode = t.pointee.mode
        b.coming = b.mode
        b.layer = Int16(t.pointee.wall)
        b.layerP = b.layer
        bodies[slot] = b
        order[count] = Int32(slot)
        count += 1
        t.pointee.live += 1
        join(slot)
        return slot
    }

    private func join(_ slot: Int) {
        guard let minds else { return }
        let b = bodies + slot, t = troops + Int(b.pointee.company)
        minds.join(slot: slot, id: b.pointee.id, seed: b.pointee.seed, company: Int(b.pointee.company), people: t.pointee.people, kind: t.pointee.kind, role: Role(rawValue: b.pointee.role) ?? .soldier)
    }

    func sight(_ ax: Float, _ az: Float, _ bx: Float, _ bz: Float, side: Int) -> Float { clear(ax, az, bx, bz, side, -1) }

    func room(_ x: Float, _ z: Float, side: Int) -> Float { gap(x, z, side).d }

    func steepness(_ x: Float, _ z: Float) -> Float { tilt(x, z) }

    func person(_ slot: Int) -> (alive: Bool, x: Float, z: Float, vx: Float, vz: Float, heading: Float, company: Int) {
        let b = bodies[slot]
        return (b.alive, b.x, b.z, b.vx, b.vz, b.h, Int(b.company))
    }

    private func consult(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        b.pointee.act = .keep
        b.pointee.posture = .upright
        guard let minds, b.pointee.want == -1, !b.pointee.climbing, !b.pointee.air else { return }
        var me = Sense()
        me.time = tickAt
        me.slot = Int32(slot)
        me.id = b.pointee.id
        me.foe = b.pointee.opp
        me.x = b.pointee.x; me.y = b.pointee.y; me.z = b.pointee.z; me.heading = b.pointee.h; me.vx = b.pointee.vx; me.vz = b.pointee.vz
        me.placeX = b.pointee.gx; me.placeZ = b.pointee.gz
        me.stamina = b.pointee.stamina
        me.danger = b.pointee.danger
        me.company = Int(b.pointee.company)
        me.foes = Int(b.pointee.foes)
        me.side = t.pointee.side
        me.order = Order(rawValue: b.pointee.mode.rawValue) ?? .hold
        me.onWall = b.pointee.layer >= 0
        me.indoors = b.pointee.indoors
        me.hurt = b.pointee.mood == .hurt
        me.blind = b.pointee.blind
        var n = 0
        near(me.x, me.z, 6) { k in
            if n == Crowd.nearRoom { return }
            let o = mates + k, dx = o.pointee.x - me.x, dz = o.pointee.z - me.z, d = dx * dx + dz * dz
            if d > 36 || Int(o.pointee.slot) == slot || abs(o.pointee.y - me.y) > 2 { return }
            nearby[n] = Near(slot: o.pointee.slot, x: o.pointee.x, z: o.pointee.z, vx: o.pointee.vx, vz: o.pointee.vz, distance: d.squareRoot(), company: o.pointee.company, enemy: o.pointee.hostile != t.pointee.attacker)
            n += 1
        }
        let w = minds.decide(me, UnsafeBufferPointer(start: nearby, count: n), self)
        b.pointee.next = w.next.isFinite ? min(4, max(0.15, w.next)) : 0.6
        guard w.act != .keep || w.posture != .upright, w.x.isFinite, w.z.isFinite, w.pace.isFinite else { return }
        b.pointee.act = w.act
        b.pointee.posture = w.posture
        b.pointee.pacing = min(Crowd.topSpeed * 0.95, max(0, w.pace))
        b.pointee.who = w.who >= 0 && Int(w.who) < Crowd.capacity && bodies[Int(w.who)].alive ? w.who : -1
        b.pointee.turned = w.face ?? .infinity
        switch w.act {
        case .keep: return
        case .fight:
            let j = Int(b.pointee.who)
            if j >= 0, troops[Int(bodies[j].company)].attacker != t.pointee.attacker { b.pointee.opp = Int32(j); b.pointee.oppId = bodies[j].id }
            b.pointee.act = .keep
        case .help, .follow, .go, .stay:
            if b.pointee.layer >= 0 { b.pointee.act = .keep; return }
            var x = w.act == .stay ? b.pointee.x : w.x, z = w.act == .stay ? b.pointee.z : w.z
            if w.act == .follow || w.act == .help, b.pointee.who >= 0 { x = bodies[Int(b.pointee.who)].x + b.pointee.su * 1.6; z = bodies[Int(b.pointee.who)].z + b.pointee.sv * 1.6 }
            let e = clear(b.pointee.x, b.pointee.z, x, z, t.pointee.side, b.pointee.indoors ? Int(cell(b.pointee.x, b.pointee.z)) - Int(Crowd.building) : -1)
            if e < 1 { x = b.pointee.x + (x - b.pointee.x) * e; z = b.pointee.z + (z - b.pointee.z) * e }
            b.pointee.gx = x
            b.pointee.gz = z
            b.pointee.wx = x
            b.pointee.wz = z
            b.pointee.blind = false
        }
    }

    private func drop(_ slot: Int) {
        let b = bodies + slot, t = troops + Int(b.pointee.company)
        leaveLane(slot)
        minds?.leave(slot: slot)
        b.pointee.alive = false
        t.pointee.live -= 1
        var lo = 0, hi = count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if bodies[Int(order[mid])].id < b.pointee.id { lo = mid + 1 } else { hi = mid }
        }
        if lo + 1 < count { memmove(order + lo, order + lo + 1, (count - lo - 1) * MemoryLayout<Int32>.stride) }
        count -= 1
        let s = Int32(slot)
        if t.pointee.officer == s { t.pointee.officer = -1; t.pointee.officerDue = tickAt + 5 + Double(roll(b)) * 12 }
        if t.pointee.standard == s { t.pointee.standard = -1; t.pointee.standardDue = tickAt + 1.5 + Double(roll(b)) * 4 }
        if t.pointee.drummer == s { t.pointee.drummer = -1; t.pointee.drummerDue = tickAt + 15 + Double(roll(b)) * 20 }
        t.pointee.dirty = true
    }

    private func leaveLane(_ slot: Int) {
        let lane = Int(bodies[slot].lane)
        guard lane >= 0 else { return }
        let q = occupants + lane * Crowd.laneRoom
        var n = Int(laneN[lane]), k = 0
        while k < n { if q[k] == Int32(slot) { q[k] = q[n - 1]; n -= 1 } else { k += 1 } }
        laneN[lane] = Int32(n)
        bodies[slot].lane = -1
    }

    private func number(_ c: Int) {
        let t = troops + c, base = c * Crowd.perCompany
        var k: Int16 = 0
        for s in base..<base + Crowd.perCompany where bodies[s].alive && bodies[s].role == 0 { bodies[s].k = k; k += 1 }
        t.pointee.dirty = false
        t.pointee.plain = Int(k)
    }

    private func appoint(_ c: Int, _ stage: Bool) {
        let t = troops + c
        guard t.pointee.live > 0 else { return }
        for role in [Role.officer, .standard, .drummer] {
            let now = role == .officer ? t.pointee.officer : role == .standard ? t.pointee.standard : t.pointee.drummer
            let due = role == .officer ? t.pointee.officerDue : role == .standard ? t.pointee.standardDue : t.pointee.drummerDue
            guard now < 0, stage || tickAt >= due, t.pointee.live >= 3 * Int(role.rawValue) else { continue }
            var best = -1, score = -Float.infinity
            for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive && bodies[s].role == 0 && !bodies[s].climbing {
                let b = bodies + s, dx = b.pointee.x - (role == .standard ? t.pointee.fallX : t.pointee.ax), dz = b.pointee.z - (role == .standard ? t.pointee.fallZ : t.pointee.az)
                let v = b.pointee.bold * 4 + b.pointee.scale * 2 - (stage ? 0 : (dx * dx + dz * dz).squareRoot()) - Float(b.pointee.foes) * 2 - (b.pointee.mode == .rout && role != .officer ? 3 : 0)
                if v > score { score = v; best = s }
            }
            guard best >= 0 else { continue }
            bodies[best].role = role.rawValue
            bodies[best].opp = -1
            if role == .officer { t.pointee.officer = Int32(best); bodies[best].bold = max(0.7, bodies[best].bold) }
            if role == .standard { t.pointee.standard = Int32(best) }
            if role == .drummer { t.pointee.drummer = Int32(best) }
            t.pointee.dirty = true
            if !stage { emit(.takeup, bodies + best, 0, 1, 0.5) }
        }
    }

    private func sync(_ stage: Stage, _ dt: Double) {
        let figures = stage.figures
        let jump = !primed || stage.time < stageTime - 0.001 || stage.time - stageTime > max(2, dt * 4 + 1)
        stageTime = stage.time
        if jump {
            for i in 0..<Crowd.capacity { bodies[i].alive = false }
            for i in 0..<Crowd.laneTotal { laneN[i] = 0; laneUp[i] = true }
            for c in 0..<Crowd.companies { troops[c] = Troop() }
            count = 0
        }
        troopCount = min(Crowd.companies, figures.count)
        refresh(stage)
        ladders(stage)
        engineCount = 0
        for e in stage.engines where e.health > 0 && engineCount < engineX.count {
            engineX[engineCount] = Float(e.at.x)
            engineZ[engineCount] = Float(e.at.z)
            engineCount += 1
        }
        for c in 0..<troopCount {
            var f = figures[c]
            let t = troops + c, was = t.pointee.on, on = f.hp > 0 && !f.gone
            if on, !(f.x.isFinite && f.z.isFinite && f.heading.isFinite && f.fatigue.isFinite && f.cohesion.isFinite) || abs(f.x) > 1000 || abs(f.z) > 1000 {
                if fault == nil { fault = "stage \(stage.time): company \(c) at \(f.x), \(f.z) heading \(f.heading) fatigue \(f.fatigue) cohesion \(f.cohesion)" }
                if !was { continue }
                f.x = t.pointee.tx
                f.z = t.pointee.tz
                f.heading = Double(t.pointee.facing)
                f.fatigue = Double(t.pointee.fatigue)
                f.cohesion = Double(t.pointee.cohesion)
            }
            let far = was ? hypot(f.x - t.pointee.tx, f.z - t.pointee.tz) : 0
            t.pointee.attacker = f.attacker
            t.pointee.side = f.attacker ? 0 : 1
            t.pointee.kind = min(2, max(0, f.kind))
            t.pointee.people = f.people.rawValue
            t.pointee.known = f.known
            t.pointee.strengthTo = on ? min(Crowd.perCompany, f.strength) : 0
            if !on {
                t.pointee.on = false
                if f.gone, t.pointee.live > 0 { for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive { drop(s) } }
                continue
            }
            t.pointee.job = f.job
            t.pointee.cohesion = Float(f.cohesion)
            t.pointee.morale = Float(f.morale)
            t.pointee.fatigue = Float(f.fatigue)
            t.pointee.inside = f.inside ?? -1
            t.pointee.wall = f.onWall ?? -1
            t.pointee.aim = f.target ?? -1
            t.pointee.facing = Float(f.heading)
            if f.routed != t.pointee.routed {
                t.pointee.routed = f.routed
                if f.routed { t.pointee.routedAt = tickAt } else { t.pointee.ralliedAt = tickAt }
            }
            if f.lastShot > t.pointee.lastShot + 0.01 {
                if t.pointee.lastShot > -90 || f.lastShot > stage.time - 0.5 { volley(c, f.target ?? -1) }
                t.pointee.lastShot = f.lastShot
            }
            let dx = Float(f.x - t.pointee.tx), dz = Float(f.z - t.pointee.tz)
            t.pointee.tx = f.x
            t.pointee.tz = f.z
            t.pointee.px = Float(f.x)
            t.pointee.pz = Float(f.z)
            t.pointee.py = Float(f.y)
            if was, dt > 1e-6 {
                let k = Float(min(1, dt / 0.35))
                let far2 = Float(far)
                if far2 < Float(3.2 * dt) + 0.05 {
                    t.pointee.vx += (dx / Float(dt) - t.pointee.vx) * k
                    t.pointee.vz += (dz / Float(dt) - t.pointee.vz) * k
                }
            }
            if !was {
                if t.pointee.live > 0 { for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive { drop(s) } }
                let keep = t.pointee.lastShot
                let copy = t.pointee
                var n = Troop()
                n.attacker = copy.attacker; n.side = copy.side; n.kind = copy.kind; n.people = copy.people; n.known = copy.known; n.strengthTo = copy.strengthTo
                n.job = copy.job; n.cohesion = copy.cohesion; n.morale = copy.morale; n.fatigue = copy.fatigue; n.inside = copy.inside; n.wall = copy.wall; n.aim = copy.aim
                n.facing = copy.facing; n.routed = copy.routed; n.tx = copy.tx; n.tz = copy.tz; n.px = copy.px; n.pz = copy.pz; n.py = copy.py
                n.lastShot = keep
                n.on = true
                n.t0 = tickAt
                n.t1 = tickAt
                t.pointee = n
                arrive(c, jump)
            }
        }
        for s in stage.shells {
            var known = false
            for m in shellMarks.indices where shellMarks[m] == s.lands { known = true }
            if known { continue }
            var old = 0
            for m in shellMarks.indices where shellMarks[m] < shellMarks[old] { old = m }
            shellMarks[old] = s.lands
            let wait = max(0, s.lands - stage.time)
            for c in 0..<troopCount where hypot(troops[c].tx - s.x, troops[c].tz - s.z) < 14 {
                troops[c].impactX = Float(s.x)
                troops[c].impactZ = Float(s.z)
                troops[c].impactAt = tickAt + wait
            }
        }
        if jump { relax() }
        primed = true
    }

    private func ladders(_ stage: Stage) {
        for i in stairCount..<linkCount where links[i].on {
            if !stage.ladders.contains(where: { $0.id == links[i].id && $0.up }) {
                links[i].on = false
                for lane in links[i].first..<links[i].first + 4 {
                    while laneN[lane] > 0 {
                        let s = Int(occupants[lane * Crowd.laneRoom])
                        leaveLane(s)
                        bodies[s].climbing = false
                        bodies[s].layer = -1
                        bodies[s].air = true
                        bodies[s].vy = 0
                    }
                    laneUp[lane] = true
                }
                topple(i)
            }
        }
        for l in stage.ladders where l.up && !(stairCount..<linkCount).contains(where: { links[$0].on && links[$0].id == l.id }) {
            guard let i = (stairCount..<linkCount).first(where: { !links[$0].on }) else { break }
            let d = decks[l.wall], a = (Float(l.at.x) - d.x) * d.ux + (Float(l.at.z) - d.z) * d.uz
            var k = Link()
            k.on = true
            k.ladder = true
            k.id = l.id
            k.wall = l.wall
            let foot = 0.25 + d.height * 0.26, crest = d.height + 1.6, over: Float = 0.75
            let out = d.thick / 2 + foot + 0.34, top = d.thick / 2 + 0.62 + (foot - 0.28) * (1.6 - over) / crest
            k.fx = d.x + d.ux * a + d.nx * out
            k.fz = d.z + d.uz * a + d.nz * out
            k.fy = height(k.fx, k.fz)
            k.tx = d.x + d.ux * a + d.nx * top
            k.tz = d.z + d.uz * a + d.nz * top
            k.ty = deckHeight(l.wall, a) + over
            k.sx = d.ux * 0.98
            k.sz = d.uz * 0.98
            k.lanes = 4
            measure(&k)
            k.first = i * 4
            links[i] = k
        }
    }

    private func topple(_ i: Int) {
        let l = links[i], d = decks[l.wall]
        for n in 0..<count {
            let b = bodies + Int(order[n]), x = b.pointee.x - l.fx, z = b.pointee.z - l.fz
            let along = x * d.ux + z * d.uz, out = x * d.nx + z * d.nz
            guard b.pointee.layer < 0, !b.pointee.climbing, abs(along) < 2.8, out > -2, out < 9 else { continue }
            let side: Float = along >= 0 ? 1 : -1
            b.pointee.dodge = 0.12 + roll(b) * 0.45 + max(0, out) * 0.03
            b.pointee.pushX = d.ux * side * 3
            b.pointee.pushZ = d.uz * side * 3
        }
    }

    private func volley(_ c: Int, _ target: Int) {
        let t = troops + c
        t.pointee.engaged = tickAt + 14
        for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive {
            let b = bodies + s
            if b.pointee.role == 0, roll(b) < 0.9 { b.pointee.shootIn = 0.1 + roll(b) * 1.7 }
        }
        guard target >= 0, target < troopCount else { return }
        let u = troops + target
        u.pointee.shotFrom = c
        u.pointee.shotAt = tickAt
        for s in target * Crowd.perCompany..<(target + 1) * Crowd.perCompany where bodies[s].alive {
            let b = bodies + s
            if roll(b) < 0.3 { b.pointee.flinch = 0.8 + roll(b) * 1.8 }
        }
    }

    private func arrive(_ c: Int, _ settled: Bool) {
        let t = troops + c
        t.pointee.ax = t.pointee.px
        t.pointee.az = t.pointee.pz
        t.pointee.lay = t.pointee.facing
        t.pointee.shown = t.pointee.facing
        t.pointee.mode = t.pointee.routed ? .rout : .hold
        t.pointee.form = 0.35 + 0.5 * Crowd.drill[t.pointee.people]
        let dx = sin(t.pointee.facing), dz = cos(t.pointee.facing)
        t.pointee.trailN = 0
        t.pointee.trailHead = 0
        for k in stride(from: 30, through: 0, by: -1) { mark(c, t.pointee.px - dx * Float(k) * 0.5, t.pointee.pz - dz * Float(k) * 0.5) }
        for _ in 0..<t.pointee.strengthTo { _ = born(c, t.pointee.px, t.pointee.pz, t.pointee.facing) }
        appoint(c, true)
        number(c)
        survey(c, 0)
        for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive {
            let b = bodies + s
            home(b, t)
            var x = b.pointee.gx, z = b.pointee.gz
            if t.pointee.wall < 0, t.pointee.inside < 0 {
                if clear(t.pointee.ax, t.pointee.az, x, z, t.pointee.side, -1) < 1 {
                    let f = clear(t.pointee.ax, t.pointee.az, x, z, t.pointee.side, -1) * (0.3 + 0.7 * b.pointee.sw)
                    x = t.pointee.ax + (x - t.pointee.ax) * f
                    z = t.pointee.az + (z - t.pointee.az) * f
                }
            }
            b.pointee.x = x + b.pointee.su * 0.05
            b.pointee.z = z + b.pointee.sv * 0.05
            b.pointee.h += b.pointee.su * 0.35
            settle(b)
        }
        if !settled { relax() }
    }

    private func settle(_ b: UnsafeMutablePointer<Body>) {
        b.pointee.px = b.pointee.x
        b.pointee.pz = b.pointee.z
        b.pointee.vx = 0; b.pointee.vz = 0; b.pointee.ax = 0; b.pointee.az = 0
        b.pointee.pvx = 0; b.pointee.pvz = 0; b.pointee.pax = 0; b.pointee.paz = 0
        b.pointee.ph = b.pointee.h
        b.pointee.y = support(b, b.pointee.x, b.pointee.z)
        b.pointee.py = b.pointee.y
    }

    @inline(__always) private func support(_ b: UnsafeMutablePointer<Body>, _ x: Float, _ z: Float) -> Float {
        let w = Int(b.pointee.layer)
        if w < 0 { return height(x, z) }
        let d = decks[w]
        return max(deckHeight(w, (x - d.x) * d.ux + (z - d.z) * d.uz), height(x, z))
    }

    private func mark(_ c: Int, _ x: Float, _ z: Float) {
        let t = troops + c, at = c * Crowd.trail
        t.pointee.trailHead = (t.pointee.trailHead + 1) % Crowd.trail
        trailX[at + t.pointee.trailHead] = x
        trailZ[at + t.pointee.trailHead] = z
        t.pointee.trailN = min(Crowd.trail, t.pointee.trailN + 1)
    }

    private func relax() {
        for round in 0..<60 {
            grid()
            var moved = false
            for n in 0..<count {
                let i = Int(order[n]), b = bodies + i
                if b.pointee.climbing { continue }
                let side = b.pointee.company < 30 ? troops[Int(b.pointee.company)].side : 0
                var mx: Float = 0, mz: Float = 0
                near(b.pointee.x, b.pointee.z, 0.7) { k in
                    let j = Int(mates[k].slot)
                    if j == i || abs(mates[k].y - b.pointee.y) > 1.3 { return }
                    let dx = b.pointee.x - bodies[j].x, dz = b.pointee.z - bodies[j].z, d = (dx * dx + dz * dz).squareRoot(), rest = b.pointee.radius + bodies[j].radius + 0.03
                    if d >= rest { return }
                    let a = Float(i &* 7 &+ j &* 3), ux = d < 0.01 ? (i < j ? cos(a) : -cos(Float(j &* 7 &+ i &* 3))) : dx / d, uz = d < 0.01 ? (i < j ? sin(a) : -sin(Float(j &* 7 &+ i &* 3))) : dz / d
                    mx += ux * (rest - d) * 0.5
                    mz += uz * (rest - d) * 0.5
                    moved = true
                }
                b.pointee.x += min(0.4, max(-0.4, mx))
                b.pointee.z += min(0.4, max(-0.4, mz))
                let g = wallGap(b, side)
                if g.d < 0.05 { b.pointee.x += g.nx * (0.05 - g.d); b.pointee.z += g.nz * (0.05 - g.d) }
            }
            if !moved, round > 2 { break }
        }
        for n in 0..<count { settle(bodies + Int(order[n])) }
    }

    @inline(__always) private func wallGap(_ b: UnsafeMutablePointer<Body>, _ side: Int) -> (d: Float, nx: Float, nz: Float) {
        let w = Int(b.pointee.layer)
        if w < 0 { return b.pointee.indoors ? (2, 0, 0) : gap(b.pointee.x, b.pointee.z, side) }
        let d = decks[w], rx = b.pointee.x - d.x, rz = b.pointee.z - d.z, a = rx * d.ux + rz * d.uz, c = rx * d.nx + rz * d.nz
        let across = d.half - abs(c), r = ends(w, a)
        let low = a - r.0, high = r.1 - a
        if across <= low, across <= high { return (across, c > 0 ? -d.nx : d.nx, c > 0 ? -d.nz : d.nz) }
        return low < high ? (low, d.ux, d.uz) : (high, -d.ux, -d.uz)
    }

    @inline(__always) private func ends(_ w: Int, _ a: Float) -> (Float, Float) {
        if !anyBroken { return (decks[w].lo, decks[w].hi) }
        let r = deckRange(w, a)
        return (r.lo, r.hi)
    }

    private func grid() {
        let cells = Crowd.gcols * Crowd.grows
        memset(start, 0, (cells + 1) * MemoryLayout<Int32>.stride)
        for n in 0..<count {
            let i = Int(order[n])
            let c = min(Crowd.gcols - 1, max(0, Int((bodies[i].x - Crowd.west) * (1 / Crowd.gcell)))), r = min(Crowd.grows - 1, max(0, Int((bodies[i].z - Crowd.north) * (1 / Crowd.gcell))))
            let k = r * Crowd.gcols + c
            cellOf[n] = Int32(k)
            start[k + 1] += 1
        }
        for k in 0..<cells { start[k + 1] += start[k] }
        for n in stride(from: count - 1, through: 0, by: -1) {
            let i = Int(order[n]), k = Int(cellOf[n])
            start[k + 1] -= 1
            let at = Int(start[k + 1])
            let b = bodies + i
            mates[at] = Mate(x: b.pointee.x, z: b.pointee.z, y: b.pointee.y, vx: b.pointee.vx, vz: b.pointee.vz, r: b.pointee.radius, slot: Int32(i), company: b.pointee.company, still: b.pointee.climbing || b.pointee.air, hostile: troops[Int(b.pointee.company)].attacker)
        }
        for k in 0..<cells { start[k] = start[k + 1] }
        start[cells] = Int32(count)
    }

    @inline(__always) private func near(_ x: Float, _ z: Float, _ reach: Float, _ body: (Int) -> Void) {
        let c0 = max(0, Int((x - reach - Crowd.west) * (1 / Crowd.gcell))), c1 = min(Crowd.gcols - 1, Int((x + reach - Crowd.west) * (1 / Crowd.gcell)))
        let r0 = max(0, Int((z - reach - Crowd.north) * (1 / Crowd.gcell))), r1 = min(Crowd.grows - 1, Int((z + reach - Crowd.north) * (1 / Crowd.gcell)))
        if c0 > c1 || r0 > r1 { return }
        for r in r0...r1 {
            var k = Int(start[r * Crowd.gcols + c0])
            let e = Int(start[r * Crowd.gcols + c1 + 1])
            while k < e { body(k); k += 1 }
        }
    }
}

extension Crowd {
    static let topSpeed: Float = 4.6
    static let effort: Float = 3.4
    static let hardest: Float = 7.0
    static let jerk: Float = 70
    static let turning: Float = 3.4
    static let twist: Float = 18

    func update(stage: Stage, dt: Double) {
        newsCount = 0
        let dt = dt.isFinite ? max(0, min(dt, 1)) : 0
        time += dt
        sync(stage, dt)
        let h = dt > 0.045 ? 1.0 / 30 : 1.0 / 60
        var guardrail = 0
        while tickAt <= time - 1e-9, guardrail < 16 {
            tick(h)
            tickAt += h
            guardrail += 1
        }
        publish()
    }

    private func tick(_ h: Double) {
        solves += 1
        grid()
        for n in 0..<count { bodies[Int(order[n])].foes = 0 }
        for i in 0..<linkCount { linkWait[i] = 0 }
        for n in 0..<count {
            let b = bodies + Int(order[n])
            if b.pointee.want >= 0 { linkWait[Int(b.pointee.want)] += 1 }
            let o = Int(b.pointee.opp)
            if o >= 0, bodies[o].alive, bodies[o].id == b.pointee.oppId, b.pointee.mood != .help { bodies[o].foes &+= 1 }
        }
        for g in ajar.indices { ajar[g] += ((ajarUntil[g] > tickAt ? 1 : 0) - ajar[g]) * Float(min(1, h * 2.5)) }
        pairCount = 0
        movers = 0
        var stepping: UInt32 = 0
        for c in 0..<troopCount where troops[c].t1 <= tickAt + 1e-6 && (troops[c].live > 0 || troops[c].on) {
            stepping |= 1 << UInt32(c)
            let t = troops + c
            t.pointee.t0 = tickAt
            t.pointee.every = pace(c)
            t.pointee.t1 = tickAt + h * Double(t.pointee.every * 2)
            if t.pointee.solo { t.pointee.solo = false; if c & 1 == 1 { t.pointee.t1 = tickAt + h } }
        }
        for c in 0..<troopCount where stepping & (1 << UInt32(c)) != 0 {
            let t = troops + c, dt = Float(t.pointee.t1 - t.pointee.t0)
            for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive { carry(bodies + s) }
            survey(c, dt)
            losses(c)
            if t.pointee.live == 0 { continue }
            appoint(c, false)
            if t.pointee.dirty, t.pointee.mode != .contact || t.pointee.plain > t.pointee.live + 8 { number(c) }
            voices(c, dt)
        }
        for c in 0..<troopCount where stepping & (1 << UInt32(c)) != 0 {
            let t = troops + c, dt = Float(t.pointee.t1 - t.pointee.t0)
            for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive { live(s, bodies + s, t, dt, stepping) }
        }
        solve(stepping)
        for c in 0..<troopCount where stepping & (1 << UInt32(c)) != 0 {
            let t = troops + c, dt = Float(t.pointee.t1 - t.pointee.t0)
            for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive { move(s, bodies + s, t, dt) }
        }
        plan()
    }

    private func pace(_ c: Int) -> Int {
        guard let eye else { return 1 }
        let t = troops[c], dx = Double(t.px) - eye.x, dy = Double(t.py) - eye.y, dz = Double(t.pz) - eye.z
        let d = (dx * dx + dy * dy + dz * dz).squareRoot() - Double(t.spread)
        let ease = t.every == 1 ? 1.15 : 1.0, ease2 = t.every <= 2 ? 1.1 : 1.0
        if d < eye.near * ease { return 1 }
        return d < eye.middle * ease2 ? 2 : 4
    }

    @inline(__always) private func carry(_ b: UnsafeMutablePointer<Body>) {
        b.pointee.px = b.pointee.x
        b.pointee.pz = b.pointee.z
        b.pointee.pvx = b.pointee.vx
        b.pointee.pvz = b.pointee.vz
        b.pointee.pax = b.pointee.ax
        b.pointee.paz = b.pointee.az
        b.pointee.py = b.pointee.y
        b.pointee.liftP = b.pointee.lift
        b.pointee.ph = b.pointee.h
        b.pointee.pw = b.pointee.w
        b.pointee.lookP = b.pointee.look
        b.pointee.ltP = b.pointee.lt
        b.pointee.lvP = b.pointee.lv
        b.pointee.layerP = b.pointee.layer
        b.pointee.climbingP = b.pointee.climbing
        b.pointee.stride -= b.pointee.stride.rounded(.down)
        b.pointee.strideP = b.pointee.stride
    }

    private func survey(_ c: Int, _ h: Float) {
        let t = troops + c
        var x = t.pointee.px, z = t.pointee.pz
        if t.pointee.wall >= 0 {
            let d = decks[t.pointee.wall], a = (x - d.x) * d.ux + (z - d.z) * d.uz, r = ends(t.pointee.wall, a), k = min(r.1, max(r.0, a))
            x = d.x + d.ux * k
            z = d.z + d.uz * k
        } else if t.pointee.inside >= 0 {
            x = Float(Site.buildings[t.pointee.inside].at.x)
            z = Float(Site.buildings[t.pointee.inside].at.z)
        } else if gap(x, z, t.pointee.side).d < 0.3 {
            var best: Float = 99, bx = x, bz = z, r: Float = 0.5
            while r < 7, best > 90 {
                for k in 0..<16 {
                    let a = Float(k) * 0.3927, qx = x + sin(a) * r, qz = z + cos(a) * r
                    guard gap(qx, qz, t.pointee.side).d >= 0.3 else { continue }
                    let last = c * Crowd.perCompany..<(c + 1) * Crowd.perCompany, dx = qx - t.pointee.cx, dz = qz - t.pointee.cz
                    let v = r + (last.isEmpty ? 0 : (dx * dx + dz * dz).squareRoot() * 0.3)
                    if v < best { best = v; bx = qx; bz = qz }
                }
                r += 0.5
            }
            x = bx
            z = bz
        }
        t.pointee.ax = x
        t.pointee.az = z
        let at = c * Crowd.trail + t.pointee.trailHead
        let mx = x - trailX[at], mz = z - trailZ[at], moved = (mx * mx + mz * mz).squareRoot()
        if moved > 0.5 {
            let n = min(80, Int(moved / 0.5)), ox = trailX[at], oz = trailZ[at]
            for k in 1...n { mark(c, ox + mx * Float(k) / Float(n), oz + mz * Float(k) / Float(n)) }
        }
        var sum = (x: Float(0), z: Float(0)), n: Float = 0, square: Float = 0
        for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive {
            sum.x += bodies[s].x
            sum.z += bodies[s].z
            n += 1
        }
        if n > 0 {
            sum.x /= n
            sum.z /= n
            for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive {
                let dx = bodies[s].x - sum.x, dz = bodies[s].z - sum.z
                square += dx * dx + dz * dz
            }
            t.pointee.cx = sum.x
            t.pointee.cz = sum.z
            t.pointee.spread = (square / n).squareRoot()
        }
        let ex = x - t.pointee.cx, ez = z - t.pointee.cz, e = (ex * ex + ez * ez).squareRoot()
        if e < 9, h > 0 {
            t.pointee.bx += ex * 0.3 * h
            t.pointee.bz += ez * 0.3 * h
            let l = (t.pointee.bx * t.pointee.bx + t.pointee.bz * t.pointee.bz).squareRoot(), top: Float = 3.2
            if l > top { t.pointee.bx *= top / l; t.pointee.bz *= top / l }
        } else {
            t.pointee.bx *= 1 - 0.5 * h
            t.pointee.bz *= 1 - 0.5 * h
        }
        let sp = (t.pointee.vx * t.pointee.vx + t.pointee.vz * t.pointee.vz).squareRoot()
        if t.pointee.moving ? sp < 0.12 : sp > 0.24 { t.pointee.still += h } else { t.pointee.still = 0 }
        if t.pointee.still > (t.pointee.moving ? 0.7 : 0.25) { t.pointee.moving.toggle(); t.pointee.still = 0 }

        var foe = -1, far: Float = 999, fx: Float = 0, fz: Float = 0, any: Float = 999, touch = false
        for o in 0..<troopCount where troops[o].attacker != t.pointee.attacker && troops[o].on && troops[o].live > 0 {
            let dx = troops[o].px - t.pointee.px, dz = troops[o].pz - t.pointee.pz, d = (dx * dx + dz * dz).squareRoot()
            any = min(any, d)
            guard (troops[o].wall >= 0) == (t.pointee.wall >= 0), d < 60 else { continue }
            let reach: Float = t.pointee.mode == .contact ? 7.4 : 6.8
            let close = d < reach && !troops[o].routed && !t.pointee.routed && (t.pointee.wall >= 0 ? troops[o].wall == t.pointee.wall : clear(t.pointee.ax, t.pointee.az, troops[o].ax, troops[o].az, t.pointee.side, -1) >= 0.99)
            if close {
                touch = true
                fx += dx / max(1, d) * (8 - d)
                fz += dz / max(1, d) * (8 - d)
            }
            let v = d + (troops[o].routed ? 12 : 0) - (close ? 100 : 0) - (t.pointee.aim == o ? 3 : 0)
            if v < far { far = v; foe = o }
        }
        t.pointee.foe = foe
        t.pointee.contact = touch
        if foe >= 0 {
            let dx = troops[foe].px - t.pointee.px, dz = troops[foe].pz - t.pointee.pz, d = max(0.5, (dx * dx + dz * dz).squareRoot())
            t.pointee.foeD = d
            if !touch { fx = dx / d; fz = dz / d }
            let l = max(0.01, (fx * fx + fz * fz).squareRoot()), k = min(1, h * 1.5 + (h == 0 ? 1 : 0))
            t.pointee.fx += (fx / l - t.pointee.fx) * k
            t.pointee.fz += (fz / l - t.pointee.fz) * k
            let m = max(0.05, (t.pointee.fx * t.pointee.fx + t.pointee.fz * t.pointee.fz).squareRoot())
            t.pointee.fx /= m
            t.pointee.fz /= m
            t.pointee.mx = t.pointee.px + t.pointee.fx * d * 0.5
            t.pointee.mz = t.pointee.pz + t.pointee.fz * d * 0.5
        } else { t.pointee.foeD = 999 }
        t.pointee.near = t.pointee.foeD < 22 && !t.pointee.routed
        t.pointee.calm = any > 42 && !t.pointee.moving ? t.pointee.calm + h : 0
        t.pointee.mode = t.pointee.routed ? .rout : touch ? .contact : t.pointee.moving ? .march : .hold
        t.pointee.shields = touch || tickAt - t.pointee.shotAt < 7 || t.pointee.job == .shield || (t.pointee.near && t.pointee.moving)
        let drill = Crowd.drill[t.pointee.people] * (0.45 + 0.55 * t.pointee.cohesion) * (t.pointee.officer >= 0 ? 1 : 0.5) * (t.pointee.standard >= 0 ? 1 : 0.7)
        let aim: Float = touch || t.pointee.routed ? 0 : t.pointee.near && t.pointee.moving ? drill * 0.35 : t.pointee.calm > 25 ? drill * 0.45 : drill
        t.pointee.form += max(-h * 0.45, min(h / 22, aim - t.pointee.form))
        let want: Float = touch ? atan2(t.pointee.fx, t.pointee.fz) : t.pointee.moving ? atan2(t.pointee.vx, t.pointee.vz) : t.pointee.foeD < 34 ? atan2(t.pointee.fx, t.pointee.fz) : t.pointee.facing
        t.pointee.shown = want
        var turn = Crowd.wrap(want - t.pointee.lay)
        if abs(turn) > 1.75 { t.pointee.lay = Crowd.wrap(t.pointee.lay + .pi); t.pointee.mirror = -t.pointee.mirror; turn = Crowd.wrap(want - t.pointee.lay) }
        t.pointee.lay = Crowd.wrap(t.pointee.lay + max(-0.25 * h, min(0.25 * h, turn)))
        if let minds {
            var o = Outlook()
            o.order = Order(rawValue: t.pointee.mode.rawValue) ?? .hold
            o.job = t.pointee.job; o.attacker = t.pointee.attacker; o.people = t.pointee.people; o.kind = t.pointee.kind; o.live = t.pointee.live
            o.wall = t.pointee.wall; o.inside = t.pointee.inside
            o.x = t.pointee.ax; o.z = t.pointee.az; o.heading = t.pointee.shown; o.vx = t.pointee.vx; o.vz = t.pointee.vz; o.spread = t.pointee.spread
            o.foe = foe; o.foeDistance = t.pointee.foeD
            if foe >= 0 { o.foeX = troops[foe].px; o.foeZ = troops[foe].pz }
            o.morale = t.pointee.morale; o.cohesion = t.pointee.cohesion; o.fatigue = t.pointee.fatigue; o.form = t.pointee.form
            o.officer = t.pointee.officer; o.standard = t.pointee.standard; o.drummer = t.pointee.drummer
            o.shotAt = t.pointee.shotAt; o.impactAt = t.pointee.impactAt; o.impactX = t.pointee.impactX; o.impactZ = t.pointee.impactZ
            o.routedAt = t.pointee.routedAt; o.ralliedAt = t.pointee.ralliedAt
            minds.company(c, o)
        }
        if tickAt >= t.pointee.probeAt {
            t.pointee.probeAt = tickAt + 0.5
            let dx = touch ? t.pointee.fx : sin(want), dz = touch ? t.pointee.fz : cos(want)
            let ox = touch ? t.pointee.mx : x, oz = touch ? t.pointee.mz : z
            if t.pointee.wall >= 0 {
                t.pointee.left = decks[t.pointee.wall].half
                t.pointee.right = t.pointee.left
            } else {
                t.pointee.left = clear(ox, oz, ox - dz * 8, oz + dx * 8, t.pointee.side, -1) * 8
                t.pointee.right = clear(ox, oz, ox + dz * 8, oz - dx * 8, t.pointee.side, -1) * 8
            }
            let wide = min(5.4 + (1 - Crowd.drill[t.pointee.people]) * 1.4, t.pointee.left + t.pointee.right - 0.6)
            let f = min(6, max(1, Int(wide / 0.95 + 0.4)))
            if f < t.pointee.files || f > t.pointee.files { t.pointee.files = f }
            t.pointee.rows = max(1, (t.pointee.plain + f - 1) / f)
            t.pointee.pitch = min(1.3, 34 / Float(t.pointee.rows))
            t.pointee.length = Float(t.pointee.rows) * t.pointee.pitch
            t.pointee.engineNear = false
            for e in 0..<engineCount where abs(engineX[e] - x) < 25 && abs(engineZ[e] - z) < 25 { t.pointee.engineNear = true }
            t.pointee.crowded = 1
            for o in 0..<troopCount where o != c && troops[o].on && troops[o].wall == t.pointee.wall && abs(troops[o].px - x) < 5 && abs(troops[o].pz - z) < 5 { t.pointee.crowded += 0.6 }
        }
    }

    private func onTrail(_ c: Int, _ back: Float) -> (x: Float, z: Float, dx: Float, dz: Float) {
        let t = troops + c, at = c * Crowd.trail
        let hx = trailX[at + t.pointee.trailHead], hz = trailZ[at + t.pointee.trailHead]
        if back <= 0 {
            let v = (t.pointee.vx * t.pointee.vx + t.pointee.vz * t.pointee.vz).squareRoot()
            var dx = sin(t.pointee.shown), dz = cos(t.pointee.shown)
            if v > 0.2 { dx = t.pointee.vx / v; dz = t.pointee.vz / v }
            return (t.pointee.ax - dx * back, t.pointee.az - dz * back, dx, dz)
        }
        let f = min(Float(t.pointee.trailN - 2), back * 2), k = Int(f), u = f - Float(k)
        func p(_ i: Int) -> (Float, Float) { let j = (t.pointee.trailHead - min(i, t.pointee.trailN - 1) + 2 * Crowd.trail) % Crowd.trail; return (trailX[at + j], trailZ[at + j]) }
        let a = p(k), b = p(k + 1), e = p(max(0, k - 2)), g = p(k + 4)
        let dx = e.0 - g.0, dz = e.1 - g.1, l = max(0.01, (dx * dx + dz * dz).squareRoot())
        _ = hx + hz
        return (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u, dx / l, dz / l)
    }

    private func blob(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> (Float, Float) {
        let k = Int(b.pointee.k), c = Int(b.pointee.company)
        var g = 0, left = k, size = 3 + (c * 5 + 2) % 4
        while left >= size { left -= size; g += 1; size = 2 + (g * 7 + c * 3) % 6 }
        let total = Float(max(80, t.pointee.plain)) / 4.4
        let r = min(1.05, ((Float(g) + 0.5) / total).squareRoot()), a = Float(g) * 2.39996 + Float(c)
        let spin = Float(left) * 6.2831 / Float(size) + Float(g), ring: Float = size > 2 ? 0.62 + 0.09 * Float(size) : 0.5
        let scale = (Float(t.pointee.plain) / 80).squareRoot()
        return (sin(a) * r * 4.9 * scale + sin(spin) * ring + b.pointee.su * 0.3, cos(a) * r * 5.8 * scale + cos(spin) * ring + b.pointee.sv * 0.3)
    }

    private func home(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        let c = Int(b.pointee.company), role = Role(rawValue: b.pointee.role) ?? .soldier
        let now = Float(tickAt), q = b.pointee
        var gx = t.pointee.ax, gz = t.pointee.az, vx: Float = 0, vz: Float = 0
        b.pointee.crew = false
        if t.pointee.inside >= 0, t.pointee.wall < 0 {
            let s = Site.buildings[t.pointee.inside], room = Int(s.width * s.depth * 1.5), a = Float(s.heading)
            var u: Float = 0, v: Float = 0
            if Int(q.k) < room {
                u = (q.sw - 0.5) * Float(s.width - 0.7)
                v = q.su * 0.5 * Float(s.depth - 0.7)
            } else {
                let k = q.drift
                u = sin(k) * (Float(s.width) / 2 + 1.5 + q.sw * 3)
                v = cos(k) * (Float(s.depth) / 2 + 1.5 + q.sw * 3)
            }
            b.pointee.gx = gx + u * cos(a) + v * sin(a)
            b.pointee.gz = gz - u * sin(a) + v * cos(a)
            b.pointee.gvx = 0
            b.pointee.gvz = 0
            return
        }
        let mode = q.mode
        if t.pointee.wall >= 0 {
            let d = decks[t.pointee.wall], a = (t.pointee.ax - d.x) * d.ux + (t.pointee.az - d.z) * d.uz, r = ends(t.pointee.wall, a)
            let half = min((r.1 - r.0) / 2, max(3, Float(t.pointee.plain) * 0.115 * (0.7 + 0.3 * t.pointee.crowded)))
            let mid = min(r.1 - half, max(r.0 + half, a + t.pointee.bx * d.ux + t.pointee.bz * d.uz))
            var s = mid + ((Float(q.k) + 0.5) / Float(max(1, t.pointee.plain)) * 2 - 1) * half + q.su * 0.5
            var o = t.pointee.kind == 1 ? (0.25 + 0.65 * q.sw) * d.half : q.sv * d.half * 0.9
            if t.pointee.contact {
                let f = t.pointee.fx * d.ux + t.pointee.fz * d.uz
                if abs(f) > 0.3 {
                    let m = (t.pointee.mx - d.x) * d.ux + (t.pointee.mz - d.z) * d.uz
                    s = m - (f > 0 ? 1 : -1) * (0.5 + 13 * pow(abs(q.su), 1.2) + (q.mood == .rest ? 3 : 0))
                }
                o = q.sv * d.half * 0.85
            }
            if role != .soldier { s = mid + Float(b.pointee.role) * 1.1 - 2; o = -d.half * 0.5 }
            s = min(r.1 - 0.2, max(r.0 + 0.2, s))
            b.pointee.gx = d.x + d.ux * s + d.nx * o
            b.pointee.gz = d.z + d.uz * s + d.nz * o
            b.pointee.gvx = 0
            b.pointee.gvz = 0
            return
        }
        switch mode {
        case .rout:
            let grow = min(1, 0.45 + (now - Float(t.pointee.routedAt)) / 9)
            let l = t.pointee.vx * t.pointee.vx + t.pointee.vz * t.pointee.vz > 0.05 ? atan2(t.pointee.vx, t.pointee.vz) : t.pointee.shown
            let along = (q.sw * 2 - 1) * 15 * grow + sin(now * 0.13 + q.drift) * 2, side = q.sv * abs(q.sv).squareRoot() * 16 * grow + sin(now * 0.19 + q.drift * 3) * 2
            gx += sin(l) * along + cos(l) * side
            gz += cos(l) * along - sin(l) * side
            vx = t.pointee.vx
            vz = t.pointee.vz
        case .contact:
            let wide = min(8.5, max(1.2, min(t.pointee.left, t.pointee.right) + 0.2 * abs(t.pointee.left - t.pointee.right)))
            let deep = min(13, max(4, Float(t.pointee.plain) / (1.7 * wide)))
            var g = Int(q.k), size = 3 + (c * 5) % 3, n = 0
            while g >= size { g -= size; n += 1; size = 3 + (n * 5 + c) % 5 }
            func dice(_ k: Int) -> Float { let v = sin(Float(k) * 12.9898 + Float(c) * 4.1) * 43758.547; return v - v.rounded(.down) }
            let surge = sin(now * (0.16 + 0.1 * dice(n + 40)) + Float(n) * 2.1) * 1.5
            var l = (dice(n) * 2 - 1) * wide + q.su * 1.1 + sin(now * 0.07 + Float(n)) * 1.2
            var d = 0.5 + deep * pow(dice(n + 90), 1.15) + (0.5 - q.bold) * 3 + q.sv * 0.8 + surge
            if t.pointee.kind == 1 { d += 1.5 }
            if q.mood == .rest { d += 4.5 }
            if q.mood == .hurt { d += 7 }
            if role == .officer { d = 2.6 + sin(now * 0.1) * 1.5; l = sin(now * 0.05 + Float(c)) * 3 }
            if role == .standard { d = 3.6 + sin(now * 0.1) * 1.5; l = sin(now * 0.05 + Float(c)) * 3 + 1 }
            if role == .drummer { d = deep * 0.8 + 1.5; l = sin(now * 0.05 + Float(c)) * 3 - 1.5 }
            let wx = t.pointee.mx - t.pointee.fz * l, wz = t.pointee.mz + t.pointee.fx * l
            let along = wx * abs(t.pointee.fz) + wz * abs(t.pointee.fx)
            var ragged = sin(along * 0.55 + now * 0.09) * 1.3
            ragged += sin(along * 1.25 - now * 0.14) * 0.8
            ragged *= t.pointee.attacker ? 1 : -1
            d = max(0.2, d) - ragged
            gx = wx - t.pointee.fx * d + t.pointee.bx
            gz = wz - t.pointee.fz * d + t.pointee.bz
        case .march, .hold:
            if work(b, t) { return }
            let marching = mode == .march
            if marching {
                var back: Float, side: Float
                let front = t.pointee.length * 0.45
                if role == .soldier {
                    let f = t.pointee.files, row = Int(q.k) / f, file = Int(q.k) % f, wide: Float = t.pointee.near ? 1.35 : 1
                    let loose = 1.25 - 0.6 * t.pointee.form
                    back = Float(row) * t.pointee.pitch - front + q.su * 1.3 * loose + sin(now * (0.09 + 0.05 * q.sw) + q.drift) * 1.4 * loose
                    back += sin(back * 0.32 + now * 0.11 + Float(c)) * 1.2
                    side = (Float(file) - Float(f - 1) / 2) * 0.95 * wide + q.sv * 0.55 * loose + sin(now * (0.13 + 0.08 * q.sw) + q.drift * 2) * 0.5
                    if q.sw > 0.93 { back += 3 + (q.sw - 0.93) * 110 }
                    if t.pointee.near { back -= (q.bold - 0.5) * 7 }
                } else {
                    back = -front - (role == .officer ? 2.2 : role == .standard ? 1.5 : 1.0) + sin(now * 0.12 + q.drift) * 0.5
                    side = role == .officer ? 0.1 : role == .standard ? 0.9 : -1.1
                }
                let p = onTrail(c, back)
                let e = clear(p.x, p.z, p.x - p.dz * side, p.z + p.dx * side, t.pointee.side, -1)
                side *= e < 1 ? max(0, e - 0.12) : 1
                gx = p.x - p.dz * side
                gz = p.z + p.dx * side
                let v = (t.pointee.vx * t.pointee.vx + t.pointee.vz * t.pointee.vz).squareRoot()
                vx = p.dx * v
                vz = p.dz * v
                gx += t.pointee.bx * 0.7
                gz += t.pointee.bz * 0.7
            } else {
                var u: Float, v: Float
                let front = Float((t.pointee.plain + 8) / 9) * 0.6
                if role != .soldier {
                    v = t.pointee.calm > 30 ? 0.4 : front + (role == .officer ? 1.9 : 1.1)
                    u = role == .officer ? 0 : role == .standard ? 0.95 : -1.3
                    v *= t.pointee.mirror
                    u *= t.pointee.mirror
                } else if t.pointee.form * 1.2 > 0.12 + q.sw * 0.75 {
                    let f = 9, row = Int(q.k) / f, file = Int(q.k) % f
                    u = (Float(file) - 4) * 0.98 + q.su * 0.24
                    v = front - Float(row) * 1.2 + q.sv * 0.3
                    let loose = 1.15 - t.pointee.form
                    u += (sin(Float(row) * 1.9 + Float(c) * 2.3) * 0.7 + q.su * 0.6) * loose
                    v += (sin(Float(file) * 1.1 + Float(c) * 3.1) * 0.8 + sin(q.drift) * 0.6) * loose
                    u *= t.pointee.mirror
                    v *= t.pointee.mirror
                    b.pointee.formed = true
                } else {
                    (u, v) = blob(b, t)
                    b.pointee.formed = false
                }
                if t.pointee.kind == 1, tickAt < t.pointee.engaged { u *= 1.45; v = v * 0.7 }
                if t.pointee.near, role == .soldier { v += (q.bold - 0.5) * 3 * t.pointee.mirror }
                let s = sin(t.pointee.lay), k = cos(t.pointee.lay)
                gx += k * u + s * v + t.pointee.bx
                gz += -s * u + k * v + t.pointee.bz
            }
        }
        b.pointee.gx = gx
        b.pointee.gz = gz
        b.pointee.gvx = vx
        b.pointee.gvz = vz
        rein(b, t)
    }

    private func rein(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        let g = gap(b.pointee.gx, b.pointee.gz, t.pointee.side)
        if g.d < 0.25 || b.pointee.mode == .hold || b.pointee.mode == .contact {
            let e = clear(t.pointee.ax, t.pointee.az, b.pointee.gx, b.pointee.gz, t.pointee.side, -1)
            if e < 1 {
                let f = max(0, e - 0.06) * (0.55 + 0.45 * b.pointee.sw)
                b.pointee.gx = t.pointee.ax + (b.pointee.gx - t.pointee.ax) * f
                b.pointee.gz = t.pointee.az + (b.pointee.gz - t.pointee.az) * f
            }
        }
    }

    private func work(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> Bool {
        guard b.pointee.role == 0, !t.pointee.moving else { return false }
        let k = Int(b.pointee.k)
        guard t.pointee.job == .ram, k < 26 else {
            if [.sap, .repair, .demolish, .loophole, .dig, .burn, .shield].contains(t.pointee.job) { b.pointee.crew = b.pointee.sw < 0.55 }
            return false
        }
        var best = -1, far: Float = 14
        for g in Site.gates {
            let dx = Float(g.at.x) - t.pointee.px, dz = Float(g.at.z) - t.pointee.pz, d = (dx * dx + dz * dz).squareRoot()
            if d < far { far = d; best = g.id }
        }
        guard best >= 0 else { return false }
        let g = Site.gates[best], d = decks[Siege.gateWall[best]], flip: Float = (t.pointee.px - Float(g.at.x)) * d.nx + (t.pointee.pz - Float(g.at.z)) * d.nz > 0 ? 1 : -1
        let out = d.thick / 2 + 1.6 + Float(k / 2) * 0.82, side: Float = (k % 2 == 0 ? 1 : -1) * 0.95
        b.pointee.gx = Float(g.at.x) + d.nx * out * flip + d.ux * side
        b.pointee.gz = Float(g.at.z) + d.nz * out * flip + d.uz * side
        b.pointee.gvx = 0
        b.pointee.gvz = 0
        b.pointee.crew = true
        return true
    }
}

extension Crowd {
    private func plan() {
        guard troopCount > 0 else { return }
        var pick = -1, age = -1.0
        for k in 0..<troopCount {
            let c = (fieldTurn + k) % troopCount, t = troops + c
            guard t.pointee.needField, t.pointee.live > 0 else { continue }
            let old = tickAt - t.pointee.fieldAt + (t.pointee.fieldTopology != topology ? 5 : 0)
            if old > 0.9, old > age { age = old; pick = c }
        }
        guard pick >= 0 else { return }
        fieldTurn = pick + 1
        flood(pick)
    }

    private func flood(_ c: Int) {
        let t = troops + c, w = Crowd.window, f = field + c * w * w, side = t.pointee.side
        t.pointee.fieldAt = tickAt
        t.pointee.fieldTopology = topology
        t.pointee.needField = false
        var wide = false
        for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive && bodies[s].blind {
            if abs(bodies[s].x - t.pointee.ax) > 56 || abs(bodies[s].z - t.pointee.az) > 56 { wide = true }
        }
        let scale = wide ? 2 : 1, sub = scale * 2
        t.pointee.fieldScale = Float(scale)
        t.pointee.fox = Int((t.pointee.ax - Crowd.west) / Float(scale)) - w / 2
        t.pointee.foz = Int((t.pointee.az - Crowd.north) / Float(scale)) - w / 2
        for i in 0..<w * w { f[i] = Crowd.far }
        for i in 0..<32 { bucketN[i] = 0 }
        let o = open + side * 256
        let need = scale == 1 ? 2 : 6
        for z in 0..<w {
            let pz = (z + t.pointee.foz) * sub
            for x in 0..<w {
                let px = (x + t.pointee.fox) * sub
                guard px >= 0, pz >= 0, px + sub <= Crowd.cols, pz + sub <= Crowd.rows else { price[z * w + x] = 0; continue }
                var n = 0, edge = false, shut = false
                for a in 0..<sub {
                    let row = code + ((pz + a) * Crowd.cols + px)
                    for b in 0..<sub {
                        let v = row[b]
                        if o[Int(v)] { n += 1 } else if side == 1, v >= Crowd.gate, v < Crowd.section { n += 1; shut = true } else { edge = true }
                    }
                }
                price[z * w + x] = n < need ? 0 : 1 + (edge ? 3 : 0) + (shut ? 8 : 0)
            }
        }
        func seed(_ x: Float, _ z: Float) {
            let a = Int((x - Crowd.west) / Float(scale)) - t.pointee.fox, b = Int((z - Crowd.north) / Float(scale)) - t.pointee.foz
            for q in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] {
                let i = (b + q.1) * w + a + q.0
                guard a + q.0 >= 0, a + q.0 < w, b + q.1 >= 0, b + q.1 < w, price[i] > 0, f[i] != 0 else { continue }
                f[i] = 0
                bucket[Int(bucketN[0])] = UInt16(i)
                bucketN[0] += 1
            }
        }
        if t.pointee.wall >= 0 {
            for i in 0..<linkCount where links[i].on && links[i].wall == t.pointee.wall && (!links[i].ladder || side == 0) { seed(links[i].fx, links[i].fz) }
        } else { seed(t.pointee.ax, t.pointee.az) }
        var level = 0, idle = 0
        while idle < 32 {
            let q = level & 31
            if bucketN[q] == 0 { level += 1; idle += 1; continue }
            idle = 0
            var k = 0
            while k < Int(bucketN[q]) {
                let i = Int(bucket[q * Crowd.bucketRoom + k])
                k += 1
                if Int(f[i]) != level { continue }
                let x = i % w, z = i / w
                for dz in -1...1 {
                    for dx in -1...1 where dx != 0 || dz != 0 {
                        let nx = x + dx, nz = z + dz
                        guard nx >= 0, nz >= 0, nx < w, nz < w else { continue }
                        let j = nz * w + nx, p = Int(price[j])
                        if p == 0 { continue }
                        let slant = dx != 0 && dz != 0
                        if slant, price[z * w + nx] == 0 || price[nz * w + x] == 0 { continue }
                        let v = level + (slant ? 7 : 5) + p - 1
                        if v < Int(f[j]), v < 65000 {
                            f[j] = UInt16(v)
                            let b = v & 31
                            if Int(bucketN[b]) < Crowd.bucketRoom { bucket[b * Crowd.bucketRoom + Int(bucketN[b])] = UInt16(j); bucketN[b] += 1 }
                        }
                    }
                }
            }
            bucketN[q] = 0
            level += 1
        }
        t.pointee.hasField = true
    }

    private func follow(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> Bool? {
        t.pointee.needField = true
        guard t.pointee.hasField else { return nil }
        let w = Crowd.window, s = t.pointee.fieldScale, f = field + Int(b.pointee.company) * w * w
        var x = Int((b.pointee.x - Crowd.west) / s) - t.pointee.fox, z = Int((b.pointee.z - Crowd.north) / s) - t.pointee.foz
        guard x > 0, z > 0, x < w - 1, z < w - 1 else { return nil }
        var v = f[z * w + x]
        if v == Crowd.far {
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where f[(z + dz) * w + x + dx] < v { v = f[(z + dz) * w + x + dx]; x += dx; z += dz; break }
            if v == Crowd.far { return false }
        }
        var found = false
        for n in 0..<(s > 1 ? 4 : 7) {
            var bx = x, bz = z, best = v
            for dz in -1...1 {
                for dx in -1...1 where (dx != 0 || dz != 0) && x + dx >= 0 && z + dz >= 0 && x + dx < w && z + dz < w {
                    let q = f[(z + dz) * w + x + dx]
                    if q < best { best = q; bx = x + dx; bz = z + dz }
                }
            }
            if best == v { break }
            x = bx
            z = bz
            v = best
            let wx = (Float(x + t.pointee.fox) + 0.5) * s + Crowd.west, wz = (Float(z + t.pointee.foz) + 0.5) * s + Crowd.north
            if n > 0, clear(b.pointee.x, b.pointee.z, wx, wz, t.pointee.side, -1) < 1 {
                if t.pointee.side == 1 { knock(b, wx, wz) }
                break
            }
            b.pointee.wx = wx
            b.pointee.wz = wz
            found = true
        }
        if found {
            let dx = b.pointee.wx - b.pointee.x, dz = b.pointee.wz - b.pointee.z, l = max(0.1, (dx * dx + dz * dz).squareRoot())
            let ox = b.pointee.wx - dz / l * b.pointee.sv * 1.6, oz = b.pointee.wz + dx / l * b.pointee.sv * 1.6
            if gap(ox, oz, t.pointee.side).d > 0.1 { b.pointee.wx = ox; b.pointee.wz = oz }
        }
        return true
    }

    private func knock(_ b: UnsafeMutablePointer<Body>, _ x: Float, _ z: Float) {
        for g in Site.gates.indices where !open[Int(Crowd.gate) + g] {
            let dx = Float(Site.gates[g].at.x) - b.pointee.x, dz = Float(Site.gates[g].at.z) - b.pointee.z
            if dx * dx + dz * dz < 36 { ajarUntil[g] = max(ajarUntil[g], tickAt + 2.5) }
        }
    }

    private func think(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ slot: Int) {
        let here = cell(b.pointee.x, b.pointee.z)
        b.pointee.indoors = b.pointee.layer < 0 && here >= Crowd.building
        b.pointee.want = -1
        b.pointee.blind = false
        home(b, t)
        let layer = Int(b.pointee.layer), to = t.pointee.wall
        var other = layer != to
        if layer >= 0, layer == to, anyBroken {
            let d = decks[layer], a = (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz, k = (t.pointee.ax - d.x) * d.ux + (t.pointee.az - d.z) * d.uz
            other = ends(layer, a) != ends(layer, k)
        }
        if other { route(b, t); return }
        b.pointee.wx = b.pointee.gx
        b.pointee.wz = b.pointee.gz
        if layer >= 0 { return }
        let inside = b.pointee.indoors ? Int(here - Crowd.building) : t.pointee.inside
        if clear(b.pointee.x, b.pointee.z, b.pointee.gx, b.pointee.gz, t.pointee.side, inside) < 1 {
            b.pointee.blind = true
            if follow(b, t) == false { climbOver(b, t) }
        }
    }

    private func climbOver(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        var wall = -1, near = 2.0
        let from = Site.Spot(Double(b.pointee.x), Double(b.pointee.z)), to = Site.Spot(Double(t.pointee.ax), Double(t.pointee.az))
        for w in Site.walls {
            if let k = Siege.crossing(from, to, w.from, w.to), k < near { near = k; wall = w.id }
        }
        if wall >= 0 { scale(b, t, wall) }
    }

    private func route(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        let layer = Int(b.pointee.layer)
        if layer < 0 { scale(b, t, t.pointee.wall); return }
        let d = decks[layer], a = (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz, mine = ends(layer, a)
        var out = (t.pointee.ax - d.x) * d.nx + (t.pointee.az - d.z) * d.nz > 0
        if t.pointee.wall >= 0 { out = false }
        var best = -1, score: Float = 60
        for i in 0..<linkCount where links[i].on && links[i].wall == layer && links[i].ladder == out {
            let k = (links[i].tx - d.x) * d.ux + (links[i].tz - d.z) * d.uz
            guard k >= mine.0 - 0.5, k <= mine.1 + 0.5 else { continue }
            let home = (t.pointee.ax - d.x) * d.ux + (t.pointee.az - d.z) * d.uz
            let v = abs(k - a) + abs(k - home) * 0.3 + Float(linkWait[i]) * 0.35 + b.pointee.sw * 4 * Float(i % 3)
            if v < score { score = v; best = i }
        }
        if best >= 0 {
            b.pointee.want = Int16(best)
            queue(b, links[best].tx, links[best].tz, Int(linkWait[best]), t)
            let k = min(mine.1 - 0.2, max(mine.0 + 0.2, (b.pointee.wx - d.x) * d.ux + (b.pointee.wz - d.z) * d.uz)), c = min(d.half, max(-d.half, (b.pointee.wx - d.x) * d.nx + (b.pointee.wz - d.z) * d.nz))
            b.pointee.wx = d.x + d.ux * k + d.nx * c
            b.pointee.wz = d.z + d.uz * k + d.nz * c
        } else {
            let k = min(mine.1 - 1, max(mine.0 + 1, a + b.pointee.su * 3)), sign: Float = out ? 1 : -1
            b.pointee.want = out ? -2 : -3
            b.pointee.wx = d.x + d.ux * k + d.nx * sign * d.half
            b.pointee.wz = d.z + d.uz * k + d.nz * sign * d.half
        }
        b.pointee.gx = b.pointee.wx
        b.pointee.gz = b.pointee.wz
        b.pointee.gvx = 0
        b.pointee.gvz = 0
    }

    private func scale(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ wall: Int) {
        let d = decks[wall], out = (b.pointee.x - d.x) * d.nx + (b.pointee.z - d.z) * d.nz > 0
        let k = (t.pointee.ax - d.x) * d.ux + (t.pointee.az - d.z) * d.uz, a = (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz
        let part = ends(wall, k)
        var best = -1, score: Float = 70
        for i in 0..<linkCount where links[i].on && links[i].wall == wall && links[i].ladder == out {
            let at = (links[i].tx - d.x) * d.ux + (links[i].tz - d.z) * d.uz
            if t.pointee.wall == wall, at < part.0 - 0.5 || at > part.1 + 0.5 { continue }
            let dx = links[i].fx - b.pointee.x, dz = links[i].fz - b.pointee.z
            let v = (dx * dx + dz * dz).squareRoot() + abs(at - k) * 0.4 + Float(linkWait[i]) * 0.3 + b.pointee.sw * 3 * Float(i % 3)
            if v < score { score = v; best = i }
        }
        b.pointee.gvx = 0
        b.pointee.gvz = 0
        if best >= 0 {
            b.pointee.want = Int16(best)
            queue(b, links[best].fx, links[best].fz, Int(linkWait[best]), t)
        } else {
            b.pointee.want = out ? -2 : -3
            var s = min(part.1 - 1, max(part.0 + 1, a + (k - a) * 0.6 + b.pointee.su * 5))
            for g in Site.gates where Siege.gateWall[g.id] == wall {
                let m = (Float(g.at.x) - d.x) * d.ux + (Float(g.at.z) - d.z) * d.uz, half = Float(g.width) / 2 + 0.8
                if abs(s - m) < half { s = m + (s < m ? -half : half) }
            }
            let o = d.thick / 2 + 0.75
            b.pointee.wx = d.x + d.ux * s + d.nx * (out ? o : -o)
            b.pointee.wz = d.z + d.uz * s + d.nz * (out ? o : -o)
        }
        b.pointee.gx = b.pointee.wx
        b.pointee.gz = b.pointee.wz
        if clear(b.pointee.x, b.pointee.z, b.pointee.wx, b.pointee.wz, t.pointee.side, -1) < 0.9 {
            b.pointee.blind = true
            let gx = b.pointee.wx, gz = b.pointee.wz
            if t.pointee.wall < 0 || follow(b, t) != true { b.pointee.wx = gx; b.pointee.wz = gz }
        }
    }

    private func queue(_ b: UnsafeMutablePointer<Body>, _ x: Float, _ z: Float, _ waiting: Int, _ t: UnsafeMutablePointer<Troop>) {
        let dx = b.pointee.x - x, dz = b.pointee.z - z, l = max(0.05, (dx * dx + dz * dz).squareRoot())
        let r = max(0, Float(max(0, waiting - 3)).squareRoot() * 0.75 * b.pointee.sw.squareRoot() - 0.2), k = min(1, r / l)
        b.pointee.wx = x + dx * k
        b.pointee.wz = z + dz * k
        if b.pointee.layer < 0, gap(b.pointee.wx, b.pointee.wz, t.pointee.side).d < 0.1 { b.pointee.wx = x; b.pointee.wz = z }
    }

    private func enter(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        let v = b.pointee.vx * b.pointee.vx + b.pointee.vz * b.pointee.vz
        guard b.pointee.want != -1, v < 1, !b.pointee.air else { return }
        let rising = b.pointee.layer < 0
        if b.pointee.want < -1 {
            let dx = b.pointee.wx - b.pointee.x, dz = b.pointee.wz - b.pointee.z
            guard dx * dx + dz * dz < 0.2 else { return }
            var busy = false
            near(b.pointee.x, b.pointee.z, 1) { k in
                let j = Int(mates[k].slot)
                if j != slot, bodies[j].climbing, abs(bodies[j].x - b.pointee.x) + abs(bodies[j].z - b.pointee.z) < 1.1 { busy = true }
            }
            guard !busy else { return }
            let wall = rising ? nearestWall(b) : Int(b.pointee.layer), d = decks[wall], sign: Float = b.pointee.want == -2 ? 1 : -1
            let a = (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz, o = (d.thick / 2 + 0.75) * sign, top = (d.thick / 2 + 0.05) * sign
            b.pointee.fx0 = d.x + d.ux * a + d.nx * o
            b.pointee.fz0 = d.z + d.uz * a + d.nz * o
            b.pointee.fy0 = height(b.pointee.fx0, b.pointee.fz0)
            b.pointee.fx1 = d.x + d.ux * a + d.nx * top
            b.pointee.fz1 = d.z + d.uz * a + d.nz * top
            b.pointee.fy1 = deckHeight(wall, a)
            b.pointee.goal = Int16(wall)
            board(b, rising)
            b.pointee.lane = -1
            return
        }
        let l = links[Int(b.pointee.want)]
        let x = rising ? l.fx : l.tx, z = rising ? l.fz : l.tz, dx = x - b.pointee.x, dz = z - b.pointee.z
        let reach: Float = rising ? 1.1 : 2.3
        guard dx * dx + dz * dz < reach * reach else { return }
        var pick = -1, best: Float = 99
        for k in 0..<l.lanes {
            if !l.ladder, l.lanes > 1, (k * 2 < l.lanes) != rising { continue }
            let lane = l.first + k, n = Int(laneN[lane])
            if n > 0, laneUp[lane] != rising { continue }
            if n >= Crowd.laneRoom { continue }
            var ok = true
            for i in 0..<n {
                let j = bodies + Int(occupants[lane * Crowd.laneRoom + i])
                if (rising ? j.pointee.lt : l.length - j.pointee.lt) < 1.15 { ok = false }
            }
            guard ok else { continue }
            let s = Float(k) - Float(l.lanes - 1) / 2, ex = x + l.sx * s - b.pointee.x, ez = z + l.sz * s - b.pointee.z, v = ex * ex + ez * ez
            if v < best { best = v; pick = k }
        }
        guard pick >= 0 else { return }
        let s = Float(pick) - Float(l.lanes - 1) / 2, lane = l.first + pick
        b.pointee.fx0 = l.fx + l.sx * s
        b.pointee.fz0 = l.fz + l.sz * s
        b.pointee.fy0 = height(b.pointee.fx0, b.pointee.fz0)
        b.pointee.fx1 = l.tx + l.sx * s
        b.pointee.fz1 = l.tz + l.sz * s
        b.pointee.fy1 = l.ty
        b.pointee.goal = Int16(l.wall)
        board(b, rising)
        b.pointee.lane = Int16(lane)
        laneUp[lane] = rising
        occupants[lane * Crowd.laneRoom + Int(laneN[lane])] = Int32(slot)
        laneN[lane] += 1
    }

    private func board(_ b: UnsafeMutablePointer<Body>, _ rising: Bool) {
        let dx = b.pointee.fx1 - b.pointee.fx0, dy = b.pointee.fy1 - b.pointee.fy0, dz = b.pointee.fz1 - b.pointee.fz0
        b.pointee.long = max(1, (dx * dx + dy * dy + dz * dz).squareRoot())
        b.pointee.climbing = true
        b.pointee.up = rising
        b.pointee.lt = rising ? 0 : b.pointee.long
        b.pointee.ltP = b.pointee.lt
        b.pointee.lv = 0
        b.pointee.lvP = 0
        b.pointee.lift = b.pointee.y - (rising ? b.pointee.fy0 : b.pointee.fy1)
        b.pointee.opp = -1
        b.pointee.want = -1
        act(b, .climb, 1.3)
    }

    private func nearestWall(_ b: UnsafeMutablePointer<Body>) -> Int {
        var best = 0, far: Float = 1e9
        for w in Site.walls {
            let d = decks[w.id], a = min(d.length, max(0, (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz)), dx = d.x + d.ux * a - b.pointee.x, dz = d.z + d.uz * a - b.pointee.z
            if dx * dx + dz * dz < far { far = dx * dx + dz * dz; best = w.id }
        }
        return best
    }

    private func climb(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ h: Float) {
        let lane = Int(b.pointee.lane), run = (b.pointee.fx1 - b.pointee.fx0) * (b.pointee.fx1 - b.pointee.fx0) + (b.pointee.fz1 - b.pointee.fz0) * (b.pointee.fz1 - b.pointee.fz0)
        let ladder = run < b.pointee.long * b.pointee.long * 0.3
        let waiting = ladder && t.pointee.wall < 0 && t.pointee.job == .scale && !t.pointee.routed
        if ladder, lane >= 0 {
            if b.pointee.up, t.pointee.wall < 0, !waiting, b.pointee.lt < b.pointee.long * 0.8 { laneUp[lane] = false }
            b.pointee.up = laneUp[lane]
        }
        var speed: Float = (ladder ? 0.62 * Crowd.ascent[t.pointee.people] : 0.95) * b.pointee.pace * (1 - 0.3 * t.pointee.fatigue)
        let left = b.pointee.up ? b.pointee.long - (waiting ? 1.3 : 0) - b.pointee.lt : b.pointee.lt
        speed = min(speed, max(0, left * 1.6) + (waiting ? 0 : 0.22))
        if lane >= 0 {
            for i in 0..<Int(laneN[lane]) {
                let j = Int(occupants[lane * Crowd.laneRoom + i])
                if j == slot { continue }
                let ahead = (bodies[j].lt - b.pointee.lt) * (b.pointee.up ? 1 : -1)
                if ahead > 0 || (ahead == 0 && j < slot) { speed = min(speed, max(0, (ahead - 1.0) * 1.4)) }
            }
        }
        if left < 0.9, !waiting {
            var busy = 0
            let ex = b.pointee.up ? b.pointee.fx1 : b.pointee.fx0, ez = b.pointee.up ? b.pointee.fz1 : b.pointee.fz0, ey = b.pointee.up ? b.pointee.fy1 : b.pointee.fy0
            near(ex, ez, 0.6) { k in
                let j = Int(mates[k].slot), dx = mates[k].x - ex, dz = mates[k].z - ez
                if j != slot, !bodies[j].climbing, abs(mates[k].y - ey) < 1.2, dx * dx + dz * dz < 0.3 { busy += 1 }
            }
            if busy > 0 { speed = min(speed, max(0, (left - 0.35) * 1.2)) }
        }
        let aim = b.pointee.up ? speed : -speed
        b.pointee.lv += max(-1.8 * h, min(1.8 * h, aim - b.pointee.lv))
        b.pointee.lt += (b.pointee.lv + b.pointee.lvP) * 0.5 * h
        b.pointee.lt = min(b.pointee.long, max(0, b.pointee.lt))
        let f = b.pointee.lt / b.pointee.long
        let x = b.pointee.fx0 + (b.pointee.fx1 - b.pointee.fx0) * f, z = b.pointee.fz0 + (b.pointee.fz1 - b.pointee.fz0) * f, k = b.pointee.lv / b.pointee.long
        ox[slot] = (b.pointee.fx1 - b.pointee.fx0) * k + (x - b.pointee.x) * 3
        oz[slot] = (b.pointee.fz1 - b.pointee.fz0) * k + (z - b.pointee.z) * 3
        b.pointee.lift *= max(0, 1 - 3 * h)
        b.pointee.y = b.pointee.fy0 + (b.pointee.fy1 - b.pointee.fy0) * f + b.pointee.lift
        let done = b.pointee.up ? b.pointee.lt >= b.pointee.long - 0.02 && !waiting : b.pointee.lt <= 0.02
        if done {
            leaveLane(slot)
            b.pointee.climbing = false
            b.pointee.layer = b.pointee.up ? b.pointee.goal : -1
            b.pointee.lift = b.pointee.y - support(b, b.pointee.x, b.pointee.z)
            b.pointee.think = 0
            act(b, .walk, 1)
        }
    }

    @inline(__always) private func act(_ b: UnsafeMutablePointer<Body>, _ a: Action, _ d: Float) {
        b.pointee.action = a.rawValue
        b.pointee.actT = 0
        b.pointee.actD = d
    }

    @inline(__always) private func busy(_ b: UnsafeMutablePointer<Body>) -> Bool {
        (Action(rawValue: b.pointee.action) ?? .stand).once && b.pointee.actT < b.pointee.actD
    }

    @inline(__always) private func pose(_ b: UnsafeMutablePointer<Body>, _ a: Action, _ d: Float) {
        if b.pointee.action == a.rawValue { return }
        if b.pointee.actT < 0.35, !(Action(rawValue: b.pointee.action) ?? .stand).once { return }
        act(b, a, d)
    }

    private func losses(_ c: Int) {
        let t = troops + c
        let owed = t.pointee.live - t.pointee.strengthTo
        if owed <= 0 {
            t.pointee.pendSince = -1
            if owed < 0, tickAt >= t.pointee.riseAt { rise(c) }
            return
        }
        if t.pointee.pendSince < 0 {
            t.pointee.pendSince = tickAt
            t.pointee.killAt = max(tickAt, t.pointee.impactAt > tickAt - 1 ? tickAt : tickAt + (t.pointee.contact ? 0.4 : 0.15))
        }
        while tickAt >= t.pointee.killAt, t.pointee.live > t.pointee.strengthTo {
            let v = victim(c)
            if v < 0 { break }
            slay(v, -1)
            t.pointee.killAt += min(0.25, 0.9 / Double(max(1, t.pointee.live - t.pointee.strengthTo)))
        }
    }

    private func rise(_ c: Int) {
        let t = troops + c
        t.pointee.riseAt = tickAt + 0.5
        guard t.pointee.wall < 0, t.pointee.inside < 0 else { return }
        for k in 0..<12 {
            let a = Float(k) * 2.4 + Float(nextId), r = 3 + Float(k) * 0.35
            let x = t.pointee.cx + sin(a) * r, z = t.pointee.cz + cos(a) * r
            guard gap(x, z, t.pointee.side).d > 0.4, clear(t.pointee.ax, t.pointee.az, x, z, t.pointee.side, -1) >= 1 else { continue }
            var busy = false
            near(x, z, 0.75) { k in if (mates[k].x - x) * (mates[k].x - x) + (mates[k].z - z) * (mates[k].z - z) < 0.55 { busy = true } }
            if busy { continue }
            guard let s = born(c, x, z, a) else { return }
            settle(bodies + s)
            bodies[s].fresh = 2.6
            act(bodies + s, .rise, 2.6)
            t.pointee.dirty = true
            return
        }
    }

    private func victim(_ c: Int) -> Int {
        let t = troops + c
        let stone = tickAt - t.pointee.impactAt < 2.5 && tickAt >= t.pointee.impactAt - 0.1
        let arrow = !stone && tickAt - t.pointee.shotAt < 3.5 && (!t.pointee.contact || tickAt - t.pointee.shotAt < 1.8)
        var best = -1, score = -Float.infinity
        for s in c * Crowd.perCompany..<(c + 1) * Crowd.perCompany where bodies[s].alive {
            let b = bodies + s
            var v = roll(b) * 1.2 - (b.pointee.role > 0 ? 1.6 : 0) - (b.pointee.climbing ? 1 : 0)
            if stone {
                let dx = b.pointee.x - t.pointee.impactX, dz = b.pointee.z - t.pointee.impactZ
                v -= (dx * dx + dz * dz).squareRoot() * 1.2
            } else {
                v += b.pointee.danger * 2 + Float(b.pointee.foes) * 1.3 + (1 - b.pointee.stamina) * 0.5
                if t.pointee.foe >= 0 {
                    let along = (b.pointee.x - t.pointee.cx) * t.pointee.fx + (b.pointee.z - t.pointee.cz) * t.pointee.fz
                    v += along * (arrow ? 0.08 : 0.3)
                }
                if arrow { v += roll(b) * 3 }
            }
            if v > score { score = v; best = s }
        }
        return best
    }

    private func slay(_ v: Int, _ by: Int) {
        let b = bodies + v, t = troops + Int(b.pointee.company)
        var dx = sin(b.pointee.h + .pi), dz = cos(b.pointee.h + .pi), other: UInt32 = 0, cause = Cause.other, force: Float = 0.6, by = by
        if by < 0 {
            var far: Float = 2.6
            near(b.pointee.x, b.pointee.z, 2.6) { k in
                let j = Int(mates[k].slot)
                if bodies[j].alive, troops[Int(bodies[j].company)].attacker != t.pointee.attacker, abs(bodies[j].y - b.pointee.y) < 1.3 {
                    let ex = bodies[j].x - b.pointee.x, ez = bodies[j].z - b.pointee.z, d = (ex * ex + ez * ez).squareRoot() - (bodies[j].opp == Int32(v) ? 1 : 0)
                    if d < far { far = d; by = j }
                }
            }
        }
        if tickAt - t.pointee.impactAt < 2.5, tickAt >= t.pointee.impactAt - 0.1 {
            dx = b.pointee.x - t.pointee.impactX
            dz = b.pointee.z - t.pointee.impactZ
            cause = .stone
            force = 1
        } else if by >= 0 {
            dx = b.pointee.x - bodies[by].x
            dz = b.pointee.z - bodies[by].z
            other = bodies[by].id
            cause = .blade
            force = 0.8
        } else if tickAt - t.pointee.shotAt < 3.5, t.pointee.shotFrom >= 0 {
            dx = b.pointee.x - troops[t.pointee.shotFrom].px
            dz = b.pointee.z - troops[t.pointee.shotFrom].pz
            cause = .arrow
            force = 0.5
        }
        emit(.fall, b, dx, dz, force, other: other, cause: cause)
        if b.pointee.role == Role.standard.rawValue || b.pointee.role == Role.officer.rawValue { t.pointee.fallX = b.pointee.x; t.pointee.fallZ = b.pointee.z }
        t.pointee.kills += 1
        near(b.pointee.x, b.pointee.z, 2.4) { k in
            let j = Int(mates[k].slot)
            if j != v, bodies[j].alive, bodies[j].company == b.pointee.company { bodies[j].lookTo = max(-1.1, min(1.1, Crowd.wrap(atan2(b.pointee.x - bodies[j].x, b.pointee.z - bodies[j].z) - bodies[j].h))) }
        }
        drop(v)
    }

    private func voices(_ c: Int, _ h: Float) {
        let t = troops + c
        if t.pointee.drummer >= 0, bodies[Int(t.pointee.drummer)].alive {
            let b = bodies + Int(t.pointee.drummer)
            let gathering = tickAt - t.pointee.ralliedAt < 30
            if (t.pointee.mode == .march || t.pointee.mode == .contact || gathering), b.pointee.mode != .rout, !b.pointee.climbing, t.pointee.people != 4 || t.pointee.mode != .hold {
                if tickAt >= t.pointee.beat {
                    let gap = (t.pointee.mode == .contact ? 0.42 : 0.62) * (0.94 + 0.12 * Double(b.pointee.sw))
                    t.pointee.beat = max(t.pointee.beat + gap, tickAt)
                    if t.pointee.beat < tickAt + gap * 0.5 { t.pointee.beat = tickAt + gap }
                    emit(.drum, b, sin(b.pointee.h), cos(b.pointee.h), 0.6, lift: 0.9)
                }
            }
        }
        guard tickAt >= t.pointee.shoutDue, t.pointee.live > 0 else { return }
        let live = t.pointee.live, b0 = c * Crowd.perCompany
        let seedy = bodies + b0 + Int(tickAt * 30) % Crowd.perCompany
        let r = roll(seedy)
        t.pointee.shoutDue = tickAt + (t.pointee.mode == .contact ? 0.5 + Double(r) * 1.6 : t.pointee.mode == .rout ? 0.8 + Double(r) * 2.5 : t.pointee.near ? 1 + Double(r) * 4 : 14 + Double(r) * 50)
        var s = b0 + Int(r * Float(Crowd.perCompany - 1)), n = 0
        while n < Crowd.perCompany, !bodies[s].alive || busy(bodies + s) || bodies[s].climbing { s = b0 + (s - b0 + 7) % Crowd.perCompany; n += 1 }
        guard n < Crowd.perCompany, live > 0 else { return }
        if t.pointee.mode != .rout, r < 0.35, t.pointee.officer >= 0, !busy(bodies + Int(t.pointee.officer)), !bodies[Int(t.pointee.officer)].climbing { s = Int(t.pointee.officer) }
        if bodies[s].opp < 0 { act(bodies + s, .shout, 1.1) }
        emit(.shout, bodies + s, sin(bodies[s].h), cos(bodies[s].h), t.pointee.mode == .contact ? 0.9 : 0.5, lift: 1.6)
    }
}

extension Crowd {
    private func delay(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> Float {
        let r = roll(b), sluggish = 0.85 + 0.5 * t.pointee.fatigue
        let fx = sin(t.pointee.shown), fz = cos(t.pointee.shown)
        let behind = max(0, 7 - ((b.pointee.x - t.pointee.ax) * fx + (b.pointee.z - t.pointee.az) * fz))
        switch (b.pointee.mode, b.pointee.coming) {
        case (.rout, _): return b.pointee.role > 0 ? 0.5 + r * 3 : 1.5 + r * r * 17
        case (_, .rout): return b.pointee.role == Role.officer.rawValue ? 1.5 + r * 2 : 0.2 + r * r * 2.6 * (0.5 + b.pointee.bold)
        case (_, .contact): return (0.2 + r * 0.7 + behind * 0.07) * sluggish
        case (.contact, _): return 0.6 + r * 3.2
        case (.hold, .march): return (0.25 + r * 0.8 + min(18, behind) * 0.24) * sluggish
        default: return 0.3 + r * 1.3
        }
    }

    private func live(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ h: Float, _ stepping: UInt32) {
        b.pointee.actT += h
        b.pointee.cool -= h
        b.pointee.think -= h
        b.pointee.danger *= max(0, 1 - 0.5 * h)
        b.pointee.moodT -= h
        b.pointee.pushT -= h
        if b.pointee.dodge > 0 { b.pointee.dodge -= h; if b.pointee.dodge <= 0 { b.pointee.pushT = 0.75; if !busy(b), b.pointee.opp < 0 { act(b, .stumble, 0.9) } } }
        b.pointee.stamina = min(1, b.pointee.stamina + h * (b.pointee.mood == .rest ? 0.07 : 0.022) * (1 - 0.5 * t.pointee.fatigue))
        if b.pointee.fresh > 0 { b.pointee.fresh -= h }
        if t.pointee.mode != b.pointee.coming {
            b.pointee.coming = t.pointee.mode
            b.pointee.react = b.pointee.coming == b.pointee.mode ? -1 : delay(b, t)
        }
        if b.pointee.coming != b.pointee.mode {
            b.pointee.react -= h
            if b.pointee.react <= 0 { b.pointee.mode = b.pointee.coming; b.pointee.think = min(b.pointee.think, 0.1); if b.pointee.mood != .hurt { b.pointee.mood = .along } }
        }
        if b.pointee.air {
            b.pointee.vy -= 9.81 * h
            b.pointee.lift += b.pointee.vy * h
            if b.pointee.lift <= 0 { b.pointee.lift = 0; b.pointee.air = false; b.pointee.vy = 0; act(b, .stumble, 1.4); emit(.stumble, b, b.pointee.vx, b.pointee.vz, 1) }
            ox[slot] = b.pointee.vx
            oz[slot] = b.pointee.vz
            return
        }
        if b.pointee.climbing { climb(slot, b, t, h); return }
        if b.pointee.lift != 0 || b.pointee.vy != 0 {
            let l = b.pointee.lift, s: Float = l > 0 ? -1 : 1, aim = s * min(1.4, (7 * abs(l)).squareRoot())
            b.pointee.vy += max(-7 * h, min(7 * h, aim - b.pointee.vy))
            b.pointee.lift += b.pointee.vy * h
            if b.pointee.lift * l <= 0 || abs(b.pointee.lift) < 0.004 { b.pointee.lift = 0; b.pointee.vy = 0 }
        }
        if b.pointee.layer >= 0, anyBroken {
            let d = decks[Int(b.pointee.layer)], a = (b.pointee.x - d.x) * d.ux + (b.pointee.z - d.z) * d.uz
            if deckRange(Int(b.pointee.layer), a).gap {
                b.pointee.lift = b.pointee.y - height(b.pointee.x, b.pointee.z)
                b.pointee.layer = -1
                b.pointee.air = true
                b.pointee.vy = 0
                ox[slot] = b.pointee.vx
                oz[slot] = b.pointee.vz
                return
            }
        }
        let fighting = b.pointee.mode == .contact || (t.pointee.near && t.pointee.foeD < 12 && b.pointee.mode != .rout)
        if b.pointee.think <= 0 {
            think(b, t, slot)
            if fighting { choose(slot, b, t) } else if b.pointee.mood != .help { b.pointee.opp = -1 }
            mind(slot, b, t)
            let r = roll(b)
            switch b.pointee.mode {
            case .contact: b.pointee.think = 0.25 + r * 0.3
            case .march: b.pointee.think = 0.3 + r * 0.45
            case .rout: b.pointee.think = 0.4 + r * 0.6
            case .hold: b.pointee.think = t.pointee.near || b.pointee.want != -1 || b.pointee.blind ? 0.4 + r * 0.6 : 0.9 + r * 2.2
            }
            if minds != nil { consult(slot, b, t); if b.pointee.act != .keep { b.pointee.think = b.pointee.next } }
        }
        if b.pointee.want != -1 { enter(slot, b, t); if b.pointee.climbing { ox[slot] = 0; oz[slot] = 0; return } }

        var foe = Int(b.pointee.opp)
        if foe >= 0, !bodies[foe].alive || bodies[foe].id != b.pointee.oppId || bodies[foe].climbing { b.pointee.opp = -1; foe = -1; b.pointee.think = min(b.pointee.think, 0.2 + b.pointee.sw * 0.5); if b.pointee.mood == .help { b.pointee.mood = .along } }
        shoot(slot, b, t, h)

        var vx: Float = 0, vz: Float = 0, face = t.pointee.shown + b.pointee.su * 0.45, strafe = false, top: Float = 1.3 * b.pointee.pace
        let tired = 1 - 0.3 * max(t.pointee.fatigue, 1 - b.pointee.stamina)
        let lean = b.pointee.layer < 0 ? tilt(b.pointee.x, b.pointee.z) : 0
        var grade = 1 / (1 + min(1.2, lean) * 0.8)
        if let toil, b.pointee.layer < 0 {
            if (solves >> 1) & 15 == slot & 15 || b.pointee.toil <= 0 { let k = toil(Double(b.pointee.x), Double(b.pointee.z), t.pointee.kind, Double(b.pointee.vx), Double(b.pointee.vz)); b.pointee.toil = k.isFinite ? Float(min(1.3, max(0.15, k))) : 1 }
            grade = b.pointee.toil
        }
        let dx = b.pointee.wx - b.pointee.x, dz = b.pointee.wz - b.pointee.z, dist = max(0.001, (dx * dx + dz * dz).squareRoot())
        let gx = b.pointee.gx - b.pointee.x, gz = b.pointee.gz - b.pointee.z, whole = max(dist, (gx * gx + gz * gz).squareRoot())
        let action = Action(rawValue: b.pointee.action) ?? .stand

        if b.pointee.fresh > 0 {
            strafe = true
            face = b.pointee.h
        } else if foe >= 0, b.pointee.mood != .help {
            strafe = true
            (vx, vz, face) = duel(slot, b, t, foe, h)
            top = 2
        } else if b.pointee.act != .keep {
            top = b.pointee.pacing * b.pointee.pace
            var ex = dx, ez = dz, tx: Float = 0, tz: Float = 0
            let w = Int(b.pointee.who), after = b.pointee.act == .follow || b.pointee.act == .help
            if after, w >= 0, bodies[w].alive { ex += bodies[w].vx * 0.4; ez += bodies[w].vz * 0.4; tx = bodies[w].vx; tz = bodies[w].vz }
            let e = max(0.001, (ex * ex + ez * ez).squareRoot()), s = b.pointee.act == .stay && e < 0.5 ? 0 : after ? min(top, e * 0.6) : min(top, e * 1.1)
            vx = ex / e * s + tx * 0.8
            vz = ez / e * s + tz * 0.8
            strafe = e < 1.2
            face = b.pointee.turned.isFinite ? b.pointee.turned : strafe ? b.pointee.h : atan2(ex, ez)
        } else if b.pointee.want != -1 {
            top = (whole > 9 ? 2.3 : 1.25) * b.pointee.pace
            let s = min(top, dist * 1.3)
            vx = dx / dist * s
            vz = dz / dist * s
            face = atan2(dx, dz)
        } else {
            switch b.pointee.mode {
            case .march:
                let flow = (b.pointee.gvx * b.pointee.gvx + b.pointee.gvz * b.pointee.gvz).squareRoot()
                top = max(1.3, flow * 1.28 + 0.25) * b.pointee.pace
                if whole > 5 { top = max(top, 1.75 * b.pointee.pace) }
                if whole > 11 { top = max(top, 2.6 * b.pointee.pace) }
                if whole > 25 { top = max(top, 3.2 * b.pointee.pace) }
                if b.pointee.blind {
                    let s = min(top, max(flow, 1.2) + whole * 0.06)
                    vx = dx / dist * s
                    vz = dz / dist * s
                } else {
                    vx = b.pointee.gvx + dx * 0.42
                    vz = b.pointee.gvz + dz * 0.42
                    if flow > 0.3 {
                        let ux = b.pointee.gvx / flow, uz = b.pointee.gvz / flow, along = vx * ux + vz * uz, least = flow * 0.35
                        if along < least { vx += ux * (least - along); vz += uz * (least - along) }
                    }
                }
                b.pointee.going = true
            case .hold:
                if b.pointee.going ? whole < 0.35 : whole > (t.pointee.calm > 15 ? 1.6 : 0.85) + b.pointee.sw * 0.6 { b.pointee.going.toggle() }
                if b.pointee.going {
                    if whole > 7 { top = 1.7 * b.pointee.pace }
                    if whole > 14 { top = 2.5 * b.pointee.pace }
                    if whole > 30 { top = 3 * b.pointee.pace }
                    let s = b.pointee.blind ? top : min(top, 0.2 + whole * 0.75)
                    vx = dx / dist * s
                    vz = dz / dist * s
                }
                strafe = whole < 1.3
                if t.pointee.calm > 15 { face = t.pointee.shown + b.pointee.su * 2.6 * (1 - t.pointee.form) + b.pointee.lookTo * 0.3 }
                if b.pointee.crew, t.pointee.job == .ram { strafe = true; face = Crowd.wrap(facingGate(b, t)) }
            case .contact:
                top = (whole > 6 ? 2.6 : 1.35) * b.pointee.pace
                if whole > 0.7 || b.pointee.going {
                    b.pointee.going = whole > 0.3
                    let s = b.pointee.blind ? top : min(top, whole * 0.7)
                    vx = dx / dist * s
                    vz = dz / dist * s
                }
                strafe = whole < 4
                face = atan2(t.pointee.fx, t.pointee.fz) + b.pointee.su * 0.35
            case .rout:
                let s2 = (t.pointee.vx * t.pointee.vx + t.pointee.vz * t.pointee.vz).squareRoot()
                top = max(1.5, s2 * 1.35 + 0.4 + 0.9 * (1 - b.pointee.bold)) * b.pointee.pace
                if whole > 9 { top += 0.8 }
                if b.pointee.blind {
                    let s = min(top, max(s2, 1.8))
                    vx = dx / dist * s
                    vz = dz / dist * s
                } else if whole > 1 || s2 > 0.3 {
                    vx = b.pointee.gvx + dx * 0.35
                    vz = b.pointee.gvz + dz * 0.35
                }
                if b.pointee.mood == .freeze { vx = 0; vz = 0; strafe = true; face = b.pointee.h }
                if b.pointee.mood == .help, foe >= 0 {
                    let ex = bodies[foe].x - b.pointee.x, ez = bodies[foe].z - b.pointee.z, e = max(0.1, (ex * ex + ez * ez).squareRoot())
                    vx = bodies[foe].vx + ex / e * (e - 0.75) * 1.2
                    vz = bodies[foe].vz + ez / e * (e - 0.75) * 1.2
                    top = 2.4
                    face = atan2(ex, ez)
                }
            }
        }
        if b.pointee.mood == .hurt { top = min(top, 0.95) }
        if action == .stumble, b.pointee.actT < b.pointee.actD { top *= 0.3 }
        top = min(Crowd.topSpeed * 0.95, top) * tired * (0.35 + 0.65 * grade)

        let speed = (b.pointee.vx * b.pointee.vx + b.pointee.vz * b.pointee.vz).squareRoot()
        var fx: Float = 0, fz: Float = 0, ahead: Float = 0
        let going = (vx * vx + vz * vz).squareRoot(), ux = going > 0.05 ? vx / going : sin(b.pointee.h), uz = going > 0.05 ? vz / going : cos(b.pointee.h)
        let comfort: Float = b.pointee.mode == .march ? (t.pointee.near ? 1.25 : 1.0) : b.pointee.mode == .rout ? 1.35 : b.pointee.mode == .contact ? 1.0 : b.pointee.formed ? 0.8 : 0.78
        let mine = t.pointee.attacker, still = going < 0.05
        let bx = b.pointee.x, bz = b.pointee.z, by = b.pointee.y, bvx = b.pointee.vx, bvz = b.pointee.vz, br = b.pointee.radius, spin = b.pointee.spin
        let first = pairCount, soft = min(7, 0.42 / h)
        var made = first
        near(bx, bz, 1.3) { k in
            let o = mates + k
            let ex = bx - o.pointee.x, ez = bz - o.pointee.z, d2 = ex * ex + ez * ez
            if d2 > 1.96 || abs(o.pointee.y - by) > 1.3 { return }
            let j = Int(o.pointee.slot)
            if j == slot { return }
            let d = max(0.02, d2.squareRoot()), nx = ex / d, nz = ez / d
            let other = Int(o.pointee.company)
            let moving = !o.pointee.still && stepping & (1 << UInt32(other)) != 0
            let close = -((bvx - o.pointee.vx) * nx + (bvz - o.pointee.vz) * nz)
            var rest = br + o.pointee.r + 0.02
            if j == foe { rest += 0.12 }
            if (!moving || j > slot), d - rest < 0.35 + max(0, close) * 0.35, made < Crowd.pairRoom {
                pairs[made] = Pair(a: Int32(slot), b: Int32(j), rest: rest, wa: moving ? 0.5 : 0.8, wb: moving ? 0.5 : 0, nx: nx, nz: nz, gap: d > rest ? min((15 * (d - rest)).squareRoot() * 0.55, (d - rest) * soft * 1.6) : max(-1, (d - rest) * soft))
                made += 1
            }
            if j == foe { return }
            let front = -(nx * ux + nz * uz)
            let rc = o.pointee.hostile != mine ? 1.4 : comfort
            if d < rc {
                let s = (1 - d / rc) * (0.4 + 0.6 * max(0, front)) * (still ? 0.7 : 1.5)
                fx += nx * s
                fz += nz * s
            }
            if front > 0.45 {
                if d < 0.95 { ahead += 1 }
                if close > 0.15 {
                    let turn = nx * uz - nz * ux, side: Float = turn > 0.12 ? 1 : turn < -0.12 ? -1 : spin
                    let s = min(0.7, close * 0.55) * (1.5 - d) * front
                    fx += uz * side * s
                    fz -= ux * side * s
                }
            }
        }
        pairCount = made
        if ahead > 0.9, !strafe { let k = 1 / (1 + 0.28 * ahead); vx *= k; vz *= k }
        if still { let f = (fx * fx + fz * fz).squareRoot(); if f < 0.22 { fx = 0; fz = 0 } }
        vx += fx
        vz += fz
        if t.pointee.engineNear {
            for e in 0..<engineCount {
                let ex = bx - engineX[e], ez = bz - engineZ[e], d = max(0.1, (ex * ex + ez * ez).squareRoot())
                if d < 3.6 { let s = (3.6 - d) * 1.1, side: Float = (ex * uz - ez * ux) > 0 ? 1 : -1; vx += ex / d * s + uz * side * s * 0.6; vz += ez / d * s - ux * side * s * 0.6 }
            }
        }
        var want = (vx * vx + vz * vz).squareRoot()
        if want > top { vx *= top / want; vz *= top / want; want = top }
        if !strafe, want > 0.12 {
            let off = Crowd.wrap(atan2(vx, vz) - b.pointee.h)
            let k = max(0.16, 0.16 + 0.84 * max(0, cos(off)))
            vx *= k
            vz *= k
            face = atan2(vx, vz)
        } else if strafe, want > 0.95 { vx *= 0.95 / want; vz *= 0.95 / want; if b.pointee.opp < 0, whole > 1.5 { face = atan2(vx, vz) } }
        b.pointee.face = face
        b.pointee.strafe = strafe

        let load: Float = t.pointee.kind == 0 ? 0.92 : t.pointee.kind == 1 ? 1.06 : 0.84
        let able = Crowd.effort * b.pointee.power * load * tired * (0.6 + 0.4 * grade) * (b.pointee.mood == .hurt ? 0.5 : 1)
        var ax = (vx - bvx) * 2.6, az = (vz - bvz) * 2.6
        let a = (ax * ax + az * az).squareRoot(), limit = ax * bvx + az * bvz < 0 ? able * 1.3 : able
        if a > limit { ax *= limit / a; az *= limit / a }
        if b.pointee.pushT > 0 { ax += b.pointee.pushX; az += b.pointee.pushZ }
        let reach = max(0.1, 1.3 * h)
        ox[slot] = bvx + ax * reach
        oz[slot] = bvz + az * reach
        b.pointee.slow = reach
        dress(slot, b, t, speed, want, action)
    }

    private func facingGate(_ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) -> Float {
        var best = b.pointee.h, far: Float = 400
        for g in Site.gates {
            let dx = Float(g.at.x) - t.pointee.px, dz = Float(g.at.z) - t.pointee.pz
            if dx * dx + dz * dz < far { far = dx * dx + dz * dz; let d = decks[Siege.gateWall[g.id]], s: Float = dx * d.nx + dz * d.nz > 0 ? 1 : -1; best = atan2(d.nx * s, d.nz * s) }
        }
        return best
    }

    private func dress(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ speed: Float, _ want: Float, _ action: Action) {
        if busy(b) { return }
        let was = action == .walk || action == .run || action == .guardWalk
        let low = b.pointee.opp < 0 ? b.pointee.posture : .upright
        if low != .upright, low != .shield, speed < 1.5 {
            pose(b, speed > (action == .creep ? 0.14 : 0.24) ? (low == .search ? .search : .creep) : low == .search ? .search : low == .press ? .press : .crouch, 2.2 + b.pointee.sw)
            return
        }
        if speed > (was ? 0.14 : 0.24), !(b.pointee.strafe && b.pointee.opp >= 0) {
            let run = speed > (action == .run ? 1.85 : 2.1) / max(0.8, b.pointee.scale < 0.9 ? 1.15 : 1)
            pose(b, run ? .run : t.pointee.shields && t.pointee.kind != 1 && b.pointee.mode != .rout ? .guardWalk : .walk, 1)
            return
        }
        if b.pointee.mood == .help { pose(b, .help, 2.5); return }
        if b.pointee.mood == .freeze { pose(b, .cower, 1.6); return }
        if b.pointee.mood == .rest || (b.pointee.mood == .hurt && b.pointee.mode != .rout) { pose(b, .breathe, 1.9 + b.pointee.sw * 0.6); return }
        if b.pointee.opp >= 0 { pose(b, .ready, 1.3 + b.pointee.sw * 0.6); return }
        if b.pointee.role == Role.drummer.rawValue, tickAt - t.pointee.beat < 0.9, t.pointee.beat > 0 { pose(b, .drum, 0.62); return }
        if b.pointee.crew { pose(b, .work, 2.2 + b.pointee.sw); return }
        if b.pointee.mode == .contact || t.pointee.foeD < 16 { pose(b, .ready, 1.5 + b.pointee.sw * 0.7); return }
        if t.pointee.fatigue > 0.7, b.pointee.sw > 0.4 { pose(b, .breathe, 2.4); return }
        if t.pointee.calm > 12 + b.pointee.sw * 70, b.pointee.role == 0, t.pointee.job == .rest || b.pointee.su > 0.35, t.pointee.wall < 0 { pose(b, .sit, 6); return }
        pose(b, .stand, 3.5 + b.pointee.sw * 2.5)
    }

    private func mind(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        let r = roll(b)
        if r < 0.35 { b.pointee.lookTo = t.pointee.foeD < 45 && roll(b) < 0.65 ? max(-1.1, min(1.1, Crowd.wrap(atan2(t.pointee.fx, t.pointee.fz) - b.pointee.h))) : (roll(b) * 2 - 1) * 1.05 }
        if b.pointee.role > 0 { b.pointee.mood = .along; return }
        switch b.pointee.mode {
        case .contact:
            if b.pointee.mood == .hurt { return }
            if b.pointee.mood == .rest { if b.pointee.stamina > 0.72 || b.pointee.moodT < -14 { b.pointee.mood = .along } }
            else if b.pointee.stamina < 0.2 + 0.12 * (1 - b.pointee.bold) { b.pointee.mood = .rest; b.pointee.opp = -1; b.pointee.moodT = 6 }
        case .rout:
            if b.pointee.mood == .freeze { if b.pointee.moodT < 0 { b.pointee.mood = .along }; return }
            if b.pointee.mood == .help { if b.pointee.moodT < 0 { b.pointee.mood = .along; b.pointee.opp = -1 }; return }
            if b.pointee.mood == .hurt { return }
            b.pointee.mood = .along
            let quick = b.pointee.vx * b.pointee.vx + b.pointee.vz * b.pointee.vz > 3
            if quick, r > 0.982, !busy(b) { act(b, .stumble, 0.9 + roll(b) * 0.7); emit(.stumble, b, b.pointee.vx, b.pointee.vz, 0.5) }
            else if r < 0.012, tickAt - t.pointee.routedAt < 12 { b.pointee.mood = .freeze; b.pointee.moodT = 1.5 + roll(b) * 5 }
            else if b.pointee.bold > 0.55, r > 0.6 {
                near(b.pointee.x, b.pointee.z, 3) { k in
                    let j = Int(mates[k].slot)
                    if b.pointee.mood == .along, j != slot, bodies[j].alive, bodies[j].company == b.pointee.company, bodies[j].mood == .hurt, bodies[j].foes == 0, abs(bodies[j].y - b.pointee.y) < 1 {
                        bodies[j].foes = 1
                        b.pointee.mood = .help
                        b.pointee.moodT = 12
                        b.pointee.opp = Int32(j)
                        b.pointee.oppId = bodies[j].id
                    }
                }
            }
        case .march, .hold:
            if b.pointee.mood == .hurt { if t.pointee.calm > 40, r < 0.02 { b.pointee.mood = .along; t.pointee.hurt = max(0, t.pointee.hurt - 1) } } else { b.pointee.mood = .along }
            let steep = b.pointee.layer < 0 ? tilt(b.pointee.x, b.pointee.z) : 0
            if b.pointee.mode == .march, r > 0.9985 - steep * 0.004, !busy(b) { act(b, .stumble, 0.8 + roll(b) * 0.5); emit(.stumble, b, b.pointee.vx, b.pointee.vz, 0.3 + steep * 0.3) }
        }
    }

    private func choose(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>) {
        if b.pointee.mood == .rest || b.pointee.mood == .hurt || b.pointee.role > 1 { b.pointee.opp = -1; return }
        let reach: Float = b.pointee.role == 1 ? 1.9 : 1.7 + 2.9 * b.pointee.bold, most = Int(Crowd.swarm[t.pointee.people])
        var best = -1, score: Float = reach + 1
        near(b.pointee.x, b.pointee.z, reach) { k in
            let j = Int(mates[k].slot)
            let o = bodies + j
            if troops[Int(o.pointee.company)].attacker == t.pointee.attacker || o.pointee.climbing || abs(o.pointee.y - b.pointee.y) > 1.2 { return }
            let dx = o.pointee.x - b.pointee.x, dz = o.pointee.z - b.pointee.z, d = (dx * dx + dz * dz).squareRoot()
            if d > reach { return }
            let same = b.pointee.opp == Int32(j)
            let on = Int(o.pointee.foes) - (same ? 1 : 0)
            if on >= most, d > 1.4 { return }
            let turn = abs(Crowd.wrap(atan2(dx, dz) - b.pointee.h))
            let v = d + Float(on) * 0.85 + turn * 0.3 - (same ? 1.1 : 0) - (o.pointee.opp == Int32(slot) ? 0.7 : 0)
            if v < score { score = v; best = j }
        }
        if best >= 0, b.pointee.layer < 0, clear(b.pointee.x, b.pointee.z, bodies[best].x, bodies[best].z, t.pointee.side, t.pointee.inside) < 1 { best = -1 }
        b.pointee.opp = Int32(best)
        if best >= 0 { b.pointee.oppId = bodies[best].id }
    }

    private func duel(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ foe: Int, _ h: Float) -> (Float, Float, Float) {
        let o = bodies + foe
        let dx = o.pointee.x - b.pointee.x, dz = o.pointee.z - b.pointee.z, d = max(0.05, (dx * dx + dz * dz).squareRoot()), nx = dx / d, nz = dz / d
        let now = Float(tickAt), face = atan2(dx, dz)
        let action = Action(rawValue: b.pointee.action) ?? .stand, active = busy(b)
        let base = b.pointee.radius + o.pointee.radius
        var hold = base + 0.42 + (Crowd.measure[t.pointee.people] - 1) * 0.9 + 0.22 * sin(now * (0.8 + b.pointee.sw) + b.pointee.drift)
        if b.pointee.foes > 1 { hold += 0.25 }
        if active, action == .strike || action == .shove { hold = b.pointee.actT < b.pointee.actD * 0.5 ? base + 0.2 : hold + 0.2 }
        if active, action == .recoil { hold += 0.5 }
        let press = (d - hold) * 1.7
        let s = max(-0.8, min(d > 2.4 ? 1.9 : 1.0, press))
        if roll(b) < 0.12 * h { b.pointee.spin = -b.pointee.spin }
        let round = b.pointee.spin * (0.18 + 0.24 * max(0, sin(now * 0.55 + b.pointee.drift))) * (d < 2.6 ? 1 : 0)
        if active, action == .strike || action == .shove {
            let mark = b.pointee.actD * (action == .strike ? 0.45 : 0.4)
            if b.pointee.actT >= mark, b.pointee.actT - h < mark { land(slot, b, t, foe, d, nx, nz, action == .shove) }
        } else if !active, b.pointee.cool <= 0, d < hold + 0.45, abs(Crowd.wrap(face - b.pointee.h)) < 0.6 {
            let shove = roll(b) < (t.pointee.people == 0 || t.pointee.people == 5 ? 0.2 : 0.1)
            act(b, shove ? .shove : .strike, (shove ? 0.75 : 0.85) + b.pointee.sw * 0.25)
            b.pointee.cool = b.pointee.actD + 0.7 + roll(b) * 2.6 + (1 - b.pointee.stamina) * 2.5 + t.pointee.fatigue * 1.2
            b.pointee.stamina = max(0, b.pointee.stamina - 0.055)
        }
        return (nx * s - nz * round, nz * s + nx * round, face)
    }

    private func land(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ foe: Int, _ d: Float, _ nx: Float, _ nz: Float, _ shove: Bool) {
        let o = bodies + foe, u = troops + Int(o.pointee.company)
        guard d < b.pointee.radius + o.pointee.radius + 1.15 else { return }
        let r = roll(b), facing = abs(Crowd.wrap(atan2(-nx, -nz) - o.pointee.h)) < 1.1, able = !busy(o)
        o.pointee.danger = min(3, o.pointee.danger + 0.5)
        if u.pointee.live > u.pointee.strengthTo, u.pointee.pendSince >= 0, !shove {
            emit(.blow, b, nx, nz, 0.9, other: o.pointee.id, lift: 1.25)
            slay(foe, slot)
            b.pointee.opp = -1
            return
        }
        if shove {
            emit(.block, b, nx, nz, 0.6, other: o.pointee.id, lift: 1.1)
            o.pointee.pushX = nx * 3.4
            o.pointee.pushZ = nz * 3.4
            o.pointee.pushT = 0.3
            if able { act(o, r < 0.25 ? .stumble : .recoil, 0.8 + r * 0.4) }
            return
        }
        if facing, able, r < 0.55 {
            emit(.block, b, nx, nz, 0.4 + r * 0.6, other: o.pointee.id, lift: 1.25)
            act(o, .block, 0.6 + r * 0.3)
        } else {
            emit(.blow, b, nx, nz, 0.3 + r * 0.5, other: o.pointee.id, lift: 1.25)
            o.pointee.pushX = nx * 1.8
            o.pointee.pushZ = nz * 1.8
            o.pointee.pushT = 0.2
            o.pointee.stamina = max(0, o.pointee.stamina - 0.05)
            if able { act(o, .recoil, 0.6 + r * 0.3) }
            if u.pointee.hurt < 5, r > 0.93, o.pointee.role == 0 { o.pointee.mood = .hurt; o.pointee.opp = -1; u.pointee.hurt += 1 }
        }
    }

    private func shoot(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ h: Float) {
        if b.pointee.flinch > 0 {
            b.pointee.flinch -= h
            if b.pointee.flinch <= 0, !busy(b), b.pointee.opp < 0, t.pointee.kind != 1 || b.pointee.sw < 0.4 { act(b, .block, 0.7 + b.pointee.sw * 0.5) }
        }
        guard b.pointee.shootIn > 0 else { return }
        if b.pointee.opp >= 0 || b.pointee.mode == .rout || b.pointee.mode == .contact { b.pointee.shootIn = -1; return }
        if b.pointee.action != Action.draw.rawValue {
            if busy(b) { b.pointee.shootIn += h; return }
            act(b, .draw, 0.75 + b.pointee.sw * 0.3)
            b.pointee.shootIn = max(b.pointee.shootIn, b.pointee.actD + 0.15 + b.pointee.sw * 0.4)
        }
        b.pointee.shootIn -= h
        if b.pointee.shootIn <= 0 {
            b.pointee.shootIn = -1
            act(b, .loose, 0.7 + b.pointee.sw * 0.3)
            var dx = sin(b.pointee.h), dz = cos(b.pointee.h)
            if t.pointee.aim >= 0, t.pointee.aim < troopCount { dx = troops[t.pointee.aim].cx - b.pointee.x + b.pointee.su * 5; dz = troops[t.pointee.aim].cz - b.pointee.z + b.pointee.sv * 5 }
            emit(.shot, b, dx, dz, 0.7, lift: 1.5)
        } else if b.pointee.actT >= b.pointee.actD { b.pointee.actT = b.pointee.actD - 0.0001 }
    }

    private func solve(_ stepping: UInt32) {
        let brake: Float = 7.5
        var total = pairCount
        wallCount = 0
        for n in 0..<count {
            let i = Int(order[n]), b = bodies + i
            if stepping & (1 << UInt32(b.pointee.company)) == 0 || b.pointee.climbing || b.pointee.air { continue }
            let g = wallGap(b, troops[Int(b.pointee.company)].side)
            if g.d > 1.9 { continue }
            let u = troops + Int(b.pointee.company), soft = min(6, 0.42 / Float(u.pointee.t1 - u.pointee.t0))
            let room = g.d - 0.02
            edges[wallCount] = Edge(slot: Int32(i), nx: g.nx, nz: g.nz, most: room > 0 ? min((2 * brake * 0.6 * room).squareRoot() * 0.6, room * soft * 1.8) : max(-1.2, room * soft))
            wallCount += 1
        }
        for round in 0..<10 {
            if round == 4 {
                var kept = 0
                for n in 0..<total where pairs[n].gap < 0.12 { pairs[kept] = pairs[n]; kept += 1 }
                total = kept
            }
            if round == 6 {
                var kept = 0
                for n in 0..<total where pairs[n].gap < -0.06 { pairs[kept] = pairs[n]; kept += 1 }
                if kept == 0 { break }
            }
            for n in 0..<total {
                let p = pairs + (round & 1 == 0 ? n : total - 1 - n), a = Int(p.pointee.a), b = Int(p.pointee.b)
                let ovx = p.pointee.wb > 0 ? ox[b] : bodies[b].vx, ovz = p.pointee.wb > 0 ? oz[b] : bodies[b].vz
                let c = -((ox[a] - ovx) * p.pointee.nx + (oz[a] - ovz) * p.pointee.nz) - p.pointee.gap
                if c <= 0 { continue }
                ox[a] += p.pointee.nx * c * p.pointee.wa
                oz[a] += p.pointee.nz * c * p.pointee.wa
                if p.pointee.wb > 0 { ox[b] -= p.pointee.nx * c * p.pointee.wb; oz[b] -= p.pointee.nz * c * p.pointee.wb }
            }
            for n in 0..<wallCount {
                let g = edges[n], i = Int(g.slot), into = -(ox[i] * g.nx + oz[i] * g.nz)
                if into > g.most { ox[i] += g.nx * (into - g.most); oz[i] += g.nz * (into - g.most) }
            }
        }
    }

    private func move(_ slot: Int, _ b: UnsafeMutablePointer<Body>, _ t: UnsafeMutablePointer<Troop>, _ h: Float) {
        let reach = max(0.1, 1.3 * h)
        var ax = (ox[slot] - b.pointee.vx) / reach, az = (oz[slot] - b.pointee.vz) / reach
        let a = (ax * ax + az * az).squareRoot()
        if a > Crowd.hardest { ax *= Crowd.hardest / a; az *= Crowd.hardest / a }
        let jx = ax - b.pointee.ax, jz = az - b.pointee.az, j = (jx * jx + jz * jz).squareRoot(), most = Crowd.jerk * h
        if j > most { ax = b.pointee.ax + jx * most / j; az = b.pointee.az + jz * most / j }
        var vx = b.pointee.vx + (ax + b.pointee.ax) * 0.5 * h, vz = b.pointee.vz + (az + b.pointee.az) * 0.5 * h
        let v = (vx * vx + vz * vz).squareRoot()
        if v > Crowd.topSpeed { vx *= Crowd.topSpeed / v; vz *= Crowd.topSpeed / v }
        let nx = b.pointee.x + b.pointee.vx * h + h * h * (b.pointee.ax / 3 + ax / 6), nz = b.pointee.z + b.pointee.vz * h + h * h * (b.pointee.az / 3 + az / 6)
        guard nx.isFinite, nz.isFinite, vx.isFinite, vz.isFinite else {
            if fault == nil { fault = "body \(b.pointee.id) of company \(b.pointee.company) at \(tickAt): mode \(b.pointee.mode) action \(b.pointee.action) from \(b.pointee.x), \(b.pointee.z) v \(b.pointee.vx), \(b.pointee.vz) target \(ox[slot]), \(oz[slot]) waypoint \(b.pointee.wx), \(b.pointee.wz) climbing \(b.pointee.climbing) layer \(b.pointee.layer) step \(h)" }
            b.pointee.vx = 0
            b.pointee.vz = 0
            b.pointee.ax = 0
            b.pointee.az = 0
            b.pointee.think = 0
            return
        }
        let gone = ((nx - b.pointee.x) * (nx - b.pointee.x) + (nz - b.pointee.z) * (nz - b.pointee.z)).squareRoot()
        b.pointee.x = nx
        b.pointee.z = nz
        b.pointee.vx = vx
        b.pointee.vz = vz
        b.pointee.ax = ax
        b.pointee.az = az
        if b.pointee.climbing {
            b.pointee.stride += abs(b.pointee.lt - b.pointee.ltP) / 0.7
        } else {
            b.pointee.y = support(b, nx, nz) + b.pointee.lift
            let pace = (0.62 + 0.36 * min(3.5, v)) * b.pointee.scale * (0.94 + 0.12 * b.pointee.sw) * 1.35
            b.pointee.stride += gone / max(0.5, pace)
        }
        let face = b.pointee.climbing ? (b.pointee.long > 0 ? atan2(b.pointee.fx1 - b.pointee.fx0, b.pointee.fz1 - b.pointee.fz0) : b.pointee.h) : b.pointee.face
        let err = Crowd.wrap(face - b.pointee.h)
        let most2 = min(Crowd.turning * 0.95, 0.5 + 3.1 / max(0.55, v)) * (b.pointee.mood == .hurt ? 0.6 : 1)
        let slack: Float = v < 0.3 && b.pointee.opp < 0 ? 0.22 : 0.02
        let aim = abs(err) < slack ? 0 : max(-most2, min(most2, err * 3.6))
        let spin = max(-Crowd.twist * 0.95, min(Crowd.twist * 0.95, (aim - b.pointee.w) / max(0.12, 1.3 * h)))
        b.pointee.w = max(-Crowd.turning, min(Crowd.turning, b.pointee.w + spin * h))
        b.pointee.h += (b.pointee.w + b.pointee.pw) * 0.5 * h
        if b.pointee.h > .pi { b.pointee.h -= 2 * .pi; b.pointee.ph -= 2 * .pi }
        if b.pointee.h < -.pi { b.pointee.h += 2 * .pi; b.pointee.ph += 2 * .pi }
        if b.pointee.opp >= 0 { b.pointee.lookTo = max(-1, min(1, Crowd.wrap(b.pointee.face - b.pointee.h))) }
        b.pointee.look += (b.pointee.lookTo - b.pointee.look) * min(1, 2.6 * h)
        if b.pointee.lift < 0.001, !b.pointee.air { b.pointee.lift = max(-3, b.pointee.lift) }
    }

    private func publish() {
        for n in 0..<count { place[Int(order[n])] = Int32(n) }
        squads.removeAll(keepingCapacity: true)
        for n in 0..<count {
            let slot = Int(order[n]), b = bodies + slot, t = troops + Int(b.pointee.company), r = out + n
            let h = Float(t.pointee.t1 - t.pointee.t0), s = max(0, min(h, Float(time - t.pointee.t0))), k = h > 0 ? s / h : 1
            var x = b.pointee.x, z = b.pointee.z, vx = b.pointee.vx, vz = b.pointee.vz
            if h > 0 {
                let jx = (b.pointee.ax - b.pointee.pax) / h, jz = (b.pointee.az - b.pointee.paz) / h
                x = b.pointee.px + s * (b.pointee.pvx + s * (b.pointee.pax * 0.5 + s * jx / 6))
                z = b.pointee.pz + s * (b.pointee.pvz + s * (b.pointee.paz * 0.5 + s * jz / 6))
                vx = b.pointee.pvx + s * (b.pointee.pax + s * jx * 0.5)
                vz = b.pointee.pvz + s * (b.pointee.paz + s * jz * 0.5)
            }
            var y: Float, vy: Float = 0
            if b.pointee.climbing || b.pointee.climbingP || b.pointee.layer != b.pointee.layerP || b.pointee.air {
                y = b.pointee.py + (b.pointee.y - b.pointee.py) * k
                vy = h > 0 ? (b.pointee.y - b.pointee.py) / h : 0
            } else {
                y = support(b, x, z) + b.pointee.liftP + (b.pointee.lift - b.pointee.liftP) * k
            }
            r.pointee.x = x
            r.pointee.y = y
            r.pointee.z = z
            r.pointee.heading = h > 0 ? b.pointee.ph + s * (b.pointee.pw + s * (b.pointee.w - b.pointee.pw) / h * 0.5) : b.pointee.h
            r.pointee.vx = vx
            r.pointee.vy = vy
            r.pointee.vz = vz
            r.pointee.look = b.pointee.lookP + (b.pointee.look - b.pointee.lookP) * k
            let stride = b.pointee.strideP + (b.pointee.stride - b.pointee.strideP) * k
            r.pointee.stride = stride - stride.rounded(.down)
            let at = max(0, b.pointee.actT - h + s) / max(0.1, b.pointee.actD)
            r.pointee.phase = (Action(rawValue: b.pointee.action) ?? .stand).once ? min(1, at) : at - at.rounded(.down)
            r.pointee.fatigue = min(1, max(0, t.pointee.fatigue * 0.7 + (1 - b.pointee.stamina) * 0.45))
            r.pointee.scale = b.pointee.scale
            r.pointee.id = b.pointee.id
            let foe = b.pointee.opp >= 0 && bodies[Int(b.pointee.opp)].alive && bodies[Int(b.pointee.opp)].id == b.pointee.oppId ? Int(b.pointee.opp) : -1
            r.pointee.opponent = foe >= 0 ? b.pointee.oppId : 0
            r.pointee.opponentIndex = foe >= 0 ? place[foe] : -1
            r.pointee.seed = b.pointee.seed
            r.pointee.speed = (vx * vx + vz * vz).squareRoot()
            r.pointee.girth = b.pointee.girth
            r.pointee.company = b.pointee.company
            r.pointee.kind = UInt8(t.pointee.kind)
            r.pointee.people = UInt8(t.pointee.people)
            r.pointee.role = b.pointee.role
            r.pointee.action = b.pointee.action
            r.pointee.form = UInt8(max(0, min(255, (b.pointee.formed && b.pointee.mode == .hold ? t.pointee.form : t.pointee.form * 0.6) * 255)))
            r.pointee.flags = mark(b, t)
        }
        for c in 0..<troopCount where troops[c].live > 0 {
            let t = troops[c]
            var s = Squad()
            s.company = c
            s.officer = t.officer >= 0 ? bodies[Int(t.officer)].id : 0
            s.standard = t.standard >= 0 ? bodies[Int(t.standard)].id : 0
            s.drummer = t.drummer >= 0 ? bodies[Int(t.drummer)].id : 0
            s.form = t.form
            s.x = t.cx
            s.z = t.cz
            s.spread = t.spread
            s.count = t.live
            s.contact = t.contact
            squads.append(s)
        }
    }
}

@inline(__always) fileprivate func sin(_ x: Float) -> Float {
    let q = (x * 0.31830988618).rounded()
    let a = (x - q * 3.140625) - q * 0.00096765358979
    let b = a * a
    let v = a * (1 + b * (-0.16666654611 + b * (0.0083321608736 + b * -0.00019515295891)))
    return Int32(truncatingIfNeeded: Int(q)) & 1 == 0 ? v : -v
}

@inline(__always) fileprivate func cos(_ x: Float) -> Float { sin(x + 1.57079632679) }

@inline(__always) fileprivate func atan2(_ y: Float, _ x: Float) -> Float {
    let ax = abs(x), ay = abs(y), hi = max(ax, ay)
    if hi < 1e-20 { return 0 }
    let a = min(ax, ay) / hi, s = a * a
    var r = ((((((0.0028662257 * s - 0.0161657367) * s + 0.0429096138) * s - 0.0752896400) * s + 0.1065626393) * s - 0.1420889944) * s + 0.1999355085) * s - 0.3333314528
    r = r * s * a + a
    if ay > ax { r = 1.57079632679 - r }
    if x < 0 { r = 3.14159265359 - r }
    return y < 0 ? -r : r
}
