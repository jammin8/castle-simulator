import Foundation

typealias NightOpenings = Openings
typealias NightLedger = StandInLedger

struct NightPlan: Codable, Sendable {
    let seed: UInt64
    let fall: Nightfall
    let start: Siege.Start
    let skill: Int
    let kit: [String]

    init(_ fall: Nightfall, start: Siege.Start? = nil, kit: [String] = Night.kit) {
        var start = start ?? fall.start
        start.led = true
        start.rival = true
        start.options = Siege.Options(orderDelay: 1, reportAge: 1)
        seed = fall.seed
        self.fall = fall
        self.start = start
        skill = fall.difficulty
        self.kit = kit
    }

    static func draw(_ seed: UInt64, side: Bool? = nil, skill: Int = 1, leaning: Nightfall.Leaning = .open, history: Nightfall.History = Nightfall.History(), kit: [String] = Night.kit) -> NightPlan {
        NightPlan(Nightfall.night(seed: seed, attacker: side ?? true, difficulty: side == nil ? 1 : skill, leaning: side == nil ? .open : leaning, history: history), kit: kit)
    }
}

enum NightError: Error, Equatable {
    case version(Int)
    case land
    case damaged
    case module(String)
    case notWatching
    case stopped

    var words: String {
        switch self {
        case .version, .land, .damaged, .module: "Last night could not be opened. A new one is ready."
        case .notWatching: "Only the film looks ahead."
        case .stopped: "The night has been closed."
        }
    }
}

protocol NightPart: AnyObject {
    associatedtype State: Codable, Equatable, Sendable
    var state: State { get set }
    init(_ plan: NightPlan, _ siege: Siege)
    func step(_ night: Night)
}

final class Night {
    enum Phase: String, Codable, Sendable { case council, fighting, after, over }

    struct Frame: Sendable {
        var tick: Int
        var phase: Phase
        var reins: Reins
        var stage: Stage
        var stageBefore: Stage
        var share: Double
        var sky: WeatherSave
        var ending: Siege.Ending?
        var remembered: Bool
        var seen: Siege.Picture?
        var openings: NightOpenings.State
        var intentions: [Intention]
        var news: [Siege.Event]
        var replies: [Reply]
        var settled: [Settled]
        var seat: Seat { reins.seat }
    }

    struct Held: Codable, Equatable, Sendable {
        let id: Int
        let errand: Errand
        let attacker: Bool
        let blown: Int
        var had = false
    }

    struct Horn: Codable, Equatable, Sendable {
        let number: Int
        let tick: Int
        let at: Siege.Spot
    }

    struct State: Codable {
        var tick = 0
        var phase = Phase.council
        var ends: Int?
        var reins = Reins()
        var passages: [Passage] = []
        var dice: Siege.Dice
        var held: [Held] = []
        var sent: [Int: Int] = [:]
        var horns: [Horn?] = [nil, nil]
        var blown = [0, 0]
        var given = 0
        var mine: [Int] = []
        var lines = [0, 0]
        var deeds: UInt32 = 0
    }

    struct Save: Codable {
        var land = NightFile.land
        var plan: NightPlan
        var state: State
        var siege: Siege.Save
        var modules: [Data]
        var breaths: [Int: Int]
        var openings: NightOpenings.State
        var ledger: NightLedger.State
    }

    struct Tool {
        let name: String
        let make: (NightPlan, [String: SiegeModule]) -> SiegeModule
        var join: (SiegeModule, [String: SiegeModule], Air) -> Void = { _, _, _ in }
    }

    final class Air {
        let weather: Weather
        var breaths: [Int: Int]

        init(_ weather: Weather, _ breaths: [Int: Int] = [:]) {
            self.weather = weather
            self.breaths = breaths
        }

        convenience init(_ plan: NightPlan) { self.init(Weather(seed: plan.fall.sky.seed, length: plan.start.tuning.length, storm: plan.start.storm)) }

        func now(_ siege: Siege) -> WeatherState { weather.forecast(siege.clock) }

        func breathe(_ fire: FireLink, _ jet: Beasts.Jet, _ seconds: Double) {
            if let id = breaths[jet.beast] {
                if seconds <= 0 { fire.endBreath(id) } else if fire.aimBreath(id, from: jet.position, direction: jet.direction) { return }
                breaths[jet.beast] = nil
            }
            guard seconds > 0 else { return }
            breaths[jet.beast] = fire.breathe(from: jet.position, direction: jet.direction, heat: jet.heat, duration: max(seconds, jet.remaining), reach: jet.reach, spread: jet.halfAngle)
        }
    }

    static let rate = 60
    static let version = 2
    static let dying = 60.0...90.0
    static let sound = 343.0
    static let hornReach = 700.0
    static let near = 6.0
    static let shelf = [
        Tool(name: "masonry") { plan, _ in MasonryLink(seed: plan.start.seed, sections: plan.start.sections, gates: plan.start.gates) },
        Tool(name: "fire", make: { plan, _ in FireLink(seed: plan.start.seed) }, join: { module, _, air in
            (module as? FireLink)?.conditions = { siege in
                let s = air.now(siege)
                return FireLink.Conditions(rain: 12 * min(1, max(0, s.rain)), wind: s.wind, gust: s.gust, temperature: s.temperature, damp: s.wetness)
            }
        }),
        Tool(name: "beasts", make: { plan, _ in
            let wild = plan.fall.wild
            return BeastsLink(seed: wild.seed, roster: wild.roster, emberAnger: wild.emberAnger, tideFavour: wild.tideFavour)
        }, join: { module, made, air in
            guard let beasts = module as? BeastsLink else { return }
            beasts.masonry = made["masonry"] as? SiegeMasonry
            beasts.fire = made["fire"] as? SiegeFire
            beasts.wind = { siege in
                let s = air.now(siege)
                return (blow: SIMD2(Float(s.wind.x), Float(s.wind.y)), gust: Float(s.gust))
            }
            beasts.flame = (made["fire"] as? FireLink).map { fire in { air.breathe(fire, $0, $1) } }
        }),
        Tool(name: "under") { plan, _ in UnderLink(seed: plan.fall.seed, rain: plan.fall.sky.beats) },
    ]
    static let kit: [String] = []

    let plan: NightPlan
    let siege: Siege
    let openings: NightOpenings
    let ledger: NightLedger
    let modules: [SiegeModule]
    private let air: Air
    private(set) var state: State
    private var news: [Siege.Event] = []
    private var fallen: [(side: Bool, event: Siege.Event)] = []
    private var replies: [(hand: Hand, attacker: Bool?, reply: Reply)] = []
    private var settled: [Settled] = []

    var tick: Int { state.tick }
    var phase: Phase { state.phase }
    var reins: Reins { state.reins }
    var passages: [Passage] { state.passages }
    var clock: Double { Double(state.tick) / Double(Night.rate) }
    var winner: Bool? { siege.winner }
    var decided: Bool { state.phase == .after || state.phase == .over }

    init(_ plan: NightPlan) throws {
        self.plan = plan
        air = Air(plan)
        let modules = try Night.build(plan, air)
        self.modules = modules
        siege = Siege(plan.start, modules: modules)
        openings = NightOpenings(plan, siege)
        ledger = NightLedger(plan, siege)
        state = State(dice: Siege.Dice(seed: plan.seed, stream: 0x4E19))
    }

    private init(_ plan: NightPlan, _ siege: Siege, _ modules: [SiegeModule], _ air: Air, _ state: State, _ openings: NightOpenings.State, _ ledger: NightLedger.State) {
        self.plan = plan
        self.siege = siege
        self.modules = modules
        self.air = air
        self.state = state
        self.openings = NightOpenings(plan, siege)
        self.ledger = NightLedger(plan, siege)
        self.openings.state = openings
        self.ledger.state = ledger
    }

    convenience init(_ save: Save) throws {
        guard save.land == NightFile.land else { throw NightError.land }
        guard save.modules.count == save.plan.kit.count, save.siege.start == save.plan.start, save.openings.now.count == Openings.plan.count, save.openings.seen.allSatisfy({ $0.count == Openings.plan.count }) else { throw NightError.damaged }
        var left = save.modules[...]
        let air = Air(save.plan)
        air.breaths = save.breaths
        let modules = try Night.build(save.plan, air) { _ in left.popFirst() }
        let siege = try Siege(resuming: JSONEncoder().encode(save.siege), modules: modules)
        _ = air.now(siege)
        self.init(save.plan, siege, modules, air, save.state, save.openings, save.ledger)
        for (name, (module, data)) in zip(plan.kit, zip(modules, save.modules)) where module.save() != data { throw NightError.module(name) }
    }

    convenience init(reading data: Data) throws { try self.init(NightFile.decode(data)) }

    private static func build(_ plan: NightPlan, _ air: Air, twin: (String) throws -> SiegeModule? = { _ in nil }, _ saved: (String) throws -> Data? = { _ in nil }) throws -> [SiegeModule] {
        var made: [String: SiegeModule] = [:], out: [SiegeModule] = []
        for name in plan.kit {
            guard made[name] == nil, let tool = shelf.first(where: { $0.name == name }) else { throw NightError.module(name) }
            let ready = try twin(name), module = ready ?? tool.make(plan, made)
            tool.join(module, made, air)
            if ready == nil, let data = try saved(name) { module.resume(data) }
            made[name] = module
            out.append(module)
        }
        return out
    }

    func copy() throws -> Night {
        let named = Dictionary(uniqueKeysWithValues: zip(plan.kit, modules))
        let air = Air(self.air.weather, self.air.breaths)
        let twins = try Night.build(plan, air, twin: { _ in nil }) { name in
            guard let data = named[name]?.save() else { throw NightError.module(name) }
            return data
        }
        return Night(plan, try Siege(resuming: JSONEncoder().encode(core), modules: twins), twins, air, state, openings.state, ledger.state)
    }

    private var core: Siege.Save { Siege.Save(start: plan.start, night: siege.night, units: siege.units, winner: siege.winner, modules: []) }

    func snapshot() throws -> Save {
        let data = try zip(plan.kit, modules).map { name, module -> Data in
            guard let data = module.save() else { throw NightError.module(name) }
            return data
        }
        return Save(plan: plan, state: state, siege: core, modules: data, breaths: air.breaths, openings: openings.state, ledger: ledger.state)
    }

    func save() throws -> Data { try NightFile.encode(snapshot()) }

    func step() {
        guard state.phase != .over else { return }
        if state.phase == .council { state.phase = .fighting }
        state.tick += 1
        if state.phase == .fighting {
            if state.tick % Night.rate == Night.rate / 2, !state.held.isEmpty { release() }
            siege.tick()
            news += siege.drain()
            openings.step(self)
            ledger.step(self)
            if siege.night.ticks % Night.rate == 1 { lines() }
            guard siege.winner != nil else { return }
            for one in state.held { say(one.errand.hand, one.attacker, .refused(captain: nil, words: "The night is decided", because: .over)) }
            state.held = []
            state.phase = .after
            let span = Night.dying.lowerBound + (Night.dying.upperBound - Night.dying.lowerBound) * state.dice.next()
            state.ends = state.tick + Int(span * Double(Night.rate))
        } else if state.tick >= state.ends ?? 0 { state.phase = .over }
    }

    @discardableResult
    func pass(_ wish: Reins) -> String? {
        var next = wish
        switch next.seat {
        case .person(let id): next.side = next.side ?? ledger.side(id)
        case .away: next.side = next.side ?? state.reins.side
        case .commander: break
        }
        if let why = state.phase == .over ? "The night is over" : state.reins.refusal(next, person: ledger.side) {
            say(.commander, nil, .refused(captain: nil, words: why, because: state.phase == .over ? .over : .notOurs))
            return why
        }
        guard next != state.reins else { return nil }
        state.passages.append(Passage(tick: state.tick, from: state.reins, to: next))
        state.reins = next
        return nil
    }

    func settle(_ deed: Deed) -> Settled {
        state.deeds += 1
        var person: UInt32 = 0
        if case .person(let id) = state.reins.seat { person = id }
        let out = Settled(deed: state.deeds, person: person, other: nil, what: .notYet, tick: state.tick)
        settled.append(out)
        return out
    }

    func take() -> (news: [Siege.Event], fallen: [Siege.Event], replies: [Reply], settled: [Settled]) {
        defer { news = []; fallen = []; replies = []; settled = [] }
        let side = viewer
        let own = replies.filter { one in
            switch one.hand {
            case .commander, .person: one.attacker == nil || side == nil || one.attacker == side
            case .captain, .nature: false
            }
        }
        return (news, fallen.filter { $0.side == side }.map(\.event), own.map(\.reply), settled)
    }

    private func say(_ hand: Hand, _ attacker: Bool?, _ reply: Reply) { replies.append((hand, attacker, reply)) }

    private func lines() {
        for side in 0..<2 {
            let known = siege.night.known[side]
            func held(_ zones: [Int]) -> Bool { zones.contains { known.control[$0] >= 1 } }
            var line = 0
            if held([5, 6, 7, 8, 9, 10]) || known.gates.prefix(6).contains(where: { $0 < 0.6 }) || known.sections.prefix(13).contains(where: { $0 < 0.6 }) || siege.night.ladders.contains(where: { side == 0 || sees(false, $0.at) }) { line = 1 }
            if held([11, 12, 13, 16]) { line = 2 }
            if held([14, 15, 18]) { line = 3 }
            if held([18]), known.gates[8] <= 0 || known.gates[9] <= 0 { line = 4 }
            while state.lines[side] < min(line, siege.night.line) {
                fallen.append((side == 0, Siege.Event(tick: siege.night.ticks, kind: .line, side: false, target: state.lines[side])))
                state.lines[side] += 1
            }
        }
    }

    var remembered: Bool { state.reins.way != .watch || state.passages.contains { $0.from.way != .watch } || state.phase == .over }

    var digest: UInt64 {
        struct Trace: Encodable {
            let tick: Int, phase: Phase, ends: Int?, dice: Siege.Dice, held: [Held], horns: [Horn?]
            let units: [Siege.Unit], night: Siege.Night, winner: Bool?
            let openings: NightOpenings.State, ledger: NightLedger.State, breaths: [Int: Int]
        }
        var night = siege.night
        night.steps = []
        night.notices = []
        night.nextNotice = 0
        night.told = [:]
        night.serial = 0
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let trace = Trace(tick: state.tick, phase: state.phase, ends: state.ends, dice: state.dice, held: state.held, horns: state.horns, units: siege.units, night: night, winner: siege.winner, openings: openings.state, ledger: ledger.state, breaths: air.breaths)
        guard var data = try? encoder.encode(trace) else { return 0 }
        for module in modules {
            guard let more = module.save() else { return 0 }
            data.append(more)
        }
        return Siege.digest(data)
    }
}

extension Night {
    func side(_ hand: Hand) -> Bool? {
        switch hand {
        case .captain(let id): return siege.night.captains.indices.contains(id) ? siege.night.captains[id].attacker : nil
        case .commander: if case .commander(let attacker) = state.reins.seat { return attacker } else { return nil }
        case .person(let id): return ledger.side(id)
        case .nature: return nil
        }
    }

    @discardableResult
    func order(_ errand: Errand) -> Reply {
        let reply = weigh(errand)
        say(errand.hand, side(errand.hand), reply)
        return reply
    }

    private func weigh(_ errand: Errand) -> Reply {
        guard state.phase == .council || state.phase == .fighting else { return .refused(captain: nil, words: "The night is decided", because: .over) }
        guard state.reins.holds(errand.hand), !above(errand), let attacker = side(errand.hand), !foreign(errand, attacker) else { return .refused(captain: nil, words: "That is not yours to order", because: .notOurs) }
        guard (try? JSONEncoder().encode(errand)) != nil else { return .refused(captain: nil, words: "No such place", because: .noWay) }
        guard errand.when != .now else {
            let reply = carry(errand, attacker)
            if errand.hand == .commander { mark(reply, attacker) }
            return reply
        }
        let id = number()
        state.held.append(Held(id: id, errand: errand, attacker: attacker, blown: state.blown[attacker ? 0 : 1]))
        if errand.hand == .commander { state.mine.append(id) }
        let captain = captain(errand)
        return .going(order: id, captain: captain ?? -1, words: "\(name(captain, errand)) will wait for it")
    }

    private func above(_ errand: Errand) -> Bool {
        guard case .person = errand.hand else { return false }
        switch errand.what {
        case .siege, .signal: return true
        default: return false
        }
    }

    private func mark(_ reply: Reply, _ attacker: Bool) {
        guard let id = reply.order, !state.mine.contains(id) else { return }
        if id < 0 || attacker != siege.start.attacker || siege.night.steps.last?.ids.contains(id) == true { state.mine.append(id) }
    }

    private func number() -> Int {
        state.given -= 1
        return state.given
    }

    private func foreign(_ errand: Errand, _ attacker: Bool) -> Bool {
        var wings: [Int] = [], companies: [Int] = [], engines: [Int] = []
        switch errand.what {
        case .siege(let order):
            (wings, companies, engines) = Night.named(order)
            if case .assign(let captain, _) = order, !siege.night.captains.contains(where: { $0.id == captain && $0.attacker == attacker }) { return true }
        case .look(let id, _, _): companies = [id]
        case .relieve(let id, let by): companies = [id, by]
        case .work(_, let ids), .fetch(_, _, let ids): companies = ids
        case .opening, .lamps, .signal: break
        }
        if case .arrived(let ids) = errand.when { companies += ids }
        if case .after(let id) = errand.when, id >= 0, !siege.night.dispatches.contains(where: { $0.id == id && $0.attacker == attacker }) { return true }
        return wings.contains { id in !siege.night.wings.contains { $0.id == id && $0.attacker == attacker } }
            || companies.contains { !siege.units.indices.contains($0) || siege.units[$0].attacker != attacker }
            || engines.contains { id in siege.night.engines.contains { $0.id == id && $0.attacker != attacker } }
    }

    static func named(_ order: Siege.Order) -> (wings: [Int], companies: [Int], engines: [Int]) {
        switch order {
        case .intent(let w, _), .then(let w, _), .support(let w, _), .rally(let w), .reinforce(let w), .assign(_, let w), .fallBack(let w), .trust(let w): ([w], [], [])
        case .companies(let ids, _), .release(let ids): ([], ids, [])
        case .fire(let engine, _, _), .site(let engine, _): ([], [], [engine])
        case .bombard(let ids, _): ([], [], ids)
        }
    }

    private func carry(_ errand: Errand, _ attacker: Bool) -> Reply {
        let who = captain(errand)
        guard !coming(errand) else { return .refused(captain: who, words: "They are still on the road", because: .notYet) }
        switch errand.what {
        case .siege(let order):
            let look = attacker == siege.start.attacker ? siege.preview(order) : nil
            guard look?.refusal == nil, let id = siege.send(order, for: attacker) else {
                let words = look?.refusal ?? "That can't be done now"
                return .refused(captain: who, words: words, because: Night.reason(words))
            }
            return .going(order: id, captain: who ?? -1, words: "\(name(who, errand)) goes")
        case .signal(.horn, let zone):
            guard Site.zones.indices.contains(zone) else { return .refused(captain: nil, words: "No such place", because: .noWay) }
            let army = attacker ? 0 : 1, id = number()
            state.blown[army] += 1
            state.horns[army] = Horn(number: state.blown[army], tick: state.tick, at: Site.zones[zone].at)
            state.sent[id] = -1
            return .going(order: id, captain: -1, words: "The horn is blown")
        default:
            return .refused(captain: who, words: "Nobody here can do that yet", because: .noWay)
        }
    }

    @discardableResult
    func undo() -> Bool {
        guard case .commander(let attacker) = state.reins.seat else { return refuse("That is not yours to take back", .notOurs) }
        guard let last = state.mine.last else { return refuse("There is no order to take back", .alreadyDone) }
        if let i = state.held.firstIndex(where: { $0.id == last }) {
            state.held.remove(at: i)
            state.mine.removeLast()
            say(.commander, attacker, .going(order: last, captain: -1, words: "Order stopped."))
            return true
        }
        guard last >= 0 else { return refuse("A horn cannot be called back", .alreadyDone) }
        guard attacker == siege.start.attacker, siege.night.steps.last?.ids.contains(last) == true, let words = siege.undo() else { return refuse("Too late to take that back", .alreadyDone) }
        state.mine.removeLast()
        say(.commander, attacker, .going(order: last, captain: -1, words: words))
        return true
    }

    @discardableResult
    func choose(_ question: Int, _ choice: Int) -> Bool {
        guard case .commander(let attacker) = state.reins.seat, attacker == siege.start.attacker else { return refuse("That is not yours to answer", .notOurs) }
        let orders = siege.night.notices.first { $0.id == question }.map { $0.choices.indices.contains(choice) ? $0.choices[choice].orders : [] } ?? []
        let lost = orders.compactMap { siege.preview($0).refusal }, before = siege.night.nextDispatch
        guard siege.answer(question, choice) else { return refuse("That is already settled", .alreadyDone) }
        for words in lost { refuse(words, Night.reason(words)) }
        for id in siege.night.steps.last?.ids ?? [] where id >= before {
            state.mine.append(id)
            say(.commander, attacker, .going(order: id, captain: -1, words: "It goes out"))
        }
        return true
    }

    @discardableResult
    private func refuse(_ words: String, _ because: Reason) -> Bool {
        say(.commander, viewer, .refused(captain: nil, words: words, because: because))
        return false
    }

    func answer(_ intention: Int, _ yes: Bool) { refuse("Nobody has asked that", .noWay) }

    private func release() {
        let waiting = state.held
        state.held = []
        for var one in waiting {
            if gone(one) {
                state.sent[one.id] = -1
                say(one.errand.hand, one.attacker, .refused(captain: nil, words: "Nobody is left to do it", because: .lost))
                state.mine.removeAll { $0 == one.id }
                continue
            }
            if case .zoneLost(let zone) = one.errand.when, Site.zones.indices.contains(zone), power(one.attacker, zone) >= 1 { one.had = true }
            guard due(one), !coming(one.errand) else { state.held.append(one); continue }
            let reply = carry(one.errand, one.attacker)
            state.sent[one.id] = reply.order ?? -1
            if let i = state.mine.firstIndex(of: one.id) {
                state.mine.remove(at: i)
                mark(reply, one.attacker)
            }
            say(one.errand.hand, one.attacker, reply)
        }
    }

    private func there(_ id: Int) -> Bool { siege.units.indices.contains(id) && (siege.units[id].hp > 0 || siege.night.late[id] != nil) }

    private func gone(_ one: Held) -> Bool {
        if case .arrived(let ids) = one.errand.when, !ids.contains(where: there) { return true }
        guard case .siege(let order) = one.errand.what else { return false }
        let (wings, companies, _) = Night.named(order)
        return !(wings.isEmpty && companies.isEmpty) && !crew(one.errand).contains(where: there)
    }

    private func coming(_ errand: Errand) -> Bool {
        let crew = crew(errand)
        return crew.contains { siege.night.late[$0] != nil } && !crew.contains { siege.units[$0].hp > 0 }
    }

    private func fallenOut(_ id: Int) -> Bool {
        let company = siege.night.companies[id]
        return siege.units[id].hp > 0 && !company.detached && company.job == .rest && siege.night.wings[company.wing].intent.posture != .rest
    }

    private func arrived(_ id: Int) -> Bool {
        let night = siege.night, company = night.companies[id], wing = night.wings[company.wing]
        guard night.late[id] == nil else { return false }
        guard siege.units[id].hp > 0 else { return true }
        guard !company.routed, !night.dispatches.contains(where: { d in
            let named = Night.named(d.order)
            return (d.progress == .sent || d.progress == .received) && (named.wings.contains(company.wing) || named.companies.contains(id))
        }) else { return false }
        if !company.detached {
            guard !wing.spent, !siege.commandBroken(wing.id), wing.leg >= wing.intent.via.count else { return false }
            if let last = wing.intent.via.last, wing.intent.aim != .zone(last), hypot(company.goal.x - Site.zones[last].at.x, company.goal.z - Site.zones[last].at.z) <= Night.near { return false }
        }
        return hypot(siege.units[id].x - company.goal.x, siege.units[id].z - company.goal.z) < 12
    }

    private func power(_ attacker: Bool, _ zone: Int) -> Double { (attacker ? 1 : -1) * siege.night.known[attacker ? 0 : 1].control[zone] }

    private func due(_ one: Held) -> Bool {
        let side = one.attacker ? 0 : 1, night = siege.night, now = siege.clock
        switch one.errand.when {
        case .now: return true
        case .after(let order):
            let id = order < 0 ? state.sent[order] : order
            guard let id else { return order < 0 && !state.held.contains { $0.id == order } && order < state.given }
            return night.dispatches.first { $0.id == id }?.closed ?? true
        case .arrived(let ids):
            let every = max(1, Int(plan.start.tuning.captainEvery * Double(Night.rate)))
            guard night.ticks % every < Night.rate else { return false }
            let up = ids.filter { siege.units.indices.contains($0) && !fallenOut($0) }
            return up.contains(where: there) && up.allSatisfy(arrived)
        case .horn:
            guard let horn = state.horns[side], horn.number > one.blown else { return false }
            let far = crew(one.errand).map { hypot(siege.units[$0].x - horn.at.x, siege.units[$0].z - horn.at.z) }.filter { $0 <= Night.hornReach }.max() ?? 0
            return Double(state.tick - horn.tick) / Double(Night.rate) >= far / Night.sound
        case .moonDown: return now >= plan.fall.sky.sets * plan.start.tuning.length
        case .time(let at): return now >= at
        case .opening(let id, let want):
            guard let seen = openings.seen(id, by: one.attacker)?.state else { return false }
            let closed: [Opening.State] = [.shut, .barred]
            return seen == want || one.attacker && closed.contains(seen) && closed.contains(want)
        case .zoneLost(let zone):
            guard night.known[side].control.indices.contains(zone) else { return false }
            return one.had && power(one.attacker, zone) <= -1
        case .enemySeen(let zone):
            guard Site.zones.indices.contains(zone) else { return false }
            let z = Site.zones[zone]
            return siege.units.contains { $0.attacker != one.attacker && $0.hp > 0 && night.seen[side].indices.contains($0.id) && night.seen[side][$0.id] && hypot($0.x - z.at.x, $0.z - z.at.z) <= z.radius }
        }
    }

    private func crew(_ errand: Errand) -> [Int] {
        switch errand.what {
        case .siege(let order):
            let (wings, companies, _) = Night.named(order)
            return companies.filter(siege.units.indices.contains) + siege.night.companies.filter { wings.contains($0.wing) && !$0.gone }.map(\.id)
        case .look(let id, _, _), .relieve(let id, _): return siege.units.indices.contains(id) ? [id] : []
        case .work(_, let ids), .fetch(_, _, let ids): return ids.filter(siege.units.indices.contains)
        default: return []
        }
    }

    private func captain(_ errand: Errand) -> Int? {
        crew(errand).first.flatMap { siege.night.wings[siege.night.companies[$0].wing].captain }
    }

    private func name(_ captain: Int?, _ errand: Errand) -> String { captain.map { siege.night.captains[$0].surname } ?? (crew(errand).isEmpty ? "The crew" : "The deputy") }

    private static func reason(_ words: String) -> Reason {
        switch words {
        case "No arrows left": .noArrows
        case "No stones left": .noStones
        case "No timber left": .noTimber
        case "Out of range": .tooFar
        case "They are out of sight": .unseen
        case "Not one of your wings", "Only the garrison repairs gates": .notOurs
        case "That can't be done now", "The engine is loading", "The engines are loading", "The engine is on the move", "The horns are resting", "No reserves are ready", "Three orders are already waiting": .notYet
        case "It is already down", "Nothing is left standing there": .alreadyDone
        case "That captain has fallen", "That engine is gone": .lost
        case "That wing can no longer take orders", "Those companies can no longer take orders", "No surgeons left": .tooFew
        default: .noWay
        }
    }
}

extension Night {
    static let sight = 60.0
    static let gap = 6.0

    var sky: WeatherSave {
        WeatherSave(seed: plan.fall.sky.seed, length: plan.start.tuning.length, elapsed: clock, heard: 0, storm: plan.start.storm.isEmpty ? nil : plan.start.storm)
    }

    var viewer: Bool? {
        switch state.reins.seat {
        case .away: nil
        case .commander(let attacker): attacker
        case .person(let id): ledger.side(id)
        }
    }

    func stage(_ attacker: Bool?, height: (Double, Double) -> Double) -> Stage {
        var out = Stage(siege, height: height)
        guard let attacker else { return out }
        let side = attacker ? 0 : 1, night = siege.night, known = night.known[side]
        out.playerAttacks = attacker
        out.gates = known.gates
        out.sections = known.sections
        out.places = known.places
        for i in out.figures.indices where out.figures[i].attacker != attacker && !(night.seen[side].indices.contains(i) && night.seen[side][i]) {
            var blank = Stage.Figure()
            blank.id = out.figures[i].id
            blank.attacker = !attacker
            blank.hp = 0
            blank.known = false
            out.figures[i] = blank
        }
        for i in out.figures.indices where out.figures[i].attacker == attacker { if let foe = out.figures[i].target, hidden(foe, from: attacker) { out.figures[i].target = nil } }
        out.line = state.lines[side]
        out.engines.removeAll { $0.attacker != attacker && !sees(attacker, $0.at) }
        for i in out.engines.indices where out.engines[i].attacker != attacker {
            out.engines[i].ready = 0
            out.engines[i].route = []
            out.engines[i].mark = nil
            out.engines[i].wish = nil
        }
        if !attacker { out.ladders.removeAll { !sees(false, $0.at) } }
        let live = Set(out.engines.map(\.id))
        out.shells = out.shells.compactMap { s in
            guard s.attacker != attacker else { return s }
            return sees(attacker, Siege.Spot(s.x, s.z)) ? Siege.Shell(attacker: s.attacker, engine: live.contains(s.engine) ? s.engine : -1, x: s.x, y: s.y, z: s.z, lands: s.lands) : nil
        }
        return out
    }

    func sees(_ attacker: Bool, _ at: Siege.Spot) -> Bool {
        let night = siege.night
        return siege.units.contains { u in
            guard u.attacker == attacker, u.hp > 0, !night.companies[u.id].routed else { return false }
            let far = hypot(u.x - at.x, u.z - at.z)
            guard far < Night.sight else { return false }
            guard far > 9 else { return true }
            return !Site.course.legs.contains { w in
                guard w.wall != night.companies[u.id].perch, let t = Siege.crossing(Siege.Spot(u.x, u.z), at, w.from, w.to) else { return false }
                let x = u.x + (at.x - u.x) * t, z = u.z + (at.z - u.z) * t
                return !Site.gates.contains { night.gates[$0.id] <= 0 && hypot($0.at.x - x, $0.at.z - z) <= $0.width / 2 + 1 }
                    && !Siege.sections.contains { $0.wall == w.wall && night.sections[$0.id] <= 0 && hypot($0.at.x - x, $0.at.z - z) <= Night.gap }
            }
        }
    }

    private func hidden(_ id: Int, from attacker: Bool) -> Bool {
        guard siege.units.indices.contains(id), siege.units[id].attacker != attacker else { return false }
        let seen = siege.night.seen[attacker ? 0 : 1]
        return !seen.indices.contains(id) || !seen[id]
    }

    func tell(_ event: Siege.Event, _ attacker: Bool?) -> Siege.Event? {
        guard let attacker else { return event.kind == .notice ? nil : event }
        let own = event.side == attacker, at = Siege.Spot(event.x, event.z)
        var event = event
        switch event.kind {
        case .notice: return own ? event : nil
        case .line: return nil
        case .watch, .verdict: return event
        case .captain, .engine: return own || sees(attacker, at) ? event : nil
        case .break: if !attacker { return event }
        case .zone: if !attacker, Site.zones.indices.contains(event.zone), Site.zones[event.zone].inside { return event }
        case .volley where event.source == .shell:
            guard !own else { return event }
            guard sees(attacker, at) else { return nil }
            if let engine = siege.night.engines.first(where: { $0.id == event.target }), !sees(attacker, engine.at) { event.target = -1 }
            return event
        case .volley, .death: if hidden(event.target, from: attacker) { event.target = -1 }
        default: break
        }
        guard siege.units.indices.contains(event.unit) else { return sees(attacker, at) ? event : nil }
        return hidden(event.unit, from: attacker) ? nil : event
    }

    private func usual(_ attacker: Bool) -> Siege.Tuning {
        var out = plan.start.tuning
        let usual = Siege.Tuning.night, foe = attacker ? 1 : 0, role = attacker == plan.start.attacker ? 1 : 0
        out.reserves[foe] = usual.reserves[foe]
        out.reinforcements[foe] = usual.reinforcements[foe]
        out.arrows[foe] = usual.arrows[foe]
        out.stones[foe] = usual.stones[foe]
        out.timber[foe] = usual.timber[foe]
        if !attacker { out.ladders = usual.ladders }
        for level in out.reinforcementShift.indices { out.reinforcementShift[level][role] = usual.reinforcementShift[level][role] }
        return out
    }

    func picture(_ attacker: Bool) -> Siege.Picture {
        let whole = siege.picture(attacker), side = attacker ? 0 : 1, night = siege.night
        let shut = whole.shut.filter { zone in night.shut[zone].map { night.known[side].seenAt[zone] >= $0 - plan.start.tuning.rockfallTime } ?? false }
        return Siege.Picture(attacker: attacker, time: whole.time, watch: whole.watch, lull: whole.lull, line: state.lines[side], known: whole.known, contacts: whole.contacts, companies: whole.companies, wings: whole.wings, stock: whole.stock, engines: whole.engines, shut: shut, readyReserves: whole.readyReserves, axes: attacker ? whole.axes : [:], spare: attacker ? whole.spare : [:], captains: whole.captains, tuning: usual(attacker))
    }

    func frame(height: (Double, Double) -> Double = Site.height) -> Frame {
        let attacker = viewer, stage = stage(attacker, height: height), fresh = take()
        return Frame(tick: state.tick, phase: state.phase, reins: state.reins, stage: stage, stageBefore: stage, share: 1, sky: sky, ending: siege.ending, remembered: remembered, seen: attacker.map(picture), openings: openings.state.shown(attacker), intentions: [],
                     news: fresh.news.compactMap { tell($0, attacker) } + fresh.fallen, replies: fresh.replies, settled: fresh.settled)
    }
}

enum NightFile {
    static let word = "vesper-night"

    static let land: UInt64 = {
        struct Land: Encodable { let mark = Site.mark, walls = Site.walls, gates = Site.gates, zones = Site.zones, buildings = Site.buildings, paths = Site.paths; let heights: [Double] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let heights = stride(from: 0, to: Siege.Ground.columns * Siege.Ground.rows, by: 97).map { i -> Double in
            let at = Siege.Ground.spot(i)
            return Site.height(at.x, at.z)
        }
        return (try? encoder.encode(Land(heights: heights))).map { Siege.digest($0) } ?? 0
    }()

    static func name(_ way: Way) -> String { way == .watch ? "watched.night" : "led.night" }

    static func encode(_ save: Night.Save) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = try encoder.encode(save)
        return Data("\(word) \(Night.version) \(body.count) \(String(Siege.digest(body), radix: 16))\n".utf8) + body
    }

    static func decode(_ data: Data) throws -> Night.Save {
        guard let end = data.prefix(120).firstIndex(of: 10) else { throw NightError.damaged }
        let head = String(decoding: data[data.startIndex..<end], as: UTF8.self).split(separator: " ")
        guard head.count == 4, head[0] == word, let version = Int(head[1]), let size = Int(head[2]), let mark = UInt64(head[3], radix: 16) else { throw NightError.damaged }
        guard version == Night.version else { throw NightError.version(version) }
        let body = data[data.index(after: end)...]
        guard body.count == size, Siege.digest(Data(body)) == mark else { throw NightError.damaged }
        do { return try JSONDecoder().decode(Night.Save.self, from: Data(body)) } catch { throw NightError.damaged }
    }

    static func write(_ data: Data, to file: URL) throws {
        let folder = file.deletingLastPathComponent(), fresh = file.appendingPathExtension("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: fresh)
        let handle = try FileHandle(forUpdating: fresh)
        try handle.synchronize()
        try handle.close()
        guard rename(fresh.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    static func forget(_ plan: NightPlan, _ passages: [Passage], _ tick: Int, in folder: URL) {
        for name in Set([Way.watch, .command, .fight].map(name)) {
            let file = folder.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: file), let old = try? decode(data), old.plan.seed == plan.seed, old.plan.start == plan.start else { continue }
            let way = old.state.passages
            guard way == Array(passages.prefix(way.count)), old.state.tick <= passages.dropFirst(way.count).first?.tick ?? tick else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func open(_ file: URL) -> (night: Night?, words: String?) {
        guard FileManager.default.fileExists(atPath: file.path) else { return (nil, nil) }
        do {
            let night = try Night(reading: Data(contentsOf: file))
            return (night.decided ? nil : night, nil)
        } catch {
            let aside = file.appendingPathExtension("unread")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
            return (nil, (error as? NightError ?? .damaged).words)
        }
    }
}

extension Openings: NightPart {
    convenience init(_ plan: NightPlan, _ siege: Siege) {
        self.init()
        mirror(siege)
    }

    func step(_ night: Night) { mirror(night.siege) }

    private func mirror(_ siege: Siege) {
        for (id, strength) in siege.night.gates.enumerated() where state.now.indices.contains(id) {
            let left = Float(max(0, strength)), down = left <= 1e-4
            if down != (state.now[id].state == .broken) {
                if down { for part in Openings.chain[id] { state.put(part, .broken) } } else { state.put(id, Openings.dusk(Openings.plan[id])) }
            }
            if !down, state.now[id].strength != left { _ = state.measure(id, left) }
        }
        guard siege.night.ticks % Night.rate <= 1 else { return }
        for id in state.now.indices where !Openings.secret.contains(id) {
            let at = state.at(id)
            for side in [true, false] where !side || siege.units.contains(where: { $0.attacker && $0.hp > 0 && !siege.night.companies[$0.id].routed && hypot($0.x - at.x, $0.z - at.z) < Night.sight }) {
                state.look(id, by: side, tick: siege.night.ticks)
            }
        }
    }
}

private extension Openings.State {
    func at(_ id: Int) -> (x: Double, z: Double) { (Double(Openings.plan[id].at.x), Double(Openings.plan[id].at.z)) }
}

final class StandInLedger: NightPart {
    struct State: Codable, Equatable, Sendable { var fallen: [Int]; var last: [Double] }

    var state: State

    init(_ plan: NightPlan, _ siege: Siege) { state = State(fallen: siege.units.map { _ in 0 }, last: siege.units.map(\.hp)) }

    func step(_ night: Night) {
        guard night.tick % Night.rate == 0 else { return }
        for u in night.siege.units where u.hp != state.last[u.id] {
            state.fallen[u.id] += Int((max(0, state.last[u.id] - u.hp) * Double(Siege.companySize)).rounded())
            state.last[u.id] = u.hp
        }
    }

    func side(_ person: UInt32) -> Bool? {
        let company = Int(person) / Siege.companySize
        return company < 2 * Siege.half ? company < Siege.half : nil
    }
}
