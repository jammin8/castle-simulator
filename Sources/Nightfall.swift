import Foundation

struct Nightfall: Codable, Equatable {
    typealias Spot = Site.Spot

    enum Leaning: String, Codable, CaseIterable {
        case open, strike, wear, shut, everywhere, inner, sortie
        static func choices(attacker: Bool) -> [Leaning] { attacker ? [.open, .strike, .wear, .shut] : [.open, .everywhere, .inner, .sortie] }
    }

    enum Plan: String, Codable, CaseIterable { case crown, threeGates, shoulder, highRoad, gully, ring, stones, double }
    enum Opening: String, Codable, CaseIterable { case quiet, race, raid, sortie, pickets, probe }
    enum Turning: String, Codable, CaseIterable { case reserves, relief, sally, ridge, gullyParty, wood, wings, weather }
    enum Arc: String, Codable, CaseIterable { case showers, dry, early, late, twice, mist }
    enum Ending: String, Codable, CaseIterable { case keepTaken, dawn, hostBroken, garrisonBroken, hostWithdrew, garrisonLeft }

    enum Ember: String, Codable, CaseIterable { case ford, goblins, hungry, marched, clans, quarry, quarrel, sappers, ladders, road }
    enum Tide: String, Codable, CaseIterable { case toll, masons, relief, barn, dwarves, weary, elves, eagles, burnt, pickets }

    struct Beat: Codable, Equatable { var start, build, hold, ease, power: Double }

    struct Sky: Codable, Equatable {
        var seed: UInt64
        var arc: Arc
        var beats: [Beat]
        var storm: [Double]
        var moon: Double
        var rises: Double
        var sets: Double
    }

    struct Wild: Codable, Equatable {
        var seed: UInt64
        var roster: [Beasts.Entry]
        var emberAnger: Double
        var tideFavour: Double
    }

    struct Keeper: Codable, Equatable { var building: Int; var attacker: Bool; var company: Int }

    struct Masonry: Codable, Equatable {
        var weak: [Int: Double] = [:]
        var mended: [Int: Double] = [:]
        var braced: [Int: Double] = [:]
    }

    struct Record: Codable, Equatable {
        var seed: UInt64
        var side: Site.Side
        var contact: Int
        var place: Int
        var opening: Opening
        var plan: Plan
        var turning: Turning
        var ember: Ember
        var tide: Tide
        var arc: Arc
        var ending: Ending?
    }

    var seed: UInt64
    var attacker: Bool
    var difficulty: Int
    var leaning: Leaning
    var start: Siege.Start
    var sky: Sky
    var wild: Wild
    var keepers: [Keeper]
    var masonry: Masonry
    var record: Record
    var sentence: String
    var signs: [Double]
    var chance: Double
}

extension Nightfall {
    struct History: Codable, Equatable {
        static let version = 1
        static let limit = 6
        var version = History.version
        var nights: [Record] = []

        init(_ nights: [Record] = []) { self.nights = Array(nights.suffix(History.limit)) }

        private enum Key: String, CodingKey { case version, nights }
        private struct Loose: Decodable {
            var record: Record?
            init(from decoder: Decoder) throws { record = try? Record(from: decoder) }
        }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            guard try box.decode(Int.self, forKey: .version) == History.version else { return }
            let loose = try box.decode([Loose].self, forKey: .nights)
            nights = Array(loose.compactMap(\.record).filter(\.sound).suffix(History.limit))
        }

        static func load(_ file: URL) -> History {
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 200_000, let data = try? Data(contentsOf: file) else { return History() }
            return (try? JSONDecoder().decode(History.self, from: data)) ?? History()
        }

        func save(_ file: URL) throws {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            try encoder.encode(self).write(to: file, options: .atomic)
        }

        mutating func begin(_ night: Nightfall) {
            nights.removeAll { $0.seed == night.record.seed && $0.ending == nil }
            nights = Array((nights + [night.record]).suffix(History.limit))
        }

        mutating func end(_ seed: UInt64, _ ending: Siege.Ending) {
            guard let i = nights.lastIndex(where: { $0.seed == seed }) else { return }
            nights[i].ending = switch ending {
            case .keepTaken: .keepTaken
            case .dawn: .dawn
            case .destroyed(let host): host ? .hostBroken : .garrisonBroken
            case .withdrawn(let host): host ? .hostWithdrew : .garrisonLeft
            }
        }
    }

    static func night(seed: UInt64, attacker: Bool, difficulty: Int = 1, leaning: Leaning = .open, history: History = History()) -> Nightfall {
        let choice = Leaning.choices(attacker: attacker).contains(leaning) ? leaning : .open
        let level = min(2, max(0, difficulty))
        var best: (night: Nightfall, worth: Double)?
        for k in 0..<tries {
            let one = draft(seed, UInt64(k), attacker, level, choice)
            let off = abs(logit(one.chance) - logit(goal(attacker, level)))
            let worth = -repeats(one.record, history) - 6 * max(0, off - 0.08) - (one.faults().isEmpty ? 0 : 1000) - Double(k) * 0.01
            if worth > best?.worth ?? -.infinity { best = (one, worth) }
        }
        return best!.night
    }

    static let tries = 24

    static func repeats(_ r: Record, _ history: History) -> Double {
        var sum = 0.0, weight = 1.0
        for old in history.nights.reversed() {
            var same = 0.0
            if r.side == old.side { same += 3 }
            if abs(r.contact - old.contact) < 90 { same += 2 }
            if r.place == old.place { same += 1.5 }
            if r.turning == old.turning { same += 2.5 }
            if r.plan == old.plan { same += 2 }
            if r.opening == old.opening { same += 1 }
            if r.ember == old.ember { same += 2 }
            if r.tide == old.tide { same += 2 }
            if r.arc == old.arc { same += 1 }
            if let ending = old.ending, r.plan.bent == ending { same += 1.5 }
            sum += same * weight
            weight *= 0.6
        }
        return sum
    }
}

extension Nightfall.Record {
    var sound: Bool { (0...3000).contains(contact) && Site.zones.indices.contains(place) }
}

extension Nightfall.Plan {
    var bent: Nightfall.Ending {
        switch self {
        case .crown, .threeGates: .hostBroken
        case .shoulder, .highRoad, .double: .keepTaken
        case .gully, .ring, .stones: .dawn
        }
    }
    var axes: [Int] {
        switch self {
        case .crown: [1, 1, 0, 3]
        case .threeGates: [1, 0, 2, 5]
        case .shoulder: [3, 1, 3, 3]
        case .highRoad: [4, 1, 3, 4]
        case .gully: [5, 2, 5, 5]
        case .ring: [1, 5, 3, 4]
        case .stones: [2, 1, 0, 4]
        case .double: [0, 5, 5, 3]
        }
    }
    var spare: [Int] {
        switch self {
        case .crown: [0, 2, 3, 4]
        case .threeGates: [2, 1, 5, 4]
        case .shoulder: [4, 0, 4, 5]
        case .highRoad: [3, 2, 0, 5]
        case .gully: [4, 1, 2, 3]
        case .ring: [0, 2, 0, 3]
        case .stones: [1, 0, 3, 3]
        case .double: [3, 2, 1, 4]
        }
    }
}

extension Nightfall {
    static let beats: [Arc: [[Double]]] = [
        .showers: [[0.075, 0.055, 0.035, 0.055, 0.56], [0.27, 0.075, 0.06, 0.065, 0.72], [0.505, 0.08, 0.11, 0.07, 0.8], [0.805, 0.04, 0.03, 0.05, 0.55]],
        .dry: [[0.12, 0.08, 0.05, 0.08, 0.2], [0.42, 0.08, 0.06, 0.1, 0.26], [0.72, 0.08, 0.05, 0.08, 0.18]],
        .early: [[0.02, 0.06, 0.14, 0.12, 0.94], [0.48, 0.07, 0.04, 0.07, 0.3]],
        .late: [[0.2, 0.08, 0.04, 0.08, 0.24], [0.6, 0.1, 0.16, 0.08, 0.96]],
        .twice: [[0.12, 0.07, 0.08, 0.08, 0.85], [0.64, 0.07, 0.1, 0.08, 0.9]],
        .mist: [[0.05, 0.1, 0.1, 0.1, 0.34], [0.5, 0.1, 0.1, 0.15, 0.36]],
    ]

    static func storm(_ beats: [Beat], _ at: Double) -> Double {
        func ease(_ a: Double, _ b: Double) -> Double { let t = min(1, max(0, (at - a) / (b - a))); return t * t * (3 - 2 * t) }
        return beats.map { $0.power * ease($0.start, $0.start + $0.build) * (1 - ease($0.start + $0.build + $0.hold, $0.start + $0.build + $0.hold + $0.ease)) }.max() ?? 0
    }

    static func stand(_ at: Spot, _ host: Bool) -> Spot? {
        func fits(_ p: Spot) -> Bool {
            p.x > Site.west + 3 && p.x < Site.east - 3 && p.z > Site.north + 3 && p.z < Site.south - 3 && (Siege.ring(p) == 0) == host
                && Siege.Ground.map.code[Siege.Ground.cell(p.x, p.z)] == 0
        }
        if fits(at) { return at }
        for r in stride(from: 2.0, through: 16, by: 2) {
            for k in 0..<12 {
                let a = Double(k) * .pi / 6, p = Spot(at.x + sin(a) * r, at.z + cos(a) * r)
                if fits(p) { return p }
            }
        }
        return nil
    }

    static func main(_ axes: [Int]) -> Site.Side {
        var weight: [Site.Side: Double] = [:]
        for (w, a) in axes.enumerated() { weight[Siege.axes[a].side, default: 0] += [1.35, 1.1, 0.9, 0.8][w] }
        return Site.Side.allCases.max { (weight[$0] ?? 0) < (weight[$1] ?? 0) }!
    }

    static func goal(_ attacker: Bool, _ level: Int) -> Double {
        let player = [0.6, 0.5, 0.42][level]
        return attacker ? player : 1 - player
    }

    static func logit(_ p: Double) -> Double { log(p / (1 - p)) }
    static func chance(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
}

extension Nightfall {
    static let names = ["fixed", "hostReserve", "wardReserve", "hostLater", "wardLater", "hostArrows", "hostStones", "ladders", "wardArrows", "wardStones", "wardTimber", "hostHeart", "wardHeart",
                        "braces", "weak", "mended", "late", "wardOut", "hostOut", "west", "north", "east", "moon", "storm", "climbers", "elders"]
    static let weights = [Double](repeating: 0, count: names.count)

    fileprivate struct Levers {
        var hostReserve = 0, wardReserve = 0
        var hostLater = 0.0, wardLater = 0.0
        var hostArrows = 1.0, hostStones = 1.0, hostTimber = 1.0, ladders = 7
        var wardArrows = 1.0, wardStones = 1.0, wardTimber = 1.0
        var hostHeart = 0.8, wardHeart = 0.8
        var masonry = Masonry()
        var late: [Int: Double] = [:]
        var from = Spot(0, 88)
        var peoples: [Int: Siege.People] = [:]
        var tempers: [Int: Siege.Temper] = [:]
        var keepers: [Keeper] = []
        var triggers: [[Siege.Trigger]] = [[], []]
        var wardOut = 0.0, hostOut = 0.0
        var felled = 0.0
    }

    private static func pick<T>(_ list: [(T, Double)], _ dice: inout Siege.Dice) -> T {
        var left = dice.next() * list.reduce(0) { $0 + $1.1 }
        for (item, weight) in list { left -= weight; if left < 0 { return item } }
        return list.last!.0
    }

    private static func errand(_ l: inout Levers, _ host: Bool, _ ids: [Int], _ task: Siege.Task, _ at: Double, _ span: Double) {
        l.triggers[host ? 0 : 1].append(Siege.Trigger(condition: .time(at.rounded()), orders: [.companies(ids, task)]))
        l.triggers[host ? 0 : 1].append(Siege.Trigger(condition: .time((at + span).rounded()), orders: [.release(ids)]))
        let cost = Double(ids.count) * span / 600
        if host { l.hostOut += cost } else { l.wardOut += cost }
    }

    fileprivate static func draft(_ seed: UInt64, _ take: UInt64, _ attacker: Bool, _ level: Int, _ leaning: Leaning) -> Nightfall {
        var dice = Siege.Dice(seed: seed, stream: 0x9100 &+ take)
        func near(_ middle: Double, _ spread: Double) -> Double { middle + (dice.next() - 0.5) * 2 * spread }
        let ember = pick(Ember.allCases.map { ($0, 1.0) }, &dice)
        let tide = pick(Tide.allCases.filter { !($0 == .pickets && ember == .clans) }.map { ($0, 1.0) }, &dice)
        let arc = pick(Arc.allCases.filter { ember != .ford || $0 != .dry }.map { ($0, ember == .ford && $0 == .early ? 2.5 : 1.0) }, &dice)
        let host = attacker ? leaning : pick([(Leaning.open, 2), (.strike, 1), (.wear, 1), (.shut, 1)], &dice)
        let ward = attacker ? pick([(Leaning.open, 2), (.everywhere, 1), (.inner, 1), (.sortie, 1)], &dice) : leaning
        let liking: [Leaning: [Plan: Double]] = [.strike: [.crown: 3, .threeGates: 3, .double: 2], .wear: [.stones: 5, .ring: 1.5], .shut: [.ring: 5, .highRoad: 2]]
        let plan = pick(Plan.allCases.filter { p in
            if ember == .ford || arc == .early || arc == .twice, p == .gully { return false }
            if ember == .goblins, p == .crown { return false }
            if ember == .quarry { return [.stones, .threeGates, .crown, .double].contains(p) }
            if ember == .clans { return [.shoulder, .highRoad, .ring].contains(p) }
            return true
        }.map { ($0, liking[host]?[$0] ?? 1) }, &dice)
        let axes = plan.axes, siegeSeed = seed &* 0x9E37_79B9_7F4A_7C15 ^ take &* 0xD1B5_4A32_D192_ED03
        let side = main(axes)
        var l = Levers()
        for r in Siege.roster {
            l.tempers[r.id] = Siege.Temper(boldness: near(r.boldness, 0.16), steadiness: near(r.steadiness, 0.1), initiative: near(r.initiative, 0.14))
        }
        func temper(_ id: Int, _ bold: Double, _ start: Double = 0) { l.tempers[id]!.boldness += bold; l.tempers[id]!.initiative += start }
        for i in [2, 0, 4, 7, 9, 11, 12] where dice.next() < 0.3 { l.masonry.mended[i] = near(0.25, 0.1) }

        var order = [0, 1, 2, 3]
        for i in (1..<4).reversed() { order.swapAt(i, min(i, Int(dice.next() * Double(i + 1)))) }
        if ember == .ford || ember == .road { order.removeAll { $0 == 1 }; order.append(1) }
        if ember == .clans { order.removeAll { $0 == 3 }; order.insert(3, at: 0) }
        let lead = ember == .marched ? near(25, 20) : near(170, 160), step = near(75, 45)
        for (k, w) in order.enumerated() where !(ember == .clans && w == 3) {
            for i in 0..<3 { l.late[w * 3 + i] = lead + step * Double(k) + Double(i) * 6 }
        }
        switch ember {
        case .ford: for i in 3...5 { l.late[i] = near(640, 150) }; l.from = Spot(74, 40); l.hostStones += 0.3; l.hostReserve += 1; l.hostHeart += 0.04
        case .goblins: for i in [0, 2, 3, 9, 11] { l.peoples[i] = .goblins }; l.ladders = 3; l.hostReserve += 2; temper(4, -0.25)
        case .hungry: l.hostHeart -= 0.1; l.hostLater -= 150; l.hostArrows -= 0.15; temper(4, 0.1); temper(7, 0.15)
        case .marched: l.hostHeart -= 0.08; l.wardTimber -= 0.35; l.wardLater += 90
        case .clans: l.hostReserve -= 1; temper(7, 0.15, 0.05); l.hostHeart += 0.05
        case .quarry: l.hostStones += 0.6; l.hostReserve -= 1; l.ladders = 5; l.hostLater += 60
        case .quarrel: temper(4, 0.2, -0.1); temper(5, -0.2, -0.1); l.hostReserve += 2; l.hostHeart -= 0.05
        case .sappers: l.hostTimber += 0.6; l.hostArrows -= 0.35; l.ladders = 6; l.felled = 0.16; temper(6, 0.1, 0.05)
        case .ladders: l.ladders = 13; l.hostStones -= 0.4; l.felled = 0.2; temper(4, 0.1)
        case .road: for i in [2, 3, 4, 5, 11] { l.late[i] = near(800, 140) }; l.from = Spot(0, 90); l.hostReserve += 3; l.hostLater += 60
        }
        switch tide {
        case .toll: l.keepers.append(Keeper(building: 6, attacker: false, company: 19)); l.wardArrows -= 0.3
        case .masons:
            let weak = side == .west ? [2, 3] : side == .east ? [11, 12] : side == .north ? [6, 8] : [0, 1]
            for (k, s) in weak.enumerated() { l.masonry.weak[s] = near(k == 0 ? 0.66 : 0.8, 0.05); l.masonry.mended[s] = nil }
            for s in 0..<13 where l.masonry.weak[s] == nil && Site.walls[Siege.sections[s].wall].side != side { l.masonry.mended[s] = near(0.35, 0.1) }
            l.wardTimber -= 0.3
        case .relief: l.wardReserve += 3; l.wardLater += 210; l.wardHeart -= 0.04
        case .barn: l.keepers.append(Keeper(building: 0, attacker: false, company: 13)); l.wardArrows += 0.25
        case .dwarves: l.peoples[12] = .dwarves; l.peoples[18] = .dwarves; l.wardTimber += 0.3; l.wardArrows -= 0.25; for g in 0..<3 { l.masonry.braced[g] = near(0.3, 0.1) }
        case .weary: l.wardHeart -= 0.1; l.wardTimber += 0.4; l.masonry.braced[1] = near(0.5, 0.1); l.masonry.braced[4] = near(0.4, 0.1)
        case .elves: l.peoples[13] = .elves; l.peoples[19] = .elves; l.peoples[22] = .elves; l.wardArrows += 0.35; l.wardReserve -= 2
        case .eagles: l.wardStones -= 0.3; l.wardHeart += 0.04
        case .burnt: l.wardStones -= 0.45; l.wardArrows -= 0.1; l.wardHeart += 0.09
        case .pickets: l.keepers.append(Keeper(building: 5, attacker: false, company: 13)); temper(0, 0.15, 0.1); l.wardReserve += 1
        }
        switch host {
        case .strike: l.hostLater -= 90; l.hostStones -= 0.15; temper(4, 0.1)
        case .wear: l.hostLater += 90; l.hostStones += 0.2; temper(4, -0.12)
        case .shut: l.hostHeart += 0.02; temper(4, -0.05)
        default: break
        }
        switch ward {
        case .inner: l.masonry.braced[8] = 0.5; l.masonry.braced[9] = 0.5
        case .sortie: temper(0, 0.15); temper(3, 0.15)
        default: break
        }

        let sky = Sky(seed: seed ^ 0x5AFE &+ take, arc: arc, beats: beats[arc]!.map { b in
            Beat(start: near(b[0], 0.018), build: near(b[1], 0.01), hold: near(b[2], 0.012), ease: near(b[3], 0.01), power: min(1, max(0, near(b[4], 0.05))))
        }, storm: [], moon: near(0.5, 0.5), rises: 0, sets: 1)
        var heaven = sky
        heaven.storm = (0..<5).map { w in (0..<5).map { storm(sky.beats, (Double(w) + 0.1 + Double($0) * 0.2) / 5) }.max()! }
        if dice.next() < 0.5 { heaven.rises = near(0.3, 0.2) } else { heaven.sets = near(0.65, 0.2) }

        let guests = l.keepers.filter { !$0.attacker }
        let nearby: [Site.Side: [(Int, Double)]] = [.south: [(0, 1), (1, 1), (2, 1), (3, 1)], .west: [(1, 1), (4, 0.6)], .north: [(6, 1)], .east: [(0, 1), (2, 1), (3, 1)]]
        let goals = nearby[Siege.axes[axes[3]].side]!.filter { b in !guests.contains { $0.building == b.0 } }
        let opening = pick(Opening.allCases.filter { ($0 != .pickets || !guests.isEmpty) && ($0 != .race || !goals.isEmpty) }.map { ($0, $0 == .pickets ? 3 : $0 == .sortie && ward == .sortie ? 4 : $0 == .raid && moonless(heaven) ? 2 : 1.0) }, &dice)
        var contact = 0.0, place = 2
        func ready(_ ids: [Int]) -> Double { (ids.compactMap { l.late[$0] }.max() ?? 0) + 20 }
        let spread = near(100, 90), field = (0..<12).map { l.late[$0] ?? 0 }.min()!
        let first = spread + field
        switch opening {
        case .quiet: contact = field + 80; place = Siege.axes[axes[0]].side == .south ? 2 : 1
        case .race:
            let b = pick(goals, &dice)
            let go = max(first, ready([10]))
            errand(&l, true, [10], .garrison(b), go, 900)
            errand(&l, false, [21], .assault(.building(b)), max(5, go - 30), 420)
            contact = go + 90; place = Site.buildings[b].zone
        case .raid:
            let g = Siege.axes[axes[2]].gate, go = max(first, ready([6, 7, 8]))
            errand(&l, true, [6, 7, 8], .assault(.gate(g)), go, 260); contact = go + 60; place = Siege.axes[axes[2]].stage
        case .sortie:
            let z = Siege.axes[axes[1]].stage
            errand(&l, false, [21, 12], .assault(.zone(z)), first, 240); contact = first + 30; place = z
        case .pickets:
            let b = guests[0].building
            errand(&l, true, [9, 11], .assault(.building(b)), max(first, ready([9, 11])), 700); contact = max(first, ready([9, 11])) + (b == 0 ? 60 : 300); place = Site.buildings[b].zone
        case .probe:
            let g = Siege.axes[axes[1]].gate, go = max(first, ready([3, 4, 5]))
            errand(&l, true, [4], .hold(.gate(g)), go, 420); contact = go + 60; place = Siege.axes[axes[1]].stage
        }

        contact = min(contact, field + 80)
        var turns: [(Turning, Double)] = [(.reserves, 1), (.sally, ward == .sortie ? 2.5 : 1)]
        if tide == .relief { turns.append((.relief, 4)) }
        let second = near(1250, 350)
        if storm(heaven.beats, second / 3000) < 0.5, plan != .highRoad { turns.append((.ridge, 1.2)) }
        if arc != .twice, arc != .early, plan != .gully { turns.append((.gullyParty, 1.2)) }
        if l.felled > 0 { turns.append((.wood, 2.5)) }
        if tide == .eagles { turns.append((.wings, 4)) } else { turns.append((.wings, 0.7)) }
        if [.late, .twice].contains(arc) { turns.append((.weather, 1.8)) }
        let turning = pick(turns, &dice)
        switch turning {
        case .reserves: l.hostLater += near(0, 160); l.wardLater += near(0, 160)
        case .relief: l.wardLater += 60
        case .sally: errand(&l, false, [21, 12, 14], .assault(.zone(2)), second, 300)
        case .ridge: errand(&l, true, [9, 10, 11], .assault(.gate(4)), second, 1300)
        case .gullyParty: errand(&l, true, [6, 7, 8], .assault(.gate(5)), second, 1000)
        case .wood, .wings, .weather: break
        }

        var roster: [Beasts.Entry] = []
        let hour = turning == .wings ? second + 200 : near(1900, 700)
        let dragon = turning == .wings || dice.next() < 0.35, heralds = Int(dice.next() * 3), eagles = tide == .eagles ? 3 : dragon ? 2 : heralds == 0 ? Int(dice.next() * 2) : heralds
        var trolls = 0, winged = [0, 0]
        for e in Beasts.roster {
            var e = e
            e.temper = min(1, max(0, near(e.temper, 0.18)))
            e.trust = min(1, max(0, near(e.trust, 0.14)))
            switch e.kind {
            case .dragon: guard dragon else { continue }; e.arrives = hour
            case .herald: guard winged[0] < heralds else { continue }; winged[0] += 1; e.arrives = hour * 0.55 + Double(winged[0]) * 6
            case .eagle: guard winged[1] < eagles else { continue }; winged[1] += 1; e.arrives = hour * (tide == .eagles ? 0.6 : 1.04) + Double(winged[1]) * 4
            case .troll: guard trolls < (l.hostStones > 1.4 ? 4 : 3) else { continue }; trolls += 1; e.arrives = 60 + Double(trolls) * 2 + (l.late[5] ?? 0)
            case .warden: break
            }
            e.arrives = min(2850, max(0, e.arrives)).rounded()
            roster.append(e)
        }
        let anger = turning == .wood ? 0.13 : l.felled > 0 ? 0.02 : 0
        let wild = Wild(seed: seed ^ 0xBEA5 &+ take, roster: roster, emberAnger: anger, tideFavour: tide == .pickets || tide == .weary ? 0.1 : 0)

        var start = Siege.Start()
        start.attacker = attacker
        start.difficulty = level
        let base = start.tuning
        func signs() -> [Double] {
            var s = [Double](repeating: 0, count: names.count)
            s[0] = 1
            s[1] = Double(l.hostReserve)
            s[2] = Double(l.wardReserve)
            s[3] = l.hostLater / 100
            s[4] = l.wardLater / 100
            s[5] = l.hostArrows - 1
            s[6] = l.hostStones - 1
            s[7] = Double(l.ladders - 7) / 7
            s[8] = l.wardArrows - 1
            s[9] = l.wardStones - 1
            s[10] = l.wardTimber - 1
            s[11] = (l.hostHeart - 0.8) * 10
            s[12] = (l.wardHeart - 0.8) * 10
            s[13] = l.masonry.braced.values.sorted().reduce(0, +)
            s[14] = l.masonry.weak.values.sorted().reduce(0) { $0 + 1 - $1 }
            s[15] = l.masonry.mended.values.sorted().reduce(0, +)
            s[16] = l.late.values.sorted().reduce(0) { $0 + $1 / 600 } - 4
            s[17] = l.wardOut + Double(guests.count) * 3
            s[18] = l.hostOut
            s[19] = side == .west ? 1 : 0
            s[20] = side == .north ? 1 : 0
            s[21] = side == .east ? 1 : 0
            s[22] = heaven.moon - 0.5
            s[23] = heaven.storm.reduce(0, +) / 5 - 0.4
            s[24] = Double(l.peoples.values.filter { $0 == .goblins }.count)
            s[25] = Double(l.peoples.values.filter { $0 == .elves || $0 == .dwarves }.count)
            return s
        }
        func odds(_ s: [Double]) -> Double { zip(weights, s).reduce(0) { $0 + $1.0 * $1.1 } }
        let aim = logit(goal(attacker, level)), now = odds(signs())
        var best = (dh: 0, dw: 0, shift: 0.0, cost: Double.infinity)
        for dh in -3...3 {
            for dw in -2...2 {
                for shift in [0.0, -60, 60, -120, 120] {
                    let cost = abs(now + Double(dh) * weights[1] + Double(dw) * weights[2] + shift / 100 * (weights[3] - weights[4]) - aim) * 20 + Double(abs(dh) + abs(dw)) * 0.35 + abs(shift) / 200
                    if cost < best.cost - 1e-9 { best = (dh, dw, shift, cost) }
                }
            }
        }
        l.hostReserve += best.dh
        l.wardReserve += best.dw
        l.hostLater += best.shift
        l.wardLater -= best.shift
        start.tuning.reserves = [min(18, max(7, base.reserves[0] + l.hostReserve)), min(13, max(4, base.reserves[1] + l.wardReserve))]
        for role in 0..<2 {
            let host = (role == 0) == attacker
            start.tuning.reinforcementShift[level][role] = base.reinforcementShift[level][role] + (host ? l.hostLater : l.wardLater).rounded()
        }
        start.tuning.arrows = [(base.arrows[0] * l.hostArrows).rounded(), (base.arrows[1] * l.wardArrows).rounded()]
        start.tuning.stones = [(base.stones[0] * l.hostStones).rounded(), (base.stones[1] * l.wardStones).rounded()]
        start.tuning.timber = [(base.timber[0] * l.hostTimber).rounded(), (base.timber[1] * l.wardTimber).rounded()]
        start.tuning.ladders = Double(l.ladders)
        start.tuning.sight = base.sight * (0.9 + 0.2 * heaven.moon)
        for (g, v) in l.masonry.braced.sorted(by: { $0.key < $1.key }) { start.preparations.append(.braceGate(g, v)) }
        for (s, v) in l.masonry.mended.sorted(by: { $0.key < $1.key }) { start.preparations.append(.thickenWall(section: s, v)) }
        let enginesHost = pick([(2, 2.0), (1, 1), (3, 1)], &dice), enginesWard = pick([(18, 2.0), (12, 1), (14, 1), (15, 1)], &dice)
        if enginesHost != 2 { start.preparations.append(.engine(attacker: true, zone: enginesHost)) }
        if enginesWard != 18 { start.preparations.append(.engine(attacker: false, zone: enginesWard)) }
        var homes = [Spot](), camp = [Spot(-30, 52), Spot(0, 56), Spot(30, 52), Spot(0, 78)]
        let roads: [Site.Side: [Spot]] = [.west: [Spot(-80, 14), Spot(-74, 26), Spot(-88, 4), Spot(-66, 34)], .north: [Spot(8, -150), Spot(10, -136), Spot(-6, -144), Spot(22, -156)], .east: [Spot(76, 30), Spot(90, 28), Spot(72, 20), Spot(64, 38)]]
        for (w, a) in axes.enumerated() { if let way = roads[Siege.axes[a].side] { camp[w] = way[w] } }
        if ember == .clans { camp[3] = Spot(-80, 12) }
        homes += camp
        var posts: [(Spot, Int)] = [(Spot(-30, -12), 0), (Spot(30, -12), 2), (Spot(6, -91), 4), (Spot(0, -14), 1)]
        switch ward {
        case .everywhere: posts = [(Spot(-34, -26), 3), (Spot(34, -26), 5), (Spot(6, -91), 4), (Spot(0, -14), 1)]
        case .inner: posts = [(Spot(-32, -64), 0), (Spot(34, -64), 2), (Spot(6, -91), 4), (Spot(0, -14), 1)]
        default: break
        }
        if dice.next() < 0.4 { posts.swapAt(0, 1) }
        if dice.next() < 0.3 { posts.swapAt(2, 3) }
        homes += posts.map(\.0)
        for (w, x) in axes.enumerated() { start.intents[w] = Siege.Intent(aim: .zone(Siege.axes[x].stage), posture: .hold, torches: Siege.axes[x].side == .south ? .some : .dark) }
        for (k, p) in posts.enumerated() { start.intents[4 + k] = Siege.Intent(aim: .gate(p.1), posture: .hold) }
        var taken: [Spot] = []
        for id in 0..<24 {
            let host = id < 12, home = homes[id / 3], heart = host ? l.hostHeart : l.wardHeart
            if l.keepers.contains(where: { $0.company == id }) { continue }
            let slot = Double(id % 3 - 1)
            let want = Spot(home.x + slot * 8 + near(0, 1.5), home.z + (host && id % 3 == 1 ? 6 : 0) + near(0, 1.5))
            let clear = [(0.0, 0.0), (0, 6), (0, -6), (6, 0), (-6, 0), (0, 12), (0, -12), (12, 0), (-12, 0), (12, 12), (-12, -12), (12, -12), (-12, 12)].lazy.compactMap { stand(Spot(want.x + $0.0, want.z + $0.1), host) }.first { p in !taken.contains { hypot($0.x - p.x, $0.z - p.z) < 4 } }
            guard let at = clear else { continue }
            taken.append(at)
            start.placements.append(Siege.Placement(id: id, at: at, morale: heart))
        }
        start.tempers = l.tempers.mapValues { Siege.Temper(boldness: min(1, max(0.1, $0.boldness)), steadiness: min(1, max(0.2, $0.steadiness)), initiative: min(1, max(0.1, $0.initiative))) }
        start.peoples = l.peoples
        start.sections = l.masonry.weak
        start.axes = Dictionary(uniqueKeysWithValues: axes.enumerated().map { ($0.offset, $0.element) })
        start.spare = Dictionary(uniqueKeysWithValues: plan.spare.enumerated().map { ($0.offset, $0.element) })
        start.storm = heaven.storm
        for k in l.keepers {
            start.holders[k.building] = k.attacker
            start.arrivals[k.company] = Siege.Arrival(at: 1, from: Site.buildings[k.building].at)
            l.triggers[k.attacker ? 0 : 1].append(Siege.Trigger(condition: .time(3), orders: [.companies([k.company], .garrison(k.building))]))
        }
        for (id, at) in l.late.sorted(by: { $0.key < $1.key }) {
            let far = l.late[id]! > 450, home = camp[id / 3], slot = Double(id % 3 - 1) * 7
            let want = far ? Spot(l.from.x + slot, l.from.z) : Siege.axes[axes[id / 3]].side != .south ? Spot(home.x + slot, home.z) : Spot(home.x * 1.4 + slot, 86)
            start.arrivals[id] = Siege.Arrival(at: at.rounded(), from: stand(want, true) ?? Spot(0, 80))
        }
        start.triggers = (l.triggers[attacker ? 0 : 1]).sorted { time($0) < time($1) }
        start.enemyTriggers = (l.triggers[attacker ? 1 : 0]).sorted { time($0) < time($1) }
        start.seed = siegeSeed

        let final = signs()
        let record = Record(seed: seed, side: side, contact: Int(contact.rounded()), place: place, opening: opening, plan: plan, turning: turning, ember: ember, tide: tide, arc: arc, ending: nil)
        return Nightfall(seed: seed, attacker: attacker, difficulty: level, leaning: leaning, start: start, sky: heaven, wild: wild, keepers: l.keepers, masonry: l.masonry, record: record,
                         sentence: attacker ? tell(ember, (l.late.values.max() ?? 0).rounded() - (ember == .road ? 0 : field.rounded())) : tell(tide, side), signs: final, chance: chance(odds(final)))
    }

    private static func moonless(_ sky: Sky) -> Bool { sky.moon < 0.3 }
    private static func time(_ t: Siege.Trigger) -> Double { if case .time(let s) = t.condition { s } else { 0 } }

    private static func tell(_ ember: Ember, _ late: Double?) -> String {
        let wait = Int(((late ?? 600) / 60).rounded())
        switch ember {
        case .ford: return "The stream is high, and Rusk's soldiers are still crossing it. They are about \(wait) min behind."
        case .goblins: return "More goblins than orcs answered Venn's call, and they brought only three ladders."
        case .hungry: return "The host is short of food, so its reserves will come early and its spirits are low."
        case .marched: return "The host marched all day to arrive early. It is weary, but the garrison had little time to cut timber."
        case .clans: return "Ashe's hill clans came down first and are already on the Sheep track."
        case .quarry: return "The quarry carts came in full. There are plenty of stones, and few ladders."
        case .quarrel: return "Venn and Rusk have quarrelled. Venn is bold tonight, and Rusk is holding back."
        case .sappers: return "Coil's sappers have timber stacked high, but the archers are short of arrows."
        case .ladders: return "Coil's people have built thirteen ladders. Stones for the engines are few."
        case .road: return "Part of the host is still on the road. The last of it is about \(wait) min away."
        }
    }

    private static func tell(_ tide: Tide, _ side: Site.Side) -> String {
        switch tide {
        case .toll: return "Our archers hold the Toll house on the Pass road, but the walls are short of arrows."
        case .masons: return "The masons ran out of time. The \(side.rawValue) wall is still cracked."
        case .relief: return "More soldiers are on their way to us, but they will be late."
        case .barn: return "Our archers are holding the Great barn, outside the walls."
        case .dwarves: return "More dwarves came to Carrow than expected, and they have braced the three south gates."
        case .weary: return "The garrison has worked for three days without rest. It is tired, but the gates are braced."
        case .elves: return "Vey has brought more elves and plenty of arrows. Fewer soldiers wait in reserve."
        case .eagles: return "Eagles have been seen over the East crags. Stones for our engines are short."
        case .burnt: return "A fire took most of the stones for our engines. The soldiers are angry, and their spirits are high."
        case .pickets: return "Orrel's archers are out at the Sheepfold, watching the high ground to the west."
        }
    }

    func faults() -> [String] {
        var out: [String] = []
        let t = start.tuning, plain = Siege.Tuning.night
        if Set(start.placements.map(\.id)).count + keepers.count != 24 { out.append("only \(start.placements.count) companies placed") }
        for p in start.placements {
            let host = p.id < 12
            if Nightfall.stand(p.at, host) != p.at { out.append("company \(p.id) stands on bad ground") }
            if !(0.3...1).contains(p.morale) { out.append("morale \(p.morale)") }
        }
        for k in keepers where start.arrivals[k.company]?.from != Site.buildings[k.building].at || start.holders[k.building] != k.attacker { out.append("keeper of \(k.building)") }
        for (i, p) in start.placements.enumerated() { for q in start.placements[..<i] where hypot(p.at.x - q.at.x, p.at.z - q.at.z) < 3.9 { out.append("companies \(p.id) and \(q.id) overlap") } }
        for (i, a) in start.arrivals where !keepers.contains(where: { $0.company == i }) && (i > 11 || a.at < 4 || a.at > 1500 || Nightfall.stand(a.from, true) != a.from) { out.append("arrival of \(i)") }
        if !(7...18).contains(t.reserves[0]) || !(4...13).contains(t.reserves[1]) { out.append("reserves \(t.reserves)") }
        let worth = [t.arrows[0] / plain.arrows[0] + t.stones[0] / plain.stones[0] + t.timber[0] / plain.timber[0] + t.ladders / plain.ladders,
                     t.arrows[1] / plain.arrows[1] + t.stones[1] / plain.stones[1] + t.timber[1] / plain.timber[1]]
        if !(3...5.1).contains(worth[0]) || !(2.2...3.8).contains(worth[1]) { out.append("supplies \(worth)") }
        if start.sections.keys.contains(where: { masonry.mended[$0] != nil }) { out.append("a wall is both cracked and mended") }
        if start.sections.values.contains(where: { !(0.4...1).contains($0) }) { out.append("wall condition") }
        if sky.storm.count != 5 || sky.storm.contains(where: { !(0...1).contains($0) }) || !(0...1).contains(sky.moon) { out.append("sky") }
        for trigger in start.triggers + start.enemyTriggers {
            if Nightfall.time(trigger) < 0 || Nightfall.time(trigger) > t.length { out.append("trigger time") }
            for case .companies(let ids, _) in trigger.orders where Set(ids.map { $0 < 12 }).count != 1 { out.append("mixed errand") }
        }
        let own = attacker ? start.triggers : start.enemyTriggers
        for trigger in own { for case .companies(let ids, _) in trigger.orders where ids.contains(where: { $0 > 11 }) { out.append("host gives orders to the garrison") } }
        let shift = t.reinforcementShift[difficulty], hostRole = attacker ? 0 : 1, usual = plain.reinforcementShift[difficulty]
        let hostLater = shift[hostRole] - usual[hostRole], wardLater = shift[1 - hostRole] - usual[1 - hostRole]
        let coming = start.arrivals.filter { $0.key < 12 }.map(\.value.at), lead = coming.min() ?? 0, last = coming.max() ?? 0
        let truth: Bool
        if attacker {
            truth = switch record.ember {
            case .ford: (3...5).allSatisfy { start.arrivals[$0]!.at > 450 } && sentence == Nightfall.tell(.ford, last - lead)
            case .goblins: t.ladders == 3 && (0..<12).filter { (start.peoples[$0] ?? Siege.peoples[$0 / 3]) == .goblins }.count > (0..<12).filter { (start.peoples[$0] ?? Siege.peoples[$0 / 3]) == .orcs }.count
            case .hungry: hostLater < 0 && (start.placements.first { $0.id < 12 }!.morale) < 0.78
            case .marched: (start.placements.first { $0.id < 12 }!.morale) < 0.78 && t.timber[1] < plain.timber[1]
            case .clans: start.placements.filter { (9...11).contains($0.id) }.allSatisfy { Siege.zone($0.at) == 5 }
            case .quarry: t.stones[0] > plain.stones[0] && t.ladders < plain.ladders
            case .quarrel: start.tempers[4]!.boldness > 0.75 && start.tempers[5]!.boldness < 0.7
            case .sappers: t.timber[0] > plain.timber[0] && t.arrows[0] < plain.arrows[0]
            case .ladders: t.ladders == 13 && t.stones[0] < plain.stones[0]
            case .road: start.arrivals.values.filter { $0.at > 600 }.count >= 5 && sentence == Nightfall.tell(.road, last)
            }
        } else {
            truth = switch record.tide {
            case .toll: start.holders[6] == false && t.arrows[1] < plain.arrows[1]
            case .masons: start.sections.keys.contains { Site.walls[Siege.sections[$0].wall].side == record.side }
            case .relief: t.reserves[1] > plain.reserves[1] && wardLater > 0
            case .barn: start.holders[0] == false
            case .dwarves: start.peoples[12] == .dwarves && (0..<3).allSatisfy { (masonry.braced[$0] ?? 0) > 0 }
            case .weary: (start.placements.first { $0.id > 11 }!.morale) < 0.78 && !masonry.braced.isEmpty
            case .elves: t.arrows[1] > plain.arrows[1] && t.reserves[1] < plain.reserves[1] && start.peoples[13] == .elves
            case .eagles: wild.roster.contains { $0.kind == .eagle } && t.stones[1] < plain.stones[1]
            case .burnt: t.stones[1] < plain.stones[1] * 0.7 && (start.placements.first { $0.id > 11 }!.morale) > 0.8
            case .pickets: start.holders[5] == false
            }
        }
        if !truth { out.append("untrue: \(sentence)") }
        return out
    }
}
