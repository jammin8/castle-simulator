import Foundation

struct Dice {
    var x: UInt64
    mutating func next() -> UInt64 {
        x &+= 0x9E3779B97F4A7C15
        var z = x
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func one(in n: Int) -> Bool { roll(n) == 0 }
    mutating func pick<T>(_ list: [T]) -> T { list[roll(list.count)] }
}

struct Rule {
    let act: OpeningAct
    let from: [Opening.State]
    let to: Opening.State
    let seconds: Double
    let least: Int
    var falls = false
    var held = false
    var beam = false
}

enum Draft {
    static func prepare(_ s: inout Openings.State, _ id: Int) { s.prepare(id) }
    static func beams(_ s: Openings.State, _ id: Int) -> Bool { s.now[id].beams }
    static func needs(_ s: Openings.State, _ act: OpeningAct, _ id: Int) -> Double? { s.needs(act, at: id).map { Double($0) } }
    static func opens(_ s: Openings.State, _ id: Int) -> Double? { s.opensIn(id).map { Double($0) } }
}

struct Name: Hashable {
    var company: Int?
    var person: UInt32 = 0
}

struct Model {
    struct Piece {
        let id: Int
        var state: Opening.State
        var strength = 1.0
        var face = 1.0
        var run: Rule?
        var lean: OpeningAct?
        var share = 0.0
        var rest: [OpeningAct: Double] = [:]
        var hands = 0
        var names: Set<Name> = []
        var wants: [OpeningAct] = []
        var begun = false
        var idle = false
        var beams = false
        var holder: Bool? = false

        var companies: [Int] { names.compactMap(\.company).sorted() }
        var people: [UInt32] { names.filter { $0.company == nil }.map(\.person).sorted() }
        func rule(_ act: OpeningAct) -> Rule? { Model.rules[id].first { $0.act == act } }
        func whole(_ rule: Rule) -> Double { rule.seconds + (beams && [.unbar, .bar].contains(rule.act) ? Model.extra[id] : 0) }
        func undo() -> Double { lean.flatMap { Model.pair[$0] }.flatMap { rule($0) }.map { whole($0) } ?? 0 }
        func cost(_ rule: Rule) -> Double {
            if Model.pair[rule.act] == nil { return rest[rule.act] ?? rule.seconds }
            if rule.to == state { return lean == Model.pair[rule.act] ? share * whole(rule) : 0 }
            return lean == nil || lean == rule.act ? (1 - share) * whole(rule) : share * undo() + whole(rule)
        }
        var left: Double { run.map { max(0, cost($0)) } ?? 0 }
        mutating func place(_ left: Double) {
            guard let run else { return }
            if Model.pair[run.act] == nil { rest[run.act] = left < run.seconds ? left : nil; return }
            let time = whole(run)
            if run.to == state { share = left / time; lean = share > 0 ? Model.pair[run.act] : nil; return }
            if let lean, lean != run.act, left > time { share = (left - time) / undo(); return }
            share = 1 - left / time
            lean = share > 0 ? run.act : nil
        }
    }
    struct Known {
        var state: Opening.State
        var strength: Double
        var tick: Int
        var exact = false
        var act: OpeningAct?
        var left = 0.0
        var hands = 0
        var beams = false
        var holder: Bool?
        var sure = false
        var face = 1.0
        var lean: OpeningAct?
        var share = 0.0
        var rest: [OpeningAct: Double] = [:]
    }

    static let count = 20
    static let behind = [1: [11, 18], 4: [12, 19]]
    static let extra: [Double] = (0..<count).map { [0, 1, 2, 4, 6, 7, 8, 18, 19].contains($0) ? 30 : [3, 5, 9, 10].contains($0) ? 10 : 0 }
    static let front = [11: 1, 18: 1, 12: 4, 19: 4]
    static let pair: [OpeningAct: OpeningAct] = [.open: .shut, .shut: .open, .bar: .unbar, .unbar: .bar, .lift: .lay, .lay: .lift]
    static let rules: [[Rule]] = (0..<count).map { id in
        let large = [0, 1, 2, 4, 6, 7, 8, 18, 19], small = [3, 5, 9, 10]
        if large.contains(id) || small.contains(id) {
            let swing = large.contains(id) ? 10.0 : 5.0, solo = id == 3
            var list = [
                Rule(act: .open, from: [.shut], to: .open, seconds: swing, least: 2),
                Rule(act: .shut, from: [.open], to: .shut, seconds: swing, least: solo ? 1 : 2),
                Rule(act: .unbar, from: [.barred], to: .shut, seconds: 40 - swing, least: 2),
                Rule(act: .bar, from: [.shut], to: .barred, seconds: solo ? 4 : 40 - swing, least: solo ? 1 : 2),
                Rule(act: .brace, from: [.shut, .barred, .broken], to: .barred, seconds: 180, least: 2, beam: true),
            ]
            if id == 0 { list.append(Rule(act: .block, from: [.shut, .barred], to: .blocked, seconds: 420, least: 2)) }
            return list
        }
        switch id {
        case 11, 12: return [Rule(act: .shut, from: [.open], to: .shut, seconds: 2, least: 1, falls: true), Rule(act: .open, from: [.shut], to: .open, seconds: 90, least: 8, held: true)]
        case 13: return [Rule(act: .lift, from: [.open], to: .lifted, seconds: 120, least: 2), Rule(act: .lay, from: [.lifted], to: .open, seconds: 300, least: 2), Rule(act: .cut, from: [.open, .lifted], to: .gone, seconds: 120, least: 2, falls: true)]
        case 14: return [Rule(act: .cut, from: [.open], to: .gone, seconds: 60, least: 1, falls: true)]
        case 15, 16: return [
            Rule(act: .open, from: [.shut], to: .open, seconds: 5, least: 1), Rule(act: .shut, from: [.open], to: .shut, seconds: 5, least: 1),
            Rule(act: .unbar, from: [.barred], to: .shut, seconds: 4, least: 1), Rule(act: .bar, from: [.shut], to: .barred, seconds: 4, least: 1),
        ]
        default: return []
        }
    }
    static let bodies: [[Going.Mover]] = (0..<count).map { id in
        switch id {
        case 0, 10: [.man, .horse]
        case 1, 11, 18: [.man, .horse, .troll, .cart, .engine]
        case 2, 5: [.man, .horse, .cart]
        case 4, 6, 7, 12, 13, 19: [.man, .horse, .cart, .troll]
        case 17: [.man, .horse, .troll]
        default: [.man]
        }
    }
    static func dusk(_ id: Int, _ locks: Bool) -> Opening.State {
        switch id {
        case 11, 12, 13, 14: .open
        case 18, 19: locks ? .barred : .open
        case 15, 17: .shut
        default: .barred
        }
    }
    static func free(_ s: Opening.State) -> Bool { s == .open || s == .broken }
    static func way(_ id: Int, _ s: [Opening.State]) -> Int? {
        if id == 10, s[2] == .blocked { return nil }
        if let locks = behind[id], locks.contains(where: { !free(s[$0]) }) { return nil }
        if id == 0, free(s[17]) { return 17 }
        if free(s[id]) { return id }
        return id == 2 && s[2] != .blocked && free(s[10]) ? 10 : nil
    }
    static func stands(_ id: Int, _ s: [Opening.State], inside: Bool) -> Int? {
        if way(id, s) != nil { return nil }
        if id == 10, s[2] == .blocked { return 2 }
        let row = ([id] + (behind[id] ?? [])).filter { !free(s[$0]) && s[$0] != .gone }
        return inside ? row.last : row.first
    }
    static func reached(_ act: OpeningAct, _ s: Opening.State) -> Bool {
        switch act {
        case .open: free(s)
        case .shut: [.shut, .barred, .blocked].contains(s)
        case .unbar: s == .shut || free(s)
        case .bar: s == .barred
        case .block: s == .blocked
        case .lift: s == .lifted
        case .lay: s == .open
        case .cut: s == .gone
        default: false
        }
    }
    static func looks(_ s: Opening.State, _ strength: Double) -> Opening.State { s == .barred || s == .blocked && strength > 0 ? .shut : s }
    static func level(_ strength: Double, _ face: Double) -> Double { strength <= 0 ? 0 : face < 0.6 ? 0.5 : 1 }

    static let strict = CommandLine.arguments.contains("strict")
    let locks: Bool
    var pieces: [Piece]
    var known: [[Known?]] = [Array(repeating: nil, count: Model.count), Array(repeating: nil, count: Model.count)]
    var grey = 0

    init(_ locks: Bool) {
        self.locks = locks
        pieces = (0..<Model.count).map { Piece(id: $0, state: Model.dusk($0, locks)) }
        for id in 0..<Model.count where id != 15 { look(id, 1, 0, true) }
    }

    var states: [Opening.State] { pieces.map(\.state) }
    func live(_ id: Int) -> Bool { pieces.indices.contains(id) && (locks || Model.front[id] == nil) }

    private mutating func clear(_ id: Int) {
        pieces[id].run = nil
        pieces[id].hands = 0
        pieces[id].names = []
        pieces[id].wants = []
        pieces[id].begun = false
        pieces[id].idle = false
    }

    func refuses(_ act: OpeningAct, _ id: Int) -> Reason? {
        guard live(id), let rule = pieces[id].rule(act) else { return .noWay }
        let p = pieces[id]
        if p.run?.act == act { return nil }
        if rule.from.contains(p.state) {
            if rule.beam, p.strength > 4.0 / 3 - 1e-6 { return .alreadyDone }
            if id == 0, rule.beam || act == .block, pieces[17].state != .shut { return .noWay }
            return nil
        }
        if rule.to == p.state, let other = Model.pair[act], p.lean == other && p.share > 0 || p.run?.act == other { return nil }
        return Model.reached(act, p.state) ? .alreadyDone : .noWay
    }

    mutating func order(_ act: OpeningAct, _ id: Int, company: Int?, person: UInt32, hands: Int) -> Reason? {
        if company != nil, hands <= 0 { return .tooFew }
        if let no = refuses(act, id) { return no }
        let p = pieces[id], me = Name(company: company, person: company == nil ? person : 0)
        if p.run?.act == act {
            if p.hands <= 0 { pieces[id].hands = hands }
            pieces[id].names.insert(me)
            return nil
        }
        if let run = p.run {
            if run.falls, Model.pair[run.act] != nil, p.begun { return .notYet }
            if p.hands > 0, !p.idle, p.names != [me] {
                if !p.wants.contains(act) { pieces[id].wants.append(act) }
                return .notYet
            }
        }
        take(act, id)
        pieces[id].wants = p.wants.filter { $0 != act }
        if Model.strict, let old = p.run?.act, !p.wants.contains(old) { pieces[id].wants.append(old) }
        guard let run = pieces[id].run else { return nil }
        pieces[id].hands = hands
        pieces[id].names = [me]
        pieces[id].idle = hands < run.least
        if !Model.strict, let old = p.run?.act, !p.wants.contains(old) { pieces[id].wants.append(old) }
        return nil
    }

    private mutating func take(_ act: OpeningAct, _ id: Int, really: Bool? = nil) {
        let p = pieces[id], rule = p.rule(act)!, undoes = rule.to == p.state && Model.pair[act] != nil
        clear(id)
        let some = undoes && p.lean == Model.pair[act] && p.share > 0
        if undoes, !(some && p.share < 2e-5 ? really ?? some : some) {
            if p.share < 2e-5 { pieces[id].lean = nil; pieces[id].share = 0 }
            return
        }
        pieces[id].run = rule
    }

    mutating func leave(_ id: Int, company: Int? = nil, person: UInt32? = nil) {
        let me = Name(company: company, person: person ?? 0)
        guard pieces.indices.contains(id), pieces[id].names.contains(me) else { return }
        pieces[id].names.remove(me)
        if pieces[id].names.isEmpty { pieces[id].hands = 0 }
    }

    mutating func put(_ id: Int, _ state: Opening.State) { if live(id) { become(id, state) } }

    private mutating func become(_ id: Int, _ state: Opening.State, beams: Bool = false) {
        if let run = pieces[id].run { pieces[id].rest[run.act] = nil }
        clear(id)
        pieces[id].state = state
        pieces[id].beams = beams
        pieces[id].lean = nil
        pieces[id].share = 0
        let p = pieces[id]
        pieces[id].rest = p.rest.filter { p.rule($0.key)!.from.contains(state) }
        if state == .broken || state == .gone { pieces[id].strength = 0; pieces[id].face = 0 } else if pieces[id].strength <= 0 { pieces[id].strength = 1; pieces[id].face = 1 }
        if !beams { pieces[id].strength = min(1, pieces[id].strength) }
        if id == 17, state != .shut {
            if let run = pieces[0].run, run.beam || run.act == .block { clear(0) }
            pieces[0].rest = [:]
        }
    }

    private mutating func fall(_ id: Int) -> Bool {
        guard pieces[id].strength <= 1e-4 else { return false }
        let old = pieces[id]
        become(id, id == 13 || id == 14 ? .gone : .broken)
        if let run = old.run, run.from.contains(pieces[id].state) {
            pieces[id].run = run
            pieces[id].rest[run.act] = old.rest[run.act]
            pieces[id].hands = old.hands
            pieces[id].names = old.names
            pieces[id].begun = old.begun
            pieces[id].idle = old.idle
        }
        return true
    }

    mutating func prepare(_ id: Int) {
        guard pieces.indices.contains(id), [.shut, .barred].contains(pieces[id].state), Model.extra[id] > 0 else { return }
        become(id, .barred, beams: true)
        pieces[id].rest[.brace] = nil
        look(id, 1, known[1][id]?.tick ?? 0, true)
    }

    func needs(_ act: OpeningAct, _ id: Int) -> Double? { refuses(act, id) == nil ? pieces[id].cost(pieces[id].rule(act)!) : nil }

    func opens(_ id: Int) -> Double? {
        if Model.way(id, states) != nil { return 0 }
        if id == 10, pieces[2].state == .blocked { return nil }
        var sum = 0.0
        for k in [id] + (Model.behind[id] ?? []) where !Model.free(pieces[k].state) {
            guard let act: OpeningAct = [.barred: .unbar, .shut: .open, .lifted: .lay][pieces[k].state], let first = needs(act, k) else { return nil }
            sum += first
            if act == .unbar { sum += Model.rules[k].first { $0.act == .open }!.seconds }
        }
        return sum
    }

    private mutating func wear(_ id: Int, _ value: Double) -> Bool {
        let change = value - pieces[id].strength
        pieces[id].strength = value
        if change < 0 || !pieces[id].beams { pieces[id].face = min(1, max(0, pieces[id].face + change)) }
        return fall(id)
    }

    mutating func hit(_ id: Int, _ amount: Double) -> Bool {
        guard live(id), amount.isFinite, amount > 0, ![.blocked, .broken, .gone].contains(pieces[id].state) else { return false }
        return wear(id, max(0, pieces[id].strength - amount))
    }

    mutating func measure(_ id: Int, _ value: Double) -> Bool {
        guard live(id), value.isFinite, ![.blocked, .broken, .gone].contains(pieces[id].state) else { return false }
        return wear(id, min(pieces[id].beams ? 2 : 1, max(0, value)))
    }

    mutating func choke(_ id: Int, _ full: Bool) -> Bool {
        guard live(id), pieces[id].state == (full ? .broken : .blocked), pieces[id].strength == 0 else { return false }
        let rest = pieces[id].rest
        become(id, full ? .blocked : .broken)
        pieces[id].rest = rest
        pieces[id].strength = 0
        pieces[id].face = 0
        return true
    }

    mutating func step(_ dt: Double, _ around: (Int, OpeningAct) -> Opening.Around, _ real: Openings.State, _ ended: [Opening.Done]) -> [Opening.Done] {
        var out: [Opening.Done] = []
        for id in pieces.indices {
            let p = pieces[id]
            func enough(_ rule: Rule) -> Bool { let a = around(id, rule.act); return a.hands >= rule.least && (a.held || !rule.held) }
            let itself = p.begun && p.run.map { $0.falls && Model.pair[$0.act] != nil } ?? false
            if !itself, !(p.run.map(enough) ?? false) {
                for next in p.wants where refuses(next, id) == nil && enough(p.rule(next)!) {
                    take(next, id, really: real.now[id].act == next || ended.contains { $0.id == id })
                    if pieces[id].run != nil || !Model.strict { break }
                }
            }
            pieces[id].wants = []
            guard let run = pieces[id].run else { continue }
            let here = around(id, run.act), pairs = Model.pair[run.act] != nil
            pieces[id].hands = max(0, here.hands)
            pieces[id].names = here.hands > 0 ? Set(here.companies.map { Name(company: $0) } + here.people.map { Name(person: $0) }) : []
            pieces[id].idle = !itself && !enough(run)
            if pieces[id].idle || here.struck && run.act == .unbar && pieces[id].beams { continue }
            pieces[id].begun = true
            var rest = pieces[id].left - (here.pace > 0 ? dt * Double(here.pace) : 0)
            if run.act == .unbar, pieces[id].beams {
                let over = rest - run.seconds
                if abs(over) < 4e-3 ? !real.now[id].beams || ended.contains(where: { $0.id == id }) : over < 0 {
                    pieces[id].beams = false
                    pieces[id].strength = min(1, pieces[id].strength)
                    rest = min(rest, run.seconds)
                }
            }
            pieces[id].place(max(0, rest))
            guard abs(rest) < 4e-3 ? ended.contains(where: { $0.id == id }) || real.now[id].act == run.act && real.now[id].left <= 0 : rest <= 0 else { continue }
            if here.inWay, !run.falls, run.to != .open, Model.free(pieces[id].state) { continue }
            out.append(Opening.Done(id: id, act: run.act, companies: pieces[id].companies, people: pieces[id].people, back: pairs && run.to == pieces[id].state))
            if run.beam {
                pieces[id].strength = max(pieces[id].strength, min(4.0 / 3, pieces[id].strength + 1.0 / 3))
                if pieces[id].state == .broken { pieces[id].face = pieces[id].strength }
            }
            become(id, run.to, beams: run.beam || pieces[id].beams && run.to == .barred)
        }
        return out
    }

    private func hidden(_ id: Int) -> Bool { Model.front[id].map { !Model.free(pieces[$0].state) } ?? false }

    mutating func look(_ id: Int, _ side: Int, _ tick: Int, _ exact: Bool) {
        guard pieces.indices.contains(id) else { return }
        let p = pieces[id], level = Model.level(p.strength, p.face), old = known[side][id]
        if exact {
            known[side][id] = Known(state: p.state, strength: p.strength, tick: tick, exact: true, act: p.run?.act, left: p.left, hands: p.hands, beams: p.beams, holder: p.holder, sure: true, face: level, lean: p.lean, share: p.share, rest: p.rest.filter { $0.key != p.run?.act })
            return
        }
        if side == 0 && hidden(id) || old.map({ $0.exact && $0.tick == tick }) ?? false { return }
        var new = Known(state: Model.looks(p.state, p.strength), strength: level, tick: tick, face: level)
        if let old, Model.looks(old.state, old.strength) == new.state {
            if old.face == level { new.strength = old.strength }
            new.state = old.state
            new.beams = old.beams
            new.sure = old.sure
        }
        known[side][id] = new
    }

    mutating func tried(_ id: Int, _ side: Int, _ tick: Int) {
        guard pieces.indices.contains(id), side == 1 || !hidden(id) else { return }
        look(id, side, tick, false)
        let p = pieces[id]
        guard [.shut, .barred, .blocked].contains(p.state), p.strength > 0, var k = known[side][id], !k.exact else { return }
        k.sure = true
        if p.state == .shut { k.state = .shut; k.beams = false } else if k.state != .blocked { k.state = .barred }
        known[side][id] = k
    }

    mutating func adopt(_ s: Openings.State, _ id: Int) {
        let n = s.now[id]
        grey += 1
        pieces[id].run = n.act.flatMap { pieces[id].rule($0) }
        pieces[id].lean = n.toward
        pieces[id].share = Double(n.moved)
        pieces[id].hands = n.hands
        pieces[id].names = Set(n.companies.map { Name(company: $0) } + n.people.map { Name(person: $0) })
        pieces[id].idle = n.idle
        pieces[id].wants = n.asked
        if pieces[id].run != nil { pieces[id].place(Double(n.left)) } else { pieces[id].begun = false }
    }

    mutating func follow(_ s: Openings.State) {
        for id in pieces.indices {
            let n = s.now[id]
            if (n.act == nil) != (pieces[id].run == nil), pieces[id].left < 1e-3, n.left < 1e-3, n.state == pieces[id].state { adopt(s, id); continue }
            guard n.act == pieces[id].run?.act else { continue }
            if pieces[id].run != nil, abs(Double(n.left) - pieces[id].left) < 4e-3 { pieces[id].place(Double(n.left)) }
            if pieces[id].run.map({ Model.pair[$0.act] == nil }) ?? true, abs((pieces[id].lean == nil ? 0 : pieces[id].share) - Double(n.moved)) < 2e-5, n.toward == nil || pieces[id].lean == nil || n.toward == pieces[id].lean {
                pieces[id].lean = n.toward
                pieces[id].share = Double(n.moved)
            }
            for r in n.kept { if let mine = pieces[id].rest[r.act], abs(mine - Double(r.left)) < 4e-3 { pieces[id].rest[r.act] = Double(r.left) } }
        }
    }

    static func same(_ kept: [Opening.Rest], _ rest: [OpeningAct: Double]) -> Bool {
        kept.count == rest.count && kept.allSatisfy { r in rest[r.act].map { abs($0 - Double(r.left)) < 6e-3 } ?? false }
    }

    func differs(_ s: Openings.State, movers: Bool) -> String? {
        for id in pieces.indices {
            let p = pieces[id], n = s.now[id]
            var name: String { "\(id) \(Openings.plan[id].name)" }
            if n.state != p.state { return "\(name): state \(n.state), model \(p.state)" }
            if abs(Double(n.strength) - p.strength) > 5e-5 { return "\(name): strength \(n.strength), model \(p.strength)" }
            if n.act != p.run?.act { return "\(name): act \(n.act.map(\.rawValue) ?? "none") \(n.left), model \(p.run?.act.rawValue ?? "none") \(p.left)" }
            if n.beams != p.beams { return "\(name): beams \(n.beams), model \(p.beams), \(p.run?.act.rawValue ?? "no work") \(p.left)" }
            if abs(Double(n.left) - p.left) > 4e-3 { return "\(name): \(n.act!) left \(n.left), model \(p.left)" }
            if abs(Double(n.face) - p.face) > 5e-5 { return "\(name): face \(n.face), model \(p.face)" }
            if n.asked != p.wants { return "\(name): asked \(n.asked), model \(p.wants)" }
            if n.idle != p.idle { return "\(name): idle \(n.idle), model \(p.idle), \(p.run?.act.rawValue ?? "no work")" }
            if p.run.map({ Model.pair[$0.act] == nil }) ?? true, abs(Double(n.moved) - p.share) > 1e-4 || p.share > 1e-4 && n.toward != p.lean { return "\(name): toward \(String(describing: n.toward)) \(n.moved), model \(String(describing: p.lean)) \(p.share)" }
            if !Model.same(n.kept, p.rest.filter { $0.key != p.run?.act }) { return "\(name): kept \(n.kept), model \(p.rest)" }
            if n.hands != p.hands || n.companies != p.companies || n.people != p.people || n.holder != p.holder { return "\(name): who \(n.hands) \(n.companies) \(n.people), model \(p.hands) \(p.companies) \(p.people)" }
        }
        let states = states
        for id in pieces.indices {
            let way = Model.way(id, states)
            if s.gap(id)?.id != way { return "\(id): way \(s.gap(id)?.id ?? -1), model \(way ?? -1)" }
            guard movers else { continue }
            for act in OpeningAct.allCases {
                let a = Draft.needs(s, act, id), b = needs(act, id)
                if (a == nil) != (b == nil) || abs((a ?? 0) - (b ?? 0)) > 0.01 { return "\(id): needs \(act) \(String(describing: a)), model \(String(describing: b)); \(s.now[id])" }
            }
            let a = Draft.opens(s, id), b = opens(id)
            if (a == nil) != (b == nil) || abs((a ?? 0) - (b ?? 0)) > 0.02 { return "\(id): opens in \(String(describing: a)), model \(String(describing: b)); \(s.now[id])" }
            for inside in [false, true] where s.standing(id, from: inside) != Model.stands(id, states, inside: inside) { return "\(id): standing \(s.standing(id, from: inside) ?? -1), model \(Model.stands(id, states, inside: inside) ?? -1)" }
            for m in Going.Mover.allCases {
                let may = way.map { Model.bodies[$0].contains(m) } ?? false, rate = s.perSecond(id, m)
                if s.lets(m, through: id) != may || (rate > 0) != may || !rate.isFinite { return "\(id): \(m) lets \(!may), rate \(rate), model \(may)" }
            }
        }
        return nil
    }

    func differsShown(_ s: Openings.State, _ side: Int) -> String? {
        let v = s.shown(side == 0)
        for id in pieces.indices {
            let n = v.now[id], k = known[side][id]
            let state = k?.state ?? Model.looks(Model.dusk(id, locks), 1)
            if n.state != state || abs(Double(n.strength) - (k?.strength ?? 1)) > 5e-5 || n.act != k?.act || abs(Double(n.left) - (k?.left ?? 0)) > 4e-3 || n.hands != k?.hands ?? 0 || n.holder != k?.holder || n.beams != k?.beams ?? false || abs(Double(n.face) - (k?.face ?? 1)) > 5e-5 || !Model.same(n.kept, k?.rest ?? [:]) || !n.companies.isEmpty || !n.people.isEmpty { return "\(id): shown \(n), model \(String(describing: k))" }
            let seen = v.seen(id, by: side == 0)
            if seen?.tick != k?.tick || seen?.exact != k?.exact || seen?.sure != k?.sure || k.map({ $0.act == nil && abs($0.share - Double(seen!.moved)) > 1e-4 }) ?? false { return "\(id): seen \(String(describing: seen)), model \(String(describing: k))" }
            if v.seen(id, by: side == 1) != nil { return "\(id): knows what the other side saw" }
        }
        return nil
    }
}

struct Tally {
    var steps = 0, nights = 0, parted = 0, broken = 0, loads = 0, saveFaults = 0, unsound = 0, turned = 0, chokes = 0, late = 0, loosened = 0, stopped = 0, asked = 0, unlike = 0, aside = 0, noted = 0, moved = 0, dead = 0, taken = 0
    var example = "", deadly = "", grabbed = ""
    var firsts: [(seed: UInt64, step: Int, what: String)] = []
    var yes: [String: Int] = [:], ends: [String: Int] = [:], no: [String: Int] = [:], forks: [String: Int] = [:], leaks: [String: Int] = [:], leak: [String: String] = [:]

    mutating func add(_ o: Tally) {
        steps += o.steps; nights += o.nights; parted += o.parted; broken += o.broken; loads += o.loads; saveFaults += o.saveFaults; unsound += o.unsound; turned += o.turned; chokes += o.chokes; late += o.late; loosened += o.loosened; stopped += o.stopped; asked += o.asked; unlike += o.unlike; aside += o.aside; noted += o.noted; moved += o.moved; dead += o.dead; taken += o.taken
        if example.isEmpty { example = o.example }; if deadly.isEmpty { deadly = o.deadly }; if grabbed.isEmpty { grabbed = o.grabbed }
        firsts += o.firsts
        yes.merge(o.yes, uniquingKeysWith: +); ends.merge(o.ends, uniquingKeysWith: +); no.merge(o.no, uniquingKeysWith: +)
        forks.merge(o.forks, uniquingKeysWith: +); leaks.merge(o.leaks, uniquingKeysWith: +); leak.merge(o.leak) { a, _ in a }
    }
}

@main struct OpeningsAbuse {
    typealias State = Openings.State
    typealias Around = Opening.Around
    typealias Hands = (Int, Opening.Job) -> Around

    static var bad = 0
    static let workers = 4
    static let tick: Float = 1.0 / 60
    static let west = 0, crown = 1, east = 2, shepherd = 3, grille = 11, bridge = 13, store = 16, filling = 17, away = Around()
    static let ours = 12, others = 15, enemy = 1, long = 600 * 60

    static func holds(_ name: String, _ ok: Bool) { if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", name) }
    static func told(_ name: String, _ got: String, _ want: String) {
        holds(name + (got == want ? ": \(got)" : " | got: \(got) | want: \(want)"), got == want)
    }
    static func note(_ text: String) { print("note", text) }

    static func save(_ s: State) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try! e.encode(s)
    }
    static func again(_ s: State) -> State { try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(s)) }
    static func same(_ a: State, _ b: State) -> Bool {
        a == b && zip(a.now, b.now).allSatisfy { $0.strength.bitPattern == $1.strength.bitPattern && $0.left.bitPattern == $1.left.bitPattern }
            && zip(a.seen, b.seen).allSatisfy { zip($0, $1).allSatisfy { $0?.strength.bitPattern == $1?.strength.bitPattern && $0?.left.bitPattern == $1?.left.bitPattern } }
    }

    static func crew(_ hands: Int, _ companies: [Int] = [], _ people: [UInt32] = [], inWay: Bool = false) -> Around { Around(hands: hands, companies: companies, people: people, inWay: inWay, held: true) }
    static func at(_ id: Int, _ act: OpeningAct, _ here: Around) -> Hands { { k, job in k == id && job.act == act ? here : away } }

    static func play(_ s: inout State, _ ticks: Int, _ around: Hands, until: OpeningAct? = nil, each: (inout State, Int) -> Void = { _, _ in }) -> (tick: Int, done: Opening.Done)? {
        for t in 0..<ticks {
            each(&s, t)
            for d in s.step(tick, around) where until == nil || d.act == until { return (t + 1, d) }
        }
        return nil
    }
    static func seconds(_ got: (tick: Int, done: Opening.Done)?) -> String { got.map { String(format: "after %.0f s", Float($0.tick) * tick) } ?? "never in 10 min" }
    static func who(_ got: (tick: Int, done: Opening.Done)?) -> String { got.map { "companies \($0.done.companies), people \($0.done.people)" } ?? "never done" }
    static func word(_ r: Reason?) -> String { r?.rawValue ?? "accepted" }
    static func look(_ s: State, _ id: Int) -> String { "\(s.now[id].state) \(s.now[id].act.map { "\($0.rawValue) \(Int(s.now[id].left.rounded())) s left" } ?? "no work")" }

    static func time(_ s: State, _ act: OpeningAct, _ id: Int) -> Float { Openings.plan[id].job(act)!.seconds + (s.now[id].beams ? Float(Model.extra[id]) : 0) }

    static func first() {
        let ten = crew(10, [ours])
        for order in [[ours, enemy], [enemy, ours]] {
            var s = State()
            told("1 opposite orders every tick, \(order[0]) asked first", seconds(play(&s, long, at(west, .unbar, ten)) { s, _ in
                for c in order { _ = s.begin(c == ours ? .unbar : .bar, at: west, by: c, hands: c == ours ? 10 : 3) }
            }), "after 30 s")
        }
        var s = State(), t = 0
        told("2 one of two loses hold for one tick every 20 s", seconds(play(&s, long, { id, job in id == west && job.act == .unbar ? crew(t % 1200 == 1199 ? 1 : 2, [ours]) : away }) { s, now in
            t = now; _ = s.begin(.bar, at: west, by: enemy, hands: 3); _ = s.begin(.unbar, at: west, by: ours, hands: 2)
        }), "after 30 s")
        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 10)
        _ = play(&s, 179 * 60, at(west, .brace, ten))
        _ = s.help(.brace, at: west, person: 9001)
        told("3 a stranger joins and turns", word(s.help(.unbar, at: west, person: 9001)) + ", " + look(s, west), "notYet, barred brace 1 s left")
        s = State()
        s.put(shepherd, .shut)
        _ = s.begin(.bar, at: shepherd, by: ours, hands: 2); _ = s.begin(.bar, at: shepherd, by: others, hands: 2); _ = s.help(.bar, at: shepherd, person: 77)
        _ = play(&s, 60, at(shepherd, .bar, crew(5, [ours, others], [77])))
        s.leave(shepherd, company: others)
        told("4 two companies and a porter, one leaves: the others are named", who(play(&s, 600, at(shepherd, .bar, crew(3, [ours], [77])))), "companies [12], people [77]")
        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 2)
        _ = play(&s, 60, at(west, .brace, crew(2, [ours])))
        told("5 the first works 1 s and goes, the second 179 s", who(play(&s, 12_000, at(west, .brace, crew(2, [others])))), "companies [15], people []")
        s = State()
        _ = s.begin(.brace, at: crown, by: ours, hands: 2)
        _ = play(&s, 11_000, at(crown, .brace, crew(2, [ours])))
        for act in [OpeningAct.unbar, .open, .shut, .bar] { _ = s.begin(act, at: crown, by: ours, hands: 2); _ = play(&s, 3_000, at(crown, act, crew(2, [ours]))) }
        told("8 beams gone after the gate was opened", String(format: "%.2f %@", s.now[crown].strength, "\(s.now[crown].state)"), "1.00 barred")
        var more = 0
        for n in 2...200 { var g = State(); for _ in 0..<n { _ = g.hit(crown, 1 / Float(n)) }; if g.now[crown].state != .broken { more += 1 } }
        told("10 n blows of 1/n leave a gate standing, n 2...200", "\(more)", "0")
        s = State()
        _ = s.begin(.unbar, at: west, by: enemy, hands: 2)
        _ = play(&s, 600, at(west, .unbar, crew(2, [enemy])))
        s.look(west, by: true, tick: 600, exact: true)
        told("11 raiders at work inside are seen by their own side", look(s.shown(true), west) + ", \(s.shown(true).now[west].hands) hands", "barred unbar 20 s left, 2 hands")
    }

    static func shutOut() {
        let ten = crew(10, [ours]), raider = crew(1, [], [100])
        var s = State()
        _ = s.help(.unbar, at: west, person: 100)
        told("A one raider keeps his hand on a bar that takes two; ten of ours order brace every tick", seconds(play(&s, long, { id, job in id != west ? away : job.act == .unbar ? raider : job.act == .brace ? ten : away }, until: .brace) { s, _ in
            _ = s.begin(.brace, at: west, by: ours, hands: 10)
        }), "after 180 s")
        s = State(innerLocks: true)
        _ = s.begin(.shut, at: grille, by: ours, hands: 1)
        _ = play(&s, 60, at(grille, .shut, crew(1, [ours])))
        _ = play(&s, 1, { _, _ in away })
        _ = s.help(.open, at: grille, person: 100)
        told("A the grille is half down, one raider at a winch that takes eight; ours at the rope say let it fall", seconds(play(&s, long, { id, job in id != grille ? away : job.act == .open ? raider : crew(1, [ours]) }, until: .shut) { s, _ in
            _ = s.begin(.shut, at: grille, by: ours, hands: 1)
        }), "after 1 s")
        s = State()
        told("A our own porter holds E on brace, alone; his company of ten orders unbar every tick", seconds(play(&s, long, { id, job in id != west ? away : job.act == .brace ? crew(1, [], [77]) : job.act == .unbar ? ten : away }, until: .unbar) { s, _ in
            _ = s.help(.brace, at: west, person: 77); _ = s.begin(.unbar, at: west, by: ours, hands: 10)
        }), "after 30 s")
        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 10)
        told("A ten of ours brace, one raider lays a hand on the same beam; ours want to unbar instead", seconds(play(&s, long, { id, job in id != west ? away : job.act == .brace ? crew(1, [], [100]) : job.act == .unbar ? ten : away }, until: .unbar) { s, _ in
            _ = s.help(.brace, at: west, person: 100); _ = s.begin(.unbar, at: west, by: ours, hands: 10)
        }), "after 30 s")
        for (order, every) in [([enemy, ours], 1), ([ours, enemy], 1), ([enemy, ours], 60)] {
            s = State()
            told("B five of theirs stand there and fight, none works; \(order[0] == enemy ? "they are" : "we are") asked first, every \(every) ticks; ours brace", seconds(play(&s, long, at(west, .brace, ten), until: .brace) { s, t in
                if t % every == 0 { for c in order { _ = s.begin(c == ours ? .brace : .unbar, at: west, by: c, hands: c == ours ? 10 : 5) } }
            }), "after 180 s")
        }
        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 10)
        _ = play(&s, 60, at(west, .brace, crew(10, Array(repeating: ours, count: 10))))
        told("C Around names the company once per hand, the company alone there changes its mind", word(s.begin(.unbar, at: west, by: ours, hands: 10)), "accepted")
        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 2)
        _ = play(&s, 60, at(west, .brace, crew(2)))
        s.leave(west, company: 23)
        told("C hands without a name at work, a company that was never there leaves: hands", "\(s.now[west].hands)", "2")
        s = State()
        note("one hand for a bar that takes two: \(word(s.begin(.unbar, at: west, by: ours, hands: 1))), and it never moves")
    }

    struct Squad {
        var company: Int?
        var person: UInt32 = 0
        var here = 0
        var told = 10
        var leaves = false
        var says: (Int) -> [OpeningAct]
    }

    static func men(_ company: Int, _ here: Int, told: Int? = nil, leaves: Bool = false, _ says: @escaping (Int) -> [OpeningAct]) -> Squad { Squad(company: company, here: here, told: told ?? max(1, here), leaves: leaves, says: says) }
    static func one(_ person: UInt32, _ here: Int, leaves: Bool = false, _ says: @escaping (Int) -> [OpeningAct]) -> Squad { Squad(company: nil, person: person, here: here, leaves: leaves, says: says) }

    static func contest(_ s: inout State, _ id: Int, _ squads: [Squad], _ ticks: Int, from: Int = 0, until: OpeningAct? = nil, _ shape: (inout Around, OpeningAct, Int) -> Void = { _, _, _ in }) -> (tick: Int, done: Opening.Done)? {
        var wish = [OpeningAct?](repeating: nil, count: squads.count)
        for t in from..<(from + ticks) {
            for (k, q) in squads.enumerated() { for act in q.says(t) {
                wish[k] = act
                if let c = q.company { _ = s.begin(act, at: id, by: c, hands: q.told) } else { _ = s.help(act, at: id, person: q.person) }
                if q.leaves { wish[k] = nil; if let c = q.company { s.leave(id, company: c) } else { s.leave(id, person: q.person) } }
            } }
            let done = s.step(tick) { k, job in
                guard k == id else { return away }
                var a = Around(held: true)
                for (n, q) in squads.enumerated() where wish[n] == job.act && q.here > 0 {
                    a.hands += q.here
                    if let c = q.company { a.companies.append(c) } else { a.people.append(q.person) }
                }
                shape(&a, job.act, t)
                return a
            }
            for d in done where d.id == id && (until == nil || d.act == until) { return (t + 1, d) }
        }
        return nil
    }

    static func versus(_ name: String, _ id: Int, _ from: Opening.State, _ mine: [Squad], _ foes: [Squad], _ act: OpeningAct, _ want: String, ready: Bool = false, _ shape: (inout Around, OpeningAct, Int) -> Void = { _, _, _ in }) {
        let got = [foes + mine, mine + foes].map { squads -> String in
            var s = State(innerLocks: id == grille)
            s.put(id, from)
            if ready { s.prepare(id) }
            return seconds(contest(&s, id, squads, long, until: act, shape))
        }
        told("3 \(name); asked before ours, after ours", got.joined(separator: ", "), "\(want), \(want)")
    }

    static func orders() {
        let brace = [men(ours, 10) { _ in [.brace] }]
        versus("their captain, nobody there, says unbar, block, unbar, block; ours brace", west, .barred, brace, [men(enemy, 0, told: 25) { $0 % 2 == 0 ? [.unbar] : [.block] }], .brace, "after 180 s")
        versus("two of their captains, nobody there, take turns with unbar and block", west, .barred, brace, [men(enemy, 0, told: 25) { $0 % 2 == 0 ? [.unbar] : [] }, men(enemy + 1, 0, told: 25) { $0 % 2 == 1 ? [.block] : [] }], .brace, "after 180 s")
        versus("their captain, nobody there, says brace and unbar in one tick", west, .barred, brace, [men(enemy, 0, told: 25) { _ in [.brace, .unbar] }], .brace, "after 180 s")
        versus("their captain, nobody there, says every act in one tick", west, .barred, brace, [men(enemy, 0, told: 25) { _ in OpeningAct.allCases }], .brace, "after 180 s")
        versus("their captain orders unbar and calls it off in one tick", west, .barred, brace, [men(enemy, 0, told: 25, leaves: true) { _ in [.unbar] }], .brace, "after 180 s")
        versus("their captain says brace, leaves, says unbar, leaves", west, .barred, brace, [men(enemy, 0, told: 25, leaves: true) { _ in [.brace, .unbar] }], .brace, "after 180 s")
        versus("a raider with his hand on the beam says brace, then unbar", west, .barred, brace, [one(100, 1) { _ in [.brace, .unbar] }], .brace, "after 180 s")
        versus("ours leave and ask again every tick, their captain says unbar", west, .barred, [men(ours, 10) { _ in [.brace] }, men(others, 0, leaves: true) { _ in [.brace] }], [men(enemy, 0, told: 25) { _ in [.unbar] }], .brace, "after 180 s")
        versus("a raider pulls and lets go of the store door every tick, our porter bars it", store, .shut, [one(77, 1) { _ in [.bar] }], [one(100, 0, leaves: true) { _ in [.open] }], .bar, "after 4 s")
        versus("two companies of ours brace for a tick, then both unbar", west, .barred, [men(ours, 5) { $0 == 0 ? [.brace] : [.unbar] }, men(others, 5) { $0 == 0 ? [.brace] : [.unbar] }], [men(enemy, 0, told: 25) { _ in [.brace] }], .unbar, "after 30 s")
        versus("ours lift the bridge, their captain says lay and cut", bridge, .open, [men(ours, 2) { _ in [.lift] }], [men(enemy, 0, told: 25) { _ in [.lay, .cut] }], .lift, "after 120 s")

        versus("their captain, nobody there, says unbar; two of ours say bar to keep it barred; ours brace", west, .barred, brace, [men(enemy, 0, told: 25) { _ in [.unbar] }, men(others, 2) { _ in [.bar] }], .brace, "after 180 s")
        versus("their captain, nobody there, says open; two men say shut to keep it shut; ours bar", west, .shut, [men(ours, 10) { _ in [.bar] }], [men(enemy, 0, told: 25) { _ in [.open] }, men(others, 2) { _ in [.shut] }], .bar, "after 30 s")
        versus("a raider out of reach says open, one man says shut; our porter bars the store door", store, .shut, [one(77, 1) { _ in [.bar] }], [one(100, 0) { _ in [.open] }, one(101, 1) { _ in [.shut] }], .bar, "after 4 s")
        versus("a captain, nobody there, says lift; two men say lay; ours cut the bridge", bridge, .open, [men(ours, 10) { _ in [.cut] }], [men(enemy, 0, told: 25) { _ in [.lift] }, men(others, 2) { _ in [.lay] }], .cut, "after 120 s")
        func shouts(_ act: OpeningAct) -> [Squad] { [men(enemy, 0, told: 25) { _ in [act] }] }
        versus("two porters, each by himself, unbar; a captain with nobody there says bar", west, .barred, [one(77, 1) { _ in [.unbar] }, one(78, 1) { _ in [.unbar] }], shouts(.bar), .unbar, "after 30 s")
        versus("two porters, each by himself, open the East gate; a captain with nobody there says shut", east, .shut, [one(77, 1) { _ in [.open] }, one(78, 1) { _ in [.open] }], shouts(.shut), .open, "after 10 s")
        versus("two companies lift the bridge with one hand each; a captain with nobody there says lay", bridge, .open, [men(ours, 1) { _ in [.lift] }, men(others, 1) { _ in [.lift] }], shouts(.lay), .lift, "after 120 s")
        versus("ten of ours need 5 s to get there and unbar; a captain with nobody there says bar", west, .barred, [men(ours, 10) { _ in [.unbar] }], shouts(.bar), .unbar, "after 35 s") { a, act, t in if act == .unbar, t < 300 { a = away } }

        func after(_ seconds: Int, _ id: Int, _ from: Opening.State, _ squads: [Squad]) -> State { var s = State(innerLocks: id == grille); s.put(id, from); _ = contest(&s, id, squads, seconds * 60); return s }
        var s = after(10, west, .barred, brace)
        let join = word(s.begin(.brace, at: west, by: enemy, hands: 11)), turn = word(s.begin(.unbar, at: west, by: enemy, hands: 11)), at_ = look(s, west)
        _ = contest(&s, west, brace, 1)
        told("3 ten have braced 10 s; theirs say brace (\(join)), then unbar, in one tick; then the step", "\(turn), \(at_); \(look(s, west)), asked \(s.now[west].asked.count)", "notYet, barred brace 170 s left; barred brace 170 s left, asked 0")
        s = after(1, store, .shut, [one(77, 1) { _ in [.bar] }])
        let with = word(s.help(.bar, at: store, person: 100)), against = word(s.help(.open, at: store, person: 100))
        told("3 our porter bars the store door for 1 s; a raider says bar (\(with)), then open, in one tick", "\(against), \(look(s, store))", "notYet, shut bar 3 s left")
        s = after(10, west, .barred, brace + [men(enemy, 1, told: 20) { _ in [.brace] }])
        let stand = word(s.begin(.unbar, at: west, by: enemy, hands: 20))
        _ = contest(&s, west, brace + [men(enemy, 1, told: 20) { _ in [.unbar] }], 60)
        told("3 ten of ours and one of theirs at our beam, his company of twenty stands by and says unbar for 1 s", stand + ", " + look(s, west), "notYet, barred brace 169 s left")
        s = after(1, west, .barred, [men(ours, 6) { _ in [.brace] }, men(others, 4) { _ in [.brace] }])
        let four = word(s.begin(.unbar, at: west, by: others, hands: 4))
        _ = contest(&s, west, [men(others, 4) { _ in [.unbar] }, men(ours, 6) { _ in [.brace] }], 60)
        let kept = look(s, west)
        _ = contest(&s, west, [men(others, 4) { _ in [.unbar] }, men(ours, 6) { _ in [.unbar] }], 1)
        told("3 six and four of ours brace, the four say unbar (\(four)), a second later the six", kept + "; " + look(s, west), "barred brace 178 s left; barred unbar 30 s left")
        s = after(1, west, .barred, brace + [one(100, 1) { _ in [.brace] }])
        _ = contest(&s, west, [men(ours, 10) { _ in [.unbar] }, one(100, 1) { _ in [.brace] }], 1)
        told("3 ten brace, a raider lays a hand on the same beam; ours say unbar: one tick later", look(s, west), "barred unbar 30 s left")
        s = after(10, west, .barred, brace)
        s.leave(west, company: ours)
        let gone = word(s.begin(.unbar, at: west, by: enemy, hands: 25)), back = word(s.begin(.brace, at: west, by: ours, hands: 10))
        _ = contest(&s, west, brace, 1)
        told("3 ours leave and come back in one tick, theirs say unbar in between (\(gone), ours \(back))", look(s, west), "barred brace 170 s left")

        let rope = [one(77, 1) { $0 < 30 ? [.shut] : [] }], winch = [men(enemy, 8) { _ in [.open] }]
        versus("the grille falls, eight at the winch say open every tick", grille, .open, rope, winch, .shut, "after 2 s")
        versus("the grille falls, eight at the winch say open every tick; it is open again", grille, .open, rope, winch, .open, "after 92 s")
        versus("nobody at the rope, their captain says shut every tick; ours wind the grille up", grille, .shut, [men(ours, 8) { _ in [.open] }], [men(enemy, 0) { _ in [.shut] }], .open, "after 90 s")
        versus("nobody at the rope, their captain says shut and open every tick over an open grille; it falls", grille, .open, [men(ours, 8) { _ in [.open] }], [men(enemy, 0) { _ in [.shut, .open] }], .shut, "never in 10 min")
        let ram: (inout Around, OpeningAct, Int) -> Void = { a, _, _ in a.struck = true }
        versus("beams up, the ram strikes without end, a captain with nobody there says unbar; ours brace", crown, .barred, brace, [men(enemy, 0) { _ in [.unbar] }], .brace, "after 180 s", ready: true, ram)
        s = State(); s.prepare(crown)
        let dead = contest(&s, crown, [men(enemy, 2) { _ in [.unbar] }] + brace, long, until: .brace) { a, act, t in a.struck = true; if t >= 3_600, act == .unbar { a = away } }
        told("3 two raiders at the beams under the ram for 60 s, then dead; ours ask for brace all the time", seconds(dead), "after 240 s")
        let crowd: (inout Around, OpeningAct, Int) -> Void = { a, _, t in a.inWay = t < 1_200 }
        versus("people stand in the gap for 20 s, their captain says open; ours shut", east, .open, [men(ours, 2) { _ in [.shut] }], [men(enemy, 0) { _ in [.open] }], .shut, "after 20 s", crowd)
        versus("the same, their captain says open and shut", east, .open, [men(ours, 2) { _ in [.shut] }], [men(enemy, 0) { _ in [.open, .shut] }], .shut, "after 20 s", crowd)
        versus("a finished shut waits for the gap, then ours change to open for 5 s and back", east, .open, [men(ours, 2) { $0 / 300 % 4 == 3 ? [.open] : [.shut] }], [men(enemy, 0) { _ in [.open] }], .shut, "after 25 s", crowd)

        var lost: [String] = [], falls: Set<String> = [], swaps = 0
        for p in Openings.plan { for job in p.jobs { for from in job.from where !job.runs {
            func run(_ other: Opening.Job, _ cut: Bool, _ first: Bool) -> Int? {
                var g = State(innerLocks: true)
                for l in [11, 12, 18, 19] { g.put(l, .open) }
                if from == .broken { _ = g.hit(p.id, 1) } else { g.put(p.id, from) }
                let at_ = Int(job.seconds * 36), mine = men(ours, job.least) { _ in [job.act] }, foe = men(enemy, other.least) { cut && $0 == at_ ? [other.act] : [] }
                return contest(&g, p.id, first ? [foe, mine] : [mine, foe], 60_000, until: job.act) { a, act, t in
                    if cut, t == at_, act == job.act { a.hands -= 1 }
                    if t != at_, act == other.act, act != job.act { a = away }
                }?.tick
            }
            guard let plain = run(job, false, true) else { lost.append("\(p.name) \(job.act.rawValue) never done"); continue }
            for other in p.jobs where other.act != job.act { for first in [true, false] {
            swaps += 1
            let late = run(other, true, first).map { $0 - plain }
            if p.kind == .grille, let late, late > 12 { falls.insert("\(p.name) \(Int((Float(late) * tick).rounded())) s") } else if late.map({ $0 > 12 }) ?? true { lost.append("\(p.name) \(job.act.rawValue) from \(from.rawValue), \(other.act.rawValue) for one tick: \(late.map { "\(Int((Float($0) * tick).rounded())) s" } ?? "never done")") }
        } } } } }
        for l in Set(lost).sorted().prefix(8) { print("     ", l) }
        told("3 at 60 % one of ours is missing for one tick, theirs take over with enough hands and are gone again: more than 12 ticks lost, of \(swaps) without the grilles", "\(lost.count)", "0")
        note("the same at the winch of a grille, one raider at the rope for one tick: \(falls.sorted()) lost")

        var reach: [String] = [], runs = 0, worst = 0
        for (id, act, from) in [(west, OpeningAct.brace, Opening.State.barred), (west, .block, .shut), (crown, .unbar, .barred), (shepherd, .bar, .shut), (bridge, .lift, .open), (store, .bar, .shut), (east, .open, .shut)] {
            for wait in [1, 2, 7, 60, 601] { for seed in 0..<3 {
                let least = Openings.plan[id].job(act)!.least, need = Int(Openings.plan[id].job(act)!.seconds * 60), jobs = Openings.plan[id].jobs.map(\.act)
                var g = State()
                g.put(id, from)
                var dice = Dice(x: UInt64(id * 1_000 + wait * 10 + seed))
                let table: [[[OpeningAct]]] = (0..<4).map { _ in (0..<(need + 300)).map { _ in dice.one(in: wait) ? (0..<(1 + dice.roll(3))).map { _ in dice.pick(jobs) } : [] } }
                let foes = (0..<4).map { k in men(k, 0, told: 1 + dice.roll(25), leaves: k == 3) { table[k][$0] } }
                runs += 1
                let mine = seed == 0 ? [men(ours, least) { _ in [act] }] : (0..<least).map { k in seed == 1 ? one(70 + UInt32(k), 1) { _ in [act] } : men(ours + k, 1) { _ in [act] } }
                let end = contest(&g, id, [foes[0], foes[3]] + mine + [foes[1], foes[2]], need + 300, until: act)
                if let end { worst = max(worst, end.tick - need) }
                if end.map({ $0.tick > need + 12 }) ?? true { reach.append("\(Openings.plan[id].name) \(act) by \(["one company", "single men", "companies of one"][seed]), an order every \(wait) ticks: " + (end.map { "\($0.tick) ticks instead of \(need)" } ?? "not in \(need + 300) ticks, \(look(g, id))")) }
            } }
        }
        for r in reach.prefix(6) { print("     ", r) }
        told("3 four captains with nobody there say one to three things at a time, before and after ours, one leaves each time; ours are one company, single men, companies of one: more than 12 ticks late, of \(runs) (else at most \(worst))", "\(reach.count)", "0")

        s = State()
        _ = s.begin(.brace, at: west, by: ours, hands: 10)
        let shout = contest(&s, west, [men(enemy, 0) { $0 == 60 ? [.unbar] : [] }, men(ours, 10) { _ in [] }], long, until: .brace) { a, act, t in if t > 300, act == .brace { a = crew(10, [ours]) } }
        note("ours say brace once and stand there from second 5 on; a captain with nobody there says unbar once at second 1: \(seconds(shout)), \(look(s, west))")
        for first in [true, false] {
            s = State(); s.put(west, .shut)
            let two = men(enemy, 2) { _ in [.open] }, ten = men(ours, 10) { _ in [.bar] }, end = contest(&s, west, first ? [two, ten] : [ten, two], long)
            note("two raiders say open, ten of ours bar, both from the same tick on, \(first ? "raiders" : "ours") asked first: \(end!.done.act) \(seconds(end))")
        }
        for whole in [true, false] {
            let mine = whole ? [men(ours, 10) { $0 < 600 ? [.brace] : [.block] }] : [men(ours, 5) { $0 < 600 ? [.brace] : [.block] }, men(others, 5) { $0 < 600 ? [.brace] : [.block] }]
            s = State()
            _ = contest(&s, west, [men(enemy, 2) { $0 < 60 ? [] : [.unbar] }] + mine, 660)
            note("ten of ours change from brace to block while two raiders at the bar say unbar from second 1 on, asked first, ours are \(whole ? "one company" : "two companies"): \(look(s, west))")
        }
        s = State(innerLocks: true); s.put(grille, .shut)
        _ = contest(&s, grille, [men(ours, 8) { _ in [.open] }], 80 * 60)
        let wound = look(s, grille)
        _ = contest(&s, grille, [one(100, 1) { _ in [.shut] }, men(ours, 7) { _ in [.open] }], 1)
        let slip = look(s, grille)
        _ = contest(&s, grille, [men(ours, 8) { _ in [.open] }], 180)
        note("grille \(wound); one tick with seven at the winch and one raider at the rope: \(slip); eight again, 3 s later: \(look(s, grille))")
    }

    static func resting() {
        let ten = crew(10, [ours])
        func go(_ s: inout State, _ id: Int, _ act: OpeningAct, _ seconds: Double) { _ = s.begin(act, at: id, by: ours, hands: 10); _ = play(&s, Int(seconds * 60), at(id, act, ten)) }
        func rest(_ s: State, _ id: Int) -> String { OpeningAct.allCases.compactMap { a in Draft.needs(s, a, id).map { "\(a.rawValue) \(Int($0.rounded()))" } }.joined(separator: " ") }
        var s = State()
        go(&s, west, .unbar, 20); go(&s, west, .brace, 100); go(&s, west, .block, 300); go(&s, west, .brace, 30); go(&s, west, .unbar, 5)
        told("5 West: unbar 20, brace 100, block 300, brace 30, unbar 5 s; still needed", rest(s, west), "bar 25 unbar 5 block 120 brace 50")
        go(&s, west, .unbar, 6)
        told("5 the bar comes off: beams and wall keep their work", look(s, west) + ": " + rest(s, west), "shut no work: open 10 bar 30 block 120 brace 50")
        go(&s, west, .open, 11)
        told("5 it stands open", look(s, west) + ": " + rest(s, west), "open no work: shut 10")
        go(&s, west, .shut, 11)
        told("5 and is shut again", look(s, west) + ": " + rest(s, west), "shut no work: open 10 bar 30 block 420 brace 180")
        s = State()
        go(&s, crown, .unbar, 31); go(&s, crown, .bar, 15); go(&s, crown, .open, 5)
        told("5 shut, bar 15 s, open 5 s", look(s, crown) + ": " + rest(s, crown), "shut open 20 s left: open 20 shut 0 bar 20 unbar 10 brace 180")
        go(&s, crown, .open, 14)
        told("5 14 s later", look(s, crown) + ": " + rest(s, crown), "shut open 6 s left: open 6 shut 4 bar 34 brace 180")
        s = State()
        go(&s, crown, .unbar, 31); go(&s, crown, .bar, 15); _ = s.begin(.open, at: crown, by: ours, hands: 10); _ = play(&s, 60, at(crown, .open, ten))
        let off_ = word(s.begin(.shut, at: crown, by: ours, hands: 10))
        told("5 bar 15 s on, open 1 s, then shut calls it off", "\(off_), \(look(s, crown)): \(rest(s, crown))", "accepted, shut no work: open 24 bar 16 unbar 14 brace 180")
        s = State()
        go(&s, crown, .unbar, 31); go(&s, crown, .bar, 15); go(&s, crown, .open, 1); go(&s, crown, .shut, 1); go(&s, crown, .bar, 17)
        told("5 and the bar goes on where it was", look(s, crown), "barred no work")
        s = State()
        go(&s, west, .brace, 179); go(&s, west, .unbar, 1)
        _ = s.hit(west, 0.4); _ = s.measure(west, 0.9)
        told("5 brace 179 s put aside, blows and a measure", rest(s, west), "bar 1 unbar 29 block 420 brace 1")
        _ = s.hit(west, 1)
        told("5 6 then the gate falls", look(s, west) + ": " + rest(s, west), "broken no work: brace 1")
        _ = s.choke(west, true)
        let under = rest(s, west)
        _ = s.choke(west, false)
        told("5 6 rubble in and out", "[\(under)] " + look(s, west) + ": " + rest(s, west), "[] broken no work: brace 1")
        _ = s.hit(filling, 1)
        let torn = rest(s, west)
        s.put(filling, .shut)
        told("7 the filling goes, then stands again", "[\(torn)] \(rest(s, west))", "[] brace 180")
        s = State()
        go(&s, crown, .brace, 179); go(&s, crown, .unbar, 20)
        s.prepare(crown)
        told("5 12 brace 179 s aside, unbar 20 s, then prepare", rest(s, crown), "unbar 60 brace 180")
        s = State()
        go(&s, crown, .brace, 179)
        s.prepare(crown)
        told("5 12 brace 179 s under way, then prepare", rest(s, crown), "unbar 60 brace 180")
        s = State()
        go(&s, bridge, .cut, 100); go(&s, bridge, .lift, 60); go(&s, bridge, .cut, 10)
        told("5 bridge: cut 100, lift 60, cut 10 s", rest(s, bridge), "lift 60 lay 150 cut 10")
        go(&s, bridge, .lift, 61)
        told("5 then lifted", look(s, bridge) + ": " + rest(s, bridge), "lifted no work: lay 300 cut 10")
        for state in [Opening.State.blocked, .broken] {
            s = State()
            if state == .broken { _ = s.hit(east, 1); _ = s.hit(10, 1); _ = s.choke(east, true) } else { s.put(10, .open); s.put(east, .blocked) }
            told("10 East \(state == .broken ? "fallen and full of rubble, the small leaf fallen" : "walled up, the small leaf open"): a man passes by number 2, by number 10", "\(s.lets(.man, through: east)) \(s.lets(.man, through: 10)) \(s.perSecond(10, .man)), standing \(s.standing(east) ?? -1) \(s.standing(10) ?? -1), opensIn \(Draft.opens(s, east).map { "\($0)" } ?? "nil") \(Draft.opens(s, 10).map { "\($0)" } ?? "nil")", "false false 0.0, standing 2 2, opensIn nil nil")
            _ = s.choke(east, false); if state == .blocked { s.put(east, .barred) }
            told("10 and with the way clear again", "\(s.lets(.man, through: east)) \(s.lets(.man, through: 10))", "true true")
        }
        s = State()
        let off = s
        for id in Model.front.keys.sorted() { _ = s.hit(id, 1); _ = s.measure(id, 0.2); _ = s.choke(id, true); s.put(id, .barred); Draft.prepare(&s, id) }
        told("locks that are off: hit, measured, choked, put, prepared", "\(same(s, off) ? "unchanged" : "changed")", "unchanged")
        s = State()
        _ = s.hit(crown, 0.5); s.look(crown, by: true, tick: 1)
        go(&s, crown, .brace, 181); go(&s, crown, .unbar, 61); s.look(crown, by: true, tick: 2)
        let faced = s.shown(true).now[crown].strength, true_ = s.now[crown].strength
        note(String(format: "Crown at 0.5, braced, beams taken down again: strength %.2f, seen from outside %.2f", true_, faced))
    }

    static func wiped() {
        func half(_ id: Int, _ act: OpeningAct, _ done: Int, from: Opening.State) -> State {
            var s = State(innerLocks: true)
            s.put(id, from)
            _ = s.begin(act, at: id, by: enemy, hands: 10)
            _ = play(&s, done * 60, at(id, act, crew(10, [enemy])))
            _ = play(&s, 1, { _, _ in away })
            return s
        }
        for (id, from, act, done, turn, trick, back) in [
            (west, Opening.State.barred, OpeningAct.unbar, 29, OpeningAct.bar, OpeningAct.brace, OpeningAct.unbar),
            (west, .barred, .unbar, 29, .bar, .block, .unbar),
            (bridge, .open, .lift, 119, .lay, .cut, .lift),
            (bridge, .lifted, .lay, 299, .lift, .cut, .lay),
        ] {
            var fair = half(id, act, done, from: from), s = fair
            _ = fair.begin(turn, at: id, by: ours, hands: 1)
            let price = fair.now[id].left, before = look(s, id)
            let answer = word(s.begin(trick, at: id, by: ours, hands: 1))
            _ = play(&s, 1, { _, _ in away })
            _ = s.begin(back, at: id, by: enemy, hands: 10)
            told(String(format: "D \(before); one hand says \(trick) for one tick (\(answer)); \(turn) would cost %.0f s; the first go on with", price), look(s, id), before)
        }
        for (from, act, done, trick, path) in [(Opening.State.shut, OpeningAct.bar, 29, OpeningAct.open, [OpeningAct.unbar, .open]), (.shut, .open, 9, .bar, [.shut, .bar])] {
            func run(_ acts: [OpeningAct]) -> Int {
                var s = half(west, act, done, from: from), n = 0
                for a in acts { if s.begin(a, at: west, by: ours, hands: 10) == nil { n += play(&s, long, at(west, a, crew(10, [ours])), until: a)?.tick ?? 0 } }
                return Int((Float(n) * tick).rounded())
            }
            told("D \(act) is \(done) s done, \(trick) ordered straight away, as by way of \(path[0])", "\(run([trick])) s", "\(run(path)) s")
        }
        for (act, done) in [(OpeningAct.brace, 179), (.block, 419)] {
            var s = half(west, act, done, from: .barred)
            let before = look(s, west)
            _ = s.help(.unbar, at: west, person: 100)
            _ = play(&s, 1, { _, _ in away })
            _ = s.begin(act, at: west, by: ours, hands: 10)
            told("E \(before); one person touches the bar for one tick; the work goes on with", look(s, west), before)
        }
        var s = State()
        _ = s.hit(crown, 1)
        _ = s.begin(.brace, at: crown, by: ours, hands: 10)
        _ = play(&s, 179 * 60, at(crown, .brace, crew(10, [ours])))
        _ = s.choke(crown, true); _ = s.choke(crown, false)
        _ = s.begin(.brace, at: crown, by: ours, hands: 10)
        told("E rubble fills the gap for one tick at 179 s of a brace; it goes on with", look(s, crown), "broken brace 1 s left")
    }

    static func turns() {
        var runs = 0, wrong: [String] = [], worst = 0
        for p in Openings.plan { for job in p.jobs { guard let other = Model.pair[job.act], let back = p.job(other), !job.runs, !back.runs else { continue }
            for first in [0.0, 0.001, 0.2, 0.3, 0.52, 0.97] { for second in [0.0, 0.4, 1.0] { for braced in [false, true] where !braced || job.act == .unbar && Model.extra[p.id] > 0 {
                var s = State(innerLocks: true)
                for l in [11, 12, 18, 19] where l != p.id { s.put(l, .open) }
                s.put(p.id, job.from[0])
                if braced { s.prepare(p.id) }
                runs += 1
                let more = braced ? Model.extra[p.id] : 0
                let one = at(p.id, job.act, crew(10, [ours])), two = at(p.id, back.act, crew(10, [ours])), name = "\(p.name) \(job.act) \(first) back \(second)\(braced ? " with beams" : "")"
                _ = s.begin(job.act, at: p.id, by: ours, hands: 10)
                let n = Int(((Double(job.seconds) + more) * first * 60).rounded(.up)), down = braced && Double(n) > more * 60 + 2
                if play(&s, n, one) != nil { wrong.append(name + ": done early") }
                guard s.begin(back.act, at: p.id, by: ours, hands: 10) == nil else { wrong.append(name + ": refused"); continue }
                if n == 0 { s.now[p.id].asked = []; if s.now[p.id] != Opening.Now(state: job.from[0], beams: braced) { wrong.append(name + ": not called off") }; continue }
                let part = braced && !down ? more : 0, there = Double(job.seconds) + part, home = Double(back.seconds) + part, gone = Double(n) - (down ? more * 60 : 0)
                let need = home * gone / there, m = Int(need * second)
                let early = play(&s, m, two)
                if second < 1 {
                    if early != nil { wrong.append(name + ": undone early") }
                    _ = s.begin(job.act, at: p.id, by: ours, hands: 10)
                    let rest = (there * 60 - gone) + Double(m) * there / home, end = play(&s, Int(rest) + 100, one)
                    let off = end.map { abs($0.tick - Int(rest.rounded(.up))) } ?? 999
                    worst = max(worst, off)
                    if off > 12 || end?.done.act != job.act || s.now[p.id].state != job.to || s.now[p.id].beams { wrong.append(name + ": off by \(off) ticks") }
                } else {
                    let end = early ?? play(&s, 20, two)
                    if end?.done.act != back.act || s.now[p.id].state != job.from[0] || s.now[p.id].act != nil || s.now[p.id].beams != (braced && !down) { wrong.append(name + ": not undone") }
                }
            } } }
        } }
        for w in wrong.sorted().prefix(10) { holds(w, false) }
        holds("\(runs) jobs turned round once and twice at six points: each needs its share, at most \(worst) ticks off", wrong.isEmpty)
        for (id, a, b, from, done, braced) in [(west, OpeningAct.unbar, OpeningAct.bar, Opening.State.barred, 13, false), (shepherd, .unbar, .bar, .barred, 13, false), (bridge, .lift, .lay, .open, 47, false), (grille, .open, .shut, .shut, 31, false), (crown, .unbar, .bar, .barred, 29, true), (crown, .unbar, .bar, .barred, 41, true), (shepherd, .unbar, .bar, .barred, 9, true)] {
            var s = State(innerLocks: true)
            s.put(id, from)
            if braced { s.prepare(id) }
            _ = s.begin(a, at: id, by: ours, hands: 10)
            _ = play(&s, done * 60, at(id, a, crew(10, [ours])))
            let was = s.now[id].left, start = s
            for k in 0..<200_000 { _ = s.begin(k % 2 == 0 ? b : a, at: id, by: ours, hands: 10) }
            holds(String(format: "\(Openings.plan[id].name): turned round 200,000 times without work, %.4f s left, before %.4f", s.now[id].left, was), abs(s.now[id].left - was) < 0.02)
            s = start
            if id == grille { continue }
            let rate = time(s, b, id) / time(s, a, id)
            for k in 0..<20_000 { _ = s.begin(k % 2 == 0 ? b : a, at: id, by: ours, hands: 10); _ = s.step(tick * (k % 2 == 0 ? rate : 1)) { at, _ in at == id ? crew(10, [ours]) : away } }
            holds(String(format: "\(Openings.plan[id].name)\(braced ? " with beams" : ""): turned round every tick with the same share of work each way, 20,000 times, %.3f s left, before %.3f", s.now[id].left, was), abs(s.now[id].left - was) < 0.1)
        }
        var s = State(), done = 0
        for t in 0..<600 {
            _ = s.help(t % 3 == 0 ? .open : .shut, at: Openings.trapdoor, person: 77)
            done += s.step(tick) { id, _ in id == Openings.trapdoor ? crew(1, [], [77]) : away }.filter { !$0.back }.count
        }
        told("F the trapdoor never moved from shut, one person opened it a crack and shut it again for 10 s: times he is named for shutting it", "\(done)", "0")
        s = State(innerLocks: true)
        _ = s.begin(.shut, at: grille, by: ours, hands: 1)
        _ = play(&s, 60, at(grille, .shut, crew(1, [ours])))
        let end = play(&s, 600, { _, _ in away })
        told("G the man at the rope falls after 1 s of the 2 s the grille needs", end.map { String(format: "it falls %.1f s later", Float($0.tick) * tick) } ?? "it hangs, \(look(s, grille))", "it falls 1.0 s later")
        s = State(innerLocks: true)
        _ = s.begin(.shut, at: grille, by: ours, hands: 1)
        _ = play(&s, 30, at(grille, .shut, crew(1, [ours])))
        let early = word(s.begin(.open, at: grille, by: ours, hands: 10)), file = again(s)
        var copy = file
        let one = play(&s, 600, { _, _ in away })?.tick, two = play(&copy, 600, { _, _ in away })?.tick
        told("G open while it falls, then once it is down; saved in the fall", "\(early), \(word(s.begin(.open, at: grille, by: ours, hands: 10))), \(Int(s.now[grille].left)) s, saved \(one == two && same(copy, { var x = s; x.put(grille, .shut); return x }()))", "notYet, accepted, 90 s, saved true")
        s = State(innerLocks: true)
        s.put(grille, .shut)
        _ = s.begin(.open, at: grille, by: ours, hands: 10)
        _ = play(&s, 45 * 60, at(grille, .open, crew(10, [ours])))
        _ = s.begin(.shut, at: grille, by: ours, hands: 1)
        _ = play(&s, 6, at(grille, .shut, crew(1, [ours])))
        let half = play(&s, 600, { _, _ in away })
        told("G half wound up, let go, nobody at the rope: down again", "\(half.map { "\($0.done.act) back \($0.done.back)" } ?? "it hangs") \(look(s, grille))", "shut back true shut no work")
    }

    static func sight() {
        var s = State()
        _ = s.hit(crown, 0.5)
        s.look(crown, by: true, tick: 1)
        let was = s.shown(true).now[crown].strength
        _ = s.begin(.brace, at: crown, by: ours, hands: 2)
        _ = play(&s, 12_000, at(crown, .brace, crew(2, [ours])))
        s.look(crown, by: true, tick: 2)
        told("H half beaten Crown, beams set up behind it; from outside its strength was \(was) and is", "\(s.shown(true).now[crown].strength)", "0.5")
        s = State()
        s.tried(west, by: true, tick: 1)
        let bar = s.shown(true).now[west].state
        s.put(west, .shut)
        s.tried(west, by: true, tick: 2)
        told("I pushed while barred: \(bar); pushed again with the bar off", "\(s.shown(true).now[west].state)", "shut")
        for (name, order) in [("inside, then outside", [true, false]), ("outside, then inside", [false, true])] {
            s = State()
            _ = s.begin(.unbar, at: west, by: enemy, hands: 2)
            _ = play(&s, 600, at(west, .unbar, crew(2, [enemy])))
            for exact in order { s.look(west, by: true, tick: 9, exact: exact) }
            told("J raiders at work inside, friends outside look in the same tick, \(name)", look(s.shown(true), west) + ", \(s.shown(true).now[west].hands) hands", "barred unbar 20 s left, 2 hands")
        }
        s = State()
        s.put(store, .open)
        _ = s.begin(.shut, at: store, by: ours, hands: 1)
        note("our own order just given, before the next look: shown to us \(look(s.shown(false), store)), true \(look(s, store))")
        s = State(innerLocks: true)
        _ = s.hit(crown, 1)
        s.look(18, by: true, tick: 1)
        s.put(crown, .barred)
        s.put(18, .barred)
        let seen = s.shown(true).now[18].state
        s.look(18, by: true, tick: 2)
        s.tried(18, by: true, tick: 3)
        told("K inner leaf last seen \(seen), then the outer gate stands again; attackers try the inner leaf through it", "\(s.shown(true).now[18].state) at tick \(s.seen(18, by: true)!.tick)", "shut at tick 1")
        let v = State().shown(true)
        let easy = Openings.plan.filter { p in p.job(.open) != nil && !p.lock && { var x = v; return x.begin(.open, at: p.id, by: enemy, hands: 10) == nil }() }.count
        note("at dusk the attackers' own picture accepts open at \(easy) of 13 openings; in truth 1")
        s = State()
        s.look(west, by: true, tick: 1, exact: true)
        s.put(west, .shut)
        s.look(west, by: true, tick: 14_400)
        note("bar seen from inside at tick 1, gate seen from outside at tick 14400: \(s.seen(west, by: true)!.state), seen at tick \(s.seen(west, by: true)!.tick)")
    }

    static func rubble() {
        var s = State()
        _ = s.hit(east, 1); _ = s.hit(10, 1); _ = s.choke(east, true)
        told("L East fallen, its small leaf too, the whole gate full of rubble: a man passes", "\(s.lets(.man, through: east)), standing \(s.standing(east).map(String.init) ?? "nil")", "false, standing 2")
        s = State()
        _ = s.hit(crown, 1); _ = s.hit(grille, 1); _ = s.choke(grille, true)
        told("M inner locks off, Crown fallen, a stone hits the grille that is off and rubble fills it: a man passes Crown", "\(s.lets(.man, through: crown))", "true")
        s = State()
        _ = s.hit(filling, 1); _ = s.choke(filling, true)
        told("7 filling torn out, then rubble in it: brace and block at West", word({ var g = s; return g.begin(.brace, at: west, by: ours, hands: 2) }()) + ", " + word({ var g = s; return g.begin(.block, at: west, by: ours, hands: 2) }()), "noWay, noWay")
        s = State()
        _ = s.hit(crown, 1); _ = s.choke(crown, true)
        var n = 0
        while let id = s.standing(crown), n < 1_000 { _ = s.hit(id, 1); n += 1 }
        note("a gate full of rubble: a loop that hits standing until nil is still going after \(n) blows; walled up West the same")
        s = State()
        note("measure(1, -0.5): \(s.measure(crown, -0.5)), \(s.now[crown].state)")
    }

    static func beams() {
        let ten = crew(10, [ours])
        func out(_ id: Int, _ s: inout State) -> [Int] { [OpeningAct.unbar, .open].map { act in s.begin(act, at: id, by: ours, hands: 10) == nil ? play(&s, 9_000, at(id, act, ten), until: act)?.tick ?? 0 : 0 } }
        for p in Openings.plan where Model.extra[p.id] > 0 {
            var plain = State(innerLocks: true), ready = plain, braced = plain
            Draft.prepare(&ready, p.id)
            _ = braced.begin(.brace, at: p.id, by: ours, hands: 10)
            _ = play(&braced, 11_000, at(p.id, .brace, ten))
            let has = [plain, ready, braced].map { Draft.beams($0, p.id) }, want = Model.extra[p.id] == 30 ? 70 : 50
            let a = out(p.id, &plain).reduce(0, +), b = out(p.id, &ready).reduce(0, +), c = out(p.id, &braced).reduce(0, +)
            holds("12 13 \(p.name) \(p.id): barred \(a / 60) s, prepared \(b / 60) s, braced \(c / 60) s, beams \(has)", has == [false, true, true] && abs(a - 2_400) < 8 && abs(b - want * 60) < 8 && abs(c - want * 60) < 8 && braced.now[p.id].strength <= 1 && !Draft.beams(braced, p.id))
        }
        func half(_ seconds: Int) -> State {
            var s = State()
            Draft.prepare(&s, crown)
            _ = s.measure(crown, 1.5)
            _ = s.begin(.unbar, at: crown, by: ours, hands: 10)
            _ = play(&s, seconds * 60, at(crown, .unbar, ten))
            return s
        }
        var hard = ten
        hard.struck = true
        for (done, want) in [(0, "barred unbar 60 s left, beams true, 1.50"), (20, "barred unbar 40 s left, beams true, 1.50"), (31, "shut no work, beams false, 1.00")] {
            var s = half(done)
            _ = play(&s, 600 * 60, at(crown, .unbar, hard))
            told("14 \(done) s done, then the ram strikes for 10 min", look(s, crown) + String(format: ", beams \(Draft.beams(s, crown)), %.2f", s.now[crown].strength), want)
        }
        var s = half(20)
        _ = play(&s, 3_600, { _, _ in away })
        _ = s.begin(.unbar, at: crown, by: others, hands: 10)
        told("15 driven off after 20 s, others go on a minute later", look(s, crown) + ", beams \(Draft.beams(s, crown))", "barred unbar 40 s left, beams true")
        s = half(40)
        _ = play(&s, 60, { _, _ in away })
        let answer = word(s.begin(.bar, at: crown, by: others, hands: 10))
        let back = play(&s, 9_000, at(crown, .bar, ten))
        told("13 beams down and 10 of 30 s of the bar done, then bar (\(answer)) \(seconds(back))", look(s, crown) + ", beams \(Draft.beams(s, crown))", "barred no work, beams false")
        s = half(20)
        _ = play(&s, 60, { _, _ in away })
        let turned = word(s.begin(.bar, at: crown, by: others, hands: 10))
        told("5 20 of the 30 s of the beams done, then bar (\(turned))", look(s, crown) + ", beams \(Draft.beams(s, crown))", "barred bar 20 s left, beams true")
        s = half(20)
        _ = play(&s, 60, { _, _ in away })
        _ = s.begin(.bar, at: crown, by: others, hands: 10)
        let up = play(&s, 9_000, at(crown, .bar, hard))
        told("14 beams 20 s loosened, bar ordered under the ram: \(seconds(up))", look(s, crown) + ", beams \(Draft.beams(s, crown))", "barred no work, beams true")
        for (on, period) in [(1, 300), (150, 300), (290, 300)] {
            var g = half(0), t = 0
            let end = play(&g, 60_000, { id, job in id == crown && job.act == .unbar ? (t % period < on ? hard : ten) : away }, until: .unbar) { _, k in t = k }
            let want = 30.0 * Double(period) / Double(period - on) + 30
            holds(String(format: "14 the ram strikes \(on) of every \(period) ticks: unbarred \(seconds(end)), reckoned %.0f s", want), end.map { abs(Double($0.tick) / 60 - want) < 5.2 } ?? false)
        }
        s = half(29)
        _ = s.measure(crown, 1)
        _ = play(&s, 1, { _, _ in away })
        let said = word(s.begin(.brace, at: crown, by: others, hands: 1))
        _ = play(&s, 1, { _, _ in away })
        _ = s.begin(.unbar, at: crown, by: ours, hands: 10)
        told("15 beams 29 s loosened, one hand says brace for one tick (\(said)), the first come back", look(s, crown), "barred unbar 31 s left")
        s = State()
        _ = s.measure(west, 1.7); _ = s.measure(crown, 0.4)
        Draft.prepare(&s, east); _ = s.measure(east, 1.7); Draft.prepare(&s, 4); _ = s.measure(4, 5)
        told("16 measured 1.7 without beams, 1.7 and 5 with", String(format: "%.1f %.1f %.1f", s.now[west].strength, s.now[east].strength, s.now[4].strength), "1.0 1.7 2.0")
        s = State()
        Draft.prepare(&s, crown); _ = s.hit(crown, 3)
        told("12 a prepared gate that falls has no beams", "\(s.now[crown].state), beams \(Draft.beams(s, crown))", "broken, beams false")

        var faults: [String] = [], tried = 0
        var dice = Dice(x: 5)
        for p in Openings.plan { for job in p.jobs { for from in job.from { for braced in [false, true] where !braced || from == .barred && Model.extra[p.id] > 0 { for part in [0.0, 0.35, 0.8] {
            var s = State(innerLocks: true)
            s.put(p.id, from)
            if braced { Draft.prepare(&s, p.id) }
            let more = [job.act, job.act, job.runs ? job.act : Model.pair[job.act] ?? job.act]
            guard s.begin(job.act, at: p.id, by: ours, hands: 10) == nil else { continue }
            _ = play(&s, Int(Double(job.seconds) * part * 60), at(p.id, job.act, ten))
            let act = part == 0 ? job.act : dice.pick(more), says = Draft.needs(s, act, p.id)
            tried += 1
            guard let says, s.begin(act, at: p.id, by: ours, hands: 10) == nil else { faults.append("\(p.name) \(act) from \(from): needs says \(String(describing: says))"); continue }
            let took = Double(play(&s, 40_000, at(p.id, act, ten))?.tick ?? -1) / 60
            if abs(took - says) > 0.2 { faults.append(String(format: "\(p.name) \(act) from \(from), beams \(braced), \(part) done: needs says %.1f s, took %.1f s", says, took)) }
        } } } } }
        for f in faults.sorted().prefix(8) { holds("17 " + f, false) }
        holds("17 needs is what the job then takes, \(tried) jobs", faults.isEmpty)
        for locks in [false, true] { for id in [west, crown, east, 4, 3, store, bridge] { for ready in [false, true] {
            var s = State(innerLocks: locks)
            if ready { Draft.prepare(&s, id); Draft.prepare(&s, 18) }
            if id == bridge { s.put(id, .lifted) }
            if locks, ready { s.put(12, .shut) }
            let says = Draft.opens(s, id)
            var took = 0
            while s.gap(id) == nil, let k = s.standing(id, from: true) {
                let act: OpeningAct = switch s.now[k].state { case .barred: .unbar; case .lifted: .lay; default: .open }
                guard s.begin(act, at: k, by: ours, hands: 10) == nil, let end = play(&s, 40_000, at(k, act, ten)) else { took = -60; break }
                took += end.tick
            }
            told("17 \(Openings.plan[id].name), inner locks \(locks), beams \(ready): opens in", says.map { abs($0 - Double(took) / 60) < 0.3 ? "as told" : String(format: "%.0f s, took %.0f s", $0, Double(took) / 60) } ?? "nothing told, took \(took / 60) s", "as told")
        } } }
        func says(_ s: State, _ id: Int) -> String { "opensIn \(Draft.opens(s, id).map { String(format: "%.0f", $0) } ?? "nil"), a man passes \(s.lets(.man, through: id))" }
        s = State(innerLocks: true); s.put(crown, .open); s.put(18, .open); s.put(grille, .shut)
        told("17 Crown stands open, its grille is down", says(s, crown), "opensIn 90, a man passes false")
        s = State(innerLocks: true); _ = s.hit(crown, 1)
        told("17 Crown fallen, its inner leaf barred", says(s, crown), "opensIn 40, a man passes false")
        s = State(); _ = s.hit(filling, 1)
        told("17 West barred, the filling torn out", says(s, west), "opensIn 0, a man passes true")
        s = State(); s.put(10, .open)
        told("17 East barred, its small leaf open", says(s, east), "opensIn 0, a man passes true")
        s = State(innerLocks: true); s.put(18, .blocked)
        told("17 Crown barred, its inner leaf walled up", says(s, crown), "opensIn nil, a man passes false")
        s = State(); s.put(bridge, .lifted)
        told("17 the bridge lifted, lay takes 300 s", says(s, bridge), "opensIn 300, a man passes false")
        s = State()
        Draft.prepare(&s, crown)
        told("12 17 prepared before the night, what its own side is shown", "\(says(s.shown(false), crown)), beams \(Draft.beams(s.shown(false), crown))", "opensIn 70, a man passes false, beams true")
        s.survey(tick: 0)
        note("the same after survey: \(says(s.shown(false), crown)), beams \(Draft.beams(s.shown(false), crown))")
        s = State()
        for id in Openings.plan.indices { Draft.prepare(&s, id) }
        note("attackers at dusk, every gate barred with beams, are told opensIn: " + (0..<11).map { Draft.opens(s.shown(true), $0).map { String(format: "%.0f", $0) } ?? "nil" }.joined(separator: " ") + "; true: " + (0..<11).map { Draft.opens(s, $0).map { String(format: "%.0f", $0) } ?? "nil" }.joined(separator: " "))
        var idle: [String: Int] = [:], missing: [String] = []
        for locks in [false, true] { for torn in [false, true] { for strength: Float in [1, 4.0 / 3] { for p in Openings.plan { for state in [Opening.State.open, .shut, .barred, .blocked, .broken, .lifted, .gone] { for act in OpeningAct.allCases {
            var s = State(innerLocks: locks)
            if torn { _ = s.hit(filling, 1) }
            if p.id == filling, torn { continue }
            s.put(p.id, state)
            if strength > 1 { guard state == .barred, Model.extra[p.id] > 0 else { continue }; Draft.prepare(&s, p.id); _ = s.measure(p.id, strength) }
            let time = Draft.needs(s, act, p.id), answer = s.begin(act, at: p.id, by: ours, hands: 10)
            if time != nil, let answer { idle["\(act) \(answer.rawValue)", default: 0] += 1 }
            if time == nil, answer == nil { missing.append("\(p.name) \(act) from \(state)") }
        } } } } } }
        told("17 orders taken for which needs gives nothing", "\(missing.count)", "0")
        told("17 orders refused for which needs gives a time", idle.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "), "")
        s = State()
        for id in Openings.plan.indices { Draft.prepare(&s, id) }
        for id in 0..<11 { s.look(id, by: true, tick: 1) }
        let before = (0..<11).filter { s.seen($0, by: true)!.sure }.count
        for id in 0..<11 { s.tried(id, by: true, tick: 2) }
        told("11 gates the attackers are sure of: looked at, then pushed", "\(before), \((0..<11).filter { s.seen($0, by: true)!.sure }.count)", "0, 11")
        for id in [west, crown, east, shepherd, 8] {
            var views: [String] = []
            for kind in 0..<4 {
                var s = State()
                if kind == 0 { s.put(id, .shut) } else if kind == 2 { Draft.prepare(&s, id) } else if kind == 3 { _ = s.begin(.brace, at: id, by: ours, hands: 10); _ = play(&s, 11_000, at(id, .brace, ten)) }
                s.look(id, by: true, tick: 20_000)
                let v = s.shown(true)
                views.append("\(OpeningAct.allCases.map { Draft.needs(v, $0, id).map { "\($0)" } ?? "-" }) \(Draft.opens(v, id).map { "\($0)" } ?? "-") \(v.now[id])")
            }
            holds("17 \(Openings.plan[id].name): shut, barred, prepared and braced look the same to the attackers, needs and opensIn too" + (Set(views).count == 1 ? "" : " | \(Set(views).sorted())"), Set(views).count == 1)
        }
        for id in [crown, shepherd] {
            var views: [String] = []
            for ready in [false, true] {
                var s = State()
                if ready { Draft.prepare(&s, id) }
                s.tried(id, by: true, tick: 5)
                let v = s.shown(true)
                views.append("\(Draft.needs(v, .unbar, id).map { "\($0)" } ?? "-") \(Draft.opens(v, id).map { "\($0)" } ?? "-") \(v.now[id])")
            }
            holds("17 \(Openings.plan[id].name): pushed from outside, beams are not felt" + (views[0] == views[1] ? "" : " | \(views)"), views[0] == views[1])
        }
    }

    static func passing() {
        var runs = 0, ticks = 0, wrong: [String] = [], worst = 0
        var dice = Dice(x: 77)
        for p in Openings.plan { for job in p.jobs { for from in job.from { for pattern in 0..<4 { for turned in [false, true] {
            guard !turned || Model.pair[job.act] != nil && p.kind != .grille else { continue }
            var s = State(innerLocks: true)
            for l in [11, 12, 18, 19] { s.put(l, .open) }
            s.put(p.id, from)
            guard s.begin(job.act, at: p.id, by: ours, hands: 10) == nil else { wrong.append("\(p.name) \(job.act) from \(from) refused"); continue }
            runs += 1
            if turned {
                let other = Model.pair[job.act]!
                _ = play(&s, Int(job.seconds * 30), at(p.id, job.act, crew(10, [ours], inWay: true)))
                _ = s.begin(other, at: p.id, by: ours, hands: 10)
                _ = play(&s, Int(p.job(other)!.seconds * 12), at(p.id, other, crew(10, [ours], inWay: true)))
                _ = s.begin(job.act, at: p.id, by: ours, hands: 10)
                if s.now[p.id].state != from { wrong.append("\(p.name) \(job.act): turned round, state \(s.now[p.id].state)") }
            }
            let need = Int((s.now[p.id].left * 60).rounded(.up)), closes = Model.free(from) && !Model.free(job.to) && !job.falls
            var ended: Int?
            for t in 1...(need + 2_000) {
                let there = switch pattern { case 0: false; case 1: true; case 2: dice.one(in: 2); default: t % 330 < 300 }
                let before = s.now[p.id].state, open = s.lets(.man, through: p.id)
                let done = s.step(tick) { at, _ in at == p.id ? crew(job.least, [ours], inWay: there) : away }
                ticks += 1
                if done.isEmpty {
                    if s.now[p.id].state != before || s.lets(.man, through: p.id) != open { wrong.append("\(p.name) \(job.act): changed without an end") }
                    continue
                }
                ended = t
                if closes, there { wrong.append("\(p.name) \(job.act): closed on somebody") }
                if s.now[p.id].state != job.to || s.now[p.id].lets != s.lets(.man, through: p.id) { wrong.append("\(p.name) \(job.act): ended \(s.now[p.id].state)") }
                break
            }
            if closes, pattern == 1 { if ended != nil { wrong.append("\(p.name) \(job.act): closed on people who never left") } }
            else if let ended { if !closes || pattern == 0 { worst = max(worst, abs(ended - need)); if abs(ended - need) > 12 { wrong.append("\(p.name) \(job.act): \(ended) ticks, table \(need)") } } }
            else { wrong.append("\(p.name) \(job.act) pattern \(pattern): never ended") }
        } } } } }
        for w in Set(wrong).sorted().prefix(12) { holds(w, false) }
        holds("\(runs) jobs, straight and turned round twice, with nobody, always somebody, half the time and a stream in the way, \(ticks) ticks: none closed on anybody, none early, at most \(worst) ticks off", wrong.isEmpty)
        let odd: [Float] = [0, -0.0, -1, -.greatestFiniteMagnitude, .nan, .infinity, -.infinity, .signalingNaN], states: [Opening.State] = [.open, .shut, .barred, .blocked, .broken, .lifted, .gone]
        var calls = 0, faults = 0
        for state in states { for p in Openings.plan {
            var s = State(innerLocks: true)
            s.put(p.id, state)
            let was = s
            for a in odd { calls += 1; if s.hit(p.id, a) || !same(s, was) { faults += 1 } }
            for a in [Float.nan, .infinity, -.infinity] { calls += 1; if s.measure(p.id, a) || !same(s, was) { faults += 1 } }
            for id in [-1, Openings.plan.count, 99, .max, .min] {
                calls += 1
                if s.hit(id, 1) || s.measure(id, 0) || s.choke(id, true) || s.choke(id, false) || s.begin(.open, at: id, by: 0, hands: 3) != .noWay || s.begin(.open, at: id, by: 0, hands: 0) != .tooFew || s.help(.bar, at: id, person: 1) != .noWay || s.lets(.man, through: id) || s.standing(id) != nil || s.seen(id, by: true) != nil { faults += 1 }
                s.leave(id, person: 1); s.leave(id, company: 1); s.put(id, .gone); s.look(id, by: true, tick: 1); s.tried(id, by: true, tick: 1)
                if !same(s, was) { faults += 1 }
            }
            if s.begin(.open, at: p.id, by: 1, hands: -5) != .tooFew || !same(s, was) { faults += 1 }
        } }
        holds("\(calls) odd blows, measures, hands and wrong numbers change nothing", faults == 0)
    }

    static func saves(_ sides: [Bool]) {
        var jobs = 0, cuts = 0, ticks = 0, drops = 0, filled = 0, swapped = 0, wrong: [String] = []
        for locks in sides { for p in Openings.plan where locks || !p.lock { for job in p.jobs { for from in job.from { for mode in 0..<4 {
            let turned = mode > 0, rival: Opening.Job? = p.jobs.first { o in o.act != job.act && o.from.contains(from) && (mode == 0 || o.act != Model.pair[job.act]) }
            let back: OpeningAct? = mode < 2 ? Model.pair[job.act] : p.jobs.first { o in o.act != job.act && o.from.contains(from) && (Model.pair[o.act] == nil) == (mode == 2) }?.act
            guard !turned || back != nil && p.kind != .grille else { continue }
            let foe = rival?.act == back ? nil : rival
            var start = State(innerLocks: locks)
            if from == .broken { _ = start.hit(p.id, 1) } else { start.put(p.id, from); _ = start.hit(p.id, 0.137) }
            start.look(p.id, by: true, tick: 3, exact: jobs % 2 == 0); start.look((p.id + 7) % Openings.plan.count, by: false, tick: 5, exact: false)
            start.now[p.id].holder = [true, false, nil][jobs % 3]
            if from == .barred, jobs % 2 == 0 { Draft.prepare(&start, p.id) }
            _ = start.begin(job.act, at: p.id, by: ours, hands: 3); _ = start.help(job.act, at: p.id, person: 4_000_000_000)
            let one = Int(job.seconds * 60 * 0.45), two = one + Int((back.flatMap { p.job($0) }?.seconds ?? 0) * 60 * 0.2)
            func here(_ t: Int) -> Hands {
                let n = max(job.least, back.flatMap { p.job($0) }?.least ?? 0)
                let a = Around(hands: t % 7 == 0 ? n - 1 : n + t % 3, companies: t % 5 == 0 ? [ours] : [ours, others], people: t % 3 == 0 ? [] : [7, 4_000_000_000], pace: [1, 1.3, 0.7][t / 50 % 3], inWay: t / 40 % 2 == 0, held: t % 11 != 0, struck: t / 90 % 5 == 0)
                return { at, k in at != p.id ? away : k.act != foe?.act ? a : t % 35 == 14 ? crew(foe!.least + 1, [23], [5]) : away }
            }
            func also(_ s: inout State, _ t: Int) {
                let now = turned && t >= one && t < two ? back! : job.act
                if let foe, t % 2 == 0 { _ = s.begin(foe.act, at: p.id, by: 23, hands: foe.least + 1) }
                if foe != nil { _ = s.begin(now, at: p.id, by: ours, hands: 3) }
                if let foe, t % 35 > 12, t % 35 < 17 { _ = s.help(foe.act, at: p.id, person: 5) }
                if t % 997 == 500 { _ = s.hit(p.id, 0.0031) }
                if t % 211 == 0 { _ = s.help(turned && t >= one && t < two ? back! : job.act, at: p.id, person: UInt32(t)) }
                if t % 313 == 0 { s.leave(p.id, person: 7); s.leave(p.id, company: others) }
                if t % 501 == 7 { s.look(p.id, by: t % 2 == 0, tick: t, exact: t % 3 == 0); s.tried(p.id, by: true, tick: t) }
                if turned, t == one || t == two {
                    for c in s.now[p.id].companies { s.leave(p.id, company: c) }
                    for q in s.now[p.id].people { s.leave(p.id, person: q) }
                    if s.begin(t == one ? back! : job.act, at: p.id, by: others, hands: 2) != nil { wrong.append("\(p.name) \(job.act): not turned at \(t)") }
                }
            }
            var a = start, end = 0, down = -1
            while end < 100_000 { also(&a, end); end += 1; let up = a.now[p.id].beams; defer { if up, !a.now[p.id].beams, down < 0 { down = end } }; if !a.step(tick, here(end - 1)).isEmpty, !turned || end > two { break } }
            if end == 100_000 { wrong.append("\(p.name) \(job.act) from \(from) never ended"); continue }
            jobs += 1
            if down > 0 { drops += 1 }
            let points = Set([0, 1, one, one + 1, (one + two) / 2, two, two + 1, down - 1, down, down + 1, end / 2, end / 70 * 35 + 14, end / 70 * 35 + 15, end - 1, end, end + 3].filter { $0 >= 0 && ([down - 1, down, down + 1].contains($0) || $0 != one && $0 != one + 1 && $0 != two && $0 != two + 1 && $0 != (one + two) / 2 || turned) })
            var main = start, copies: [State] = []
            for t in 0..<(end + 60) {
                let late = t % 2 == 0 && foe != nil
                if late { also(&main, t); for i in copies.indices { also(&copies[i], t) } }
                if points.contains(t) {
                    cuts += 1
                    if !main.now[p.id].asked.isEmpty { filled += 1 }
                    copies.append(again(main))
                    for side in [Bool?.none, true, false] {
                        var x = main.shown(side), y = again(x)
                        if !same(x, y) || save(x) != save(y) { wrong.append("\(p.name) \(job.act) \(t): shown \(String(describing: side)) changes when saved") }
                        for k in 0..<40 { if x.step(tick, here(t + k)) != y.step(tick, here(t + k)) { wrong.append("\(p.name) \(job.act): shown and saved ends otherwise") } }
                        if !same(x, y) { wrong.append("\(p.name) \(job.act): shown and saved goes on otherwise") }
                    }
                }
                if !late { also(&main, t); for i in copies.indices { also(&copies[i], t) } }
                let was = main.now[p.id].act
                let d = main.step(tick, here(t))
                ticks += 1
                if d.isEmpty, was != main.now[p.id].act { swapped += 1 }
                for i in copies.indices {
                    if copies[i].step(tick, here(t)) != d { wrong.append("\(p.name) \(job.act): end differs, copy \(i)") }
                }
                if t % 64 == 0 || t >= end - 2 { for c in copies where !same(c, main) { wrong.append("\(p.name) \(job.act) tick \(t): copy differs") } }
            }
            if !copies.allSatisfy({ save($0) == save(main) }) { wrong.append("\(p.name) \(job.act): files differ at the end") }
        } } } } }
        for w in Set(wrong).sorted().prefix(12) { holds(w, false) }
        holds("\(jobs) jobs, straight, turned round twice, put aside for another job and sent the other way, inner locks \(sides), saved at \(cuts) moments (\(drops) jobs also cut as their beams came down, \(filled) cuts between the orders and the step with others in asked), handed over \(swapped) times by the step, and gone on for \(ticks) ticks: the same to the last bit, shown states too", wrong.isEmpty)
    }

    struct Captain { var id = 0; var act = OpeningAct.open; var company: Int?; var person: UInt32 = 0; var hands = 1; var there = true; var works = true; var until = 0 }

    static func fork(_ s: State, _ dice: inout Dice, _ t: Int, _ out: inout Tally) {
        var a = s, b = s
        let shut = Openings.plan.indices.filter { [.shut, .barred].contains(s.now[$0].state) && s.now[$0].strength > 0 }
        let kind = dice.pick(["bar", "wall", "work", "asked", "holder", "scratch", "stronger", "beams", "beams and tried", "kept", "position", "behind", "behind and tried"])
        guard let id = shut.isEmpty ? nil : dice.pick(shut) else { return }
        var changed = [id]
        switch kind {
        case "bar":
            let keep = b.now[id].strength
            b.put(id, b.now[id].state == .barred ? .shut : .barred); b.now[id].strength = keep
        case "wall":
            let keep = b.now[id].strength
            b.put(id, .blocked); b.now[id].strength = keep
        case "work":
            b.leave(id, company: 0)
            for c in b.now[id].companies { b.leave(id, company: c) }
            for q in b.now[id].people { b.leave(id, person: q) }
            for job in Openings.plan[id].jobs where b.begin(job.act, at: id, by: 23, hands: 4) == nil { break }
            guard b.now[id] != a.now[id] else { return }
        case "asked": b.now[id].asked = [.unbar, .brace]
        case "holder": b.now[id].holder = a.now[id].holder == nil ? true : nil
        case "scratch":
            b.now[id].strength = 0.1 + 1.2 * Float(dice.roll(100)) / 100
            b.now[id].face = b.now[id].face < 0.6 ? 0.55 * Float(dice.roll(100)) / 100 : 0.62 + 0.38 * Float(dice.roll(100)) / 100
        case "kept": b.now[id].kept = [Opening.Rest(act: .brace, left: 5), Opening.Rest(act: .block, left: 7)]
        case "position": (b.now[id].toward, b.now[id].moved) = (b.now[id].state == .barred ? .unbar : dice.pick([.open, .bar]), 0.7)
        case "stronger": b.now[id].strength += 1.0 / 3
        case "beams":
            let keep = b.now[id].strength
            guard Model.extra[id] > 0, !b.now[id].beams else { return }
            b.put(id, .barred); b.now[id].strength = keep; b.now[id].beams = true
        case "beams and tried":
            guard Model.extra[id] > 0, a.now[id].state == .barred else { return }
            b.now[id].beams.toggle(); b.now[id].strength = min(1, b.now[id].strength); a.now[id].strength = b.now[id].strength
        default:
            let hidden = Model.front.filter { !s.now[$0.value].lets }.keys.sorted()
            guard !hidden.isEmpty else { return }
            let k = dice.pick(hidden)
            changed = [k]
            b.put(k, dice.pick([.open, .shut, .barred, .broken])); if b.now[k].strength > 0 { b.now[k].strength = 0.3 }
        }
        out.forks[kind, default: 0] += 1
        for id in Array(Openings.plan.indices) + (0..<10).map({ _ in dice.roll(Openings.plan.count) }) {
            a.look(id, by: true, tick: t); b.look(id, by: true, tick: t)
            if dice.one(in: 4), kind.hasSuffix("tried") || !changed.contains(id) { a.tried(id, by: true, tick: t); b.tried(id, by: true, tick: t) }
        }
        var x = a.shown(true), y = b.shown(true)
        var leak = x != y
        for id in Openings.plan.indices { if Draft.opens(x, id) != Draft.opens(y, id) || OpeningAct.allCases.contains(where: { Draft.needs(x, $0, id) != Draft.needs(y, $0, id) }) { leak = true } }
        for id in Openings.plan.indices { for act in OpeningAct.allCases where x.begin(act, at: id, by: 3, hands: 4) != y.begin(act, at: id, by: 3, hands: 4) { leak = true } }
        if leak {
            out.leaks[kind, default: 0] += 1
            if out.leak[kind] == nil { let k = changed[0]; out.leak[kind] = "\(k) \(Openings.plan[k].name) \(a.now[k].state) \(a.now[k].strength) / \(b.now[k].state) \(b.now[k].strength): shown \(a.shown(true).now[k].state) \(a.shown(true).now[k].strength) / \(b.shown(true).now[k].state) \(b.shown(true).now[k].strength)" }
        }
    }

    static func night(_ seed: UInt64, _ length: Int, only: Int? = nil) -> Tally {
        var dice = Dice(x: seed &* 7_919), out = Tally()
        let locks = seed % 2 == 0, n = Model.count
        var s = State(innerLocks: locks), twin = s, m = Model(locks), captains = Array(repeating: Captain(), count: only == nil ? 12 : 3)
        for id in 0..<n where Model.extra[id] > 0 && (locks || Model.front[id] == nil) && dice.one(in: 3) { Draft.prepare(&s, id); Draft.prepare(&twin, id); m.prepare(id) }
        var struck = Array(repeating: false, count: n), pace = Array(repeating: Float(1), count: n), way = Array(repeating: false, count: n), held = Array(repeating: true, count: n)
        let common = only.map { [$0] } ?? [0, 0, 0, 1, 1, 2, 3, 10, 11, 11, 13, 13, 15, 18] + Array(0..<n), calm = only == nil ? 1 : 12
        out.nights = 1
        func part(_ t: Int, _ what: String) { out.parted = 1; if out.firsts.isEmpty { out.firsts.append((seed, t, what)) } }
        for t in 0..<length {
            out.steps += 1
            for id in 0..<n {
                if dice.one(in: 25) { way[id] = dice.one(in: 3) }
                if dice.one(in: 30) { struck[id] = dice.one(in: 3) }
                if dice.one(in: 40) { held[id] = !dice.one(in: 3) }
                if dice.one(in: 60) { pace[id] = dice.pick([1, 1, 1, 2, 0.5, 0.25, 0, -1, .nan]) }
            }
            for c in captains.indices {
                if captains[c].until <= t {
                    let id = dice.pick(common), rules = Model.rules[id]
                    var act = rules.isEmpty || dice.one(in: 12) ? dice.pick(OpeningAct.allCases) : dice.pick(rules).act
                    if let run = s.now[id].act, let other = Model.pair[run], dice.one(in: 2) { act = other }
                    captains[c] = Captain(id: id, act: act, company: dice.one(in: 3) ? nil : dice.roll(24), person: UInt32(dice.roll(30)), hands: dice.pick([1, 2, 3, 8, 10, 25]), there: !dice.one(in: 5), works: !dice.one(in: 6), until: t + dice.pick([1, 5, 30, 100, 300]))
                    if captains[c].company == nil { captains[c].hands = 1 }
                } else if dice.one(in: 50) { captains[c].there.toggle() }
            }
            let turn = dice.roll(captains.count), started = s.now
            var said = Array(repeating: [OpeningAct](), count: n), touched = Set<Int>()
            for k in captains.indices where !dice.one(in: 6) {
                let c = captains[(k + turn) % captains.count]
                guard c.there || c.company != nil else { continue }
                let first = dice.one(in: 12) ? s.now[c.id].act : nil
                for act in [first, c.act].compactMap({ $0 }) {
                func ask(_ s: inout State) -> Reason? {
                    if let company = c.company { return s.begin(act, at: c.id, by: company, hands: c.there ? c.hands : 0) }
                    return s.help(act, at: c.id, person: c.person)
                }
                let before = s.now[c.id], share = m.pieces[c.id].share, got = ask(&s), mine = m.order(act, c.id, company: c.company, person: c.person, hands: c.there ? c.hands : 0)
                if ask(&twin) != got { out.saveFaults += 1 }
                if got == nil || got == .notYet { said[c.id].append(act) }
                if got == nil, let was = before.act, Model.pair[was] == act { out.turned += 1 }
                if let got { out.no[got.rawValue, default: 0] += 1 } else { out.yes[act.rawValue, default: 0] += 1 }
                if got != mine, share < 2e-5, got != .notYet, mine != .notYet { m.adopt(s, c.id); continue }
                if got != mine { part(t, "\(act) at \(c.id) by \(c.company.map { "company \($0)" } ?? "person \(c.person)"): \(word(got)), model \(word(mine)); before \(before)"); return out }
                m.follow(s)
                }
            }
            if let what = m.differs(s, movers: false) { part(t, "after orders, " + what); return out }
            if dice.one(in: 15) {
                let c = dice.pick(captains)
                if let company = c.company { s.leave(c.id, company: company); twin.leave(c.id, company: company); m.leave(c.id, company: company) } else { s.leave(c.id, person: c.person); twin.leave(c.id, person: c.person); m.leave(c.id, person: c.person) }
            }
            if dice.one(in: 25 * calm) {
                let id = dice.pick(common), units = dice.pick([1, 3, 20, 101, 300, 700, 5_000]), amount = Float(units) / 2_048
                let a = s.hit(id, amount), b = m.hit(id, Double(units) / 2_048)
                _ = twin.hit(id, amount)
                if a { out.broken += 1; touched.formUnion([id, 0]) }
                if a != b { part(t, "blow \(amount) at \(id): \(a), model \(b)"); return out }
            }
            if dice.one(in: 40 * calm) {
                let id = dice.pick(common), value = Float(dice.pick([0, 0, 1, 20, 37, 39, 64, 90, 128, 300, -5])) / 64
                let a = s.measure(id, value), b = m.measure(id, Double(value))
                _ = twin.measure(id, value)
                if a { touched.formUnion([id, 0]) }
                if a != b { part(t, "measure \(value) at \(id): \(a), model \(b)"); return out }
            }
            if dice.one(in: 20) {
                let broken = (0..<n).filter { [.broken, .blocked].contains(s.now[$0].state) }, id = broken.isEmpty ? dice.roll(n) : dice.pick(broken), full = dice.one(in: 2)
                let a = s.choke(id, full), b = m.choke(id, full)
                _ = twin.choke(id, full)
                if a { out.chokes += 1; touched.formUnion([id, 0]) }
                if a != b { part(t, "choke \(full) at \(id): \(a), model \(b)"); return out }
            }
            if dice.one(in: 400 * calm) { let id = only ?? dice.roll(n), to = dice.pick([Opening.State.open, .shut, .barred, .blocked, .broken, .lifted, .gone]); s.put(id, to); twin.put(id, to); m.put(id, to); touched.formUnion([id, 0]) }
            if dice.one(in: only == nil ? 500 : 200) { for id in 0..<n where [.broken, .gone, .blocked].contains(m.pieces[id].state) { let to = Model.dusk(id, locks); s.put(id, to); twin.put(id, to); m.put(id, to); touched.formUnion([id, 0]) } }
            if dice.one(in: 150 * calm) { let id = only ?? dice.roll(n); if locks || Model.front[id] == nil { s.prepare(id); twin.prepare(id); m.prepare(id); touched.insert(id) } }
            if dice.one(in: 200) { let id = dice.roll(n), h = dice.pick([Bool?.none, true, false]); s.now[id].holder = h; twin.now[id].holder = h; m.pieces[id].holder = h }
            if dice.one(in: 3) {
                let id = dice.roll(n), side = dice.roll(2)
                if dice.one(in: 4) { s.tried(id, by: side == 0, tick: t); twin.tried(id, by: side == 0, tick: t); m.tried(id, side, t) } else {
                    let exact = dice.pick([Bool?.none, true, false])
                    s.look(id, by: side == 0, tick: t, exact: exact); twin.look(id, by: side == 0, tick: t, exact: exact); m.look(id, side, t, exact ?? (side == 1))
                }
                if let what = m.differsShown(s, side) { part(t, "shown to \(side == 0 ? "attacker" : "defender"): " + what); return out }
            }
            for state in t % 4 == 0 ? [s, s.shown(true), s.shown(false)] : [] {
                var x = state
                let id = dice.pick(common), act = dice.pick(OpeningAct.allCases), time = state.needs(act, at: id), said = x.begin(act, at: id, by: 23, hands: 10)
                out.asked += 1
                if (time == nil) != (said == .noWay || said == .alreadyDone) { out.unlike += 1; if out.example.isEmpty { out.example = "\(act) at \(id): needs \(String(describing: time)), begin \(word(said)), \(state.now[id])" } }
            }
            func here(_ id: Int, _ act: OpeningAct) -> Around {
                var a = Around(pace: pace[id], inWay: way[id], held: held[id])
                a.struck = struck[id]
                for c in captains where c.id == id && c.act == act && c.there && c.works {
                    if let company = c.company { if !a.companies.contains(company) { a.companies.append(company); a.hands += c.hands } } else if !a.people.contains(c.person) { a.people.append(c.person); a.hands += 1 }
                }
                return a
            }
            let dt = dice.pick([Float(0.25), 0.5, 1, 1, 2]), was = m.states, up = m.pieces.map(\.beams)
            func able(_ id: Int, _ act: OpeningAct) -> Bool { Openings.plan[id].job(act).map { here(id, act).does($0) } ?? false }
            let ready = s
            out.noted += s.now.reduce(0) { $0 + $1.asked.count }
            let done = s.step(dt) { here($0, $1.act) }, mine = m.step(Double(dt), { here($0, $1) }, s, done)
            if twin.step(dt, { here($0, $1.act) }) != done { out.saveFaults += 1 }
            for id in 0..<n where !touched.contains(id) {
                let end = done.contains { $0.id == id }, now = s.now[id], old = started[id]
                if !end, now.act != ready.now[id].act { out.moved += 1 }
                let falls = now.begun && now.act.flatMap { Openings.plan[id].job($0) }?.runs == true
                if !end, !falls, !(now.act.map { able(id, $0) } ?? false), let act = said[id].first(where: { able(id, $0) && (ready.needs($0, at: id) ?? 0) > 0 }) {
                    out.dead += 1
                    if out.deadly.isEmpty { out.deadly = "night \(seed), step \(t), \(id): \(act) had enough hands; before the step \(ready.now[id].act.map(\.rawValue) ?? "none"), asked \(ready.now[id].asked.map(\.rawValue)), after it \(now.act.map(\.rawValue) ?? "none")" }
                }
                if let act = old.act, !old.idle, old.hands > 0, !end, now.act != act, able(id, act), old.companies.count + old.people.count > 1 {
                    out.taken += 1
                    if out.grabbed.isEmpty { out.grabbed = "night \(seed), step \(t), \(id): \(act) of \(old.companies) \(old.people), then \(now.act.map(\.rawValue) ?? "none")" }
                }
            }
            for d in done { out.ends[d.act.rawValue, default: 0] += 1 }
            for id in 0..<n where up[id] { if !m.pieces[id].beams { out.loosened += 1 } else if m.pieces[id].run?.act == .unbar, struck[id], m.pieces[id].hands > 1 { out.stopped += 1 } }
            if done != mine { part(t, "ends \(done), model \(mine)"); return out }
            if let what = m.differs(s, movers: was != m.states || t % 100 == 0) { part(t, what); return out }
            m.follow(s)
            out.late = m.grey
            if s.now.contains(where: { !$0.kept.isEmpty }) { out.aside += 1 }
            if !s.now.allSatisfy({ $0.strength.isFinite && $0.strength >= 0 && $0.strength <= ($0.beams ? 2 : 1) && $0.face >= 0 && $0.face <= 1 && $0.moved >= 0 && $0.moved <= 1 && $0.kept.allSatisfy { $0.left >= 0 && $0.left < 420 } && $0.left.isFinite && $0.left >= 0 && $0.hands >= 0 && ($0.act != nil || $0.left == 0 && $0.companies.isEmpty && $0.people.isEmpty && $0.hands == 0) && ($0.hands > 0 || $0.companies.isEmpty && $0.people.isEmpty) }) { out.unsound += 1 }
            if t % 25 == 0 { fork(s, &dice, t, &out) }
            if dice.one(in: 700) { s = again(s); out.loads += 1; if !same(s, twin) { out.saveFaults += 1 } }
        }
        if !same(s, twin) || save(s) != save(twin) { out.saveFaults += 1 }
        return out
    }

    struct UncheckedBox: @unchecked Sendable { let box: UnsafeMutableBufferPointer<Tally> }

    static func nights() {
        let count = 100, length = 7_000, small = [0, 1, 11, 3, 18, 13, 2, 16], each = 25, brief = 2_500
        var parts = Array(repeating: Tally(), count: workers * 2)
        parts.withUnsafeMutableBufferPointer { box in
            let p = UncheckedBox(box: box)
            DispatchQueue.concurrentPerform(iterations: workers) { w in
                var sum = Tally()
                for k in stride(from: w, to: count, by: workers) { sum.add(night(UInt64(k + 1), length)) }
                p.box[w] = sum
                var near = Tally()
                for k in stride(from: w, to: small.count * each, by: workers) { near.add(night(UInt64(5_000 + k), brief, only: small[k % small.count])) }
                p.box[workers + w] = near
            }
        }
        let near = parts[workers...].reduce(into: Tally()) { $0.add($1) }, all = parts.reduce(into: Tally()) { $0.add($1) }
        func list(_ d: [String: Int]) -> String { d.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") }
        for f in all.firsts.sorted(by: { $0.seed < $1.seed }).prefix(10) { print("     night \(f.seed), step \(f.step): \(f.what)") }
        holds("\(all.nights) wild nights, \(all.steps) steps against my own model of the rules, \(near.nights) of them three captains at one opening, compared after orders, looks and steps: \(all.parted) part ways", all.parted == 0)
        holds("saved and loaded \(all.loads) times beside a twin that never was: \(all.saveFaults) differences", all.saveFaults == 0)
        holds("needs is nil exactly when begin says noWay or alreadyDone, \(all.asked) questions, true and shown: \(all.unlike) unlike\(all.example.isEmpty ? "" : "; " + all.example)", all.unlike == 0)
        holds("3 an opening left idle although a job that was asked for had enough hands: \(all.dead) times\(all.deadly.isEmpty ? "" : "; " + all.deadly)", all.dead == 0)
        holds("3 work of more than one name taken away although enough hands wanted it: \(all.taken) times\(all.grabbed.isEmpty ? "" : "; " + all.grabbed)", all.taken == 0)
        print("     jobs waiting in asked at a step \(all.noted), handed over by the step \(all.moved)")
        print("     steps with a job put aside \(all.aside), last digits taken from the table \(all.late)")
        holds("numbers and names sound after every step: \(all.unsound) faults", all.unsound == 0)
        print("     accepted", list(all.yes), "| turned round \(all.turned), rubble \(all.chokes), beams taken down \(all.loosened), steps stopped by the ram \(all.stopped)")
        print("     refused", list(all.no))
        print("     finished", list(all.ends), "| broken \(all.broken)")
        for (kind, n) in all.forks.sorted(by: { $0.key < $1.key }) {
            let k = all.leaks[kind] ?? 0
            holds("two nights that differ in one unseen thing, \(kind): \(k) of \(n) pairs show it to the attackers" + (all.leak[kind].map { "; " + $0 } ?? ""), k == 0)
        }
    }

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let start = Date(), want = Set(CommandLine.arguments.dropFirst()).subtracting(["strict"]), parts: [(String, () -> Void)] = [
            ("orders", orders), ("scenes", { first(); shutOut(); resting(); wiped(); turns(); sight(); rubble(); beams() }), ("passing", passing), ("saves", { saves([false]) }), ("saves-locks", { saves([true]) }), ("nights", nights),
        ]
        for (name, part) in parts where want.isEmpty || want.contains(name) {
            part()
            print(String(format: "     \(name) %.1f s", Date().timeIntervalSince(start)))
        }
        print(bad == 0 ? "ABUSE PASS" : "ABUSE FOUND \(bad)")
        exit(bad == 0 ? 0 : 1)
    }
}
