import Foundation
import Dispatch

struct Dice {
    var state: UInt64
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var v = state
        v = (v ^ (v >> 30)) &* 0xBF58_476D_1CE4_E5B9
        v = (v ^ (v >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((v ^ (v >> 31)) >> 11) / 9_007_199_254_740_992
    }
}

final class Night {
    enum Staff { case all, none, attackers, defenders, only(Int) }

    struct Company {
        var attacker: Bool
        var wing: Int
        var hp = 1.0
        var morale = 1.0
        var fatigue = 0.0
        var line = true
        var broken = false
        var wave = 0
    }

    static let fronts = [4, 1, 5]
    static let outward = [Site.Spot(0, -1), Site.Spot(0, 1), Site.Spot(1, 0)]
    let captains: Captains
    let staff: Staff
    var companies: [Company] = []
    var reserves = [10, 7]
    var ground = [0.0, 0.0, 0.0]
    var gates = [1.0, 1.0, 1.0]
    var dice: Dice
    var second = 0
    var winner: Bool?
    var edge: Double
    var waits = [[0.0, 0, 0], [0.0, 0, 0]]
    var luck = [[1.0, 1, 1], [1.0, 1, 1]]
    var tweak: ((Bool, Int, inout Conduct) -> Void)?

    init(seed: Int, staff: Staff, edge: Double = 1.46, short: (Bool, Int) = (true, 0)) {
        captains = CaptainCheck.seated(seed: UInt64(seed), tuning: .night)
        self.staff = staff
        self.edge = edge
        dice = Dice(state: UInt64(seed) &* 6151)
        for side in [true, false] {
            for wing in 0..<3 { for n in 0..<3 { companies.append(Company(attacker: side, wing: wing, line: n < 2)) } }
        }
        for i in companies.indices { companies[i].hp = 0.85 + 0.15 * dice.next() }
        for n in 0..<short.1 { companies[(short.0 ? 0 : 9) + [3, 1, 7, 4][n]].hp = 0 }
        luck = (0..<2).map { _ in
            let army = 1 + 0.3 * (dice.next() + dice.next() - 1)
            return (0..<3).map { _ in army * (1 + 0.24 * (dice.next() + dice.next() - 1)) }
        }
        for i in 0..<8 {
            let keep: Bool
            switch staff {
            case .all: keep = true
            case .none: keep = false
            case .attackers: keep = i > 3
            case .defenders: keep = i < 4
            case .only(let id): keep = i == id
            }
            if !keep { captains.assign(i, wing: nil) }
        }
        if case .only(let id) = staff, id == 2 || id == 5 { captains.assign(id, wing: 1) }
    }

    func place(_ i: Int) -> (Double, Double) {
        let c = companies[i]
        let gate = Site.gates[Night.fronts[c.wing]].at, out = Night.outward[c.wing]
        let front = gates[c.wing] > 0 ? 6 : 2 - ground[c.wing] * 12
        let depth = c.broken ? (c.attacker ? 40.0 : -20) : c.attacker ? front + 3.5 + (c.line ? 0 : 14) : min(-5, front - 5) - (c.line ? 0 : 9)
        let across = Double(i % 3 - 1) * 5
        return (gate.x + out.x * depth - out.z * across, gate.z + out.z * depth + out.x * across)
    }

    var field: FieldState {
        FieldState(companies: companies.indices.map { i in
            let c = companies[i], p = place(i)
            return FieldState.Company(id: i, attacker: c.attacker, wing: c.wing, x: p.0, z: p.1, strength: c.hp, morale: c.morale,
                                      archers: i % 3 == 1, engaged: c.line && fighting(c.wing), broken: c.broken,
                                      folk: i % 3 == 2 ? (c.attacker ? .orcs : .men) : (c.attacker ? [Folk.goblins, .orcs, .clans] : [.elves, .men, .dwarves])[c.wing])
        }, open: {
            let fallen = Set((0..<3).filter { gates[$0] <= 0 }.map { Night.fronts[$0] }).union([6, 7])
            return [fallen, fallen.union([8, 9])]
        }())
    }

    var lull: Bool { let t = second % 600; return t > 420 }

    func fighting(_ wing: Int) -> Bool {
        !lull && [true, false].allSatisfy { side in companies.contains { $0.attacker == side && $0.wing == wing && $0.line && $0.hp > 0 && !$0.broken } }
    }

    func advance() {
        second += 1
        captains.step(field, dt: 1)
        let rules = [true, false].map { side in (0..<3).map { wing -> Conduct in
            var c = captains.conduct(attacker: side, wing: wing)
            tweak?(side, wing, &c)
            return c
        } }
        var harm = [Double](repeating: 0, count: companies.count)
        for wing in 0..<3 {
            let fight = fighting(wing)
            for side in [true, false] {
                let rule = rules[side ? 0 : 1][wing]
                let mine = companies.indices.filter { companies[$0].attacker == side && companies[$0].wing == wing && companies[$0].hp > 0 }
                let line = mine.filter { companies[$0].line && !companies[$0].broken }
                let foes = companies.indices.filter { companies[$0].attacker != side && companies[$0].wing == wing && companies[$0].line && !companies[$0].broken && companies[$0].hp > 0 }
                if fight {
                    for i in line {
                        let c = companies[i]
                        let shut = gates[wing] > 0 ? 0.3 : 1
                        let push = (0.0019 + 0.0005 * (rule.boldness - 0.5)) * shut * rule.power * (side ? edge : 1) * luck[side ? 0 : 1][wing] * (0.5 + 0.5 * c.hp) * (1 - 0.4 * c.fatigue) * (0.7 + 0.3 * c.morale)
                        if !foes.isEmpty { harm[foes[i % foes.count]] += push * (0.7 + 0.6 * dice.next()) }
                        harm[i] += 0.0005 * shut * (rule.boldness - 0.5)
                    }
                    if side, gates[wing] > 0 { gates[wing] = max(0, gates[wing] - Double(line.count) / 1500 * rule.craft) }
                }
                for i in mine {
                    let active = fight && companies[i].line && !companies[i].broken
                    companies[i].fatigue = min(1, max(0, companies[i].fatigue + (active ? 1.0 / 260 : -rule.rest / 170)))
                    companies[i].morale += rule.morale + (active ? 0 : companies[i].broken ? 0.0035 * rule.rally : 0.0012)
                    if !active { companies[i].hp = min(0.95, companies[i].hp + 0.00012 * rule.mending) }
                }
                if let tired = line.max(by: { companies[$0].fatigue < companies[$1].fatigue }),
                   companies[tired].fatigue > rule.rotateAt || companies[tired].hp < rule.withdrawAt,
                   let fresh = mine.filter({ !companies[$0].line && !companies[$0].broken && companies[$0].fatigue < companies[tired].fatigue - 0.15 && companies[$0].hp > rule.withdrawAt })
                    .max(by: { companies[$0].hp - companies[$0].fatigue < companies[$1].hp - companies[$1].fatigue }) {
                    waits[side ? 0 : 1][wing] += 1
                    if waits[side ? 0 : 1][wing] >= rule.reaction {
                        waits[side ? 0 : 1][wing] = 0
                        companies[tired].line = false
                        companies[fresh].line = true
                    }
                } else {
                    waits[side ? 0 : 1][wing] = 0
                }
                let ready = mine.filter { !companies[$0].broken }
                if ready.filter({ companies[$0].line }).count < min(2, ready.count),
                   let any = ready.filter({ !companies[$0].line }).max(by: { companies[$0].hp < companies[$1].hp }) { companies[any].line = true }
            }
            if gates[wing] <= 0 {
                let holds = [true, false].map { side in companies.filter { $0.attacker == side && $0.wing == wing && $0.line && !$0.broken && $0.hp > 0 }.reduce(0) { $0 + $1.hp } }
                ground[wing] = min(1, max(0, ground[wing] + (holds[0] - holds[1]) * 0.0011))
            }
        }
        for i in companies.indices {
            companies[i].hp = max(0, companies[i].hp - harm[i])
            companies[i].morale = min(1, max(0, companies[i].morale - harm[i]))
            if companies[i].morale < 0.22 { companies[i].broken = true; companies[i].line = false }
            if companies[i].morale > 0.55 { companies[i].broken = false }
            let army = companies[i].attacker ? 0 : 1
            if companies[i].hp < 0.05 {
                companies[i].hp = 0
                if reserves[army] > 0, second % 60 == 0 {
                    reserves[army] -= 1
                    companies[i] = Company(attacker: companies[i].attacker, wing: companies[i].wing, line: false, wave: companies[i].wave + 1)
                }
            }
        }
        if ground.contains(where: { $0 >= 1 }) { winner = true }
        if second >= 3000 { winner = winner ?? false }
        if !companies.contains(where: { $0.attacker && $0.hp > 0 }) { winner = false }
    }

    func run() -> Bool {
        while winner == nil { advance() }
        return winner!
    }
}

@main
struct CaptainCheck {
    static var failures = 0
    static let lock = NSLock()

    static func check(_ value: Bool, _ name: String) {
        lock.lock()
        print("\(value ? "ok  " : "FAIL") \(name)")
        if !value { failures += 1 }
        lock.unlock()
    }

    static func spread<T>(_ count: Int, _ body: @escaping (Int) -> T) -> [T] {
        var out = [T?](repeating: nil, count: count)
        let lock = NSLock()
        let workers = ProcessInfo.processInfo.environment["WORKERS"].flatMap { Int($0) } ?? 4
        DispatchQueue.concurrentPerform(iterations: workers) { w in
            for k in stride(from: w, to: count, by: workers) {
                let value = body(k)
                lock.lock()
                out[k] = value
                lock.unlock()
            }
        }
        return out.map { $0! }
    }

    static func company(_ id: Int, _ attacker: Bool, _ wing: Int, _ x: Double, _ z: Double, engaged: Bool = false) -> FieldState.Company {
        FieldState.Company(id: id, attacker: attacker, wing: wing, x: x, z: z, engaged: engaged)
    }

    static func melee(_ wing: Int = 1, morale: Double = 0.7) -> FieldState {
        let x = [0.0, 0, 30][wing]
        var a = company(0, true, wing, x, -14, engaged: true), d = company(1, false, wing, x, -20, engaged: true)
        a.morale = morale
        d.morale = morale
        return FieldState(companies: [a, d], open: [[0, 1, 2, 6, 7], [0, 1, 2, 6, 7, 8]])
    }

    static func seated(seed: UInt64 = 1, tuning: CaptainTuning = plain) -> Captains {
        let c = Captains(seed: seed, tuning: tuning)
        for (id, wing) in [1, 0, 3, 2, 1, 3, 0, 2].enumerated() { c.assign(id, wing: wing) }
        _ = c.takeEvents()
        return c
    }

    static let plain: CaptainTuning = { var t = CaptainTuning.night; t.mood = 0; return t }()

    static func safe() -> CaptainTuning {
        var t = plain
        t.hazard = 0
        t.arrowHazard = 0
        return t
    }

    static func data(_ c: Captains) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try! e.encode(c)
    }

    static func traits() {
        let c = Captains(tuning: plain)
        check(c.all.allSatisfy { c.captain(attacker: $0.attacker, wing: $0.id % 4) == $0.id }, "captains start with the wings Siege gives them")
        for (id, wing) in [1, 0, 3, 2, 1, 3, 0, 2].enumerated() { c.assign(id, wing: wing) }
        let base = Conduct()
        func own(_ i: Int) -> Conduct { c.conduct(attacker: i > 3, wing: c.all[i].wing!, folk: c.all[i].folk) }
        let all = (0..<8).map(own)
        let orrel = all[0], vey = all[1], thule = all[2], carrow = all[3], venn = all[4], rusk = all[5], coil = all[6], ashe = all[7]
        check(venn.boldness == all.map(\.boldness).max()! && venn.withdrawAt == all.map(\.withdrawAt).min()!, "Venn is boldest and withdraws last")
        check(carrow.rally == all.map(\.rally).max()! && carrow.spacing == all.map(\.spacing).min()!, "Carrow steadies most and stands closest")
        check(thule.mending == all.map(\.mending).max()! && thule.rotateAt == all.map(\.rotateAt).min()!, "Thule looks after the wounded and rotates soonest")
        check(rusk.craft == all.map(\.craft).max()!, "Rusk has the best haulers")
        check(coil.reaction == all.map(\.reaction).min()! && coil.initiative == all.map(\.initiative).max()!, "Coil reacts first and acts most on initiative")
        check(vey.sight == all.map(\.sight).max()! && vey.spacing == all.map(\.spacing).max()!, "Vey sees furthest and stands widest")
        check(orrel.reaction < base.reaction && orrel.boldness > 0.5 && ashe.initiative > 0.8, "Orrel is quick and firm, Ashe goes unasked")
        check(all.allSatisfy { (0.92...1.03).contains($0.power) && (0.7...1.3).contains($0.rally) && (0.75...1.25).contains($0.craft) && (0.8...1.2).contains($0.sight) && (0.75...1.25).contains($0.mending) }, "effects stay modest")
        c.setPosture(attacker: false, wing: 1, press: 1)
        check(c.conduct(attacker: false, wing: 1, folk: .men).boldness > orrel.boldness, "commander's posture shifts boldness")
        c.assign(2, wing: nil)
        check(c.conduct(attacker: false, wing: 3).rule == .deputy && c.conduct(attacker: true, wing: 9) == Conduct(), "wing without a captain has a deputy")
        check(Set(c.all.map(\.history)).count == 8 && c.all.allSatisfy { $0.history.count > 120 && !$0.title.isEmpty }, "every captain has a history")
    }

    static func mixed(_ side: Bool, _ folks: [Folk], engaged: Bool = false, morale: Double = 0.7, wing: Int = 1) -> FieldState {
        FieldState(companies: folks.enumerated().map { n, f in
            var c = company(n, side, wing, Double(n) * 4, side ? 30 : -22, engaged: engaged)
            c.folk = f
            c.morale = morale
            return c
        })
    }

    static func peoples() {
        func strain(_ id: Int, _ folks: [Folk], minutes: Double = 20, engaged: Bool = false) -> (Conduct, [CaptainEvent]) {
            let c = seated(tuning: safe())
            c.assign(id, wing: 1)
            for _ in 0..<Int(minutes * 6) { c.step(mixed(id > 3, folks, engaged: engaged), dt: 10) }
            return (c.conduct(attacker: id > 3, wing: 1), c.takeEvents())
        }
        let own = strain(4, [.orcs, .orcs, .orcs]), forced = strain(4, [.orcs, .clans, .clans]), clan = strain(7, [.clans, .clans, .clans])
        print(String(format: "     strain after 20 idle minutes: Venn with orcs %.2f, Venn with orcs and clans %.2f, Ashe with clans %.2f", own.0.strain, forced.0.strain, clan.0.strain))
        check(own.0.strain < 0.05 && clan.0.strain < 0.05 && forced.0.strain > 0.4, "hill clans chafe under the warlord, not under their own chief")
        check(forced.1.contains { $0.kind == .quarrel } && forced.0.reaction > own.0.reaction * 1.2 && forced.0.rally < own.0.rally, "a quarrel is announced and slows the wing")
        let vey = strain(1, [.elves, .dwarves]), carrow = strain(3, [.elves, .dwarves]), thule = strain(2, [.elves, .dwarves]), orrel = strain(0, [.elves, .dwarves])
        print(String(format: "     elves and dwarves in one wing: Vey %.2f, Carrow %.2f, Orrel %.2f, Thule %.2f", vey.0.strain, carrow.0.strain, orrel.0.strain, thule.0.strain))
        check(thule.0.strain < orrel.0.strain && orrel.0.strain < vey.0.strain && orrel.0.strain < carrow.0.strain, "Thule and Orrel keep the peace between elves and dwarves")
        let c = seated(tuning: safe())
        c.assign(0, wing: 1)
        let before = c.friction(.elves, .dwarves)
        for _ in 0..<180 { c.step(mixed(false, [.elves, .dwarves], engaged: true), dt: 10) }
        check(c.friction(.elves, .dwarves) < before * 0.6 && c.friction(.elves, .men) == Folk.elves.friction(.men), "fighting side by side earns respect")
        check(c.bond(0, with: .elves) > 0.65 && c.bond(1, with: .dwarves) == 0.25, "a captain earns trust from those they lead in battle")
        let a = seated()
        var f = mixed(true, [.orcs, .orcs])
        f.companies += [Folk.clans, .goblins].enumerated().map { n, folk in var c = company(9 + n, true, 2 + n, 30, 30); c.folk = folk; return c }
        a.step(f, dt: 1)
        check(a.accord(attacker: true, wing: 1, other: 2) < a.accord(attacker: true, wing: 1, other: 3) && a.accord(attacker: true, wing: 1, other: 1) == 1, "orcs help goblins sooner than clans")
        let led = seated(), given = seated()
        given.assign(4, wing: 2)
        check(led.conduct(attacker: true, wing: 2, folk: .clans).reaction < given.conduct(attacker: true, wing: 2, folk: .clans).reaction, "a people follows its own captain faster")
    }

    static func envoys() {
        let c = seated(tuning: safe())
        check(c.envoy(for: .warden, attacker: false) == 2 && c.envoy(for: .eagle, attacker: false) == 1 && c.envoy(for: .dragon, attacker: true) == 5 && c.envoy(for: .herald, attacker: true) == 4 && c.envoy(for: .troll, attacker: true) == 5, "each creature has a fitting envoy")
        check(c.voice(3, to: .warden) < 0.1 && c.voice(6, to: .eagle) == 0 && c.voice(7, to: .warden) > c.voice(4, to: .warden), "wardens do not hear an axe-captain, eagles do not hear goblins")
        let wood = Site.zones[7].at
        func quiet(_ out: Bool = true) -> FieldState {
            var f = mixed(false, [.elves, .elves], wing: 0)
            if out { f.open[1].insert(3) }
            return f
        }
        c.step(quiet(), dt: 10)
        check(!c.parley(3, with: .warden, at: wood, field: quiet()) && !c.parley(1, with: .warden, at: wood, field: quiet(false)), "no envoy without a voice or a way out")
        func send(_ id: Int, seed: Int) -> (CaptainEvent?, Double) {
            let c = seated(seed: UInt64(seed + 1), tuning: safe())
            c.step(quiet(), dt: 10)
            _ = c.takeEvents()
            guard c.parley(id, with: .warden, at: wood, field: quiet()) else { return (nil, 0) }
            for s in 1..<240 {
                c.step(quiet(), dt: 5)
                if let e = c.takeEvents().first(where: { $0.kind == .spoke }) { return (e, Double(s) / 12) }
            }
            return (nil, 0)
        }
        let vey = spread(100) { send(1, seed: $0) }, orrel = spread(100) { send(0, seed: $0) }
        func skill(_ list: [(CaptainEvent?, Double)]) -> Double { list.reduce(0) { $0 + ($1.0?.skill ?? 0) } / Double(list.count) }
        print(String(format: "     to the wardens on foot: Vey speaks after %.1f min with skill %.2f, Orrel after %.1f min with skill %.2f", vey[0].1, skill(vey), orrel[0].1, skill(orrel)))
        check((vey + orrel).allSatisfy { $0.0 != nil && $0.0!.creature == .warden && $0.1 > 3 && $0.1 < 15 }, "an errand on foot takes minutes and always ends in a hearing")
        check(skill(vey) > skill(orrel) + 0.1 && Set(vey.map { $0.0!.skill }).count > 50, "the better voice is the better envoy, and no two hearings are alike")
        let d = seated(tuning: safe())
        d.step(quiet(), dt: 10)
        _ = d.parley(1, with: .warden, at: wood, field: quiet())
        check(d.all[1].status == .envoy && d.conduct(attacker: false, wing: 0).rule == .deputy && !d.assign(1, wing: 2), "the wing has only a deputy while its captain is away")
        d.step(quiet(), dt: 60)
        let copy = try! JSONDecoder().decode(Captains.self, from: data(d))
        for x in [d, copy] { for _ in 0..<90 { x.step(quiet(), dt: 10) } }
        check(d.all[1].status == .commanding && data(copy) == data(d), "the envoy returns to command, and an errand survives saving")
    }

    static func wizard() {
        let c = seated(tuning: safe())
        var field = mixed(false, [.men, .men], engaged: true, morale: 0.3, wing: 3)
        for _ in 0..<270 { c.step(field, dt: 10) }
        let first = c.takeEvents()
        let spells = first.filter { $0.kind == .courage }
        check((1...4).contains(spells.count) && zip(spells, spells.dropFirst()).allSatisfy { $1.time - $0.time >= 300 }, "Thule gave courage \(spells.count) times in 45 minutes")
        let n = seated(tuning: safe())
        n.step(field, dt: 1)
        let before = n.conduct(attacker: false, wing: 3).courage, spent = n.all[2]
        check(n.workings.count == 1 && spent.stamina < 0.65 && spent.hp < 0.95 && spent.acting == 6, "a working costs strength and health, and shows")
        n.step(field, dt: 60)
        check(n.workings.isEmpty && n.conduct(attacker: false, wing: 3).courage < before, "it lasts under a minute")
        field = mixed(false, [.men, .men], wing: 3)
        let l = seated(tuning: safe())
        l.step(field, dt: 1)
        field.threats = [.init(creature: .herald, x: 5, z: -10, attacker: true)]
        l.step(field, dt: 2)
        check(l.workings.first?.kind == .light && l.workings[0].x == 5, "light answers a Herald overhead")
        let w = seated(tuning: safe())
        field.threats = []
        field.coming = hard
        field.comingIn = 480
        w.step(field, dt: 30)
        check(w.takeEvents().filter { $0.kind == .foretold }.count == 1, "Thule warns once of a storm")
        func promise(_ thule: Bool) -> CaptainAnswer {
            let c = seated(tuning: safe())
            c.assign(0, wing: 1)
            var f = wing(Site.zones[5].at, false, sky: fair)
            f.companies = f.companies.map { var c = $0; c.wing = 1; return c }
            c.step(f, dt: 2)
            if !thule { while c.all[2].status != .wounded && c.all[2].alive { c.strike(x: c.all[2].x, z: c.all[2].z, radius: 1) } }
            f.coming = hard
            f.comingIn = 60
            return c.propose(attacker: false, wing: 1, to: Site.zones[7].at, column: MarchColumn(), field: f, via: ridge)
        }
        check(promise(true).forecast.losses > promise(false).forecast.losses * 1.5, "with Thule's warning the forecast counts the storm")
    }

    static let ridge = [Site.zones[19].at, Site.zones[20].at]

    static func command() {
        let c = seated(tuning: safe())
        let field = FieldState(companies: [company(0, false, 0, -30, -20), company(1, false, 1, 0, -20), company(2, false, 2, 30, -20)])
        c.step(field, dt: 5)
        _ = c.takeEvents()
        check(!c.assign(0, wing: 1) && !c.assign(9, wing: 0) && !c.assign(0, wing: 7), "invalid assignments refused")
        check(c.assign(0, wing: 2), "captain reassigned")
        check(c.all[3].status == .staff && c.all[3].wing == nil && c.captain(attacker: false, wing: 1) == nil, "old captain relieved, old wing passes to deputy")
        check(c.conduct(attacker: false, wing: 2).rule == .riding, "command waits for arrival")
        c.step(field, dt: 40)
        let kinds = c.takeEvents().map(\.kind)
        check(c.all[0].status == .commanding && abs(c.all[0].x - 30) < 16 && kinds.contains(.tookCommand) && kinds.contains(.assigned) && kinds.contains(.relieved), "captain rides over and takes command")
        check(!c.initiative(attacker: false, wing: 2, urgency: 0.1), "small matters wait for orders")
        check(c.initiative(attacker: false, wing: 2, urgency: 0.7) && !c.initiative(attacker: false, wing: 2, urgency: 0.7), "initiative acts once, then waits")
        let wait = c.receive(attacker: false, wing: 2)
        check(wait > 5 && wait < 40 && c.all[0].acting == 3, String(format: "order acknowledged with a signal, acted on after %.0f s", wait))
        var strays = 0
        for _ in 0..<600 {
            c.step(field, dt: 1)
            if hypot(c.all[1].x + 30, c.all[1].z + 20) > 16 { strays += 1 }
        }
        check(strays == 0, "captain stays near the banner")
    }

    static func casualties() {
        var sure = safe()
        sure.fatal = 0
        let c = seated(tuning: sure)
        let field = melee()
        c.step(field, dt: 30)
        _ = c.takeEvents()
        var tries = 0
        while c.all[0].status == .commanding && tries < 60 {
            c.strike(x: c.all[0].x, z: c.all[0].z, radius: 0.5)
            tries += 1
        }
        check(c.all[0].status == .wounded && c.conduct(attacker: false, wing: 1).rule == .faltering, "wounded captain leaves the wing faltering")
        let hurt = c.conduct(attacker: false, wing: 1)
        check(hurt.reaction > 25 && hurt.initiative < 0.35 && hurt.morale < 0 && hurt.power < 0.98, "faltering slows orders, initiative and morale")
        check(!c.initiative(attacker: false, wing: 1, urgency: 1) && !c.assign(0, wing: 0), "no initiative while faltering, wounded captain cannot be moved")
        c.step(field, dt: 65)
        check(c.conduct(attacker: false, wing: 1).rule == .deputy, "deputy steps up after about a minute")
        var minutes = 1.0
        while c.all[0].status != .commanding && minutes < 40 {
            c.step(field, dt: 15)
            minutes += 0.25
        }
        check(minutes > 3 && minutes < 15 && c.all[0].status == .commanding, String(format: "captain recovers and returns after %.0f minutes", minutes))
        let kinds = Set(c.takeEvents().map(\.kind))
        check(kinds.isSuperset(of: [.wounded, .faltering, .deputy, .returned, .tookCommand]), "casualty events")

        var deadly = safe()
        deadly.fatal = 1
        let k = seated(tuning: deadly)
        k.step(field, dt: 5)
        for _ in 0..<40 { k.strike(x: k.all[4].x, z: k.all[4].z, radius: 0.5) }
        check(!k.all[4].alive && k.all[4].acting == 5 && k.captain(attacker: true, wing: 1) == nil, "captain can be killed")
        k.step(field, dt: 1200)
        check(!k.all[4].alive && !k.assign(4, wing: 0) && k.conduct(attacker: true, wing: 1).rule == .deputy, "death is permanent, the deputy keeps command")
        check(k.assign(7, wing: 1), "another captain can take the wing")
    }

    static func duels() {
        var eager = safe()
        eager.duelChance = 20
        let results = spread(400) { seed -> (Double, Int?, Bool, Int) in
            let c = seated(seed: UInt64(seed + 1), tuning: eager)
            var began: Double?, loser: Int?, killed = false, lulls = 0
            var still = 0.0
            for _ in 0..<(600 * 10) {
                c.step(melee(morale: 0.4), dt: 0.1)
                for e in c.takeEvents() {
                    if e.kind == .crossed { began = began ?? e.time }
                    if e.kind == .wounded || e.kind == .killed { loser = e.captain; killed = e.kind == .killed }
                    if e.kind == .parted, let began { return (e.time - began, c.all[0].hp < 0.8 ? 0 : c.all[4].hp < 0.8 ? 4 : loser, killed || !c.all[0].alive || !c.all[4].alive, lulls) }
                }
                if began != nil {
                    if c.all[0].acting < 2 && c.all[4].acting < 2 { still += 0.1 } else { if still > 3 { lulls += 1 }; still = 0 }
                }
            }
            return (-1, nil, false, 0)
        }
        let fought = results.filter { $0.0 >= 0 }
        let lengths = fought.map(\.0).sorted()
        let mid = lengths.isEmpty ? 0 : lengths[lengths.count / 2]
        let within = lengths.filter { (55...180).contains($0) }.count
        let wins = fought.filter { $0.1 == 4 }.count, losses = fought.filter { $0.1 == 0 }.count
        let deaths = fought.filter(\.2).count
        print("     Orrel and Venn met \(fought.count) times: median \(Int(mid)) s, \(within) lasted 1 to 3 minutes, Orrel won \(wins), Venn won \(losses), \(fought.count - wins - losses) broke off, \(deaths) deaths")
        check(fought.count > 380 && mid >= 60 && mid <= 170 && within * 10 > fought.count * 7, "duels last one to three minutes")
        check(abs(wins - losses) * 5 < wins + losses, "Orrel and Venn are even")
        check(deaths * 8 < fought.count, "duels rarely kill")
        check(fought.reduce(0) { $0 + $1.3 } > fought.count, "duels have lulls")
        let c = seated(tuning: eager)
        c.assign(1, wing: 1)
        c.assign(5, wing: 1)
        var met = false
        for _ in 0..<1200 {
            c.step(melee(morale: 0.2), dt: 1)
            met = met || c.all[1].duel != nil || c.all[5].duel != nil
        }
        check(!met, "Vey and Rusk never duel")
    }

    static func reports() {
        func error(_ id: Int) -> (Double, Double) {
            let c = seated()
            let side = id > 3
            c.assign(id, wing: 0)
            var spread = 0.0, mean = 0.0
            for n in 0..<400 {
                let r = c.report(.contact, attacker: side, wing: 0, subject: n, strength: 1, x: 0, z: 0, distance: 30, darkness: 0.5)
                spread += hypot(r.x, r.z)
                mean += r.strength
            }
            return (spread / 400, mean / 400)
        }
        let vey = error(1), venn = error(4)
        check(vey.0 * 3 < venn.0, String(format: "Vey places enemies within %.1f m on average, Venn %.1f m", vey.0, venn.0))
        check(abs(vey.1 - 1) < 0.03 && venn.1 < 0.88, String(format: "Venn understates the enemy: %.2f of true strength", venn.1))
        let a = seated(), b = seated()
        let one = a.report(.pressed, attacker: true, wing: 0, subject: 4, strength: 1, x: 3, z: 4, distance: 20, darkness: 1)
        _ = b.report(.contact, attacker: false, wing: 2, subject: 9, strength: 1, x: 0, z: 0, distance: 20, darkness: 1)
        check(one == b.report(.pressed, attacker: true, wing: 0, subject: 4, strength: 1, x: 3, z: 4, distance: 20, darkness: 1), "reports do not depend on call order")
        let lines = Set(CaptainReport.Topic.allCases.flatMap { t in (0..<4).flatMap { w in [true, false].map { a.report(t, attacker: $0, wing: w, subject: 0, strength: 1, x: 0, z: 0, distance: 0, darkness: 0).text } } })
        check(lines.count == 64, "every captain has their own words")
    }

    static func passages() {
        for (gate, start, goal) in [(1, Site.Spot(0, 30), Site.Spot(0, -20)), (4, Site.Spot(8, -130), Site.Spot(6, -91)), (5, Site.Spot(80, -34), Site.Spot(34, -22)), (3, Site.Spot(-84, -34), Site.Spot(-34, -22))] {
            for open in [false, true] {
                let c = seated(tuning: safe())
                var field = FieldState(companies: [company(0, true, 0, start.x, start.z)], open: [open ? [gate] : [], []])
                c.step(field, dt: 1)
                field.companies = [company(0, true, 0, goal.x, goal.z)]
                var legal = true
                var last = Site.Spot(c.all[6].x, c.all[6].z)
                for _ in 0..<(60 * 150) {
                    c.step(field, dt: 1.0 / 60)
                    let now = Site.Spot(c.all[6].x, c.all[6].z)
                    legal = legal && Trail.clear(last, now, gates: open ? [gate] : [], breaches: [])
                    last = now
                }
                let there = hypot(last.x - goal.x, last.z - goal.z) < 14 && Trail.clear(last, goal, gates: [], breaches: [])
                check(legal && there == open, "\(Site.gates[gate].name) \(open ? "open: captain passes with the wing" : "shut: captain stays outside")")
            }
        }
    }

    static let hard = FieldState.Sky(dark: 0.9, rain: 0.8, wind: 0.6, wet: 0.9)
    static let fair = FieldState.Sky(dark: 0.3, rain: 0, wind: 0.1, wet: 0.1)

    static func wing(_ at: Site.Spot, _ attacker: Bool = true, sky: FieldState.Sky = fair, link: Double? = 5) -> FieldState {
        FieldState(companies: (0..<3).map { company($0, attacker, 0, at.x + Double($0) - 1, at.z) }, open: [[6, 7], Set(0..<10)], sky: sky,
                   links: [[link, 5, 5, 5], [link, 5, 5, 5]])
    }

    static func led(_ id: Int, tuning: CaptainTuning? = nil, seed: UInt64 = 1) -> Captains {
        let c = seated(seed: seed, tuning: tuning ?? safe())
        for i in (id > 3 ? 4..<8 : 0..<4) { c.assign(i, wing: nil) }
        c.assign(id, wing: 0)
        return c
    }

    struct Trip { var arrived = false, back = false, minutes = 0.0, losses = 0.0, cohesion = 1.0, low = 1.0, kinds: [CaptainEvent.Kind] = [], answer: CaptainAnswer.Kind = .impossible, promised = 0.0 }

    static func travel(_ id: Int, _ column: MarchColumn = MarchColumn(), sky: FieldState.Sky = fair, later: FieldState.Sky? = nil, link: Double? = 5, insist: Bool = false, seed: UInt64 = 1, to goal: Site.Spot = Site.zones[7].at) -> Trip {
        let c = led(id, seed: seed)
        var at = Site.zones[5].at, trip = Trip()
        c.step(wing(at, id > 3, sky: sky, link: 5), dt: 20)
        _ = c.takeEvents()
        let a = c.propose(attacker: id > 3, wing: 0, to: goal, column: column, field: wing(at, id > 3, sky: sky), via: ridge, insist: insist)
        trip.answer = a.kind
        trip.promised = a.forecast.seconds / 60
        guard a.kind != .refuses, a.kind != .impossible else { return trip }
        for step in 0..<7200 {
            if c.march(attacker: id > 3, wing: 0) == nil {
                trip.arrived = !trip.back
                break
            }
            c.step(wing(at, id > 3, sky: step > 120 ? later ?? sky : sky, link: step > 60 ? link : 5), dt: 1)
            if let m = c.march(attacker: id > 3, wing: 0), m.leg < m.legs.count {
                let to = m.legs[m.leg].to, d = max(0.01, hypot(to.x - at.x, to.z - at.z)), go = min(d, m.speed)
                at = Site.Spot(at.x + (to.x - at.x) / d * go, at.z + (to.z - at.z) / d * go)
                trip.losses += m.lossRate
                trip.low = min(trip.low, m.cohesion)
            }
            trip.minutes += 1 / 60.0
            for e in c.takeEvents() {
                trip.kinds.append(e.kind)
                if e.kind == .turnedBack { trip.back = true }
            }
        }
        trip.cohesion = c.cohesion(attacker: id > 3, wing: 0)
        return trip
    }

    static func terrain() {
        check(Site.faults().isEmpty, "site plan is sound")
        let south = Site.zones[2].at, pass = Site.zones[10].at, keep = Site.zones[17].at
        check(Trail.route(from: south, to: keep, gates: [], breaches: []) == nil && Trail.route(from: south, to: keep, gates: [1, 6, 7, 8], breaches: []) != nil, "shut walls close every way in, open gates give one")
        check(Trail.route(from: south, to: Site.zones[12].at, gates: [], breaches: [.init(at: Site.Spot(15, 0), half: 5)]) != nil, "a breach is a way in")
        let round = Trail.route(from: south, to: pass, gates: [], breaches: [])!
        print("     that way: " + round.map { String(format: "(%.0f,%.0f) %.0f m at %.2f", $0.to.x, $0.to.z, $0.length, $0.pace) }.joined(separator: ", "))
        let plain = Trail.forecast(round, MarchColumn(heavy: 0, torches: true), fair), storm = Trail.forecast(round, MarchColumn(heavy: 0.8, torches: true), hard)
        print(String(format: "     round the fortress to the pass: %.0f min light in fair weather, %.0f min heavy in a storm, losses %.1f%% and %.1f%%", plain.seconds / 60, storm.seconds / 60, plain.losses * 100, storm.losses * 100))
        check(plain.seconds > 180 && storm.seconds > plain.seconds * 1.4 && storm.losses > plain.losses * 3, "weather, dark and armour cost time and lives")
        let ridge = [5, 19, 20, 7].map { Site.zones[$0].at }
        let legs = zip(ridge, ridge.dropFirst()).flatMap { Trail.route(from: $0, to: $1, gates: [], breaches: [])! }
        let light = Trail.forecast(legs, MarchColumn(heavy: 0), fair), heavy = Trail.forecast(legs, MarchColumn(heavy: 0.8), hard), dark = Trail.forecast(legs, MarchColumn(heavy: 0, torches: false), hard), lit = Trail.forecast(legs, MarchColumn(heavy: 0), hard)
        print(String(format: "     over the west ridge: light and fair %.0f min, %.1f%% lost, order %.2f; heavy in a storm %.0f min, %.1f%% lost, order %.2f", light.seconds / 60, light.losses * 100, light.cohesion, heavy.seconds / 60, heavy.losses * 100, heavy.cohesion))
        check(light.seconds > 480 && light.seconds < 960 && light.losses < 0.04 && heavy.losses > 0.12 && heavy.seconds > light.seconds * 1.5, "mountain crossings take real time and cost")
        check(dark.seen < lit.seen && dark.seconds > lit.seconds && dark.losses > lit.losses, "going dark hides a column but is slower and riskier")
        let peoples = [Folk.men, .elves, .dwarves, .trolls].map { Trail.forecast(legs, MarchColumn(heavy: 0.3, torches: false, folk: $0), hard) }
        print("     the same ridge in the dark without torches, men, elves, dwarves, trolls: " + peoples.map { String(format: "%.0f min %.1f%%", $0.seconds / 60, $0.losses * 100) }.joined(separator: ", "))
        check(peoples[1].seconds < peoples[0].seconds && peoples[1].losses < peoples[2].losses && peoples[2].losses < peoples[0].losses && peoples[3].seconds > peoples[0].seconds, "elves move lightly over rough ground, trolls badly")
        for (a, b) in [(14, 16), (15, 16), (14, 18), (11, 17), (10, 17)] {
            let l = Trail.route(from: Site.zones[a].at, to: Site.zones[b].at, gates: [4, 6, 7, 8, 9], breaches: [])
            check(l?.allSatisfy { Trail.clear($0.from, $0.to, gates: [4, 6, 7, 8, 9], breaches: []) } == true, "\(Site.zones[a].name) to \(Site.zones[b].name) goes round the walls, not through")
        }
        check(Trail.route(from: Site.zones[5].at, to: Site.zones[19].at, gates: [], breaches: [], engines: true) == nil, "engines cannot take the ridge")
    }

    static func marches() {
        let all = (0..<8).map { travel($0) }
        print("     ridge march in fair weather, minutes / lost / lowest order: " + all.enumerated().map { String(format: "%d: %.0f %.1f%% %.2f", $0.offset, $0.element.minutes, $0.element.losses * 100, $0.element.low) }.joined(separator: ", "))
        check(all[7].arrived && all[4].arrived && all[7].minutes < all[4].minutes && all[7].losses < all[4].losses && all[7].low > all[4].low, "Ashe crosses faster, safer and closer together than Venn")
        let storm = MarchColumn(heavy: 0.8)
        let answers = (0..<8).map { travel($0, storm, sky: hard).answer }
        print("     heavy column in a storm: " + answers.map { "\($0)".components(separatedBy: ".").last! }.joined(separator: ", "))
        check(answers[1] == .refuses && answers[3] == .refuses && answers[5] == .refuses && answers[4] == .hesitates, "Vey, Carrow and Rusk refuse a deadly route, Venn goes")
        check(travel(3, storm, sky: hard, insist: true).answer == .refuses && travel(7, storm, sky: hard, insist: true).answer == .hesitates, "insisting moves a willing captain, not an unwilling one")
        check(travel(5, MarchColumn(engines: true)).answer == .impossible, "Rusk will not promise engines over rock")
        let who = [1, 4, 7]
        let trips = spread(24) { n in who.map { travel($0, MarchColumn(heavy: 0.3), sky: fair, later: hard, seed: UInt64(n + 1)) } }
        func share(_ k: Int, _ kind: CaptainEvent.Kind) -> Int { trips.filter { $0[k].kinds.contains(kind) }.count }
        print("     storm breaks on the way, of 24: warned Vey \(share(0, .worse)), Venn \(share(1, .worse)), Ashe \(share(2, .worse)); asked \(share(0, .asked)), \(share(1, .asked)), \(share(2, .asked)); turned back \(share(0, .turnedBack)), \(share(1, .turnedBack)), \(share(2, .turnedBack))")
        check(share(0, .worse) >= share(1, .worse) && share(0, .worse) > 20, "Vey reports a worse route at least as often as Venn")
        check(share(0, .turnedBack) > share(1, .turnedBack), "Vey turns back where Venn presses on")
        let alone = spread(24) { n in travel(1, MarchColumn(heavy: 0.3), sky: fair, later: hard, link: nil, seed: UInt64(n + 1)) }
        check(alone.allSatisfy { !$0.kinds.contains(.asked) } && alone.contains { $0.kinds.contains(.turnedBack) || $0.kinds.contains(.pressedOn) } && alone.allSatisfy { $0.kinds.contains(.cutOff) }, "cut off, a captain decides without asking")
        let strung = travel(4, MarchColumn(heavy: 0.6, companies: 4), sky: hard), tight = travel(7, MarchColumn(heavy: 0.6, companies: 4), sky: hard)
        check(strung.kinds.contains(.strungOut) && !strung.kinds.contains(.closedUp) && tight.kinds.contains(.closedUp), "Ashe halts to close up, Venn lets the column string out")
        let near = led(0), far = led(0)
        near.step(wing(Site.zones[6].at, false, link: 5), dt: 10)
        far.step(wing(Site.zones[6].at, false, link: nil), dt: 10)
        check(!near.initiative(attacker: false, wing: 0, urgency: 0.3) && far.initiative(attacker: false, wing: 0, urgency: 0.3), "a captain no messenger can reach acts sooner")
        let c = led(0)
        c.step(wing(Site.zones[5].at, false), dt: 5)
        _ = c.propose(attacker: false, wing: 0, to: Site.zones[19].at, column: MarchColumn(), field: wing(Site.zones[5].at, false))
        c.step(wing(Site.zones[5].at, false), dt: 60)
        let copy = try! JSONDecoder().decode(Captains.self, from: data(c))
        check(c.march(attacker: false, wing: 0)?.state == .moving && data(copy) == data(c), "a march survives saving")
    }

    static func motion() {
        let rough = spread(24) { n -> (speed: Double, push: Double, turn: Double, jerk: Double, walked: Double, slide: Double) in
            let c = seated(seed: UInt64(n + 1), tuning: .night)
            var dice = Dice(state: UInt64(n) * 977), x = 0.0, z = 30.0
            var last = c.all, before = [Double](repeating: 0, count: 8), a = before, most = (0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
            for tick in 0..<(60 * 420) {
                if tick % 1500 == 0 { x = dice.next() * 60 - 30; z = [30.0, -20, 14, -26][Int(dice.next() * 4)] }
                if tick == 9000 { c.assign(4, wing: 3); c.assign(0, wing: 2) }
                var f = FieldState(companies: (0..<8).map { company($0, $0 < 4, $0 % 4, x + Double($0 % 4) * 7, z + Double($0 / 4) * 5, engaged: true) })
                f.open = [[0, 1, 2, 6, 7], [0, 1, 2, 6, 7, 8]]
                c.step(f, dt: 1.0 / 60)
                guard tick > 0 else { last = c.all; continue }
                for i in 0..<8 where c.all[i].alive && last[i].alive {
                    let dx = c.all[i].x - last[i].x, dz = c.all[i].z - last[i].z, v = hypot(dx, dz) * 60
                    let push = (v - before[i]) * 60
                    most.0 = max(most.0, v)
                    if v > 0.05 {
                        most.1 = max(most.1, abs(push))
                        most.3 = max(most.3, abs(push - a[i]) * 60)
                        most.5 = max(most.5, min(abs(sin(atan2(dz, dx) - c.all[i].heading)), 1) * v)
                    }
                    most.2 = max(most.2, abs(atan2(sin(c.all[i].heading - last[i].heading), cos(c.all[i].heading - last[i].heading))) * 60)
                    most.4 += hypot(dx, dz)
                    before[i] = v
                    a[i] = push
                }
                last = c.all
            }
            return (most.0, most.1, most.2, most.3, most.4 / 8, most.5)
        }
        let top = rough.map(\.speed).max()!, push = rough.map(\.push).max()!, turn = rough.map(\.turn).max()!, jerk = rough.map(\.jerk).max()!, walked = rough.map(\.walked).min()!, slide = rough.map(\.slide).max()!
        print(String(format: "     24 rough seven-minute chases: top speed %.1f m/s, acceleration %.1f m/s2, jerk %.0f m/s3, turn %.0f degrees/s, sideways slide %.2f m/s, at least %.0f m walked each", top, push, jerk, turn * 180 / .pi, slide, walked))
        check(top < 3.3 && push < 4 && jerk < 40 && turn < 3.3, "captains have weight: speed, acceleration, jerk and turning stay human")
        check(slide < 0.01 && walked > 60, "they walk the way they face")
    }

    static let menu = [
        CaptainOption(id: 0, move: .hold, odds: 0.55, cost: 0.10, ground: 12), CaptainOption(id: 1, move: .assault, odds: 0.42, cost: 0.30, ground: 1),
        CaptainOption(id: 2, move: .goRound, odds: 0.42, cost: 0.18, ground: 7, rough: 0.7), CaptainOption(id: 3, move: .sap, odds: 0.40, cost: 0.15, ground: 0),
        CaptainOption(id: 4, move: .shoot, odds: 0.40, cost: 0.05, ground: 1), CaptainOption(id: 5, move: .counter, odds: 0.45, cost: 0.25, ground: 1),
        CaptainOption(id: 6, move: .wait, odds: 0.40, cost: 0.03), CaptainOption(id: 7, move: .help, odds: 0.45, cost: 0.12, ground: 2),
        CaptainOption(id: 8, move: .climb, odds: 0.40, cost: 0.25, ground: 5), CaptainOption(id: 9, move: .assault, odds: 0.02, cost: 0.90, ground: 4)
    ]

    static func plans() {
        let nights = 400
        var tally = [[Int]](repeating: [Int](repeating: 0, count: CaptainMove.allCases.count), count: 8), foolish = 0, bold: Set<CaptainMood> = [], openings: Set<String> = []
        for n in 0..<nights {
            let c = Captains(seed: UInt64(n + 1))
            var all = ""
            for i in 0..<8 {
                bold.insert(c.all[i].mood)
                let pick = c.choose(attacker: i > 3, wing: i % 4, options: menu).option!
                tally[i][pick.move.rawValue] += 1
                if pick.id == 9 { foolish += 1 }
                all += "\(pick.move.rawValue),"
            }
            openings.insert(all)
        }
        let names = Captains().all.map(\.name)
        for i in 0..<8 {
            let top = tally[i].enumerated().sorted { ($0.element, -$0.offset) > ($1.element, -$1.offset) }.prefix(3).filter { $0.element > 0 }
            print("     \(names[i]) with the same choices on \(nights) nights: " + top.map { "\(CaptainMove(rawValue: $0.offset)!) \($0.element * 100 / nights)%" }.joined(separator: ", "))
        }
        let first = (0..<8).map { i in CaptainMove(rawValue: tally[i].enumerated().max { ($0.element, -$0.offset) < ($1.element, -$1.offset) }!.offset)! }
        check(first[1] == .shoot && first[3] == .hold && first[4] == .assault && first[6] == .sap && first[7] == .goRound && Set(first).count >= 6, "each captain has a manner of their own")
        check((0..<8).allSatisfy { tally[$0].max()! < nights * 9 / 10 && tally[$0].filter { $0 > nights / 50 }.count >= 2 }, "and nobody does the same thing every night")
        check(foolish == 0 && bold.count == CaptainMood.allCases.count, "no captain picks a hopeless attack, every mood turns up")
        print("     \(openings.count) different sets of eight opening plans in \(nights) nights")
        check(openings.count > nights * 9 / 10, "nights open differently")
        var again = 0, told = 0, obeyed = 0, refused = 0, flips = 0, longest = 0
        for n in 0..<nights {
            let c = Captains(seed: UInt64(n + 1)), i = n % 8, side = i > 3
            let one = c.choose(attacker: side, wing: i % 4, options: menu).option!
            c.learn(attacker: side, wing: i % 4, move: one.move, ground: one.ground, worked: false)
            if c.choose(attacker: side, wing: i % 4, options: menu).option! == one { again += 1 }
            let mate = (i + 1) % 4
            if c.lesson(attacker: side, wing: mate, move: one.move, ground: one.ground) < -0.4 && c.lesson(attacker: !side, wing: mate, move: one.move, ground: one.ground) == 0 { told += 1 }
            let w = Captains(seed: UInt64(n + 1))
            if w.choose(attacker: side, wing: i % 4, options: menu, wish: n % 9).obeys { obeyed += 1 }
            let no = w.choose(attacker: side, wing: i % 4, options: menu, wish: 9)
            if !no.obeys && no.text.contains("hopeless") { refused += 1 }
            let s = Captains(seed: UInt64(n + 1), tuning: safe())
            var changes = 0, now = one
            for _ in 0..<(n < 40 ? 40 : 0) {
                s.step(FieldState(companies: []), dt: 60)
                let next = s.choose(attacker: side, wing: i % 4, options: menu).option!
                if next != now { changes += 1; now = next }
            }
            flips += changes
            longest = max(longest, changes)
        }
        print("     of \(nights): repeated a trick that had just failed \(again), the next wing heard of it \(told), did as asked \(obeyed), refused a hopeless order \(refused); plans changed \(String(format: "%.1f", Double(flips) / 40)) times in 40 minutes, at most \(longest)")
        check(again * 50 < nights && told == nights, "a failed trick is not tried again, and word gets round one army only")
        check(obeyed * 10 > nights * 9 && refused == nights, "a wish bends the plan unless it is hopeless")
        check(longest <= 6, "captains keep to a plan")
        let a = Captains(seed: 9), b = Captains(seed: 9)
        _ = b.choose(attacker: false, wing: 2, options: menu)
        check(a.choose(attacker: true, wing: 0, options: menu) == b.choose(attacker: true, wing: 0, options: menu.reversed()), "choices do not depend on the order of asking or listing")
        a.learn(attacker: true, wing: 0, move: .assault, ground: 1, worked: false)
        let copy = try! JSONDecoder().decode(Captains.self, from: data(a))
        check(copy.choose(attacker: true, wing: 0, options: menu) == a.choose(attacker: true, wing: 0, options: menu) && copy.lessons == a.lessons, "plans and lessons survive saving")
        check(a.choose(attacker: true, wing: 0, options: []).option == nil && a.choose(attacker: true, wing: 0, options: [CaptainOption(id: 1, move: .hold, odds: .nan, cost: 0)]).option == nil, "no options, no plan")
    }

    static func determinism() {
        func play(_ rate: Int, save: Bool = false) -> Data {
            var c = seated(seed: 5, tuning: .night)
            let night = Night(seed: 5, staff: .all, edge: 1)
            for s in 0..<1500 {
                if s == 200 { c.assign(7, wing: 1) }
                if s == 700 { c.assign(3, wing: 0) }
                if s == 900 { _ = c.parley(1, with: .eagle, at: Site.zones[16].at, field: night.field) }
                if save, s % 300 == 150 { c = try! JSONDecoder().decode(Captains.self, from: data(c)) }
                let f = night.field
                for _ in 0..<rate { c.step(f, dt: 1 / Double(rate)) }
                _ = c.receive(attacker: true, wing: s % 3)
                night.advance()
            }
            return data(c)
        }
        let base = play(60)
        for rate in [1, 30, 120] { check(play(rate) == base, "identical at \(rate) updates") }
        check(play(60, save: true) == base, "identical after saving and loading five times")
        check(data(seated(seed: 5)) != data(seated(seed: 6)), "seed is kept")
    }

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let words = Array(CommandLine.arguments.dropFirst())
        let parts: [(String, () -> Void)] = [("traits", traits), ("command", command), ("peoples", peoples), ("envoys", envoys), ("wizard", wizard), ("casualties", casualties), ("duels", duels), ("reports", reports),
                                             ("passages", passages), ("terrain", terrain), ("marches", marches), ("motion", motion), ("plans", plans), ("determinism", determinism)]
        for (name, part) in parts where words.isEmpty || words.contains(name) { part() }
        print(failures == 0 ? "all captain checks passed" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
