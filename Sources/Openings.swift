import Foundation

enum OpeningAct: String, Codable, CaseIterable, Sendable { case open, shut, bar, unbar, block, clear, brace, lift, lay, cut, burn, saw }

struct SeenOpening: Codable, Equatable, Sendable {
    let id: Int
    let state: Opening.State
    let strength: Float
    let tick: Int
    var exact = false
    var act: OpeningAct?
    var left: Float = 0
    var hands = 0
    var beams = false
    var holder: Bool?
    var sure = false
    var face: Float = 1
    var toward: OpeningAct?
    var moved: Float = 0
    var kept: [Opening.Rest] = []
    var read: Int?

    mutating func remember(_ old: SeenOpening) {
        (act, left, hands, toward, moved, kept, read) = (old.act, old.left, old.hands, old.toward, old.moved, old.kept, old.read)
    }
}

struct Opening: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case gate, leaf, grille, door, hatch, bridge, landing, breach, stair, ladder, grating, sluice }
    enum State: String, Codable, Sendable { case open, shut, barred, blocked, broken, lifted, gone }
    enum Place: Sendable { case either, inside, winding }

    struct Job: Equatable, Sendable {
        let act: OpeningAct
        let from: [State]
        let to: State
        let seconds: Float
        var least = 1
        var timber: Float = 0
        var gain: Float = 0
        var place = Place.either
        var held = false
        var falls = false
        var runs = false
        var assumed = false
        var beamed: Float = 0

        func undoes(_ other: Job) -> Bool { gain == 0 && other.gain == 0 && from == [other.to] && other.from == [to] }
    }

    struct Rest: Codable, Equatable, Sendable {
        let act: OpeningAct
        let left: Float
    }

    struct Room: Equatable, Sendable {
        let low: SIMD3<Float>
        let high: SIMD3<Float>
        func holds(_ p: SIMD3<Float>) -> Bool { p.x > low.x && p.x < high.x && p.z > low.z && p.z < high.z && p.y > low.y - 0.5 && p.y < high.y }
    }

    struct Plan: Equatable, Sendable {
        let id: Int
        let name: String
        let kind: Kind
        let at: SIMD3<Float>
        let facing: Float
        let wide: Float
        let tall: Float
        let track: Float
        let deep: Float
        let of: Int?
        let gap: Float?
        let most: Int?
        let passes: [Going.Mover]
        let alone: [Going.Mover]
        let jobs: [Job]
        let standInside: [SIMD3<Float>]
        let standOutside: [SIMD3<Float>]
        let rooms: [Room]

        var out: SIMD3<Float> { SIMD3(sin(facing), 0, cos(facing)) }
        var along: SIMD3<Float> { SIMD3(cos(facing), 0, -sin(facing)) }
        var jambs: (SIMD3<Float>, SIMD3<Float>) { (at - along * (wide / 2), at + along * (wide / 2)) }
        var lock: Bool { of != nil && [.grille, .gate].contains(kind) }
        var bars: Bool { lock || of != nil && kind == .stair }
        func job(_ act: OpeningAct) -> Job? { jobs.first { $0.act == act } }

        func admits(_ eye: SIMD3<Float>) -> Bool { rooms.isEmpty || rooms.contains { $0.holds(eye) } }

        func reads(_ attacker: Bool, from eye: SIMD3<Float>) -> Bool {
            if !attacker || [.bridge, .landing, .stair].contains(kind) { return true }
            return kind == .hatch ? eye.y > at.y - 1 : (eye.x - at.x) * out.x + (eye.z - at.z) * out.z < 0
        }
    }

    struct Now: Codable, Equatable, Sendable {
        var state: State
        var strength: Float = 1
        var act: OpeningAct?
        var left: Float = 0
        var hands = 0
        var companies: [Int] = []
        var people: [UInt32] = []
        var beams = false
        var holder: Bool? = false
        var face: Float = 1
        var toward: OpeningAct?
        var moved: Float = 0
        var kept: [Rest] = []
        var begun = false
        var idle = false
        var asked: [OpeningAct] = []
        var lets: Bool { state == .open || state == .broken }
    }

    struct Done: Equatable, Sendable {
        let id: Int
        let act: OpeningAct
        let companies: [Int]
        let people: [UInt32]
        var back = false
    }

    struct Around: Equatable, Sendable {
        var hands = 0
        var companies: [Int] = []
        var people: [UInt32] = []
        var pace: Float = 1
        var inWay = false
        var held = false
        var struck = false
        func does(_ job: Job) -> Bool { hands >= job.least && (held || !job.held) }
    }

    let id: Int
    let name: String
    let kind: Kind
    let at: SIMD3<Float>
    let facing: Float
    let wide: Float
    let tall: Float
    let standInside: [SIMD3<Float>]
    let standOutside: [SIMD3<Float>]
    var state: State
    var strength: Float
    var act: OpeningAct?
    var left: Float
    var hands: Int
    var companies: [Int]
    var people: [UInt32]
    var beams: Bool
    var holder: Bool?

    init(_ p: Plan, _ n: Now) {
        (id, name, kind, at, facing, wide, tall, standInside, standOutside) = (p.id, p.name, p.kind, p.at, p.facing, p.wide, p.tall, p.standInside, p.standOutside)
        (state, strength, act, left, hands, companies, people, beams, holder) = (n.state, n.strength, n.act, n.left, n.hands, n.companies, n.people, n.beams, n.holder)
    }
}

final class Openings {
    typealias Act = OpeningAct
    typealias Condition = Opening.State

    struct State: Codable, Equatable, Sendable {
        let innerLocks: Bool
        var now: [Opening.Now]
        var seen = [[SeenOpening?]](repeating: Array(repeating: nil, count: Openings.plan.count), count: 2)

        init(innerLocks: Bool = false) {
            self.innerLocks = innerLocks
            now = Openings.plan.map { Opening.Now(state: Openings.dusk($0, innerLocks: innerLocks)) }
            survey(tick: 0)
        }

        mutating func survey(tick: Int) {
            for id in now.indices where !Openings.secret.contains(id) { look(id, by: false, tick: tick, exact: true) }
        }

        func lets(_ mover: Going.Mover, through id: Int) -> Bool { gap(id)?.passes.contains(mover) ?? false }

        func gap(_ id: Int) -> Opening.Plan? {
            guard now.indices.contains(id) else { return nil }
            let parts = Openings.parts[id]
            if let gate = walled(id), gate != id { return nil }
            guard !parts.contains(where: { Openings.plan[$0].bars && !now[$0].lets }) else { return nil }
            if let torn = parts.first(where: { Openings.plan[$0].kind == .breach && now[$0].lets }) { return Openings.plan[torn] }
            if now[id].lets { return Openings.plan[id] }
            return now[id].state == .blocked ? nil : parts.first { Openings.plan[$0].kind == .leaf && now[$0].lets }.map { Openings.plan[$0] }
        }

        private func walled(_ id: Int) -> Int? {
            let gate = Openings.plan[id].kind == .leaf ? Openings.plan[id].of ?? id : id
            return now[gate].state == .blocked ? gate : nil
        }

        func standing(_ id: Int, from inside: Bool = false) -> Int? {
            guard now.indices.contains(id), gap(id) == nil else { return nil }
            if let gate = walled(id), gate != id { return gate }
            let chain = Openings.chain[id].filter { !now[$0].lets && now[$0].state != .gone }
            return inside ? chain.last : chain.first
        }

        func perSecond(_ id: Int, _ mover: Going.Mover, opposed: Bool = false) -> Float {
            guard let p = gap(id), p.passes.contains(mover) else { return 0 }
            let share: Float = opposed ? 0.5 : 1
            if let gap = p.gap { return share / gap }
            let pace = Going.pace(.init(ground: .paving, width: p.wide, height: p.tall), .init(mover: mover))
            return share * (mover == .man ? Going.through(p.wide, pace) : pace / p.deep)
        }

        mutating func begin(_ act: OpeningAct, at id: Int, by company: Int, hands: Int) -> Reason? {
            guard hands > 0 else { return .tooFew }
            if let no = start(act, id, hands, alone: now.indices.contains(id) && now[id].companies == [company] && now[id].people.isEmpty) { return no }
            if now[id].act != nil, !now[id].companies.contains(company) { now[id].companies = (now[id].companies + [company]).sorted() }
            return nil
        }

        mutating func help(_ act: OpeningAct, at id: Int, person: UInt32) -> Reason? {
            if let no = start(act, id, 1, alone: now.indices.contains(id) && now[id].people == [person] && now[id].companies.isEmpty) { return no }
            if now[id].act != nil, !now[id].people.contains(person) { now[id].people = (now[id].people + [person]).sorted() }
            return nil
        }

        mutating func leave(_ id: Int, person: UInt32) {
            guard now.indices.contains(id), now[id].people.contains(person) else { return }
            now[id].people.removeAll { $0 == person }
            if now[id].people.isEmpty, now[id].companies.isEmpty { now[id].hands = 0 }
        }

        mutating func leave(_ id: Int, company: Int) {
            guard now.indices.contains(id), now[id].companies.contains(company) else { return }
            now[id].companies.removeAll { $0 == company }
            if now[id].people.isEmpty, now[id].companies.isEmpty { now[id].hands = 0 }
        }

        private func time(_ job: Opening.Job, _ id: Int) -> Float { job.seconds + (now[id].beams ? job.beamed : 0) }

        private func live(_ id: Int) -> Bool { now.indices.contains(id) && (innerLocks || !Openings.plan[id].lock) }

        private func back(_ job: Opening.Job, _ id: Int) -> Opening.Job? { Openings.plan[id].jobs.first { job.undoes($0) } }

        private func place(_ id: Int) -> (job: Opening.Job?, share: Float) {
            let n = now[id], p = Openings.plan[id], old = n.toward.flatMap { p.job($0) }
            guard let job = n.act.flatMap({ p.job($0) }), let other = back(job, id) else { return (old, n.moved) }
            let whole = time(job, id)
            if job.to == n.state { return (other, n.left / whole) }
            if n.left > whole, let old, let undo = back(old, id) { return (old, (n.left - whole) / time(undo, id)) }
            return (job, 1 - n.left / whole)
        }

        private func refuses(_ act: OpeningAct, _ id: Int) -> Reason? {
            guard live(id), let job = Openings.plan[id].job(act) else { return .noWay }
            let n = now[id]
            if n.act == act { return nil }
            if job.from.contains(n.state) {
                if job.gain > 0, n.strength >= 1 + job.gain { return .alreadyDone }
                let torn = Openings.parts[id].contains { Openings.plan[$0].kind == .breach && now[$0].state != .shut }
                return job.gain > 0 && torn || job.to == .blocked && (torn || gap(id) != nil) ? .noWay : nil
            }
            let (part, share) = place(id)
            if n.state == job.to, share > 0 && part.map(job.undoes) == true || n.act.flatMap({ Openings.plan[id].job($0) }).map(job.undoes) == true { return nil }
            return n.state == job.to || Openings.beyond(act, n.state) ? .alreadyDone : .noWay
        }

        func needs(_ act: OpeningAct, at id: Int) -> Float? {
            guard refuses(act, id) == nil, let job = Openings.plan[id].job(act) else { return nil }
            let n = now[id]
            if n.act == act { return n.left }
            if let rest = n.kept.first(where: { $0.act == act }) { return rest.left }
            let (part, share) = place(id), fits = job.from.contains(n.state)
            guard back(job, id) != nil, let part, let undo = back(part, id) else { return fits ? time(job, id) : 0 }
            if part.act == act { return time(job, id) * (1 - share) }
            return job.undoes(part) ? time(job, id) * share : fits ? time(job, id) + time(undo, id) * share : 0
        }

        func opensIn(_ id: Int) -> Float? {
            guard now.indices.contains(id) else { return nil }
            if gap(id) != nil { return 0 }
            guard walled(id) == nil else { return nil }
            var sum: Float = 0
            for part in Openings.chain[id] where !now[part].lets {
                let off = now[part].state == .barred ? needs(.unbar, at: part) : 0, way = now[part].state == .barred ? Openings.plan[part].job(.open)?.seconds : needs(.open, at: part) ?? needs(.lay, at: part)
                guard let off, let way else { return nil }
                sum += off + way
            }
            return sum
        }

        mutating func prepare(_ id: Int) {
            guard now.indices.contains(id), Openings.plan[id].job(.brace) != nil, [.shut, .barred].contains(now[id].state) else { return }
            set(id, .barred, beams: true)
            now[id].kept.removeAll { $0.act == .brace }
            look(id, by: false, tick: seen(id, by: false)?.tick ?? 0, exact: true)
        }

        private mutating func drop(_ id: Int) {
            (now[id].act, now[id].left, now[id].hands, now[id].companies, now[id].people) = (nil, 0, 0, [], [])
            (now[id].begun, now[id].idle, now[id].asked) = (false, false, [])
        }

        private func rests(_ id: Int) -> [Opening.Rest] {
            let n = now[id]
            guard let act = n.act, let job = Openings.plan[id].job(act), back(job, id) == nil, n.left < time(job, id) else { return n.kept }
            return n.kept.filter { $0.act != act } + [Opening.Rest(act: act, left: n.left)]
        }

        private mutating func start(_ act: OpeningAct, _ id: Int, _ hands: Int, alone: Bool) -> Reason? {
            if let no = refuses(act, id) { return no }
            let n = now[id], job = Openings.plan[id].job(act)!
            if n.act == act {
                if n.hands <= 0 { now[id].hands = hands }
                return nil
            }
            if let old = n.act {
                let falls = Openings.plan[id].job(old)!.runs && n.begun
                if falls || n.hands > 0 && !n.idle && !alone {
                    if !falls, !n.asked.contains(act) { now[id].asked.append(act) }
                    return .notYet
                }
            }
            turn(id, act)
            now[id].asked = n.asked.filter { $0 != act }
            if let old = n.act, !n.asked.contains(old) { now[id].asked.append(old) }
            guard now[id].act != nil else { return nil }
            (now[id].hands, now[id].idle) = (hands, hands < job.least)
            return nil
        }

        private mutating func turn(_ id: Int, _ act: OpeningAct) {
            let left = needs(act, at: id)!, (part, share) = place(id), rest = rests(id), fits = Openings.plan[id].job(act)!.from.contains(now[id].state)
            drop(id)
            (now[id].toward, now[id].moved, now[id].kept) = (share > 0 ? part?.act : nil, min(1, max(0, share)), rest.filter { $0.act != act })
            if left > 0 || fits { (now[id].act, now[id].left) = (act, left) }
        }

        mutating func step(_ dt: Float, _ around: (Int, Opening.Job) -> Opening.Around) -> [Opening.Done] {
            var done: [Opening.Done] = []
            for id in now.indices {
                guard now[id].act != nil || !now[id].asked.isEmpty else { continue }
                var work = now[id].act.flatMap { Openings.plan[id].job($0) }, here = work.map { around(id, $0) } ?? .init()
                if work.map({ here.does($0) || $0.runs && now[id].begun }) != true {
                    for other in now[id].asked where refuses(other, id) == nil {
                        let next = Openings.plan[id].job(other)!, there = around(id, next)
                        guard there.does(next) else { continue }
                        turn(id, other)
                        (work, here) = (next, there)
                        if now[id].act != nil { break }
                    }
                }
                now[id].asked = []
                guard let act = now[id].act, let job = work else { continue }
                now[id].hands = max(0, here.hands)
                now[id].companies = here.hands > 0 ? Set(here.companies).sorted() : []
                now[id].people = here.hands > 0 ? Set(here.people).sorted() : []
                now[id].idle = !here.does(job) && !(job.runs && now[id].begun)
                guard !now[id].idle, !here.struck || act != .unbar || !now[id].beams else { continue }
                now[id].begun = true
                now[id].left = max(0, now[id].left - (here.pace > 0 ? dt * here.pace : 0))
                if act == .unbar, now[id].beams, now[id].left <= job.seconds { (now[id].beams, now[id].strength) = (false, min(1, now[id].strength)) }
                guard now[id].left <= 0, job.to == .open || job.falls || !here.inWay || !now[id].lets else { continue }
                if job.gain > 0 {
                    now[id].strength = max(now[id].strength, min(1 + job.gain, max(0, now[id].strength) + job.gain))
                    if now[id].state == .broken { now[id].face = now[id].strength }
                }
                done.append(Opening.Done(id: id, act: act, companies: now[id].companies, people: now[id].people, back: now[id].state == job.to && job.gain == 0))
                set(id, job.to, beams: job.gain > 0 || job.to == .barred && now[id].beams)
            }
            return done
        }

        mutating func put(_ id: Int, _ state: Opening.State) { if live(id) { set(id, state, beams: false) } }

        private mutating func set(_ id: Int, _ state: Opening.State, beams: Bool) {
            guard now.indices.contains(id) else { return }
            let p = Openings.plan[id]
            (now[id].state, now[id].beams) = (state, beams)
            drop(id)
            (now[id].toward, now[id].moved) = (nil, 0)
            now[id].kept.removeAll { !(p.job($0.act)?.from.contains(state) ?? false) }
            if state == .broken || state == .gone { (now[id].strength, now[id].face) = (0, 0) } else if now[id].strength <= 0 { (now[id].strength, now[id].face) = (1, 1) }
            if !beams { now[id].strength = min(1, now[id].strength) }
            guard p.kind == .breach, state != .shut, let head = p.of else { return }
            let built = Openings.plan[head].jobs.filter { $0.gain > 0 || $0.to == .blocked }.map(\.act)
            now[head].kept.removeAll { built.contains($0.act) }
            if let act = now[head].act, built.contains(act) { drop(head) }
        }

        mutating func hit(_ id: Int, _ amount: Float) -> Bool {
            guard live(id), amount.isFinite, amount > 0, now[id].strength > 0, now[id].state != .blocked else { return false }
            return wear(id, max(0, now[id].strength - amount))
        }

        mutating func measure(_ id: Int, _ value: Float) -> Bool {
            guard live(id), value.isFinite, ![.broken, .gone, .blocked].contains(now[id].state) else { return false }
            return wear(id, min(now[id].beams ? 2 : 1, max(0, value)))
        }

        private mutating func wear(_ id: Int, _ value: Float) -> Bool {
            let change = value - now[id].strength
            now[id].strength = value
            if change < 0 || !now[id].beams { now[id].face = min(1, max(0, now[id].face + change)) }
            return fall(id)
        }

        mutating func choke(_ id: Int, _ full: Bool) -> Bool {
            guard live(id), now[id].state == (full ? .broken : .blocked), now[id].strength <= 0 else { return false }
            let rest = rests(id)
            put(id, full ? .blocked : .broken)
            (now[id].strength, now[id].face, now[id].kept) = (0, 0, rest)
            return true
        }

        private mutating func fall(_ id: Int) -> Bool {
            guard now[id].strength <= 1e-4 else { return false }
            let was = now[id]
            put(id, [.bridge, .landing, .stair].contains(Openings.plan[id].kind) ? .gone : .broken)
            guard let act = was.act, Openings.plan[id].job(act)!.from.contains(now[id].state) else { return true }
            (now[id].act, now[id].left, now[id].hands, now[id].companies, now[id].people, now[id].begun, now[id].idle) = (act, was.left, was.hands, was.companies, was.people, was.begun, was.idle)
            return true
        }

        mutating func look(_ id: Int, by attacker: Bool, tick: Int, exact: Bool? = nil) {
            guard now.indices.contains(id) else { return }
            let n = now[id], side = attacker ? 0 : 1, face = Openings.rough(n.strength, n.face)
            if exact ?? !attacker {
                seen[side][id] = SeenOpening(id: id, state: n.state, strength: n.strength, tick: tick, exact: true, act: n.act, left: n.left, hands: n.hands, beams: n.beams, holder: n.holder, sure: true, face: face, toward: n.toward, moved: n.moved, kept: n.kept, read: tick)
            } else if !attacker || !hidden(id) {
                let view = Openings.outside(n.state, n.strength), old = seen[side][id]
                if let old, old.exact, old.tick == tick { return }
                let same = old.map { Openings.outside($0.state, $0.strength) == view } ?? false
                var next = SeenOpening(id: id, state: same ? old!.state : view, strength: same && old!.face == face ? old!.strength : face, tick: tick, beams: same && old!.beams, sure: same && old!.sure, face: face)
                if same { next.remember(old!) }
                seen[side][id] = next
            }
        }

        private func hidden(_ id: Int) -> Bool { Openings.plan[id].lock && !now[Openings.plan[id].of!].lets }

        mutating func tried(_ id: Int, by attacker: Bool, tick: Int) {
            guard now.indices.contains(id), !attacker || !hidden(id) else { return }
            look(id, by: attacker, tick: tick, exact: false)
            let n = now[id], side = attacker ? 0 : 1
            guard [.shut, .barred, .blocked].contains(n.state), n.strength > 0, let old = seen[side][id], !old.exact else { return }
            var next = SeenOpening(id: id, state: n.state == .shut ? .shut : old.state == .blocked ? .blocked : .barred, strength: old.strength, tick: tick, beams: n.state != .shut && old.beams, sure: true, face: old.face)
            if next.state == old.state { next.remember(old) }
            seen[side][id] = next
        }

        func shown(_ attacker: Bool?) -> State {
            guard let attacker else { return self }
            var out = self
            out.seen[attacker ? 1 : 0] = Array(repeating: nil, count: now.count)
            for id in now.indices {
                let old = seen(id, by: attacker)
                out.now[id] = Opening.Now(state: old?.state ?? Openings.outside(Openings.dusk(Openings.plan[id], innerLocks: innerLocks), 1), strength: old?.strength ?? 1, act: old?.act, left: old?.left ?? 0, hands: old?.hands ?? 0, beams: old?.beams ?? false, holder: old?.holder, face: old?.face ?? 1, toward: old?.toward, moved: old?.moved ?? 0, kept: old?.kept ?? [])
            }
            return out
        }

        func seen(_ id: Int, by attacker: Bool) -> SeenOpening? { now.indices.contains(id) ? seen[attacker ? 0 : 1][id] : nil }
    }

    var state = State()

    var all: [Opening] { zip(Openings.plan, state.now).map { Opening($0, $1) } }
    func seen(_ id: Int, by attacker: Bool) -> SeenOpening? { state.seen(id, by: attacker) }
    func lets(_ mover: Going.Mover, through id: Int) -> Bool { state.lets(mover, through: id) }
    func standing(_ id: Int, from inside: Bool = false) -> Int? { state.standing(id, from: inside) }
    func perSecond(_ id: Int, _ mover: Going.Mover, opposed: Bool = false) -> Float { state.perSecond(id, mover, opposed: opposed) }
    func opensIn(_ id: Int) -> Float? { state.opensIn(id) }
    func begin(_ act: OpeningAct, at id: Int, by company: Int, hands: Int) -> Reason? { state.begin(act, at: id, by: company, hands: hands) }
    func help(_ act: OpeningAct, at id: Int, person: UInt32) -> Reason? { state.help(act, at: id, person: person) }

    static let eastLeaf = 10, crownGrille = 11, passGrille = 12, bridge = 13, landing = 14, trapdoor = 15, storeDoor = 16, westFilling = 17, crownInner = 18, passInner = 19
    static let courtWest = 20, courtEast = 21, keepFlight = 22, crownDeck = 23, eastDeck = 24, inlet = 25, inletInner = 26, outlet = 27, takeOff = 28, stopBoards = 29, millSlot = 30, dungHatch = 31, built: Set<Int> = []

    static let secret: Set<Int> = [trapdoor]
    static let store = Opening.Room(low: SIMD3(-16.77, 18, -80.7), high: SIMD3(-13.07, 20.9, -76.5))
    static let cellar = Opening.Room(low: SIMD3(-17.41, 18, -75.9), high: SIMD3(-13.31, 20.9, -61.9))

    static func outside(_ state: Opening.State, _ strength: Float) -> Opening.State {
        state == .barred || state == .blocked && strength > 0 ? .shut : state
    }

    static func beyond(_ act: OpeningAct, _ state: Opening.State) -> Bool {
        switch act {
        case .shut: [.barred, .blocked].contains(state)
        case .unbar: [.open, .broken].contains(state)
        case .open: state == .broken
        default: false
        }
    }

    static func rough(_ strength: Float, _ face: Float) -> Float { strength <= 0 ? 0 : face < 0.6 ? 0.5 : 1 }

    static func dusk(_ p: Opening.Plan, innerLocks: Bool = false) -> Opening.State {
        if p.lock, !innerLocks { return .open }
        return switch p.kind {
        case .gate, .door, .leaf, .grating: .barred
        case .hatch, .breach: .shut
        case .grille, .sluice, .bridge, .landing, .stair, .ladder: .open
        }
    }

    static let parts: [[Int]] = plan.map { p in plan.filter { $0.of == p.id }.map(\.id) }
    static let chain: [[Int]] = plan.map { p in [p.id] + plan.filter { $0.of == p.id && $0.bars }.map(\.id) }

    private static let inside: Float = 40, big: Float = 10, small: Float = 5, bracing: Float = 180, beam: Float = 1.0 / 3, elbow: Float = 0.8

    private static func bolted(_ seconds: Float, unbar: Float? = nil, bar: Float? = nil, open: Int = 2, shut: Int = 2) -> [Opening.Job] {
        [
            Opening.Job(act: .open, from: [.shut], to: .open, seconds: seconds, least: open, assumed: true),
            Opening.Job(act: .shut, from: [.open], to: .shut, seconds: seconds, least: shut),
            Opening.Job(act: .unbar, from: [.barred], to: .shut, seconds: unbar ?? inside - seconds, least: open, place: .inside),
            Opening.Job(act: .bar, from: [.shut], to: .barred, seconds: bar ?? inside - seconds, least: shut, place: .inside, assumed: bar == nil),
        ]
    }

    private static func guessed(_ jobs: [Opening.Job]) -> [Opening.Job] { jobs.map { var j = $0; j.assumed = true; return j } }

    private static func beams(_ seconds: Float, bar: Float? = nil, shut: Int = 2) -> [Opening.Job] {
        bolted(seconds, bar: bar, shut: shut).map { var j = $0; if j.act == .unbar || j.act == .bar { j.beamed = seconds == big ? 30 : 10 }; return j } + [Opening.Job(act: .brace, from: [.shut, .barred, .broken], to: .barred, seconds: bracing, least: 2, timber: 4, gain: beam, place: .inside)]
    }

    private static let grille = [
        Opening.Job(act: .shut, from: [.open], to: .shut, seconds: 2, place: .winding, falls: true, runs: true),
        Opening.Job(act: .open, from: [.shut], to: .open, seconds: 90, least: 8, place: .winding, held: true),
    ]

    private static func row(_ id: Int, _ name: String, _ kind: Opening.Kind, at: SIMD3<Float>, facing: Float, _ wide: Float, _ tall: Float, track: Float, deep: Float, of: Int? = nil, gap: Float? = nil, most: Int? = nil, indoors: Bool = false, passes: [Going.Mover], alone: [Going.Mover] = [], jobs: [Opening.Job], inside: [SIMD3<Float>]? = nil, outside: [SIMD3<Float>]? = nil, rooms: [Opening.Room] = [], sill: Int? = nil) -> Opening.Plan {
        let out = SIMD3<Float>(sin(facing), 0, cos(facing)), along = SIMD3<Float>(cos(facing), 0, -sin(facing)), n = max(1, Int(wide / elbow + 0.001)), step = wide / Float(n)
        let need = jobs.filter { $0.place != .winding }.map(\.least).max() ?? 1, rows = (need + n - 1) / n
        let stand = { (side: Float) in (0..<rows * n).map { k -> SIMD3<Float> in
            let p = at + out * (side * (deep / 2 + (Float(k / n) + 0.5) * elbow)) + along * ((Float(k % n) + 0.5) * step - wide / 2)
            return indoors ? p : ground(Double(p.x), Double(p.z), sill: sill ?? of ?? id)
        } }
        return Opening.Plan(id: id, name: name, kind: kind, at: at, facing: facing, wide: wide, tall: tall, track: track, deep: deep, of: of, gap: gap, most: most, passes: passes, alone: alone, jobs: jobs, standInside: inside ?? stand(-1), standOutside: outside ?? stand(1), rooms: rooms)
    }

    static func facing(_ g: Site.Gate) -> (facing: Float, deep: Float) {
        let leg = Site.course.legs[Site.course.gates[g.id]]
        return (Float(atan2(leg.out.x, leg.out.z)), Float(leg.thickness))
    }

    private static func ground(_ x: Double, _ z: Double, sill: Int? = nil) -> SIMD3<Float> { SIMD3(Float(x), Float(sill.flatMap { Site.gateSills[$0] } ?? Site.height(x, z)), Float(z)) }

    private static let fixed = guessed([
        Opening.Job(act: .saw, from: [.shut, .barred], to: .broken, seconds: 600, falls: true),
        Opening.Job(act: .brace, from: [.shut, .barred, .broken], to: .barred, seconds: bracing * 2, timber: 4, gain: beam, place: .inside),
    ])
    private static let hinged = guessed(bolted(small, unbar: 4, bar: 4, open: 1, shut: 1)) + fixed
    private static let boards = guessed([
        Opening.Job(act: .open, from: [.shut], to: .open, seconds: 30),
        Opening.Job(act: .shut, from: [.open], to: .shut, seconds: 30),
    ])

    private static func arch(_ id: Int, _ name: String, _ kind: Opening.Kind, _ x: Double, _ z: Double, bed: Float, wall: Int, _ wide: Float, _ tall: Float, thin: Bool = false, facing: Float? = nil, jobs: [Opening.Job]) -> Opening.Plan {
        let leg = Site.course.legs[Site.course.foot(Site.Spot(x, z), on: wall).leg], deep = thin ? Float(0.3) : Float(leg.thickness)
        return row(id, name, kind, at: SIMD3(Float(x), bed, Float(z)), facing: facing ?? Float(atan2(leg.out.x, leg.out.z)), wide, tall, track: wide, deep: deep, indoors: true, passes: [.man], jobs: jobs)
    }

    private static func deck(_ id: Int, _ name: String, at: SIMD3<Float>, before gate: Int, _ wide: Float, track: Float, long: Float, fall: Float, skew: Float, ends: (Float, Float), hands: Int, apart: Float, beams: Float, cut: Float, lay: Float, passes: [Going.Mover]) -> Opening.Plan {
        let facing = facing(Site.gates[gate]).facing, out = SIMD3<Float>(sin(facing), 0, cos(facing)), along = SIMD3<Float>(cos(facing), 0, -sin(facing))
        let stand = { (side: Float) in (0..<hands).map { k -> SIMD3<Float> in
            let s = side < 0 ? -ends.0 : ends.1
            return at + out * s + along * (skew * s + (Float(k) - Float(hands - 1) / 2) * apart) - SIMD3(0, fall * s, 0)
        } }
        return row(id, name, .bridge, at: at, facing: facing, wide, 100, track: track, deep: long, passes: passes, jobs: [
            Opening.Job(act: .cut, from: [.open], to: .gone, seconds: cut, least: hands, falls: true, assumed: true),
            Opening.Job(act: .lay, from: [.gone], to: .open, seconds: lay, least: hands, timber: beams, held: true, assumed: true),
        ], inside: stand(-1), outside: stand(1))
    }

    static let plan: [Opening.Plan] = {
        let foot: [Going.Mover] = [.man], led: [Going.Mover] = [.man, .horse], carts: [Going.Mover] = [.man, .horse, .cart], trolls: [Going.Mover] = [.man, .horse, .cart, .troll], every = Going.Mover.allCases
        let sizes: [(wide: Float, tall: Float, track: Float, passes: [Going.Mover], jobs: [Opening.Job])] = [
            (2.4, 2.6, 1.9, led, beams(big) + [Opening.Job(act: .block, from: [.shut, .barred], to: .blocked, seconds: 420, least: 2, timber: 6, place: .inside)]),
            (7.0, 4.6, 6.5, every, beams(big)),
            (3.2, 3.4, 2.7, carts, beams(big)),
            (1.5, 2.2, 1.8, foot, beams(small, bar: 4, shut: 1)),
            (5.0, 3.8, 5.0, trolls, beams(big)),
            (2.2, 2.8, 2.0, carts, beams(small)),
            (5.6, 4.0, 5.0, trolls, beams(big)),
            (5.6, 4.0, 5.0, trolls, beams(big)),
            (3.0, 3.6, 3.0, foot, beams(big)),
            (1.4, 2.2, 1.4, foot, beams(small)),
        ]
        var all = zip(Site.gates, sizes).map { g, s -> Opening.Plan in
            let f = facing(g)
            return row(g.id, g.name, g.kind == .postern ? .door : .gate, at: ground(g.at.x, g.at.z, sill: g.id), facing: f.facing, s.wide, s.tall, track: s.track, deep: f.deep, passes: s.passes, jobs: s.jobs)
        }
        let single = guessed(bolted(small, unbar: 4, bar: 4, open: 1, shut: 1)), west = all[0], crown = all[1], east = all[2], pass = all[4]
        all.append(row(eastLeaf, "East gate small leaf", .leaf, at: east.at - east.along * 0.72, facing: east.facing, 1.6, 2.35, track: east.track, deep: east.deep, of: east.id, passes: led, jobs: beams(small)))
        all.append(row(crownGrille, "Crown gate grille", .grille, at: crown.at, facing: crown.facing, crown.wide, crown.tall, track: crown.track, deep: crown.deep, of: crown.id, passes: every, jobs: grille))
        all.append(row(passGrille, "Pass gate grille", .grille, at: pass.at, facing: pass.facing, pass.wide, pass.tall, track: pass.track, deep: pass.deep, of: pass.id, passes: trolls, jobs: guessed(grille)))
        all.append(row(bridge, "Ditch bridge", .bridge, at: ground(8, Site.gateSills.isEmpty ? -109.5 : -109, sill: pass.id), facing: pass.facing, 3.5, 100, track: pass.track, deep: 4, passes: trolls, alone: [.troll], jobs: [
            Opening.Job(act: .lift, from: [.open], to: .lifted, seconds: 120, least: 2),
            Opening.Job(act: .lay, from: [.lifted], to: .open, seconds: 300, least: 2),
            Opening.Job(act: .cut, from: [.open, .lifted], to: .gone, seconds: 120, least: 2, falls: true),
        ], sill: pass.id))
        all.append(row(landing, "Second tower landing", .landing, at: ground(-25, -84), facing: -.pi / 2, 1.0, 2.2, track: 1.0, deep: 1.2, passes: foot, jobs: [Opening.Job(act: .cut, from: [.open], to: .gone, seconds: 60, falls: true)]))
        all.append(row(trapdoor, "Trapdoor", .hatch, at: SIMD3(-15.87, 18, -79.64), facing: .pi, 0.8, 0.8, track: 0.82, deep: 0.8, gap: 6, most: 40, passes: foot, jobs: single, inside: [SIMD3(-15.87, 18, -78.84), SIMD3(-15.07, 18, -79.64)], outside: [SIMD3(-17.86, 15.3, -79.65)], rooms: [store]))
        all.append(row(storeDoor, "Old store door", .door, at: SIMD3(-14.9, 18, -76.2), facing: .pi, 0.85, 1.9, track: 0.85, deep: 0.6, indoors: true, passes: foot, jobs: single, rooms: [store, cellar]))
        all.append(row(westFilling, "West gate filling", .breach, at: west.at, facing: west.facing, 6.0, 3.8, track: west.track, deep: west.deep, of: west.id, passes: [.man, .horse, .troll], jobs: []))
        all.append(row(crownInner, "Crown gate inner leaf", .gate, at: crown.at, facing: crown.facing, crown.wide, crown.tall, track: crown.track, deep: crown.deep, of: crown.id, passes: every, jobs: beams(big)))
        all.append(row(passInner, "Pass gate inner leaf", .gate, at: pass.at, facing: pass.facing, pass.wide, pass.tall, track: pass.track, deep: pass.deep, of: pass.id, passes: trolls, jobs: beams(big)))
        for p in later where built.contains(p.id) && p.id <= all.count { if p.id < all.count { all[p.id] = p } else { all.append(p) } }
        return all
    }()

    static let later: [Opening.Plan] = {
        let water = Site.gates[5], stair = Site.gates[9], w = facing(water), s = facing(stair)
        let sill = SIMD3(Float(stair.at.x), Float(Site.gateSills[stair.id] ?? 25.5), Float(stair.at.z)), foot: [Going.Mover] = [.man]
        return [
            row(water.id, water.name, .door, at: ground(water.at.x, water.at.z, sill: water.id), facing: w.facing, 1.3, 2.2, track: 2, deep: w.deep, passes: [.man, .horse], jobs: beams(small)),
            row(stair.id, stair.name, .door, at: sill, facing: s.facing, 1.4, 2.2, track: 1.2, deep: s.deep, indoors: true, passes: foot, jobs: beams(small)),
            row(courtWest, "Court gate west", .gate, at: ground(-4, -91.2), facing: .pi / 2, 2.4, 2.8, track: 2.4, deep: 1.6, passes: [.man, .horse, .cart], jobs: beams(big)),
            row(courtEast, "Court gate east", .gate, at: ground(21, -91), facing: -.pi / 2, 2.4, 2.8, track: 2.4, deep: 1.6, passes: [.man, .horse, .cart], jobs: beams(big)),
            row(keepFlight, "Keep stair flight", .stair, at: sill, facing: s.facing, 1.2, 100, track: 1.2, deep: 1.2, of: stair.id, indoors: true, passes: foot, jobs: [Opening.Job(act: .cut, from: [.open], to: .gone, seconds: 60, falls: true)]),
            deck(crownDeck, "Crown deck", at: SIMD3(0.851, 8.794, 10.514), before: 1, 7, track: 6.5, long: 4.05, fall: 0.1345, skew: 0.4, ends: (2.82, 2.96), hands: 4, apart: 0.95, beams: 9, cut: 540, lay: 1350, passes: Going.Mover.allCases),
            deck(eastDeck, "East deck", at: SIMD3(31.115, 7.99, 10.125), before: 2, 3.1, track: 2.7, long: 6.3, fall: 0.1316, skew: 0.33, ends: (3.85, 4.5), hands: 3, apart: 0.86, beams: 4, cut: 225, lay: 560, passes: [.man, .horse, .cart]),
            arch(inlet, "Inlet outer grating", .grating, -50, -80, bed: 18.4, wall: 2, 1, 1.1, thin: true, jobs: fixed),
            arch(inletInner, "Inlet inner grating", .grating, -48.05, -80, bed: 18.4, wall: 2, 1, 1.1, thin: true, jobs: hinged),
            arch(outlet, "Outlet grating", .grating, -21.6, -3.7, bed: 10.3, wall: 0, 0.9, 1.2, thin: true, jobs: fixed),
            arch(takeOff, "Take-off sluice", .sluice, -90, -75.5, bed: 20.2, wall: 2, 1, 100, thin: true, facing: atan2(-1.5, -1.3), jobs: boards),
            arch(stopBoards, "Inlet stop boards", .sluice, -49.2, -80, bed: 18.4, wall: 2, 1, 1.1, thin: true, jobs: boards.map { var j = $0; j.place = .inside; return j }),
            arch(millSlot, "Mill slot", .sluice, -33.5, -41.5, bed: 17.07, wall: 6, 1.08, 2, jobs: guessed(beams(small))),
            arch(dungHatch, "Dung hatch", .door, -10.2, -100, bed: 21.6, wall: 3, 0.62, 0.7, jobs: guessed(bolted(small, unbar: 4, bar: 4, open: 1, shut: 1))),
        ]
    }()

    static func faults(_ rows: [Opening.Plan]? = nil) -> [String] {
        var out = [String]()
        for (i, p) in (rows ?? plan).enumerated() {
            if rows == nil, p.id != i { out.append("opening \(i) has id \(p.id)") }
            if p.wide < 0.6 || p.tall < 0.7 || p.track <= 0 || p.deep <= 0 { out.append("\(p.name) has no size") }
            if let of = p.of, !plan.indices.contains(of) { out.append("\(p.name) belongs to nothing") }
            if p.standInside.isEmpty || p.standOutside.isEmpty { out.append("\(p.name) has nowhere to stand") }
            if Set(p.jobs.map(\.act)).count != p.jobs.count { out.append("\(p.name) has a job twice") }
        }
        for id in built where !plan.contains(where: { $0.id == id }) { out.append("opening \(id) waits for the one before it") }
        if plan.count < Site.gates.count { out.append("a gate is missing") }
        return out
    }
}
