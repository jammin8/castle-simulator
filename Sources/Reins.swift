import Foundation

enum Way: String, Codable, CaseIterable, Sendable { case watch, command, fight }

enum Seat: Codable, Equatable, Sendable {
    case away
    case commander(attacker: Bool)
    case person(UInt32)
}

enum Hand: Codable, Equatable, Sendable {
    case captain(Int)
    case commander
    case person(UInt32)
    case nature
}

struct Reins: Codable, Equatable, Sendable {
    var way = Way.watch
    var seat = Seat.away
    var side: Bool?

    static func watching(_ side: Bool? = nil) -> Reins { Reins(way: .watch, seat: .away, side: side) }
    static func leading(_ attacker: Bool) -> Reins { Reins(way: .command, seat: .commander(attacker: attacker), side: attacker) }
    static func being(_ person: UInt32, side: Bool? = nil) -> Reins { Reins(way: .fight, seat: .person(person), side: side) }

    var whole: Bool {
        switch seat {
        case .away: way == .watch
        case .commander(let attacker): way == .command && side == attacker
        case .person: way == .fight
        }
    }

    func holds(_ hand: Hand) -> Bool {
        switch (hand, seat) {
        case (.captain, _), (.nature, _), (.commander, .commander): true
        case (.person(let a), .person(let b)): a == b
        default: false
        }
    }

    func refusal(_ next: Reins, person: (UInt32) -> Bool?) -> String? {
        guard next.whole else { return "That is not a way to play" }
        if let side, next.side != side { return next.way == .command ? "You already lead the other side tonight" : "The side is chosen once a night" }
        guard case .person(let id) = next.seat else {
            if case .person(let id) = seat, case .commander(let attacker) = next.seat, person(id) != attacker { return "You lead the side that person belongs to" }
            return nil
        }
        guard let own = person(id) else { return "Nobody like that is here" }
        return own == next.side ?? own ? nil : "That person is on the other side"
    }
}

struct Passage: Codable, Equatable, Sendable {
    let tick: Int
    let from: Reins
    let to: Reins
}

enum When: Codable, Equatable, Sendable {
    case now
    case after(order: Int)
    case arrived([Int])
    case horn
    case moonDown
    case time(Double)
    case opening(Int, NightOpenings.Condition)
    case zoneLost(Int)
    case enemySeen(zone: Int)
}

enum Signal: String, Codable, CaseIterable, Sendable { case horn, retreat, bell, drum, lamp, banner, fire, runner }
enum Store: String, Codable, CaseIterable, Sendable { case arrows, stones, timber, oil, water, food }

struct Work: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case trench, bank, stakes, path, fill, barricade, shore, sap }
    let kind: Kind
    let line: [Siege.Spot]
}

struct Errand: Codable, Equatable, Sendable {
    enum What: Codable, Equatable, Sendable {
        case siege(Siege.Order)
        case opening(Int, NightOpenings.Act)
        case look(company: Int, way: [Siege.Spot], back: When)
        case work(Work, companies: [Int])
        case fetch(Store, to: Siege.Spot, companies: [Int])
        case relieve(company: Int, by: Int)
        case lamps(zone: Int, lit: Bool)
        case signal(Signal, at: Int)
    }
    let what: What
    var when = When.now
    let hand: Hand
}

struct Intention: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case forming, stopped, approved, acting, dropped }
    let id: Int
    let captain: Int
    let attacker: Bool
    let orders: [Siege.Order]
    let words: String
    let formed: Int
    let acts: Int
    let place: Siege.Spot
    let weight: Double
    var state: State
}

enum Reply: Equatable, Sendable {
    case going(order: Int, captain: Int, words: String)
    case doubtful(order: Int, captain: Int, words: String, because: Reason)
    case refused(captain: Int?, words: String, because: Reason)

    var order: Int? {
        switch self {
        case .going(let id, _, _), .doubtful(let id, _, _, _): id
        case .refused: nil
        }
    }
}

enum Deed: Codable, Equatable, Sendable {
    case arrow(from: SIMD3<Float>, along: SIMD3<Float>, pull: Float, lit: Float)
    case blow(at: UInt32, weapon: UInt8, begun: Int)
    case opening(Int, NightOpenings.Act, seconds: Float)
    case take(thing: Int)
    case put(thing: Int, at: SIMD3<Float>)
    case help(UInt32)
    case answer(Signal)
    case tell(sighting: Int, to: Int)
}

struct Settled: Codable, Equatable, Sendable {
    enum What: UInt8, Codable, Sendable { case missed, ground, stone, shield, hurt, down, dead, done, notYet, spoiled }
    let deed: UInt32
    let person: UInt32
    let other: UInt32?
    let what: What
    let tick: Int
}

struct Stick: Equatable, Sendable {
    var move = SIMD2<Float>.zero
    var turn = SIMD2<Float>.zero
    var run = false
    var low = false
    var draw: Float = 0
    var released = false
    var hands = false
    var call = false
}
