import Foundation

struct Under: Codable, Equatable, Sendable {
    enum Errand: Int, Codable, CaseIterable, Sendable { case look, unbar, burn, strike, word, leave }
    enum Answer: Int, Codable, CaseIterable, Sendable { case none, hold, smoke, block, collapse, trap }
    enum Stage: Int, Codable, Sendable { case creeping, digging, waiting, hatch, door, errand, holding, back, home, taken }

    struct Stretch: Sendable { let name: String, length, rise, width, height, depth: Double, ground: Going.Ground }

    static let line: [Stretch] = [
        Stretch(name: "mouth", length: 3.4, rise: -1.4, width: 0.93, height: 1.23, depth: 0, ground: .slab),
        Stretch(name: "rift", length: 14.2, rise: -9.8, width: 0.86, height: 1.79, depth: 0, ground: .broken),
        Stretch(name: "rift", length: 12.2, rise: -8.9, width: 0.95, height: 1.90, depth: 0, ground: .broken),
        Stretch(name: "drop", length: 1.5, rise: -2.8, width: 1.08, height: 3.30, depth: 0, ground: .cliff),
        Stretch(name: "rift", length: 7.6, rise: -5.6, width: 0.91, height: 2.62, depth: 0, ground: .broken),
        Stretch(name: "rift", length: 7.2, rise: -2.4, width: 0.91, height: 2.06, depth: 0, ground: .slab),
        Stretch(name: "chamber", length: 7.9, rise: -0.3, width: 2.94, height: 2.43, depth: 0, ground: .gravel),
        Stretch(name: "passage", length: 13.2, rise: -5.3, width: 0.89, height: 1.70, depth: 0, ground: .stairs),
        Stretch(name: "passage", length: 13.2, rise: -5.5, width: 0.93, height: 1.79, depth: 0, ground: .stairs),
        Stretch(name: "beck", length: 11.4, rise: -0.1, width: 1.03, height: 1.80, depth: 0.45, ground: .shallow),
        Stretch(name: "steps", length: 14.6, rise: 8.8, width: 0.89, height: 1.75, depth: 0, ground: .stairs),
        Stretch(name: "head", length: 24.1, rise: 2.6, width: 0.81, height: 1.75, depth: 0, ground: .slab),
        Stretch(name: "ladder", length: 0.4, rise: 2.7, width: 0.8, height: 2.7, depth: 0, ground: .cliff),
    ]

    static let mouth = SIMD3<Double>(-142.3, 45.95, -86.9), head = SIMD3<Double>(-15.87, 18, -79.64)
    static let gap = Double(Openings.plan[Openings.trapdoor].gap!), party = Double(Openings.plan[Openings.trapdoor].most!), room = 10.0, chamber = 12.0
    static let stairs = [4: 118.0, 8: 105.0, 9: 71.0], unbar = 40.0
    static let beck = 0.45, chest = 1.05

    static func seconds(_ from: String, _ to: String, up: Bool = false, light: Double, depth: Double = beck, armour: Double = 6) -> Double {
        let a = line.firstIndex { $0.name == from }!, b = line.lastIndex { $0.name == to }!
        return line[a...b].reduce(0) { $0 + pass($1, up, light, depth, armour) }
    }

    static func pass(_ s: Stretch, _ back: Bool, _ light: Double, _ depth: Double, _ armour: Double) -> Double {
        let rise = back ? -s.rise : s.rise
        if s.ground == .cliff { return abs(rise) / (rise > 0 ? 0.27 : 0.32) }
        let v = Going.pace(.init(ground: s.ground, rise: Float(rise / s.length), wet: 0.4, depth: Float(s.depth > 0 ? depth : 0), width: Float(s.width), height: Float(s.height)), .init(pack: 4, armour: Float(armour), light: Float(light), drive: 0.45))
        return v > 0 ? s.length / Double(v) : .infinity
    }

    struct Facts: Codable, Equatable, Sendable {
        var knows = [false, false]
        var fall = 0.0
        var grate = 0.0
        var load = 0.0
        var barred = false
        var post = 0.0
        var draught = 1.0

        static func draw(_ seed: UInt64) -> Facts {
            var d = Siege.Dice(seed: seed, stream: 0x7D11), f = Facts()
            let who = d.next()
            f.knows = [who >= 0.5 && who < 0.7 || who >= 0.9, who >= 0.7]
            f.fall = d.next() < 0.45 ? 240 + 900 * d.next() : 0
            f.grate = d.next() < 0.3 ? 60 + 90 * d.next() : 0
            f.load = d.next() < 0.45 ? 60 + 240 * d.next() : 0
            f.barred = d.next() < (f.knows[1] ? 0.65 : 0.35)
            let post = d.next()
            f.post = f.knows[1] ? post < 0.3 ? 6 : post < 0.7 ? 2 : 0 : post < 0.2 ? 2 : post < 0.35 ? 1 : 0
            f.draught = d.next() < 0.6 ? 1 : -1
            return f
        }
    }

    struct Party: Codable, Equatable, Sendable {
        let attacker: Bool
        let company: Int
        var men: Double
        var errand: Errand
        var stage = Stage.creeping
        var light = 0.2
        var gone = 0.0
        var spent = 0.0
        var out = 0.0
        var goal = 0
        var idle = 0.0
        var lost = 0.0
        var won = false
        let began: Double
    }

    struct Scene: Sendable {
        var clock = 0.0
        var storm = 0.0
        var din = 0.0
        var gate: Int?
        var help = 60.0
        var men = 60.0
        var prey: Int?
    }

    enum Deed: Equatable, Sendable {
        case lost(company: Int, men: Double)
        case hurt(attacker: Bool, men: Double)
        case open(gate: Int)
        case stores(share: Double)
        case fear(attacker: Bool, amount: Double)
        case strike(unit: Int, men: Double)
        case word(seconds: Double)
        case learnt(attacker: Bool)
        case alarm
        case told(attacker: Bool, String)
    }

    var facts: Facts
    var party: Party?
    var water = beck
    var alarm: Double?
    var answer = Answer.none
    var plug = 0.0
    var ruined = false
    var smoke = 0.0
    var post: Double
    var trips = 0
    var used = 0
    var dice: Siege.Dice

    init(_ facts: Facts, seed: UInt64) {
        self.facts = facts
        post = facts.post
        dice = Siege.Dice(seed: seed, stream: 0x7D12)
    }

    var below: Double { party.map { $0.stage == .home || $0.stage == .taken ? 0 : $0.men } ?? 0 }

    func refusal(_ attacker: Bool, men: Double) -> String? {
        if !facts.knows[attacker ? 0 : 1] { return "No such place" }
        if ruined { return "The way has fallen in" }
        if party.map({ $0.stage != .home && $0.stage != .taken }) == true { return "Men are already below" }
        return men < 1 ? "Nobody is there to go" : nil
    }

    mutating func enter(_ attacker: Bool, company: Int, men: Double, errand: Errand, light: Double = 0.2, at clock: Double) -> Bool {
        guard refusal(attacker, men: men) == nil else { return false }
        party = Party(attacker: attacker, company: company, men: min(Under.party, men), errand: errand, light: light, began: clock)
        trips += 1
        return true
    }

    mutating func chance(_ rate: Double) -> Bool { dice.next() < 1 - exp(-rate) }

    mutating func step(_ dt: Double, _ s: Scene) -> [Deed] {
        var deeds: [Deed] = []
        water = min(1.8, max(Under.beck, water + (s.storm > 0.35 ? (s.storm - 0.35) * 0.0024 : -0.0005) * dt))
        smoke = max(0, smoke - dt)
        if let a = alarm { alarm = a + dt }
        guard var p = party, p.stage != .home, p.stage != .taken else { return deeds }
        p.attacker ? intrude(&p, dt, s, &deeds) : sally(&p, dt, s, &deeds)
        party = p
        return deeds
    }

    private mutating func lose(_ p: inout Party, _ men: Double, _ deeds: inout [Deed]) {
        let m = min(p.men, max(0, men))
        guard m > 0 else { return }
        p.men -= m
        p.out = min(p.out, p.men)
        p.lost += m
        deeds.append(.lost(company: p.company, men: m))
        if p.men < 0.5 { p.stage = .taken }
    }

    private mutating func raise(_ p: Party, _ deeds: inout [Deed]) {
        guard alarm == nil else { return }
        alarm = 0
        deeds.append(.alarm)
        if !facts.knows[1] { facts.knows[1] = true; deeds.append(.learnt(attacker: false)) }
        deeds.append(.told(attacker: false, "Men are coming up under the keep."))
    }

    private mutating func turn(_ p: inout Party) { p.stage = .back; p.spent = 0 }

    private mutating func intrude(_ p: inout Party, _ dt: Double, _ s: Scene, _ deeds: inout [Deed]) {
        let whole = Under.seconds("mouth", "head", light: p.light, depth: min(water, 1)), neck = Under.seconds("mouth", "beck", light: p.light, depth: min(water, 1))
        let quiet = (1 - 0.55 * s.din) * (0.1 + 0.9 * min(1, p.men / Under.party)), ears = post >= 6 ? 1 / 25.0 : post > 0 ? 1 / 70.0 : 1 / 1500.0
        if smoke > 0, p.stage != .back {
            lose(&p, p.men * 0.0035 * dt, &deeds)
            if p.stage != .errand, p.stage != .holding { turn(&p) }
        }
        switch p.stage {
        case .creeping:
            if p.gone < neck, water > Under.chest {
                p.idle += dt
                if p.idle > 420 { turn(&p); p.gone = min(p.gone, neck * 0.8) }
                break
            }
            p.gone += dt
            if p.gone >= neck, facts.fall + facts.grate + plug > 0 { p.gone = neck; p.stage = .digging } else if p.gone >= whole { p.stage = .waiting; p.idle = 0 }
        case .digging:
            if plug > 0 { plug = max(0, plug - dt) } else if facts.fall > 0 { facts.fall = max(0, facts.fall - dt) } else { facts.grate = max(0, facts.grate - dt) }
            if chance(dt * quiet * (post > 0 ? 1 / 700.0 : 1 / 9000.0) * (facts.fall > 0 ? 1 : 2.5)) { raise(p, &deeds) }
            if facts.fall + facts.grate + plug <= 0 { p.stage = .creeping }
            if water > Under.chest + 0.15 { lose(&p, 0.02 * dt, &deeds) }
        case .waiting:
            p.idle += dt
            if chance(dt * quiet * ears * 0.18) { raise(p, &deeds) }
            if let a = alarm, a > 30 { turn(&p); break }
            if p.errand != .unbar || s.gate != nil { p.stage = .hatch; p.goal = s.gate ?? 0 } else if p.idle > 540 { p.errand = .burn; p.stage = .hatch }
        case .hatch:
            facts.load = max(0, facts.load - dt)
            if chance(dt * quiet * ears * (facts.load > 0 ? 0.8 : 1.4)) { raise(p, &deeds) }
            if let a = alarm, a > (post >= 6 ? 0 : s.help), p.out < 8 { check(&p, post + (a > s.help ? s.men : 0), &deeds); break }
            guard facts.load <= 0 else { break }
            p.out = min(p.men, p.out + dt / Under.gap)
            if p.men < 4, p.errand != .look { turn(&p) } else if p.out >= min(p.men, facts.barred ? 3 : 8) - 0.01 { p.stage = .door; p.spent = 0 }
        case .door:
            p.out = min(min(p.men, Under.room), p.out + dt / Under.gap)
            p.spent += dt * (alarm == nil ? 1 : 3)
            if facts.barred, p.men < 2 { p.won = p.errand == .look; turn(&p); break }
            if facts.barred, p.spent < 70 {
                if chance(dt * quiet * (post > 0 ? 1 / 12.0 : 1 / 260.0)) { raise(p, &deeds) }
                if let a = alarm, a > s.help || post >= 6 { check(&p, post + s.men, &deeds) }
                break
            }
            facts.barred = false
            if post > 0 {
                let surprise = alarm == nil ? 0.45 : 1.0
                lose(&p, post * 0.35 * surprise, &deeds)
                deeds.append(.hurt(attacker: false, men: post * 0.8))
                if chance(post >= 6 ? 1.2 * surprise : 0.5) { raise(p, &deeds) }
                if post >= 6, alarm != nil, dice.next() < 0.75 { turn(&p); break }
                post = 0
            }
            if p.out >= min(8, p.men) { p.stage = .errand; p.spent = 0 }
        case .errand:
            p.out = min(p.men, p.out + dt / Under.gap)
            p.spent += dt
            if chance(dt * (0.1 + 0.9 * min(1, p.men / Under.party)) / (140 + 160 * s.din)) { raise(p, &deeds) }
            if let a = alarm, a > s.help { brawl(&p, dt, s, &deeds) }
            guard p.stage == .errand else { break }
            switch p.errand {
            case .unbar:
                let gate = p.goal > 0 ? p.goal : 9
                if p.spent >= Under.stairs[gate]! + Under.unbar { p.won = true; used += 1; deeds.append(.open(gate: gate)); deeds.append(.fear(attacker: false, amount: 0.05)); p.stage = .holding; p.spent = 0; raise(p, &deeds) }
            case .burn:
                if p.spent >= 75 { p.won = true; used += 1; deeds.append(.stores(share: 0.12 + 0.012 * min(20, p.out))); deeds.append(.fear(attacker: false, amount: 0.035)); raise(p, &deeds); turn(&p) }
            default:
                if p.spent >= 60 { p.won = true; turn(&p) }
            }
        case .holding:
            p.spent += dt
            if let a = alarm, a > s.help { brawl(&p, dt, s, &deeds) }
            if p.stage == .holding, p.spent > 110 { s.gate == nil ? turn(&p) : home(&p) }
        case .back:
            p.spent += dt
            if let a = alarm, a > s.help, p.out > 0 { lose(&p, 0.035 * dt, &deeds) }
            p.out = max(0, p.out - dt / 5)
            if p.out <= 0, p.spent > whole * 0.8 { home(&p) }
        case .home, .taken: break
        }
        if let a = alarm, a > 45, a - dt <= 45, answer == .none { decide(p, s, &deeds) }
    }

    private mutating func home(_ p: inout Party) { p.stage = .home; p.out = 0; alarm = nil; answer = .none }

    private mutating func check(_ p: inout Party, _ men: Double, _ deeds: inout [Deed]) {
        guard men >= 4 else { return }
        lose(&p, p.out * 0.7 + 1.5, &deeds)
        deeds.append(.hurt(attacker: false, men: 1))
        if p.stage != .taken { turn(&p); p.out = 0 }
    }

    private mutating func brawl(_ p: inout Party, _ dt: Double, _ s: Scene, _ deeds: inout [Deed]) {
        let ratio = min(3, s.men / max(1, p.out))
        lose(&p, 0.45 * (0.6 + 0.5 * ratio) * dt, &deeds)
        deeds.append(.hurt(attacker: false, men: 0.05 * dt))
        if p.stage != .taken, p.out < 5 || p.lost > (p.men + p.lost) * 0.45 { turn(&p) }
    }

    private mutating func decide(_ p: Party, _ s: Scene, _ deeds: inout [Deed]) {
        let below = p.out < 8, roll = dice.next()
        if !below { answer = .hold; return }
        if roll < 0.35 {
            answer = .smoke
            if facts.draught > 0 { smoke = 240 } else { deeds.append(.fear(attacker: false, amount: 0.03)); smoke = 25 }
        } else if roll < 0.7 { answer = .block; plug += 700; post = max(post, 2) } else if roll < 0.85, facts.grate > 0 || facts.fall > 0 { answer = .collapse; ruined = true } else { answer = .hold; post = max(post, 6) }
    }

    private mutating func sally(_ p: inout Party, _ dt: Double, _ s: Scene, _ deeds: inout [Deed]) {
        let whole = Under.seconds("mouth", "ladder", up: true, light: p.light, depth: min(water, 1)) + p.men * 4, neck = 0.3 * whole
        switch p.stage {
        case .creeping:
            if p.gone < neck, water > Under.chest { p.idle += dt; if p.idle > 300 { p.stage = .back; p.spent = whole * 0.7 }; break }
            p.gone += dt
            if p.gone >= neck, facts.fall + facts.grate > 0 { p.gone = neck; p.stage = .digging } else if p.gone >= whole { p.stage = .waiting; p.idle = 0 }
        case .digging:
            if facts.fall > 0 { facts.fall = max(0, facts.fall - dt * 1.3) } else { facts.grate = max(0, facts.grate - dt * 3) }
            if facts.fall + facts.grate <= 0 { p.stage = .creeping }
        case .waiting:
            p.idle += dt
            switch p.errand {
            case .word: p.won = true; used += 1; deeds.append(.word(seconds: 100)); p.stage = .back; p.spent = 0
            case .leave: p.won = true; p.stage = .home
            default:
                if let prey = s.prey {
                    p.won = true
                    used += 1
                    let share = 0.18 + 0.25 * dice.next()
                    deeds.append(.strike(unit: prey, men: p.men * share * 1.5))
                    deeds.append(.fear(attacker: true, amount: 0.02))
                    lose(&p, p.men * share, &deeds)
                    if !facts.knows[0], dice.next() < 0.45 { facts.knows[0] = true; deeds.append(.learnt(attacker: true)) }
                    if p.stage != .taken { p.stage = .back; p.spent = 0 }
                } else if p.idle > 480 { p.stage = .back; p.spent = 0 }
            }
        case .back:
            p.spent += dt
            if p.spent > whole * 1.1 { home(&p) }
        default: break
        }
        if !facts.knows[0], p.stage == .waiting, chance(dt / 2500) { facts.knows[0] = true; deeds.append(.learnt(attacker: true)) }
    }

    mutating func search(_ attacker: Bool, seconds: Double, dark: Double) -> Bool {
        guard !facts.knows[attacker ? 0 : 1], !ruined else { return false }
        let rate = (attacker ? 1 / 1500.0 : 1 / 4000.0) * (1 - 0.5 * dark) * (trips > 0 ? 2 : 1)
        guard chance(seconds * rate) else { return false }
        facts.knows[attacker ? 0 : 1] = true
        return true
    }
}
