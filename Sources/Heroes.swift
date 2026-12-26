import Foundation

struct CaptainTuning: Codable, Equatable {
    var think = 8.0
    var falter = [60.0, 100.0]
    var grief = 60.0
    var initiativeWait = [240.0, 60.0]
    var reaction = [30.0, 8.0]
    var bout = 14.0
    var lull = 9.0
    var duelLimit = 170.0
    var duelRest = 600.0
    var ask = 45.0
    var cutOff = 150.0
    var closeUp = 40.0
    var stride = 1.15
    var parley = 150.0
    var strainTime = 300.0
    var trustTime = 900.0
    var working = 50.0
    var workingWait = 300.0
    var will = 2700.0
    var courage = 0.0010
    var bond = 0.00018
    var mood = 1.0
    var push = 2.6
    var brake = 3.0
    var jerk = 14.0
    var turn = 3.1
    var spin = 14.0
    var memory = 1500.0

    var hazard = 0.00022
    var arrowHazard = 0.000015
    var rearHazard = 0.25
    var duelChance = 0.0004
    var recover = 0.0006
    var steady = 0.00018
    var example = 0.00018
    var presence = 0.0004
    var shock = [0.06, 0.12]
    var tire = 0.0020
    var rest = 0.0045
    var walk = 1.9
    var hurry = 3.2

    var fatal = 0.10
    var duelFatal = 0.05
    var unfit = 0.60
    var ready = 0.75
    var deputy = 0.55
    var faltering = 0.15
    var arriving = 0.75

    static let night = CaptainTuning()
}

enum Folk: Int, Codable, CaseIterable, Sendable {
    case men, elves, dwarves, orcs, goblins, trolls, clans

    var name: String { ["Men", "Elves", "Dwarves", "Orcs", "Goblins", "Trolls", "Hill clans"][rawValue] }
    var footing: Double { [0, 0.45, 0.05, 0.05, 0.35, -0.35, 0.4][rawValue] }
    var nightEyes: Double { [0, 0.6, 0.35, 0.3, 0.7, 0.2, 0.15][rawValue] }

    func friction(_ other: Folk) -> Double {
        switch (min(rawValue, other.rawValue), max(rawValue, other.rawValue)) {
        case (0, 1): return 0.15
        case (0, 2): return 0.12
        case (1, 2): return 0.6
        case (3, 4): return 0.4
        case (3, 5): return 0.25
        case (3, 6): return 0.75
        case (4, 5): return 0.35
        case (4, 6): return 0.55
        case (5, 6): return 0.45
        default: return 0
        }
    }
}

enum Creature: Int, Codable, CaseIterable, Sendable {
    case dragon, herald, eagle, troll, warden

    var name: String { ["the dragon", "the Hollow Heralds", "the great eagles", "the trolls", "the tree wardens"][rawValue] }
}

struct Traits: Codable, Equatable {
    var boldness = 0.5
    var spacing = 0.5
    var care = 0.5
    var steadiness = 0.5
    var quickness = 0.5
    var initiative = 0.5
    var craft = 0.5
    var mending = 0.5
    var scouting = 0.5
    var accuracy = 0.6
    var bias = 0.0
    var front = 0.4
    var skill = 0.5
    var duels = true
    var armor = 1.0
    var mountain = 0.45
    var nerve = 0.5
    var candour = 0.6
    var tact = 0.4
    var weather = 0.3
}

enum CaptainMood: Int, Codable, CaseIterable, Sendable {
    case steady, restless, sore, proud, wary, grim, merry, weary

    var text: String {
        ["Slept, ate, and is ready.", "Has walked the line three times already.", "An old wound aches in the damp.", "Has something to prove tonight.",
         "Dreamed badly and checks everything twice.", "Has said very little since sundown.", "Is in better spirits than the night deserves.", "Has not slept in two days."][rawValue]
    }

    func color(_ t: Traits, _ k: Double) -> Traits {
        var t = t
        func add(_ key: WritableKeyPath<Traits, Double>, _ v: Double) { t[keyPath: key] = min(1, max(0.02, t[keyPath: key] + v * k)) }
        switch self {
        case .steady: break
        case .restless: add(\.quickness, 0.12); add(\.initiative, 0.14); add(\.care, -0.14)
        case .sore: add(\.quickness, -0.12); add(\.front, -0.12); add(\.care, 0.10); add(\.boldness, -0.06)
        case .proud: add(\.boldness, 0.16); add(\.nerve, 0.12); add(\.front, 0.10); add(\.candour, -0.15)
        case .wary: add(\.boldness, -0.16); add(\.care, 0.14); add(\.nerve, -0.12); add(\.accuracy, 0.05)
        case .grim: add(\.steadiness, 0.10); add(\.boldness, 0.06); add(\.tact, -0.16)
        case .merry: add(\.tact, 0.16); add(\.steadiness, 0.08); add(\.accuracy, -0.06)
        case .weary: add(\.quickness, -0.14); add(\.initiative, -0.12); add(\.steadiness, -0.06)
        }
        return t
    }
}

enum CaptainMove: Int, Codable, CaseIterable, Sendable {
    case hold, assault, probe, goRound, climb, sap, shoot, counter, wait, help, rest, withdraw
}

struct CaptainOption: Codable, Equatable {
    var id: Int
    var move: CaptainMove
    var odds: Double
    var cost: Double
    var ground = -1
    var rough = 0.0
}

struct CaptainChoice: Codable, Equatable {
    let option: CaptainOption?
    let score: Double
    let margin: Double
    let obeys: Bool
    let text: String
}

struct CaptainLesson: Codable, Equatable {
    let army: Int
    let wing: Int
    let move: CaptainMove
    let ground: Int
    let worth: Double
    let at: Double
}

struct Captain: Codable, Equatable {
    enum Status: Int, Codable { case staff, riding, commanding, wounded, dead, envoy }

    let id: Int
    let name: String
    let title: String
    let folk: Folk
    let history: String
    let attacker: Bool
    var traits: Traits
    var mood = CaptainMood.steady
    var x: Double
    var z: Double
    var heading: Double
    var hp = 1.0
    var stamina = 1.0
    var status = Status.staff
    var wing: Int? = nil
    var leading = false
    var duel: Int? = nil
    var acting = 0
    var actedAt = 0.0

    var alive: Bool { status != .dead }
}

struct CaptainEvent: Codable, Equatable {
    enum Kind: Int, Codable {
        case assigned, relieved, tookCommand, wentForward, steppedBack, acted, crossed, parted, wounded, killed, faltering, deputy, returned
        case hesitated, refused, marched, worse, asked, strungOut, closedUp, turnedBack, pressedOn, arrived, cutOff, inTouch
        case quarrel, mended, setOut, spoke, decided, light, courage, foretold
    }

    var serial = 0
    let time: Double
    let kind: Kind
    let attacker: Bool
    let captain: Int?
    let wing: Int?
    var other: Int? = nil
    let x: Double
    let z: Double
    let text: String
    var creature: Creature? = nil
    var skill = 0.0
}

struct FieldState {
    struct Company {
        var id: Int
        var attacker: Bool
        var wing: Int?
        var x: Double
        var z: Double
        var strength = 1.0
        var morale = 1.0
        var archers = false
        var engaged = false
        var broken = false
        var folk: Folk? = nil
    }

    struct Threat {
        var creature: Creature
        var x: Double
        var z: Double
        var attacker: Bool
    }

    struct Breach {
        var at: Site.Spot
        var half: Double
    }

    struct Sky {
        var dark = 0.7
        var rain = 0.0
        var wind = 0.0
        var wet = 0.0
    }

    var companies: [Company]
    var open: [Set<Int>] = [[6, 7], [6, 7, 8, 9]]
    var breaches: [Breach] = []
    var sky = Sky()
    var coming: Sky? = nil
    var comingIn = 0.0
    var threats: [Threat] = []
    var links: [[Double?]] = [[0, 0, 0, 0], [0, 0, 0, 0]]
}

struct MarchColumn: Codable, Equatable {
    var heavy = 0.3
    var companies = 3
    var fatigue = 0.0
    var engines = false
    var torches = true
    var folk = Folk.men
}

struct TrailLeg: Codable, Equatable {
    var from: Site.Spot
    var to: Site.Spot
    var length: Double
    var climb: Double
    var pace: Double
    var width: Double
    var hidden: Double

    var rough: Double { 1 - pace }
}

struct Forecast: Codable, Equatable {
    var seconds = 0.0
    var losses = 0.0
    var fatigue = 0.0
    var cohesion = 1.0
    var seen = 0.0
    var confidence = 1.0

    var risk: Double { min(1, losses * 4 + max(0, 0.75 - cohesion) * 0.8 + max(0, fatigue - 0.6) * 0.5) }
}

struct CaptainAnswer: Codable, Equatable {
    enum Kind: Int, Codable { case accepts, hesitates, refuses, impossible }

    let kind: Kind
    let delay: Double
    let forecast: Forecast
    let text: String
}

struct WingMarch: Codable, Equatable {
    enum State: Int, Codable { case waiting, moving, closing, asking, turning }

    var state: State
    var legs: [TrailLeg]
    var leg = 0
    var column: MarchColumn
    var promised: Forecast
    var since: Double
    var startAt: Double
    var until = 0.0
    var cohesion = 1.0
    var losses = 0.0
    var speed = 1.0
    var lossRate = 0.0
    var tireRate = 0.0
    var stretch = 1.0
    var warned = false
    var strung = false
    var insisted = false
}

enum Trail {
    static func cross(_ a: Site.Spot, _ b: Site.Spot, _ wall: Site.Wall) -> Site.Spot? {
        let rx = b.x - a.x, rz = b.z - a.z, sx = wall.to.x - wall.from.x, sz = wall.to.z - wall.from.z
        let cut = rx * sz - rz * sx
        guard abs(cut) > 1e-12 else { return nil }
        let t = ((wall.from.x - a.x) * sz - (wall.from.z - a.z) * sx) / cut
        let u = ((wall.from.x - a.x) * rz - (wall.from.z - a.z) * rx) / cut
        guard t >= 0, t <= 1, u >= 0, u <= 1 else { return nil }
        return Site.Spot(a.x + rx * t, a.z + rz * t)
    }

    static func clear(_ a: Site.Spot, _ b: Site.Spot, gates: Set<Int>, breaches: [FieldState.Breach]) -> Bool {
        for wall in Site.walls {
            guard let p = cross(a, b, wall) else { continue }
            let through = breaches.contains { hypot($0.at.x - p.x, $0.at.z - p.z) <= $0.half }
                || gates.contains { Site.gates.indices.contains($0) && hypot(Site.gates[$0].at.x - p.x, Site.gates[$0].at.z - p.z) <= max(1.2, Site.gates[$0].width / 2) }
            if !through { return false }
        }
        return true
    }

    static func leg(_ a: Site.Spot, _ b: Site.Spot) -> TrailLeg? {
        guard a.x.isFinite, a.z.isFinite, b.x.isFinite, b.z.isFinite else { return nil }
        for p in [a, b] where p.x < Site.west || p.x > Site.east || p.z < Site.north || p.z > Site.south { return nil }
        let length = max(0.01, hypot(b.x - a.x, b.z - a.z)), steps = max(1, Int(length / 6))
        var steep = 0.0, worst = 0.0, last = Site.height(a.x, a.z)
        for n in 1...steps {
            let t = Double(n) / Double(steps)
            let h = Site.height(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
            let grade = abs(h - last) / (length / Double(steps))
            steep += grade / Double(steps)
            worst = max(worst, grade)
            last = h
        }
        guard worst < 1.7 else { return nil }
        let high = max(Site.height(a.x, a.z), last) > 24
        return TrailLeg(from: a, to: b, length: length, climb: last - Site.height(a.x, a.z), pace: min(high ? 0.3 : 1, max(0.2, 1 - steep * 1.3)),
                   width: steep > 0.35 || high ? 3 : 14, hidden: high ? 0.4 : 0.1)
    }

    static func route(from: Site.Spot, to: Site.Spot, gates: Set<Int>, breaches: [FieldState.Breach] = [], avoid: Set<Int> = [], engines: Bool = false) -> [TrailLeg]? {
        func usable(_ l: TrailLeg) -> Bool { clear(l.from, l.to, gates: gates, breaches: breaches) && (!engines || l.pace >= 0.6 && l.width >= 5) }
        var best: [TrailLeg]?, cost = Double.infinity
        if let l = leg(from, to), usable(l) {
            best = [l]
            cost = l.length / l.pace
        }
        let n = Site.zones.count, all = n + Site.gates.count
        func at(_ k: Int) -> Site.Spot { k < n ? Site.zones[k].at : Site.gates[k - n].at }
        func link(_ a: Site.Spot, _ b: Site.Spot) -> TrailLeg? { hypot(a.x - b.x, a.z - b.z) < 60 ? leg(a, b).flatMap { usable($0) ? $0 : nil } : nil }
        var reach = [Double](repeating: .infinity, count: all), via = [(Int, [TrailLeg])?](repeating: nil, count: all)
        var open = Set(0..<n).subtracting(avoid).union(gates.filter { Site.gates.indices.contains($0) }.map { $0 + n })
        func hops(_ p: Site.Path) -> [(Int, Int)] { p.gate.map { gates.contains($0) ? [(p.from, $0 + n), ($0 + n, p.to)] : [] } ?? [(p.from, p.to)] }
        func onto(_ s: Site.Spot, _ k: Int) -> TrailLeg? {
            if let l = link(s, at(k)) { return l }
            guard clear(s, at(k), gates: gates, breaches: breaches) else { return nil }
            for p in Site.paths where !engines || p.pace >= 0.6 && p.width >= 5 {
                for (a, b) in hops(p) where (a == k || b == k) && Site.distance(s, at(a), at(b)) < 5 {
                    let e = at(k)
                    return TrailLeg(from: s, to: e, length: max(0.01, hypot(e.x - s.x, e.z - s.z)), climb: Site.height(e.x, e.z) - Site.height(s.x, s.z), pace: p.pace, width: p.width, hidden: p.hidden)
                }
            }
            return nil
        }
        for k in open.sorted() {
            if let l = onto(from, k) {
                reach[k] = l.length / l.pace
                via[k] = (-1, [l])
            }
        }
        while let k = open.min(by: { (reach[$0], $0) < (reach[$1], $1) }), reach[k] < cost {
            open.remove(k)
            if let l = onto(to, k).map({ TrailLeg(from: $0.to, to: $0.from, length: $0.length, climb: -$0.climb, pace: $0.pace, width: $0.width, hidden: $0.hidden) }), reach[k] + l.length / l.pace < cost {
                cost = reach[k] + l.length / l.pace
                var chain = [[l]], back = k
                while back >= 0, let step = via[back] {
                    chain.append(step.1)
                    back = step.0
                }
                best = chain.reversed().flatMap { $0 }.filter { $0.length > 0.2 }
            }
            for p in Site.paths {
                guard !engines || p.pace >= 0.6 && p.width >= 5 && Site.zones[p.from].engines && Site.zones[p.to].engines else { continue }
                for (a, b) in hops(p) where a == k || b == k {
                    let next = a == k ? b : a
                    guard open.contains(next) else { continue }
                    let stops = bend(at(k), at(next), gates, breaches)
                    let legs = zip(stops, stops.dropFirst()).map { s, e in
                        TrailLeg(from: s, to: e, length: max(0.01, hypot(e.x - s.x, e.z - s.z)), climb: Site.height(e.x, e.z) - Site.height(s.x, s.z), pace: p.pace, width: p.width, hidden: p.hidden)
                    }
                    let total = reach[k] + legs.reduce(0) { $0 + $1.length } / p.pace
                    if total < reach[next] {
                        reach[next] = total
                        via[next] = (k, legs)
                    }
                }
            }
        }
        return best
    }

    private static let corners: [Site.Spot] = Site.walls.filter { $0.ring == .keep }.map {
        Site.Spot($0.from.x + ($0.from.x > 0 ? 4 : -4), $0.from.z + ($0.from.z > -70 ? 4 : -3))
    }

    private static func bend(_ a: Site.Spot, _ b: Site.Spot, _ gates: Set<Int>, _ breaches: [FieldState.Breach]) -> [Site.Spot] {
        if clear(a, b, gates: gates, breaches: breaches) { return [a, b] }
        let c = corners.filter { clear(a, $0, gates: gates, breaches: breaches) && clear($0, b, gates: gates, breaches: breaches) }
            .min { hypot($0.x - a.x, $0.z - a.z) + hypot($0.x - b.x, $0.z - b.z) < hypot($1.x - a.x, $1.z - a.z) + hypot($1.x - b.x, $1.z - b.z) }
        return c.map { [a, $0, b] } ?? [a, b]
    }

    static func cost(_ leg: TrailLeg, _ column: MarchColumn, _ sky: FieldState.Sky, mountain: Double, stride: Double) -> Forecast {
        let rough = leg.rough * (1 - 0.5 * column.folk.footing), dark = min(1, max(0, sky.dark)) * (1 - column.folk.nightEyes), wet = min(1, max(sky.wet, sky.rain))
        var pace = stride * (1 - rough) * (1 - 0.4 * wet * (0.25 + rough)) * (1 - (column.torches ? 0.12 : 0.4) * dark * (0.4 + rough))
        pace *= (1 - 0.4 * column.heavy * rough) * (1 - 0.2 * column.fatigue) * (1 + 0.35 * (mountain - 0.5) * rough)
        let seconds = leg.length / max(0.05, pace), minutes = seconds / 60 * stride / CaptainTuning.night.stride
        let danger = 0.001 + 0.010 * wet + (column.torches ? 0.004 : 0.013) * dark + 0.007 * sky.wind
        let losses = min(0.6, minutes * rough * rough * danger * 0.45 * (0.5 + 1.2 * column.heavy) * (1.45 - 0.9 * mountain) * (1 + 0.5 * column.fatigue))
        let file = min(1, Double(column.companies) * 2.5 / max(1, leg.width))
        let fray = minutes * rough * file * (0.045 + 0.03 * dark + 0.02 * wet) * (1.5 - mountain)
        let light = column.torches ? min(1, max(0, sky.dark)) * 0.75 : 0.1
        return Forecast(seconds: seconds, losses: losses, fatigue: minutes * (0.012 + 0.05 * rough) * (0.8 + 0.6 * column.heavy),
                        cohesion: max(0.1, 1 - fray), seen: min(1, (1 - leg.hidden) * (0.25 + light)))
    }

    static func forecast(_ legs: [TrailLeg], _ column: MarchColumn, _ sky: FieldState.Sky, mountain: Double = 0.5, stride: Double = CaptainTuning.night.stride) -> Forecast {
        var f = Forecast(), now = column, hidden = 1.0
        for l in legs {
            let c = cost(l, now, sky, mountain: mountain, stride: stride)
            f.seconds += c.seconds
            f.losses = 1 - (1 - f.losses) * (1 - c.losses)
            f.fatigue += c.fatigue
            f.cohesion = max(0.1, f.cohesion - (1 - c.cohesion))
            hidden *= 1 - c.seen * min(1, l.length / 90)
            now.fatigue = min(1, now.fatigue + c.fatigue)
        }
        f.fatigue = now.fatigue
        f.seen = 1 - hidden
        return f
    }
}

struct Conduct: Codable, Equatable {
    enum Rule: Int, Codable { case captain, riding, faltering, deputy }

    var rule = Rule.deputy
    var command = 0.55
    var boldness = 0.5
    var spacing = 1.0
    var rotateAt = 0.6
    var withdrawAt = 0.3
    var reserve = 0.25
    var reaction = 19.0
    var initiative = 0.5
    var power = 1.0
    var morale = 0.0
    var rally = 1.0
    var rest = 1.0
    var pace = 1.0
    var craft = 1.0
    var mending = 1.0
    var sight = 1.0
    var courage = 0.4
    var bond = 0.7
    var strain = 0.0
}

struct WizardWorking: Codable, Equatable {
    enum Kind: Int, Codable { case light, courage }

    let kind: Kind
    let captain: Int
    let x: Double
    let z: Double
    let radius: Double
    let from: Double
    let until: Double
}

struct CaptainErrand: Codable, Equatable {
    let creature: Creature
    let at: Site.Spot
    var talkUntil: Double? = nil
}

struct CaptainReport: Codable, Equatable {
    enum Topic: Int, Codable, CaseIterable { case contact, holding, pressed, breaking, done, blocked, spent, breach }

    let topic: Topic
    let attacker: Bool
    let wing: Int
    let captain: Int?
    let strength: Double
    let x: Double
    let z: Double
    let confidence: Double
    let at: Double
    let text: String
}

final class Captains: Codable {
    static let wings = 4
    static let rate = 60.0

    private struct Post: Codable {
        var captain: Int?
        var rule = Conduct.Rule.deputy
        var until = 0.0
        var shock = 0.0
        var shockUntil = 0.0
        var actAt = 0.0
        var press = 0.0
        var banner: Spot?
        var way = 0.0
        var march: WingMarch?
        var apart = false
        var cohesion = 1.0
        var link: Double? = 0
        var engaged = false
        var morale = 1.0
        var mix = [Double](repeating: 0, count: Folk.allCases.count)
        var strain = 0.0
        var sore = false
        var option: CaptainOption?
    }

    typealias Spot = Site.Spot

    private struct Duel: Codable {
        var pair: [Int]
        var began: Double
        var bout: Double
        var lull = 0.0
        var next: [Double]
        var lands: [Double?] = [nil, nil]
        var hits = [0, 0]
    }

    private struct Mind: Codable {
        var thinkAt = 0.0
        var goal: Spot?
        var path: [Spot] = []
        var slope = 1.0
        var hurry = false
        var speed = 0.0
        var push = 0.0
        var spin = 0.0
        var staggerUntil = 0.0
        var signalUntil = 0.0
        var strikeAt = 0.0
        var duelAfter = 0.0
        var near = 0
        var shots = 0
        var foe: Spot?
        var errand: CaptainErrand?
        var will = 1.0
        var workAt = 0.0
        var toldAt = -1.0
    }

    let seed: UInt64
    let tuning: CaptainTuning
    private(set) var all: [Captain] = []
    private(set) var ticks = 0
    private var posts: [[Post]] = []
    private var minds: [Mind] = []
    private(set) var workings: [WizardWorking] = []
    private(set) var lessons: [CaptainLesson] = []
    private var trust: [[Double]] = []
    private var respect: [[Double]] = []
    private var duel: Duel?
    private var tended = [false, false]
    private var events: [CaptainEvent] = []
    private var serial = 0
    private var random: UInt64 = 0
    private var pending = 0.0
    private var placed = false
    var names = [["First wing", "Second wing", "Third wing", "Reserve wing"], ["First wing", "Second wing", "Third wing", "Reserve wing"]]

    var time: Double { Double(ticks) / Captains.rate }

    init(seed: UInt64 = 1, tuning: CaptainTuning = .night) {
        self.seed = seed
        self.tuning = tuning
        reset()
    }

    func reset() {
        all = Captains.roster()
        for i in all.indices {
            let a = Captains.blend(seed ^ UInt64(i + 1) &* 0xC2B2_AE3D_27D4_EB4F), b = Captains.blend(seed &+ UInt64(i + 1) &* 0x1656_67B1_9E37_79F9)
            all[i].mood = tuning.mood > 0 ? CaptainMood.allCases[min(CaptainMood.allCases.count - 1, Int(a * Double(CaptainMood.allCases.count)))] : .steady
            all[i].traits = all[i].mood.color(all[i].traits, tuning.mood * (0.6 + 0.4 * b))
            if all[i].mood == .weary { all[i].stamina = 0.75 }
        }
        ticks = 0
        minds = [Mind](repeating: Mind(), count: all.count)
        posts = [[Post]](repeating: [Post](repeating: Post(), count: Captains.wings), count: 2)
        duel = nil
        workings = []
        lessons = []
        trust = Captains.bonds
        respect = [[Double]](repeating: [Double](repeating: 0, count: Folk.allCases.count), count: Folk.allCases.count)
        tended = [false, false]
        events = []
        serial = 0
        random = seed &* 0xD1B5_4A32_D192_ED03 ^ 0x0C41_7A15
        pending = 0
        placed = false
        for c in all { seat(c.id, c.id % Captains.wings, now: true) }
        events = []
    }

    private static let bonds: [[Double]] = [
        [0.75, 0.65, 0.55, 0, 0, 0, 0],
        [0.55, 1.00, 0.25, 0, 0, 0, 0],
        [0.75, 0.75, 0.70, 0, 0, 0, 0],
        [0.55, 0.25, 1.00, 0, 0, 0, 0],
        [0, 0, 0, 1.00, 0.45, 0.60, 0.20],
        [0, 0, 0, 0.55, 0.50, 1.00, 0.40],
        [0, 0, 0, 0.40, 1.00, 0.45, 0.45],
        [0, 0, 0, 0.20, 0.40, 0.35, 1.00]
    ]

    private static let tastes: [[Double]] = [
        [0.1, 0.1, 0.5, 0.7, 0.2, -0.2, 0.1, 0.5, 0.0, 0.7, 0.1, 0.0],
        [0.2, -0.6, 0.4, 0.4, 0.2, -0.5, 1.0, -0.4, 0.2, 0.0, 0.1, 0.4],
        [0.5, -0.5, 0.1, 0.1, -0.3, 0.0, 0.1, -0.2, 0.6, 0.8, 0.7, 0.2],
        [0.8, 0.1, -0.4, -0.5, -0.4, 0.5, -0.3, 0.8, 0.2, 0.2, 0.0, -0.8],
        [-0.6, 1.0, 0.1, -0.1, 0.3, -0.5, -0.4, 0.5, -0.7, 0.0, -0.4, -0.9],
        [0.3, 0.2, 0.1, -0.6, -0.8, 0.3, 0.3, -0.2, 0.9, 0.2, 0.5, 0.2],
        [-0.2, -0.5, 0.6, 0.5, 0.7, 1.0, 0.0, -0.3, 0.1, -0.3, 0.0, 0.5],
        [-0.4, 0.1, 0.5, 1.0, 0.6, -0.8, 0.0, 0.4, -0.3, -0.2, -0.1, 0.4]
    ]

    private static let creeds = [
        "I'd sooner be where they aren't looking.", "We can do this from here, and keep our skins.", "Let them breathe first. Then ask again.", "They come to us. That is the whole plan.",
        "Enough walking about. Straight in.", "Nothing goes forward until the big ones are ready.", "Why knock? We'll come up through the floor.", "There is always a way round. My people made half of them."
    ]

    private static let verbs = ["hold", "attack", "test them", "go round", "climb", "dig", "shoot", "strike back", "wait", "help the next wing", "rest the companies", "pull back"]

    private static let plans = [
        "means to hold this ground", "gathers the wing to attack", "sends a few forward to test them", "looks for a way round", "calls for ladders and climbers", "sets the diggers to work",
        "keeps back and lets the bows work", "waits for them to tire, then strikes back", "waits for a better moment", "turns to help the next wing", "rests the companies", "pulls the wing back while it can"
    ]

    private static let voices: [[Double]] = [
        [0.05, 0.10, 0.45, 0.05, 0.50],
        [0.05, 0.05, 0.75, 0.05, 0.65],
        [0.20, 0.25, 0.70, 0.20, 0.80],
        [0.10, 0.05, 0.15, 0.05, 0.05],
        [0.45, 0.60, 0.00, 0.40, 0.00],
        [0.65, 0.10, 0.05, 0.95, 0.05],
        [0.40, 0.20, 0.00, 0.35, 0.05],
        [0.15, 0.00, 0.20, 0.20, 0.30]
    ]

    private static func roster() -> [Captain] {
        func make(_ id: Int, _ name: String, _ title: String, _ folk: Folk, _ history: String, _ traits: Traits) -> Captain {
            Captain(id: id, name: name, title: title, folk: folk, history: history, attacker: id > 3, traits: traits, x: 0, z: id > 3 ? 78 : -70, heading: id > 3 ? -Double.pi / 2 : Double.pi / 2)
        }
        return [
            make(0, "Orrel", "Ranger of the Struck Name", .men,
                 "Orrel's family kept the wardenship of the Reach until a flood year, when a creditor bought the rolls and had the name cut out. Orrel has walked the high paths since, paid by the shepherds, and came back with the garrison's worst winter. Half the wall thinks the wardenship is owed. The other half thinks that is why Orrel came.",
                 Traits(boldness: 0.58, spacing: 0.60, care: 0.60, steadiness: 0.66, quickness: 0.72, initiative: 0.68, craft: 0.45, mending: 0.50,
                        scouting: 0.78, accuracy: 0.85, bias: 0, front: 0.58, skill: 0.55, mountain: 0.82, nerve: 0.66, candour: 0.75, tact: 0.80, weather: 0.60)),
            make(1, "Vey", "Bow-Captain of the Elves", .elves,
                 "Vey counted birds on the sea cliffs for ninety years and learned to hold still. When the cliffs were quarried for harbour stone, Vey brought sixty archers inland and has not forgiven the masons. Vey says little, wastes no arrow and writes down every one that misses.",
                 Traits(boldness: 0.38, spacing: 0.88, care: 0.68, steadiness: 0.66, quickness: 0.85, initiative: 0.58, craft: 0.38, mending: 0.50,
                        scouting: 0.95, accuracy: 0.95, bias: 0, front: 0.18, skill: 0.40, duels: false, mountain: 0.90, nerve: 0.48, candour: 0.95, tact: 0.35, weather: 0.55)),
            make(2, "Thule", "Wandering Wizard", .men,
                 "Thule has mended lamps, clocks and quarrels in every village along the pass, and takes soup for it. What Thule can do beyond that is real, small and paid for in years. The old wizard keeps a weather diary going back four generations, not all of it in the same handwriting.",
                 Traits(boldness: 0.28, spacing: 0.50, care: 0.80, steadiness: 0.82, quickness: 0.32, initiative: 0.42, craft: 0.50, mending: 0.75,
                        scouting: 0.60, accuracy: 0.72, bias: 0.05, front: 0.12, skill: 0.30, duels: false, mountain: 0.60, nerve: 0.40, candour: 0.85, tact: 0.95, weather: 0.98)),
            make(3, "Carrow", "Axe-Captain of the Dwarves", .dwarves,
                 "Carrow's grandmother cut the footings of the outer wall and was paid for two thirds of it. Carrow holds the unpaid bill, and will not see the wall fall before it is settled. The dwarves call their captain slow. They mean it as praise.",
                 Traits(boldness: 0.60, spacing: 0.18, care: 0.60, steadiness: 0.95, quickness: 0.42, initiative: 0.32, craft: 0.88, mending: 0.45,
                        scouting: 0.30, accuracy: 0.75, bias: -0.08, front: 0.68, skill: 0.56, armor: 0.75, mountain: 0.42, nerve: 0.50, candour: 0.70, tact: 0.25, weather: 0.25)),
            make(4, "Venn", "Warlord of the Orcs", .orcs,
                 "Venn was sold to a foundry at six and led the walkout at twenty with the gate still hot. Nine orc houses follow Venn because Venn eats last and stands first. Venn has promised them a roof that no one can sell, and picked this one.",
                 Traits(boldness: 0.92, spacing: 0.35, care: 0.20, steadiness: 0.60, quickness: 0.60, initiative: 0.75, craft: 0.45, mending: 0.35,
                        scouting: 0.38, accuracy: 0.45, bias: -0.22, front: 0.72, skill: 0.55, armor: 0.85, mountain: 0.30, nerve: 0.95, candour: 0.25, tact: 0.25, weather: 0.20)),
            make(5, "Rusk", "Troll-Master", .trolls,
                 "Rusk drove salt wagons until a troll calf followed one home. Thirty years on, Rusk speaks to trolls in hums and knocks, knows each by its bad tooth, and has never struck one. The hauling is Rusk's price for land under rock, where the sun does not come.",
                 Traits(boldness: 0.40, spacing: 0.70, care: 0.66, steadiness: 0.52, quickness: 0.35, initiative: 0.36, craft: 0.92, mending: 0.55,
                        scouting: 0.45, accuracy: 0.86, bias: 0, front: 0.18, skill: 0.32, duels: false, mountain: 0.38, nerve: 0.38, candour: 0.85, tact: 0.55, weather: 0.45)),
            make(6, "Coil", "Chief of the Goblin Sappers", .goblins,
                 "Coil learned the trade clearing blocked drains under a city that forgot goblins lived there. Coil can smell bad air, sound mortar with a spoon and leave by a way no one else saw. The sappers elect their chief every spring. Coil has won eleven times and counted the votes for nine.",
                 Traits(boldness: 0.42, spacing: 0.80, care: 0.55, steadiness: 0.32, quickness: 0.95, initiative: 0.92, craft: 0.86, mending: 0.42,
                        scouting: 0.88, accuracy: 0.78, bias: 0.12, front: 0.22, skill: 0.42, duels: false, mountain: 0.76, nerve: 0.55, candour: 0.45, tact: 0.55, weather: 0.40)),
            make(7, "Ashe", "Chief of the Hill Clans", .clans,
                 "The fortress stands on the clans' summer grazing, and Ashe's people have been fined for walking there for a century. Ashe knows every sheep path by the name of whoever died on it. The alliance with the orcs lasts until the wall is down, and Ashe has said so to Venn's face.",
                 Traits(boldness: 0.70, spacing: 0.75, care: 0.50, steadiness: 0.36, quickness: 0.78, initiative: 0.88, craft: 0.32, mending: 0.45,
                        scouting: 0.76, accuracy: 0.70, bias: 0.05, front: 0.60, skill: 0.55, mountain: 0.97, nerve: 0.84, candour: 0.78, tact: 0.25, weather: 0.75))
        ]
    }

    func voice(_ captain: Int, to creature: Creature) -> Double {
        all.indices.contains(captain) ? Captains.voices[captain][creature.rawValue] : 0
    }

    func bond(_ captain: Int, with folk: Folk) -> Double {
        all.indices.contains(captain) ? trust[captain][folk.rawValue] : 0
    }

    func friction(_ a: Folk, _ b: Folk) -> Double {
        a.friction(b) * (1 - 0.6 * respect[min(a.rawValue, b.rawValue)][max(a.rawValue, b.rawValue)])
    }

    func accord(attacker: Bool, wing: Int, other: Int) -> Double {
        let army = attacker ? 0 : 1
        guard (0..<Captains.wings).contains(wing), (0..<Captains.wings).contains(other), wing != other else { return 1 }
        let a = posts[army][wing], b = posts[army][other]
        var rub = 0.0
        for f in Folk.allCases { for g in Folk.allCases { rub += a.mix[f.rawValue] * b.mix[g.rawValue] * friction(f, g) } }
        return min(1, max(0, 1 - rub * (1.3 - 0.6 * leader(army, wing).1.tact)))
    }

    func envoy(for creature: Creature, attacker: Bool) -> Int? {
        all.filter { $0.attacker == attacker && [.staff, .riding, .commanding].contains($0.status) && Captains.voices[$0.id][creature.rawValue] > 0.1 }
            .max { (Captains.voices[$0.id][creature.rawValue], -$0.id) < (Captains.voices[$1.id][creature.rawValue], -$1.id) }?.id
    }

    @discardableResult
    func parley(_ captain: Int, with creature: Creature, at spot: Spot, field: FieldState) -> Bool {
        guard all.indices.contains(captain), [.staff, .riding, .commanding].contains(all[captain].status), all[captain].duel == nil,
              Captains.voices[captain][creature.rawValue] > 0.1, spot.x.isFinite, spot.z.isFinite,
              Trail.route(from: Spot(all[captain].x, all[captain].z), to: spot, gates: field.open[side(captain)], breaches: field.breaches) != nil else { return false }
        minds[captain].errand = CaptainErrand(creature: creature, at: spot)
        minds[captain].thinkAt = 0
        all[captain].status = .envoy
        all[captain].leading = false
        if let wing = all[captain].wing, posts[side(captain)][wing].rule != .faltering { posts[side(captain)][wing].rule = .deputy }
        note(.setOut, captain, all[captain].wing, "\(all[captain].name) goes to speak with \(creature.name)")
        return true
    }

    func errand(_ captain: Int) -> CaptainErrand? { all.indices.contains(captain) ? minds[captain].errand : nil }

    @discardableResult
    func assign(_ captain: Int, wing: Int?) -> Bool {
        guard all.indices.contains(captain), all[captain].status != .dead, all[captain].status != .wounded, all[captain].status != .envoy else { return false }
        if let wing, !(0..<Captains.wings).contains(wing) { return false }
        guard all[captain].wing != wing else { return false }
        if duel?.pair.contains(captain) == true { part(nil) }
        vacate(captain)
        guard let wing else {
            note(.relieved, captain, nil, "\(all[captain].name) returns to the staff")
            return true
        }
        let army = side(captain)
        if let old = posts[army][wing].captain {
            if duel?.pair.contains(old) == true { part(nil) }
            vacate(old)
            note(.relieved, old, wing, "\(all[old].name) hands over the \(title(army, wing))")
        }
        seat(captain, wing, now: ticks == 0)
        note(.assigned, captain, wing, "\(all[captain].name) rides for the \(title(army, wing))")
        return true
    }

    func setPosture(attacker: Bool, wing: Int, press: Double) {
        guard (0..<Captains.wings).contains(wing), press.isFinite else { return }
        posts[attacker ? 0 : 1][wing].press = min(1, max(-1, press))
    }

    func captain(attacker: Bool, wing: Int) -> Int? {
        (0..<Captains.wings).contains(wing) ? posts[attacker ? 0 : 1][wing].captain : nil
    }

    func step(_ field: FieldState, dt: Double) {
        guard dt.isFinite, dt > 0 else { return }
        pending += dt
        while pending + 1e-9 >= 1 / Captains.rate {
            pending = max(0, pending - 1 / Captains.rate)
            tick(field)
        }
    }

    func conduct(attacker: Bool, wing: Int, folk: Folk? = nil) -> Conduct {
        guard (0..<Captains.wings).contains(wing) else { return Conduct() }
        let p = posts[attacker ? 0 : 1][wing]
        var c = Conduct()
        c.rule = p.rule
        let boss = p.captain.map { all[$0] }
        let t = p.rule == .deputy || p.rule == .faltering ? Traits() : boss?.traits ?? Traits()
        c.command = quality(p)
        let hold = p.rule == .riding ? 0.4 : 1
        func lean(_ value: Double, _ reach: Double) -> Double { (value - 0.5) * 2 * reach * hold }
        c.boldness = min(1, max(0, 0.5 + lean(t.boldness, 0.3) + 0.25 * p.press))
        c.spacing = 1 + lean(t.spacing, 0.3)
        c.rotateAt = 0.6 - lean(t.care, 0.08)
        c.withdrawAt = min(0.5, max(0.12, 0.3 - (c.boldness - 0.5) * 0.13))
        c.reserve = min(0.45, max(0.1, 0.25 - (c.boldness - 0.5) * 0.15 + lean(t.care, 0.05)))
        c.initiative = min(1, max(0, 0.5 + lean(t.initiative, 0.5))) * (0.5 + 0.5 * c.command)
        c.reaction = (tuning.reaction[0] + (tuning.reaction[1] - tuning.reaction[0]) * (0.5 + lean(t.quickness, 0.5))) * (1.6 - 0.6 * c.command)
        c.power = 0.95 + 0.05 * c.command + (boss?.leading == true && p.rule == .captain ? 0.02 : 0)
        c.morale = lean(t.steadiness, tuning.steady) + tuning.presence * (c.command - tuning.deputy) + (boss?.leading == true && p.rule == .captain ? tuning.example : 0)
        if time < p.shockUntil { c.morale -= p.shock / tuning.grief }
        c.rally = (0.8 + 0.2 * c.command) * (1 + lean(t.steadiness, 0.2))
        c.rest = 1 + lean(t.care, 0.08)
        c.pace = 1 + lean(t.quickness, 0.06)
        c.craft = 1 + lean(t.craft, 0.2)
        c.mending = 1 + lean(t.mending, 0.10)
        c.sight = 1 + lean(t.scouting, 0.2)
        c.bond = bond(p, folk)
        c.strain = p.strain
        c.reaction *= (1.2 - 0.25 * c.bond) * (1 + 0.5 * c.strain)
        c.rally *= (0.9 + 0.13 * c.bond) * (1 - 0.25 * c.strain)
        c.morale += tuning.bond * ((c.bond - 0.75) * 2 - 1.5 * c.strain)
        c.courage = min(1, (0.15 + 0.45 * t.steadiness) * (0.5 + 0.5 * c.command) * (0.7 + 0.3 * c.bond) * (1 - 0.3 * c.strain))
        if let b = p.banner, workings.contains(where: { $0.kind == .courage && all[$0.captain].attacker == attacker && time < $0.until && hypot($0.x - b.x, $0.z - b.z) < $0.radius }) {
            c.morale += tuning.courage
            c.courage = min(1, c.courage + 0.4)
        }
        return c
    }

    func learn(attacker: Bool, wing: Int, move: CaptainMove, ground: Int, worked: Bool) {
        guard (0..<Captains.wings).contains(wing) else { return }
        lessons.append(CaptainLesson(army: attacker ? 0 : 1, wing: wing, move: move, ground: ground, worth: worked ? 0.25 : -0.8, at: time))
        if lessons.count > 60 { lessons.removeFirst() }
        if !worked, posts[attacker ? 0 : 1][wing].option.map({ $0.move == move && $0.ground == ground }) == true { posts[attacker ? 0 : 1][wing].option = nil }
    }

    func lesson(attacker: Bool, wing: Int, move: CaptainMove, ground: Int) -> Double {
        let army = attacker ? 0 : 1
        return lessons.reduce(0) { sum, l in
            guard l.army == army else { return sum }
            let near = l.move == move && l.ground == ground ? 1 : l.move == move ? 0.3 : l.ground == ground && ground >= 0 ? 0.15 : 0
            let heard = l.wing == wing ? 1 : (0..<Captains.wings).contains(wing) && posts[army][wing].apart ? 0 : 0.6
            return sum + l.worth * near * heard * max(0, 1 - (time - l.at) / tuning.memory)
        }
    }

    @discardableResult
    func choose(attacker: Bool, wing: Int, options: [CaptainOption], wish: Int? = nil) -> CaptainChoice {
        guard (0..<Captains.wings).contains(wing) else { return CaptainChoice(option: nil, score: 0, margin: 0, obeys: false, text: "") }
        let army = attacker ? 0 : 1, now = posts[army][wing].option
        let (boss, t) = leader(army, wing), who = boss.map { all[$0].name } ?? "The deputy"
        let mix = posts[army][wing].mix
        let wild = zip(Folk.allCases, mix).reduce(0) { $0 + $1.0.footing * $1.1 }
        var ranked: [(CaptainOption, Double)] = []
        for o in options where o.odds.isFinite && o.cost.isFinite && o.rough.isFinite {
            let odds = min(1, max(0, o.odds)), cost = min(1, max(0, o.cost)), rough = min(1, max(0, o.rough))
            let key = UInt64((boss ?? 8 + army) * 7919 + o.move.rawValue * 104_729 + (o.ground + 2) * 1_299_709 + wing * 31) &+ UInt64(time / 900) &* 0x9E37_79B9
            var score = 1.3 * odds - (1.5 - t.boldness) * cost + 0.32 * (boss.map { Captains.tastes[$0][o.move.rawValue] } ?? 0)
            score -= rough * (0.55 - 0.45 * t.mountain - 0.25 * wild)
            score += lesson(attacker: attacker, wing: wing, move: o.move, ground: o.ground)
            score += (Captains.blend(seed ^ key &* 0xA24B_AED4_963E_E407) - 0.5) * 0.7
            if now?.move == o.move, now?.ground == o.ground { score += 0.14 }
            if posts[army][wing].strain > 0.4, [.assault, .counter, .climb].contains(o.move) { score -= 0.15 }
            if o.id == wish, odds >= 0.1 { score += 1.2 }
            ranked.append((o, score))
        }
        ranked.sort { ($0.1, -$0.0.id) > ($1.1, -$1.0.id) }
        guard let best = ranked.first else { return CaptainChoice(option: nil, score: 0, margin: 0, obeys: wish == nil, text: "\(who) sees nothing worth doing yet") }
        let obeys = wish == nil || best.0.id == wish
        let reason = obeys ? Captains.plans[best.0.move.rawValue] : options.contains { $0.id == wish && $0.odds < 0.1 } ? "thinks the order is hopeless and will \(Captains.verbs[best.0.move.rawValue])" : "asks leave to \(Captains.verbs[best.0.move.rawValue]) instead"
        let own = boss.flatMap { b in obeys && Captains.tastes[b][best.0.move.rawValue] >= 0.7 ? Captains.creeds[b] : nil }
        let text = own.map { "\(who): \($0)" } ?? "\(who) \(reason)"
        if now?.move != best.0.move || now?.ground != best.0.ground {
            posts[army][wing].option = best.0
            note(.decided, boss, wing, text, attacker: attacker)
        }
        return CaptainChoice(option: best.0, score: best.1, margin: best.1 - (ranked.dropFirst().first?.1 ?? best.1 - 1), obeys: obeys, text: text)
    }

    func receive(attacker: Bool, wing: Int) -> Double {
        guard (0..<Captains.wings).contains(wing) else { return tuning.reaction[0] }
        if let i = posts[attacker ? 0 : 1][wing].captain, all[i].status == .commanding, all[i].duel == nil { signal(i) }
        return conduct(attacker: attacker, wing: wing).reaction
    }

    func initiative(attacker: Bool, wing: Int, urgency: Double) -> Bool {
        guard (0..<Captains.wings).contains(wing), urgency.isFinite else { return false }
        let army = attacker ? 0 : 1
        let c = conduct(attacker: attacker, wing: wing)
        guard time >= posts[army][wing].actAt, posts[army][wing].rule != .faltering, urgency + c.initiative + (posts[army][wing].apart ? 0.25 : 0) >= 1 else { return false }
        posts[army][wing].actAt = time + tuning.initiativeWait[0] + (tuning.initiativeWait[1] - tuning.initiativeWait[0]) * c.initiative
        let boss = posts[army][wing].rule == .captain ? posts[army][wing].captain : nil
        if let boss { signal(boss) }
        note(.acted, boss, wing, "\(boss.map { all[$0].name } ?? "The deputy") acts without waiting for orders", attacker: attacker)
        return true
    }

    func march(attacker: Bool, wing: Int) -> WingMarch? {
        (0..<Captains.wings).contains(wing) ? posts[attacker ? 0 : 1][wing].march : nil
    }

    func cohesion(attacker: Bool, wing: Int) -> Double {
        (0..<Captains.wings).contains(wing) ? posts[attacker ? 0 : 1][wing].cohesion : 1
    }

    func propose(attacker: Bool, wing: Int, to goal: Spot, column: MarchColumn, field: FieldState, via: [Spot] = [], insist: Bool = false) -> CaptainAnswer {
        guard (0..<Captains.wings).contains(wing), goal.x.isFinite, goal.z.isFinite else {
            return CaptainAnswer(kind: .impossible, delay: 0, forecast: Forecast(), text: "There is no such ground.")
        }
        if ticks == 0 { survey(field) }
        let army = attacker ? 0 : 1
        let (boss, t) = leader(army, wing)
        let who = boss.map { all[$0].name } ?? "The deputy"
        let stops = (posts[army][wing].banner.map { [$0] } ?? []) + via + [goal]
        let parts = zip(stops, stops.dropFirst()).map { Trail.route(from: $0, to: $1, gates: field.open[army], breaches: field.breaches, engines: column.engines) }
        let legs = parts.contains { $0 == nil } ? [] : parts.flatMap { $0! }
        guard posts[army][wing].banner != nil, !legs.isEmpty else {
            let text = column.engines ? "\(who): engines cannot go that way" : "\(who): there is no way through to that ground"
            note(.refused, boss, wing, text, attacker: attacker)
            return CaptainAnswer(kind: .impossible, delay: 0, forecast: Forecast(), text: text)
        }
        let now = Trail.forecast(legs, column, field.sky, mountain: t.mountain, stride: tuning.stride)
        let wise = all.contains { $0.attacker == attacker && $0.traits.weather > 0.9 && $0.status != .dead && $0.status != .wounded } && !posts[army][wing].apart
        var honest = now
        if let coming = field.coming, t.weather >= 0.7 || wise, now.seconds > field.comingIn {
            honest = Trail.forecast(legs, column, coming, mountain: t.mountain, stride: tuning.stride)
            let share = 1 - max(0, field.comingIn) / now.seconds
            honest = Forecast(seconds: now.seconds + (honest.seconds - now.seconds) * share, losses: now.losses + (honest.losses - now.losses) * share,
                              fatigue: now.fatigue + (honest.fatigue - now.fatigue) * share, cohesion: now.cohesion + (honest.cohesion - now.cohesion) * share,
                              seen: now.seen + (honest.seen - now.seen) * share)
        }
        var told = honest
        told.losses *= 1 - (1 - t.candour) * 0.5
        told.seconds *= 1 - (1 - t.candour) * 0.15
        told.confidence = min(0.95, 0.35 + 0.35 * t.mountain + 0.3 * t.accuracy - 0.2 * field.sky.dark * (1 - t.mountain))
        let rough = legs.contains { $0.rough > 0.55 }
        let fear = honest.risk * (1.4 - 0.8 * t.nerve)
        let wait = tuning.reaction[0] * (1.4 - t.quickness)
        let kind: CaptainAnswer.Kind = !rough || fear < 0.12 + 0.35 * t.nerve ? .accepts : fear < (insist ? 0.95 : 0.3 + 0.55 * t.nerve) ? .hesitates : .refuses
        let minutes = max(1, Int((told.seconds * tuning.stride / CaptainTuning.night.stride / 60).rounded())), lost = Int((told.losses * 100).rounded())
        guard kind != .refuses else {
            let text = "\(who) refuses the route: \(minutes) minutes, \(lost)% lost on the way"
            note(.refused, boss, wing, text, attacker: attacker)
            return CaptainAnswer(kind: kind, delay: 0, forecast: told, text: text)
        }
        let delay = wait * (kind == .hesitates ? (insist ? 2 : 3) : 1)
        let text = kind == .accepts ? "\(who) will go: about \(minutes) minutes" : "\(who) doubts the route: \(minutes) minutes, \(lost)% lost on the way"
        if kind == .hesitates { note(.hesitated, boss, wing, text, attacker: attacker) }
        posts[army][wing].march = WingMarch(state: .waiting, legs: legs, column: column, promised: told, since: time, startAt: time + delay, cohesion: posts[army][wing].cohesion, insisted: insist)
        return CaptainAnswer(kind: kind, delay: delay, forecast: told, text: text)
    }

    func reply(attacker: Bool, wing: Int, press: Bool) {
        guard (0..<Captains.wings).contains(wing), posts[attacker ? 0 : 1][wing].march?.state == .asking else { return }
        settle(attacker ? 0 : 1, wing, press: press, alone: false)
    }

    func halt(attacker: Bool, wing: Int) {
        guard (0..<Captains.wings).contains(wing) else { return }
        posts[attacker ? 0 : 1][wing].march = nil
    }

    func report(_ topic: CaptainReport.Topic, attacker: Bool, wing: Int, subject: Int, strength: Double, x: Double, z: Double,
                distance: Double, darkness: Double, own: Bool = false) -> CaptainReport {
        let army = attacker ? 0 : 1, wing = min(Captains.wings - 1, max(0, wing))
        let p = posts[army][wing]
        let boss = p.rule == .captain ? p.captain : nil
        let t = boss.map { all[$0].traits } ?? Traits()
        let reach = min(1, max(0, distance) / 60), dark = min(1, max(0, darkness))
        let blur = (1 - t.accuracy) * (0.5 + 0.5 * reach + 0.5 * dark) * (p.rule == .faltering ? 1.6 : 1)
        let key = UInt64(bitPattern: Int64(subject &* 7919 &+ topic.rawValue &* 104_729 &+ army &* 31 &+ wing &* 977)) &+ UInt64(ticks / 1200) &* 0x9E37_79B9
        func noise(_ n: UInt64) -> Double { Captains.blend(seed ^ (key &+ n &* 0xA24B_AED4_963E_E407)) * 2 - 1 }
        let slant = own ? -t.bias * 0.5 : t.bias
        return CaptainReport(topic: topic, attacker: attacker, wing: wing, captain: boss,
                             strength: max(0, strength * (1 + slant + noise(1) * blur)),
                             x: x + noise(2) * blur * 16, z: z + noise(3) * blur * 16,
                             confidence: min(0.98, max(0.1, 1 - blur * 1.3)), at: time,
                             text: Captains.words[topic.rawValue][boss ?? 8])
    }

    func strike(x: Double, z: Double, radius: Double) {
        guard x.isFinite, z.isFinite, radius > 0 else { return }
        for i in all.indices where all[i].alive {
            let near = 1 - hypot(all[i].x - x, all[i].z - z) / radius
            if near > 0, roll() < 0.1 + 0.3 * near { harm(i, 0.2 + 0.4 * near * roll(), fatal: tuning.fatal) }
        }
    }

    func takeEvents() -> [CaptainEvent] {
        defer { events = [] }
        return events
    }

    private func title(_ army: Int, _ wing: Int) -> String {
        guard names.indices.contains(army), names[army].indices.contains(wing) else { return "wing" }
        return names[army][wing].prefix(1).lowercased() + names[army][wing].dropFirst()
    }

    private func side(_ i: Int) -> Int { all[i].attacker ? 0 : 1 }

    private func bond(_ p: Post, _ folk: Folk?) -> Double {
        guard p.rule == .captain || p.rule == .riding, let boss = p.captain else { return 0.75 }
        if let folk { return trust[boss][folk.rawValue] }
        let total = p.mix.reduce(0, +)
        return total > 0 ? zip(p.mix, trust[boss]).reduce(0) { $0 + $1.0 * $1.1 } / total : 0.75
    }

    private func quality(_ p: Post) -> Double {
        switch p.rule {
        case .captain: return p.captain.map { all[$0].duel == nil ? 1 : tuning.deputy } ?? tuning.deputy
        case .riding: return tuning.arriving
        case .faltering: return tuning.faltering
        case .deputy: return tuning.deputy
        }
    }

    private static func blend(_ x: UInt64) -> Double {
        var v = x &+ 0x9E37_79B9_7F4A_7C15
        v = (v ^ (v >> 30)) &* 0xBF58_476D_1CE4_E5B9
        v = (v ^ (v >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((v ^ (v >> 31)) >> 11) / 9_007_199_254_740_992
    }

    private func roll() -> Double {
        random &+= 0x9E37_79B9_7F4A_7C15
        return Captains.blend(random)
    }

    private func note(_ kind: CaptainEvent.Kind, _ i: Int?, _ wing: Int?, _ text: String, other: Int? = nil, attacker: Bool? = nil, creature: Creature? = nil, skill: Double = 0) {
        let army = i.map { side($0) } ?? (attacker == true ? 0 : 1)
        let spot = i.map { Spot(all[$0].x, all[$0].z) } ?? wing.flatMap { posts[army][$0].banner } ?? Spot(0, 0)
        events.append(CaptainEvent(serial: serial, time: time, kind: kind, attacker: army == 0, captain: i, wing: wing, other: other,
                                   x: spot.x, z: spot.z, text: text, creature: creature, skill: skill))
        serial += 1
        if events.count > 200 { events.removeFirst() }
    }

    private func show(_ i: Int, _ state: Int, again: Bool = false) {
        guard all[i].acting != state || again else { return }
        all[i].acting = state
        all[i].actedAt = time
    }

    private func signal(_ i: Int) {
        guard time >= minds[i].signalUntil, time >= minds[i].staggerUntil else { return }
        minds[i].signalUntil = time + 2
        show(i, 3, again: true)
    }

    private func seat(_ i: Int, _ wing: Int, now: Bool) {
        let army = side(i)
        posts[army][wing].captain = i
        posts[army][wing].rule = now ? .captain : .riding
        all[i].wing = wing
        all[i].status = now ? .commanding : .riding
        minds[i].thinkAt = 0
    }

    private func vacate(_ i: Int) {
        guard let wing = all[i].wing else { return }
        let army = side(i)
        posts[army][wing].captain = nil
        if posts[army][wing].rule != .faltering { posts[army][wing].rule = .deputy }
        all[i].wing = nil
        all[i].status = .staff
        all[i].leading = false
        minds[i].thinkAt = 0
    }

    private static let beat = 60

    private func tick(_ field: FieldState) {
        ticks += 1
        if ticks % Captains.beat == 1 {
            survey(field)
            for army in 0..<2 { for wing in 0..<Captains.wings { trek(army, wing, field, Double(Captains.beat) / Captains.rate) } }
        }
        for army in 0..<2 {
            for wing in 0..<Captains.wings where posts[army][wing].rule == .faltering && time >= posts[army][wing].until {
                posts[army][wing].rule = .deputy
                note(.deputy, nil, wing, "A deputy takes over the \(title(army, wing))", attacker: army == 0)
            }
        }
        for i in all.indices where all[i].alive {
            if time >= minds[i].thinkAt {
                minds[i].thinkAt = time + tuning.think * (0.9 + 0.2 * roll())
                think(i)
                plan(i, field)
            }
            endure(i)
        }
        challenge(field)
        fence(field)
        for i in all.indices where all[i].alive && duel?.pair.contains(i) != true { act(i, field) }
    }

    private func leader(_ army: Int, _ wing: Int) -> (Int?, Traits) {
        let p = posts[army][wing]
        guard p.rule == .captain, let boss = p.captain else { return (nil, Traits()) }
        return (boss, all[boss].traits)
    }

    private func settle(_ army: Int, _ wing: Int, press: Bool, alone: Bool) {
        guard var m = posts[army][wing].march, let banner = posts[army][wing].banner else { return }
        let boss = leader(army, wing).0, who = boss.map { all[$0].name } ?? "The deputy"
        let why = alone ? " on their own judgement" : ""
        if press {
            m.state = .moving
            m.insisted = true
            note(.pressedOn, boss, wing, "\(who) presses on\(why)", attacker: army == 0)
        } else {
            let done = m.legs[...min(m.leg, m.legs.count - 1)]
            m.legs = done.reversed().enumerated().map { n, l in
                TrailLeg(from: n == 0 ? banner : l.to, to: l.from, length: n == 0 ? max(0.5, hypot(banner.x - l.from.x, banner.z - l.from.z)) : l.length,
                    climb: -l.climb, pace: l.pace, width: l.width, hidden: l.hidden)
            }
            m.leg = 0
            m.state = .turning
            note(.turnedBack, boss, wing, "\(who) turns the column back\(why)", attacker: army == 0)
        }
        posts[army][wing].march = m
    }

    private func surprise(_ l: TrailLeg) -> Double {
        let a = min(l.from.x + l.from.z * 7, l.to.x + l.to.z * 7), b = max(l.from.x + l.from.z * 7, l.to.x + l.to.z * 7)
        let u = Captains.blend(seed ^ UInt64(bitPattern: Int64(a.rounded()) &* 92_821 &+ Int64(b.rounded()) &* 689_287))
        return 1 + l.rough * u * u * 1.1
    }

    private func trek(_ army: Int, _ wing: Int, _ field: FieldState, _ dt: Double) {
        let link = field.links.indices.contains(army) && field.links[army].indices.contains(wing) ? field.links[army][wing] : 0
        posts[army][wing].link = link
        let apart = link.map { $0 > tuning.cutOff } ?? true
        let (boss, t) = leader(army, wing)
        let who = boss.map { all[$0].name } ?? "The deputy"
        if apart != posts[army][wing].apart, posts[army][wing].banner != nil {
            posts[army][wing].apart = apart
            note(apart ? .cutOff : .inTouch, boss, wing, apart ? "No messenger can reach the \(title(army, wing)) in time" : "Messengers reach the \(title(army, wing)) again", attacker: army == 0)
        }
        guard var m = posts[army][wing].march, let banner = posts[army][wing].banner else {
            posts[army][wing].cohesion = min(1, posts[army][wing].cohesion + dt / (tuning.closeUp * 3))
            return
        }
        defer { if posts[army][wing].march != nil { posts[army][wing].march = m } }
        m.speed = 0
        m.lossRate = 0
        m.tireRate = 0
        switch m.state {
        case .waiting:
            guard time >= m.startAt else { return }
            m.state = .moving
            m.since = time
            note(.marched, boss, wing, "\(who) leads the \(title(army, wing)) out", attacker: army == 0)
        case .asking:
            guard time >= m.until || apart else { return }
            posts[army][wing].march = m
            settle(army, wing, press: t.nerve + 0.3 * t.boldness > 0.75, alone: true)
            m = posts[army][wing].march!
            return
        case .closing:
            m.cohesion = min(1, m.cohesion + dt / tuning.closeUp * (0.3 + 0.3 * t.care + 0.3 * t.mountain))
            posts[army][wing].cohesion = m.cohesion
            m.stretch = 1 + 3 * (1 - m.cohesion)
            guard m.cohesion >= 0.85 || time >= m.until else { return }
            m.state = .moving
            note(.closedUp, boss, wing, "The column of the \(title(army, wing)) has closed up", attacker: army == 0)
        default: break
        }
        while m.leg < m.legs.count {
            let l = m.legs[m.leg], dx = l.to.x - l.from.x, dz = l.to.z - l.from.z
            let along = ((banner.x - l.from.x) * dx + (banner.z - l.from.z) * dz) / max(1, dx * dx + dz * dz)
            guard hypot(l.to.x - banner.x, l.to.z - banner.z) < 7 || along >= 1 && hypot(l.to.x - banner.x, l.to.z - banner.z) < 20 else { break }
            m.leg += 1
        }
        guard m.leg < m.legs.count else {
            let state = m.cohesion > 0.75 ? "in good order" : m.cohesion > 0.5 ? "strung out" : "scattered"
            posts[army][wing].cohesion = m.cohesion
            posts[army][wing].march = nil
            note(.arrived, boss, wing, m.state == .turning ? "\(who) is back where the march began, \(state)" : "\(who) has arrived, \(state)", attacker: army == 0)
            return
        }
        let l = m.legs[m.leg], odd = surprise(l)
        let c = Trail.cost(l, m.column, field.sky, mountain: t.mountain, stride: tuning.stride)
        m.speed = l.length / (c.seconds * odd)
        m.lossRate = c.losses / c.seconds * odd * (m.cohesion < 0.5 ? 1.5 : 1)
        m.tireRate = c.fatigue / c.seconds
        m.losses += m.lossRate * dt
        m.column.fatigue = min(1, m.column.fatigue + m.tireRate * dt)
        m.cohesion = max(0.1, m.cohesion - (1 - c.cohesion) / c.seconds * odd * (1.25 - 0.5 * t.care) * (1 + 0.4 * posts[army][wing].strain) * dt)
        m.stretch = 1 + 3 * (1 - m.cohesion)
        posts[army][wing].cohesion = m.cohesion
        if let boss, l.rough > 0.6, roll() < m.lossRate * 0.5 * dt {
            posts[army][wing].march = m
            harm(boss, 0.15 + 0.35 * roll(), fatal: tuning.fatal)
        }
        guard m.state == .moving else { return }
        if m.cohesion < 0.6, !m.strung {
            m.strung = true
            note(.strungOut, boss, wing, "The \(title(army, wing)) is strung out along the route", attacker: army == 0)
            if t.care + t.mountain > 0.9 {
                m.state = .closing
                m.until = time + tuning.closeUp * 2
                return
            }
        } else if m.cohesion > 0.8 {
            m.strung = false
        }
        guard !m.warned else { return }
        let rest = Trail.forecast(Array(m.legs[m.leg...]), m.column, field.sky, mountain: t.mountain, stride: tuning.stride)
        let scale = tuning.stride / CaptainTuning.night.stride
        let along = min(1, max(0, 1 - hypot(l.to.x - banner.x, l.to.z - banner.z) / l.length))
        let left = max(0, rest.seconds - c.seconds * along) + c.seconds * (odd - 1) * (1 - along)
        let total = time - m.since + left, lost = m.losses + rest.losses * (1 - along / Double(m.legs.count - m.leg)) * odd
        let slack = 1.1 + 0.6 * (1 - t.candour)
        guard total > m.promised.seconds * slack || lost > m.promised.losses * slack + 0.012 else { return }
        m.warned = true
        let minutes = max(1, Int((left * scale / 60).rounded()))
        note(.worse, boss, wing, "\(who): the route is worse than I said. \(minutes) more minutes, \(Int((lost * 100).rounded()))% lost by the end", attacker: army == 0)
        let fear = (rest.risk + m.losses * 5) * (1.4 - 0.8 * t.nerve)
        guard !m.insisted, fear > 0.2 + 0.45 * t.nerve else { return }
        if apart {
            posts[army][wing].march = m
            settle(army, wing, press: t.nerve + 0.3 * t.boldness > 0.75, alone: true)
            m = posts[army][wing].march!
        } else {
            m.state = .asking
            m.until = time + tuning.ask + 2 * (link ?? 0)
            note(.asked, boss, wing, "\(who) halts and asks whether to go on", attacker: army == 0)
        }
    }

    private func survey(_ field: FieldState) {
        tended = [true, false].map { side in all.contains { $0.attacker == side && $0.traits.mending > 0.7 && $0.status == .commanding } }
        for army in 0..<2 {
            for wing in 0..<Captains.wings {
                var mix = [Double](repeating: 0, count: Folk.allCases.count)
                var x = 0.0, z = 0.0, weight = 0.0, morale = 0.0, engaged = false
                for c in field.companies where c.attacker == (army == 0) && c.wing == wing && c.strength > 0 && !c.broken {
                    x += c.x * c.strength
                    z += c.z * c.strength
                    morale += c.morale * c.strength
                    weight += c.strength
                    mix[(c.folk ?? (c.attacker ? .orcs : .men)).rawValue] += c.strength
                    engaged = engaged || c.engaged
                }
                posts[army][wing].engaged = engaged
                guard weight > 0 else { continue }
                let banner = Spot(x / weight, z / weight)
                posts[army][wing].banner = banner
                posts[army][wing].mix = mix.map { $0 / weight }
                posts[army][wing].morale = morale / weight
                let foe = field.companies.filter { $0.attacker != (army == 0) && $0.strength > 0 && !$0.broken }
                    .min { (hypot($0.x - banner.x, $0.z - banner.z), $0.id) < (hypot($1.x - banner.x, $1.z - banner.z), $1.id) }
                let ahead = atan2(-50 - banner.z, -banner.x) + (army == 0 ? 0 : Double.pi)
                posts[army][wing].way = foe.flatMap { hypot($0.x - banner.x, $0.z - banner.z) < 30 ? atan2($0.z - banner.z, $0.x - banner.x) : nil } ?? ahead
            }
        }
        for army in 0..<2 { for wing in 0..<Captains.wings { mingle(army, wing, Double(Captains.beat) / Captains.rate) } }
        workings.removeAll { time >= $0.until }
        weave(field)
        if !placed {
            placed = true
            for i in all.indices where all[i].status == .commanding {
                if let banner = all[i].wing.flatMap({ posts[side(i)][$0].banner }) {
                    all[i].x = banner.x
                    all[i].z = banner.z
                    all[i].heading = posts[side(i)][all[i].wing!].way
                }
            }
        }
        for i in all.indices where all[i].alive {
            var near = 0, shots = 0, close = 12.0
            minds[i].foe = nil
            for c in field.companies where c.attacker != all[i].attacker && c.strength > 0 && !c.broken {
                let d = hypot(c.x - all[i].x, c.z - all[i].z)
                if d < 9, connected(field, all[i].x, all[i].z, c.x, c.z) {
                    near += 1
                    if d < close {
                        close = d
                        minds[i].foe = Spot(c.x, c.z)
                    }
                } else if c.archers, d < 25 {
                    shots += 1
                }
            }
            minds[i].near = near
            minds[i].shots = shots
        }
    }

    private func mingle(_ army: Int, _ wing: Int, _ dt: Double) {
        let p = posts[army][wing]
        let here = Folk.allCases.filter { p.mix[$0.rawValue] > 0.1 }
        let boss = leader(army, wing)
        var worst = 0.0, pair: (Folk, Folk)?
        for (n, f) in here.enumerated() {
            for g in here.dropFirst(n + 1) {
                let rub = friction(f, g) * min(1, 4 * p.mix[f.rawValue] * p.mix[g.rawValue])
                if rub > worst { worst = rub; pair = (f, g) }
                guard p.engaged, p.morale > 0.4 else { continue }
                let a = min(f.rawValue, g.rawValue), b = max(f.rawValue, g.rawValue)
                respect[a][b] = min(1, respect[a][b] + dt / tuning.trustTime)
            }
        }
        if let i = boss.0 {
            for f in here {
                let k = f.rawValue, rub = (0.75 - trust[i][k]) * p.mix[k]
                if rub > worst { worst = rub; pair = (all[i].folk, f) }
                guard p.engaged else { continue }
                let most = min(1, Captains.bonds[i][k] + 0.2)
                trust[i][k] = min(most, max(Captains.bonds[i][k] - 0.15, trust[i][k] + dt / tuning.trustTime * (p.morale > 0.5 ? 0.2 : p.morale < 0.3 ? -0.2 : 0)))
            }
        }
        let goal = min(1, worst * (1.35 - 0.8 * boss.1.tact) * (1.3 - 0.4 * p.morale) * (p.engaged ? 0.75 : 1))
        posts[army][wing].strain += (goal - p.strain) * min(1, dt / tuning.strainTime)
        if !p.sore, posts[army][wing].strain > 0.4, let pair {
            posts[army][wing].sore = true
            note(.quarrel, boss.0, wing, "\(pair.0.name) and \(pair.1.name.lowercased()) are at odds in the \(title(army, wing))", attacker: army == 0)
        } else if p.sore, posts[army][wing].strain < 0.25 {
            posts[army][wing].sore = false
            note(.mended, boss.0, wing, "The \(title(army, wing)) pulls together again", attacker: army == 0)
        }
    }

    private func weave(_ field: FieldState) {
        let i = 2, step = Double(Captains.beat) / Captains.rate
        guard all[i].status == .commanding || all[i].status == .staff else { return }
        minds[i].will = min(1, minds[i].will + step / tuning.will)
        if let coming = field.coming, field.comingIn > 0, time >= minds[i].toldAt {
            let turn = max(abs(coming.rain - field.sky.rain), abs(coming.wind - field.sky.wind))
            if turn > 0.25 {
                minds[i].toldAt = time + max(field.comingIn, tuning.workingWait)
                let minutes = max(1, Int((field.comingIn * tuning.stride / CaptainTuning.night.stride / 60).rounded()))
                note(.foretold, i, all[i].wing, coming.rain + coming.wind > field.sky.rain + field.sky.wind ? "Thule smells a storm, about \(minutes) minutes off" : "Thule says the sky will clear in about \(minutes) minutes")
            }
        }
        guard time >= minds[i].workAt, minds[i].will >= 0.55, all[i].stamina > 0.45, all[i].hp > tuning.unfit + 0.1 else { return }
        let from = Spot(all[i].x, all[i].z), army = side(i)
        if let foe = field.threats.filter({ $0.attacker != all[i].attacker && hypot($0.x - from.x, $0.z - from.z) < 70 })
            .min(by: { hypot($0.x - from.x, $0.z - from.z) < hypot($1.x - from.x, $1.z - from.z) }) {
            work(i, .light, Spot(foe.x, foe.z), 45, "Thule lifts a white light against \(foe.creature.name)")
        } else if let wing = (0..<Captains.wings).filter({ w in
            posts[army][w].engaged && posts[army][w].morale < 0.42 && (posts[army][w].banner.map { hypot($0.x - from.x, $0.z - from.z) < 60 } ?? false)
        }).min(by: { posts[army][$0].morale < posts[army][$1].morale }), let at = posts[army][wing].banner {
            work(i, .courage, at, 25, "Thule speaks, and the \(title(army, wing)) stands straighter")
        }
    }

    private func work(_ i: Int, _ kind: WizardWorking.Kind, _ at: Spot, _ radius: Double, _ text: String) {
        workings.append(WizardWorking(kind: kind, captain: i, x: at.x, z: at.z, radius: radius, from: time, until: time + tuning.working))
        minds[i].will -= 0.5
        minds[i].workAt = time + tuning.workingWait
        all[i].stamina = max(0, all[i].stamina - 0.4)
        all[i].hp = max(0.05, all[i].hp - 0.08)
        minds[i].signalUntil = time + 4
        show(i, 6, again: true)
        note(kind == .light ? .light : .courage, i, all[i].wing, text)
    }

    private func speak(_ i: Int) {
        guard var e = minds[i].errand, hypot(e.at.x - all[i].x, e.at.z - all[i].z) < 6 else { return }
        guard let until = e.talkUntil else {
            e.talkUntil = time + tuning.parley * (1.4 - 0.6 * all[i].traits.tact)
            minds[i].errand = e
            signal(i)
            return
        }
        guard time >= until else { return }
        let skill = min(1, max(0, Captains.voices[i][e.creature.rawValue] * (0.75 + 0.25 * all[i].stamina) + (roll() - 0.5) * 0.2))
        note(.spoke, i, all[i].wing, "\(all[i].name) has spoken with \(e.creature.name)", creature: e.creature, skill: skill)
        minds[i].errand = nil
        minds[i].thinkAt = 0
        if let wing = all[i].wing, posts[side(i)][wing].captain == i {
            all[i].status = .riding
            if posts[side(i)][wing].rule != .faltering { posts[side(i)][wing].rule = .riding }
        } else {
            all[i].status = .staff
        }
    }

    private func think(_ i: Int) {
        let army = side(i)
        let home = Site.zones[all[i].attacker ? 0 : 17].at
        if all[i].status == .envoy, let e = minds[i].errand {
            minds[i].goal = e.at
            minds[i].hurry = true
            return
        }
        guard all[i].status != .wounded, let wing = all[i].wing else {
            minds[i].goal = home
            minds[i].hurry = all[i].status == .wounded
            return
        }
        let p = posts[army][wing]
        let need = all[i].traits.front + (1 - p.morale) * 0.5 * all[i].traits.steadiness + 0.2 * p.press
        let forward = all[i].status == .commanding && p.engaged && all[i].hp > tuning.unfit + 0.05 && all[i].stamina > 0.25
            && need > (all[i].leading ? 0.48 : 0.56)
        if forward != all[i].leading {
            all[i].leading = forward
            note(forward ? .wentForward : .steppedBack, i, wing,
                 forward ? "\(all[i].name) goes to the front of the \(title(army, wing))" : "\(all[i].name) steps back to the banner")
        }
        guard let banner = p.banner else {
            minds[i].goal = home
            return
        }
        let offset = forward ? 3.5 : -(4 + 7 * (1 - all[i].traits.front))
        let sway = (roll() - 0.5) * 3
        minds[i].goal = Spot(banner.x + cos(p.way) * offset - sin(p.way) * sway, banner.z + sin(p.way) * offset + cos(p.way) * sway)
        if let goal = minds[i].goal, !Trail.clear(goal, banner, gates: [], breaches: []) { minds[i].goal = banner }
        minds[i].hurry = all[i].status == .riding || hypot(banner.x - all[i].x, banner.z - all[i].z) > 16
    }

    private func endure(_ i: Int) {
        let army = side(i)
        if all[i].status == .envoy { speak(i) }
        if all[i].status == .riding, let wing = all[i].wing, let banner = posts[army][wing].banner, hypot(banner.x - all[i].x, banner.z - all[i].z) < 16 {
            all[i].status = .commanding
            posts[army][wing].rule = .captain
            signal(i)
            note(.tookCommand, i, wing, "\(all[i].name) takes command of the \(title(army, wing))")
        }
        let quiet = minds[i].near == 0 && duel?.pair.contains(i) != true
        let step = 1 / Captains.rate
        all[i].stamina = min(1, max(0, all[i].stamina + (quiet ? tuning.rest : -tuning.tire * (all[i].leading ? 1 : 0.4)) * step))
        if quiet {
            all[i].hp = min(1, all[i].hp + tuning.recover * (tended[army] ? 1.25 : 1) * (all[i].status == .wounded ? 1 : 0.4) * step)
        }
        if all[i].status == .wounded, all[i].hp >= tuning.ready {
            if let wing = all[i].wing, posts[army][wing].captain == i {
                all[i].status = .riding
                posts[army][wing].rule = .riding
                note(.returned, i, wing, "\(all[i].name) is fit again and returns to the \(title(army, wing))")
            } else {
                all[i].status = .staff
                note(.returned, i, nil, "\(all[i].name) is fit again")
            }
            minds[i].thinkAt = 0
        }
        let place = all[i].leading ? 1 : tuning.rearHazard
        let danger = (tuning.hazard * Double(min(3, minds[i].near)) * place + tuning.arrowHazard * Double(min(3, minds[i].shots))) * all[i].traits.armor
        if danger > 0, roll() < danger * step { harm(i, 0.22 + 0.4 * roll(), fatal: tuning.fatal) }
    }

    private func harm(_ i: Int, _ amount: Double, fatal: Double) {
        guard all[i].alive else { return }
        all[i].hp = max(0, all[i].hp - amount)
        let dead = all[i].hp <= 0 || roll() < fatal
        if !dead, all[i].hp >= tuning.unfit || all[i].status == .wounded {
            minds[i].staggerUntil = time + 1.2
            show(i, 4, again: true)
            return
        }
        if duel?.pair.contains(i) == true { part(nil) }
        let wing = all[i].wing, army = side(i)
        let ruled = wing.map { posts[army][$0].rule == .captain || posts[army][$0].rule == .riding } ?? false
        all[i].leading = false
        minds[i].thinkAt = 0
        if dead {
            all[i].hp = 0
            all[i].status = .dead
            show(i, 5)
            note(.killed, i, wing, "\(all[i].name) is killed")
        } else {
            all[i].status = .wounded
            minds[i].errand = nil
            minds[i].staggerUntil = time + 2
            show(i, 4, again: true)
            note(.wounded, i, wing, "\(all[i].name) is wounded and carried from the line")
        }
        guard let wing else { return }
        if dead {
            posts[army][wing].captain = nil
            all[i].wing = nil
        }
        guard ruled || dead else { return }
        posts[army][wing].shock = tuning.shock[dead ? 1 : 0]
        posts[army][wing].shockUntil = time + tuning.grief
        guard ruled else { return }
        posts[army][wing].rule = .faltering
        posts[army][wing].until = time + tuning.falter[dead ? 1 : 0]
        note(.faltering, nil, wing, "The \(title(army, wing)) is without its captain", attacker: army == 0)
    }

    private func challenge(_ field: FieldState) {
        guard duel == nil, all[0].leading || all[3].leading, all[4].leading || all[7].leading else { return }
        for d in 0..<4 where willing(d) {
            for a in 4..<8 where willing(a) && hypot(all[a].x - all[d].x, all[a].z - all[d].z) < 12
                && connected(field, all[a].x, all[a].z, all[d].x, all[d].z) {
                guard roll() < tuning.duelChance / Captains.rate else { continue }
                duel = Duel(pair: [d, a], began: time, bout: time + tuning.bout, next: [time + 1 + roll() * 2, time + 1 + roll() * 2])
                all[d].duel = a
                all[a].duel = d
                note(.crossed, a, all[a].wing, "\(all[a].name) and \(all[d].name) meet in the press", other: d)
                return
            }
        }
    }

    private func willing(_ i: Int) -> Bool {
        all[i].traits.duels && all[i].leading && all[i].status == .commanding && all[i].hp > 0.7 && time >= minds[i].duelAfter
    }

    private func part(_ loser: Int?) {
        guard let d = duel else { return }
        duel = nil
        for i in d.pair {
            all[i].duel = nil
            all[i].leading = false
            minds[i].duelAfter = time + tuning.duelRest
            minds[i].thinkAt = 0
        }
        note(.parted, d.pair[1], all[d.pair[1]].wing,
             loser.map { "\(all[$0].name) gives ground and is pulled clear" } ?? "\(all[d.pair[1]].name) and \(all[d.pair[0]].name) are driven apart", other: d.pair[0])
    }

    private func fence(_ field: FieldState) {
        guard var d = duel else { return }
        if time - d.began > tuning.duelLimit { return part(nil) }
        if time >= d.bout {
            d.lull = time + tuning.lull * (0.7 + 0.6 * roll())
            d.bout = d.lull + tuning.bout * (0.7 + 0.6 * roll())
            d.lands = [nil, nil]
        }
        let resting = time < d.lull
        var loser: Int?
        for k in 0..<2 {
            let i = d.pair[k], j = d.pair[1 - k]
            let gap = hypot(all[j].x - all[i].x, all[j].z - all[i].z), want = resting ? 5.5 : 2.8
            let still = time < minds[i].staggerUntil || d.lands[k] != nil
            glide(i, still || abs(gap - want) < 0.3 ? 0 : min(1.3, max(-1.0, (gap - want) * 1.4)), atan2(all[j].z - all[i].z, all[j].x - all[i].x), field)
            if let at = d.lands[k] {
                guard time >= at else { continue }
                d.lands[k] = nil
                let edge = all[i].traits.skill / (all[i].traits.skill + all[j].traits.skill)
                if gap < 3.6, roll() < 0.24 * edge * (0.6 + 0.4 * all[i].stamina) * (1.3 - 0.3 * all[j].stamina) {
                    d.hits[1 - k] += 1
                    minds[j].staggerUntil = time + 0.8
                    d.lands[1 - k] = nil
                    show(j, 4, again: true)
                    if d.hits[1 - k] >= 3 { loser = j }
                }
                continue
            }
            if time < minds[i].staggerUntil { continue }
            if abs(minds[i].speed) > 0.25 { show(i, 1) } else if all[i].acting == 1 || resting { show(i, 0) }
            if !resting, gap < 3.4, time >= d.next[k] {
                d.lands[k] = time + 0.8
                d.next[k] = time + 2.2 + 1.2 * roll()
                show(i, 2, again: true)
            }
        }
        duel = d
        if let loser {
            part(loser)
            harm(loser, 0.42 + 0.15 * roll(), fatal: tuning.duelFatal)
        }
    }

    private func act(_ i: Int, _ field: FieldState) {
        if time < minds[i].staggerUntil || time < minds[i].signalUntil { return glide(i, 0, nil, field) }
        if all[i].leading, let foe = minds[i].foe, minds[i].near > 0 {
            if time >= minds[i].strikeAt {
                minds[i].strikeAt = time + 3 + 4 * roll()
                show(i, 2, again: true)
            }
            if all[i].acting == 2, time < all[i].actedAt + 1.4 { return glide(i, 0, atan2(foe.z - all[i].z, foe.x - all[i].x), field) }
        }
        let here = Spot(all[i].x, all[i].z)
        while let next = minds[i].path.first, minds[i].path.count > 1, hypot(next.x - here.x, next.z - here.z) < 0.35 { minds[i].path.removeFirst() }
        guard let next = minds[i].path.first else {
            glide(i, 0, nil, field)
            return show(i, abs(minds[i].speed) > 0.2 ? 1 : 0)
        }
        let dx = next.x - here.x, dz = next.z - here.z, far = hypot(dx, dz)
        guard minds[i].path.count > 1 || far > (all[i].acting == 1 ? 0.4 : 1.6) else {
            let watch = all[i].status == .commanding ? all[i].wing.map { posts[side(i)][$0].way } : nil
            glide(i, 0, watch, field)
            return show(i, abs(minds[i].speed) > 0.2 ? 1 : 0)
        }
        var pass = 0.0
        if minds[i].path.count > 1 {
            let after = minds[i].path[1], bend = Captains.wrap(atan2(after.z - next.z, after.x - next.x) - atan2(dz, dx))
            pass = 0.7 + 2.5 * max(0, cos(bend) - 0.5) * 2
        }
        let off = Captains.wrap(atan2(dz, dx) - all[i].heading)
        var want = (minds[i].hurry ? tuning.hurry : tuning.walk) * (all[i].status == .wounded ? 0.5 : 1) * minds[i].slope * (0.85 + 0.15 * all[i].stamina)
        want = min(want, (pass * pass + 1.8 * max(0, far - 0.3)).squareRoot() + 0.1)
        if abs(off) > 0.4 { want = min(want, far) }
        glide(i, want, atan2(dz, dx), field)
        show(i, abs(minds[i].speed) > 0.2 || all[i].acting == 1 ? 1 : 0)
    }

    private static func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }

    private func glide(_ i: Int, _ want: Double, _ face: Double?, _ field: FieldState) {
        if want == 0, minds[i].speed == 0, abs(minds[i].spin) < 0.001, face.map({ abs(Captains.wrap($0 - all[i].heading)) < 0.01 }) ?? true { return }
        let dt = 1 / Captains.rate, load = 1.15 - 0.3 * all[i].traits.armor * (all[i].traits.armor < 0.9 ? 1.2 : 0.5)
        let off = face.map { Captains.wrap($0 - all[i].heading) } ?? 0
        let limit = max(1.1, tuning.turn - 0.6 * abs(minds[i].speed))
        let spin = min(limit, max(-limit, off * 5))
        minds[i].spin += min(tuning.spin * dt, max(-tuning.spin * dt, spin - minds[i].spin))
        all[i].heading = Captains.wrap(all[i].heading + minds[i].spin * dt)
        let aim = want * max(0, cos(off))
        let push = min(tuning.push * load, max(-tuning.brake, (aim - minds[i].speed) * 5))
        minds[i].push += min(tuning.jerk * dt, max(-tuning.jerk * dt, push - minds[i].push))
        minds[i].speed += minds[i].push * dt
        if want == 0, abs(minds[i].speed) < 0.02, abs(minds[i].push) < 0.3 {
            minds[i].speed = 0
            minds[i].push = 0
            return
        }
        let from = Spot(all[i].x, all[i].z)
        let to = Spot(from.x + cos(all[i].heading) * minds[i].speed * dt, from.z + sin(all[i].heading) * minds[i].speed * dt)
        guard Trail.clear(from, to, gates: field.open[side(i)], breaches: field.breaches) else {
            minds[i].speed = 0
            minds[i].push = 0
            return
        }
        all[i].x = to.x
        all[i].z = to.z
    }

    func speed(_ captain: Int) -> Double { all.indices.contains(captain) ? minds[captain].speed : 0 }

    private func connected(_ field: FieldState, _ ax: Double, _ az: Double, _ bx: Double, _ bz: Double) -> Bool {
        Trail.clear(Spot(ax, az), Spot(bx, bz), gates: field.open[0].union(field.open[1]), breaches: field.breaches)
    }

    private func plan(_ i: Int, _ field: FieldState) {
        guard let goal = minds[i].goal else { return minds[i].path = [] }
        let from = Spot(all[i].x, all[i].z)
        let gates = field.open[side(i)]
        if hypot(goal.x - from.x, goal.z - from.z) < 25, Trail.clear(from, goal, gates: gates, breaches: field.breaches) {
            minds[i].path = [goal]
        } else if let legs = Trail.route(from: from, to: goal, gates: gates, breaches: field.breaches) {
            minds[i].path = legs.map(\.to).filter { hypot($0.x - from.x, $0.z - from.z) > 0.35 }
        } else if all[i].status == .wounded, let wing = all[i].wing, let banner = posts[side(i)][wing].banner {
            let away = Spot(banner.x - cos(posts[side(i)][wing].way) * 24, banner.z - sin(posts[side(i)][wing].way) * 24)
            minds[i].path = Trail.clear(from, away, gates: gates, breaches: field.breaches) ? [away] : []
        } else {
            minds[i].path = []
        }
        if let next = minds[i].path.first {
            let d = max(1, hypot(next.x - from.x, next.z - from.z)), reach = min(d, 6)
            let rise = abs(Site.height(from.x + (next.x - from.x) / d * reach, from.z + (next.z - from.z) / d * reach) - Site.height(from.x, from.z)) / reach
            minds[i].slope = max(0.4, 1 - rise)
        }
    }

    private static let words: [[String]] = [
        ["Tracks and torches ahead. They have found us.", "Enemy at the third marker. Counted twice.", "Company is coming. More than one lantern's worth.", "They're here. Good. My feet were cold.",
         "Meat on the wall. Less than I was told.", "My big ones smell them. They are close.", "Noses up. Lots of boots, trust me.", "They are on our grass again.", "Enemy in sight."],
        ["We hold. The ground suits us.", "The line stands. Arrows enough.", "They hold, and someone is singing badly.", "Wall's where I left it.",
         "We hold. It is dull work.", "All calm here. The trolls are fed.", "Still here. Props are sound.", "We have the slope. It is ours to keep.", "We are holding."],
        ["They're pressing hard. I can bend, not for long.", "Too close for bows. We need foot in front.", "Hearts are heavy here. Come soon.", "Heavy on the shields. Send someone with a back.",
         "Now they fight. Finally.", "Too much iron for one hide. We are hurting.", "Tight in here. Tighter than I like.", "They come thick. My people don't die for ground they can walk round.", "We are hard pressed."],
        ["They are slipping past me. I need help now.", "The line is gone on the left. We are leaving it.", "They are breaking, and I can't scold them back.", "Shields are down. Get here.",
         "Some ran. I know their names.", "The trolls won't stand. I won't make them.", "Out, out, everyone out. Explain later.", "The clans are walking. Talk fast.", "Companies are breaking."],
        ["Done. The way behind us is clear too.", "Done. Eleven arrows missed.", "Finished, and nobody was foolish.", "Done, and done square.",
         "It is taken. Point at another.", "Hauled and set. They want their rest.", "Finished before you asked, nearly.", "Done. Remember who did it.", "Order carried out."],
        ["Closed ahead. I'll look for a goat's way.", "No line through. I will not guess at one.", "Shut, and older than it looks. Try elsewhere.", "Blocked. Give me an hour and wedges.",
         "Blocked. Bring me something heavy.", "Too narrow for shoulders like theirs.", "Can't go through. Might go under.", "No path here. Ask me next time.", "The way is blocked."],
        ["They are walking asleep. Turn them out.", "Hands are shaking on the string. Relieve us.", "They have given what they had. Let them sit.", "Arms are gone. Legs will do another hour.",
         "They are tired. So is the wall.", "The trolls are down on their knuckles. Rest them.", "We're wrung out. No tricks left till supper.", "My people have done their share tonight.", "The companies are exhausted."],
        ["There's a gap in the wall. I see firelight through it.", "The wall is open, nine paces wide.", "The wall has given way. Mind the dust, and hurry.", "Breach. That was good stone. We'll stand in it.",
         "The wall is open. Everyone, with me.", "It's down. Clear the stones and they can pull through.", "Told you that corner was rotten. It's open.", "There is a hole in their wall. About time.", "The wall is breached."]
    ]
}
