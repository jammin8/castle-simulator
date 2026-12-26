import Foundation

final class UnderLink: SiegeClock, SiegeStriker, SiegeBooster, SiegeHerald {
    enum Play: String, Codable, Sendable { case none, walk, natural, always }

    struct Plan: Codable, Equatable, Sendable {
        var company: Int
        var attacker: Bool
        var errand: Under.Errand
        var sent: Double
        var there: Double?
        var inside = false
    }

    struct State: Codable, Equatable, Sendable {
        var under: Under
        var plan: Plan?
        var due: [Double?]
        var tries = [0, 0]
        var hits: [Deed] = []
        var log: [String] = []
    }

    struct Deed: Codable, Equatable, Sendable { var unit: Int; var gate: Int; var attacker: Bool; var amount: Double; var shock: Double }

    static let gather = 20
    static let mouth = Site.Spot(Under.mouth.x, Under.mouth.z)
    static let court = Site.Spot(0, -70)

    let seed: UInt64
    let first: Under.Facts
    let plays: [Play]
    let rain: [Nightfall.Beat]
    private(set) var state: State

    init(seed: UInt64, facts: Under.Facts? = nil, host: Play = .natural, ward: Play = .natural, rain: [Nightfall.Beat] = []) {
        self.rain = rain
        self.seed = seed
        first = facts ?? Under.Facts.draw(seed)
        plays = [host, ward]
        state = UnderLink.fresh(first, seed, plays)
    }

    static func fresh(_ facts: Under.Facts, _ seed: UInt64, _ plays: [Play]) -> State {
        var d = Siege.Dice(seed: seed, stream: 0x7D13)
        let due = plays.map { play -> Double? in
            let roll = d.next(), when = 240 + 1150 * d.next()
            switch play { case .none: return nil; case .natural: return roll < 0.6 ? when : nil; case .walk, .always: return when }
        }
        return State(under: Under(facts, seed: seed), due: due)
    }

    func restart() { state = UnderLink.fresh(first, seed, plays) }
    func save() -> Data? {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try? e.encode(state)
    }

    func resume(_ data: Data) { if let s = try? JSONDecoder().decode(State.self, from: data) { state = s } }

    func boost(_ unit: Siege.Unit) -> Siege.Boost {
        guard let p = state.under.party, p.company == unit.id, unit.hp > 0 else { return Siege.Boost() }
        return Siege.Boost(aura: 1, power: max(0.1, 1 - state.under.below / max(1, unit.hp * Double(Siege.companySize))), shelter: 1)
    }

    func hits(_ siege: Siege) -> [Siege.Hit] {
        defer { state.hits.removeAll() }
        return state.hits.map { d in Siege.Hit(source: d.gate >= 0 ? .climb : .melee, attacker: d.attacker, unit: nil, target: d.gate >= 0 ? .gate(d.gate) : .unit(d.unit), amount: d.amount, shock: d.shock) }
    }

    func events(_ siege: Siege) -> [Siege.Event] { [] }

    private func away(_ u: Siege.Unit, _ at: Site.Spot) -> Double { hypot(u.x - at.x, u.z - at.z) }

    func advance(_ siege: Siege) {
        guard siege.night.ticks % Int(Siege.rate) == 7 else { return }
        let now = siege.clock
        for side in 0..<2 where state.plan == nil && now >= state.due[side] ?? .infinity { choose(siege, side == 0) }
        follow(siege)
        if siege.night.ticks % (Int(Siege.rate) * 5) == 7 { seek(siege) }
        let deeds = state.under.step(1, scene(siege))
        for d in deeds { settle(d, siege) }
        guard let plan = state.plan, plan.inside, let p = state.under.party, p.stage == .home || p.stage == .taken else { return }
        state.log.append(String(format: "%.0f %@ %@ %@ lost %.0f", now, plan.attacker ? "host" : "ward", "\(p.errand)", p.won ? "did it" : "failed", p.lost))
        siege.send(.release([plan.company]), for: plan.attacker)
        state.plan = nil
        state.due[plan.attacker ? 0 : 1] = nil
    }

    private func choose(_ siege: Siege, _ attacker: Bool) {
        let side = attacker ? 0 : 1
        guard state.under.facts.knows[side] || plays[side] == .walk, state.tries[side] < 1, siege.clock < 2150 else { return }
        let from = attacker ? Site.zones[UnderLink.gather].at : UnderLink.court
        let fit = siege.units.filter { u in
            u.attacker == attacker && u.kind == 0 && u.hp > 0.6 && u.target == nil && u.fatigue < 0.6 && !siege.night.companies[u.id].routed && siege.night.companies[u.id].perch == nil && siege.night.companies[u.id].job != .ram
        }
        guard let u = fit.min(by: { away($0, from) < away($1, from) }) else { state.due[side] = siege.clock + 40; return }
        let errand: Under.Errand = attacker ? .unbar : prey(siege) != nil ? .strike : .word
        siege.send(.companies([u.id], .hold(.zone(attacker ? UnderLink.gather : 17))), for: attacker)
        state.tries[side] += 1
        state.plan = Plan(company: u.id, attacker: attacker, errand: errand, sent: siege.clock)
    }

    private func follow(_ siege: Siege) {
        guard var plan = state.plan, !plan.inside else { return }
        let u = siege.units[plan.company], c = siege.night.companies[plan.company]
        if u.hp <= 0 || c.routed || siege.clock - plan.sent > 1000 {
            state.log.append(String(format: "%.0f %@ never got there", siege.clock, plan.attacker ? "host" : "ward"))
            if u.hp > 0 { siege.send(.release([plan.company]), for: plan.attacker) }
            state.plan = nil
            return
        }
        let at = plan.attacker ? Site.zones[UnderLink.gather].at : UnderLink.court
        if plan.there == nil, away(u, at) < 15, u.target == nil { plan.there = siege.clock }
        if let there = plan.there, siege.clock - there > (plan.attacker ? 85 : 30) {
            if plays[plan.attacker ? 0 : 1] == .walk {
                if siege.clock - there > 1100 { siege.send(.release([plan.company]), for: plan.attacker); state.plan = nil; return }
            } else if state.under.enter(plan.attacker, company: plan.company, men: plan.errand == .word ? 6 : min(Under.party, u.hp * Double(Siege.companySize) * 0.55), errand: plan.errand, at: siege.clock) {
                plan.inside = true
                state.log.append(String(format: "%.0f %@ in", siege.clock, plan.attacker ? "host" : "ward"))
            } else { siege.send(.release([plan.company]), for: plan.attacker); state.plan = nil; return }
        }
        state.plan = plan
    }

    private func seek(_ siege: Siege) {
        for side in 0..<2 where !state.under.facts.knows[side] && plays[side] != .none {
            let near = siege.units.contains { u in
                guard u.attacker == (side == 0), u.hp > 0, u.target == nil else { return false }
                if side == 0 { return away(u, UnderLink.mouth) < 30 }
                let c = siege.night.companies[u.id]
                return c.job == .hold && c.aim == .zone(17) && away(u, UnderLink.court) < 20
            }
            if near, state.under.search(side == 0, seconds: 5, dark: 0.6) {
                state.log.append(String(format: "%.0f %@ finds the way", siege.clock, side == 0 ? "host" : "ward"))
                if side == 1 { state.under.post = max(state.under.post, 2) }
                if state.due[side] == nil { state.due[side] = siege.clock + 60 }
            }
        }
    }

    private func prey(_ siege: Siege) -> Int? {
        siege.units.filter { u in u.attacker && u.hp > 0 && [7, 10, 19, 20].contains { z in away(u, Site.zones[z].at) < Site.zones[z].radius + 8 } }.min { away($0, Site.zones[20].at) < away($1, Site.zones[20].at) }?.id
    }

    private func scene(_ siege: Siege) -> Under.Scene {
        var s = Under.Scene()
        s.clock = siege.clock
        s.storm = rain.isEmpty ? siege.night.storm : Nightfall.storm(rain, siege.clock / 3000)
        let ward = siege.units.filter { !$0.attacker && $0.hp > 0 && !siege.night.companies[$0.id].routed }
        s.din = min(1, Double(ward.filter { $0.target != nil && away($0, UnderLink.court) < 75 }.count) / 3)
        let host = siege.units.filter { $0.attacker && $0.hp > 0 && $0.id != state.plan?.company && !siege.night.companies[$0.id].routed }
        let doors: [(Int, Site.Spot, Double)] = [(9, Site.Spot(-8, -90), 17), (8, Site.Spot(0, -52), 17), (4, Site.Spot(8, -112), 26)]
        s.gate = doors.first { d in siege.night.gates[d.0] > 0 && host.filter { away($0, d.1) < d.2 }.count >= 2 }?.0
        if let near = ward.filter({ $0.target == nil }).min(by: { away($0, UnderLink.court) < away($1, UnderLink.court) }) {
            s.help = min(110, max(35, 25 + away(near, UnderLink.court) / 1.2))
            s.men = max(14, near.hp * 40)
        } else { s.help = 110; s.men = 14 }
        s.prey = prey(siege)
        return s
    }

    private func settle(_ d: Under.Deed, _ siege: Siege) {
        let size = Double(Siege.companySize)
        func near(_ attacker: Bool) -> Int? { siege.units.filter { $0.attacker == attacker && $0.hp > 0 }.min { away($0, UnderLink.court) < away($1, UnderLink.court) }?.id }
        switch d {
        case .lost(let company, let men): state.hits.append(Deed(unit: company, gate: -1, attacker: !siege.units[company].attacker, amount: men / size, shock: 0))
        case .hurt(let attacker, let men): if let i = near(attacker) { state.hits.append(Deed(unit: i, gate: -1, attacker: !attacker, amount: men / size, shock: 0)) }
        case .open(let gate): state.hits.append(Deed(unit: -1, gate: gate, attacker: true, amount: 40, shock: 0)); state.log.append(String(format: "%.0f gate %d opened from inside", siege.clock, gate))
        case .stores(let share): siege.spend(false, share: share); state.log.append(String(format: "%.0f stores burnt %.0f%%", siege.clock, share * 100))
        case .fear(let attacker, let amount): for u in siege.units where u.attacker == attacker && u.hp > 0 { state.hits.append(Deed(unit: u.id, gate: -1, attacker: !attacker, amount: 0, shock: amount)) }
        case .strike(let unit, let men): state.hits.append(Deed(unit: unit, gate: -1, attacker: false, amount: men / size, shock: 0.12))
        case .word(let seconds): siege.hasten(false, by: seconds)
        case .learnt(let attacker): state.log.append(String(format: "%.0f %@ learns of it", siege.clock, attacker ? "host" : "ward"))
        case .alarm: state.log.append(String(format: "%.0f alarm", siege.clock))
        case .told: break
        }
    }
}
