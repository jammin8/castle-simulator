import Foundation

struct SiegeStart: Codable, Equatable {
    enum Beginning: String, Codable, CaseIterable { case decide, strike, wear, shut, everything, inner, out }
    enum Act: String, Codable, CaseIterable { case hold, attack, look, digIn, blockade, feint, withdraw }
    enum Posture: String, Codable, CaseIterable { case careful, steady, bold }
    enum Stance: String, Codable, CaseIterable { case man, block, watch, leave }
    enum People: String, Codable, CaseIterable { case orcs, goblins, trolls, hillClans, men, elves, dwarves }

    struct Task: Codable, Equatable {
        var act: Act
        var zone: Int
        var posture: Posture = .steady
        var gate: Int? = nil
        var building: Int? = nil
    }

    struct Target: Codable, Equatable {
        var at: Site.Spot
        var zone: Int
        var gate: Int? = nil
        var building: Int? = nil
    }

    struct Wing: Codable, Equatable {
        let id: Int
        let captain: Int
        let people: People
        let companies: [Int]
        var reserve: Bool
        var task: Task
    }

    struct Post: Codable, Equatable {
        let id: Int
        let kind: Int
        var x: Double
        var z: Double
    }

    struct Column: Codable, Equatable {
        var wing: Int
        var zones: [Int]
        var torches: Bool
        var earliest: Double
        var latest: Double
        var loss: Double
        var energy: Double
    }

    struct SidePlan: Codable, Equatable {
        let side: Site.Side
        var stance: Stance
    }

    struct Effects: Codable, Equatable {
        var ammunition = 1.0
        var arrowsTaken = 1.0
        var arrowPower = 1.0
        var gateDamage = 1.0
        var tiring = 1.0
        var refill = 0.0
        var refillFrom = 1
        var mine = 0.0
        var oil = 0
        var oilBurn = 0.0
        var fieldPace = 1.0
        var climbLoss = 1.0
    }

    struct Host: Codable, Equatable {
        let attacker: Bool
        var beginning: Beginning
        var target: Target?
        var wings: [Wing]
        var posts: [Post]
        var columns: [Column]
        var sides: [SidePlan]
        var preparations: [String]
        var effects: Effects

        func wing(of company: Int) -> Wing? { wings.first { $0.companies.contains(company) } }
        func column(of company: Int) -> Column? { wing(of: company).flatMap { w in columns.first { $0.wing == w.id } } }
    }

    var version = 3
    let seed: UInt64
    let difficulty: Int
    let playerAttacks: Bool
    var attackers: Host
    var defenders: Host

    func host(_ attacker: Bool) -> Host { attacker ? attackers : defenders }
}

final class Prelude {
    typealias Start = SiegeStart
    typealias Task = SiegeStart.Task
    typealias Look = (x: Double, z: Double, angle: Double, pitch: Double, distance: Double)

    enum Stage: Int, Codable, CaseIterable { case council, approach, battle }

    struct Beginning {
        let id: Start.Beginning
        let name: String
        let line: String
    }

    struct Captain {
        let id: Int
        let name: String
        let surname: String
        let title: String
        let people: Start.People
        let attacker: Bool
        let good: String
        let bad: String
        let companies: [Int]
        let climb: Double
        let dark: Double
        let loss: Double
    }

    struct Route: Equatable {
        let zones: [Int]
        let earliest: Double
        let latest: Double
        let loss: Double
        let energy: Double
        let hidden: Double
        let torches: Bool
    }

    struct Zone: Equatable {
        let site: Int
        let at: Site.Spot
        let radius: Double
        let x: ClosedRange<Double>
        let z: ClosedRange<Double>

        init(_ site: Int, x: ClosedRange<Double> = -1000...1000, z: ClosedRange<Double> = -1000...1000) {
            let s = Site.zones[site], r = s.radius
            self.site = site
            at = s.at
            self.radius = r
            self.x = s.at.x + max(x.lowerBound, -r)...s.at.x + min(x.upperBound, r)
            self.z = s.at.z + max(z.lowerBound, -r)...s.at.z + min(z.upperBound, r)
        }

        func contains(_ px: Double, _ pz: Double) -> Bool {
            x.contains(px) && z.contains(pz) && hypot(px - at.x, pz - at.z) <= radius + 1e-9
        }

        func nearest(_ px: Double, _ pz: Double) -> (x: Double, z: Double) {
            var a = px, b = pz
            for _ in 0..<24 {
                a = min(x.upperBound, max(x.lowerBound, a))
                b = min(z.upperBound, max(z.lowerBound, b))
                let d = hypot(a - at.x, b - at.z)
                if d <= radius { break }
                a = at.x + (a - at.x) * radius / d * 0.9999
                b = at.z + (b - at.z) * radius / d * 0.9999
            }
            return (a, b)
        }
    }

    struct Cue: Equatable {
        let time: Double
        let sound: SoundCue
        let x: Double
        let y: Double
        let z: Double
        let energy: Double
    }

    struct Pose: Equatable {
        let x: Double
        let z: Double
        let moving: Bool
        var here = true
    }

    struct Table {
        var soldiers = 80
        var pace = 1.4
        var run = 2.4
        var climb = 1.2
        var dark = 0.75
        var road = 100.0
        var file = 9.0
        var crossing = 52.2
        var quiet = 16.0
        var shortest = 75.0
        var brief = 48.0
        var back = 42.0
        var closing = 6.0
    }

    static let tuning = Table()
    static let gateX = Site.gates.prefix(3).map(\.at.x)
    static let spacing = (x: 6.2, z: 5.2)
    static let sideGate: [Site.Side: Int] = [.west: 3, .north: 4, .east: 5]
    static let shore = Site.Spot(56, 28)
    static func kind(_ wing: Start.Wing, _ company: Int) -> Int { wing.companies.firstIndex(of: company).map { Siege.trades[$0 % Siege.trades.count] } ?? 0 }
    static let even = Siege.berths([Siege.half, Siege.half])
    static func overview(_ attacking: Bool) -> Look { attacking ? (0, 9, 0, 0.89, 115) : (0, 4, .pi, 0.89, 115) }

    static let captains = [
        Captain(id: 0, name: "Tamsin Orrel", surname: "Orrel", title: "Ranger", people: .men, attacker: false, good: "Holding a wall together", bad: "Fighting in the dark", companies: [12, 13, 14], climb: 1, dark: 0.75, loss: 1),
        Captain(id: 1, name: "Ondine Vey", surname: "Vey", title: "Archer", people: .elves, attacker: false, good: "Shooting, seeing at night, rough ground", bad: "Close fighting", companies: [15, 16, 17], climb: 1.2, dark: 0.95, loss: 0.7),
        Captain(id: 2, name: "Brannoc Thule", surname: "Thule", title: "Wizard", people: .men, attacker: false, good: "Courage, light, reading the weather", bad: "Light is rare and tires Thule", companies: [18, 19, 20], climb: 0.9, dark: 0.75, loss: 1.2),
        Captain(id: 3, name: "Ysolde Carrow", surname: "Carrow", title: "Axe-captain", people: .dwarves, attacker: false, good: "Breaches, tunnels, mending stone", bad: "Long marches", companies: [21, 22, 23], climb: 0.8, dark: 0.75, loss: 1.2),
        Captain(id: 4, name: "Sarka Venn", surname: "Venn", title: "Orc warlord", people: .orcs, attacker: true, good: "Breaking a line on foot", bad: "Steep ground", companies: [0, 1, 2], climb: 0.8, dark: 0.75, loss: 1.4),
        Captain(id: 5, name: "Othmar Rusk", surname: "Rusk", title: "Troll-master", people: .trolls, attacker: true, good: "Hauling engines, breaking gates", bad: "Daylight harms them", companies: [3, 4, 5], climb: 0.7, dark: 0.75, loss: 1.6),
        Captain(id: 6, name: "Iveth Coil", surname: "Coil", title: "Goblin sapper chief", people: .goblins, attacker: true, good: "Climbing, digging, fighting in the dark", bad: "A stand-up fight", companies: [6, 7, 8], climb: 1.25, dark: 0.95, loss: 0.7),
        Captain(id: 7, name: "Corin Ashe", surname: "Ashe", title: "Chief of the hill clans", people: .hillClans, attacker: true, good: "Raiding, burning, knowing the mountain", bad: "Holding a line", companies: [9, 10, 11], climb: 1.1, dark: 0.85, loss: 0.6),
    ]

    static let question = "How should they fight?"

    static func beginnings(_ attacker: Bool) -> [Beginning] {
        attacker ? [
            Beginning(id: .decide, name: "Let them decide", line: "Your captains choose"),
            Beginning(id: .strike, name: "Two wings at one gate", line: "The rest wait behind"),
            Beginning(id: .wear, name: "Press the south gates", line: "The Crown and East gates first"),
            Beginning(id: .shut, name: "Come from all sides", line: "Thinly spread"),
        ] : [
            Beginning(id: .decide, name: "Let them decide", line: "Your captains choose"),
            Beginning(id: .everything, name: "Hold everything", line: "Every side, but thin"),
            Beginning(id: .inner, name: "Hold the inner walls", line: "The outer ones will fall"),
            Beginning(id: .out, name: "Go out and hit them", line: "Some may not get back"),
        ]
    }

    static func ending(_ attacker: Bool) -> String {
        attacker ? "Take the keep before dawn, or break their army." : "Hold the keep until dawn, or break their army."
    }

    static let working: Set = ["arrows", "bracing", "mantlets"]

    static func preparations(_ id: Start.Beginning, _ attacker: Bool) -> [String] { wanted(id, attacker).filter(working.contains) }

    private static func wanted(_ id: Start.Beginning, _ attacker: Bool) -> [String] {
        switch id {
        case .decide: return attacker ? ["arrows", "mantlets", "reserve"] : ["arrows", "bracing", "reserve"]
        case .shut: return ["arrows", "guides", "kitchens"]
        case .wear: return ["arrows", "kitchens", "mantlets"]
        case .strike: return ["guides", "mantlets", "sappers"]
        case .everything: return ["arrows", "fires", "oil"]
        case .inner: return ["arrows", "bracing", "oil"]
        case .out: return ["bracing", "caltrops", "fires"]
        }
    }

    let attacking: Bool
    let difficulty: Int
    let seed: UInt64
    private(set) var stage = Stage.council
    private(set) var host: Start.Host
    private(set) var clock = 0.0
    private(set) var idle = 0.0
    private var enemy: Start.Host
    private var settled = false
    private var route: March?
    private var routed: Start.Beginning?
    private var plans: [Start.Beginning: (host: Start.Host, march: Planned<March>)] = [:]
    private let night: Siege.Start
    let berths: [Siege.Berth]
    private let given: Bool
    private let late: Planned<Rollcall>
    private var cues: [Cue] = []
    private var heard = 0

    init(attacking: Bool, difficulty: Int = 1, seed: UInt64, beginning: Start.Beginning? = nil, night: Siege.Start? = nil) {
        var given = night ?? Siege.Start()
        if night == nil { given.seed = seed }
        given.attacker = attacking
        self.night = given
        self.given = night != nil
        late = Planned { [given] in Rollcall(given) }
        self.attacking = attacking
        self.difficulty = min(3, max(0, difficulty))
        self.seed = seed
        berths = given.berths
        enemy = night == nil ? Prelude.scheme(attacker: !attacking, seed: seed, berths: berths) : Prelude.draft(attacker: !attacking, .decide, nil, berths)
        host = Prelude.draft(attacker: attacking, .decide, nil, berths)
        if !(beginning.map { begin($0) } ?? false) { begin(.decide) }
    }

    static func quick(attacking: Bool, difficulty: Int = 1, seed: UInt64, beginning: Start.Beginning? = nil, night: Siege.Start? = nil) -> Prelude {
        let p = Prelude(attacking: attacking, difficulty: difficulty, seed: seed, beginning: beginning, night: night)
        p.skip()
        return p
    }

    var beginnings: [Beginning] { Prelude.beginnings(attacking) }
    var beginning: Beginning { beginnings.first { $0.id == host.beginning }! }
    var ending: String { Prelude.ending(attacking) }
    var captains: [Captain] { host.wings.map { Prelude.captains[$0.captain] } }
    var progress: Double { stage == .battle ? 1 : stage == .approach ? min(1, clock / duration) : 0 }
    var duration: Double { route?.duration ?? Prelude.tuning.shortest }
    var ready: Bool { settled || routed == host.beginning }
    var elapsed: Double { stage == .battle ? 0 : stage == .approach ? min(0, clock - duration) : min(-duration, idle - 3600) }
    var start: Start {
        var mine = host, theirs = enemy
        if !settled {
            let march = marching
            march.settle(&mine, march.duration)
            march.settle(&theirs, march.duration)
        }
        return Start(seed: seed, difficulty: difficulty, playerAttacks: attacking, attackers: attacking ? mine : theirs, defenders: attacking ? theirs : mine)
    }
    @discardableResult func begin(_ id: Start.Beginning) -> Bool {
        guard consider(id), let plan = plans[id] else { return false }
        host = plan.host
        refresh()
        return true
    }

    @discardableResult func consider(_ id: Start.Beginning) -> Bool {
        guard stage == .council, beginnings.contains(where: { $0.id == id }) else { return false }
        guard plans[id] == nil else { return true }
        var dice = Chance(seed &+ 0xB1)
        let mine = Prelude.draft(attacker: attacking, id, id == .strike || id == .out ? Prelude.target(Prelude.pick(attacking, &dice), attacking) : nil, berths)
        let theirs = enemy, attacking = attacking, late = late, keeps = [follows(mine), follows(theirs)]
        plans[id] = (mine, Planned { March(attackers: attacking ? mine : theirs, defenders: attacking ? theirs : mine, playerAttacks: attacking, muster: late.result(waiting: true)!, keeps: attacking ? keeps : [keeps[1], keeps[0]]) })
        return true
    }

    func attacks(_ company: Int) -> Bool { berths.indices.contains(company) && berths[company].attacker }

    private func follows(_ host: Start.Host) -> Bool { given && host.beginning == .decide }

    var coming: String? {
        guard let route else { return nil }
        let waits = route.muster.times.filter { attacks($0.key) == attacking }.map { Int(($0.value / 60).rounded()) }.filter { $0 > 0 }.sorted()
        guard let last = waits.last else { return nil }
        if waits.count == 1 { return "One more company is on the way, about \(last) min behind." }
        return waits[0] == last ? "\(waits.count) more companies are on the way, about \(last) min behind." : "\(waits.count) more companies are on the way. The first is about \(waits[0]) min behind, the last about \(last)."
    }

    func wait() { refresh(waiting: true) }

    private func refresh(waiting: Bool = false) {
        guard !ready, let march = plans[host.beginning]?.march.result(waiting: waiting) else { return }
        route = march
        routed = host.beginning
        if stage == .approach { cues = march.cues }
    }

    private static func pick(_ attacker: Bool, _ dice: inout Chance) -> Site.Spot {
        let gate = dice.next() < 0.6 ? dice.below(3) : 3 + dice.below(3)
        return attacker ? Site.gates[gate].at : Site.zones[1 + dice.below(3)].at
    }

    @discardableResult func advance() -> Bool {
        switch stage {
        case .council:
            stage = .approach
            clock = 0
            heard = 0
            cues = ready ? route?.cues ?? [] : []
            refresh()
        case .approach: skip()
        case .battle: return false
        }
        return true
    }

    @discardableResult func back() -> Bool {
        guard stage == .approach else { return false }
        stage = .council
        clock = 0
        cues = []
        return true
    }

    func skip() {
        guard stage != .battle else { return }
        clock = marching.duration
        interrupt()
    }

    func interrupt() {
        guard stage != .battle else { return }
        cues = []
        heard = 0
        let march = marching
        march.settle(&host, clock)
        march.settle(&enemy, clock)
        settled = true
        stage = .battle
    }

    func step(_ dt: Double) {
        guard dt.isFinite, dt > 0 else { return }
        idle += dt
        refresh()
        guard stage == .approach, ready else { return }
        clock = min(duration, clock + dt)
        if clock >= duration { skip() }
    }

    func takeCues() -> [Cue] {
        var out: [Cue] = []
        while heard < cues.count, cues[heard].time <= clock {
            out.append(cues[heard])
            heard += 1
        }
        return out
    }

    static func target(_ spot: Site.Spot, _ attacker: Bool) -> Start.Target {
        if let b = Site.buildings.first(where: { covers($0, spot.x, spot.z, 2, 2) }) { return Start.Target(at: spot, zone: b.zone, building: b.id) }
        if let g = Site.gates.filter({ hypot($0.at.x - spot.x, $0.at.z - spot.z) < 12 }).min(by: { hypot($0.at.x - spot.x, $0.at.z - spot.z) < hypot($1.at.x - spot.x, $1.at.z - spot.z) }) {
            return Start.Target(at: spot, zone: attacker ? outer(g.id) : inner(g.id), gate: g.id)
        }
        let near = Site.zones.min { hypot($0.at.x - spot.x, $0.at.z - spot.z) - $0.radius < hypot($1.at.x - spot.x, $1.at.z - spot.z) - $1.radius }!
        return Start.Target(at: spot, zone: near.id)
    }

    static func name(_ t: Start.Target) -> String { t.building.map { "the \(Site.buildings[$0].name)" } ?? t.gate.map { "the \(Site.gates[$0].name)" } ?? "the \(Site.zones[t.zone].name)" }

    static func outer(_ gate: Int) -> Int { door(gate).first { !Site.zones[$0].inside } ?? door(gate).first ?? 2 }
    static func inner(_ gate: Int) -> Int { door(gate).last { Site.zones[$0].inside } ?? 12 }
    private static func door(_ gate: Int) -> [Int] { Site.paths.first { $0.gate == gate }.map { [$0.from, $0.to] } ?? [] }

    static func legal(_ t: Task) -> Bool {
        guard Site.zones.indices.contains(t.zone) else { return false }
        if let b = t.building { guard Site.buildings.indices.contains(b), Site.buildings[b].zone == t.zone else { return false } }
        guard let gate = t.gate else { return true }
        return Site.paths.contains { $0.gate == gate && ($0.from == t.zone || $0.to == t.zone) }
    }

    static func draft(attacker: Bool, _ id: Start.Beginning, _ target: Start.Target?, _ berths: [Siege.Berth] = even) -> Start.Host {
        let order = attacker ? [4, 5, 6, 7] : [0, 1, 3, 2]
        var tasks: [Task]
        var held = 3
        var stances: [Site.Side: Start.Stance] = [:]
        func hold(_ zone: Int, _ gate: Int? = nil, _ posture: Start.Posture = .steady) -> Task { Task(act: .hold, zone: zone, posture: posture, gate: gate) }
        func at(_ act: Start.Act, _ gate: Int, _ posture: Start.Posture = .steady) -> Task { Task(act: act, zone: outer(gate), posture: posture, gate: gate) }
        if attacker {
            tasks = [hold(2), hold(1), hold(3), hold(0)]
            switch id {
            case .shut:
                tasks = [at(.blockade, 3), at(.blockade, 1), at(.blockade, 5), at(.blockade, 4)]
                held = -1
            case .wear:
                tasks = [at(.feint, 1, .careful), hold(1), at(.feint, 2, .careful), hold(0)]
            case .strike:
                guard let target else { break }
                let inside = Site.zones[target.zone].inside, south = (0...3).contains(target.zone) || inside
                let blow = Task(act: .attack, zone: inside ? 2 : target.zone, posture: .bold, gate: inside ? 1 : target.gate, building: target.building)
                tasks = [blow, south ? blow : at(.feint, 1, .careful), south ? hold(target.zone == 2 ? 3 : 2) : blow, hold(0)]
            default: break
            }
        } else {
            stances = [.south: .man, .west: .watch, .north: .watch, .east: .watch]
            tasks = [hold(12, 1), hold(13, 2), hold(11, 0), hold(18)]
            switch id {
            case .everything:
                stances = [.south: .man, .west: .man, .north: .man, .east: .man]
                tasks = [hold(16, 4), hold(13, 5), hold(11, 3), hold(12, 1)]
                held = -1
            case .inner:
                stances = [.south: .leave, .west: .leave, .north: .man, .east: .block]
                tasks = [hold(14, 6), hold(15, 7), hold(16, 4), hold(18)]
            case .out:
                guard let target else { break }
                let zone = Site.zones[target.zone].inside ? target.gate.map(outer) ?? 2 : target.zone
                let blow = Task(act: .attack, zone: zone, posture: .bold, gate: nil, building: target.building)
                tasks[0] = blow
                tasks[1] = blow
                tasks[3] = hold(12, 1)
                held = -1
            default: break
            }
        }
        var host = Start.Host(
            attacker: attacker, beginning: id, target: target,
            wings: order.enumerated().map { n, c in Start.Wing(id: n, captain: c, people: captains[c].people, companies: berths.filter { $0.wing == wing(c) }.map(\.id), reserve: n == held, task: tasks[n]) },
            posts: [], columns: [],
            sides: attacker ? [] : Site.Side.allCases.map { Start.SidePlan(side: $0, stance: stances[$0] ?? .watch) },
            preparations: preparations(id, attacker), effects: Start.Effects())
        for wing in host.wings {
            let zone = wing.task.zone
            if attacker ? (0...5).contains(zone) : Site.zones[zone].inside || (1...3).contains(zone) { continue }
            if let way = routes(host, wing, to: zone).first { host.columns.append(column(wing.id, way)) } else { host.wings[wing.id].task = hold(attacker ? 2 : 18) }
        }
        lay(&host)
        equip(&host)
        return host
    }

    private static func column(_ wing: Int, _ way: Route) -> Start.Column {
        Start.Column(wing: wing, zones: way.zones, torches: way.torches, earliest: way.earliest, latest: way.latest, loss: way.loss, energy: way.energy)
    }

    static func path(_ a: Int, _ b: Int) -> Site.Path? {
        Site.paths.first { $0.from == a && $0.to == b || $0.from == b && $0.to == a }
    }

    static func length(_ a: Int, _ b: Int) -> Double {
        let p = Site.zones[a].at, q = Site.zones[b].at
        guard let gate = path(a, b)?.gate else { return hypot(p.x - q.x, p.z - q.z) }
        let g = Site.gates[gate].at
        return hypot(p.x - g.x, p.z - g.z) + hypot(q.x - g.x, q.z - g.z)
    }

    static func route(_ host: Start.Host, _ wing: Start.Wing, _ zones: [Int], torches: Bool) -> Route? {
        guard zones.count > 1 else { return nil }
        let t = tuning, captain = captains[wing.captain], number = max(1, wing.companies.count)
        var time = 0.0, loss = 0.0, tired = 0.0, hidden = 0.0, long = 0.0, squeeze = 0.0
        for (n, pair) in zip(zones, zones.dropFirst()).enumerated() {
            guard let leg = path(pair.0, pair.1) else { return nil }
            let far = length(pair.0, pair.1), steep = leg.pace <= 0.3
            let speed = t.climb * leg.pace * (torches ? 1 : captain.dark) * (leg.pace < 0.9 ? captain.climb : 1)
            if !(host.attacker && n == 0) {
                time += far / speed
                squeeze = max(squeeze, Double(t.soldiers) / max(1, (leg.width / 1.5).rounded(.down)) * 0.9 / speed)
            }
            loss += far * (steep ? 0.0002 : leg.pace <= 0.5 ? 0.00004 : 0)
            tired += far * (1 / leg.pace - 1) * 0.0006 / captain.climb
            hidden += far * leg.hidden
            long += far
        }
        loss *= (torches ? 1 : 1 + 2 * (1 - captain.dark)) * captain.loss * (host.preparations.contains("guides") ? 0.5 : 1)
        time += squeeze * Double(number)
        return Route(zones: zones, earliest: time * 0.85, latest: time * 1.25, loss: loss, energy: max(0.1, 1 - tired), hidden: min(0.95, hidden / max(1, long) + (torches ? 0 : 0.25)), torches: torches)
    }

    static func open(_ host: Start.Host, _ wing: Start.Wing, _ from: Int, _ to: Int) -> Bool {
        guard let leg = path(from, to) else { return false }
        if host.attacker {
            if leg.gate != nil || Site.zones[to].inside { return false }
            return wing.people != .trolls || leg.width >= 6 && Site.zones[to].engines
        }
        guard let gate = leg.gate, gate < 6 else { return true }
        return !host.sides.contains { $0.side == Site.gates[gate].side && $0.stance == .block }
    }

    static func routes(_ host: Start.Host, _ wing: Start.Wing, to goal: Int) -> [Route] {
        let source = host.attacker ? 0 : wing.captain == 0 ? 12 : 13
        guard source != goal, Site.zones.indices.contains(goal), !host.attacker || !Site.zones[goal].inside, !wing.companies.isEmpty else { return [] }
        var found: [[Int]] = []
        func walk(_ way: [Int]) {
            let last = way[way.count - 1]
            if last == goal { found.append(way); return }
            guard way.count < 8 else { return }
            for leg in Site.neighbours(last) {
                let next = leg.from == last ? leg.to : leg.from
                guard !way.contains(next) else { continue }
                if !host.attacker && Site.zones[next].inside && !Site.zones[last].inside && !Site.zones[goal].inside { continue }
                if next != goal && (0...3).contains(next) && (host.attacker || !(0...3).contains(goal)) { continue }
                guard open(host, wing, last, next) else { continue }
                walk(way + [next])
            }
        }
        walk([source])
        let lit = found.compactMap { route(host, wing, $0, torches: true) }.sorted { ($0.latest, $0.zones.count) < ($1.latest, $1.zones.count) }
        guard let quick = lit.first else { return [] }
        let dark = found.compactMap { route(host, wing, $0, torches: false) }.filter { $0.latest <= quick.latest * 3 }.max { $0.hidden < $1.hidden }
        return [quick] + (dark.map { [$0] } ?? [])
    }

    static func covers(_ b: Site.Building, _ x: Double, _ z: Double, _ w: Double, _ d: Double) -> Bool {
        let dx = x - b.at.x, dz = z - b.at.z, c = cos(b.heading), s = sin(b.heading)
        return abs(dx * c - dz * s) < b.width / 2 + w && abs(dx * s + dz * c) < b.depth / 2 + d
    }

    private static func ground(_ host: Start.Host, _ company: Int) -> [Zone] {
        if host.attacker {
            let open = [Zone(1, z: 4...17), Zone(2, z: 4...17), Zone(3, z: 4...17), Zone(0, z: -18...28), Zone(4, z: -20...6)]
            return host.wing(of: company)?.people == .trolls ? open : open + [Zone(5, x: -2...16)]
        }
        return [Zone(11, z: -14...11), Zone(12, z: -12...13), Zone(13, z: -14...11), Zone(14, x: -11...10), Zone(15, x: -12...9),
                      Zone(16, z: -2.5...2.5), Zone(17, z: -9...7), Zone(18, z: -3...3)]
    }

    private static func home(_ host: Start.Host, _ wing: Start.Wing, _ company: Int, _ turn: Int) -> (site: Int, x: Double, z: Double) {
        let g = wing.task, away = host.columns.contains { $0.wing == wing.id }
        if host.attacker {
            if away || g.zone == 0 { return (0, 0, away ? 88 : 66) }
            let zone = (1...5).contains(g.zone) ? g.zone : 2, at = Site.zones[zone].at
            return (zone, at.x, zone < 4 ? 40 : at.z)
        }
        if away { return (12, 0, -28) }
        var gate = (1...3).contains(g.zone) ? g.zone - 1 : g.gate
        if let south = gate, south < 3 {
            let taken = host.wings.filter { $0.id != wing.id }.compactMap { $0.task.gate }
            let free = [south] + (0..<3).filter { $0 != south && !taken.contains($0) }
            gate = free[turn % free.count]
        }
        if let gate, gate < 3 { return (inner(gate), gateX[gate], kind(wing, company) == 0 ? -12 : -13) }
        let at = Site.zones[g.zone].at
        if let gate, gate < 6 { return (g.zone, at.x + (Site.gates[gate].at.x - at.x) * 0.45, at.z + (Site.gates[gate].at.z - at.z) * 0.45) }
        return (g.zone, at.x, at.z)
    }

    private static func lay(_ host: inout Start.Host) {
        host.posts = []
        for wing in host.wings.sorted(by: { ($0.reserve ? 1 : 0, $0.id) < ($1.reserve ? 1 : 0, $1.id) }) {
            let order = wing.companies.sorted { ([1, 2, 0][kind(wing, $0)], $0) < ([1, 2, 0][kind(wing, $1)], $1) }.reversed()
            for (turn, id) in order.enumerated() {
                let want = home(host, wing, id, turn), spots = ground(host, id)
                let at = fit(id, want.x, want.z, spots.filter { $0.site == want.site }, host.posts) ?? fit(id, want.x, want.z, spots, host.posts)!
                host.posts.append(Start.Post(id: id, kind: kind(wing, id), x: at.x, z: at.z))
            }
        }
        host.posts.sort { $0.id < $1.id }
    }

    private static func fit(_ id: Int, _ x: Double, _ z: Double, _ zones: [Zone], _ posts: [Start.Post]) -> (x: Double, z: Double)? {
        let others = posts.filter { $0.id != id }
        func open(_ px: Double, _ pz: Double) -> Bool {
            zones.contains { $0.contains(px, pz) } && !Site.buildings.contains { covers($0, px, pz, 3, 3) } && !Site.course.legs.contains { $0.gap(Site.Spot(px, pz)) < $0.thickness / 2 + 2 } && !others.contains { abs($0.x - px) < spacing.x - 1e-9 && abs($0.z - pz) < spacing.z - 1e-9 }
        }
        var best: (x: Double, z: Double, d: Double)?
        func offer(_ a: Double, _ b: Double) {
            let d = hypot(a - x, b - z)
            if d < (best?.d ?? .infinity) - 1e-9, open(a, b) { best = (a, b, d) }
        }
        offer(x, z)
        for zone in zones {
            let c = zone.nearest(x, z)
            offer(c.x, c.z)
            let xs = [c.x, zone.x.lowerBound, zone.x.upperBound] + others.flatMap { [$0.x - spacing.x, $0.x + spacing.x] }
            let zs = [c.z, zone.z.lowerBound, zone.z.upperBound] + others.flatMap { [$0.z - spacing.z, $0.z + spacing.z] }
            for a in xs { for b in zs { offer(a, b) } }
            for a in stride(from: zone.x.lowerBound, through: zone.x.upperBound, by: 2) {
                for b in stride(from: zone.z.lowerBound, through: zone.z.upperBound, by: 2) { offer(a, b) }
            }
        }
        return best.map { ($0.x, $0.z) }
    }

    private static func equip(_ host: inout Start.Host) {
        for id in host.preparations {
            switch id {
            case "arrows": host.effects.ammunition = 1.5
            case "reserve": host.effects.refill = 0.3
            case "kitchens": host.effects.tiring = 0.75
            case "guides": host.effects.climbLoss = 0.5
            case "mantlets": host.effects.arrowsTaken = 0.8
            case "sappers": host.effects.mine = 0.4
            case "fires": host.effects.arrowPower = 7.0 / 6
            case "bracing": host.effects.gateDamage = 0.8
            case "caltrops": host.effects.fieldPace = 0.5
            case "oil":
                host.effects.oil = 1
                host.effects.oilBurn = 0.22
            default: break
            }
        }
    }

    static func scheme(attacker: Bool, seed: UInt64, berths: [Siege.Berth] = even) -> Start.Host {
        var dice = Chance(seed &+ 0x51)
        let item = beginnings(attacker)[dice.below(4)]
        var host = draft(attacker: attacker, item.id, item.id == .strike || item.id == .out ? target(pick(attacker, &dice), attacker) : nil, berths)
        for i in host.columns.indices {
            guard let wing = host.wings.first(where: { $0.id == host.columns[i].wing }) else { continue }
            let ways = routes(host, wing, to: host.columns[i].zones.last!)
            if !ways.isEmpty { host.columns[i] = column(wing.id, ways[dice.below(ways.count)]) }
        }
        for i in host.posts.indices {
            let p = host.posts[i]
            if let at = fit(p.id, p.x + dice.spread(1.6), p.z + dice.spread(1.6), ground(host, p.id), host.posts), hypot(at.x - p.x, at.z - p.z) < 6 {
                host.posts[i].x = at.x
                host.posts[i].z = at.z
            }
        }
        return host
    }

    private var marching: March {
        wait()
        return route!
    }

    func pose(_ company: Int) -> Pose {
        guard !settled, let route else {
            let side = attacking == attacks(company) ? host : enemy
            return side.posts.first { $0.id == company }.map { Pose(x: $0.x, z: $0.z, moving: side.column(of: company) != nil && route?.muster.waits[company] == nil, here: route.map { !$0.muster.absent.contains(company) } ?? false) } ?? Pose(x: 0, z: 0, moving: false, here: false)
        }
        return route.pose(company, stage == .approach ? clock : 0)
    }

    func officer(_ id: Int, home: (x: Double, z: Double)) -> Pose {
        guard stage != .battle, let route else { return Pose(x: home.x, z: home.z, moving: false) }
        return route.officer(id, home, stage == .approach ? clock : 0)
    }

    func siege() -> Siege.Start {
        let plan = start, stands = late.result(waiting: true)!.spots, courage = Dictionary(night.placements.map { ($0.id, $0.morale) }) { $1 }
        var out = night
        out.difficulty = difficulty
        out.placements = []
        for host in [plan.attackers, plan.defenders] {
            let keeps = follows(host)
            out.placements += host.posts.compactMap { post in
                if keeps, stands[post.id].map({ hypot($0.x - post.x, $0.z - post.z) < 0.01 }) ?? true { return night.placements.first { $0.id == post.id } }
                var made = Siege.Placement(id: post.id, at: Prelude.footing(post.x, post.z, host.attacker))
                if let morale = courage[post.id] { made.morale = morale }
                return made
            }
            if keeps { continue }
            for wing in host.wings {
                let id = Prelude.wing(wing.captain)
                out.intents[id] = Prelude.intent(wing.task, host.columns.first { $0.wing == wing.id }, host.attacker)
                if host.attacker, host.beginning != .decide, let gate = wing.task.gate { out.axes[id] = Siege.axes.firstIndex { $0.gate == gate } }
            }
            out.preparations += Prelude.stores(host, out.tuning)
        }
        return out
    }

    static func wing(_ captain: Int) -> Int { (captain + 4) % 8 }

    private static func intent(_ task: Task, _ column: Start.Column?, _ attacker: Bool) -> Siege.Intent {
        let aim: Siege.Aim = task.building.map { .building($0) } ?? task.gate.map { .gate($0) } ?? .zone(task.zone)
        let posture: Siege.Posture = switch task.act {
        case .hold: .hold
        case .attack: .assault
        case .look: .probe
        case .digIn: .dig
        case .blockade: .blockade
        case .feint: .feint
        case .withdraw: .withdraw
        }
        let manner: Siege.Manner = switch task.posture {
        case .careful: .cautious
        case .steady: .steady
        case .bold: .bold
        }
        var via = column?.zones ?? []
        if !attacker || via.first == 0 { via = Array(via.dropFirst()) }
        if aim == .zone(task.zone) { via = Array(via.dropLast()) }
        return Siege.Intent(aim: aim, posture: posture, via: via, manner: manner, torches: column?.torches == false ? .dark : .some)
    }

    private static func footing(_ x: Double, _ z: Double, _ attacker: Bool) -> Site.Spot {
        let map = Siege.Ground.map
        func open(_ cell: Int) -> Bool { map.code[cell] == 0 && (Siege.ring(Siege.Ground.spot(cell)) == 0) == attacker }
        let cell = Siege.Ground.cell(x, z), at = Site.Spot(x, z)
        if map.code[cell] == 0, (Siege.ring(at) == 0) == attacker { return at }
        return Siege.Ground.nearest(cell, open).map(Siege.Ground.spot) ?? at
    }

    private static func stores(_ host: Start.Host, _ tuning: Siege.Tuning) -> [Siege.Preparation] {
        host.preparations.flatMap { id -> [Siege.Preparation] in
            switch id {
            case "arrows": [.arrows(attacker: host.attacker, tuning.arrows[host.attacker ? 0 : 1] * (host.effects.ammunition - 1))]
            case "mantlets": (0..<3).map { .mantlet(gate: $0, (1 - host.effects.arrowsTaken) / (1 - tuning.mantletCover)) }
            case "bracing": (0..<6).map { .braceGate($0, 1 / host.effects.gateDamage - 1) }
            default: []
            }
        }
    }

    func gateOpen(_ gate: Int) -> Double {
        guard stage != .battle else { return 0 }
        return route?.open(gate, stage == .approach ? clock : 0) ?? 1
    }

    var dusk: Double { stage == .battle ? 0 : 1 - March.ease(0.05, 0.8, progress) }

    func torch(_ company: Int) -> Double {
        guard attacks(company), let route, route.muster.times[company] == nil else { return 0 }
        if let column = (attacking ? host : enemy).column(of: company) { return column.torches ? 1 : 0 }
        let out = duration - 15 + Double(company) * 0.7
        return 1 - March.ease(out, out + 2.5, stage == .council ? 0 : clock)
    }

    var look: Look {
        switch stage {
        case .council:
            let turn = idle / 110 * 2 * .pi, sway = sin(turn * 2)
            return (sin(turn) * 14, -36 + cos(turn) * 26, (attacking ? 0 : .pi) + turn, 0.5 + 0.1 * sway, 168 - 18 * sway)
        case .approach:
            return route?.look(clock) ?? Prelude.overview(attacking)
        case .battle:
            return Prelude.overview(attacking)
        }
    }

    func camera(ground: (Double, Double) -> Double, floor: (Double, Double) -> Double) -> CameraPose {
        let l = look
        return Flight.settle(CameraPose(x: l.x, z: l.z, rise: ground(l.x, l.z), angle: l.angle, pitch: l.pitch, distance: l.distance), ground: ground, floor: floor)
    }

    struct Shot: Equatable {
        let from: SIMD3<Double>
        let to: SIMD3<Double>
        let delay: Double
        let time: Double
    }

    static func shots() -> [Shot] {
        var dice = Chance(913)
        return Site.gates.prefix(3).flatMap { gate -> [Shot] in
            let leg = Site.course.legs[Site.course.gates[gate.id]]
            func place(_ side: Double, _ out: Double) -> Site.Spot {
                Site.Spot(gate.at.x + leg.out.z * side + leg.out.x * out, gate.at.z - leg.out.x * side + leg.out.z * out)
            }
            return (0..<26).map { _ in
                let side = dice.spread(10), p = place(side, -1 + dice.spread(0.5))
                let q = place(side + dice.spread(2), 24 + dice.spread(5))
                return Shot(from: SIMD3(p.x, Site.deck(p, on: leg.wall) + 2.2, p.z), to: SIMD3(q.x, Site.height(q.x, q.z) + 0.25, q.z), delay: dice.next() * 0.7, time: 2.3 + dice.spread(0.15))
            }
        }
    }

    struct Chance {
        private var state: UInt64
        init(_ seed: UInt64) { state = seed }
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
        mutating func below(_ n: Int) -> Int { min(n - 1, Int(next() * Double(n))) }
        mutating func spread(_ r: Double) -> Double { (next() * 2 - 1) * r }
    }
}

private final class Planned<Made>: @unchecked Sendable {
    private let done = DispatchGroup()
    private var made: Made?

    init(_ make: @escaping () -> Made) {
        done.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            self.made = make()
            self.done.leave()
        }
    }

    func result(waiting: Bool) -> Made? {
        if waiting { done.wait() } else if done.wait(timeout: .now()) != .success { return nil }
        return made
    }
}

private struct Rollcall {
    var times: [Int: Double] = [:]
    var absent: Set<Int> = []
    var waits: [Int: Site.Spot] = [:]
    var spots: [Int: Site.Spot] = [:]
    let berths: [Siege.Berth]

    init(_ start: Siege.Start) {
        berths = start.berths
        for u in Siege(start).units {
            if u.hp <= 0 { absent.insert(u.id) } else { spots[u.id] = Site.Spot(u.x, u.z) }
            guard let arrival = start.arrivals[u.id] else { continue }
            times[u.id] = arrival.at
            if u.hp > 0 { waits[u.id] = Site.Spot(u.x, u.z) }
        }
    }
}

private struct March {
    struct Path {
        var points: [(x: Double, z: Double)]
        var leaves: Double
        var pace: Double
        var paces: [Double]? = nil
        var length: Double {
            zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.z - $1.0.z) }
        }
        var arrives: Double {
            guard let paces else { return leaves + length / pace }
            return leaves + zip(zip(points, points.dropFirst()), paces).reduce(0) { $0 + hypot($1.0.1.x - $1.0.0.x, $1.0.1.z - $1.0.0.z) / $1.1 }
        }

        func at(_ time: Double) -> Prelude.Pose {
            let end = points[points.count - 1]
            guard time < arrives else { return Prelude.Pose(x: end.x, z: end.z, moving: false) }
            var left = max(0, time - leaves)
            for (n, (a, b)) in zip(points, points.dropFirst()).enumerated() {
                let d = hypot(b.x - a.x, b.z - a.z) / (paces?[n] ?? pace)
                if left < d { return Prelude.Pose(x: a.x + (b.x - a.x) * left / d, z: a.z + (b.z - a.z) * left / d, moving: time > leaves) }
                left -= d
            }
            return Prelude.Pose(x: end.x, z: end.z, moving: false)
        }
    }

    var paths: [Int: Path] = [:]
    var duration = 0.0
    var closes = [0.0, 0.0, 0.0]
    var attacking: Bool
    let muster: Rollcall
    var cues: [Prelude.Cue] = []

    init(attackers: SiegeStart.Host, defenders: SiegeStart.Host, playerAttacks: Bool, muster: Rollcall, keeps: [Bool]) {
        attacking = playerAttacks
        var muster = muster
        var attackers = attackers, defenders = defenders
        var files: [(id: Int, at: Site.Spot)] = []
        func keep(_ host: inout SiegeStart.Host) {
            for n in host.posts.indices {
                guard let at = muster.spots[host.posts[n].id] else { continue }
                host.posts[n].x = at.x
                host.posts[n].z = at.z
                if host.attacker { if at.z > 0, abs(at.x) <= 66 { files.append((host.posts[n].id, at)) } else { muster.waits[host.posts[n].id] = at } }
            }
        }
        if keeps[0] { keep(&attackers) }
        if keeps[1] { keep(&defenders) }
        self.muster = muster
        attackers.posts.removeAll { post in muster.absent.contains(post.id) || muster.waits[post.id] != nil || files.contains { $0.id == post.id } }
        defenders.posts.removeAll { muster.absent.contains($0.id) || muster.waits[$0.id] != nil }
        let t = Prelude.tuning
        for f in files { paths[f.id] = Path(points: [(f.at.x, f.at.z + t.back), (f.at.x, f.at.z)], leaves: 0, pace: t.pace) }
        let away = Set(attackers.posts.filter { attackers.column(of: $0.id) != nil }.map(\.id))
        let main = attackers.posts.filter { !away.contains($0.id) && abs($0.x) < 50 }
        var ahead: [[SIMD2<Double>]] = []
        for p in main.sorted(by: { ($0.z, abs($0.x), $0.id) < ($1.z, abs($1.x), $1.id) }) {
            var pick: (path: Path, track: [SIMD2<Double>], room: Double, rank: Double)?
            for x in Prelude.gateX + zip(Prelude.gateX, Prelude.gateX.dropFirst()).map({ ($0 + $1) / 2 }) + (p.z > t.crossing ? [p.x] : []) {
                for turn in p.z > t.crossing ? [p.z] : [t.crossing, t.crossing + 5.4] {
                    for k in 0..<14 {
                        let path = Path(points: [(x, max(t.road, p.z) + t.file * 0.5 * Double(k)), (x, turn), (p.x, turn), (p.x, p.z)], leaves: 0, pace: t.pace)
                        let rank = path.arrives + abs(p.x - x) * 0.1
                        if let pick, pick.room >= 0.9, rank >= pick.rank { continue }
                        let way = March.track(path), room = min(0.9, March.room(way, 0, ahead, []))
                        if room > (pick?.room ?? -1) + 1e-6 || room >= 0.9 { pick = (path, way, room, rank) }
                    }
                }
            }
            paths[p.id] = pick!.path
            ahead.append(pick!.track)
        }
        for side in [-1.0, 1.0] {
            let road = side * 56, turn = side < 0 ? 70.0 : Prelude.shore.z
            var z = 76.0, leaves = 0.0
            let rest = attackers.posts.filter { !away.contains($0.id) && $0.x * side >= 50 }
            for p in rest.sorted(by: { ($0.z, $0.id) < ($1.z, $1.id) }) {
                paths[p.id] = Path(points: [(road, z), (road, side > 0 ? p.z : max(turn, p.z)), (p.x, p.z)], leaves: 0, pace: t.pace)
                z += t.file
            }
            func climb(_ c: SiegeStart.Column, _ n: Int) -> Double { t.climb * (Prelude.path(c.zones[n - 1], c.zones[n])?.pace ?? 1) * (c.torches ? 1 : t.dark) }
            let columns = attackers.columns.filter { $0.zones.count > 1 && Site.zones[$0.zones[1]].at.x * side > 0 }
            func first(_ c: SiegeStart.Column) -> Double { c.zones[0] == 0 && c.zones.count > 2 ? climb(c, 2) : t.pace }
            for column in columns.sorted(by: { (first($0), $0.latest) > (first($1), $1.latest) }) {
                for id in attackers.wings.first(where: { $0.id == column.wing })?.companies ?? [] where away.contains(id) {
                    var points = [(x: road, z: z), (x: road, z: turn)], paces = [t.pace]
                    for n in 1..<column.zones.count {
                        let at = Site.zones[column.zones[n]].at
                        points.append((at.x, at.z))
                        paces.append(column.zones[n - 1] == 0 ? t.pace : climb(column, n))
                    }
                    paths[id] = Path(points: points, leaves: leaves, pace: t.pace, paces: paces)
                    z += 8
                    leaves += max(0, 8 / first(column) - 8 / t.pace)
                }
            }
        }
        let marchers = away
        let guardPosts = defenders.posts.sorted { ($0.x, $0.z) < ($1.x, $1.z) }
        var early = Set<Int>()
        var chosen: (room: Double, worst: Int, routes: [(id: Int, path: Path)])
        repeat {
            let ready = guardPosts.filter { $0.z < -24 || early.contains($0.id) }, called = guardPosts.filter { $0.z >= -24 && !early.contains($0.id) }
            var yard: [(x: Double, z: Double)] = []
            for z in [-28.0, -33.5, -22.5] where yard.count < called.count {
                for n in -5...5 {
                    let x = Double(n) * 9
                    if !ready.contains(where: { abs($0.x - x) < 6.2 && abs($0.z - z) < 5.2 }) { yard.append((x, z)) }
                }
            }
            func apart(_ x: Double) -> Double { called.reduce(999.0) { min($0, abs($1.x - x)) } }
            while yard.count > called.count {
                let far = yard.indices.max { apart(yard[$0].x) < apart(yard[$1].x) }!
                yard.remove(at: far)
            }
            yard.sort { ($0.x, $0.z) < ($1.x, $1.z) }
            for p in ready { paths[p.id] = Path(points: [(p.x, p.z), (p.x, p.z)], leaves: 0, pace: t.run) }
            let calls: [(id: Int, points: [(x: Double, z: Double)])] = called.enumerated().map { n, p in
                let from = yard[n]
                return (p.id, [from, (x: p.x, z: p.z)])
            }
            chosen = (-1, -1, [])
            for tilt in [6.0, 1, 14, -2] where chosen.room < 0.8 {
                var waiting = calls
                var routes: [(id: Int, path: Path)] = []
                var set = ready.map { March.track(paths[$0.id]!) }
                var least = 9.0, worst = -1
                while !waiting.isEmpty {
                    var pick = (index: 0, leaves: 6.0, room: -1.0, rank: Double.infinity, way: [(x: Double, z: Double)]())
                    for (n, one) in waiting.enumerated() {
                        let still = waiting.enumerated().filter { $0.offset != n }.map { SIMD2($0.element.points[0].x, $0.element.points[0].z) }
                        let from = one.points[0], next = one.points[1], end = one.points.last!
                        let turns: [[(x: Double, z: Double)]] = [[], [(from.x, next.z)], [(next.x, from.z)], [(from.x, -34), (next.x, -34)], [(from.x, -20), (next.x, -20)]]
                        for (k, turn) in turns.enumerated() {
                            let way = [from] + turn + one.points.dropFirst()
                            let steps = March.track(Path(points: way, leaves: 0, pace: t.run))
                            for wait in stride(from: 6.0, through: 46, by: 2) {
                                let room = March.room(steps, Int(wait / March.beat), set, still)
                                let rank = wait - end.z * tilt + Double(k) * 5
                                let near = min(0.85, room), best = min(0.85, pick.room)
                                if near > best + 1e-6 || (near > best - 1e-6 && rank < pick.rank) { pick = (n, wait, room, rank, way) }
                                if room >= 0.85 { break }
                            }
                        }
                    }
                    let one = waiting.remove(at: pick.index)
                    let path = Path(points: pick.way, leaves: pick.leaves, pace: t.run)
                    set.append(March.track(path))
                    routes.append((one.id, path))
                    if pick.room < least { least = pick.room; worst = one.id }
                }
                if least > chosen.room { chosen = (least, worst, routes) }
            }
            if chosen.room < 0.8 { early.insert(chosen.worst) }
        } while chosen.room < 0.8
        for route in chosen.routes { paths[route.id] = route.path }
        duration = max(keeps[0] ? t.brief : t.shortest, (paths.filter { !marchers.contains($0.key) }.map(\.value.arrives).max() ?? 0) + t.quiet)
        for gate in 0..<3 { closes[gate] = duration * 0.42 + Double(gate) * 2.5 }
        score()
        for (id, at) in muster.waits { paths[id] = Path(points: [(at.x, at.z), (at.x, at.z)], leaves: 0, pace: t.pace) }
        if keeps[0] {
            let wings = Dictionary(grouping: paths.keys.filter { muster.berths[$0].attacker && abs(pose($0, 0).x) <= 66 }) { muster.berths[$0].wing }
            func rank(_ ids: [Int]) -> (Int, Double) { (ids.filter { pose($0, 0).moving || files.map(\.id).contains($0) }.count, -ids.reduce(0) { $0 + abs(pose($1, 0).x) } / Double(ids.count)) }
            lead = wings.sorted { $0.key < $1.key }.map { $0.value.sorted() }.max { rank($0) < rank($1) } ?? []
        }
    }

    private var lead: [Int] = []

    private func heart(_ time: Double) -> Site.Spot {
        let all = lead.map { pose($0, time) }, n = Double(max(1, all.count))
        return Site.Spot(all.reduce(0) { $0 + $1.x } / n, all.reduce(0) { $0 + $1.z } / n)
    }

    private static let samples = 221
    private static let beat = 0.5

    private static func track(_ path: Path) -> [SIMD2<Double>] {
        (0..<samples).map { n in
            let p = path.at(Double(n) * beat)
            return SIMD2(p.x, p.z)
        }
    }

    private static func room(_ way: [SIMD2<Double>], _ shift: Int, _ set: [[SIMD2<Double>]], _ still: [SIMD2<Double>]) -> Double {
        var least = 9.0
        for n in 0..<samples {
            let p = way[max(0, n - shift)]
            for other in set {
                let d = p - other[n]
                least = min(least, max(abs(d.x) / 6, abs(d.y) / 5))
            }
            if n <= shift || p != way[max(0, n - shift - 1)] {
                for q in still {
                    let d = p - q
                    least = min(least, max(abs(d.x) / 6, abs(d.y) / 5))
                }
            }
            if least < 0.3 { return least }
        }
        return least
    }

    private mutating func score() {
        func cue(_ time: Double, _ sound: SoundCue, _ x: Double, _ y: Double, _ z: Double, _ energy: Double) {
            cues.append(Prelude.Cue(time: time, sound: sound, x: x, y: y, z: z, energy: energy))
        }
        func over(_ x: Double, _ z: Double, _ up: Double) -> Double { Site.height(x, z) + up }
        cue(5, .warHorn, 0, over(0, -30, 14), -30, 0.7)
        for (id, path) in paths.sorted(by: { $0.key < $1.key }) {
            var time = path.leaves + 1 + Double(id % 3) * 0.7
            while time < min(path.arrives, duration - 16) {
                let p = path.at(time)
                cue(time, .marchArmor, p.x, over(p.x, p.z, 1), p.z, muster.berths[id].attacker ? 0.55 : 0.4)
                time += 3.6
            }
            if muster.berths[id].place == 0 && muster.berths[id].attacker { if let end = path.points.last, path.arrives < duration { cue(path.arrives + 1, .shieldImpact, end.x, over(end.x, end.z, 1.4), end.z, 0.35) } }
        }
        for gate in 0..<3 {
            let at = Site.gates[gate].at, y = (Site.gateSills[gate] ?? 0) + 2
            cue(closes[gate], .catapultCreak, at.x, y, at.z, 0.5)
            cue(closes[gate] + Prelude.tuning.closing, .ramImpact, at.x, y, at.z, 0.45)
        }
        cue(duration * 0.55, .thunderFar, -120, 80, -260, 0.6)
        cue(duration - 20, .warHorn, 0, over(0, 46, 4), 46, 0.9)
        cue(duration - 15, .warHorn, 0, over(0, -30, 14), -30, 0.8)
        let crown = Site.gates[1].at, leg = Site.course.legs[Site.course.gates[1]]
        let walk = Site.Spot(crown.x - leg.out.x * 2, crown.z - leg.out.z * 2)
        cue(duration, .bowVolley, walk.x, Site.deck(walk, on: leg.wall) + 1.6, walk.z, 0.8)
        cues.sort { ($0.time, $0.x, $0.sound.rawValue) < ($1.time, $1.x, $1.sound.rawValue) }
    }

    func pose(_ id: Int, _ time: Double) -> Prelude.Pose { paths[id]?.at(time) ?? Prelude.Pose(x: 0, z: 0, moving: false, here: false) }

    func officer(_ id: Int, _ home: (x: Double, z: Double), _ time: Double) -> Prelude.Pose {
        guard !muster.berths.filter({ $0.wing == Prelude.wing(id) }).map(\.id).allSatisfy(muster.absent.contains) else { return Prelude.Pose(x: home.x, z: home.z, moving: false, here: false) }
        let t = Prelude.tuning
        if id > 3 {
            let road = Prelude.gateX[min(2, id - 4)], side = road + (id == 7 ? -5.4 : 5.4)
            return Path(points: [(side, t.road + 4), (side, t.crossing + 2), (home.x, home.z)], leaves: 0, pace: t.pace).at(time)
        }
        let gate = Prelude.gateX[min(2, id)] * 0.9 + (id == 3 ? 5.4 : 0)
        let out = Path(points: [home, (gate, -11)], leaves: 8, pace: 1.6)
        let turn = max(out.arrives + 12, closes[min(2, id)] + t.closing + 2)
        return time < turn ? out.at(time) : Path(points: [(gate, -11), home], leaves: turn, pace: 1.6).at(time)
    }

    func open(_ gate: Int, _ time: Double) -> Double {
        1 - March.ease(closes[gate], closes[gate] + Prelude.tuning.closing, time)
    }

    func settle(_ host: inout SiegeStart.Host, _ time: Double) {
        for i in host.posts.indices where !muster.absent.contains(host.posts[i].id) {
            let at = pose(host.posts[i].id, time)
            host.posts[i].x = at.x
            host.posts[i].z = at.z
        }
        for i in host.columns.indices where host.attacker && host.columns[i].zones.first == 0 { host.columns[i].zones.removeFirst() }
    }

    func look(_ time: Double) -> Prelude.Look {
        let east = paths.values.contains { $0.points[0].x > 50 && $0.paces != nil }, west = paths.values.contains { $0.points[0].x < -50 && $0.paces != nil }
        let flank: Prelude.Look = west || !east ? (-62, 52, 0.7, 0.32, 74) : (62, 52, -0.7, 0.32, 74)
        let end = duration - 10
        if attacking, !lead.isEmpty {
            let turn = heart(duration).z < -60 ? Double.pi : 0, shots: [(Double, Double, Double)] = [(0.35, 0.42, 88), (1.1, 0.26, 50), (2.3, 0.2, 38), (1.5, 0.26, 50), (0.6, 0.42, 80)]
            var follow = shots.enumerated().map { n, shot -> Prelude.Look in
                let at = heart(end * Double(n) / Double(shots.count))
                return (at.x, at.z, shot.0 + turn, shot.1, shot.2)
            }
            let last = heart(duration)
            follow.append((last.x * 0.6, last.z * 0.55, turn, 0.62, 135))
            return March.glide(follow, min(1, time / end) * Double(follow.count - 1), loop: false)
        }
        let marks: [Prelude.Look] = attacking
            ? [(0, 34, 0, 0.98, 120), (0, 72, 1.2, 0.3, 70), (4, 64, 2.72, 0.16, 50), (6, 58, 1.75, 0.18, 52), east || west ? flank : (0, 44, 0.75, 0.24, 66), (0, 18, 0.15, 0.5, 110), Prelude.overview(true)]
            : [(0, -44, .pi, 1.08, 132), (0, -14, 3.9, 0.5, 66), (0, -10, 3.5, 0.3, 50), (0, 26, 3.05, 0.22, 56), (0, 40, 2.9, 0.22, 64), (0, 10, 2.7, 0.5, 90), Prelude.overview(false)]
        return March.glide(marks, min(1, time / end) * Double(marks.count - 1), loop: false)
    }

    static func ease(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    static func glide(_ marks: [Prelude.Look], _ place: Double, loop: Bool) -> Prelude.Look {
        let n = marks.count
        let p = loop ? place.truncatingRemainder(dividingBy: Double(n)) : min(Double(n - 1), max(0, place))
        let i = min(loop ? n - 1 : n - 2, Int(p)), f = p - Double(i)
        func mark(_ k: Int) -> Prelude.Look { loop ? marks[(k + n) % n] : marks[min(n - 1, max(0, k))] }
        let a = mark(i - 1), b = mark(i), c = mark(i + 1), d = mark(i + 2)
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            let m = loop || i > 0 ? (c - a) / 2 : 0, k = loop || i < n - 2 ? (d - b) / 2 : 0
            let f2 = f * f, f3 = f2 * f
            return (2 * f3 - 3 * f2 + 1) * b + (f3 - 2 * f2 + f) * m + (3 * f2 - 2 * f3) * c + (f3 - f2) * k
        }
        return (curve(a.x, b.x, c.x, d.x), curve(a.z, b.z, c.z, d.z), curve(a.angle, b.angle, c.angle, d.angle),
                curve(a.pitch, b.pitch, c.pitch, d.pitch), curve(a.distance, b.distance, c.distance, d.distance))
    }
}
