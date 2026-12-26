import Foundation

protocol SiegeModule: AnyObject {
    func restart()
    func save() -> Data?
    func resume(_ data: Data)
}

protocol SiegeClock: SiegeModule { func advance(_ siege: Siege) }
protocol SiegeMover: SiegeModule { func move(_ siege: Siege) }
protocol SiegeStriker: SiegeModule { func hits(_ siege: Siege) -> [Siege.Hit] }
protocol SiegeBooster: SiegeModule { func boost(_ unit: Siege.Unit) -> Siege.Boost }
protocol SiegeHerald: SiegeModule { func events(_ siege: Siege) -> [Siege.Event] }
protocol SiegeOfficers: SiegeModule { func health(_ captain: Int) -> Double? }

protocol SiegeMasonry: SiegeModule {
    func strike(_ hit: Siege.Blow, _ siege: Siege)
    func standing(section: Int) -> Double
    func standing(gate: Int) -> Double
    func standing(building: Int) -> Double
    func mend(gate: Int, by amount: Double)
    func unbar(gate: Int, by amount: Double)
}

protocol SiegeFire: SiegeModule {
    func ignite(_ at: Site.Spot, heat: Double, building: Int?, _ siege: Siege)
    func heat(_ at: Site.Spot) -> Double
    func smoke(_ at: Site.Spot) -> Double
    func away(_ at: Site.Spot) -> Site.Spot?
    func burning(building: Int) -> Double
    func soundness(building: Int) -> Double
    func soundness(gate: Int) -> Double
    func soundness(engine: Int) -> Double
}

final class Siege {
    typealias Spot = Site.Spot

    struct Unit: Codable, Equatable, Sendable {
        var id: Int
        var attacker: Bool
        var kind: Int
        var x = 0.0
        var z = 0.0
        var hp = 1.0
        var target: Int?
        var rallied = 0.0
        var wave = 0
        var fatigue = 0.0
        var ammo = 24
        var reload = 0.0
        var lastShot = -100.0
    }

    struct Hit {
        enum Source: Int, Codable, Sendable { case melee, arrows, ram, shell, officer, machine, climb, fire, weather, camp, sap, fall, smoke }
        enum Target: Equatable { case unit(Int), gate(Int), section(Int) }
        var source: Source
        var attacker: Bool
        var unit: Int?
        var target: Target
        var amount: Double
        var shock = 0.0
    }

    struct Blow {
        enum Target: Equatable { case section(Int), gate(Int), building(Int) }
        let target: Target
        let source: Hit.Source
        let at: Spot
        let y: Double
        let mass: Double
        let speed: Double
        let damage: Double
    }

    enum People: Int, Codable, CaseIterable, Sendable {
        case orcs, goblins, clans, men, elves, dwarves
        var climb: Double { [0.85, 1.4, 1.5, 1, 1.4, 0.8][rawValue] }
        var night: Double { [1, 1.25, 1.1, 1, 1.35, 0.95][rawValue] }
        var melee: Double { [1.06, 0.9, 1, 1, 0.95, 1.08][rawValue] }
        var bows: Double { [0.9, 1, 1, 1, 1.15, 0.9][rawValue] }
        var labour: Double { [1, 1.2, 0.9, 1, 0.85, 1.35][rawValue] }
        var pace: Double { [1, 1.08, 1.05, 1, 1.08, 0.92][rawValue] }
    }

    struct Boost {
        var aura = 1.0
        var power = 1.0
        var shelter = 1.0
    }

    struct Event: Codable, Equatable, Sendable {
        enum Kind: Int, Codable, Sendable { case volley, impact, `break`, death, arrival, rout, rally, line, watch, captain, verdict, ladder, zone, rockfall, engine, fire, building, notice }
        var serial = 0
        var tick = 0
        var kind: Kind
        var source: Hit.Source? = nil
        var side: Bool
        var unit = -1
        var wave = 0
        var target = -1
        var gate = -1
        var section = -1
        var zone = -1
        var building = -1
        var x = 0.0
        var y = 0.0
        var z = 0.0
        var amount = 0.0

        var time: Double { Double(tick) / Siege.rate }
        var urgent: Bool { [.break, .line, .captain, .verdict].contains(kind) || (kind == .notice && amount > 1) }
    }

    struct Dice: Codable, Equatable {
        private var state: UInt64
        init(seed: UInt64, stream: UInt64 = 0) { state = seed &* 0xD1B5_4A32_D192_ED03 ^ stream &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
    }

    enum Posture: Int, Codable, CaseIterable, Sendable { case hold, probe, assault, rest, build, dig, feint, blockade, withdraw }
    enum Manner: Int, Codable, CaseIterable, Sendable { case cautious, steady, bold }
    enum Aim: Codable, Equatable, Sendable { case zone(Int), gate(Int), section(Int), spot(Spot), building(Int) }

    enum Torches: Int, Codable, CaseIterable, Sendable { case dark, some, many }

    struct Front: Codable, Equatable, Sendable { var a: Spot; var b: Spot }

    struct Intent: Codable, Equatable, Sendable {
        var aim: Aim
        var posture: Posture
        var via: [Int] = []
        var manner = Manner.steady
        var lossLimit = 0.35
        var fires = true
        var torches = Torches.some
        var front: Front?
        var door: Int?
    }

    enum Support: Int, Codable, CaseIterable, Sendable { case arrows, surgeons, engineers, engineFire, reserve }
    enum Task: Codable, Equatable, Sendable { case hold(Aim), assault(Aim), rest, repair(gate: Int), move(Spot), garrison(Int), burn(Int), demolish(Int), loophole(Int), dig(Spot), strike(Int) }

    enum Order: Codable, Equatable, Sendable {
        case intent(wing: Int, Intent)
        case then(wing: Int, Intent)
        case support(wing: Int, Support)
        case companies([Int], Task)
        case release([Int])
        case rally(wing: Int)
        case fire(engine: Int, Spot, y: Double)
        case site(engine: Int, zone: Int)
        case reinforce(wing: Int)
        case assign(captain: Int, wing: Int)
        case fallBack(wing: Int)
        case bombard(engines: [Int], Aim)
        case trust(wing: Int)
    }

    enum Point: Equatable, Sendable { case ground(Spot), enemy(Int), gate(Int), section(Int), zone(Int), building(Int) }
    struct Pointing: Equatable, Sendable { let words: String; let hint: String; let orders: [Order]; let refusal: String? }

    struct Wish: Equatable, Sendable {
        let dispatch: Int
        let order: Order
        let wing: Int?
        let companies: [Int]
        let engines: [Int]
        let since: Double
        let progress: Progress
    }

    enum Progress: Codable, Equatable, Sendable { case sent, received, underWay, done, blocked(String), replaced }

    struct Dispatch: Codable, Equatable, Sendable {
        let id: Int
        let attacker: Bool
        let order: Order
        let sentAt: Double
        var arrives: Double
        var progress = Progress.sent
        var tries = 1
        fileprivate(set) var astray = false
        fileprivate(set) var wish = false
        fileprivate(set) var ended: Double?
        fileprivate(set) var since: Double?
        var line = 0
        var closed: Bool {
            switch progress { case .done, .blocked, .replaced: return true; default: return false }
        }
    }

    struct Trigger: Codable, Equatable, Sendable {
        enum Condition: Codable, Equatable, Sendable {
            case gateFalls(Int), wallFalls(Int), zoneFalls(Int), lineFalls(Int), watch(Int), time(Double), captainFalls(Int), wingBelow(Int, Double), enemySeen(Site.Side), encircled
        }
        var condition: Condition
        var orders: [Order]
        var wing: Int?
        var fired = false
    }

    struct Captain: Codable, Equatable, Sendable {
        let id: Int
        let name: String
        let attacker: Bool
        var wing: Int
        var health = 1.0
        var boldness: Double
        var steadiness: Double
        var initiative: Double
        var alive: Bool { health > 0 }
        var surname: String { name.split(separator: " ").last.map(String.init) ?? name }
    }

    struct Next: Codable, Equatable, Sendable { let intent: Intent; let dispatch: Int }

    struct Wing: Codable, Equatable, Sendable {
        let id: Int
        let attacker: Bool
        var name: String
        var captain: Int?
        var intent: Intent
        var brokenUntil = 0.0
        var deputy = false
        var spent = false
        var dispatch: Int?
        var leg = 0
        var formed = false
        var waiting: Double?
        var wish: Int?
        var next: [Next] = []
    }

    enum Job: Int, Codable, Sendable { case hold, march, ram, sap, scale, storm, shoot, rest, repair, shield, flee, garrison, burn, demolish, loophole, dig }

    struct Company: Codable, Equatable, Sendable {
        let id: Int
        let attacker: Bool
        var wing: Int
        let people: People
        var job = Job.hold
        var aim: Aim?
        var goal: Spot
        var post: Int?
        var perch: Int?
        var climb = 0.0
        var glide: Spot?
        var lift = 0.0
        var speed = 0.0
        var foothold = 0.0
        var y = 0.0
        var heading = 0.0
        var cohesion = 1.0
        var gear = true
        var dug = 0.0
        var inside: Int?
        var gone = false
        var morale = 0.8
        var wounded = 0.0
        var routed = false
        var absent = 0.0
        var dispatch: Int?
        var detached = false
        var prey: Int?
        fileprivate(set) var path: [Spot] = []
        fileprivate(set) var pathGoal: Spot?
        fileprivate(set) var pathAge = 0.0
        fileprivate(set) var pathStamp = -1
        fileprivate(set) var stuck = false
        fileprivate(set) var left = 0.0
    }

    struct Contact: Codable, Equatable, Sendable {
        let id: Int
        var kind: Int
        var x: Double
        var z: Double
        var strength: Double
        var seenAt: Double
        var wave: Int
        var perched = false
        var captain = -1
        var scouts = false
    }

    struct Status: Codable, Equatable, Sendable {
        let id: Int
        var wing: Int
        var kind: Int
        var x: Double
        var z: Double
        var strength: Double
        var morale: Double
        var fatigue: Double
        var cohesion: Double
        var ammo: Int
        var routed: Bool
        var seenAt: Double
        var moving = false
        var resting = false
        var perched = false
    }

    struct Report: Codable, Equatable {
        var arrives: Double
        var wing: Int
        var contacts: [Contact]
        var statuses: [Status]
    }

    struct Stock: Codable, Equatable, Sendable {
        var arrows: Double
        var stones: Double
        var timber: Double
        var ladders: Double
        var surgeons = 3
    }

    struct Engine: Codable, Equatable, Sendable {
        let id: Int
        let attacker: Bool
        var at: Spot
        var zone: Int
        var health = 1.0
        var ready = 0.0
        var route: [Int] = []
        var mark: Aim?
        var wish: Int?
    }

    struct Ladder: Codable, Equatable, Sendable {
        let id: Int
        let wall: Int
        let at: Spot
        var raised = 0.0
        var health = 1.0
        var idle = 0.0
        var up: Bool { raised >= 1 }
    }

    struct Place: Codable, Equatable, Sendable {
        let id: Int
        var holder: Bool?
        var loopholes = 0.0
        var fire = 0.0
        var standing = 1.0
        var stores = 6.0
        var kindled = 0.0
        var usable: Bool { standing > 0.35 }
    }

    struct Scorch: Codable, Equatable, Sendable {
        var buildings = [Double](repeating: 1, count: Site.buildings.count)
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var engines: [Int: Double] = [:]
    }

    struct Shell: Codable, Equatable, Sendable { let attacker: Bool; let engine: Int; let x, y, z, lands: Double }

    struct Section: Sendable {
        let id: Int
        let wall: Int
        let at: Spot
    }

    struct Known: Codable, Equatable, Sendable {
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var sections = [Double](repeating: 1, count: Siege.sections.count)
        var control = Siege.opening
        var seenAt = [Double](repeating: 0, count: Site.zones.count)
        var places = Site.buildings.map { Place(id: $0.id) }
    }

    struct Options: Codable, Equatable, Sendable {
        var orderDelay = 0.0
        var reportAge = 1.0
        var instantOrders: Bool { orderDelay <= 0 }
        var fullSight: Bool { reportAge <= 0 }
    }

    struct Placement: Codable, Equatable, Sendable { var id: Int; var at: Spot; var morale = 0.8 }

    enum Preparation: Codable, Equatable, Sendable {
        case mantlet(gate: Int, Double), braceGate(Int, Double), thickenWall(section: Int, Double)
        case arrows(attacker: Bool, Double), stones(attacker: Bool, Double), timber(attacker: Bool, Double), ladders(Double), spirit(attacker: Bool, Double)
        case scouted(attacker: Bool), engine(attacker: Bool, zone: Int)
    }

    struct Temper: Codable, Equatable, Sendable { var boldness, steadiness, initiative: Double }
    struct Arrival: Codable, Equatable, Sendable { var at: Double; var from: Spot }

    struct Start: Codable, Equatable, Sendable {
        var attacker = true
        var difficulty = 1
        var seed: UInt64 = 1
        var tuning = Tuning.night
        var options = Options()
        var placements: [Placement] = []
        var preparations: [Preparation] = []
        var intents: [Int: Intent] = [:]
        var triggers: [Trigger] = []
        var enemyTriggers: [Trigger] = []
        var led = true
        var rival = true
        var fates: [Int: Double] = [:]
        var tempers: [Int: Temper] = [:]
        var peoples: [Int: People] = [:]
        var arrivals: [Int: Arrival] = [:]
        var gates: [Int: Double] = [:]
        var sections: [Int: Double] = [:]
        var holders: [Int: Bool] = [:]
        var axes: [Int: Int] = [:]
        var spare: [Int: Int] = [:]
        var storm: [Double] = []
    }

    struct Picture: Sendable {
        let attacker: Bool
        let time: Double
        let watch: Int
        let lull: Bool
        let line: Int
        let known: Known
        let contacts: [Contact]
        let companies: [Status]
        let wings: [Wing]
        let stock: Stock
        let engines: [Engine]
        let shut: [Int]
        let readyReserves: Int
        let axes: [Int: Int]
        let spare: [Int: Int]
        let captains: [Int: Temper]
        let tuning: Tuning
        func confidence(_ age: Double) -> Double { max(0, 1 - age / tuning.sightMemory) }
        func open(_ gate: Int) -> Bool { known.gates[gate] <= 0 }
    }

    struct Mind: Codable, Equatable {
        var axis: [Int: Int] = [:]
        var since: [Int: Double] = [:]
        var mark: [Int: Double] = [:]
        var failures = [Double](repeating: 0, count: 6)
        var sent: [Int: Intent] = [:]
        var sentAt: [Int: Double] = [:]
        var away: [Int: Double] = [:]
        var changes = 0
        var nextThink = 0.0
        var rallyAt = 0.0
        var roll = 0.0
        var begun = false
        var picket = false
        var resting: [Int: Bool] = [:]
        var fixed: [Int: Double] = [:]
    }

    struct Offer: Equatable, Sendable { let support: Support; let seconds: Double; let left: Int; let refusal: String? }
    enum Outcome: Int, Sendable { case unknown, likely, even, unlikely }

    struct Journey: Equatable, Sendable {
        let route: [Spot]
        let seconds: Double
        let distance: Double
        let climb: Double
        let exposed: Double
        let losses: Double
        let fatigue: Double
        let cohesion: Double
    }

    struct Preview: Equatable, Sendable {
        let title: String
        let delay: Double
        let journey: Journey?
        let outcome: Outcome
        let words: String
        let refusal: String?
    }

    enum Condition: String, CaseIterable, Sendable {
        case breaking = "Breaking", captainDown = "Captain down", stopped = "Stopped", surrounded = "Nearly surrounded", outOfArrows = "Out of arrows"
        case fighting = "Fighting", exhausted = "Exhausted", tired = "Tired", marching = "Marching", resting = "Resting", ready = "Ready"
    }

    struct Sighting: Equatable, Sendable {
        let at: Spot
        let ids: [Int]
        let age: Double
        let size: String
        let confidence: String
        let source: String
    }

    struct Choice: Codable, Equatable, Sendable { let label: String; let orders: [Order] }

    struct Notice: Codable, Equatable, Sendable {
        enum Kind: Int, Codable, Sendable { case news, warning, urgent, question }
        let id: Int
        let attacker: Bool
        let kind: Kind
        let at: Double
        let arrives: Double
        let wing: Int?
        let x: Double
        let z: Double
        let words: String
        var choices: [Choice] = []
        var fallback = 0
        var until = 0.0
        var answer: Int?
        var told = false
    }

    enum Ending: Codable, Equatable, Sendable { case keepTaken, dawn, destroyed(attacker: Bool), withdrawn(attacker: Bool) }

    struct Step: Codable, Equatable, Sendable {
        let watch: Int
        var ids: [Int]
        var reverse: [Order]
        var triggers: [Trigger]?
    }

    struct Aid: Codable, Equatable, Sendable { let wing: Int; let support: Support; let until: Double }

    struct Night: Codable, Equatable {
        var ticks = 0
        var line = 0
        var gates = [Double](repeating: 1, count: Site.gates.count)
        var sections = [Double](repeating: 1, count: Siege.sections.count)
        var braces = [Double](repeating: 1, count: Site.gates.count)
        var thick = [Double](repeating: 1, count: Siege.sections.count)
        var mantlets = [Double](repeating: 0, count: Site.gates.count)
        var control = Siege.opening
        var shut: [Int: Double] = [:]
        var storm = 0.3
        var places = Site.buildings.map { Place(id: $0.id) }
        var scorch = Scorch()
        var wind = 0.0
        var encircled = 0.0
        var ladders: [Ladder] = []
        var nextLadder = 0
        var engines: [Engine] = []
        var companies: [Company] = []
        var wings: [Wing] = []
        var captains: [Captain] = []
        var stock: [Stock] = []
        var pool = [0, 0]
        var ready = [0, 0]
        var released = [0, 0]
        var draft = [0.0, 0.0]
        var haste = [0.0, 0.0]
        var late: [Int: Arrival] = [:]
        var priority: [Int?] = [nil, nil]
        var shells: [Shell] = []
        var rallyReady = [0.0, 0.0]
        var dispatches: [Dispatch] = []
        var nextDispatch = 0
        var triggers: [[Trigger]] = [[], []]
        var reports: [[Report]] = [[], []]
        var contacts: [[Contact]] = [[], []]
        var statuses: [[Status]] = [[], []]
        var known = [Known(), Known()]
        var minds = [Mind(), Mind()]
        var commanded = [true, true]
        var dice = Dice(seed: 1)
        var serial = 0
        var topology = 0
        var steps: [Step] = []
        var aid: [Aid] = []
        var notices: [Notice] = []
        var nextNotice = 0
        var told: [String: Double] = [:]
        var seen: [[Bool]] = [[], []]
        var home = [0.0, 0]
        var ending: Ending?
    }

    struct Save: Codable {
        var version = 2
        var start: Start
        var night: Night
        var units: [Unit]
        var winner: Bool?
        var modules: [Data?]
    }

    static let rate = 60.0
    static let frameLimit = 8
    static let beat = 6
    static let lineNames = ["Outer field", "Outer wall", "Wards", "Terraces", "Keep"]
    static let wingCount = 4
    static let half = 12
    static let companySize = 80
    static let kinds = ["The foot", "The archers", "The engineers"]
    static let keepZone = 17
    static let reach = 6.4
    static let opening: [Double] = Site.zones.map { $0.inside ? -1 : $0.id < 4 ? 1 : 0 }

    static let sections: [Section] = {
        let marks: [[Double]] = [[29.0 / 88, 59.0 / 88], [0.3, 0.55], [0.3, 0.7], [0.2, 0.4, 0.8], [0.35, 0.7], [0.6, 0.85], [0.38, 0.62], [0.2, 0.8], [0.5], [0.75], [0.5]]
        var out: [Section] = []
        for w in Site.walls {
            for t in marks[w.id] { out.append(Section(id: out.count, wall: w.id, at: Spot(w.from.x + (w.to.x - w.from.x) * t, w.from.z + (w.to.z - w.from.z) * t))) }
        }
        return out
    }()

    let start: Start
    private(set) var units: [Unit] = []
    private(set) var winner: Bool?
    private(set) var night = Night()
    private(set) var strays = 0
    let ground: Ground

    private(set) var modules: [SiegeModule] = []
    private var masonry: SiegeMasonry?
    private var fires: [SiegeFire] = []
    private var buffer: [Event] = []
    private var known: [Double] = []
    private var debt = 0.0
    private var boosts: [Boost] = []
    private var regions: [Int32] = []
    private var regionStamp = -1

    init(_ start: Start = Start(), modules: [SiegeModule] = []) {
        self.start = start
        ground = Ground()
        self.modules = modules
        masonry = modules.lazy.compactMap { $0 as? SiegeMasonry }.first
        fires = modules.compactMap { $0 as? SiegeFire }
        buffer.reserveCapacity(2048)
        begin()
    }

    convenience init(resuming data: Data, modules: [SiegeModule] = []) throws {
        let save = try JSONDecoder().decode(Save.self, from: data)
        self.init(save.start, modules: modules)
        night = save.night
        units = save.units
        winner = save.winner
        for (module, data) in zip(modules, save.modules) { if let data { module.resume(data) } }
        known = units.map(\.hp)
        buffer.removeAll(keepingCapacity: true)
    }

    var tuning: Tuning { start.tuning }
    var clock: Double { Double(night.ticks) / Siege.rate }
    var watch: Int { min(tuning.lulls.count - 1, Int(clock / tuning.watch)) }
    var lull: Bool {
        let t = clock - Double(watch) * tuning.watch
        return t >= tuning.lulls[watch].from && t < tuning.lulls[watch].to
    }
    var spectating: Bool {
        get { night.commanded[start.attacker ? 0 : 1] }
        set { night.commanded[start.attacker ? 0 : 1] = newValue }
    }

    struct Moment {
        fileprivate let night: Night
        fileprivate let units: [Unit]
        fileprivate let known: [Double]
        fileprivate let buffer: [Event]
        fileprivate let debt: Double
        fileprivate let winner: Bool?
        let ticks: Int
    }

    func moment() -> Moment { Moment(night: night, units: units, known: known, buffer: buffer, debt: debt, winner: winner, ticks: night.ticks) }

    func rewind(_ m: Moment) -> Bool {
        guard m.ticks == night.ticks else { return false }
        night = m.night
        units = m.units
        known = m.known
        buffer = m.buffer
        debt = m.debt
        winner = m.winner
        regionStamp = -1
        return true
    }

    func save() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Save(start: start, night: night, units: units, winner: winner, modules: modules.map { $0.save() }))
    }

    var digest: UInt64 { (try? save()).map { Siege.digest($0) } ?? 0 }

    static func digest(_ data: Data) -> UInt64 {
        data.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    func restart() {
        winner = nil
        buffer.removeAll(keepingCapacity: true)
        debt = 0
        strays = 0
        boosts = []
        modules.forEach { $0.restart() }
        begin()
    }

    @discardableResult
    func send(_ order: Order) -> Int? { send([order]).first ?? nil }

    @discardableResult
    func send(_ orders: [Order]) -> [Int?] {
        let reverse = orders.flatMap { self.reverse($0) }
        let before = night.nextDispatch
        let ids = orders.map { send($0, from: start.attacker) }
        let fresh = ids.compactMap { $0 }.filter { $0 >= before }
        if !fresh.isEmpty { record(Step(watch: watch, ids: fresh, reverse: reverse)) }
        return ids
    }

    @discardableResult
    func send(_ order: Order, for attacker: Bool) -> Int? { attacker == start.attacker ? send(order) : send(order, from: attacker) }

    var wishes: [Wish] {
        let live = night.dispatches.filter { d in
            d.attacker == start.attacker && d.wish && (d.progress == .sent || night.wings.contains { $0.wish == d.id } || night.engines.contains { $0.wish == d.id } || night.companies.contains { $0.dispatch == d.id && $0.detached })
        }
        return live.map { d in
            var engines: [Int] = []
            if case .bombard(let e, _) = d.order { engines = e }
            var crew = night.companies.filter { $0.dispatch == d.id && $0.detached }.map(\.id)
            if let w = d.order.wing { crew = night.companies.filter { $0.wing == w && !$0.detached && !$0.gone }.map(\.id) } else if crew.isEmpty, case .companies(let ids, _) = d.order { crew = ids }
            return Wish(dispatch: d.id, order: d.order, wing: d.order.wing, companies: crew, engines: engines, since: d.sentAt, progress: d.progress)
        }
    }

    func feet(_ id: Int) -> Double { night.companies[id].y + night.companies[id].lift }

    func led(_ wing: Int) -> Bool { night.wings.indices.contains(wing) && night.commanded[army(night.wings[wing].attacker)] && !wished(wing) }

    var ending: Ending? { night.ending }
    func survivors(_ attacker: Bool) -> Int {
        let up = units.filter { $0.attacker == attacker && $0.hp > 0 }.reduce(0) { $0 + $1.hp }
        return Int(((up + night.home[army(attacker)] + Double(night.pool[army(attacker)] + night.ready[army(attacker)]) + night.draft[army(attacker)] + Double(night.late.keys.filter { units[$0].attacker == attacker }.count)) * Double(Siege.companySize)).rounded())
    }

    func delay(_ order: Order) -> Double { delay(order, start.attacker) }

    @discardableResult
    func arm(_ trigger: Trigger, for attacker: Bool) -> Bool {
        if attacker == start.attacker { return arm(trigger) }
        guard trigger.orders.allSatisfy({ refusal($0, attacker, later: true) == nil }) else { return false }
        night.triggers[army(attacker)].append(trigger)
        return true
    }

    @discardableResult
    func arm(_ trigger: Trigger) -> Bool {
        let side = army(start.attacker)
        guard trigger.orders.allSatisfy({ refusal($0, start.attacker, later: true) == nil }), trigger.wing == nil || standing(trigger.wing!).count < 3 else { return false }
        record(Step(watch: watch, ids: [], reverse: [], triggers: night.triggers[side]))
        night.triggers[side].append(trigger)
        return true
    }

    func disarm(wing: Int? = nil) {
        let side = army(start.attacker)
        record(Step(watch: watch, ids: [], reverse: [], triggers: night.triggers[side]))
        night.triggers[side].removeAll { !$0.fired && (wing == nil || $0.wing == wing) }
    }

    func standing(_ wing: Int) -> [Trigger] { night.triggers[army(start.attacker)].filter { $0.wing == wing && !$0.fired } }

    var picture: Picture { picture(start.attacker) }
    var dispatches: [Dispatch] { night.dispatches.filter { $0.attacker == start.attacker } }
    var wings: [Wing] { night.wings.filter { $0.attacker == start.attacker } }
    var notices: [Notice] { night.notices.filter { $0.attacker == start.attacker && $0.told } }

    func commandBroken(_ wing: Int) -> Bool { night.wings[wing].brokenUntil > clock }

    func shotWait(_ attacker: Bool) -> Double {
        let now = clock
        return night.engines.filter { $0.attacker == attacker && $0.health > 0 && $0.route.isEmpty }.map { max(0, $0.ready - now) }.min() ?? .infinity
    }

    func drain() -> [Event] {
        let copy = buffer.withUnsafeBufferPointer { Array($0) }
        buffer.removeAll(keepingCapacity: true)
        return copy
    }

    func advance(_ seconds: Double, speed: Double = 1) -> (ticks: Int, urgent: Bool) {
        let span = seconds * speed
        guard span.isFinite, span > 0, winner == nil else { return (0, false) }
        debt += span
        var count = 0
        while debt + 1e-9 >= 1 / Siege.rate, count < Siege.frameLimit, winner == nil {
            debt = max(0, debt - 1 / Siege.rate)
            let before = buffer.count
            tick()
            count += 1
            if buffer[before...].contains(where: \.urgent) { return (count, true) }
        }
        return (count, false)
    }

    func tick() {
        guard winner == nil else { return }
        night.ticks += 1
        for case let module as SiegeClock in modules { module.advance(self) }
        let slow = night.ticks % Siege.beat == 0
        for i in units.indices {
            units[i].rallied = max(0, units[i].rallied - 1 / Siege.rate)
            units[i].reload = max(0, units[i].reload - 1 / Siege.rate)
        }
        if night.ticks % Int(Siege.rate) == 1 {
            turnWatch()
            reinforce()
            look()
            serveEngines()
            blaze()
            contest()
        }
        relay()
        lead()
        if slow {
            recover(Double(Siege.beat) / Siege.rate)
            aim()
        }
        march()
        for case let module as SiegeMover in modules { module.move(self) }
        fight()
        for case let module as SiegeHerald in modules { for event in module.events(self) { emit(event) } }
    }

    func spend(_ attacker: Bool, share: Double) {
        guard share.isFinite, share > 0 else { return }
        let left = max(0, 1 - share), side = army(attacker)
        night.stock[side].arrows *= left
        night.stock[side].stones *= left
        night.stock[side].timber *= left
    }

    func hasten(_ attacker: Bool, by seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        night.haste[army(attacker)] = min(240, night.haste[army(attacker)] + seconds)
    }

    func shift(_ id: Int, to at: Spot, fatigue: Double = 0) {
        guard units.indices.contains(id), units[id].hp > 0, at.x.isFinite, at.z.isFinite, fatigue.isFinite else { return }
        nudge(id, at.x - units[id].x, at.z - units[id].z)
        units[id].fatigue = min(1, max(0, units[id].fatigue + fatigue))
    }
}

extension Siege {
    struct Tuning: Codable, Equatable, Sendable {
        struct Lull: Codable, Equatable, Sendable { var from: Double; var to: Double }

        var watch = 600.0
        var lulls = [Lull(from: 440, to: 600), Lull(from: 440, to: 600), Lull(from: 440, to: 600), Lull(from: 440, to: 600), Lull(from: 200, to: 300)]
        var marchPace = [1.15, 1.2, 0.95]
        var chargePace = 1.5
        var routPace = 2.4
        var separation = 0.8
        var quicken = 0.9
        var turnRate = 1.2
        var glidePace = 1.0
        var liftPace = 1.3
        var push = 0.05
        var attackMelee = [[0.0035, 0.0051, 0.0032], [0.0014, 0.0032, 0.0011], [0.0028, 0.0037, 0.0027]]
        var defendMelee = [[0.0035, 0.0051, 0.0032], [0.0014, 0.0032, 0.0011], [0.0028, 0.0037, 0.0027]]
        var attackArrows = [0.0100, 0.0120, 0.0070]
        var defendArrows = [0.0090, 0.0110, 0.0050]
        var bowRange = 34.0
        var bowHeight = 0.9
        var bowReload = 9.0
        var quiver = 24
        var refill = 5.0
        var refillReach = 90.0
        var wallCover = 0.45
        var heightPower = 0.03
        var rallyPower = 1.2
        var rallyMorale = 0.2
        var rallyTime = 40.0
        var rallyWait = 120.0
        var gateRam = 1.0 / 420
        var gateAxe = 1.0 / 1500
        var gateTough = [1.0, 1, 1, 0.45, 0.9, 0.5, 0.4, 0.4, 1.2, 0.5]
        var unbar = 1.0 / 40
        var sapWall = 1.0 / 600
        var ladderRaise = 1.0 / 70
        var ladderThrow = 1.0 / 90
        var ladderClimb = 30.0
        var ladderHarm = 0.0008
        var footholdTime = 45.0
        var footholdPower = 0.65
        var stairs = 10.0
        var shellReload = 50.0
        var shellSpeed = 30.0
        var shellRange = 105.0
        var shellCompany = 0.07
        var shellRadius = 6.5
        var shellShock = 0.10
        var shellGate = 0.035
        var shellWall = 0.08
        var shellHouse = 0.06
        var shellMass = 90.0
        var shellImpact = 45.0
        var enginePace = 0.55
        var engineLoss = 1.0 / 45
        var repairGate = 1.0 / 500
        var repairUnderAttack = 0.3
        var repairWall = 1.0 / 900
        var raiseMantlet = 1.0 / 150
        var repairTimber = 12.0
        var mantletCover = 0.6
        var fightFatigue = 1.0 / 260
        var workEffort = 0.6
        var marchFatigue = 1.0 / 1500
        var climbFatigue = 4.0
        var restFatigue = 1.0 / 170
        var standFatigue = 1.0 / 420
        var fatiguePower = 0.4
        var cohesionPower = 0.45
        var formUp = 1.0 / 60
        var stringOut = 1.0 / 140
        var fall = 0.00022
        var armour = [1.0, 0.6, 1.9]
        var darkRisk = 1.7
        var stormRisk = 1.4
        var darkPace = 0.75
        var climbLight = [1.7, 1.9, 0.9]
        var rockfall = 0.35
        var rockfallTime = 480.0
        var lossMorale = 1.0
        var outnumberedMorale = 0.0008
        var flankedMorale = 0.0010
        var routShock = 0.06
        var lineMorale = 0.10
        var victoryMorale = 0.08
        var restMorale = 0.0035
        var standMorale = 0.0012
        var breakAt = 0.22
        var steadyAt = 0.55
        var brokenStrength = 0.12
        var woundedShare = 0.55
        var tendRate = 0.0007
        var captureTime = 60.0
        var keepTime = 110.0
        var reserves = [12, 8]
        var reinforcements = [3, 2]
        var fillRate = 1.0 / 150
        var musterTime = 25.0
        var reinforcementShift = [[-60.0, 60], [0, 0], [60, -60]]
        var arrows = [26.0, 22]
        var stones = [36.0, 26]
        var timber = [16.0, 18]
        var ladders = 7.0
        var watchSupply = 0.4
        var sight = 46.0
        var sightHeight = 1.2
        var torchSight = 80.0
        var gateWatch = 0.75
        var stormSight = 0.35
        var sightMemory = 90.0
        var forget = 900.0
        var wishHold = 240.0
        var wishProof = 60.0
        var wishQuiet = 600.0
        var wishLimit = 900.0
        var musterWait = 90.0
        var resolve = 240.0
        var patience = [1.35, 1.2, 1.1]
        var thinkEvery = [24.0, 15, 9]
        var captainEvery = 3.0
        var reportEvery = 8.0
        var signalBase = 3.0
        var signalSpeed = 5.0
        var signalClimb = 2.5
        var nearPost = 14.0
        var nightDelay = 1.4
        var noiseDelay = 1.3
        var brokenDelay = 2.0
        var runnerLoss = 0.04
        var supportCarry = 45.0
        var supportTime = 180.0
        var noticeRepeat = 60.0
        var answerTime = 45.0
        var deputyAfter = 75.0
        var captainShock = 0.08
        var captainRisk = 0.5
        var captainAura = 0.0006
        var moduleScale = 0.055
        var burnRate = 1.0 / 240
        var burnHarm = 0.0035
        var smokeReach = 26.0
        var smokeHarm = 0.0002
        var ignite = 1.0 / 45
        var torchHeat = 150.0
        var heatHarm = 0.08
        var heatShy = 0.15
        var demolish = 1.0 / 240
        var loophole = 1.0 / 120
        var houseCover = 0.55
        var digRate = 1.0 / 150
        var digCover = 0.5
        var blockadeTime = 240.0
        var blockadeMorale = 0.0006

        static let night = Tuning()
        var length: Double { watch * Double(lulls.count) }
    }

    final class Ground {
        static let step = 3.0
        static let columns = Int((Site.east - Site.west) / step) + 1
        static let rows = Int((Site.south - Site.north) / step) + 1
        static let gateCode = 10, sectionCode = 30

        static let map = Map()

        final class Map: Sendable {
            let code: [UInt8]
            let height: [Double]
            let rough: [Double]
            let climb: [Bool]
            let hide: [Double]
            let road: [Bool]

            init() {
                let n = Ground.columns * Ground.rows, lines = Site.paths.map(Siege.line)
                var height = [Double](repeating: 0, count: n), rough = height, hide = height
                var code = [UInt8](repeating: 0, count: n), climb = [Bool](repeating: false, count: n), road = [Bool](repeating: false, count: n)
                for i in 0..<n { let p = Ground.spot(i); height[i] = Site.height(p.x, p.z) }
                for i in 0..<n {
                    let p = Ground.spot(i), c = i % Ground.columns, r = i / Ground.columns
                    let e = height[r * Ground.columns + min(Ground.columns - 1, c + 1)] - height[r * Ground.columns + max(0, c - 1)]
                    let s = height[min(Ground.rows - 1, r + 1) * Ground.columns + c] - height[max(0, r - 1) * Ground.columns + c]
                    let slope = hypot(e, s) / (2 * Ground.step)
                    let inside = Siege.ring(p) > 0
                    rough[i] = inside ? 0.9 : slope < 0.15 ? 0.8 : slope < 0.5 ? 0.5 : 0.28
                    climb[i] = !inside && slope > 0.55
                    if slope > 1.5, !inside { code[i] = 1 }
                    for zone in Site.zones where hypot(p.x - zone.at.x, p.z - zone.at.z) <= zone.radius && zone.inside == inside {
                        hide[i] = max(hide[i], zone.cover)
                        if zone.id < 19 { rough[i] = max(rough[i], 1 - zone.cover * 0.5); climb[i] = false }
                        if code[i] == 1 { code[i] = 0 }
                    }
                    for (path, line) in zip(Site.paths, lines) {
                        guard zip(line, line.dropFirst()).contains(where: { Site.distance(p, $0, $1) <= max(2.6, path.width / 2) }) else { continue }
                        let wild = path.from >= 19 || path.to >= 19
                        rough[i] = wild || path.gate == nil && !inside ? (road[i] ? max(rough[i], path.pace) : path.pace) : max(rough[i], path.pace)
                        climb[i] = wild
                        road[i] = path.pace < 1
                        if !inside { hide[i] = max(hide[i], path.hidden) }
                        if code[i] == 1 { code[i] = 0 }
                    }
                    for wall in Site.walls where Site.distance(p, wall.from, wall.to) <= max(2.2, wall.thickness / 2 + 0.4) {
                        code[i] = 2
                        climb[i] = false
                        rough[i] = 0.5
                        for section in Siege.sections where section.wall == wall.id && hypot(p.x - section.at.x, p.z - section.at.z) <= 4 { code[i] = UInt8(Ground.sectionCode + section.id) }
                        for gate in Site.gates where gate.ring == wall.ring && hypot(p.x - gate.at.x, p.z - gate.at.z) <= max(2.7, gate.width / 2 + 0.6) { code[i] = UInt8(Ground.gateCode + gate.id) }
                    }
                }
                (self.code, self.height, self.rough, self.climb, self.hide, self.road) = (code, height, rough, climb, hide, road)
            }
        }

        static func cell(_ x: Double, _ z: Double) -> Int {
            let c = min(columns - 1, max(0, Int(((x - Site.west) / step).rounded()))), r = min(rows - 1, max(0, Int(((z - Site.north) / step).rounded())))
            return r * columns + c
        }
        static func spot(_ i: Int) -> Spot { Spot(Site.west + Double(i % columns) * step, Site.north + Double(i / columns) * step) }

        static func height(_ x: Double, _ z: Double) -> Double {
            let fx = min(Double(columns) - 1.001, max(0, (x - Site.west) / step)), fz = min(Double(rows) - 1.001, max(0, (z - Site.north) / step))
            let c = Int(fx), r = Int(fz), u = fx - Double(c), v = fz - Double(r), h = map.height, i = r * columns + c
            return (h[i] * (1 - u) + h[i + 1] * u) * (1 - v) + (h[i + columns] * (1 - u) + h[i + columns + 1] * u) * v
        }

        private var cost = [Double](repeating: .infinity, count: columns * rows)
        private var came = [Int32](repeating: -1, count: columns * rows)
        private var mark = [Int32](repeating: 0, count: columns * rows)
        private var round: Int32 = 0
        private var heap: [(f: Double, i: Int32)] = []

        static func pace(_ from: Int, _ to: Int, _ run: Double) -> Double {
            let rise = (map.height[to] - map.height[from]) / run
            return ease(to, rise)
        }

        static func ease(_ cell: Int, _ rise: Double) -> Double {
            map.road[cell] ? map.rough[cell] : map.rough[cell] / (1 + min(0.7, max(0, rise)) * 1.4 + min(0.7, max(0, -rise)) * 0.5)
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
            let top = heap[0]
            let last = heap.removeLast()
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

        static func nearest(_ i: Int, _ open: (Int) -> Bool) -> Int? {
            if open(i) { return i }
            let c = i % columns, r = i / columns
            for ring in 1...4 {
                var best: Int?, far = Double.infinity
                for dr in -ring...ring {
                    for dc in -ring...ring where max(abs(dr), abs(dc)) == ring {
                        let nc = c + dc, nr = r + dr
                        guard nc >= 0, nc < columns, nr >= 0, nr < rows else { continue }
                        let d = hypot(Double(dr), Double(dc))
                        if d < far, open(nr * columns + nc) { best = nr * columns + nc; far = d }
                    }
                }
                if let best { return best }
            }
            return nil
        }

        func path(_ a: Spot, _ b: Spot, _ open: (Int) -> Bool) -> [Spot]? {
            guard let from = Ground.nearest(Ground.cell(a.x, a.z), open), let to = Ground.nearest(Ground.cell(b.x, b.z), open) else { return nil }
            if from == to { return [b] }
            round += 1
            heap.removeAll(keepingCapacity: true)
            let goal = Ground.spot(to), w = Ground.columns
            cost[from] = 0
            came[from] = -1
            mark[from] = round
            push(0, from)
            while !heap.isEmpty {
                let top = heap[0].f
                let i = pop()
                if i == to { break }
                let p = Ground.spot(i)
                if top > cost[i] + hypot(p.x - goal.x, p.z - goal.z) + 1e-6 { continue }
                let c = i % w, r = i / w
                for (dc, dr) in Ground.steps {
                    let nc = c + dc, nr = r + dr
                    guard nc >= 0, nc < w, nr >= 0, nr < Ground.rows else { continue }
                    let j = nr * w + nc
                    guard open(j) else { continue }
                    if dc != 0, dr != 0, !open(r * w + nc) || !open(nr * w + c) { continue }
                    let run = dc != 0 && dr != 0 ? Ground.step * 1.41421356 : Ground.step
                    let g = cost[i] + run / Ground.pace(i, j, run)
                    if mark[j] != round || g < cost[j] - 1e-9 {
                        mark[j] = round
                        cost[j] = g
                        came[j] = Int32(i)
                        let q = Ground.spot(j)
                        push(g + hypot(q.x - goal.x, q.z - goal.z), j)
                    }
                }
            }
            guard mark[to] == round, came[to] >= 0 else { return nil }
            var out: [Spot] = [], i = to
            while i != from { out.append(Ground.spot(i)); i = Int(came[i]) }
            out.reverse()
            var slim: [Spot] = []
            for (k, p) in out.enumerated() {
                if k > 0, k < out.count - 1 {
                    let q = out[k - 1], n = out[k + 1]
                    if abs((p.x - q.x) - (n.x - p.x)) < 0.01, abs((p.z - q.z) - (n.z - p.z)) < 0.01 { continue }
                }
                slim.append(p)
            }
            if open(Ground.cell(b.x, b.z)) { slim[slim.count - 1] = b }
            return slim
        }

        static let steps = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
    }

    static func bends(_ path: Site.Path) -> [Spot] { Array(groundRoute(from: path.from, to: path.to).dropFirst().dropLast()) }
    static func line(_ path: Site.Path) -> [Spot] { [Site.zones[path.from].at] + bends(path) + [Site.zones[path.to].at] }

    static let outer: [Spot] = corners(.outer)

    static let keep: [Spot] = corners(.keep)
    static let terrace = Site.walls.first { $0.ring == .terrace }!

    static func corners(_ ring: Site.Ring) -> [Spot] {
        var left = Site.walls.filter { $0.ring == ring }
        var out = [left[0].from, left[0].to]
        left.removeFirst()
        while let next = left.enumerated().min(by: { reach($0.element, out.last!) < reach($1.element, out.last!) }) {
            left.remove(at: next.offset)
            let end = out.last!, w = next.element
            out.append(hypot(w.from.x - end.x, w.from.z - end.z) < hypot(w.to.x - end.x, w.to.z - end.z) ? w.to : w.from)
        }
        return Array(out.dropLast())
    }

    private static func reach(_ w: Site.Wall, _ p: Spot) -> Double { min(hypot(w.from.x - p.x, w.from.z - p.z), hypot(w.to.x - p.x, w.to.z - p.z)) }

    static func holds(_ corners: [Spot], _ p: Spot) -> Bool {
        var inside = false, j = corners.count - 1
        for i in corners.indices {
            let a = corners[i], b = corners[j]
            if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    static let step: (from: Spot, out: Spot) = (terrace.from, outward(terrace.id))

    static func ring(_ p: Spot) -> Int {
        guard holds(outer, p) else { return 0 }
        if holds(keep, p) { return 3 }
        return (p.x - step.from.x) * step.out.x + (p.z - step.from.z) * step.out.z < 0 ? 2 : 1
    }

    static func by(_ zone: Int, _ dx: Double = 0, _ dz: Double = 0) -> Spot { Spot(Site.zones[zone].at.x + dx, Site.zones[zone].at.z + dz) }
    static func behind(_ gate: Int, _ d: Double) -> Spot { off(Site.gates[gate].at, gateWall[gate], -d) }

    static func outward(_ wall: Int) -> Spot {
        let w = Site.walls[wall]
        let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z, l = hypot(dx, dz)
        var n = Spot(-dz / l, dx / l)
        let core = w.ring == .keep ? Site.zones[keepZone].at : w.ring == .terrace ? Site.zones[16].at : Site.zones[18].at
        let mid = Spot((w.from.x + w.to.x) / 2, (w.from.z + w.to.z) / 2)
        if n.x * (mid.x - core.x) + n.z * (mid.z - core.z) < 0 { n = Spot(-n.x, -n.z) }
        return n
    }

    static let gateWall: [Int] = Site.gates.map { g in
        Site.walls.filter { $0.ring == g.ring }.min { Site.distance(g.at, $0.from, $0.to) < Site.distance(g.at, $1.from, $1.to) }!.id
    }

    static func off(_ at: Spot, _ wall: Int, _ out: Double, _ along: Double = 0) -> Spot {
        let n = outward(wall)
        return Spot(at.x + n.x * out - n.z * along, at.z + n.z * out + n.x * along)
    }

    static func zone(_ p: Spot) -> Int {
        let inside = ring(p) > 0
        return Site.zones.filter { $0.inside == inside }.min { hypot($0.at.x - p.x, $0.at.z - p.z) - $0.radius < hypot($1.at.x - p.x, $1.at.z - p.z) - $1.radius }!.id
    }

    static func spot(_ aim: Aim) -> Spot {
        switch aim {
        case .zone(let i): Site.zones[i].at
        case .gate(let i): Site.gates[i].at
        case .section(let i): sections[i].at
        case .spot(let s): s
        case .building(let i): Site.buildings[i].at
        }
    }

    static func name(_ aim: Aim) -> String {
        switch aim {
        case .zone(let i): "the " + Site.zones[i].name
        case .gate(let i): Site.gates[i].name.hasSuffix("door") && i == 3 ? Site.gates[i].name : "the " + Site.gates[i].name
        case .section(let i): "the \(Site.walls[sections[i].wall].side.rawValue) wall"
        case .spot(let s): "the ground by the " + Site.zones[zone(s)].name
        case .building(let i): "the " + Site.buildings[i].name
        }
    }
}

extension Siege.Order {
    var wing: Int? {
        switch self {
        case .intent(let w, _), .then(let w, _), .fallBack(let w): w
        default: nil
        }
    }
}
extension Siege {
    static let roster: [(id: Int, name: String, boldness: Double, steadiness: Double, initiative: Double)] = [
        (0, "Orrel", 0.6, 0.7, 0.8), (1, "Vey", 0.4, 0.7, 0.8), (2, "Thule", 0.35, 0.9, 0.6), (3, "Carrow", 0.7, 0.9, 0.4),
        (4, "Venn", 0.9, 0.7, 0.5), (5, "Rusk", 0.7, 0.6, 0.3), (6, "Coil", 0.6, 0.5, 0.9), (7, "Ashe", 0.7, 0.5, 0.9)
    ]
    static let peoples: [People] = [.orcs, .orcs, .goblins, .clans, .men, .elves, .men, .dwarves]
    static let firstIntents: [Aim] = [.zone(1), .zone(2), .zone(3), .zone(0), .gate(0), .gate(2), .gate(4), .gate(1)]

    private func begin() {
        units = (0..<2 * Siege.half).map { Unit(id: $0, attacker: $0 < Siege.half, kind: $0 % 3, ammo: tuning.quiver) }
        var n = Night()
        n.dice = Dice(seed: start.seed)
        n.commanded = start.attacker ? [start.led, start.rival] : [start.rival, start.led]
        n.stock = (0..<2).map { Stock(arrows: tuning.arrows[$0], stones: tuning.stones[$0], timber: tuning.timber[$0], ladders: $0 == 0 ? tuning.ladders : 0) }
        n.pool = tuning.reserves
        n.triggers = start.attacker ? [start.triggers, start.enemyTriggers] : [start.enemyTriggers, start.triggers]
        n.wind = n.dice.next() * 2 * Double.pi
        n.captains = Siege.roster.map {
            Captain(id: $0.id, name: $0.name, attacker: $0.id > 3, wing: ($0.id + 4) % 8, boldness: $0.boldness, steadiness: $0.steadiness, initiative: $0.initiative)
        }
        var mood = Dice(seed: start.seed, stream: 7)
        n.captains = n.captains.map { c in
            let t = start.tempers[c.id] ?? Temper(boldness: c.boldness + (mood.next() - 0.5) * 0.3, steadiness: c.steadiness + (mood.next() - 0.5) * 0.2, initiative: c.initiative + (mood.next() - 0.5) * 0.3)
            return Captain(id: c.id, name: c.name, attacker: c.attacker, wing: c.wing, boldness: t.boldness.clamped(0.05, 1), steadiness: t.steadiness.clamped(0.05, 1), initiative: t.initiative.clamped(0.05, 1))
        }
        for (g, v) in start.gates where n.gates.indices.contains(g) { n.gates[g] = v.clamped(0.4, 1) }
        for (s, v) in start.sections where n.sections.indices.contains(s) { n.sections[s] = v.clamped(0.4, 1) }
        for (b, side) in start.holders where n.places.indices.contains(b) { n.places[b].holder = side }
        if let first = start.storm.first { n.storm = first.clamped(0, 1) }
        for id in 0..<8 {
            n.wings.append(Wing(id: id, attacker: id < 4, name: Siege.roster[(id + 4) % 8].name, captain: (id + 4) % 8,
                                intent: start.intents[id] ?? Intent(aim: Siege.firstIntents[id], posture: .hold)))
        }
        n.engines = [Engine(id: 0, attacker: true, at: Siege.by(2, -14, 14), zone: 2), Engine(id: 1, attacker: true, at: Siege.by(2, 14, 14), zone: 2),
                     Engine(id: 2, attacker: false, at: Siege.by(18, -6), zone: 18), Engine(id: 3, attacker: false, at: Siege.by(18, 7), zone: 18)]
        let homes: [Spot] = [Siege.by(1, 0, 22), Siege.by(2, 0, 26), Siege.by(3, 0, 22), Siege.by(0), Siege.behind(0, 9), Siege.behind(2, 10), Siege.by(16, 2, 1), Siege.behind(1, 10)]
        for u in units {
            let w = u.id / 3, slot = Double(u.id % 3 - 1), inside = w > 3
            let at = Spot(homes[w].x + slot * 8, homes[w].z + (inside ? 0 : Double(u.id % 3 == 1 ? 6 : 0)))
            units[u.id].x = at.x
            units[u.id].z = at.z
            n.companies.append(Company(id: u.id, attacker: u.attacker, wing: w, people: start.peoples[u.id] ?? Siege.peoples[w], goal: at, y: Ground.height(at.x, at.z), heading: u.attacker ? .pi : 0))
        }
        for army in 0..<2 {
            n.minds[army].roll = n.dice.next()
            n.minds[army].nextThink = 1 + n.dice.next() * tuning.thinkEvery[start.difficulty.clamped(0, 2)]
        }
        night = n
        for p in start.placements where units.indices.contains(p.id) {
            let ring = Siege.ring(p.at)
            guard (ring == 0) == units[p.id].attacker, passable(Ground.cell(p.at.x, p.at.z), units[p.id].attacker) else { continue }
            units[p.id].x = p.at.x
            units[p.id].z = p.at.z
            night.companies[p.id].goal = p.at
            night.companies[p.id].morale = p.morale.clamped(0.3, 1)
        }
        for (id, a) in start.arrivals where units.indices.contains(id) && a.at > 0 && passable(Ground.cell(a.from.x, a.from.z), units[id].attacker) {
            night.late[id] = a
            units[id].hp = 0
            units[id].x = a.from.x
            units[id].z = a.from.z
            night.companies[id].goal = a.from
            night.companies[id].y = Ground.height(a.from.x, a.from.z)
            night.companies[id].absent = a.at
        }
        for p in start.preparations { prepare(p) }
        known = units.map(\.hp)
        look()
        relay()
    }

    private func prepare(_ p: Preparation) {
        switch p {
        case .mantlet(let g, let v): if night.mantlets.indices.contains(g) { night.mantlets[g] = v.clamped(0, 1) }
        case .braceGate(let g, let v): if night.braces.indices.contains(g) { night.braces[g] = 1 + v.clamped(0, 1) }
        case .thickenWall(let i, let v): if night.thick.indices.contains(i) { night.thick[i] = 1 + v.clamped(0, 1) }
        case .arrows(let side, let extra): night.stock[army(side)].arrows += max(0, extra)
        case .stones(let side, let extra): night.stock[army(side)].stones += max(0, extra)
        case .timber(let side, let extra): night.stock[army(side)].timber += max(0, extra)
        case .ladders(let extra): night.stock[0].ladders += max(0, extra)
        case .spirit(let side, let extra):
            for i in night.companies.indices where night.companies[i].attacker == side { night.companies[i].morale = min(1, night.companies[i].morale + extra) }
        case .scouted(let side): night.contacts[army(side)] = units.filter { $0.attacker != side }.map { sighting($0) }
        case .engine(let side, let zone):
            guard Site.zones.indices.contains(zone), Site.zones[zone].engines, Site.zones[zone].inside != side,
                  let i = night.engines.firstIndex(where: { $0.attacker == side && $0.zone == (side ? 2 : 18) }) else { return }
            night.engines[i].at = Site.zones[zone].at
            night.engines[i].zone = zone
        }
    }

    private func army(_ attacker: Bool) -> Int { attacker ? 0 : 1 }

    private func emit(_ event: Event) {
        var event = event
        event.serial = night.serial
        event.tick = night.ticks
        night.serial += 1
        buffer.append(event)
    }

    private func present(_ i: Int) -> Bool { units[i].hp > 0 }
    private func steady(_ i: Int) -> Bool { units[i].hp > 0 && !night.companies[i].routed }
    private func place(_ i: Int) -> Spot { Spot(units[i].x, units[i].z) }
    private func far(_ a: Spot, _ b: Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
    private func people(_ i: Int) -> People { night.companies[i].people }
    private func on(_ g: Int) -> Bool { night.gates[g] <= 0 }

    private func passable(_ i: Int, _ attacker: Bool) -> Bool {
        let code = Int(Ground.map.code[i])
        if code == 0 {
            if night.shut.isEmpty { return true }
            let p = Ground.spot(i)
            return !night.shut.contains { far(p, Site.zones[$0.key].at) < 8 }
        }
        if code >= Ground.sectionCode { return night.sections[code - Ground.sectionCode] <= 0 }
        if code >= Ground.gateCode { return !attacker || night.gates[code - Ground.gateCode] <= 0 }
        return false
    }

    private func clear(_ a: Spot, _ b: Spot, _ attacker: Bool) -> Bool {
        let n = Int(far(a, b) / 1.5) + 1
        for k in 0...n {
            let t = Double(k) / Double(n), i = Ground.cell(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
            if !passable(i, attacker) || Ground.map.climb[i] { return false }
        }
        return true
    }

    private func parted(_ a: Spot, _ b: Spot) -> Bool {
        for k in 0...4 {
            let t = Double(k) / 4, code = Int(Ground.map.code[Ground.cell(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)])
            if code == 0 { continue }
            if code >= Ground.sectionCode { if night.sections[code - Ground.sectionCode] > 0 { return true } }
            else if code >= Ground.gateCode { if night.gates[code - Ground.gateCode] > 0 { return true } } else if code == 2 { return true }
        }
        return false
    }

    private func touching(_ i: Int, _ j: Int) -> Bool {
        let a = units[i], b = units[j], c = night.companies[i], d = night.companies[j]
        guard abs(a.x - b.x) < Siege.reach, abs(a.z - b.z) < Siege.reach, hypot(a.x - b.x, a.z - b.z) < Siege.reach, (c.perch == nil) == (d.perch == nil) else { return false }
        return c.perch != nil || !parted(place(i), place(j))
    }

    private func eye(_ i: Int) -> Double {
        let c = night.companies[i]
        let lift = c.perch.map { Site.walls[$0].height } ?? c.inside.map { Site.buildings[$0].height * 0.6 } ?? 0
        return c.y + 1.7 + lift
    }

    private func sightline(_ i: Int, _ j: Int) -> Bool {
        let a = units[i], b = units[j], ha = eye(i), hb = eye(j)
        let d = hypot(a.x - b.x, a.z - b.z)
        guard d > 6 else { return true }
        let n = Int(d / 5) + 1
        for k in 1..<max(2, n) {
            let t = Double(k) / Double(max(2, n)), x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t
            if Ground.height(x, z) > ha + (hb - ha) * t { return false }
        }
        for w in Site.walls {
            if w.id == night.companies[i].perch || w.id == night.companies[j].perch { continue }
            guard let t = Siege.crossing(Spot(a.x, a.z), Spot(b.x, b.z), w.from, w.to) else { continue }
            let x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t, code = Int(Ground.map.code[Ground.cell(x, z)])
            if code >= Ground.sectionCode, night.sections[code - Ground.sectionCode] <= 0 { continue }
            if code >= Ground.gateCode, code < Ground.sectionCode, night.gates[code - Ground.gateCode] <= 0 { continue }
            if Ground.height(x, z) + w.height > ha + (hb - ha) * t { return false }
        }
        return true
    }

    static func crossing(_ a: Spot, _ b: Spot, _ c: Spot, _ d: Spot) -> Double? {
        let rx = b.x - a.x, rz = b.z - a.z, sx = d.x - c.x, sz = d.z - c.z, den = rx * sz - rz * sx
        guard abs(den) > 1e-9 else { return nil }
        let t = ((c.x - a.x) * sz - (c.z - a.z) * sx) / den, u = ((c.x - a.x) * rz - (c.z - a.z) * rx) / den
        return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? t : nil
    }

    func smoke(_ at: Spot) -> Double {
        if !fires.isEmpty { return fires.map { $0.smoke(at) }.max() ?? 0 }
        var total = 0.0
        for p in night.places where p.fire > 0.02 {
            let b = Site.buildings[p.id].at, dx = at.x - b.x, dz = at.z - b.z
            let along = dx * sin(night.wind) + dz * cos(night.wind), across = abs(dx * cos(night.wind) - dz * sin(night.wind))
            guard along > -5, along < tuning.smokeReach * 2 else { continue }
            total += p.fire * max(0, 1 - across / (6 + along * 0.35)) * (1 - max(0, along) / (tuning.smokeReach * 2))
        }
        return min(1, total)
    }

    private func contact(_ u: Unit) -> Contact { Contact(id: u.id, kind: u.kind, x: u.x, z: u.z, strength: u.hp, seenAt: clock, wave: u.wave, perched: night.companies[u.id].perch != nil) }

    private func sighting(_ u: Unit) -> Contact {
        var c = contact(u)
        c.strength = max(0.25, (u.hp * 4).rounded() / 4)
        let me = place(u.id)
        guard let near = units.filter({ $0.attacker != u.attacker && steady($0.id) }).min(by: { far(place($0.id), me) < far(place($1.id), me) }) else { return c }
        let wing = night.wings[night.companies[u.id].wing]
        if wing.intent.torches == .many, far(place(near.id), me) > 28 { c.strength = min(2, c.strength * 2) }
        c.captain = night.wings[night.companies[near.id].wing].captain ?? -1
        c.scouts = far(place(near.id), me) > 20
        return c
    }

    private func status(_ u: Unit) -> Status {
        let c = night.companies[u.id]
        return Status(id: u.id, wing: c.wing, kind: u.kind, x: u.x, z: u.z, strength: u.hp, morale: c.morale, fatigue: u.fatigue, cohesion: c.cohesion, ammo: u.ammo,
                      routed: c.routed, seenAt: clock, moving: far(c.goal, place(u.id)) > 3, resting: c.job == .rest, perched: c.perch != nil)
    }

    func picture(_ attacker: Bool) -> Picture {
        let side = army(attacker), open = start.options.fullSight && attacker == start.attacker
        let contacts = open ? units.filter { $0.attacker != attacker && $0.hp > 0 }.map { contact($0) } : night.contacts[side]
        let own = open ? units.filter { $0.attacker == attacker && !night.companies[$0.id].gone }.map { status($0) } : night.statuses[side]
        return Picture(attacker: attacker, time: clock, watch: watch, lull: lull, line: night.line, known: open ? truth() : night.known[side], contacts: contacts, companies: own,
                       wings: night.wings.filter { $0.attacker == attacker }, stock: night.stock[side], engines: night.engines.filter { $0.attacker == attacker },
                       shut: night.shut.keys.sorted(), readyReserves: night.ready[side], axes: start.axes, spare: start.spare,
                       captains: Dictionary(uniqueKeysWithValues: night.wings.filter { $0.attacker == attacker }.compactMap { w in w.captain.map { (w.id, Temper(boldness: night.captains[$0].boldness, steadiness: night.captains[$0].steadiness, initiative: night.captains[$0].initiative)) } }), tuning: tuning)
    }

    private func truth() -> Known { Known(gates: night.gates, sections: night.sections, control: night.control, seenAt: night.control.map { _ in clock }, places: night.places) }

    private func turnWatch() {
        let every = Int(tuning.watch * Siege.rate)
        if night.ticks / every > (night.ticks - Int(Siege.rate)) / every, watch > 0 {
            for side in 0..<2 where side == 0 || night.encircled < 1 {
                night.stock[side].arrows += tuning.arrows[side] * tuning.watchSupply
                night.stock[side].stones += tuning.stones[side] * tuning.watchSupply
                night.stock[side].timber += tuning.timber[side] * tuning.watchSupply
                if side == 0 { night.stock[0].ladders += 2 }
            }
            let gust = night.dice.next()
            night.storm = (start.storm.indices.contains(watch) ? start.storm[watch] : night.storm * 0.5 + gust * 0.7).clamped(0, 1)
            night.wind += (night.dice.next() - 0.5) * 1.2
            for zone in 19...21 where night.dice.next() < tuning.rockfall * night.storm {
                night.shut[zone] = clock + tuning.rockfallTime
                night.topology += 1
                emit(Event(kind: .rockfall, side: true, zone: zone, x: Site.zones[zone].at.x, z: Site.zones[zone].at.z))
            }
            emit(Event(kind: .watch, side: true, target: watch))
        }
        let now = clock
        if night.shut.contains(where: { $0.value <= now }) {
            night.shut = night.shut.filter { $0.value > now }
            night.topology += 1
        }
        if !night.aid.isEmpty { night.aid.removeAll { $0.until <= now } }
        for side in 0..<2 {
            let role = (side == 0) == start.attacker ? 0 : 1
            let due = Double(night.released[side] + 1) * tuning.watch * 0.8 + tuning.reinforcementShift[start.difficulty.clamped(0, 2)][role] - night.haste[side]
            if clock >= due, night.pool[side] > 0, side == 0 || night.encircled < 1 {
                let count = min(tuning.reinforcements[side], night.pool[side])
                night.released[side] += 1
                night.pool[side] -= count
                night.ready[side] += count
            }
        }
    }

    func depot(_ attacker: Bool) -> Spot {
        if attacker { return Siege.by(0, 0, 2) }
        return night.control[18] < 0.5 ? Siege.by(18, 0, -1) : Site.zones[Siege.keepZone].at
    }

    private func cut(_ side: Int) -> Bool {
        let home = depot(side == 0)
        return units.contains { ($0.attacker != (side == 0)) && steady($0.id) && far(place($0.id), home) < 13 }
    }

    private func reinforce() {
        let now = clock
        for (id, a) in night.late.sorted(by: { $0.key < $1.key }) where a.at <= now {
            night.late[id] = nil
            units[id].hp = 1
            known[id] = 1
            night.companies[id].absent = 0
            emit(Event(kind: .arrival, side: units[id].attacker, unit: id, wave: units[id].wave, x: a.from.x, z: a.from.z, amount: 1))
        }
        for side in 0..<2 where night.ready[side] > 0 && !cut(side) {
            let home = depot(side == 0)
            let vacant = night.companies.filter { c in
                let u = units[c.id]
                guard c.attacker == (side == 0), !c.gone, night.wings[c.wing].intent.posture != .withdraw else { return false }
                return u.hp <= 0 && clock >= c.absent && night.late[c.id] == nil
            }.sorted {
                let a = $0.wing == night.priority[side], b = $1.wing == night.priority[side]
                return a == b ? (units[$0.id].wave, $0.id) < (units[$1.id].wave, $1.id) : a
            }
            for c in vacant where night.ready[side] > 0 {
                night.ready[side] -= 1
                let at = Spot(home.x + Double(c.id % 3 - 1) * 7, home.z + (side == 0 ? 4 : 0))
                units[c.id].hp = 1
                units[c.id].wave += 1
                units[c.id].x = at.x
                units[c.id].z = at.z
                units[c.id].fatigue = 0
                units[c.id].ammo = tuning.quiver
                units[c.id].reload = 0
                units[c.id].lastShot = -100
                units[c.id].target = nil
                known[c.id] = 1
                night.companies[c.id] = Company(id: c.id, attacker: c.attacker, wing: c.wing, people: c.people, goal: at, y: Ground.height(at.x, at.z), heading: c.heading)
                emit(Event(kind: .arrival, side: side == 0, unit: c.id, wave: units[c.id].wave, x: at.x, z: at.z, amount: 1))
            }
        }
    }

    private func look() {
        for side in 0..<2 {
            let own = units.filter { $0.attacker == (side == 0) && steady($0.id) }.map(\.id)
            let stormy = 1 - tuning.stormSight * night.storm
            var seen = [Bool](repeating: false, count: units.count)
            for foe in units where foe.attacker != (side == 0) && foe.hp > 0 {
                let c = night.companies[foe.id], there = place(foe.id)
                let cell = Ground.cell(foe.x, foe.z), wing = night.wings[c.wing]
                let moving = far(c.goal, there) > 3
                var plain = tuning.sight
                if clock - foe.lastShot < 2 { plain += 12 }
                if moving, wing.intent.torches != .dark { plain = max(plain, tuning.torchSight) }
                if wing.intent.torches == .dark { plain *= 0.75 }
                if c.perch != nil { plain += 14 }
                plain *= (1 - 0.6 * (c.inside != nil ? 0.7 : Ground.map.hide[cell])) * stormy
                let height = eye(foe.id)
                seen[foe.id] = own.contains { i in
                    let d = far(place(i), there)
                    let range = (plain + ((eye(i) - height) * tuning.sightHeight).clamped(-10, 34)) * people(i).night * (1 - 0.7 * smoke(there))
                    return d < 9 || (d <= range && sightline(i, foe.id))
                }
                if side == 1, !seen[foe.id] {
                    let watch = plain * tuning.gateWatch * (1 - 0.7 * smoke(there))
                    seen[foe.id] = Site.gates.contains { $0.kind != .ramp && night.gates[$0.id] > 0 && far($0.at, there) < watch }
                }
            }
            night.seen[side] = seen
            for z in Site.zones where own.contains(where: { far(place($0), z.at) < z.radius + 34 }) || side == 1 && z.inside {
                night.known[side].control[z.id] = night.control[z.id]
                night.known[side].seenAt[z.id] = clock
            }
            for g in Site.gates where side == 1 || own.contains(where: { far(place($0), g.at) < 60 }) { night.known[side].gates[g.id] = night.gates[g.id] }
            for s in Siege.sections where side == 1 || own.contains(where: { far(place($0), s.at) < 60 }) { night.known[side].sections[s.id] = night.sections[s.id] }
            for b in Site.buildings where own.contains(where: { far(place($0), b.at) < 60 }) { night.known[side].places[b.id] = night.places[b.id] }
            guard night.ticks == 0 || night.ticks / Int(Siege.rate) % max(1, Int(tuning.reportEvery)) == 0 else { continue }
            let scale = (side == 0) == start.attacker ? start.options.reportAge : 1
            for w in night.wings where w.attacker == (side == 0) {
                let mine = night.companies.filter { $0.wing == w.id }
                let up = mine.filter { steady($0.id) }.map(\.id)
                let contacts = units.filter { foe in seen[foe.id] && up.contains { far(place($0), place(foe.id)) < tuning.torchSight + 30 } }.map { sighting($0) }
                let late = night.ticks == 0 ? 0 : travel(up.isEmpty ? depot(side == 0) : middle(up), side == 0) * scale
                night.reports[side].append(Report(arrives: clock + late, wing: w.id, contacts: contacts, statuses: mine.filter { !$0.gone }.map { status(units[$0.id]) }))
            }
        }
    }

    private func middle(_ ids: [Int]) -> Spot {
        Spot(ids.reduce(0) { $0 + units[$1].x } / Double(max(1, ids.count)), ids.reduce(0) { $0 + units[$1].z } / Double(max(1, ids.count)))
    }

    func post(_ attacker: Bool) -> Spot { attacker ? Siege.by(0, 0, -14) : depot(false) }

    private func travel(_ to: Spot, _ attacker: Bool) -> Double {
        let from = post(attacker)
        var run = far(from, to)
        if run <= tuning.nearPost { return 0.5 }
        if attacker, Site.walls.prefix(6).contains(where: { Siege.crossing(from, to, $0.from, $0.to) != nil }), Siege.ring(to) == 0 { run *= 1.6 }
        run += abs(Ground.height(to.x, to.z) - Ground.height(from.x, from.z)) * 2
        if Ground.map.climb[Ground.cell(to.x, to.z)] || abs(to.x) > 110 { run *= tuning.signalClimb }
        return tuning.signalBase + run / tuning.signalSpeed * tuning.nightDelay * (1 + 0.3 * night.storm)
    }

    private func delay(_ order: Order, _ attacker: Bool) -> Double {
        let scale = attacker == start.attacker ? start.options.orderDelay : 1
        guard scale > 0 else { return 0 }
        var ids: [Int] = [], wing: Int?, carry = 0.0
        switch order {
        case .intent(let w, _), .then(let w, _), .rally(let w), .assign(_, let w), .fallBack(let w): wing = w
        case .support(let w, let s):
            if s == .engineFire || s == .reserve { return scale }
            wing = w
            carry = tuning.supportCarry
        case .companies(let c, _), .release(let c): ids = living(c, attacker)
        case .fire, .reinforce, .site, .bombard: return scale
        case .trust(let w): wing = w
        }
        if let wing { ids = night.companies.filter { $0.wing == wing && present($0.id) }.map(\.id) }
        guard !ids.isEmpty else { return tuning.signalBase * scale }
        let noise = ids.contains { units[$0].target != nil } ? tuning.noiseDelay : 1
        let broken = wing.map { commandBroken($0) } ?? false ? tuning.brokenDelay : 1
        return (travel(middle(ids), attacker) * noise * broken + carry) * scale
    }

    private func living(_ ids: [Int], _ attacker: Bool) -> [Int] {
        Set(ids).filter { units.indices.contains($0) && units[$0].attacker == attacker && present($0) }.sorted()
    }

    private func pending(_ attacker: Bool) -> [Dispatch] { night.dispatches.filter { $0.attacker == attacker && $0.progress == .sent } }

    private func lacking(_ s: Support, _ side: Int) -> String? {
        switch s {
        case .arrows: return night.stock[side].arrows >= 1 ? nil : "No arrows left"
        case .surgeons: return night.stock[side].surgeons > 0 ? nil : "No surgeons left"
        case .engineers: return night.stock[side].timber >= 3 ? nil : "No timber left"
        case .engineFire:
            if night.stock[side].stones < 1 { return "No stones left" }
            return shotWait(side == 0) > 0 ? "The engines are loading" : nil
        case .reserve: return night.ready[side] > 0 ? nil : "No reserves are ready"
        }
    }

    private func flaw(_ aim: Aim, _ side: Int) -> String? {
        switch aim {
        case .zone(let i): Site.zones.indices.contains(i) ? nil : "No such place"
        case .gate(let i): Site.gates.indices.contains(i) ? nil : "No such place"
        case .section(let i): Siege.sections.indices.contains(i) ? nil : "No such place"
        case .building(let i): !Site.buildings.indices.contains(i) ? "No such place" : night.known[side].places[i].usable ? nil : "Nothing is left standing there"
        case .spot(let s):
            !s.x.isFinite || !s.z.isFinite || s.x < Site.west || s.x > Site.east || s.z < Site.north || s.z > Site.south ? "No such place"
                : Ground.nearest(Ground.cell(s.x, s.z)) { passable($0, false) } == nil ? "No one can stand there" : nil
        }
    }

    private func refusal(_ order: Order, _ attacker: Bool, later: Bool = false) -> String? {
        let side = army(attacker)
        func wing(_ w: Int) -> String? {
            guard night.wings.indices.contains(w), night.wings[w].attacker == attacker else { return "Not one of your wings" }
            return later || night.companies.contains { $0.wing == w && present($0.id) } ? nil : "That wing can no longer take orders"
        }
        func intent(_ i: Intent) -> String? {
            guard i.lossLimit.isFinite, i.via.count <= 8, i.via.allSatisfy(Site.zones.indices.contains) else { return "No such place" }
            if let f = i.front, ![f.a.x, f.a.z, f.b.x, f.b.z].allSatisfy(\.isFinite) { return "No such place" }
            return flaw(i.aim, side)
        }
        func ours(_ ids: [Int]) -> String? { living(ids, attacker).isEmpty ? "Those companies can no longer take orders" : nil }
        switch order {
        case .intent(let w, let i): return wing(w) ?? intent(i)
        case .then(let w, let i):
            let waiting = pending(attacker).filter { if case .then(w, _) = $0.order { true } else { false } }.count
            return wing(w) ?? intent(i) ?? (night.wings[w].next.count + waiting < 3 ? nil : "Three orders are already waiting")
        case .support(let w, let s): return wing(w) ?? (later ? nil : lacking(s, side))
        case .companies(let ids, let task):
            let bad: String? = switch task {
            case .hold(let a), .assault(let a): flaw(a, side)
            case .move(let s), .dig(let s): flaw(.spot(s), side)
            case .garrison(let b), .burn(let b), .demolish(let b), .loophole(let b): flaw(.building(b), side)
            case .repair(let g): attacker ? "Only the garrison repairs gates" : flaw(.gate(g), side)
            case .rest: nil
            case .strike(let e): units.indices.contains(e) && units[e].attacker != attacker && night.contacts[side].contains { $0.id == e } ? nil : "They are out of sight"
            }
            return bad ?? ours(ids)
        case .release(let ids): return ours(ids)
        case .rally(let w): return wing(w) ?? (later || night.rallyReady[side] <= clock ? nil : "The horns are resting")
        case .fire(let e, let at, let y):
            guard night.engines.indices.contains(e), night.engines[e].attacker == attacker, night.engines[e].health > 0 else { return "That engine is gone" }
            guard at.x.isFinite, at.z.isFinite, y.isFinite, flaw(.spot(at), side) != "No such place" else { return "No such place" }
            if later { return nil }
            if !night.engines[e].route.isEmpty { return "The engine is on the move" }
            if night.engines[e].ready > clock { return "The engine is loading" }
            if night.stock[side].stones < 1 { return "No stones left" }
            return far(night.engines[e].at, at) <= range(night.engines[e], at) ? nil : "Out of range"
        case .site(let e, let zone):
            guard night.engines.indices.contains(e), night.engines[e].attacker == attacker, night.engines[e].health > 0 else { return "That engine is gone" }
            guard Site.zones.indices.contains(zone), Site.zones[zone].engines else { return "Engines need level ground" }
            return haul(night.engines[e], zone) == nil ? "No road for engines" : nil
        case .reinforce(let w): return wing(w)
        case .assign(let captain, let w):
            return wing(w) ?? (night.captains.indices.contains(captain) && night.captains[captain].attacker == attacker && night.captains[captain].alive ? nil : "That captain has fallen")
        case .fallBack(let w), .trust(let w): return wing(w)
        case .bombard(let ids, let aim):
            let mine = ids.filter { night.engines.indices.contains($0) && night.engines[$0].attacker == attacker && night.engines[$0].health > 0 }
            if mine.isEmpty { return "That engine is gone" }
            if let flaw = flaw(aim, side) { return flaw }
            if later { return nil }
            if fallen(aim, side) { return "It is already down" }
            return mine.contains { far(night.engines[$0].at, Siege.spot(aim)) <= range(night.engines[$0], Siege.spot(aim)) } ? nil : "Out of range"
        }
    }

    private func stray(_ delay: Double) -> Bool { delay > 5 && night.dice.next() < tuning.runnerLoss }

    private func fallen(_ aim: Aim, _ side: Int) -> Bool {
        switch aim {
        case .gate(let g): night.known[side].gates[g] <= 0
        case .section(let s): night.known[side].sections[s] <= 0
        case .building(let b): !night.known[side].places[b].usable
        default: false
        }
    }

    private func gone(_ aim: Aim) -> Bool {
        switch aim {
        case .gate(let g): night.gates[g] <= 0
        case .section(let s): night.sections[s] <= 0
        case .building(let b): !night.places[b].usable
        default: false
        }
    }

    private func wished(_ w: Int) -> Bool {
        night.wings[w].wish != nil || night.dispatches.contains { $0.wish && $0.progress == .sent && $0.order.wing == w }
    }

    private func taken(_ aim: Aim, _ attacker: Bool, _ crew: [Int]) -> Bool {
        let there = Siege.spot(aim), near = crew.contains { far(place($0), there) < 26 }
        switch aim {
        case .gate, .section:
            if !attacker { return foes(1, near: there, 26).isEmpty && near }
            return gone(aim) && crew.contains { Siege.ring(place($0)) > 0 }
        case .zone(let z): return attacker ? night.control[z] >= 1 : night.control[z] <= -1
        case .spot, .building: return near && foes(army(attacker), near: there, 16).isEmpty
        }
    }

    private func verdict(_ d: Dispatch, _ crew: [Int]) -> Progress? {
        guard !crew.isEmpty else { return .blocked("Too many are lost") }
        let side = army(d.attacker), age = clock - d.arrives
        func quiet(_ at: Spot) -> Bool { foes(side, near: at, 30).isEmpty }
        func proven(_ now: Bool, _ span: Double) -> Bool {
            guard let i = night.dispatches.firstIndex(where: { $0.id == d.id }) else { return false }
            if !now { night.dispatches[i].since = nil; return false }
            if night.dispatches[i].since == nil { night.dispatches[i].since = clock }
            return clock - night.dispatches[i].since! >= span
        }
        func arrived(_ at: Spot) -> Bool { crew.allSatisfy { far(place($0), at) < 12 && night.companies[$0].cohesion > 0.6 } }
        switch d.order {
        case .companies(_, let task):
            switch task {
            case .move(let s): return arrived(s) ? .done : nil
            case .hold(let a):
                let there = if case .spot(let s) = a { crew.allSatisfy { far(place($0), s) < 14 } } else { true }
                return proven(there && quiet(Siege.spot(a)), tuning.wishQuiet) ? .done : nil
            case .assault(let a): return proven(taken(a, d.attacker, crew), tuning.wishProof) ? .done : age > tuning.wishLimit ? .blocked("No way through") : nil
            case .strike(let e):
                if units[e].hp <= 0 || night.companies[e].routed || night.companies[e].gone { return .done }
                return night.contacts[side].contains { $0.id == e && clock - $0.seenAt < 90 } ? age > tuning.wishLimit ? .blocked("They could not be caught") : nil : .blocked("They are out of sight")
            case .garrison(let b): return crew.allSatisfy { night.companies[$0].inside == b } ? .done : nil
            default: return age > tuning.wishLimit ? .done : nil
            }
        case .intent(_, let i):
            switch i.posture {
            case .assault: return proven(taken(i.aim, d.attacker, crew), tuning.wishProof) ? .done : age > tuning.wishLimit ? .blocked("No way through") : nil
            case .probe, .feint: return age > tuning.wishHold ? .done : nil
            case .hold, .blockade: return proven(quiet(Siege.spot(i.aim)), tuning.wishQuiet) ? .done : nil
            case .withdraw: return nil
            default: return age > tuning.wishHold ? .done : nil
            }
        case .fallBack(let w): return arrived(Siege.spot(night.wings[w].intent.aim)) ? .done : nil
        default: return nil
        }
    }

    private func handBack() {
        for d in night.dispatches where d.wish && d.progress != .sent {
            let wing = night.wings.first { $0.wish == d.id && $0.next.isEmpty }?.id
            let crew = wing.map { w in night.companies.filter { $0.wing == w && !$0.detached && present($0.id) }.map(\.id) } ?? night.companies.filter { $0.detached && $0.dispatch == d.id }.map(\.id)
            if case .bombard = d.order { continue }
            guard wing != nil || !crew.isEmpty else { continue }
            var end = d.closed ? d.progress : nil
            if end == nil, let v = verdict(d, crew) { close(d.id, v); end = v }
            guard let end else { continue }
            if let wing { night.wings[wing].wish = nil }
            if wing == nil { for c in crew { release(c, end) } }
            if end != .replaced, let text = parting(d, end, crew.first ?? wing.map { $0 * 3 } ?? 0) {
                notify(d.attacker, .news, text, wing: wing ?? crew.first.map { night.companies[$0].wing }, crew.first.map(place) ?? Spot(0, 0), wait: 0)
            }
        }
    }

    private func send(_ order: Order, from attacker: Bool, wish: Bool = true) -> Int? {
        guard winner == nil, refusal(order, attacker) == nil else { return nil }
        var order = order
        switch order {
        case .companies(let ids, let task): order = .companies(living(ids, attacker), task)
        case .release(let ids): order = .release(living(ids, attacker))
        case .intent(let w, var i):
            i.front = i.front.map { fitted($0, w) }
            order = .intent(wing: w, i)
            if let same = pending(attacker).last(where: { if case .intent(w, _) = $0.order { true } else { false } }) {
                if same.order == order {
                    if wish, let k = night.dispatches.firstIndex(where: { $0.id == same.id }) { night.dispatches[k].wish = true }
                    return same.id
                }
            } else if night.wings[w].intent == i, !night.wings[w].spent, night.wings[w].next.isEmpty, let d = night.wings[w].dispatch,
                      let k = night.dispatches.firstIndex(where: { $0.id == d && !$0.closed }) {
                if wish { night.dispatches[k].wish = true; night.wings[w].wish = d }
                return d
            }
        case .then(let w, var i):
            i.front = i.front.map { fitted($0, w) }
            order = .then(wing: w, i)
        default: break
        }
        let id = night.nextDispatch
        night.nextDispatch += 1
        for i in night.dispatches.indices where night.dispatches[i].attacker == attacker && night.dispatches[i].progress == .sent {
            if case .intent(let a, _) = night.dispatches[i].order, case .intent(let b, _) = order, a == b { night.dispatches[i].progress = .replaced }
        }
        let wait = delay(order, attacker)
        var d = Dispatch(id: id, attacker: attacker, order: order, sentAt: clock, arrives: clock + wait)
        d.astray = stray(wait)
        d.wish = wish
        night.dispatches.append(d)
        if night.dispatches.count > 120, let old = night.dispatches.firstIndex(where: \.closed) { night.dispatches.remove(at: old) }
        return id
    }

    private func fitted(_ f: Front, _ wing: Int) -> Front {
        let n = Double(max(1, night.companies.filter { $0.wing == wing && present($0.id) }.count))
        let mid = Spot((f.a.x + f.b.x) / 2, (f.a.z + f.b.z) / 2), dx = f.b.x - f.a.x, dz = f.b.z - f.a.z
        let scale = min(1, 7.2 * n / max(0.01, hypot(dx, dz))) / 2
        return Front(a: Spot(mid.x - dx * scale, mid.z - dz * scale), b: Spot(mid.x + dx * scale, mid.z + dz * scale))
    }

    private func close(_ id: Int?, _ progress: Progress) {
        guard let id, let i = night.dispatches.firstIndex(where: { $0.id == id }), !night.dispatches[i].closed else { return }
        night.dispatches[i].progress = progress
        night.dispatches[i].ended = clock
    }

    private func relay() {
        for i in night.dispatches.indices where night.dispatches[i].progress == .sent && night.dispatches[i].arrives <= clock {
            if case .intent(let w, _) = night.dispatches[i].order, commandBroken(w) {
                night.dispatches[i].arrives = night.wings[w].brokenUntil
                continue
            }
            if night.dispatches[i].astray {
                let wait = delay(night.dispatches[i].order, night.dispatches[i].attacker)
                night.dispatches[i].tries += 1
                night.dispatches[i].arrives = clock + wait
                night.dispatches[i].astray = night.dispatches[i].tries < 3 && stray(wait)
                continue
            }
            night.dispatches[i].progress = .received
            night.dispatches[i].line = night.line
            execute(night.dispatches[i])
        }
        let now = clock
        for side in 0..<2 where night.reports[side].contains(where: { $0.arrives <= now }) {
            let due = night.reports[side].filter { $0.arrives <= now }
            night.reports[side].removeAll { $0.arrives <= now }
            for report in due {
                let ids = Set(night.companies.filter { $0.wing == report.wing }.map(\.id))
                night.statuses[side].removeAll { s in ids.contains(s.id) && !report.statuses.contains { $0.id == s.id && $0.seenAt < s.seenAt } }
                night.statuses[side] += report.statuses.filter { s in !night.statuses[side].contains { $0.id == s.id } }
                night.statuses[side].sort { $0.id < $1.id }
                var known = Dictionary(uniqueKeysWithValues: night.contacts[side].map { ($0.id, $0) })
                for c in report.contacts where c.seenAt >= known[c.id]?.seenAt ?? -1 { known[c.id] = c }
                let fresh = Set(report.contacts.map(\.id)), when = report.statuses.first?.seenAt ?? now
                night.contacts[side] = known.values.filter { c in
                    if fresh.contains(c.id) || c.seenAt >= when { return true }
                    return now - c.seenAt < tuning.forget && !report.statuses.contains { $0.strength > 0 && !$0.routed && hypot($0.x - c.x, $0.z - c.z) < 18 }
                }.sorted { $0.id < $1.id }
            }
        }
    }

    private func execute(_ d: Dispatch) {
        switch d.order {
        case .intent(let w, let intent):
            close(night.wings[w].dispatch, .replaced)
            for n in night.wings[w].next { close(n.dispatch, .replaced) }
            night.wings[w].next = []
            night.wings[w].wish = d.wish ? d.id : nil
            if d.wish { for c in night.companies where c.wing == w && c.detached { release(c.id, .replaced) } }
            begin(w, intent, d.id)
            if d.wish, !commandBroken(w) {
                direct(w)
                for c in night.companies where c.wing == w && present(c.id) && !c.detached && !c.routed { stir(c.id) }
            }
        case .then(let w, let intent): night.wings[w].next.append(Next(intent: intent, dispatch: d.id))
        case .support(let w, let s):
            let side = army(d.attacker)
            if s != .engineFire, let reason = lacking(s, side) { return close(d.id, .blocked(reason)) }
            deliver(s, w, side)
            close(d.id, .done)
        case .companies(let ids, let task):
            for id in living(ids, d.attacker) {
                if let old = night.companies[id].dispatch, old != d.id { release(id, .replaced) }
                night.companies[id].detached = true
                night.companies[id].dispatch = d.id
                let heavy = units[id].kind == 2, bows = units[id].kind == 1
                switch task {
                case .hold(let a): night.companies[id].aim = a; night.companies[id].job = bows ? .shoot : .hold
                case .assault(let a): night.companies[id].aim = a; night.companies[id].job = bows ? .shoot : heavy && blocked(a, d.attacker) ? .ram : .storm
                case .rest: night.companies[id].aim = nil; night.companies[id].job = .rest
                case .repair(let g): night.companies[id].aim = .gate(g); night.companies[id].job = .repair
                case .move(let s): night.companies[id].aim = .spot(s); night.companies[id].job = .march
                case .dig(let s): night.companies[id].aim = .spot(s); night.companies[id].job = .dig
                case .garrison(let b): night.companies[id].aim = .building(b); night.companies[id].job = .garrison
                case .burn(let b): night.companies[id].aim = .building(b); night.companies[id].job = .burn
                case .demolish(let b): night.companies[id].aim = .building(b); night.companies[id].job = .demolish
                case .loophole(let b): night.companies[id].aim = .building(b); night.companies[id].job = .loophole
                case .strike(let e): night.companies[id].aim = .spot(place(e)); night.companies[id].job = bows ? .shoot : .storm; night.companies[id].prey = e
                }
            }
            if let i = night.dispatches.firstIndex(where: { $0.id == d.id }) { night.dispatches[i].progress = .underWay }
            for id in living(ids, d.attacker) where night.companies[id].dispatch == d.id {
                settleTask(id)
                if night.companies[id].dispatch == d.id { stir(id) }
            }
        case .release(let ids):
            for id in living(ids, d.attacker) { release(id, .replaced) }
            close(d.id, .done)
        case .rally(let w):
            let side = army(d.attacker)
            guard night.rallyReady[side] <= clock else { return close(d.id, .blocked("The horns are resting")) }
            night.rallyReady[side] = clock + tuning.rallyWait
            for c in night.companies where c.wing == w && present(c.id) {
                night.companies[c.id].morale = min(1, c.morale + tuning.rallyMorale)
                units[c.id].rallied = tuning.rallyTime
            }
            close(d.id, .done)
        case .fire(let e, let at, let y): close(d.id, launch(e, at, y) ? .done : .blocked("The engine is loading"))
        case .site(let e, let zone):
            guard let route = haul(night.engines[e], zone) else { return close(d.id, .blocked("No road for engines")) }
            night.engines[e].route = route
            close(d.id, .done)
        case .reinforce(let w):
            night.priority[army(d.attacker)] = w
            close(d.id, .done)
        case .assign(let captain, let w):
            guard night.captains[captain].alive else { return close(d.id, .blocked("That captain has fallen")) }
            let old = night.captains[captain].wing, other = night.wings[w].captain
            if night.wings[old].captain == captain { night.wings[old].captain = other }
            if let other { night.captains[other].wing = old }
            night.wings[w].captain = captain
            night.wings[w].deputy = false
            night.captains[captain].wing = w
            close(d.id, .done)
        case .trust(let w):
            for n in night.wings[w].next { close(n.dispatch, .replaced) }
            night.wings[w].next = []
            if let id = night.wings[w].wish { close(id, .replaced) }
            night.wings[w].wish = nil
            for c in night.companies where c.wing == w && c.detached { release(c.id, .replaced) }
            close(d.id, .done)
        case .bombard(let ids, let aim):
            for e in ids where night.engines.indices.contains(e) && night.engines[e].attacker == d.attacker {
                if let old = night.engines[e].wish, old != d.id, !night.engines.contains(where: { $0.id != e && $0.wish == old }) { close(old, .replaced) }
                night.engines[e].mark = aim
                night.engines[e].wish = d.id
            }
            if let i = night.dispatches.firstIndex(where: { $0.id == d.id }) { night.dispatches[i].progress = .underWay }
        case .fallBack(let w):
            night.wings[w].wish = d.wish ? d.id : nil
            let at = middle(night.companies.filter { $0.wing == w && present($0.id) }.map(\.id))
            begin(w, Intent(aim: .zone(Siege.zone(refuge(d.attacker, at))), posture: .hold, manner: night.wings[w].intent.manner), d.id)
        }
    }

    private func begin(_ w: Int, _ intent: Intent, _ dispatch: Int?) {
        let old = night.wings[w], same = old.intent.aim == intent.aim
        let walked = Set(old.intent.via.prefix(old.leg)), attacks: [Posture] = [.assault, .probe, .feint]
        night.wings[w].intent = intent
        night.wings[w].spent = false
        night.wings[w].dispatch = dispatch
        night.wings[w].leg = same ? (intent.via.lastIndex { walked.contains($0) } ?? -1) + 1 : 0
        if !same { night.wings[w].waiting = nil }
        night.wings[w].formed = same && old.formed && attacks.contains(old.intent.posture) && attacks.contains(intent.posture)
        if let dispatch, let i = night.dispatches.firstIndex(where: { $0.id == dispatch }) { night.dispatches[i].line = night.line }
    }

    private func deliver(_ s: Support, _ w: Int, _ side: Int) {
        switch s {
        case .arrows:
            for c in night.companies where c.wing == w && present(c.id) {
                units[c.id].fatigue = max(0, units[c.id].fatigue - 0.12)
                guard units[c.id].kind == 1 else { continue }
                let share = min(night.stock[side].arrows, Double(tuning.quiver - units[c.id].ammo) / Double(tuning.quiver))
                night.stock[side].arrows -= share
                units[c.id].ammo += Int((share * Double(tuning.quiver)).rounded(.down))
            }
        case .surgeons: night.stock[side].surgeons -= 1
        case .engineers: night.stock[side].timber -= 3
        case .engineFire: break
        case .reserve: night.priority[side] = w
        }
        if s != .arrows, s != .reserve { night.aid.append(Aid(wing: w, support: s, until: clock + tuning.supportTime)) }
    }

    private func aided(_ wing: Int, _ s: Support) -> Bool { night.aid.contains { $0.wing == wing && $0.support == s && $0.until > clock } }

    private func release(_ id: Int, _ progress: Progress) {
        let old = night.companies[id].dispatch
        night.companies[id].dispatch = nil
        night.companies[id].detached = false
        night.companies[id].prey = nil
        night.companies[id].aim = nil
        if let old, !night.companies.contains(where: { $0.dispatch == old && $0.detached }) { close(old, progress) }
    }

    private func range(_ e: Engine, _ to: Spot) -> Double {
        tuning.shellRange + (Ground.height(e.at.x, e.at.z) - Ground.height(to.x, to.z)) * 1.2
    }

    func haul(_ e: Engine, _ zone: Int) -> [Int]? {
        var came = [e.zone: e.zone], queue = [e.zone], k = 0
        while k < queue.count {
            let at = queue[k]
            k += 1
            if at == zone { break }
            for p in Site.neighbours(at) {
                let next = p.from == at ? p.to : p.from
                let road = p.width >= 6 && p.pace >= 0.65 && Site.zones[next].engines && (p.gate == nil || !e.attacker || night.gates[p.gate!] <= 0)
                if road, came[next] == nil { came[next] = at; queue.append(next) }
            }
        }
        guard came[zone] != nil else { return nil }
        var route = [zone]
        while route[0] != e.zone { route.insert(came[route[0]]!, at: 0) }
        return Array(route.dropFirst())
    }

    private func launch(_ id: Int, _ at: Spot, _ y: Double) -> Bool {
        let e = night.engines[id], side = army(e.attacker)
        guard e.health > 0, e.route.isEmpty, e.ready <= clock, night.stock[side].stones >= 1, far(e.at, at) <= range(e, at) else { return false }
        let flight = max(2, far(e.at, at) / tuning.shellSpeed)
        night.stock[side].stones -= 1
        night.engines[id].ready = clock + tuning.shellReload
        night.shells.append(Shell(attacker: e.attacker, engine: id, x: at.x, y: y, z: at.z, lands: clock + flight))
        emit(Event(kind: .volley, source: .shell, side: e.attacker, target: id, x: at.x, y: y, z: at.z, amount: flight))
        return true
    }

    private func met(_ c: Trigger.Condition, _ side: Int) -> Bool {
        switch c {
        case .gateFalls(let g): return night.gates[g.clamped(0, night.gates.count - 1)] <= 0
        case .wallFalls(let s): return night.sections[s.clamped(0, night.sections.count - 1)] <= 0
        case .zoneFalls(let z): return (side == 0 ? -1 : 1) * night.known[side].control[z.clamped(0, 21)] >= 1
        case .lineFalls(let line): return night.line > line
        case .watch(let w): return watch >= w
        case .time(let t): return clock >= t
        case .captainFalls(let id): return !night.captains[id.clamped(0, 7)].alive
        case .wingBelow(let w, let share):
            return night.companies.filter { $0.wing == w && steady($0.id) }.reduce(0) { $0 + units[$1.id].hp } / 3 < share
        case .enemySeen(let where_): return night.contacts[side].contains { clock - $0.seenAt < 30 && Siege.side(Spot($0.x, $0.z)) == where_ }
        case .encircled: return night.encircled >= 1
        }
    }

    static func side(_ p: Spot) -> Site.Side {
        Site.walls.filter { $0.ring == .outer }.min { Site.distance(p, $0.from, $0.to) < Site.distance(p, $1.from, $1.to) }!.side
    }

    private func lead() {
        if night.ticks % Int(Siege.rate) == 30 {
            for side in 0..<2 {
                for i in night.triggers[side].indices where !night.triggers[side][i].fired && met(night.triggers[side][i].condition, side) {
                    night.triggers[side][i].fired = true
                    let t = night.triggers[side][i]
                    if (side == 0) == start.attacker { send(t.orders) } else { for order in t.orders { _ = send(order, from: side == 0) } }
                    if let first = t.orders.first { notify(side == 0, .news, "Standing order: \(title(first)).", wing: t.wing, wait: 0) }
                }
            }
        }
        for side in 0..<2 where night.commanded[side] && clock >= night.minds[side].nextThink {
            let level = side == army(start.attacker) ? 1 : start.difficulty.clamped(0, 2)
            night.minds[side].nextThink = clock + tuning.thinkEvery[level]
            var mind = night.minds[side]
            let orders = Siege.command(picture(side == 0), &mind, level)
            night.minds[side] = mind
            for order in orders {
                if case .intent(let w, _) = order, wished(w) { night.minds[side].sent[w] = nil; continue }
                _ = send(order, from: side == 0, wish: false)
            }
        }
        if night.ticks % max(1, Int(tuning.captainEvery * Siege.rate)) == 15 {
            command()
            assignJobs()
            handBack()
            hear()
        }
    }

    private func command() {
        let officers = modules.compactMap { $0 as? SiegeOfficers }
        for i in night.captains.indices where night.captains[i].alive {
            for module in officers { if let hp = module.health(i) { night.captains[i].health = hp } }
            if let fate = start.fates[i], clock >= fate { night.captains[i].health = 0 }
            if !night.captains[i].alive { fall(i) }
        }
        for w in night.wings.indices where night.wings[w].captain == nil && !night.wings[w].deputy && night.wings[w].brokenUntil <= clock { night.wings[w].deputy = true }
    }

    private func fall(_ captain: Int) {
        let w = night.captains[captain].wing
        night.captains[captain].health = 0
        guard night.wings[w].captain == captain else { return }
        night.wings[w].captain = nil
        night.wings[w].deputy = false
        night.wings[w].brokenUntil = clock + tuning.deputyAfter
        for c in night.companies where c.wing == w { night.companies[c.id].morale = max(0, c.morale - tuning.captainShock) }
        let at = middle(night.companies.filter { $0.wing == w && present($0.id) }.map(\.id))
        emit(Event(kind: .captain, side: night.captains[captain].attacker, unit: captain, target: w, x: at.x, z: at.z))
        notify(night.captains[captain].attacker, .urgent, "\(night.captains[captain].name) has fallen. A deputy is taking over.", wing: w, at)
    }
}
extension Siege {
    private func region(_ p: Spot) -> Int32 {
        if regionStamp != night.topology || regions.isEmpty {
            regions = [Int32](repeating: 0, count: Ground.columns * Ground.rows)
            var label: Int32 = 0, queue: [Int] = []
            for s in regions.indices where regions[s] == 0 && passable(s, true) {
                label += 1
                regions[s] = label
                queue = [s]
                while let i = queue.popLast() {
                    let c = i % Ground.columns, r = i / Ground.columns
                    for (dc, dr) in Ground.steps.prefix(4) {
                        let nc = c + dc, nr = r + dr
                        guard nc >= 0, nc < Ground.columns, nr >= 0, nr < Ground.rows else { continue }
                        let j = nr * Ground.columns + nc
                        if regions[j] == 0, passable(j, true) { regions[j] = label; queue.append(j) }
                    }
                }
            }
            regionStamp = night.topology
        }
        return Ground.nearest(Ground.cell(p.x, p.z)) { regions[$0] > 0 }.map { regions[$0] } ?? 0
    }

    private func barrier(_ aim: Aim) -> (at: Spot, wall: Int)? {
        switch aim {
        case .gate(let g): return (Site.gates[g].at, Siege.gateWall[g])
        case .section(let s): return (Siege.sections[s].at, Siege.sections[s].wall)
        default: return nil
        }
    }

    private func shutAim(_ aim: Aim) -> Bool {
        switch aim {
        case .gate(let g): night.gates[g] > 0
        case .section(let s): night.sections[s] > 0
        default: false
        }
    }

    private func blocked(_ aim: Aim, _ attacker: Bool) -> Bool { attacker && shutAim(aim) }

    private func within(_ aim: Aim) -> Spot {
        guard let b = barrier(aim) else { return Siege.spot(aim) }
        return Siege.off(b.at, b.wall, -11)
    }

    private func entry(_ from: Spot, _ to: Spot) -> Aim? {
        let here = region(from)
        var best: Aim?, cost = Double.infinity
        for g in Site.gates where night.gates[g.id] > 0 {
            let out = Siege.off(g.at, Siege.gateWall[g.id], 6), inn = Siege.off(g.at, Siege.gateWall[g.id], -6)
            guard region(out) == here || region(inn) == here else { continue }
            let c = far(from, g.at) + far(g.at, to) + night.known[0].gates[g.id] * 50 * tuning.gateTough[g.id]
            if c < cost { cost = c; best = .gate(g.id) }
        }
        return best
    }

    private func fit(_ id: Int, _ boldness: Double) -> Bool {
        let u = units[id], c = night.companies[id]
        let resting = c.job == .rest
        if u.kind == 1, night.stock[army(u.attacker)].arrows > 0.5, u.ammo < (resting ? tuning.quiver * 2 / 3 : 2) { return false }
        if [.storm, .scale].contains(c.job) || c.perch != nil && c.attacker { return steady(id) && u.hp > 0.2 && c.morale > 0.34 - 0.08 * boldness }
        return steady(id) && u.hp > (resting ? 0.4 : 0.26) && c.morale > (resting ? 0.6 : 0.45 - 0.12 * boldness) && u.fatigue < (resting ? 0.35 : 0.85 + 0.1 * boldness)
    }

    private func foes(_ side: Int, near p: Spot, _ radius: Double, inside: Bool? = nil) -> [Int] {
        units.filter { u in
            u.attacker != (side == 0) && u.hp > 0 && night.seen[side][u.id] && !night.companies[u.id].routed && far(place(u.id), p) < radius
                && (inside == nil || (Siege.ring(place(u.id)) > 0) == inside!)
        }.map(\.id)
    }

    private func mass(_ ids: [Int]) -> Double { ids.reduce(0) { $0 + units[$1].hp } }

    private func cool(_ goal: Spot) -> Spot {
        var at = goal
        for _ in 0..<8 {
            guard let fire = fires.max(by: { $0.heat(at) < $1.heat(at) }), fire.heat(at) > tuning.heatShy, let way = fire.away(at) else { return at }
            let next = Spot(at.x + way.x * 5, at.z + way.z * 5)
            guard region(next) == region(goal) else { return at }
            at = next
        }
        return at
    }

    private func put(_ i: Int, _ job: Job, _ goal: Spot, _ aim: Aim? = nil, post: Int? = nil) {
        let goal = !fires.isEmpty && post == nil && [.rest, .hold, .march, .shoot].contains(job) ? cool(goal) : goal
        night.companies[i].job = job
        night.companies[i].goal = Spot(goal.x.clamped(Site.west + 2, Site.east - 2), goal.z.clamped(Site.north + 2, Site.south - 2))
        night.companies[i].aim = aim
        night.companies[i].post = post
    }

    private func rear(_ attacker: Bool, _ from: Spot) -> Spot {
        let choices = attacker ? [0, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15, 16, 18] : [18, 12, 17, 14, 15, 16]
        let side = army(attacker), here = attacker ? region(from) : 0
        let ok = choices.filter { z in foes(side, near: Site.zones[z].at, 24).isEmpty && (!attacker || region(Site.zones[z].at) == here) }
        let near = attacker ? [Siege.by(1, -4, 24), Siege.by(2, 0, 26), Siege.by(3, 4, 24)].filter { s in foes(side, near: s, 24).isEmpty && region(s) == here } : []
        return (ok.map { Site.zones[$0].at } + near).min { far($0, from) < far($1, from) } ?? depot(attacker)
    }

    private func refuge(_ attacker: Bool, _ from: Spot) -> Spot {
        let side = army(attacker), here = Siege.ring(from)
        let ok = Site.zones.filter { z in
            guard far(z.at, from) > 14, foes(side, near: z.at, 24).isEmpty else { return false }
            return attacker ? !z.inside && z.id < 19 : z.inside && (Siege.ring(z.at) > here || here == 3)
        }
        return ok.min { far($0.at, from) < far($1.at, from) }?.at ?? depot(attacker)
    }

    private func wallSpot(_ wall: Int, _ p: Spot) -> Spot {
        let w = Site.walls[wall], dx = w.to.x - w.from.x, dz = w.to.z - w.from.z
        let t = (((p.x - w.from.x) * dx + (p.z - w.from.z) * dz) / (dx * dx + dz * dz)).clamped(0.04, 0.96)
        return Spot(w.from.x + dx * t, w.from.z + dz * t)
    }

    private func assignJobs() {
        for w in night.wings.indices where !commandBroken(w) {
            for c in night.companies where c.wing == w && c.detached { settleTask(c.id) }
            direct(w)
            follow(w)
        }
    }

    private func direct(_ w: Int) {
        let wing = night.wings[w], side = army(wing.attacker), intent = wing.intent
        let captain = wing.captain.map { night.captains[$0] }
        let bold = ((captain?.boldness ?? 0.4) + [-0.3, 0, 0.3][intent.manner.rawValue]).clamped(0, 1.2), initiative = captain?.initiative ?? 0.3
        let members = night.companies.filter { $0.wing == w && present($0.id) && !$0.detached && !$0.routed }.map(\.id)
        guard !members.isEmpty else { return }
        let mid = middle(members), mass = self.mass(members) / 3
        var posture = intent.posture
        let attacking = [.assault, .probe, .feint].contains(posture)
        if attacking, mass < (posture == .feint ? max(0.7, intent.lossLimit) : intent.lossLimit) * (1.15 - 0.3 * bold) {
            if !wing.spent { ask(w, intent, mid) }
            night.wings[w].spent = true
            close(wing.dispatch, .blocked("Losses too heavy"))
        }
        if night.wings[w].spent {
            posture = .rest
            if mass > intent.lossLimit + 0.2, members.filter({ fit($0, bold) }).count >= 2, initiative > 0.55, wing.captain != nil { night.wings[w].spent = false }
        }
        if posture == .withdraw {
            let exit = wing.attacker ? Siege.by(0, 0, 13) : Siege.by(10, 0, -34)
            for i in members { put(i, .march, exit); if far(place(i), exit) < 14 { leave(i) } }
            return
        }
        if posture == .rest {
            let back = rear(wing.attacker, mid)
            for (k, i) in members.enumerated() { put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z)) }
            if members.allSatisfy({ far(place($0), night.companies[$0].goal) < 5 }) { progress(wing.dispatch, .done) }
            return
        }
        progress(wing.dispatch, .underWay)
        let near = foes(side, near: mid, 24).filter { foe in !wing.attacker || members.contains { region(place($0)) == region(place(foe)) } }
        if wing.leg < intent.via.count {
            let stop = Site.zones[intent.via[wing.leg]].at
            for (k, i) in members.enumerated() {
                if !near.isEmpty, bold > 0.3, units[i].kind != 1 { put(i, .storm, stop, .zone(intent.via[wing.leg])) } else { put(i, .march, Spot(stop.x + Double(k - 1) * 4, stop.z + Double(k - 1) * 3)) }
            }
            if far(mid, stop) < 12, members.allSatisfy({ far(place($0), stop) < 22 }) { night.wings[w].leg += 1 }
            return
        }
        var aim = intent.aim
        let lead = members.filter { night.companies[$0].perch == nil }.map(place).min { far($0, Siege.spot(aim)) < far($1, Siege.spot(aim)) } ?? mid
        if wing.attacker, barrier(aim) == nil, !members.contains(where: { region(place($0)) == region(Siege.spot(aim)) }), let door = entry(lead, Siege.spot(aim)) { aim = door }
        if let b = barrier(aim) {
            if wing.attacker { besiege(w, members, aim, b, posture, bold, near) } else { garrison(w, members, aim, b, posture, bold, initiative) }
        } else { occupy(w, members, aim, posture, bold, near) }
    }

    private func leave(_ i: Int) {
        night.companies[i].gone = true
        night.home[army(units[i].attacker)] += units[i].hp
        units[i].hp = 0
        units[i].target = nil
        known[i] = 0
        night.companies[i].absent = .greatestFiniteMagnitude
    }

    private func occupy(_ w: Int, _ members: [Int], _ aim: Aim, _ posture: Posture, _ bold: Double, _ near: [Int]) {
        let wing = night.wings[w], at = Siege.spot(aim), side = army(wing.attacker)
        let local = foes(side, near: at, 30).filter { !wing.attacker || region(place($0)) == region(at) }
        let threat = (local + near).map(place)
        var ahead = wing.attacker ? Siege.by(18) : Siege.by(2, 0, 10)
        if let foe = threat.min(by: { far($0, at) < far($1, at) }) { ahead = foe }
        let d = max(1, far(ahead, at)), fx = (ahead.x - at.x) / d, fz = (ahead.z - at.z) / d
        for (k, i) in members.enumerated() {
            let kind = units[i].kind
            guard fit(i, bold) || (!wing.attacker && !local.isEmpty && units[i].hp > 0.2) else {
                let back = rear(wing.attacker, place(i))
                put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z))
                continue
            }
            var goal = Spot(at.x - fz * Double(k - 1) * 7 - (kind == 1 ? fx * 6 : 0), at.z + fx * Double(k - 1) * 7 - (kind == 1 ? fz * 6 : 0))
            if let f = wing.intent.front {
                let t = (Double(k) + 0.5) / Double(members.count)
                goal = Spot(f.a.x + (f.b.x - f.a.x) * t, f.a.z + (f.b.z - f.a.z) * t)
            }
            if posture == .dig { put(i, .dig, goal, aim); continue }
            if kind == 1 { put(i, .shoot, goal, aim); continue }
            let charge = posture == .assault || !local.isEmpty || (!near.isEmpty && bold > 0.3)
            put(i, charge ? .storm : .hold, goal, aim)
        }
        if members.allSatisfy({ far(place($0), night.companies[$0].goal) < 5 }), local.isEmpty { progress(wing.dispatch, .done) }
    }

    private func besiege(_ w: Int, _ all: [Int], _ aim: Aim, _ b: (at: Spot, wall: Int), _ posture: Posture, _ bold: Double, _ near: [Int]) {
        let wing = night.wings[w], wall = Site.walls[b.wall], shut = shutAim(aim)
        let mid = middle(all), inside = within(aim), inner = Siege.zone(inside)
        var members = all
        if !shut, wall.ring == .outer, Siege.ring(mid) == 0, posture == .assault || posture == .hold {
            if night.wings[w].formed { pour(members, b, inside, bold) } else { muster(w, members, b, bold, near) }
            return
        }
        let past = shut ? all.filter { region(place($0)) == region(inside) } : all
        if !past.isEmpty { occupy(w, past, .zone(inner), posture == .hold ? .hold : .assault, bold, near) }
        members.removeAll(where: past.contains)
        guard !members.isEmpty else { return }
        let room = [Site.Ring.outer: 1.0, .terrace: 0.72, .keep: 0.36][wall.ring]!
        let stage = Siege.off(b.at, b.wall, 25 * room)
        let fresh = members.filter { fit($0, bold) }
        let gathered = fresh.filter { far(place($0), stage) < 17 || far(place($0), b.at) < 24 }
        if !wing.formed, posture != .blockade, gathered.count == fresh.count, !fresh.isEmpty { night.wings[w].formed = true }
        let formed = night.wings[w].formed
        var crew: Int?
        if posture == .assault, isGate(aim) {
            let hands = fresh.filter { units[$0].kind == 2 || units[$0].kind == 0 && !wall.scalable }
            crew = hands.first { night.companies[$0].job == .ram && units[$0].fatigue < 0.65 } ?? hands.min { units[$0].fatigue - (units[$0].kind == 2 ? 0.25 : 0) < units[$1].fatigue - (units[$1].kind == 2 ? 0.25 : 0) }
        }
        for (k, i) in members.enumerated() {
            let kind = units[i].kind, across = Double(k - 1) * 8
            guard fresh.contains(i) else {
                let back = rear(true, place(i))
                put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z))
                continue
            }
            if night.companies[i].perch == b.wall { put(i, .storm, inside, .zone(inner)); continue }
            let hold = Siege.off(b.at, b.wall, 27 * room, across)
            if !formed { put(i, kind == 1 ? .shoot : .hold, hold, aim); continue }
            switch posture {
            case .build: put(i, kind == 1 ? .shoot : .shield, Siege.off(b.at, b.wall, (kind == 1 ? 22 : 17) * room, across), aim)
            case .assault where i == crew || kind == 2 && !isGate(aim): put(i, isGate(aim) ? .ram : .sap, Siege.off(b.at, b.wall, wall.thickness / 2 + 3), aim)
            case .assault where kind == 0 && wall.scalable && (night.stock[0].ladders >= 1 || ladder(b.wall, b.at) != nil):
                let spot = ladder(b.wall, b.at).map { night.ladders[$0].at } ?? rung(b)
                put(i, .scale, Siege.off(spot, b.wall, wall.thickness / 2 + 3), aim)
            case .assault, .probe, .feint: put(i, kind == 1 ? .shoot : .hold, Siege.off(b.at, b.wall, (kind == 1 ? 21 : 25) * room, across), aim)
            default: put(i, kind == 1 ? .shoot : .hold, hold, aim)
            }
        }
    }

    private func muster(_ w: Int, _ members: [Int], _ b: (at: Spot, wall: Int), _ bold: Double, _ near: [Int]) {
        let wing = night.wings[w]
        let allies = night.wings.filter { $0.attacker && $0.intent.aim == wing.intent.aim && $0.intent.posture == .assault && !$0.spent && $0.leg >= $0.intent.via.count && !$0.formed }.map(\.id)
        let slot = Double(allies.firstIndex(of: w) ?? 0) - Double(max(0, allies.count - 1)) / 2
        let stage = Siege.off(b.at, b.wall, 30, slot * 22)
        if !near.isEmpty, wing.intent.posture == .assault { occupy(w, members, .spot(stage), .assault, bold, near); return }
        for (k, i) in members.enumerated() {
            if fit(i, bold) { put(i, units[i].kind == 1 ? .shoot : .hold, Siege.off(b.at, b.wall, units[i].kind == 1 ? 25 : 31, slot * 22 + Double(k - 1) * 7), wing.intent.aim); continue }
            let back = rear(true, place(i))
            put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z))
        }
        guard wing.intent.posture == .assault else { return }
        func gathered(_ v: Int) -> Bool {
            let fresh = night.companies.filter { $0.wing == v && present($0.id) && !$0.detached && !$0.routed && $0.job != .rest }.map(\.id)
            return !fresh.isEmpty && fresh.allSatisfy { far(place($0), b.at) < 46 }
        }
        guard gathered(w) else { return }
        let since = wing.waiting ?? clock
        night.wings[w].waiting = since
        guard allies.allSatisfy(gathered) || clock - since > tuning.musterWait else { return }
        for v in allies where gathered(v) { night.wings[v].formed = true; night.wings[v].waiting = nil }
    }

    private func pour(_ members: [Int], _ b: (at: Spot, wall: Int), _ inside: Spot, _ bold: Double) {
        let zone = Siege.zone(inside)
        for (k, i) in members.enumerated() {
            guard fit(i, bold) else {
                let back = rear(true, place(i))
                put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z))
                continue
            }
            switch units[i].kind {
            case 0: put(i, .storm, Site.zones[zone].at, .zone(zone))
            case 1: put(i, .shoot, Siege.off(b.at, b.wall, 13), .zone(zone))
            default: put(i, .storm, inside, .zone(zone))
            }
        }
    }

    private func geared(_ i: Int) -> Bool {
        night.companies.contains { $0.gear && $0.wing == night.companies[i].wing && present($0.id) && far(place($0.id), place(i)) < 40 }
    }

    private func isGate(_ aim: Aim) -> Bool { if case .gate = aim { true } else { false } }

    private func rung(_ b: (at: Spot, wall: Int)) -> Spot {
        let choices = [10.0, -10, 15, -15].map { wallSpot(b.wall, Siege.off(b.at, b.wall, 0, $0)) }
        return choices.max { a, c in room(a) < room(c) } ?? b.at
    }

    private func room(_ p: Spot) -> Double { min(8, Site.gates.map { far($0.at, p) }.min() ?? 8) - far(p, Siege.by(18)) * 0.001 }

    private func ladder(_ wall: Int, _ at: Spot) -> Int? { night.ladders.firstIndex { $0.wall == wall && far($0.at, at) < 20 } }

    private func garrison(_ w: Int, _ members: [Int], _ aim: Aim, _ b: (at: Spot, wall: Int), _ posture: Posture, _ bold: Double, _ initiative: Double) {
        let wing = night.wings[w]
        var spot = b, target = aim
        if initiative > 0.35 {
            func threat(_ p: Spot) -> Double { mass(foes(1, near: p, 26, inside: false)) }
            let options: [Aim] = Site.gates.filter { $0.ring == .outer }.map { .gate($0.id) } + Siege.sections.filter { Site.walls[$0.wall].ring == .outer }.map { .section($0.id) }
            let mine = threat(b.at)
            let hot = options.filter { far(Siege.spot($0), b.at) < 46 }.max { threat(Siege.spot($0)) < threat(Siege.spot($1)) }
            if let hot, threat(Siege.spot(hot)) > mine + 0.8, let other = barrier(hot) { spot = other; target = hot }
        }
        let intruders = foes(1, near: spot.at, 42, inside: true)
        let crisis = !intruders.isEmpty || !foes(1, near: spot.at, 20).isEmpty
        let ladders = night.ladders.filter { $0.wall == spot.wall && far($0.at, spot.at) < 34 }
        var gate: Int?
        if case .gate(let g) = target { gate = g }
        let hurt = gate.map { night.gates[$0] } ?? 1
        for (k, i) in members.enumerated() {
            let kind = units[i].kind
            guard fit(i, bold) || (crisis && units[i].hp > 0.2 && night.companies[i].morale > 0.34) else {
                let back = rear(false, place(i))
                put(i, .rest, Spot(back.x + Double(k - 1) * 7, back.z))
                continue
            }
            if !intruders.isEmpty, kind != 1 { put(i, .storm, Siege.off(spot.at, spot.wall, -8), target); continue }
            if posture == .assault, kind != 1 { put(i, .storm, Siege.off(spot.at, spot.wall, 12), target); continue }
            if kind == 1 { put(i, .shoot, wallSpot(spot.wall, Siege.off(spot.at, spot.wall, 0, 8)), target, post: spot.wall); continue }
            if kind == 0, let l = ladders.max(by: { $0.raised < $1.raised }) { put(i, .hold, l.at, target, post: spot.wall); continue }
            if kind == 2, let gate, hurt < 0.92, night.stock[1].timber >= 1 { put(i, .repair, Siege.off(spot.at, spot.wall, -6), .gate(gate)); continue }
            put(i, .hold, Siege.off(spot.at, spot.wall, -9, Double(k - 1) * 5), target)
        }
        if !crisis, members.allSatisfy({ far(place($0), night.companies[$0].goal) < 5 }) { progress(wing.dispatch, .done) }
    }

    private func progress(_ id: Int?, _ p: Progress) {
        guard let id, let i = night.dispatches.firstIndex(where: { $0.id == id }), !night.dispatches[i].closed, !(night.dispatches[i].wish && p == .done) else { return }
        night.dispatches[i].progress = p
        if night.dispatches[i].closed { night.dispatches[i].ended = clock }
    }

    private func follow(_ w: Int) {
        guard let next = night.wings[w].next.first else { return }
        if let id = night.wings[w].dispatch, let d = night.dispatches.first(where: { $0.id == id }), !d.closed { return }
        night.wings[w].next.removeFirst()
        begin(w, next.intent, next.dispatch)
    }

    private func settleTask(_ id: Int) {
        let c = night.companies[id], u = units[id], here = place(id)
        guard present(id) else { return release(id, .blocked("Company lost")) }
        guard !c.routed else { return release(id, .blocked("Company routed")) }
        guard let aim = c.aim else {
            if c.job == .rest {
                put(id, .rest, rear(c.attacker, here))
                if u.fatigue < 0.1 && c.morale > 0.75 { release(id, .done) }
            }
            return
        }
        if u.hp < 0.2 || c.morale < 0.3 { return release(id, .blocked("Losses too heavy")) }
        if let prey = c.prey, let seen = night.contacts[army(c.attacker)].first(where: { $0.id == prey }) { night.companies[id].aim = .spot(Spot(seen.x, seen.z)) }
        let there = Siege.spot(night.companies[id].aim ?? aim)
        if c.attacker, [.storm, .ram, .scale, .sap].contains(c.job), let b = barrier(aim), shutAim(aim) {
            let wall = Site.walls[b.wall]
            if u.kind == 0, wall.scalable, night.stock[0].ladders >= 1 || ladder(b.wall, b.at) != nil {
                let spot = ladder(b.wall, b.at).map { night.ladders[$0].at } ?? rung(b)
                if c.perch == nil { put(id, .scale, Siege.off(spot, b.wall, wall.thickness / 2 + 3), aim) }
            } else { put(id, isGate(aim) ? .ram : .sap, Siege.off(b.at, b.wall, wall.thickness / 2 + 3), aim) }
            return
        }
        switch c.job {
        case .repair:
            if case .gate(let g) = aim { put(id, .repair, Siege.off(there, Siege.gateWall[g], -6), aim); if night.gates[g] >= 0.99 { release(id, .done) } }
        case .ram:
            if let b = barrier(aim), shutAim(aim) { put(id, .ram, Siege.off(b.at, b.wall, Site.walls[b.wall].thickness / 2 + 3), aim) } else { put(id, .storm, within(aim), aim) }
        case .scale, .sap: put(id, .storm, within(aim), aim)
        case .storm: put(id, .storm, c.attacker ? within(aim) : there, aim)
        case .shoot, .hold:
            if let b = barrier(aim) {
                if c.attacker { put(id, c.job, Siege.off(b.at, b.wall, Site.walls[b.wall].ring == .outer ? 21 : 9), aim) } else {
                    put(id, c.job, u.kind == 1 ? wallSpot(b.wall, Siege.off(b.at, b.wall, 0, 8)) : Siege.off(b.at, b.wall, -9), aim, post: u.kind == 1 ? b.wall : nil)
                }
            } else { put(id, c.job, there, aim) }
        default: put(id, c.job, there, aim)
        }
        if far(here, night.companies[id].goal) < 4, [.march, .hold, .shoot].contains(c.job) { progress(c.dispatch, .done) }
        if c.job == .burn, case .building(let b)? = c.aim, night.places[b].fire > 0.05 { return release(id, .done) }
        if night.companies[id].stuck { progress(c.dispatch, .blocked("No way through")) }
    }

    private func aim() {
        for i in units.indices {
            guard steady(i) else { units[i].target = nil; continue }
            let u = units[i], c = night.companies[i], side = army(u.attacker), here = place(i)
            var best: Int?, score = Double.infinity
            let reach = tuning.bowRange + ((eye(i) - c.y - 1.7) * tuning.bowHeight).clamped(0, 8)
            for v in units where v.attacker != u.attacker && v.hp > 0 {
                let d = hypot(v.x - u.x, v.z - u.z)
                guard d < 46 else { continue }
                let close = d < Siege.reach && touching(i, v.id)
                if !close {
                    guard u.kind == 1, u.ammo > 0, c.job != .rest, night.seen[side][v.id] else { continue }
                    let lift = ((eye(i) - eye(v.id)) * tuning.bowHeight).clamped(-8, 12)
                    guard d <= reach + max(-8, lift - 4), sightline(i, v.id) else { continue }
                }
                let value = d - (close ? 100 : 0) - (u.target == v.id ? (close ? 40 : 2) : 0) + (night.companies[v.id].routed ? 20 : 0)
                if value < score { score = value; best = v.id }
            }
            units[i].target = best
            if c.job == .storm, c.perch == nil {
                let mine = c.attacker ? region(here) : 0
                let foe = units.filter { v in
                    v.attacker != u.attacker && v.hp > 0 && night.seen[side][v.id] && !night.companies[v.id].routed && night.companies[v.id].perch == nil
                        && far(place(v.id), here) < 30 && (!c.attacker || region(place(v.id)) == mine) && (c.attacker || Siege.ring(place(v.id)) > 0 || Siege.ring(here) == 0 || Siege.ring(c.goal) == 0)
                }.min { far(place($0.id), here) < far(place($1.id), here) }
                night.companies[i].path = foe.map { clear(here, place($0.id), u.attacker) ? [place($0.id)] : night.companies[i].path } ?? night.companies[i].path
                if let foe, clear(here, place(foe.id), u.attacker) { night.companies[i].pathGoal = nil; continue }
            }
            steer(i)
        }
        for i in units.indices where present(i) && night.companies[i].routed {
            night.companies[i].goal = rear(units[i].attacker, place(i))
            steer(i)
        }
    }

    private func stir(_ i: Int) {
        night.companies[i].pathGoal = nil
        steer(i)
    }

    private func steer(_ i: Int) {
        let c = night.companies[i], here = place(i)
        night.companies[i].pathAge += Double(Siege.beat) / Siege.rate
        guard c.perch == nil, c.glide == nil else { return }
        let goal = c.post.map { Siege.off(c.goal, $0, -(Site.walls[$0].thickness / 2 + 2.5)) } ?? c.goal
        if let old = c.pathGoal, far(old, goal) < 3, c.pathStamp == night.topology, !c.stuck || c.pathAge < 8 { return }
        if c.pathGoal != nil, c.pathAge < 1 { return }
        night.companies[i].pathAge = 0
        night.companies[i].pathGoal = goal
        night.companies[i].pathStamp = night.topology
        if far(here, goal) < 40, clear(here, goal, c.attacker) { night.companies[i].path = [goal]; night.companies[i].stuck = false; return }
        if c.attacker, region(here) != region(goal) { night.companies[i].path = []; night.companies[i].stuck = true; return }
        let path = ground.path(here, goal) { passable($0, c.attacker) }
        night.companies[i].path = path ?? []
        night.companies[i].stuck = path == nil
    }

    private func march() {
        let dt = 1 / Siege.rate
        if night.ticks % 30 == 0 {
            for i in night.companies.indices where present(i) {
                var total = 0.0, last = place(i)
                for p in night.companies[i].path { total += far(last, p); last = p }
                night.companies[i].left = total
            }
        }
        for i in units.indices where present(i) {
            let c = night.companies[i], u = units[i], here = place(i)
            let contact = u.target.map { touching(i, $0) } ?? false
            let top = c.perch.map { Site.walls[$0].height } ?? 0
            if c.lift != top { night.companies[i].lift += (top - c.lift).clamped(-tuning.liftPace * dt, tuning.liftPace * dt) }
            if let g = c.glide {
                let d = far(here, g), step = min(d, tuning.glidePace * dt)
                if d < 0.2 { night.companies[i].glide = nil; night.companies[i].pathGoal = nil; continue }
                turn(i, atan2(g.x - u.x, g.z - u.z), dt)
                units[i].x += (g.x - u.x) / d * step
                units[i].z += (g.z - u.z) / d * step
                night.companies[i].y = Ground.height(units[i].x, units[i].z)
                night.companies[i].speed = 0
                continue
            }
            if contact, let t = u.target { turn(i, atan2(units[t].x - u.x, units[t].z - u.z), dt) }
            if contact || c.path.isEmpty { night.companies[i].speed = max(0, c.speed - 2 * tuning.quicken * dt) }
            if contact, !c.routed, c.job != .rest { night.companies[i].climb = 0; continue }
            if let perch = c.perch { patrol(i, perch, dt); continue }
            if let post = c.post, !c.routed, far(here, Siege.off(c.goal, post, -(Site.walls[post].thickness / 2 + 2.5))) < 3 {
                night.companies[i].climb += dt
                if c.climb >= tuning.stairs { mount(i, post, c.goal) }
                continue
            }
            guard let next = c.path.first else { night.companies[i].cohesion = min(1, c.cohesion + tuning.formUp * dt); continue }
            let d = far(here, next)
            if d < (c.path.count > 1 ? 1.2 : 0.4) { night.companies[i].path.removeFirst(); continue }
            let cell = Ground.cell(u.x, u.z), climb = Ground.map.climb[cell]
            let dx = (next.x - u.x) / d, dz = (next.z - u.z) / d
            let rise = Ground.height(u.x + dx, u.z + dz) - c.y
            var pace = (c.routed ? tuning.routPace : tuning.marchPace[u.kind]) * c.people.pace * Ground.ease(cell, rise)
            pace *= (1 - 0.3 * u.fatigue) * (0.7 + 0.3 * c.cohesion)
            if climb { pace *= tuning.climbLight[u.kind] * c.people.climb * (1 - 0.35 * night.storm) }
            let wing = night.wings[c.wing]
            if wing.intent.torches == .dark { pace *= tuning.darkPace + (climb ? -0.1 : 0) }
            if c.job == .storm, !c.routed, u.fatigue < 0.8, !foes(army(u.attacker), near: here, 16).isEmpty { pace *= tuning.chargePace }
            if !c.detached, !c.routed, c.job == .march {
                let mates = night.companies.filter { $0.wing == c.wing && !$0.detached && !$0.routed && present($0.id) && $0.job == .march }
                let mean = mates.reduce(0) { $0 + $1.left } / Double(max(1, mates.count))
                if c.left < mean - 12 { pace *= 0.5 }
            }
            let speed = min(pace, c.speed + tuning.quicken * dt)
            night.companies[i].speed = speed
            let step = min(d, speed * dt)
            units[i].x += dx * step
            units[i].z += dz * step
            night.companies[i].y = Ground.height(units[i].x, units[i].z)
            turn(i, atan2(dx, dz), dt)
            night.companies[i].dug = max(0, c.dug - step * 0.1)
            if climb {
                night.companies[i].cohesion = max(0.25, c.cohesion - tuning.stringOut * dt / c.people.climb)
                if u.kind == 2 { night.companies[i].gear = false }
                let slip = tuning.fall * step * tuning.armour[u.kind] / c.people.climb * (1 + abs(rise)) * (wing.intent.torches == .dark ? tuning.darkRisk : 1) * (1 + tuning.stormRisk * night.storm)
                lost(i, slip)
            } else if !contact { night.companies[i].cohesion = min(1, c.cohesion + tuning.formUp * dt * (c.path.count < 2 ? 1 : 0.35)) }
        }
        for i in units.indices where steady(i) && night.companies[i].perch == nil {
            for j in units.indices where j > i && steady(j) && units[j].attacker == units[i].attacker && night.companies[j].perch == nil {
                let a = units[i], b = units[j], ox = a.x - b.x, oz = a.z - b.z
                guard abs(ox) < 5.4, abs(oz) < 5.4 else { continue }
                let d = hypot(ox, oz)
                guard d < 5.4, !Ground.map.climb[Ground.cell(a.x, a.z)] else { continue }
                let step = tuning.separation * dt / 2, nx = d < 0.01 ? 1 : ox / d, nz = d < 0.01 ? 0 : oz / d
                nudge(i, nx * step, nz * step)
                nudge(j, -nx * step, -nz * step)
            }
        }
    }

    private func turn(_ i: Int, _ to: Double, _ dt: Double) {
        let from = night.companies[i].heading, off = atan2(sin(to - from), cos(to - from))
        night.companies[i].heading = from + off.clamped(-tuning.turnRate * dt, tuning.turnRate * dt)
    }

    private func nudge(_ i: Int, _ dx: Double, _ dz: Double) {
        let u = units[i], x = (u.x + dx).clamped(Site.west, Site.east), z = (u.z + dz).clamped(Site.north, Site.south)
        let from = Ground.cell(u.x, u.z), to = Ground.cell(x, z)
        if to != from, Ground.map.code[to] != 0 || !passable(to, u.attacker) { return }
        units[i].x = x
        units[i].z = z
        night.companies[i].y = Ground.height(x, z)
    }

    private func lost(_ i: Int, _ amount: Double) {
        units[i].hp = max(0, units[i].hp - amount)
        known[i] = units[i].hp
        night.companies[i].morale = max(0, night.companies[i].morale - amount * 0.5)
        if units[i].hp < tuning.brokenStrength {
            units[i].hp = 0
            known[i] = 0
            lose(i, Hit(source: .fall, attacker: !units[i].attacker, unit: nil, target: .unit(i), amount: amount), amount)
        }
    }

    private func mount(_ i: Int, _ wall: Int, _ at: Spot) {
        let p = wallSpot(wall, at)
        night.companies[i].glide = p
        night.companies[i].perch = wall
        night.companies[i].climb = 0
        night.companies[i].path = []
        night.companies[i].pathGoal = nil
    }

    private func dismount(_ i: Int, _ inward: Bool) {
        guard let wall = night.companies[i].perch else { return }
        let p = Siege.off(place(i), wall, (inward ? -1 : 1) * (Site.walls[wall].thickness / 2 + 3))
        let at = Ground.nearest(Ground.cell(p.x, p.z)) { passable($0, units[i].attacker) && Ground.map.code[$0] == 0 && (Siege.ring(Ground.spot($0)) > 0) == (inward || Site.walls[wall].ring != .outer) }.map(Ground.spot) ?? p
        night.companies[i].glide = at
        night.companies[i].perch = nil
        night.companies[i].climb = 0
        night.companies[i].pathGoal = nil
        night.companies[i].pathAge = 9
    }

    private func patrol(_ i: Int, _ wall: Int, _ dt: Double) {
        let c = night.companies[i], u = units[i], here = place(i)
        night.companies[i].foothold = max(0, c.foothold - dt)
        let foe = units.filter { $0.attacker != u.attacker && $0.hp > 0 && night.companies[$0.id].perch == wall && !night.companies[$0.id].routed }.map { place($0.id) }.min { far($0, here) < far($1, here) }
        var goal: Spot?
        if c.attacker { if !c.routed, let foe, far(foe, here) < 24 { goal = foe } } else if c.post == wall, !c.routed { goal = wallSpot(wall, c.goal) }
        guard let goal else {
            night.companies[i].climb += dt
            if c.climb >= tuning.stairs { dismount(i, c.attacker ? !c.routed && c.job != .rest : true) }
            return
        }
        night.companies[i].climb = 0
        let d = far(goal, here)
        guard d > 0.4 else { return }
        let step = min(d, 0.8 * dt)
        turn(i, atan2(goal.x - here.x, goal.z - here.z), dt)
        units[i].x += (goal.x - here.x) / d * step
        units[i].z += (goal.z - here.z) / d * step
        night.companies[i].y = Ground.height(units[i].x, units[i].z)
    }

    func power(_ i: Int) -> Double {
        let u = units[i], c = night.companies[i]
        let boost = boosts.indices.contains(i) ? boosts[i] : Boost()
        let spirit = max(u.rallied > 0 ? tuning.rallyPower : 1, boost.aura)
        return (0.4 + 0.6 * u.hp) * (1 - tuning.fatiguePower * u.fatigue) * (0.7 + 0.4 * c.morale) * (1 - tuning.cohesionPower * (1 - c.cohesion)) * spirit * boost.power * (c.foothold > 0 ? tuning.footholdPower : 1)
    }

    private func gather() {
        let boosters = modules.compactMap { $0 as? SiegeBooster }
        guard !boosters.isEmpty else { return }
        boosts = units.map { u in
            boosters.reduce(into: Boost()) { sum, module in
                let b = module.boost(u)
                if b.aura.isFinite { sum.aura = max(sum.aura, b.aura) }
                if b.power.isFinite { sum.power *= max(0, b.power) }
                if b.shelter.isFinite { sum.shelter *= max(0, b.shelter) }
            }
        }
    }

    private func cover(_ from: Int, _ to: Int) -> Double {
        let c = night.companies[to], here = place(to)
        var value = 1.0
        if c.perch != nil { value = tuning.wallCover } else if let b = c.inside { value = 1 - tuning.houseCover * night.places[b].standing } else if c.attacker, let aim = c.aim, case .gate(let g) = aim, far(here, Site.gates[g].at) < 30 { value *= 1 - (1 - tuning.mantletCover) * night.mantlets[g] }
        value *= 1 - tuning.digCover * c.dug
        value *= 1 - 0.4 * Ground.map.hide[Ground.cell(here.x, here.z)]
        return value * (1 - ((eye(to) - eye(from)) * 0.012).clamped(0, 0.25))
    }

    private func fight() {
        gather()
        let dt = 1 / Siege.rate, units = self.units, count = units.count
        var harm = [Double](repeating: 0, count: count)
        var shock = harm, press = harm, sideways = harm, ahead = harm
        var worst = [(amount: Double, hit: Hit)?](repeating: nil, count: count)
        var gates = [Double](repeating: 0, count: Site.gates.count), walls = [Double](repeating: 0, count: Siege.sections.count)
        var gateSource = [Hit.Source](repeating: .ram, count: gates.count), wallSource = [Hit.Source](repeating: .shell, count: walls.count)
        for i in 0..<count where units[i].hp != known[i] { strays += 1 }

        func strike(_ hit: Hit) {
            guard hit.amount.isFinite else { return }
            switch hit.target {
            case .unit(let i):
                guard units.indices.contains(i), units[i].hp > 0 else { return }
                let amount = hit.amount < 0 ? hit.amount : hit.amount * (boosts.indices.contains(i) ? boosts[i].shelter : 1)
                harm[i] += amount
                shock[i] += hit.shock
                if amount > worst[i]?.amount ?? 0 { worst[i] = (amount, hit) }
            case .gate(let i):
                guard hit.attacker, gates.indices.contains(i) else { return }
                if let masonry {
                    let shell = hit.source == .shell, at = Site.gates[i].at
                    masonry.strike(Blow(target: .gate(i), source: hit.source, at: at, y: Ground.height(at.x, at.z) + 2, mass: shell ? tuning.shellMass : 0, speed: shell ? tuning.shellImpact : 0, damage: max(0, hit.amount)), self)
                    gateSource[i] = hit.source
                    return
                }
                gates[i] += max(0, hit.amount) / (night.braces[i] * tuning.gateTough[i])
                gateSource[i] = hit.source
            case .section(let i):
                guard hit.attacker, walls.indices.contains(i) else { return }
                if let masonry {
                    let shell = hit.source == .shell, at = Siege.sections[i].at
                    masonry.strike(Blow(target: .section(i), source: hit.source, at: at, y: Ground.height(at.x, at.z) + 3, mass: shell ? tuning.shellMass : 0, speed: shell ? tuning.shellImpact : 0, damage: max(0, hit.amount)), self)
                    wallSource[i] = hit.source
                    return
                }
                walls[i] += max(0, hit.amount) / night.thick[i]
                wallSource[i] = hit.source
            }
        }

        for i in 0..<count where steady(i) {
            let u = units[i], c = night.companies[i]
            if let t = u.target, units[t].hp > 0 {
                let foe = units[t]
                if touching(i, t) {
                    let rate = (u.attacker ? tuning.attackMelee : tuning.defendMelee)[u.kind][foe.kind]
                    let exposed = night.companies[t].routed || night.companies[t].job == .rest ? 1.4 : 1
                    let slope = 1 + tuning.heightPower * (c.y - night.companies[t].y).clamped(-6, 6)
                    strike(Hit(source: .melee, attacker: u.attacker, unit: i, target: .unit(t), amount: rate * power(i) * c.people.melee * exposed * slope * dt))
                    press[t] += power(i)
                    let d = max(0.1, hypot(u.x - foe.x, u.z - foe.z))
                    ahead[t] += (u.x - foe.x) / d
                    sideways[t] += (u.z - foe.z) / d
                } else if u.kind == 1, u.ammo > 0, u.reload <= 0 {
                    self.units[i].ammo -= 1
                    self.units[i].reload = tuning.bowReload * (1 + 0.25 * u.fatigue) * (c.inside.map { 1.5 - 0.5 * night.places[$0].loopholes } ?? 1)
                    self.units[i].lastShot = clock
                    let amount = (u.attacker ? tuning.attackArrows : tuning.defendArrows)[foe.kind] * power(i) * c.people.bows * cover(i, t)
                    strike(Hit(source: .arrows, attacker: u.attacker, unit: i, target: .unit(t), amount: amount))
                    emit(Event(kind: .volley, source: .arrows, side: u.attacker, unit: i, wave: u.wave, target: t, x: foe.x, y: eye(t), z: foe.z, amount: amount))
                }
            } else if u.attacker, c.job == .ram || c.job == .sap, let aim = c.aim, far(place(i), c.goal) < 4.5 {
                if case .gate(let g) = aim, night.gates[g] > 0 {
                    strike(Hit(source: .ram, attacker: true, unit: i, target: .gate(g), amount: (geared(i) ? tuning.gateRam : tuning.gateAxe) * power(i) * c.people.labour * dt))
                } else if case .section(let s) = aim, night.sections[s] > 0 {
                    strike(Hit(source: .sap, attacker: true, unit: i, target: .section(s), amount: tuning.sapWall * power(i) * c.people.labour * (u.kind == 2 ? 1 : 0.4) * dt))
                }
            }
        }
        let now = clock
        let landed = night.shells.filter { $0.lands <= now }
        if !landed.isEmpty { night.shells.removeAll { $0.lands <= now } }
        for s in landed {
            let at = Spot(s.x, s.z)
            var impact = Event(kind: .impact, source: .shell, side: s.attacker, target: s.engine, x: s.x, y: s.y, z: s.z, amount: tuning.shellCompany)
            for u in units where u.hp > 0 {
                let reach = 1 - far(place(u.id), at) / tuning.shellRadius
                if reach > 0 { strike(Hit(source: .shell, attacker: s.attacker, unit: nil, target: .unit(u.id), amount: tuning.shellCompany * reach, shock: tuning.shellShock * reach)) }
            }
            if s.attacker {
                if let g = Site.gates.first(where: { far($0.at, at) < $0.width / 2 + 1 && night.gates[$0.id] > 0 }) {
                    impact.gate = g.id
                    impact.amount = tuning.shellGate
                    strike(Hit(source: .shell, attacker: true, unit: nil, target: .gate(g.id), amount: tuning.shellGate))
                } else if let section = Siege.sections.first(where: { far($0.at, at) < 5 && night.sections[$0.id] > 0 }) {
                    impact.section = section.id
                    impact.amount = tuning.shellWall
                    strike(Hit(source: .shell, attacker: true, unit: nil, target: .section(section.id), amount: tuning.shellWall))
                }
            }
            if let b = Site.buildings.first(where: { far($0.at, at) < $0.width / 2 + 1 && night.places[$0.id].usable }) { batter(b.id, tuning.shellHouse, s.attacker, .shell) }
            for e in night.engines where e.attacker != s.attacker && far(e.at, at) < 4 { night.engines[e.id].health -= 0.25 }
            emit(impact)
        }
        for case let module as SiegeStriker in modules { for hit in module.hits(self) { strike(hit) } }

        for i in 0..<count where units[i].hp > 0 {
            let loss = harm[i]
            if loss == 0, shock[i] == 0, press[i] == 0 { continue }
            var hp = min(1, self.units[i].hp - loss)
            let mine = power(i), ringed = press[i] > 0 && hypot(ahead[i], sideways[i]) < 0.6 && press[i] > mine * 1.2
            night.companies[i].wounded += max(0, loss) * tuning.woundedShare
            night.companies[i].morale = (night.companies[i].morale - max(0, loss) * tuning.lossMorale - shock[i]
                - (press[i] > mine * 1.3 ? tuning.outnumberedMorale * dt : 0) - (ringed ? tuning.flankedMorale * dt : 0)).clamped(0, 1)
            if hp < tuning.brokenStrength { hp = 0 }
            self.units[i].hp = hp
            if hp <= 0 { lose(i, worst[i]?.hit, loss) }
            if press[i] > 0, hp > 0, !night.companies[i].routed, night.companies[i].perch == nil, press[i] > mine * 1.15 {
                let l = max(0.3, hypot(ahead[i], sideways[i])), step = tuning.push * min(2, press[i] / max(0.1, mine) - 1) * dt
                nudge(i, -ahead[i] / l * step, -sideways[i] / l * step)
            }
        }
        for i in 0..<count where steady(i) && night.companies[i].morale < tuning.breakAt { rout(i) }
        for i in 0..<count { if let t = self.units[i].target, self.units[t].hp <= 0 { self.units[i].target = nil } }
        if let masonry {
            for i in walls.indices { walls[i] = night.sections[i] - masonry.standing(section: i) }
            for i in gates.indices {
                gates[i] = night.gates[i] - masonry.standing(gate: i)
                if gates[i] < 0 {
                    if night.gates[i] <= 0 { night.topology += 1 }
                    night.gates[i] -= gates[i]
                }
            }
            for i in night.places.indices { let fall = night.places[i].standing - masonry.standing(building: i); if fall > 0 { wear(i, fall, true) } }
        }
        for i in walls.indices where walls[i] != 0 && night.sections[i] > 0 {
            night.sections[i] = max(0, night.sections[i] - walls[i])
            if night.sections[i] <= 0 {
                night.topology += 1
                let s = Siege.sections[i]
                for c in night.companies where c.perch == s.wall && present(c.id) && far(place(c.id), s.at) < 5 { dismount(c.id, !c.attacker); lost(c.id, 0.12) }
                night.ladders.removeAll { $0.wall == s.wall && far($0.at, s.at) < 6 }
                emit(Event(kind: .break, source: wallSource[i], side: true, section: i, x: s.at.x, y: Ground.height(s.at.x, s.at.z), z: s.at.z, amount: walls[i]))
                broke(.section(i))
            }
        }
        for i in gates.indices where gates[i] > 0 && night.gates[i] > 0 {
            night.gates[i] = max(0, night.gates[i] - gates[i])
            if night.gates[i] <= 0 { opened(i, gateSource[i], gates[i]) }
        }
        known = self.units.map(\.hp)
    }

    private func opened(_ g: Int, _ source: Hit.Source, _ amount: Double) {
        night.gates[g] = 0
        night.topology += 1
        let at = Site.gates[g].at
        emit(Event(kind: .break, source: source, side: true, gate: g, x: at.x, y: Ground.height(at.x, at.z), z: at.z, amount: amount))
        broke(.gate(g))
    }

    private func broke(_ aim: Aim) {
        let at = Siege.spot(aim)
        notify(false, .urgent, "\(Siege.capital(Siege.name(aim))) is broken.", wing: nil, at, wait: travel(at, false))
        notify(true, .news, "\(Siege.capital(Siege.name(aim))) is open.", wing: nil, at, wait: travel(at, true))
    }

    private func lose(_ i: Int, _ hit: Hit?, _ amount: Double) {
        let u = units[i]
        units[i].target = nil
        release(i, .blocked("Company lost"))
        night.companies[i].absent = clock + tuning.musterTime
        emit(Event(kind: .death, source: hit?.source, side: u.attacker, unit: i, wave: u.wave, target: hit?.unit ?? -1, x: u.x, y: night.companies[i].y, z: u.z, amount: amount))
        notify(u.attacker, .warning, "\(Siege.kinds[u.kind]) of \(leader(night.companies[i].wing)) are lost.", wing: night.companies[i].wing, place(i))
        risk(i, tuning.captainRisk)
    }

    private func rout(_ i: Int) {
        night.companies[i].routed = true
        night.companies[i].job = .flee
        night.companies[i].post = nil
        units[i].target = nil
        release(i, .blocked("Company routed"))
        let u = units[i]
        emit(Event(kind: .rout, side: u.attacker, unit: i, wave: u.wave, x: u.x, z: u.z, amount: u.hp))
        notify(u.attacker, .warning, "\(Siege.kinds[u.kind]) of \(leader(night.companies[i].wing)) have broken.", wing: night.companies[i].wing, place(i))
        for j in units.indices where j != i && steady(j) && units[j].attacker == u.attacker && far(place(j), place(i)) < 14 {
            night.companies[j].morale = max(0, night.companies[j].morale - tuning.routShock)
        }
        risk(i, tuning.captainRisk * 0.15)
    }

    private func risk(_ i: Int, _ chance: Double) {
        guard !modules.contains(where: { $0 is SiegeOfficers }), let captain = night.wings[night.companies[i].wing].captain else { return }
        let escort = night.companies.filter { $0.wing == night.companies[i].wing && $0.id != i && present($0.id) }
        guard night.dice.next() < chance / Double(1 + escort.count) else { return }
        fall(captain)
    }

    private func recover(_ dt: Double) {
        let short = [cut(0), cut(1)]
        for i in units.indices where present(i) {
            let u = units[i], c = night.companies[i], side = army(u.attacker), here = place(i)
            let contact = u.target.map { touching(i, $0) } ?? false
            let moving = c.perch == nil && !c.path.isEmpty && c.left > 1.5 && !contact
            let resting = !contact && !moving && (c.job == .rest || c.routed)
            let working = [.ram, .sap, .repair, .shield, .scale, .dig, .burn, .demolish, .loophole, .garrison].contains(c.job) && !moving
            if c.inside != nil, c.job != .garrison, c.job != .loophole { night.companies[i].inside = nil }
            let climb = Ground.map.climb[Ground.cell(u.x, u.z)]
            let fatigue = contact || working ? tuning.fightFatigue * (contact ? 1 : tuning.workEffort) : moving ? tuning.marchFatigue * (climb ? tuning.climbFatigue / c.people.climb * (u.kind == 2 ? 1.5 : 1) : 1) : resting ? -tuning.restFatigue : -tuning.standFatigue
            units[i].fatigue = (u.fatigue + fatigue * dt * (u.rallied > 0 && fatigue > 0 ? 0.6 : 1)).clamped(0, 1)
            let captain = night.wings[c.wing].captain.map { night.captains[$0].steadiness } ?? 0
            var spirit = contact ? 0 : resting ? tuning.restMorale : u.target == nil && !c.routed ? tuning.standMorale : 0
            spirit += captain * tuning.captainAura * (contact ? 0.5 : 1)
            let cap = 0.55 + 0.4 * u.hp
            if c.morale < cap { night.companies[i].morale = min(cap, c.morale + spirit * dt) }
            if !u.attacker, night.encircled >= 1 { night.companies[i].morale = max(0.3, night.companies[i].morale - tuning.blockadeMorale * dt) }
            let tended = aided(c.wing, .surgeons)
            if resting || (tended && !contact), c.wounded > 0, u.hp < 1 {
                let healed = min(c.wounded, tuning.tendRate * dt * (tended ? 4 : 1), 1 - u.hp)
                night.companies[i].wounded -= healed
                units[i].hp += healed
                known[i] = units[i].hp
            }
            if resting, !c.routed, u.target == nil, units[i].hp < 0.95, !cut(side) {
                if night.draft[side] <= 0, night.ready[side] > 0 { night.ready[side] -= 1; night.draft[side] += 1 }
                let joined = min(night.draft[side], tuning.fillRate * dt, 1 - units[i].hp)
                if joined > 0 {
                    night.draft[side] -= joined
                    units[i].hp += joined
                    night.companies[i].wounded = min(night.companies[i].wounded, 1 - units[i].hp)
                    known[i] = units[i].hp
                }
            }
            if u.kind == 1, u.ammo < tuning.quiver, !contact, !short[side], u.target == nil || c.job == .rest, night.stock[side].arrows >= 1 / Double(tuning.quiver) {
                let slow = 1 + max(0, far(here, depot(u.attacker)) - 30) / tuning.refillReach
                if night.ticks / Siege.beat % max(1, Int(tuning.refill * slow / dt)) == i {
                    units[i].ammo += 1
                    night.stock[side].arrows -= 1 / Double(tuning.quiver)
                }
            }
            if u.kind == 2, !c.gear, resting, far(here, depot(u.attacker)) < 40 { night.companies[i].gear = true }
            if c.routed, night.companies[i].morale >= tuning.steadyAt {
                night.companies[i].routed = false
                night.companies[i].job = .rest
                emit(Event(kind: .rally, side: u.attacker, unit: i, wave: u.wave, x: u.x, z: u.z, amount: u.hp))
                notify(u.attacker, .news, "\(Siege.kinds[u.kind]) of \(leader(c.wing)) have rallied.", wing: c.wing, here)
            }
            if working, !contact { work(i, c, dt) }
        }
    }

    private func work(_ i: Int, _ c: Company, _ dt: Double) {
        let effort = power(i) * dt * c.people.labour * (aided(c.wing, .engineers) ? 2 : 1), side = army(c.attacker), here = place(i)
        guard far(here, c.goal) < 5 else { return }
        if case .building(let b)? = c.aim, night.places[b].usable, far(here, Site.buildings[b].at) < Site.buildings[b].width / 2 + 8 {
            let at = Site.buildings[b].at, taken = foes(side, near: at, 9).isEmpty
            switch c.job {
            case .garrison, .loophole:
                guard taken else { return }
                if night.places[b].holder != c.attacker {
                    night.places[b].holder = c.attacker
                    emit(Event(kind: .building, side: c.attacker, unit: i, building: b, x: at.x, z: at.z))
                    notify(c.attacker, .news, "We hold \(Siege.name(.building(b))).", wing: c.wing, at)
                }
                let crowd = night.companies.filter { $0.inside == b && $0.id != i }.reduce(0.0) { $0 + units[$1.id].hp * Double(Siege.companySize) }
                if c.inside == nil, crowd + units[i].hp * Double(Siege.companySize) <= Double(max(Site.buildings[b].garrison, Siege.companySize)) { night.companies[i].inside = b }
                if c.job == .loophole { night.places[b].loopholes = min(1, night.places[b].loopholes + tuning.loophole * effort) }
            case .burn:
                        for fire in fires { fire.ignite(at, heat: tuning.torchHeat * power(i), building: b, self) }
                if fires.isEmpty, night.places[b].fire <= 0 {
                    night.places[b].kindled += tuning.ignite * effort * (1 - 0.6 * night.storm) * (0.4 + 0.6 * Site.buildings[b].fuel)
                    if night.places[b].kindled >= 1 {
                        night.places[b].fire = 0.05
                        emit(Event(kind: .fire, side: c.attacker, unit: i, building: b, x: at.x, z: at.z))
                    }
                }
            case .demolish: batter(b, tuning.demolish * effort * (Site.buildings[b].fabric == .stone ? 0.5 : 1), c.attacker, .ram)
            default: break
            }
        }
        switch c.job {
        case .shield:
            guard let aim = c.aim, case .gate(let g) = aim, night.mantlets[g] < 1, night.stock[side].timber > 0 else { return }
            let made = min(1 - night.mantlets[g], tuning.raiseMantlet * effort)
            night.mantlets[g] += made
            night.stock[side].timber = max(0, night.stock[side].timber - made * tuning.repairTimber)
        case .dig: night.companies[i].dug = min(1, c.dug + tuning.digRate * effort)
        case .repair:
            guard let aim = c.aim, case .gate(let g) = aim, night.stock[side].timber > 0, night.gates[g] < 1 else { return }
            let quiet = foes(1, near: Site.gates[g].at, 14).isEmpty
            guard night.gates[g] > 0 || quiet else { return }
            let made = min(1 - night.gates[g], tuning.repairGate * effort * (quiet ? 1 : tuning.repairUnderAttack))
            if let masonry { masonry.mend(gate: g, by: made) } else {
                if night.gates[g] <= 0 { night.topology += 1 }
                night.gates[g] += made
            }
            night.stock[side].timber = max(0, night.stock[side].timber - made * tuning.repairTimber)
        case .scale:
            guard let aim = c.aim, let b = barrier(aim) else { return }
            var k = night.ladders.firstIndex { $0.wall == b.wall && far($0.at, here) < 7 }
            if k == nil, night.stock[0].ladders >= 1 {
                night.stock[0].ladders -= 1
                night.ladders.append(Ladder(id: night.nextLadder, wall: b.wall, at: wallSpot(b.wall, here)))
                night.nextLadder += 1
                k = night.ladders.count - 1
            }
            guard let k else { return }
            night.ladders[k].idle = 0
            if !night.ladders[k].up {
                night.ladders[k].raised = min(1, night.ladders[k].raised + tuning.ladderRaise * effort)
                if night.ladders[k].up { emit(Event(kind: .ladder, side: true, unit: i, target: night.ladders[k].id, x: here.x, z: here.z, amount: 1)) }
                return
            }
            night.companies[i].climb += dt * (0.6 + 0.4 * power(i))
            let guards = units.filter { !$0.attacker && steady($0.id) && night.companies[$0.id].perch == b.wall && far(place($0.id), here) < 10 }
            if !guards.isEmpty {
                lost(i, tuning.ladderHarm * dt * Double(guards.count))
                night.companies[i].morale = max(0, night.companies[i].morale - 0.0006 * dt)
            }
            if night.companies[i].climb >= tuning.ladderClimb, present(i) {
                mount(i, b.wall, night.ladders[k].at)
                night.companies[i].foothold = tuning.footholdTime
            }
        default: break
        }
    }

    private func batter(_ b: Int, _ amount: Double, _ side: Bool, _ source: Hit.Source) {
        guard amount > 0, night.places[b].standing > 0 else { return }
        let at = Site.buildings[b].at, shell = source == .shell
        masonry?.strike(Blow(target: .building(b), source: source, at: at, y: Ground.height(at.x, at.z) + 2, mass: shell ? tuning.shellMass : 0, speed: shell ? tuning.shellImpact : 0, damage: amount), self)
        if masonry == nil || !shell { wear(b, amount, side) }
    }

    private func scorch(_ fires: [SiegeFire]) {
        for b in night.places.indices {
            let now = fires.map { $0.soundness(building: b) }.min() ?? 1, fall = night.scorch.buildings[b] - now
            night.scorch.buildings[b] = now
            if fall > 0 { batter(b, fall, night.places[b].holder.map { !$0 } ?? true, .fire) }
        }
        for g in night.gates.indices {
            let now = fires.map { $0.soundness(gate: g) }.min() ?? 1, fall = night.scorch.gates[g] - now
            night.scorch.gates[g] = now
            guard fall > 0, night.gates[g] > 0 else { continue }
            let at = Site.gates[g].at
            if let masonry { masonry.strike(Blow(target: .gate(g), source: .fire, at: at, y: Ground.height(at.x, at.z) + 2, mass: 0, speed: 0, damage: fall), self); continue }
            night.gates[g] = max(0, night.gates[g] - fall)
            if night.gates[g] <= 0 { opened(g, .fire, fall) }
        }
        for e in night.engines where e.health > 0 {
            let now = fires.map { $0.soundness(engine: e.id) }.min() ?? 1, fall = (night.scorch.engines[e.id] ?? 1) - now
            night.scorch.engines[e.id] = now
            guard fall > 0 else { continue }
            night.engines[e.id].health = max(0, e.health - fall)
            if night.engines[e.id].health <= 0 {
                emit(Event(kind: .engine, side: e.attacker, target: e.id, x: e.at.x, z: e.at.z))
                notify(e.attacker, .urgent, "We have lost an engine.", wing: nil, e.at)
            }
        }
    }

    private func wear(_ b: Int, _ amount: Double, _ side: Bool) {
        let was = night.places[b].usable
        night.places[b].standing = max(0, night.places[b].standing - amount)
        guard was, !night.places[b].usable else { return }
        let at = Site.buildings[b].at
        night.places[b].holder = nil
        night.places[b].loopholes = 0
        for c in night.companies where c.inside == b {
            night.companies[c.id].inside = nil
            lost(c.id, 0.08)
        }
        emit(Event(kind: .building, side: side, building: b, x: at.x, z: at.z, amount: 1))
    }

    private func blaze() {
        for b in night.places.indices {
            let old = night.places[b].fire
            if fires.isEmpty {
                guard old > 0 else { continue }
                let fuel = Site.buildings[b].fuel * night.places[b].standing
                night.places[b].fire = (old + (fuel > 0.12 ? tuning.burnRate * 4 * old * (1 - 0.5 * night.storm) : -tuning.burnRate)).clamped(0, 1)
            } else { night.places[b].fire = fires.map { $0.burning(building: b) }.max() ?? 0 }
            let now = night.places[b].fire
            if !fires.isEmpty, old <= 0.02, now > 0.02 { emit(Event(kind: .fire, side: night.places[b].holder.map { !$0 } ?? true, building: b, x: Site.buildings[b].at.x, z: Site.buildings[b].at.z)) }
            guard now > 0.02 else { continue }
            if fires.isEmpty { batter(b, tuning.burnRate * now * Site.buildings[b].fuel, night.places[b].holder.map { !$0 } ?? true, .fire) }
            for c in night.companies where c.inside == b && present(c.id) {
                lost(c.id, tuning.burnHarm * now)
                if now > 0.25 { night.companies[c.id].inside = nil }
            }
        }
        guard !fires.isEmpty else { return }
        scorch(fires)
        for u in units where u.hp > 0 {
            let heat = fires.map { $0.heat(place(u.id)) }.max() ?? 0
            if heat > 0.05 { lost(u.id, tuning.heatHarm * heat * heat) }
        }
    }

    private func contest() {
        for z in Site.zones {
            var a = 0.0, d = 0.0
            for u in units where steady(u.id) && night.companies[u.id].perch == nil && night.companies[u.id].job != .rest {
                let p = place(u.id)
                guard far(p, z.at) < z.radius + 2, (Siege.ring(p) > 0) == z.inside else { continue }
                if u.attacker { a += u.hp } else { d += u.hp }
            }
            let old = night.control[z.id], pace = 2 / (z.id == Siege.keepZone ? tuning.keepTime : tuning.captureTime)
            var value = old
            if a > 0.2, a > d * 1.1 { value = min(1, old + pace * min(1.5, 0.5 + a - d)) } else if d > 0.2, d > a * 1.1 { value = max(-1, old - pace * min(1.5, 0.5 + d - a)) }
            night.control[z.id] = value
            guard value != old, abs(value) == 1 else { continue }
            emit(Event(kind: .zone, side: value > 0, zone: z.id, x: z.at.x, z: z.at.z))
            notify(value > 0, .news, "We hold the \(z.name).", wing: nil, z.at)
            guard z.inside else { continue }
            for i in night.companies.indices where present(i) && far(place(i), z.at) < 45 {
                let won = night.companies[i].attacker == (value > 0)
                night.companies[i].morale = won ? min(1, night.companies[i].morale + tuning.victoryMorale) : max(tuning.breakAt + 0.05, night.companies[i].morale - tuning.lineMorale)
            }
        }
        let c = night.control
        func held(_ z: Int) -> Bool { c[z] >= 1 }
        var line = 0
        if [5, 6, 7, 8, 9, 10].contains(where: held) || !night.ladders.isEmpty || night.gates.prefix(6).contains(where: { $0 < 0.6 }) || night.sections.prefix(13).contains(where: { $0 < 0.6 }) { line = 1 }
        if [11, 12, 13, 16].contains(where: held) { line = 2 }
        if [14, 15, 18].contains(where: held) { line = 3 }
        if held(18), night.gates[8] <= 0 || night.gates[9] <= 0 { line = 4 }
        while night.line < line {
            emit(Event(kind: .line, side: false, target: night.line))
            notify(false, .urgent, "\(Siege.lineNames[night.line]) is lost.", wing: nil, wait: 2)
            notify(true, .news, "\(Siege.lineNames[night.line]) is ours.", wing: nil, wait: 2)
            night.line += 1
        }
        for g in Site.gates where g.kind != .ramp && night.gates[g.id] > 0 {
            let inn = Siege.off(g.at, Siege.gateWall[g.id], -5)
            let hands = units.filter { $0.attacker && steady($0.id) && night.companies[$0.id].perch == nil && Siege.ring(place($0.id)) > 0 && far(place($0.id), inn) < 9 }
            guard !hands.isEmpty, !units.contains(where: { !$0.attacker && steady($0.id) && far(place($0.id), inn) < 13 }), region(inn) == region(place(hands[0].id)) else { continue }
            if let masonry { masonry.unbar(gate: g.id, by: tuning.unbar); continue }
            night.gates[g.id] = max(0, night.gates[g.id] - tuning.unbar)
            if night.gates[g.id] <= 0 { opened(g.id, .climb, tuning.unbar) }
        }
        let ringed = held(6) && held(10) && (held(8) || held(4)) && [1, 2, 3].contains(where: held)
        let before = night.encircled
        night.encircled = (night.encircled + (ringed ? 1 : -2) / tuning.blockadeTime).clamped(0, 1)
        if before < 1, night.encircled >= 1 {
            notify(false, .urgent, "Every road is cut. No more supplies or men will come.", wing: nil, wait: 2)
            notify(true, .news, "Every road is cut.", wing: nil, wait: 2)
        }
        for k in night.ladders.indices.reversed() {
            let l = night.ladders[k]
            let guards = units.filter { !$0.attacker && steady($0.id) && night.companies[$0.id].perch == l.wall && far(place($0.id), l.at) < 9 }
            let climbers = units.contains { $0.attacker && $0.hp > 0 && far(place($0.id), l.at) < 9 }
            night.ladders[k].idle += climbers ? -night.ladders[k].idle : 1
            night.ladders[k].health -= guards.reduce(0) { $0 + power($1.id) } * tuning.ladderThrow * (climbers ? 0.5 : 1)
            if night.ladders[k].health <= 0 || night.ladders[k].idle > 240 {
                emit(Event(kind: .ladder, side: false, target: l.id, x: l.at.x, z: l.at.z))
                night.ladders.remove(at: k)
            }
        }
        if held(Siege.keepZone) { return finish(true, .keepTaken) }
        if clock >= tuning.length { return finish(false, .dawn) }
        for side in [true, false] {
            let left = units.contains { $0.attacker == side && $0.hp > 0 }
            let coming = night.pool[army(side)] + night.ready[army(side)] > 0 && night.companies.contains { $0.attacker == side && !$0.gone && night.wings[$0.wing].intent.posture != .withdraw }
            if !left, !coming, !night.late.keys.contains(where: { units[$0].attacker == side }) { return finish(!side, night.home[army(side)] > 0 ? .withdrawn(attacker: side) : .destroyed(attacker: side)) }
        }
    }

    private func finish(_ attackers: Bool, _ ending: Ending) {
        night.ending = ending
        winner = attackers
        emit(Event(kind: .verdict, side: attackers, target: night.line, amount: (night.control[Siege.keepZone] + 1) / 2))
    }

    private func serveEngines() {
        for k in night.engines.indices where night.engines[k].health > 0 {
            let e = night.engines[k], side = army(e.attacker)
            let raiders = units.contains { $0.attacker != e.attacker && steady($0.id) && far(place($0.id), e.at) < 9 }
            if raiders, !units.contains(where: { $0.attacker == e.attacker && steady($0.id) && far(place($0.id), e.at) < 11 }) {
                night.engines[k].health -= tuning.engineLoss
                if night.engines[k].health <= 0 {
                    emit(Event(kind: .engine, side: e.attacker, target: k, x: e.at.x, z: e.at.z))
                    notify(e.attacker, .urgent, "We have lost an engine.", wing: nil, e.at)
                }
                continue
            }
            if let next = e.route.first {
                let to = Site.zones[next].at, d = far(e.at, to), step = tuning.enginePace
                if d <= step + (e.route.count == 1 ? Double(e.id % 2) * 8 : 0) {
                    night.engines[k].zone = next
                    night.engines[k].route.removeFirst()
                } else { night.engines[k].at = Spot(e.at.x + (to.x - e.at.x) / d * step, e.at.z + (to.z - e.at.z) / d * step) }
                continue
            }
            guard e.ready <= clock, night.stock[side].stones >= 1 else { continue }
            if let mark = e.mark {
                let d = e.wish.flatMap { id in night.dispatches.first { $0.id == id } }, at = Siege.spot(mark), down = gone(mark)
                let wall = [mark].contains { if case .zone = $0 { false } else if case .spot = $0 { false } else { true } }
                if down || d == nil || d!.closed || far(e.at, at) > range(e, at) || (!(wall && e.attacker) && clock - d!.arrives > tuning.wishHold) {
                    night.engines[k].mark = nil
                    night.engines[k].wish = nil
                    if !night.engines.contains(where: { $0.wish == e.wish }) { close(e.wish, down || far(e.at, at) <= range(e, at) ? .done : .blocked("Out of range")) }
                    continue
                }
                let near = barrier(mark).map { e.attacker ? at : Siege.off(at, $0.wall, 9) } ?? at
                if !units.contains(where: { $0.attacker == e.attacker && $0.hp > 0 && far(place($0.id), near) < tuning.shellRadius + 1 }) { _ = launch(k, near, wall && e.attacker ? Ground.height(at.x, at.z) + 3 : Ground.height(near.x, near.z)) }
                continue
            }
            let called = night.wings.filter { $0.attacker == e.attacker && aided($0.id, .engineFire) }
            let wings = called.isEmpty ? night.wings.filter { $0.attacker == e.attacker && $0.intent.fires && !$0.spent } : called
            guard !wings.isEmpty else { continue }
            func safe(_ p: Spot) -> Bool { !units.contains { $0.attacker == e.attacker && $0.hp > 0 && far(place($0.id), p) < tuning.shellRadius + 2.5 } }
            if e.attacker {
                let works = wings.filter { [.assault, .build, .probe].contains($0.intent.posture) || !called.isEmpty }.map(\.intent.aim)
                    .filter { barrier($0) != nil && shutAim($0) && Site.walls[barrier($0)!.wall].ring == .outer && far(e.at, Siege.spot($0)) <= range(e, Siege.spot($0)) }
                let mark = works.min { far(Siege.spot($0), e.at) < far(Siege.spot($1), e.at) }
                if let mark {
                    let near = Siege.sections.filter { night.sections[$0.id] > 0 && $0.wall == barrier(mark)!.wall && far($0.at, Siege.spot(mark)) < 24 }
                        .min { (night.known[0].sections[$0.id], $0.id) < (night.known[0].sections[$1.id], $1.id) }
                    let at = near?.at ?? Siege.spot(mark)
                    if safe(at), launch(k, at, near == nil ? 2 : 4) { continue }
                }
            }
            let marks = night.contacts[side].filter { clock - $0.seenAt < tuning.reportEvery * 2.5 && far(Spot($0.x, $0.z), e.at) <= range(e, Spot($0.x, $0.z)) && far(Spot($0.x, $0.z), e.at) > 22 }
            var best: (at: Spot, worth: Double)?
            for m in marks where safe(Spot(m.x, m.z)) && !m.perched {
                let worth = marks.reduce(0.0) { $0 + $1.strength * max(0, 1 - hypot($1.x - m.x, $1.z - m.z) / tuning.shellRadius) }
                if worth > best?.worth ?? 0.6 { best = (Spot(m.x, m.z), worth) }
            }
            if let best { _ = launch(k, best.at, Ground.height(best.at.x, best.at.z)) }
        }
    }
}

extension Comparable {
    fileprivate func clamped(_ low: Self, _ high: Self) -> Self { min(high, max(low, self)) }
}
extension Siege {
    struct Axis: Sendable { let gate: Int; let sections: [Int]; let stage: Int; let via: [[Int]]; let side: Site.Side }

    static let axes: [Axis] = [
        Axis(gate: 0, sections: [0], stage: 1, via: [[]], side: .south),
        Axis(gate: 1, sections: [0, 1], stage: 2, via: [[]], side: .south),
        Axis(gate: 2, sections: [1], stage: 3, via: [[]], side: .south),
        Axis(gate: 3, sections: [2, 3], stage: 6, via: [[5, 6], [5, 19, 6]], side: .west),
        Axis(gate: 4, sections: [6, 7, 8], stage: 10, via: [[5, 6, 7, 10], [4, 8, 9, 10], [5, 19, 20, 10]], side: .north),
        Axis(gate: 5, sections: [11, 12], stage: 8, via: [[4, 8]], side: .east)
    ]

    static func command(_ p: Picture, _ mind: inout Mind, _ level: Int) -> [Order] {
        p.attacker ? besiege(p, &mind, level) : defend(p, &mind, level)
    }

    private static func mates(_ p: Picture, _ wing: Int) -> [Status] { p.companies.filter { $0.wing == wing && !$0.routed && $0.strength > 0 } }
    private static func vigour(_ p: Picture, _ wing: Int) -> Double {
        mates(p, wing).reduce(0) { $0 + $1.strength * (0.4 + 0.6 * $1.morale) * (1 - 0.5 * $1.fatigue) } / 3
    }
    private static func mid(_ s: [Status]) -> Spot? {
        s.isEmpty ? nil : Spot(s.reduce(0) { $0 + $1.x } / Double(s.count), s.reduce(0) { $0 + $1.z } / Double(s.count))
    }
    private static func gap(_ a: Spot, _ b: Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
    private static func weight(_ p: Picture, _ at: Spot, _ reach: Double, inside: Bool? = nil) -> Double {
        p.contacts.reduce(0) { sum, c in
            let s = Spot(c.x, c.z)
            if let inside, (ring(s) > 0) != inside { return sum }
            return sum + max(0, 1 - gap(s, at) / reach) * c.strength * p.confidence(p.time - c.seenAt)
        }
    }

    private static func issue(_ p: Picture, _ mind: inout Mind, _ wing: Wing, _ intent: Intent, _ orders: inout [Order], force: Bool = false) {
        if let old = mind.sent[wing.id], old.aim != intent.aim {
            let bound = p.time - (mind.fixed[wing.id] ?? -1000) < p.tuning.resolve && !wing.spent && vigour(p, wing.id) > 0.3 && !force
            if bound, old.posture == .assault, intent.posture == .assault || intent.posture == .hold { return }
            mind.fixed[wing.id] = p.time
        }
        guard mind.sent[wing.id] != intent || (wing.spent && force), p.time - (mind.sentAt[wing.id] ?? -1000) >= (force ? 6 : 20) else { return }
        mind.sent[wing.id] = intent
        mind.sentAt[wing.id] = p.time
        orders.append(.intent(wing: wing.id, intent))
    }

    private static func encourage(_ p: Picture, _ mind: inout Mind, _ orders: inout [Order]) {
        guard p.time >= mind.rallyAt else { return }
        let moods = p.wings.map { w -> (Int, Double) in
            let own = mates(p, w.id), mood = own.map(\.morale).reduce(0, +) / Double(max(1, own.count))
            return (w.id, own.contains { s in p.contacts.contains { hypot($0.x - s.x, $0.z - s.z) < 12 } } ? mood : 1)
        }
        if let low = moods.min(by: { $0.1 < $1.1 }), low.1 < 0.52 {
            orders.append(.rally(wing: low.0))
            mind.rallyAt = p.time + p.tuning.rallyWait + 5
        }
    }

    private static func broken(_ p: Picture, _ a: Axis) -> Aim? {
        if p.open(a.gate) { return .gate(a.gate) }
        return a.sections.first { p.known.sections[$0] <= 0 }.map { .section($0) }
    }

    private static func besiege(_ p: Picture, _ mind: inout Mind, _ level: Int) -> [Order] {
        var orders: [Order] = []
        encourage(p, &mind, &orders)
        if !mind.begun {
            mind.begun = true
            let plans: [[Int]] = level == 0 ? [[0, 1, 3, 2], [0, 2, 5, 1], [1, 2, 4, 0]] : [[1, 0, 3, 4], [1, 2, 5, 4], [0, 5, 3, 4], [2, 3, 5, 4]]
            let plan = plans[min(plans.count - 1, Int(mind.roll * Double(plans.count)))]
            for (w, a) in zip(p.wings, plan) { mind.axis[w.id] = p.axes[w.id].flatMap { axes.indices.contains($0) ? $0 : nil } ?? a; mind.since[w.id] = 0; mind.mark[w.id] = 0 }
        }
        let last = p.watch == p.tuning.lulls.count - 1
        let started = p.time > p.tuning.watch * p.tuning.patience[level]
        let ready = p.wings.allSatisfy { w in
            let own = mates(p, w.id)
            guard let m = mid(own), let a = mind.axis[w.id] else { return true }
            return gap(m, Site.zones[axes[a].stage].at) < 26 || axes[a].side == .south
        }
        let go = started || (ready && p.time > p.tuning.watch * 0.6)
        let entered = p.companies.filter { $0.strength > 0 && !$0.routed && ring(Spot($0.x, $0.z)) > 0 }.count
        for wing in p.wings {
            let own = mates(p, wing.id), strong = vigour(p, wing.id)
            let within = own.filter { ring(Spot($0.x, $0.z)) > 0 && !$0.perched }
            guard let at = within.count * 2 >= own.count && !within.isEmpty ? mid(within) : mid(own), var a = mind.axis[wing.id] else { continue }
            let here = ring(at), axis = axes[a]
            let route = axis.via[axis.side == .north ? min(axis.via.count - 1, wing.id == 3 && level > 0 && mind.roll > 0.6 ? 2 : wing.id % 2) : axis.side == .west && wing.id == 3 && level == 2 && !p.shut.contains(19) ? 1 : 0]
            var intent = Intent(aim: .gate(axis.gate), posture: .hold, lossLimit: last ? 0.12 : [0.3, 0.24, 0.2][level], torches: axis.side == .south ? .some : .dark)
            if here > 0 {
                intent.torches = .some
                intent.lossLimit = 0.16
                intent.posture = strong < 0.18 ? .rest : .assault
                let ahead: Aim
                if here == 3 || p.open(8) && here == 2 || p.open(9) && gap(at, Site.zones[16].at) < 26 { ahead = .zone(keepZone) } else if here == 2 { ahead = at.z < -86 && gap(at, Site.gates[9].at) < gap(at, Site.gates[8].at) ? .gate(9) : .gate(8) } else {
                    ahead = p.known.control[18] >= 1 ? .gate(8) : .gate(at.x < 0 ? 6 : 7)
                }
                intent.aim = ahead
                if case .gate(let g) = ahead, p.open(g) { intent.aim = .zone(here == 2 ? keepZone : 18) }
                if p.lull, strong < 0.45, weight(p, at, 40) < 0.3 { intent.posture = .rest }
                issue(p, &mind, wing, intent, &orders, force: wing.spent && strong > 0.3)
                continue
            }
            let since = p.time - (mind.since[wing.id] ?? 0)
            let gained = (1 - p.known.gates[axis.gate]) + axis.sections.map { 1 - p.known.sections[$0] }.reduce(0, +)
            func reached(_ zone: Int) -> Bool { own.filter { gap(Spot($0.x, $0.z), Site.zones[zone].at) < 30 }.count >= min(2, own.count) }
            let settled = gap(at, Site.zones[axis.stage].at) < 45 || reached(axis.stage) || axis.side == .south
            if !settled || !go { mind.since[wing.id] = p.time }
            if go, settled, since > p.tuning.watch * [0.7, 0.55, 0.45][level] * (1.4 - 0.8 * (p.captains[wing.id]?.initiative ?? 0.5)) {
                if gained < (mind.mark[wing.id] ?? 0) + 0.15, broken(p, axis) == nil {
                    mind.failures[a] += 0.8
                    let used = Set(mind.axis.filter { $0.key != wing.id }.values)
                    let costs = axes.indices.map { k -> Double in
                        let way = gap(at, Site.zones[axes[k].stage].at) / (axes[k].side == axis.side ? 90 : 45)
                        return way + weight(p, Siege.spot(.gate(axes[k].gate)), 40) + mind.failures[k] + (broken(p, axes[k]) != nil ? -2.5 : p.known.gates[axes[k].gate]) + (used.contains(k) ? 0.4 : 0)
                    }
                    var best = axes.indices.min { costs[$0] < costs[$1] }!
                    if let spare = p.spare[wing.id], axes.indices.contains(spare), mind.failures[spare] == 0, spare != a { best = spare }
                    if best != a { a = best; mind.axis[wing.id] = best; mind.changes += 1 }
                }
                mind.since[wing.id] = p.time
                mind.mark[wing.id] = gained
            }
            let goal = axes[a]
            let breaches = axes.indices.compactMap { k in broken(p, axes[k]).map { (k, $0) } }
            let near = breaches.min { gap(Siege.spot($0.1), at) < gap(Siege.spot($1.1), at) }
            let stage = Site.zones[goal.stage].at
            let follow = p.line >= 2 && near != nil && go
            if !follow, gap(at, stage) > 45, !reached(goal.stage), goal.side != .south {
                let legs = goal.side == .north ? (at.x > 20 ? goal.via[1] : route.count > 2 ? route : goal.via[0]) : goal.via[0]
                let done = legs.lastIndex { gap(Site.zones[$0].at, at) < 26 } ?? -1
                intent.via = mind.sent[wing.id].flatMap { $0.aim == .zone(goal.stage) ? $0.via : nil } ?? Array(legs.dropFirst(done + 1).dropLast())
                intent.via.removeAll { p.shut.contains($0) }
                intent.aim = .zone(goal.stage)
                issue(p, &mind, wing, intent, &orders)
                continue
            }
            intent.aim = .gate(goal.gate)
            if let weak = goal.sections.min(by: { p.known.sections[$0] < p.known.sections[$1] }), p.known.sections[weak] < p.known.gates[goal.gate] - 0.15 { intent.aim = .section(weak) }
            if follow { intent.aim = near!.1 } else if let near, gap(Siege.spot(near.1), at) < 75, axes[near.0].side == goal.side || mind.failures[a] >= 0.8 || entered > 2 { intent.aim = near.1 }
            let open = near != nil && intent.aim == near!.1
            if open, go {
                let spot = Siege.spot(near!.1)
                let force = p.wings.reduce(0.0) { sum, w in sum + (mid(mates(p, w.id)).map { gap($0, spot) < 85 } == true ? vigour(p, w.id) : 0) }
                let key = -1 - near!.0
                let facing = weight(p, spot, 36, inside: true)
                let drawn = entered >= 2 ? 0.55 : 1.0
                if force < min(0.9, facing * 0.7 + 0.25) * drawn { mind.resting[key] = true } else {
                    let waited = p.time - (mind.away[near!.0] ?? p.time)
                    if mind.away[near!.0] == nil { mind.away[near!.0] = p.time }
                    if force > min(last ? 1.1 : 2.0 - 1.0 * min(1, waited / 240) - 0.5 * ((p.captains[wing.id]?.boldness ?? 0.6) - 0.6), facing * 1.3 + 0.45) * drawn { mind.resting[key] = false; mind.away[near!.0] = nil }
                }
                if mind.resting[key] == true || (p.lull && !last && entered == 0 && strong < 0.5) { intent.posture = .rest } else { intent.posture = strong < (mind.resting[wing.id] == true ? 0.55 : 0.2) ? .rest : .assault; mind.resting[wing.id] = intent.posture == .rest; intent.lossLimit = 0.14 }
                issue(p, &mind, wing, intent, &orders, force: wing.spent && strong > 0.35)
                continue
            }
            if !go { intent.posture = goal.side == .south && p.time > p.tuning.watch * 0.4 ? .probe : .hold } else {
                intent.posture = .assault
                if strong < (last ? 0.16 : open ? 0.22 : 0.3) { intent.posture = .rest }
                if p.lull, !last, !open || (strong < 0.55 && entered == 0) { intent.posture = strong > 0.6 && p.stock.timber > 4 && goal.side == .south ? .build : .rest }
                if mind.resting[wing.id] == true, strong < 0.6, !last { intent.posture = .rest }
                mind.resting[wing.id] = intent.posture == .rest
            }
            issue(p, &mind, wing, intent, &orders, force: wing.spent && strong > 0.42)
        }
        if p.readyReserves > 0, let weak = p.wings.min(by: { vigour(p, $0.id) < vigour(p, $1.id) }) { orders.append(.reinforce(wing: weak.id)) }
        return orders
    }

    private static func defend(_ p: Picture, _ mind: inout Mind, _ level: Int) -> [Order] {
        var orders: [Order] = []
        encourage(p, &mind, &orders)
        var posts: [(aim: Aim, threat: Double)] = axes.map { a in
            let at = Siege.spot(.gate(a.gate))
            let hole = broken(p, a)
            let hurt = 1 - min(p.known.gates[a.gate], a.sections.map { p.known.sections[$0] }.min() ?? 1)
            let press = weight(p, at, a.side == .south ? 45 : 90, inside: false)
            return (hole ?? .gate(a.gate), press * (hole != nil ? 1.5 : 1) + hurt * 0.8)
        }
        for (k, a) in axes.enumerated() where level > 0 && a.side != .south && posts[k].threat < 0.25 { posts[k].threat = [0, 0.3, 0.42][level] }
        let intruders = p.contacts.filter { ring(Spot($0.x, $0.z)) > 0 && p.time - $0.seenAt < 40 }
        for z in [11, 12, 13, 14, 15, 16, 17, 18] {
            let mass = intruders.filter { gap(Spot($0.x, $0.z), Site.zones[z].at) < Site.zones[z].radius + 4 }.reduce(0) { $0 + $1.strength }
            if mass > 0.2 { posts.append((.zone(z), mass * (z == keepZone ? 3 : z >= 14 ? 2 : 1.6))) } else if z == keepZone, p.line >= 3 { posts.append((.zone(z), 1.4)) }
        }
        for g in Site.gates where g.ring == .keep && !p.open(g.id) {
            let mass = intruders.filter { gap(Spot($0.x, $0.z), g.at) < 22 }.reduce(0) { $0 + $1.strength }
            if mass > 0.2 { posts.append((.gate(g.id), mass * 2 + (1 - p.known.gates[g.id]) * 2)) }
        }
        var free = p.wings.filter { vigour(p, $0.id) > 0 }
        var left = posts
        while !free.isEmpty {
            guard let hot = left.indices.max(by: { left[$0].threat < left[$1].threat }) else { break }
            let at = Siege.spot(left[hot].aim)
            let best = free.indices.min { a, b in
                func cost(_ w: Wing) -> Double {
                    guard let m = mid(mates(p, w.id)) else { return .infinity }
                    return gap(m, at) - vigour(p, w.id) * 25 - (mind.sent[w.id]?.aim == left[hot].aim ? 22 : 0)
                }
                return cost(free[a]) < cost(free[b])
            }!
            let wing = free.remove(at: best), strong = vigour(p, wing.id)
            var intent = Intent(aim: left[hot].aim, posture: .hold, lossLimit: 0)
            let near = weight(p, at, 40)
            if case .zone = intent.aim, near > 0.2 { intent.posture = .assault }
            if strong < 0.4, near < 0.4 { intent.posture = .rest }
            let raid = level > 0 && strong > 0.72 && near > 0.15 && near < strong * [0, 0.9, 1.3][level] && !p.lull && p.line < 2 && intruders.isEmpty
            if raid, case .gate(let g) = intent.aim, g < 6 { intent.posture = .assault }
            issue(p, &mind, wing, intent, &orders)
            left[hot].threat = left[hot].threat * 0.5 - 0.3
        }
        if p.readyReserves > 0, let weak = p.wings.min(by: { vigour(p, $0.id) < vigour(p, $1.id) }) { orders.append(.reinforce(wing: weak.id)) }
        return orders
    }
}
extension Siege {
    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private func leader(_ w: Int) -> String {
        night.wings[w].captain.map { night.captains[$0].name } ?? night.wings[w].name + "'s deputy"
    }

    func title(_ order: Order) -> String {
        func text(_ i: Intent) -> String {
            let at = Siege.name(i.aim)
            switch i.posture {
            case .hold: return "Hold \(at)"
            case .probe: return "Test \(at)"
            case .assault:
                if case .gate(let g) = i.aim, start.attacker, night.known[0].gates[g] <= 0 { return "Go in by \(at)" }
                if case .zone = i.aim { return "Take \(at)" }
                return "Attack \(at)"
            case .rest: return "Rest"
            case .build: return "Raise cover at \(at)"
            case .dig: return "Dig in at \(at)"
            case .feint: return "Feint at \(at)"
            case .blockade: return "Blockade \(at)"
            case .withdraw: return "Withdraw from the siege"
            }
        }
        switch order {
        case .intent(_, let i), .then(_, let i): return text(i)
        case .support(_, let s): return ["Arrows and water", "Surgeons", "Engineers", "Engine fire", "A company from reserve"][s.rawValue]
        case .companies(_, let t):
            switch t {
            case .hold(let a): return "Hold \(Siege.name(a))"
            case .assault(let a): return "Attack \(Siege.name(a))"
            case .rest: return "Rest"
            case .repair(let g): return "Repair \(Siege.name(.gate(g)))"
            case .move: return "Move here"
            case .dig: return "Dig in here"
            case .garrison(let b): return "Hold \(Siege.name(.building(b)))"
            case .burn(let b): return "Burn \(Siege.name(.building(b)))"
            case .demolish(let b): return "Pull down \(Siege.name(.building(b)))"
            case .loophole(let b): return "Cut loopholes in \(Siege.name(.building(b)))"
            case .strike: return "Attack them"
            }
        case .release: return "Return to captain"
        case .rally: return "Sound the rally"
        case .fire: return "Loose the engine"
        case .site(_, let z): return "Move the engine to the \(Site.zones[z].name)"
        case .reinforce: return "Send the reserve here"
        case .assign(let c, _): return "Give \(night.captains[c].name) the command"
        case .fallBack: return "Fall back"
        case .bombard(_, let a): return "Aim the engines at \(Siege.name(a))"
        case .trust: return "Lead as you see fit"
        }
    }

    static func span(_ s: Double) -> String { s < 55 ? "\(max(5, Int((s / 5).rounded()) * 5)) s" : "\(max(1, Int((s / 60).rounded()))) min" }

    func words(_ d: Dispatch) -> String {
        var who = "The wing"
        if case .intent(let w, _) = d.order { who = leader(w) } else if case .then(let w, _) = d.order { who = leader(w) }
        switch d.progress {
        case .sent: return d.tries > 1 ? "No answer. Sending again." : "Sent. Reaches \(who) in about \(Siege.span(max(0, d.arrives - clock)))"
        case .received: return "\(who) has the order"
        case .underWay: return "Under way"
        case .done: return "Done: \(title(d.order))"
        case .blocked(let why): return "Stopped: \(why.prefix(1).lowercased() + why.dropFirst())"
        case .replaced: return "Order stopped."
        }
    }

    func journey(_ wing: Int, _ via: [Int], _ to: Spot, torches: Torches = .some) -> Journey? {
        let own = picture.companies.filter { $0.wing == wing && $0.strength > 0 && !$0.routed }
        guard !own.isEmpty else { return nil }
        let attacker = night.wings[wing].attacker, info = night.known[army(attacker)]
        func open(_ i: Int) -> Bool {
            let code = Int(Ground.map.code[i])
            if code == 0 { return !night.shut.contains { hypot(Site.zones[$0.key].at.x - Ground.spot(i).x, Site.zones[$0.key].at.z - Ground.spot(i).z) < 8 } }
            if code >= Ground.sectionCode { return info.sections[code - Ground.sectionCode] <= 0 }
            return code >= Ground.gateCode && (!attacker || info.gates[code - Ground.gateCode] <= 0)
        }
        var at = Spot(own.reduce(0) { $0 + $1.x } / Double(own.count), own.reduce(0) { $0 + $1.z } / Double(own.count)), route: [Spot] = []
        for stop in via.map({ Site.zones[$0].at }) + [to] {
            guard let part = ground.path(at, stop, open) else { return nil }
            route += part
            at = stop
        }
        let heavy = own.contains { $0.kind == 2 }, people = night.companies[own[0].id].people
        var seconds = 0.0, distance = 0.0, climb = 0.0, exposed = 0.0, losses = 0.0, tired = own.map(\.fatigue).max() ?? 0, order = own.map(\.cohesion).min() ?? 1
        var last = Spot(own.reduce(0) { $0 + $1.x } / Double(own.count), own.reduce(0) { $0 + $1.z } / Double(own.count))
        for p in route {
            let d = hypot(p.x - last.x, p.z - last.z), n = max(1, Int(d / 3))
            for k in 0..<n {
                let t = (Double(k) + 0.5) / Double(n), x = last.x + (p.x - last.x) * t, z = last.z + (p.z - last.z) * t, cell = Ground.cell(x, z), run = d / Double(n)
                let rise = d < 0.01 ? 0 : (Ground.height(x + (p.x - last.x) / d, z + (p.z - last.z) / d) - Ground.height(x, z)), wild = Ground.map.climb[cell]
                var pace = tuning.marchPace[heavy ? 2 : 0] * people.pace * Ground.ease(cell, rise) * (1 - 0.3 * tired) * (0.7 + 0.3 * order)
                if wild { pace *= tuning.climbLight[heavy ? 2 : 0] * people.climb * (1 - 0.35 * night.storm); climb += max(0, rise) * run }
                if torches == .dark { pace *= tuning.darkPace - (wild ? 0.1 : 0) }
                let time = run / max(0.02, pace)
                seconds += time
                distance += run
                exposed += Ground.map.hide[cell] < 0.3 ? run : 0
                tired = min(1, tired + tuning.marchFatigue * (wild ? tuning.climbFatigue / people.climb * (heavy ? 1.5 : 1) : 1) * time)
                if wild {
                    order = max(0.25, order - tuning.stringOut * time / people.climb)
                    losses += tuning.fall * run * tuning.armour[heavy ? 2 : 0] / people.climb * (1 + abs(rise)) * (torches == .dark ? tuning.darkRisk : 1) * (1 + tuning.stormRisk * night.storm)
                } else { order = min(1, order + tuning.formUp * 0.35 * time) }
            }
            last = p
        }
        return Journey(route: route, seconds: seconds, distance: distance, climb: climb, exposed: exposed / max(1, distance), losses: losses, fatigue: tired, cohesion: order)
    }

    func preview(_ order: Order) -> Preview {
        let name = title(order), wait = delay(order)
        if let why = refusal(order, start.attacker) { return Preview(title: name, delay: wait, journey: nil, outcome: .unknown, words: why, refusal: why) }
        guard case .intent(let w, let i) = order, i.posture != .rest, i.posture != .withdraw else {
            return Preview(title: name, delay: wait, journey: nil, outcome: .unknown, words: "Reaches them in about \(Siege.span(wait))", refusal: nil)
        }
        var to = Siege.spot(i.aim)
        if let b = barrier(i.aim) {
            let shut: Bool = switch i.aim { case .gate(let g): night.known[0].gates[g] > 0; case .section(let s): night.known[0].sections[s] > 0; default: false }
            to = Siege.off(b.at, b.wall, start.attacker ? (shut ? 25 : -11) : -8)
        }
        guard let trip = journey(w, i.via, to, torches: i.torches) else {
            return Preview(title: name, delay: wait, journey: nil, outcome: .unknown, words: "No way through. A gate must be opened first.", refusal: start.attacker ? nil : "No way through")
        }
        let p = picture, own = p.companies.filter { $0.wing == w && !$0.routed }.reduce(0) { $0 + $1.strength * (0.4 + 0.6 * $1.morale) }
        let near = p.contacts.filter { hypot($0.x - to.x, $0.z - to.z) < 32 }
        let foe = near.reduce(0) { $0 + $1.strength * max(0.3, p.confidence(p.time - $1.seenAt)) * ($1.perched ? 1.4 : 1) }
        let mine = own * (1 - 0.4 * trip.fatigue) * (0.55 + 0.45 * trip.cohesion) * (1 - trip.losses)
        let outcome: Outcome = near.isEmpty ? .unknown : mine > foe * 1.4 ? .likely : mine > foe * 0.8 ? .even : .unlikely
        var text = "\(leader(w)) needs about \(Siege.span(trip.seconds))."
        if trip.climb > 8 || trip.losses > 0.01 { text += " They cross the mountain in single file and may lose \(max(1, Int((trip.losses * 100).rounded()))) in 100." }
        text += trip.fatigue > 0.75 ? " They arrive exhausted." : trip.fatigue > 0.45 ? " They arrive tired." : ""
        text += [" No recent report of the enemy there.", " They should win.", " It could go either way.", " They are likely to be beaten."][outcome.rawValue]
        return Preview(title: name, delay: wait, journey: trip, outcome: outcome, words: text, refusal: nil)
    }

    private func parting(_ d: Dispatch, _ end: Progress, _ company: Int) -> String? {
        let who = leader(night.companies[company].wing)
        var aim: Aim?, attack = false
        switch d.order {
        case .intent(_, let i): aim = i.aim; attack = [.assault, .probe, .feint].contains(i.posture)
        case .companies(_, .assault(let a)): aim = a; attack = true
        case .companies(_, .hold(let a)): aim = a
        case .companies(_, .garrison(let b)): aim = .building(b)
        case .companies(_, .strike):
            if case .blocked(let why) = end { return "\(who) has turned back. \(why)" }
            return "\(who) has beaten them"
        case .fallBack: if end == .done { return "\(who) has reached safe ground" }
        case .companies(_, .move): if end == .done { return "\(who) is in place" }
        default: break
        }
        let place = aim.map { a -> String in if case .spot = a { "that ground" } else { Siege.name(a) } } ?? "it"
        if case .blocked(let why) = end { return attack ? "\(who) has given up on \(place). \(why)" : "\(who) can hold no longer. \(why)" }
        guard attack else { return "\(who) leads again" }
        if case .zone? = aim { return "\(who) has taken \(place)" }
        return d.attacker ? "\(who) has broken through at \(place)" : "\(who) has cleared \(place)"
    }

    func point(_ ids: [Int], engines: [Int] = [], at point: Point) -> Pointing {
        let me = start.attacker, side = army(me), info = night.known[side], crew = living(ids, me)
        func no(_ words: String, _ why: String) -> Pointing { Pointing(words: words, hint: why, orders: [], refusal: why) }
        let aim: Aim
        switch point {
        case .ground(let s): aim = .spot(s)
        case .enemy(let e):
            guard let seen = night.contacts[side].first(where: { $0.id == e }) else { return no("Attack them", "They are out of sight") }
            aim = .spot(Spot(seen.x, seen.z))
        case .gate(let g): aim = .gate(g)
        case .section(let s): aim = .section(s)
        case .zone(let z): aim = .zone(z)
        case .building(let b): aim = .building(b)
        }
        if let flaw = flaw(aim, army(me)) { return no("Go there", flaw == "No one can stand there" ? "Sheer rock" : flaw) }
        if !engines.isEmpty {
            let words: String = switch point { case .gate: "Fire on this gate"; case .section: "Fire on this wall"; case .building: "Fire on this building"; case .enemy: "Fire on them"; default: "Fire there" }
            let order = Order.bombard(engines: engines, aim)
            if let why = refusal(order, me) { return no(words, why) }
            let at = Siege.spot(aim), close = picture.companies.contains { $0.strength > 0 && hypot($0.x - at.x, $0.z - at.z) < 14 }
            return Pointing(words: words, hint: close ? "Your own soldiers are near" : "", orders: [order], refusal: nil)
        }
        guard !crew.isEmpty else { return no("Go there", "Choose a company first") }
        var words = "Go there", task = Task.hold(.spot(Siege.spot(aim))), attack = false
        switch point {
        case .ground(let s): if !me, Siege.ring(s) == 0 { words = "Go out there" }
        case .enemy(let e): words = !me && Siege.ring(Siege.spot(aim)) == 0 ? "Go out and attack" : "Attack them"; task = .strike(e); attack = true
        case .gate, .section: words = me ? "Break through here" : "Hold this"; task = me ? .assault(aim) : .hold(aim); attack = me
        case .zone(let z):
            let ours = me ? info.control[z] >= 1 : info.control[z] <= -1
            words = ours ? "Hold this" : me || Site.zones[z].inside ? "Take \(Siege.name(aim))" : "Go out there"
            task = ours ? .hold(aim) : .assault(aim)
            attack = !ours
        case .building(let b):
            let ours = info.places[b].holder == me, bows = crew.contains { units[$0].kind == 1 }
            words = ours ? bows ? "Go inside and shoot from there" : "Shelter here" : "Take \(Siege.name(aim))"
            task = .garrison(b)
        }
        var orders: [Order] = [], rest = crew
        for w in Set(crew.map { night.companies[$0].wing }).sorted() {
            let whole = night.companies.filter { $0.wing == w && present($0.id) }.map(\.id)
            guard whole.allSatisfy(crew.contains) else { continue }
            var posture: Posture?
            switch task { case .assault: posture = .assault; case .hold: posture = .hold; default: posture = nil }
            guard let posture else { continue }
            orders.append(.intent(wing: w, Intent(aim: aim, posture: posture)))
            rest.removeAll(where: whole.contains)
        }
        if !rest.isEmpty { orders.append(.companies(rest, task)) }
        for order in orders { if let why = refusal(order, me) { return no(words, why) } }
        let first = night.companies[crew[0]].wing
        var goal = Siege.spot(aim)
        if let b = barrier(aim) { goal = Siege.off(b.at, b.wall, me ? 25 : -8) }
        guard let trip = journey(first, [], goal) else { return no(words, me ? "No way through. A gate must be opened first" : "No way through") }
        var hint = "About \(Siege.span(trip.seconds + delay(orders[0])))"
        if trip.climb > 8 { hint += " over the mountain" }
        if trip.climb > 8, crew.contains(where: { units[$0].kind == 2 }) { hint = "Rams can't climb. They will be left behind" } else if trip.losses > 0.03 { hint += ". High risk" } else if attack, case .gate(let g) = aim, info.gates[g] < 0.6 { hint = "Cracked. " + hint } else if attack, case .section(let s) = aim, info.sections[s] < 0.6 { hint = "Cracked. " + hint }
        return Pointing(words: words, hint: hint, orders: orders, refusal: nil)
    }

    func offers(_ wing: Int) -> [Offer] {
        let side = army(start.attacker), stock = night.stock[side]
        return Support.allCases.map { s in
            let left = [Int(stock.arrows), stock.surgeons, Int(stock.timber / 3), Int(stock.stones), night.ready[side]][s.rawValue]
            return Offer(support: s, seconds: delay(.support(wing: wing, s)), left: left, refusal: lacking(s, side))
        }
    }

    func condition(_ wing: Int) -> Condition {
        let p = picture, own = p.companies.filter { $0.wing == wing && $0.strength > 0 }, fit = own.filter { !$0.routed }
        if own.isEmpty || own.count > fit.count && fit.count < 2 || fit.contains(where: { $0.morale < 0.32 }) { return .breaking }
        if commandBroken(wing) { return .captainDown }
        if let id = night.wings[wing].dispatch, let d = night.dispatches.first(where: { $0.id == id }), case .blocked = d.progress { return .stopped }
        let x = fit.reduce(0) { $0 + $1.x } / Double(max(1, fit.count)), z = fit.reduce(0) { $0 + $1.z } / Double(max(1, fit.count))
        let near = p.contacts.filter { hypot($0.x - x, $0.z - z) < 18 && p.time - $0.seenAt < 40 }
        if near.count > 2, hypot(near.reduce(0) { $0 + $1.x } / Double(near.count) - x, near.reduce(0) { $0 + $1.z } / Double(near.count) - z) < 6 { return .surrounded }
        if fit.contains(where: { $0.kind == 1 && $0.ammo < 2 }) { return .outOfArrows }
        if near.contains(where: { c in fit.contains { hypot($0.x - c.x, $0.z - c.z) < 9 } }) { return .fighting }
        let tired = fit.reduce(0) { $0 + $1.fatigue } / Double(max(1, fit.count))
        if tired > 0.8 { return .exhausted }
        if tired > 0.5 { return .tired }
        if fit.contains(where: \.moving) { return .marching }
        return fit.contains(where: \.resting) ? .resting : .ready
    }

    var sightings: [Sighting] {
        let p = picture
        var left = p.contacts.sorted { $0.id < $1.id }, out: [Sighting] = []
        while let seed = left.first {
            let group = left.filter { hypot($0.x - seed.x, $0.z - seed.z) < 14 && abs($0.seenAt - seed.seenAt) < 60 }
            left.removeAll { c in group.contains { $0.id == c.id } }
            let mass = group.reduce(0) { $0 + $1.strength }, n = max(1, Int(mass.rounded())), age = p.time - (group.map(\.seenAt).max() ?? 0)
            let who = seed.captain >= 0 ? night.captains[seed.captain].name : "The watch"
            out.append(Sighting(at: Spot(group.reduce(0) { $0 + $1.x } / Double(group.count), group.reduce(0) { $0 + $1.z } / Double(group.count)), ids: group.map(\.id), age: age,
                                size: n == 1 ? "One company" : n < 6 ? "About \(n) companies" : "Many", confidence: age < 15 ? "Sure" : age < 180 ? "Fairly sure" : "A guess",
                                source: seed.scouts ? who + "'s scouts" : who))
        }
        return out
    }

    private func notify(_ attacker: Bool, _ kind: Notice.Kind, _ text: String, wing: Int?, _ at: Spot = Spot(0, 0), wait: Double? = nil, choices: [Choice] = []) {
        let key = "\(attacker)\(text)"
        if let last = night.told[key], clock - last < tuning.noticeRepeat { return }
        night.told[key] = clock
        let scale = attacker == start.attacker ? start.options.reportAge : 1, arrives = clock + (wait ?? travel(at, attacker)) * scale
        night.notices.append(Notice(id: night.nextNotice, attacker: attacker, kind: kind, at: clock, arrives: arrives, wing: wing, x: at.x, z: at.z, words: text, choices: choices,
                                    until: choices.isEmpty ? 0 : arrives + tuning.answerTime))
        night.nextNotice += 1
        if night.notices.count > 80 { night.notices.removeFirst() }
        if night.told.count > 200 { let old = clock - tuning.noticeRepeat; night.told = night.told.filter { $0.value > old } }
    }

    private func hear() {
        for i in night.notices.indices where !night.notices[i].told && night.notices[i].arrives <= clock {
            night.notices[i].told = true
            let n = night.notices[i]
            if n.attacker == start.attacker { emit(Event(kind: .notice, side: n.attacker, target: n.id, x: n.x, z: n.z, amount: Double(n.kind.rawValue))) }
        }
        for i in night.notices.indices where night.notices[i].told && night.notices[i].answer == nil && !night.notices[i].choices.isEmpty && night.notices[i].until <= clock { night.notices[i].answer = night.notices[i].fallback }
    }

    private func ask(_ w: Int, _ intent: Intent, _ at: Spot) {
        guard night.wings[w].wish != nil || !night.commanded[army(night.wings[w].attacker)] else { return }
        var push = intent
        push.lossLimit = 0
        push.manner = .bold
        let rest = Intent(aim: intent.aim, posture: .rest), name = leader(w)
        notify(night.wings[w].attacker, .question, "\(name) has lost too many. Press on? If you don't answer, \(name) pulls back.", wing: w, at,
               choices: [Choice(label: "Pull back", orders: [.intent(wing: w, rest)]), Choice(label: "Press on", orders: [.intent(wing: w, push)])])
    }

    @discardableResult
    func answer(_ id: Int, _ choice: Int) -> Bool {
        guard let i = night.notices.firstIndex(where: { $0.id == id && $0.attacker == start.attacker && $0.told }), night.notices[i].answer == nil, night.notices[i].choices.indices.contains(choice) else { return false }
        night.notices[i].answer = choice
        send(night.notices[i].choices[choice].orders)
        return true
    }

    private func commanded(_ w: Int) -> Intent {
        for d in night.dispatches.reversed() where d.progress == .sent { if case .intent(w, let i) = d.order { return i } }
        return night.wings[w].intent
    }

    private func reverse(_ order: Order) -> [Order] {
        switch order {
        case .intent(let w, _), .then(let w, _), .fallBack(let w):
            guard night.wings.indices.contains(w), night.wings[w].attacker == start.attacker else { return [] }
            return led(w) ? [.trust(wing: w)] : [.intent(wing: w, commanded(w))]
        case .companies(let ids, _), .release(let ids):
            return living(ids, start.attacker).map { id in
                if let old = night.companies[id].dispatch, let d = night.dispatches.first(where: { $0.id == old }), case .companies(_, let task) = d.order, night.companies[id].detached { return .companies([id], task) }
                return .release([id])
            }
        default: return []
        }
    }

    private func record(_ step: Step) {
        night.steps.append(step)
        if night.steps.count > 60 { night.steps.removeFirst() }
    }

    func undo() -> String? {
        guard winner == nil, let step = night.steps.last, step.watch == watch else { return nil }
        night.steps.removeLast()
        if let triggers = step.triggers {
            let side = army(start.attacker), fired = night.triggers[side].filter(\.fired)
            night.triggers[side] = fired + triggers.filter { !$0.fired }
            return "Standing order undone."
        }
        var stopped = true
        for id in step.ids {
            guard let i = night.dispatches.firstIndex(where: { $0.id == id }) else { stopped = false; continue }
            if night.dispatches[i].progress == .sent { night.dispatches[i].progress = .replaced } else { stopped = false }
        }
        var resent = false
        for order in step.reverse {
            if case .intent(let w, let i) = order, commanded(w) == i { continue }
            if case .release(let ids) = order, !ids.contains(where: { night.companies[$0].detached }) { continue }
            if send(order, from: start.attacker) != nil { resent = true }
        }
        return stopped ? "Order stopped." : resent ? "Sent back to the last task." : "Too late to stop that order."
    }
}
