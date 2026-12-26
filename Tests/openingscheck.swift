import Foundation

@main struct OpeningsCheck {
    typealias State = Openings.State
    static var bad = 0
    static let tick: Float = 1.0 / 60
    static let crown = 1, pass = 4, decks = [Openings.crownDeck, Openings.eastDeck], trial = Openings.built.count == Openings.later.count

    static func holds(_ name: String, _ ok: Bool) { if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", name) }
    static func near(_ name: String, _ got: Float, _ low: Float, _ high: Float) {
        holds(name + String(format: "  %.3f in %.3f...%.3f", got, low, high), got >= low && got <= high)
    }
    static func simd(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { let d = a - b; return max(abs(d.x), max(abs(d.y), abs(d.z))) }
    static func json(_ path: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
    }
    static func number(_ any: Any?) -> Float { (any as? NSNumber)?.floatValue ?? .nan }

    static func run(_ s: inout State, _ seconds: Float, _ around: (Int, Opening.Job) -> Opening.Around) -> Float? {
        var t = 0
        while Float(t) * tick < seconds { t += 1; if !s.step(tick, around).isEmpty { return Float(t) * tick } }
        return nil
    }
    static func work(_ act: OpeningAct, _ id: Int, in s: inout State, _ here: Opening.Around, within seconds: Float = 1000) -> Float? {
        s.begin(act, at: id, by: 0, hands: max(1, here.hands)) == nil ? run(&s, seconds) { at, _ in at == id ? here : .init() } : nil
    }

    static func shape() {
        for f in Openings.faults() { holds(f, false) }
        for f in Openings.faults(Openings.later) { holds("later: " + f, false) }
        holds("nothing of the later pieces is on", Openings.built.isEmpty && Openings.plan.count == 20 || trial && Openings.plan.count == 32 && Openings.plan.map(\.id) == Array(0..<32))
        holds("the first ten are the gates of the site", zip(Site.gates, Openings.plan).allSatisfy { $0.id == $1.id && $0.name == $1.name })
        let mine = json("Build/Form/plan.json")["gates"] as! [String: [String: Any]]
        let doors = (json("Build/Form/ways.json")["doors"] as! [[String: Any]])
        for d in doors {
            let id: Int = (d["id"] as? NSNumber)?.intValue ?? (d["id"] as? String == "trapdoor" ? Openings.trapdoor : Openings.storeDoor), p = Openings.plan[id]
            if trial, id == 5 { print("note the ways still have the old Water gate"); continue }
            holds("\(p.name) is as wide and high as in the ways", p.wide == number(d["width"]) && p.tall == number(d["height"]))
            let bodies = Set(d["bodies"] as! [String]), kinds: [(String, Going.Mover)] = [("one", .man), ("horse", .horse), ("cart", .cart), ("troll", .troll), ("engine", .engine)]
            holds("\(p.name) passes the same bodies as in the ways", kinds.allSatisfy { bodies.contains($0.0) == p.passes.contains($0.1) })
            if let g = mine["\(id)"], number(g["width"]) != p.wide || number(g["height"]) != p.tall { print("note", p.name, "is", g["width"]!, "x", g["height"]!, "in plan.json") }
        }
        for p in Openings.plan + Openings.later { for m in p.passes where p.kind != .hatch {
            holds("\(m) fits through \(p.name)", Going.open(.init(ground: .paving, width: p.wide, height: p.tall), .init(mover: m)))
        } }
        holds("a troll has the planks of the bridge to itself, and only there", Openings.plan.filter { !$0.alone.isEmpty }.map(\.id) == [Openings.bridge] && Openings.plan[Openings.bridge].alone == [.troll])
        let engines = Openings.plan.filter { $0.passes.contains(.engine) }.map { $0.of ?? $0.id }
        holds("only Crown and the deck before it let an engine through", Set(engines) == (trial ? [crown, Openings.crownDeck] : [crown]))
        holds("the later rows wait in order", Openings.later.map(\.id) == [5, 9, Openings.courtWest, Openings.courtEast, Openings.keepFlight, Openings.crownDeck, Openings.eastDeck, 25, 26, 27, 28, 29, 30, 31] && (trial || Openings.courtWest == Openings.plan.count))
        holds("room on each side for all the hands a job needs", (Openings.plan + Openings.later).allSatisfy { p in p.jobs.allSatisfy { j in j.place == .winding || p.standInside.count >= j.least && (j.place == .inside || p.standOutside.count >= j.least) } })
        for p in Openings.plan + Openings.later {
            let off = (p.standInside + (p.kind == .hatch ? [] : p.standOutside)).map { $0.y - p.at.y }.max { abs($0) < abs($1) }!
            let ground = p.standInside.allSatisfy { $0.y == Float(Site.height(Double($0.x), Double($0.z))) }
            if ground { print(String(format: "note places at %.2f m from the sill on today's ground, opening \(p.id) ", off) + p.name) } else if decks.contains(p.id) { near("\(p.name) \(p.id): the ends of a sloping deck, metres above or below its middle", abs(off), 0.2, 0.6) } else { holds("\(p.name) \(p.id): people stand on its floor", off == 0) }
        }
        for p in Openings.plan where p.of == nil && p.kind != .hatch {
            let apart = p.standInside.indices.allSatisfy { a in p.standInside.indices.allSatisfy { b in a == b || hypot(p.standInside[a].x - p.standInside[b].x, p.standInside[a].z - p.standInside[b].z) >= 0.799 } }
            let sides = zip(p.standInside, p.standOutside).allSatisfy { a, b in
                let i = (a.x - p.at.x) * p.out.x + (a.z - p.at.z) * p.out.z, o = (b.x - p.at.x) * p.out.x + (b.z - p.at.z) * p.out.z
                return i <= -p.deep / 2 - 0.39 && o >= p.deep / 2 + 0.39
            }
            holds("\(p.name) has \(p.standInside.count) places on each side, clear of the wall", apart && sides)
        }
    }

    static let round = (1...99).last { FileManager.default.fileExists(atPath: "Build/Form/round-\($0)/world.places") }!
    static let world = try! String(contentsOfFile: "Build/Form/round-\(round)/world.places", encoding: .utf8)

    static func rows(_ kind: String) -> [String: [Float]] {
        var found = [String: [Float]]()
        for line in world.split(separator: "\n") {
            let w = line.split(separator: " ")
            if w.first == Substring(kind), w.count >= 9 { found[String(w[1])] = w[2...8].map { Float($0) ?? .nan } }
        }
        return found
    }

    static func ground() {
        let bent = !Site.gateSills.isEmpty, gates = rows("gate"), all = Openings.plan + Openings.later
        for g in Site.gates {
            for p in all where p.id == g.id || p.of == g.id {
                let raised = g.id == 9 && Openings.later.contains { $0 == p }
                let sill = Float(Site.gateSills[g.id] ?? (raised ? 25.5 : Site.height(g.at.x, g.at.z)))
                holds("\(p.name) \(p.id) stands on its sill", p.at.y == sill && (p.kind == .stair || !bent || (p.standInside + p.standOutside).allSatisfy { $0.y == sill }))
            }
            let p = g.id == 5 || g.id == 9 ? Openings.later.first { $0.id == g.id }! : Openings.plan[g.id], away = Double(p.deep) / 2 + 0.6
            func seen(_ s: Double) -> Bool {
                let q = Site.Spot(g.at.x + Double(p.out.x) * s, g.at.z + Double(p.out.z) * s)
                return switch g.ring { case .outer: Site.inside(q); case .terrace: Site.level(q) == 2; case .keep: Site.course.inside(q, walls: Site.keepWalls) }
            }
            holds("\(p.name) looks out of its wall", !seen(away) && seen(-away))
            holds("\(p.name) is as deep as its wall", p.deep == Float(Site.walls[Site.course.legs[Site.course.gates[g.id]].wall].thickness))
            if bent, let r = gates[g.name.replacingOccurrences(of: " ", with: "_")] {
                near("\(p.name), degrees between its direction and the world", acos(min(1, (p.out.x * r[3] + p.out.z * r[4]) / hypot(r[3], r[4]))) * 180 / .pi, 0, 1.5)
            }
        }
        for p in Openings.plan where p.of == nil && ![Openings.trapdoor, Openings.storeDoor].contains(p.id) {
            var least = Float.infinity
            for s in p.standInside + p.standOutside { for w in Site.walls { least = min(least, Float(Site.course.gap(Site.Spot(Double(s.x), Double(s.z)), to: w.id) - w.thickness / 2)) } }
            if p.id >= Openings.inlet { print(String(format: "note not checked until the world has its places: %.2f m from the wall's stone, ", least) + p.name); continue }
            near("\(p.name) \(p.id): metres from the nearest place to the stone", least, bent ? 0.3 : 0, 100)
        }
        let plan = json("Build/Form/plan.json"), doors = json("Build/Form/ways.json")["doors"] as! [[String: Any]]
        let planks = (plan["crossings"] as! [[String: Any]]).first { ($0["what"] as? String)?.contains("ditch") == true }!["at"] as! [NSNumber]
        let bridge = Openings.plan[Openings.bridge], built = rows("bridge")["Ditch_bridge"]!
        near("bridge, metres from the plan's crossing", hypot(bridge.at.x - planks[0].floatValue, bridge.at.z - planks[1].floatValue), 0, bent ? 0.501 : 0.001)
        holds("bridge lies at z -109 in the new castle, -109.5 in today's", bridge.at.z == (bent ? -109 : -109.5))
        print("note arches 25 to 31: places from the Gate builder and weak-places.md, not yet from plan.json")
        near("bridge, metres from the world", hypot(bridge.at.x - built[0], bridge.at.z - built[2]), 0, 1)
        if bent { near("bridge, metres above the world", bridge.at.y - built[1], -0.2, 0.2) }
        for (id, name) in [(Openings.trapdoor, "trapdoor"), (Openings.storeDoor, "store-door")] {
            let at = (doors.first { $0["id"] as? String == name }!["at"] as! [NSNumber]).map(\.floatValue)
            near("\(name), metres from the ways", simd(Openings.plan[id].at, SIMD3(at[0], at[1], at[2])), 0, 0.001)
        }
        for (id, name) in [(Openings.courtWest, "Court_west_gate"), (Openings.courtEast, "Court_east_gate")] {
            let p = Openings.later.first { $0.id == id }!, r = gates[name]!
            let same = hypot(p.at.x - r[0], p.at.z - r[2]) < 0.01 && p.out.x * r[3] + p.out.z * r[4] > 0.999 && p.wide == r[5] && p.tall == r[6]
            holds("\(p.name) is off, or as the world has it", same || !Openings.built.contains(id))
            if !same { print("note", p.name, "stands elsewhere in the world:", r) }
        }
        for (id, name) in [(Openings.crownDeck, "Crown_bay"), (Openings.eastDeck, "East_deck")] {
            guard let r = rows("bridge")[name] else { print("note", name, "is not in round \(round)"); continue }
            let p = Openings.later.first { $0.id == id }!, stands = rows("stand").filter { $0.key.hasPrefix("\(id)/") }
            near("\(p.name), metres from the world", hypot(p.at.x - r[0], p.at.z - r[2]), 0, 0.01)
            near("\(p.name), metres above the world", p.at.y - r[1], -0.01, 0.01)
            holds("\(p.name) is as wide and long as in the world", p.wide == r[5] && p.deep == r[6])
            if bent { near("\(p.name), degrees between its direction and the world", acos(min(1, (p.out.x * r[3] + p.out.z * r[4]) / hypot(r[3], r[4]))) * 180 / .pi, 0, 1.5) }
            for (side, mine) in [("castle", p.standInside), ("far", p.standOutside)] {
                let theirs = stands.filter { $0.key.contains(side) }.values, off = mine.map { m in theirs.map { SIMD2(hypot(m.x - $0[0], m.z - $0[2]), abs(m.y - $0[1])) }.min { $0.x < $1.x }! }
                holds("\(p.name), \(side) end: as many places as in the world", theirs.count == mine.count)
                near("\(p.name), \(side) end: metres to the world's places", off.map(\.x).max()!, 0, 0.15)
                near("\(p.name), \(side) end: metres above or below them", off.map(\.y).max()!, 0, 0.1)
            }
        }
        print("note compared with round \(round)")
        let towers = plan["towers"] as! [String: [String: Any]]
        let near0 = towers.values.map { t -> Float in let at = t["at"] as! [NSNumber]; return hypot(Openings.plan[Openings.landing].at.x - at[0].floatValue, Openings.plan[Openings.landing].at.z - at[1].floatValue) - number(t["radius"]) }.min()!
        near("landing, metres from the face of its tower", near0, 0, 2)
    }

    static func rates() {
        var s = State(innerLocks: true)
        for p in Openings.plan { s.put(p.id, .open) }
        s.put(Openings.westFilling, .shut)
        for (id, low, high) in [(0, Float(2.65), Float(2.8)), (1, 8.6, 8.8), (2, 3.7, 3.85), (3, 1.5, 1.6), (Openings.landing, 0.7, 0.76), (Openings.trapdoor, 0.166, 0.167)] {
            near("\(Openings.plan[id].name), people a second", s.perSecond(id, .man), low, high)
        }
        near("80 people through West, seconds", 80 / s.perSecond(0, .man), 27, 33)
        holds("half when opposed", Openings.plan.allSatisfy { s.perSecond($0.id, .man, opposed: true) == s.perSecond($0.id, .man) / 2 })
        for m in [Going.Mover.cart, .troll] { near("\(m) over the bridge, one at a time, seconds each", 1 / s.perSecond(Openings.bridge, m), 2, 12) }
        s.put(2, .barred)
        near("East with only the small leaf", s.perSecond(2, .man), 1.6, 1.8)
        holds("no cart through the small leaf", !s.lets(.cart, through: 2))
        s.put(0, .blocked)
        holds("nobody through a blocked West", s.perSecond(0, .man) == 0)
        s.put(Openings.westFilling, .broken)
        holds("a torn West filling lets a troll through, never an engine", s.lets(.troll, through: 0) && !s.lets(.engine, through: 0) && s.gap(0)?.wide == 6)
        for state in [Opening.State.shut, .barred, .blocked, .lifted, .gone] {
            var t = State(innerLocks: true)
            for p in Openings.plan { t.put(p.id, state) }
            holds("nobody through anything \(state)", Openings.plan.allSatisfy { p in Going.Mover.allCases.allSatisfy { t.perSecond(p.id, $0) == 0 } })
        }
        for p in Openings.plan where p.of == nil { print("rate", p.name, Going.Mover.allCases.map { m in String(format: "\(m) %.2f", { var o = State(); for q in Openings.plan where q.id != Openings.westFilling { o.put(q.id, .open) }; return o.perSecond(p.id, m) }()) }.joined(separator: "  ")) }
    }

    static func parts() {
        for (gate, grille, inner) in [(crown, Openings.crownGrille, Openings.crownInner), (pass, Openings.passGrille, Openings.passInner)] {
            let name = Openings.plan[gate].name, chain = [gate, grille, inner]
            holds("\(name) is leaf, grille, inner leaf", Openings.chain[gate] == chain)
            var ok = true
            for broken in 0..<8 {
                var s = State(innerLocks: true)
                for id in chain { s.put(id, .shut) }
                for (k, id) in chain.enumerated() where broken >> k & 1 == 1 {
                    let before = s.now
                    ok = ok && !s.hit(id, 0.5) && s.hit(id, 0.6) && s.now[id].state == .broken && before.indices.allSatisfy { $0 == id || s.now[$0] == before[$0] }
                }
                ok = ok && s.lets(.man, through: gate) == (broken == 7)
            }
            holds("\(name): each part falls alone, the way is free only after all three", ok)
            var s = State(innerLocks: true), order: [Int] = [], back: [Int] = []
            s.put(grille, .shut)
            while let id = s.standing(gate) { order.append(id); _ = s.hit(id, 1) }
            s = State(innerLocks: true); s.put(grille, .shut)
            while let id = s.standing(gate, from: true) { back.append(id); _ = s.hit(id, 1) }
            holds("\(name): blows meet the parts in order from either side", order == chain && back == chain.reversed())

            s = State(innerLocks: true)
            near("\(name): one left at the rope drops the grille on people below", work(.shut, grille, in: &s, .init(hands: 1, inWay: true)) ?? -1, 1.99, 2.04)
            holds("\(name): nobody at the rope, nothing falls", { var t = State(innerLocks: true); return work(.shut, grille, in: &t, .init(hands: 0, held: true), within: 60) == nil && t.now[grille].state == .open }())
            holds("\(name): seven cannot raise it", { var t = s; return work(.open, grille, in: &t, .init(hands: 7, held: true)) == nil }())
            holds("\(name): eight cannot raise it without the winding room", { var t = s; return work(.open, grille, in: &t, .init(hands: 8)) == nil }())
            near("\(name): eight who hold the winding room raise it", work(.open, grille, in: &s, .init(hands: 8, held: true)) ?? -1, 89.9, 90.2)
        }
    }

    static func locks() {
        var s = State()
        for g in [crown, pass] {
            let inner = Openings.chain[g].dropFirst()
            holds("\(Openings.plan[g].name), inner locks off: they stand open and nobody works them", inner.allSatisfy { id in s.now[id].state == .open && OpeningAct.allCases.allSatisfy { s.begin($0, at: id, by: 0, hands: 2) == .noWay } })
            holds("\(Openings.plan[g].name), inner locks off: one broken gate is a way in", { let shut = s.gap(g) == nil; _ = s.hit(s.standing(g)!, 1); return shut && s.standing(g) == nil && s.lets(.troll, through: g) }())
        }
        holds("nobody is shown a lock that is off", State().shown(true).now[Openings.crownInner].state == .open && State(innerLocks: true).shown(true).now[Openings.crownInner].state == .shut)
    }

    static func labour() {
        for p in Openings.plan where p.job(.brace) != nil {
            var s = State(innerLocks: true)
            let two = Opening.Around(hands: 2)
            let bar = work(.unbar, p.id, in: &s, two) ?? -1, leaf = work(.open, p.id, in: &s, two) ?? -1
            let swing: Float = [3, 5, 9, Openings.eastLeaf].contains(p.id) ? 5 : 10
            near("\(p.name): the bar is off", bar, 39.95 - swing, 40.1 - swing)
            near("\(p.name): the leaves are open", leaf, swing - 0.05, swing + 0.1)
            holds("\(p.name): not shut on somebody in the way", { var t = s; return work(.shut, p.id, in: &t, .init(hands: 2, inWay: true), within: 120) == nil && t.now[p.id].state == .open }())
            near("\(p.name): leaves shut", work(.shut, p.id, in: &s, two) ?? -1, swing - 0.05, swing + 0.1)
            near("\(p.name): barred again", work(.bar, p.id, in: &s, two) ?? -1, (p.id == 3 ? 4 : 40 - swing) - 0.05, (p.id == 3 ? 4 : 40 - swing) + 0.1)
            if p.job(.unbar)!.least > 1 { holds("\(p.name): nobody opens it alone", { var t = State(innerLocks: true); return work(.unbar, p.id, in: &t, .init(hands: 1)) == nil }()) }

            s = State(innerLocks: true)
            _ = s.hit(p.id, 1)
            var closed = s.now[p.id].state != .broken
            _ = s.begin(.brace, at: p.id, by: 0, hands: 2)
            for _ in 0..<(179 * 60) { _ = s.step(tick) { at, _ in at == p.id ? two : .init() }; closed = closed || s.now[p.id].state != .broken }
            holds("\(p.name): open all through the repair", !closed)
            for _ in 0..<600 { _ = s.step(tick) { at, _ in at == p.id ? .init(hands: 2, inWay: true) : .init() }; closed = closed || s.now[p.id].state != .broken }
            holds("\(p.name): the beam waits for people in the gap", !closed)
            _ = s.step(tick) { at, _ in at == p.id ? two : .init() }
            holds("\(p.name): shut with a third of its strength once the beam stands", s.now[p.id].state == .barred && abs(s.now[p.id].strength - 1.0 / 3) < 1e-5)
        }
        var s = State()
        near("one person bars the Shepherd's door", { s.put(3, .shut); return work(.bar, 3, in: &s, .init(hands: 1)) ?? -1 }(), 3.95, 4.1)
        let loose = Openings.plan.filter { p in p.jobs.contains { $0.act == .open && $0.from.contains(s.now[p.id].state) && $0.place == .either } }.map(\.id)
        holds("in the table, only the trapdoor opens from outside at dusk", loose == [Openings.trapdoor])
        holds("in the table, bars and repairs belong to the inside", Openings.plan.flatMap(\.jobs).allSatisfy { ![.bar, .unbar, .brace, .block].contains($0.act) || $0.place == .inside })
        near("somebody in a shut doorway does not hold up the bar", { s.put(0, .shut); return work(.bar, 0, in: &s, .init(hands: 2, inWay: true)) ?? -1 }(), 29.9, 30.2)
        holds("an opened gate cannot be barred before it is shut", { s.put(0, .open); return s.begin(.bar, at: 0, by: 1, hands: 2) == .noWay }())
        holds("a thing done is told as done", s.begin(.open, at: 0, by: 1, hands: 2) == .alreadyDone)
        near("West stopped up", { s.put(0, .shut); return work(.block, 0, in: &s, .init(hands: 6)) ?? -1 }(), 419.5, 420.5)
        holds("no ram opens a West gate that is stopped up", !s.hit(0, 5) && s.now[0].state == .blocked && s.gap(0) == nil)
        holds("a torn filling is the way in, and cannot be stopped up behind", s.hit(Openings.westFilling, 1) && s.gap(0)?.id == Openings.westFilling && { s.put(0, .shut); return s.begin(.block, at: 0, by: 0, hands: 2) == .noWay }())
        s = State()
        holds("a broken small leaf keeps the East gate open until it is braced too", {
            let two = Opening.Around(hands: 2)
            _ = s.hit(2, 1); _ = s.hit(Openings.eastLeaf, 1)
            _ = work(.brace, 2, in: &s, two)
            let still = s.gap(2)?.id == Openings.eastLeaf
            _ = work(.brace, Openings.eastLeaf, in: &s, two)
            return still && s.gap(2) == nil
        }())
        s = State()
        holds("a shut gate can be braced", { s.put(1, .shut); return work(.brace, 1, in: &s, .init(hands: 2)) != nil && s.now[1].state == .barred && s.now[1].strength > 1.3 }())
        holds("quick hands bring a beam up in half the time", abs((work(.brace, 0, in: &s, .init(hands: 2, pace: 2)) ?? 0) - 90) < 0.2)
        s = State()
        holds("the end of a job tells what was done and by whom", {
            _ = s.begin(.brace, at: 0, by: 9, hands: 2)
            _ = s.help(.brace, at: 0, person: 77)
            return s.step(180) { _, _ in .init(hands: 3, companies: [9], people: [77]) } == [Opening.Done(id: 0, act: .brace, companies: [9], people: [77])]
        }())
        s = State()
        let bridge = Openings.bridge, landing = Openings.landing
        near("planks lifted", work(.lift, bridge, in: &s, .init(hands: 2)) ?? -1, 119.5, 120.5)
        holds("nobody over the lifted bridge", s.perSecond(bridge, .man) == 0)
        near("planks laid", work(.lay, bridge, in: &s, .init(hands: 2)) ?? -1, 299.5, 300.5)
        holds("a hit bridge and landing are gone for good", s.hit(bridge, 1) && s.hit(landing, 1) && s.now[bridge].state == .gone && s.now[landing].state == .gone && s.begin(.lay, at: bridge, by: 0, hands: 2) == .noWay)
        near("landing thrown down", { var t = State(); return work(.cut, landing, in: &t, .init(hands: 1)) ?? -1 }(), 59.5, 60.5)
        s = State()
        holds("hands of single people are kept once, in order", s.help(.unbar, at: 0, person: 9) == nil && s.help(.unbar, at: 0, person: 4) == nil && s.help(.unbar, at: 0, person: 9) == nil && s.now[0].people == [4, 9])
        s.leave(0, person: 4)
        holds("one who leaves is gone, the work stays", s.now[0].people == [9] && s.now[0].act == .unbar)
        holds("a piece set up again has its strength back", { _ = s.hit(5, 1); s.put(5, .shut); return s.now[5].strength == 1 && s.hit(5, 1) }())
        holds("a wrong number is refused, not a crash", s.begin(.open, at: 99, by: 0, hands: 2) == .noWay && !s.hit(-1, 1) && s.perSecond(99, .man) == 0 && s.standing(99) == nil && !s.hit(0, .nan))
    }

    static func crews() {
        let tide = 12, other = 15, ember = 1
        func at(_ id: Int, _ act: OpeningAct, _ here: Opening.Around) -> (Int, Opening.Job) -> Opening.Around { { k, job in k == id && job.act == act ? here : .init() } }
        let ten = Opening.Around(hands: 10, companies: [tide])
        for first in [tide, ember] {
            var s = State(), t = 0
            while s.now[0].state == .barred, t < 60 * 60 {
                for who in first == tide ? [tide, ember] : [ember, tide] { _ = s.begin(who == tide ? .unbar : .bar, at: 0, by: who, hands: 3) }
                _ = s.step(tick, at(0, .unbar, ten))
                t += 1
            }
            near("two sides order the opposite every tick, \(first) first: the ones at work get done, seconds", Float(t) * tick, 29.9, 30.2)
        }
        var s = State()
        holds("nobody there, no order", s.begin(.unbar, at: 0, by: ember, hands: 0) == .tooFew && s.now[0].act == nil)
        _ = s.begin(.unbar, at: 0, by: tide, hands: 2)
        holds("an order is safe before its first step", s.begin(.brace, at: 0, by: ember, hands: 5) == .notYet && s.now[0].companies == [tide])
        _ = s.step(29, at(0, .unbar, .init(hands: 2, companies: [tide])))
        _ = s.step(tick, at(0, .unbar, .init(hands: 1, companies: [tide])))
        holds("one hand lost for one tick loses nothing", s.begin(.bar, at: 0, by: ember, hands: 3) == nil && s.step(tick, at(0, .unbar, .init(hands: 2, companies: [tide]))).isEmpty && s.begin(.unbar, at: 0, by: tide, hands: 2) == nil && abs(s.now[0].left - 1 + tick) < 1e-4 && s.step(1, at(0, .unbar, .init(hands: 2, companies: [tide]))).count == 1)

        s = State()
        _ = s.begin(.brace, at: 0, by: tide, hands: 10)
        _ = s.step(179, at(0, .brace, ten))
        holds("one person who joins cannot call off what ten are doing", s.help(.brace, at: 0, person: 9001) == nil && s.help(.unbar, at: 0, person: 9001) == .notYet && s.now[0].left == 1)
        _ = s.begin(.brace, at: 0, by: other, hands: 4)
        holds("nor can one of two companies while the other goes on", { var t = s; return t.begin(.unbar, at: 0, by: tide, hands: 10) == .notYet && t.step(0.5) { at, job in at != 0 ? .init() : job.act == .brace ? .init(hands: 4, companies: [other]) : ten }.isEmpty && t.now[0].act == .brace && t.now[0].left == 0.5 && t.now[0].companies == [other] }())
        holds("once both want something else they get it, and what they leave is kept", {
            var t = s
            let a = t.begin(.unbar, at: 0, by: tide, hands: 10), b = t.begin(.unbar, at: 0, by: other, hands: 4)
            _ = t.step(tick) { at, job in at == 0 && job.act == .unbar ? .init(hands: 14, companies: [tide, other]) : .init() }
            return a == .notYet && b == .notYet && t.now[0].act == .unbar && t.now[0].companies == [tide, other] && t.needs(.brace, at: 0) == 1
        }())
        holds("who does not work there can leave as often as they like", { var t = s; t.leave(0, company: ember); t.leave(0, person: 5); t.leave(1, company: tide); t.leave(99, company: tide); return t == s }())
        holds("not even where nobody gave a name", { var t = s; _ = t.step(tick, at(0, .brace, .init(hands: 1))); let b = t; t.leave(0, company: ember); t.leave(0, person: 5); return t == b && t.now[0].hands == 1 }())
        s.leave(0, company: tide)
        s.leave(0, person: 9001)
        holds("the one that left has no say, the one that stays may choose", { var t = s; return s.begin(.unbar, at: 0, by: tide, hands: 10) == .notYet && t.begin(.unbar, at: 0, by: other, hands: 4) == nil && t.now[0].act == .unbar }())
        holds("the end names who was at work", s.step(1, at(0, .brace, .init(hands: 4, companies: [other]))) == [Opening.Done(id: 0, act: .brace, companies: [other], people: [])])
        _ = s.begin(.unbar, at: 0, by: other, hands: 4)
        s.leave(0, company: other)
        holds("once the last has left, anybody there may choose", s.begin(.brace, at: 0, by: ember, hands: 2) == .alreadyDone && s.begin(.block, at: 0, by: ember, hands: 2) == nil)

        s = State()
        s.put(3, .shut); s.put(Openings.storeDoor, .shut)
        _ = s.help(.bar, at: 3, person: 77); _ = s.help(.bar, at: Openings.storeDoor, person: 77)
        holds("nobody bars two doors at once", s.step(4, at(3, .bar, .init(hands: 1, people: [77]))) == [Opening.Done(id: 3, act: .bar, companies: [], people: [77])] && s.now[Openings.storeDoor].state == .shut && s.now[Openings.storeDoor].people.isEmpty)

        s = State()
        _ = s.begin(.unbar, at: 0, by: tide, hands: 10)
        _ = s.step(20, at(0, .unbar, ten))
        _ = s.step(tick, at(0, .unbar, .init()))
        holds("work done stays done: to undo it takes as much work again", s.begin(.bar, at: 0, by: ember, hands: 3) == nil && s.now[0].act == .bar && abs(s.now[0].left - 20) < 1e-4)
        _ = s.step(60, at(0, .bar, .init()))
        holds("and hands", abs(s.now[0].left - 20) < 1e-4)
        _ = s.step(5, at(0, .bar, .init(hands: 3, companies: [ember])))
        _ = s.step(tick, at(0, .bar, .init()))
        holds("the first side goes on where it stands", s.begin(.unbar, at: 0, by: tide, hands: 10) == nil && abs(s.now[0].left - 15) < 1e-4 && s.now[0].state == .barred)
        _ = s.step(14.98, at(0, .unbar, ten))
        let nearly = s.now[0].state == .barred
        _ = s.step(0.03, at(0, .unbar, ten))
        holds("and gets it open", nearly && s.now[0].state == .shut && s.now[0].act == nil)
        holds("bar work cannot call off the opening", s.begin(.open, at: 0, by: tide, hands: 10) == nil && s.begin(.unbar, at: 0, by: tide, hands: 10) == .alreadyDone && s.now[0].act == .open)
        holds("an order nobody has worked on is called off at once", { var t = State(); _ = t.begin(.unbar, at: 0, by: tide, hands: 2); let off = t.begin(.bar, at: 0, by: tide, hands: 2) == nil && t.now[0].act == nil && t.now[0].state == .barred; _ = t.step(tick) { _, _ in .init() }; return off && t.now[0] == Opening.Now(state: .barred) }())
        let bridge = Openings.bridge
        _ = s.begin(.lift, at: bridge, by: tide, hands: 10)
        _ = s.step(119, at(bridge, .lift, ten))
        holds("planks nearly lifted take their time to lay again", s.begin(.lay, at: bridge, by: tide, hands: 10) == nil && abs(s.now[bridge].left - 297.5) < 0.01 && s.now[bridge].state == .open)
        _ = s.step(298, at(bridge, .lay, ten))
        holds("then the bridge is whole", s.now[bridge] == Opening.Now(state: .open))

        for (act, state) in [(OpeningAct.shut, Opening.State.barred), (.shut, .blocked), (.unbar, .open), (.unbar, .broken), (.open, .broken)] {
            var t = State(); t.put(0, state)
            holds("\(act) on a gate that is \(state): done already", t.begin(act, at: 0, by: tide, hands: 2) == .alreadyDone)
        }

        s = State()
        _ = s.begin(.block, at: 0, by: tide, hands: 10)
        _ = s.step(100, at(0, .block, ten))
        holds("a filling torn out ends the walling up behind it", s.hit(Openings.westFilling, 1) && s.now[0].act == nil && s.begin(.block, at: 0, by: tide, hands: 10) == .noWay && s.begin(.brace, at: 0, by: tide, hands: 10) == .noWay && s.lets(.troll, through: 0))
        s = State()
        _ = s.begin(.block, at: 0, by: tide, hands: 10)
        _ = s.step(419, at(0, .block, ten))
        holds("nobody walls up a gate that just broke", s.hit(0, 1) && s.now[0].act == nil && s.step(5, at(0, .block, ten)).isEmpty && s.now[0].state == .broken)

        s = State()
        for (id, whole) in [(1, Float(70)), (3, 50)] {
            func braced() -> State { var t = State(); _ = work(.brace, id, in: &t, .init(hands: 2)); return t }
            s = braced()
            let name = Openings.plan[id].name, two = Opening.Around(hands: 2, companies: [tide]), ram = Opening.Around(hands: 2, companies: [tide], struck: true)
            holds("\(name): the card says how long before the order is given", State().opensIn(id) == 40 && s.opensIn(id) == whole && s.now[id].beams)
            let off = work(.unbar, id, in: &s, two) ?? -1
            holds("\(name): beams are gone once the bar is off", !s.now[id].beams && s.now[id].strength == 1)
            near("\(name): braced, seconds until it is open", off + (work(.open, id, in: &s, two) ?? -100), whole - 0.05, whole + 0.1)

            s = braced()
            _ = s.begin(.unbar, at: id, by: tide, hands: 2)
            _ = s.step(whole - 45, at(id, .unbar, two))
            _ = s.step(60, at(id, .unbar, .init()))
            holds("\(name): driven off, what is undone stays undone", s.opensIn(id) == 45 && s.now[id].beams && s.begin(.unbar, at: id, by: other, hands: 2) == nil && s.opensIn(id) == 45)
            _ = s.step(60, at(id, .unbar, ram))
            holds("\(name): no beam comes down while a ram strikes", s.opensIn(id) == 45 && s.now[id].beams)
            _ = s.step(5, at(id, .unbar, two))
            holds("\(name): the beams are down first, then the bar", !s.now[id].beams && s.now[id].strength == 1 && s.now[id].state == .barred && s.opensIn(id) == 40)
            var t = s
            holds("\(name): beams that are down stay down", t.begin(.bar, at: id, by: other, hands: 2) == .notYet && t.begin(.bar, at: id, by: tide, hands: 2) == nil && t.now[id].act == nil && t.opensIn(id) == 40 && !t.now[id].beams)
            _ = s.step(1, at(id, .unbar, ram))
            holds("\(name): the ram does not stop the bar", s.opensIn(id) == 39)
            s = braced()
            _ = s.begin(.unbar, at: id, by: tide, hands: 2)
            _ = s.step(6, at(id, .unbar, two))
            holds("\(name): a beam half out is put back by the same share of the work", s.begin(.bar, at: id, by: tide, hands: 2) == nil && abs(s.now[id].left - (id == 1 ? 6 : 14 * 6 / 45)) < 1e-3 && s.now[id].beams)
            _ = s.step(200, at(id, .bar, two))
            holds("\(name): and the gate is braced as before", s.now[id].beams && s.now[id].strength > 1.3 && s.now[id].act == nil && s.opensIn(id) == whole)
            s.look(id, by: true, tick: 5); s.look(id, by: false, tick: 5)
            holds("\(name): nobody outside can tell a braced gate by its time", s.shown(true).opensIn(id) == Openings.plan[id].job(.open)!.seconds && s.shown(false).opensIn(id) == whole)
        }
        holds("with inner locks the time counts all that stands in the way", {
            var t = State(innerLocks: true)
            let both = t.opensIn(1) == 80 && t.opensIn(Openings.crownInner) == 40
            t.put(Openings.crownGrille, .shut)
            let three = t.opensIn(1) == 170
            _ = t.hit(1, 1)
            return both && three && t.opensIn(1) == 130
        }())
        holds("a lifted bridge opens in the time its planks take", { var t = State(); t.put(Openings.bridge, .lifted); let up = t.opensIn(Openings.bridge); t.put(Openings.bridge, .gone); return up == 300 && t.opensIn(Openings.bridge) == nil }())
        holds("East's small leaf is a way out already", { var t = State(); t.put(Openings.eastLeaf, .open); return t.opensIn(2) == 0 }())
        holds("a repaired gate is held by beams too", { var t = State(); _ = t.hit(1, 1); _ = work(.brace, 1, in: &t, .init(hands: 2)); return t.opensIn(1) == 70 && t.now[1].strength < 0.4 }())
        holds("a walled up or lifted way has no time, an open one has none to wait", { var t = State(); t.put(0, .blocked); t.put(1, .open); return t.opensIn(0) == nil && t.opensIn(1) == 0 && t.opensIn(99) == nil }())
        s = State()
        _ = s.hit(1, 0.8)
        _ = s.begin(.brace, at: 1, by: tide, hands: 10)
        _ = s.step(179, at(1, .brace, ten))
        holds("a gate that falls while it is being braced keeps the work", s.hit(1, 0.5) && s.now[1].state == .broken && s.now[1].act == .brace && s.now[1].left == 1 && s.now[1].companies == [tide] && s.gap(1) != nil)
        holds("and stands with a third of its strength", s.step(1, at(1, .brace, ten)).count == 1 && s.now[1].state == .barred && abs(s.now[1].strength - 1.0 / 3) < 1e-5)
        holds("a gate falls to n blows of one nth", (2...120).allSatisfy { n in var t = State(); for _ in 1..<n { if t.hit(1, 1 / Float(n)) { return false } }; return t.hit(1, 1 / Float(n)) })
        s = State()
        s.put(Openings.eastLeaf, .open)
        holds("nothing stands in the way where people walk through", s.standing(2) == nil && s.gap(2)?.id == Openings.eastLeaf)
        s = State()
        _ = s.hit(Openings.landing, 1)
        holds("nothing stands where a landing is gone, and nobody passes", s.standing(Openings.landing) == nil && s.gap(Openings.landing) == nil)
    }

    static func stubborn() {
        let tide = 12, ember = 1, crownGrille = Openings.crownGrille
        let ten = Opening.Around(hands: 10, companies: [tide]), raider = Opening.Around(hands: 1, people: [100])
        func play(_ s: inout State, _ seconds: Float, _ id: Int, until act: OpeningAct, _ here: (Opening.Job) -> Opening.Around, orders: (inout State) -> Void) -> Float {
            for t in 1...Int(seconds * 60) {
                orders(&s)
                if s.step(tick, { at, job in at == id ? here(job) : .init() }).contains(where: { $0.act == act }) { return Float(t) * tick }
            }
            return -1
        }
        var s = State()
        near("one raider's hand on a bar that takes two does not stop ten of ours, seconds", play(&s, 200, 0, until: .brace, { $0.act == .unbar ? raider : $0.act == .brace ? ten : .init() }) { _ = $0.help(.unbar, at: 0, person: 100); _ = $0.begin(.brace, at: 0, by: tide, hands: 10) }, 179.9, 180.2)
        s = State()
        near("nor when he changes his mind every tick, seconds", { var k = 0; return play(&s, 200, 0, until: .brace, { $0.act == .brace ? ten : raider }) { k += 1; _ = $0.help(k % 2 == 0 ? .unbar : .block, at: 0, person: 100); _ = $0.begin(.brace, at: 0, by: tide, hands: 10) } }(), 179.9, 180.2)
        s = State()
        near("a porter alone on a beam does not stop his company, seconds", play(&s, 200, 0, until: .unbar, { $0.act == .brace ? .init(hands: 1, people: [77]) : ten }) { _ = $0.help(.brace, at: 0, person: 77); _ = $0.begin(.unbar, at: 0, by: tide, hands: 10) }, 29.9, 30.2)
        s = State()
        _ = s.begin(.brace, at: 0, by: tide, hands: 10)
        near("a raider who lays a hand on our beam does not bind us to it, seconds", play(&s, 200, 0, until: .unbar, { $0.act == .brace ? raider : ten }) { _ = $0.help(.brace, at: 0, person: 100); _ = $0.begin(.unbar, at: 0, by: tide, hands: 10) }, 29.9, 30.2)
        for (order, every) in [([ember, tide], 1), ([tide, ember], 1), ([ember, tide], 60)] {
            s = State()
            var k = 0
            near("five who are asked but do not work, \(order[0]) first, every \(every) ticks: ours brace, seconds", play(&s, 300, 0, until: .brace, { $0.act == .brace ? ten : .init() }) { s in
                if k % every == 0 { for c in order { _ = s.begin(c == tide ? .brace : .unbar, at: 0, by: c, hands: c == tide ? 10 : 5) } }
                k += 1
            }, 179.9, 181.2)
        }
        let brace = { (job: Opening.Job) -> Opening.Around in job.act == .brace ? ten : .init() }
        for (name, orders) in [
            ("one company that changes its mind every tick", { (s: inout State, k: Int) in _ = s.begin(k % 2 == 0 ? .unbar : .block, at: 0, by: ember, hands: 5) }),
            ("two companies that take turns", { s, k in _ = s.begin(k % 2 == 0 ? .unbar : .block, at: 0, by: ember + k % 2, hands: 5) }),
            ("a company that joins and turns in one tick", { s, _ in _ = s.begin(.brace, at: 0, by: ember, hands: 11); _ = s.begin(.unbar, at: 0, by: ember, hands: 11) }),
            ("a company that orders and calls off in one tick", { s, _ in _ = s.begin(.unbar, at: 0, by: ember, hands: 5); _ = s.begin(.bar, at: 0, by: ember, hands: 5) }),
        ] as [(String, (inout State, Int) -> Void)] { for first in [true, false] {
            s = State()
            var k = 0
            near("\(name), without work, asked \(first ? "before" : "after") ours: ours brace, seconds", play(&s, 200, 0, until: .brace, brace) { s in
                if first { orders(&s, k) }
                _ = s.begin(.brace, at: 0, by: tide, hands: 10)
                if !first { orders(&s, k) }
                k += 1
            }, 179.9, 180.2)
        } }
        let pair = Opening.Around(hands: 2, companies: [7])
        for last in [true, false] {
            s = State()
            near("an order that only calls another off does not use up the turn, ours asked \(last ? "last" : "first"): ours brace, seconds", play(&s, 200, 0, until: .brace, { $0.act == .brace ? ten : $0.act == .bar ? pair : .init() }) { s in
                if !last { _ = s.begin(.brace, at: 0, by: tide, hands: 10) }
                _ = s.begin(.unbar, at: 0, by: ember, hands: 5)
                _ = s.begin(.bar, at: 0, by: 7, hands: 2)
                if last { _ = s.begin(.brace, at: 0, by: tide, hands: 10) }
            }, 179.9, 180.2)
        }
        for (name, id, from, act, off, time) in [("West gate", 0, Opening.State.barred, OpeningAct.unbar, OpeningAct.bar, Float(30)), ("East gate", 2, .shut, .open, .shut, 10), ("bridge", Openings.bridge, .open, .lift, .lay, 120)] {
            s = State()
            s.put(id, from)
            let two = Opening.Around(hands: Openings.plan[id].job(act)!.least, people: [77, 78])
            near("\(name): a captain with nobody there cannot call off what single people do, seconds", play(&s, 300, id, until: act, { $0.act == act ? two : .init() }) { s in
                _ = s.help(act, at: id, person: 77)
                _ = s.help(act, at: id, person: 78)
                _ = s.begin(off, at: id, by: ember, hands: 25)
            }, time - 0.1, time + 0.2)
        }
        s = State()
        _ = s.help(.bar, at: Openings.storeDoor, person: 77)
        s.put(Openings.storeDoor, .shut)
        _ = s.help(.bar, at: Openings.storeDoor, person: 77)
        _ = s.step(1) { at, _ in at == Openings.storeDoor ? .init(hands: 1, people: [77]) : .init() }
        holds("a raider cannot join a porter and turn his work round", s.help(.bar, at: Openings.storeDoor, person: 100) == nil && s.help(.open, at: Openings.storeDoor, person: 100) == .notYet && s.step(3) { at, job in at == Openings.storeDoor && job.act == .bar ? .init(hands: 1, people: [77]) : .init() }.count == 1 && s.now[Openings.storeDoor].state == .barred)
        s = State()
        _ = s.begin(.unbar, at: 0, by: ember, hands: 5)
        let late = s.begin(.brace, at: 0, by: tide, hands: 10)
        _ = s.begin(.bar, at: 0, by: ember, hands: 5)
        _ = s.step(1) { at, job in at == 0 && job.act == .brace ? ten : .init() }
        holds("who was told not yet gets the work in the same tick when nobody else does it", late == .notYet && s.now[0].act == .brace && s.now[0].left == 179 && s.now[0].asked.isEmpty)
        s = State()
        _ = s.begin(.brace, at: 0, by: tide, hands: 10)
        _ = s.step(tick) { _, _ in .init(hands: 10, companies: Array(repeating: tide, count: 10), people: [7, 7, 5]) }
        holds("a name is kept once however often it is told", s.now[0].companies == [tide] && s.now[0].people == [5, 7])

        func half(_ id: Int, _ act: OpeningAct, _ done: Float, from: Opening.State, beams: Bool = false) -> State {
            var s = State(innerLocks: true)
            s.put(id, from)
            if beams { s.prepare(id) }
            _ = s.begin(act, at: id, by: ember, hands: 10)
            _ = s.step(done) { at, job in at == id && job.act == act ? .init(hands: 10, companies: [ember], held: true) : .init() }
            _ = s.step(tick) { _, _ in .init() }
            return s
        }
        for (id, from, act, done, trick) in [(0, Opening.State.barred, OpeningAct.unbar, Float(29), OpeningAct.brace), (0, .barred, .unbar, 29, .block), (Openings.bridge, .open, .lift, 119, .cut), (Openings.bridge, .lifted, .lay, 299, .cut), (0, .barred, .brace, 179, .unbar), (0, .barred, .block, 419, .unbar), (0, .barred, .block, 419, .brace), (0, .shut, .bar, 29, .open), (0, .shut, .open, 9, .bar)] {
            var s = half(id, act, done, from: from)
            let before = s.now[id].left, told = s.needs(trick, at: id)
            let answer = s.begin(trick, at: id, by: tide, hands: 10), left = s.now[id].left
            _ = s.step(tick) { _, _ in .init() }
            let again = s.begin(act, at: id, by: ember, hands: 10)
            holds("\(Openings.plan[id].name): \(act) is nearly done, others order \(trick) and do nothing: nothing is lost", answer == nil && told == left && again == nil && abs(s.now[id].left - before) < 1e-3)
        }
        holds("a bar nearly on has to come off before the leaves open", { var s = half(0, .bar, 29, from: .shut); return s.opensIn(0).map { abs($0 - 39) < 1e-3 } == true && s.begin(.open, at: 0, by: tide, hands: 10) == nil && abs(s.now[0].left - 39) < 1e-3 }())
        holds("leaves nearly open have to shut before the bar goes on", { var s = half(0, .open, 9, from: .shut); return s.begin(.bar, at: 0, by: tide, hands: 10) == nil && abs(s.now[0].left - 39) < 1e-3 }())
        holds("who stops on the way back stands where the bar is", {
            var s = half(0, .bar, 29, from: .shut)
            _ = s.begin(.open, at: 0, by: tide, hands: 10)
            _ = s.step(14.5) { at, _ in at == 0 ? ten : .init() }
            _ = s.step(tick) { _, _ in .init() }
            return s.now[0].state == .shut && abs((s.needs(.bar, at: 0) ?? 0) - 15.5) < 1e-3 && abs((s.needs(.unbar, at: 0) ?? 0) - 14.5) < 1e-3 && abs((s.needs(.open, at: 0) ?? 0) - 24.5) < 1e-3
        }())
        holds("shut stops an opening that is still taking the bar off", { var s = half(0, .bar, 29, from: .shut); let a = s.begin(.open, at: 0, by: tide, hands: 10); _ = s.step(9) { at, _ in at == 0 ? ten : .init() }; return a == nil && s.needs(.shut, at: 0) == 0 && s.begin(.shut, at: 0, by: tide, hands: 10) == nil && s.now[0].act == nil && abs((s.needs(.unbar, at: 0) ?? 0) - 20) < 1e-3 }())
        holds("beams set before the night end a brace that was begun", { var s = half(1, .brace, 179, from: .barred); s.prepare(1); let a = s.needs(.brace, at: 1); s = half(1, .brace, 179, from: .barred); _ = s.begin(.unbar, at: 1, by: tide, hands: 10); s.prepare(1); return a == 180 && s.needs(.brace, at: 1) == 180 }())
        holds("a half opened gate that is shut again needs its share only", { var s = half(0, .open, 4, from: .shut); return abs((s.needs(.shut, at: 0) ?? 0) - 4) < 1e-3 && s.begin(.shut, at: 0, by: tide, hands: 2) == nil }())
        holds("half set beams are gone once the gate has stood open", { var s = half(0, .brace, 179, from: .barred); for act in [OpeningAct.unbar, .open, .shut, .bar] { _ = work(act, 0, in: &s, .init(hands: 10)) }; return s.now[0].state == .barred && s.needs(.brace, at: 0) == 180 }())
        holds("rubble that fills a gap for a moment does not undo a repair", {
            var s = State()
            _ = s.hit(1, 1); _ = s.begin(.brace, at: 1, by: tide, hands: 10)
            _ = s.step(179) { at, _ in at == 1 ? ten : .init() }
            let a = s.choke(1, true), b = s.choke(1, false)
            return a && b && s.begin(.brace, at: 1, by: tide, hands: 10) == nil && s.now[1].left == 1
        }())
        holds("a beam that only waits for people in the gap stands at once when the rubble is gone and the gap is free", {
            var s = State()
            _ = s.hit(1, 1); _ = s.begin(.brace, at: 1, by: tide, hands: 10)
            _ = s.step(200) { at, _ in at == 1 ? .init(hands: 10, companies: [tide], inWay: true) : .init() }
            _ = s.choke(1, true); _ = s.choke(1, false)
            return s.now[1].state == .broken && s.needs(.brace, at: 1) == 0 && s.begin(.brace, at: 1, by: tide, hands: 10) == nil && s.step(tick) { at, _ in at == 1 ? ten : .init() }.count == 1 && s.now[1].state == .barred
        }())
        s = State(innerLocks: true)
        _ = s.begin(.shut, at: crownGrille, by: tide, hands: 1)
        _ = s.step(1) { at, _ in at == crownGrille ? .init(hands: 1, companies: [tide]) : .init() }
        holds("a falling grille cannot be caught", s.begin(.open, at: crownGrille, by: ember, hands: 8) == .notYet)
        holds("and falls when the one at the rope is gone", s.step(0.9) { _, _ in .init() }.isEmpty && s.step(0.11) { _, _ in .init() }.count == 1 && s.now[crownGrille].state == .shut)
        s = State(innerLocks: true)
        _ = s.begin(.shut, at: crownGrille, by: tide, hands: 1)
        holds("nobody at the rope, nothing falls", s.step(60) { _, _ in .init() }.isEmpty && s.now[crownGrille].state == .open)
        s = half(crownGrille, .open, 45, from: .shut)
        near("a half raised grille with one raider at the winch is let down, seconds", play(&s, 60, crownGrille, until: .shut, { $0.act == .open ? raider : .init(hands: 1, companies: [tide]) }) { _ = $0.help(.open, at: crownGrille, person: 100); _ = $0.begin(.shut, at: crownGrille, by: tide, hands: 1) }, 0.95, 1.1)
        s = State()
        var named = 0, moved = 0
        for t in 0..<600 { _ = s.help(t % 3 == 0 ? .open : .shut, at: Openings.trapdoor, person: 77); for d in s.step(tick, { at, _ in at == Openings.trapdoor ? .init(hands: 1, people: [77]) : .init() }) { named += 1; if !d.back { moved += 1 } } }
        holds("a lid opened a crack and let down again was never open: each end is told as a way back, \(named) times", named > 0 && moved == 0)

        s = State()
        _ = s.hit(1, 0.5)
        s.look(1, by: true, tick: 1)
        _ = work(.brace, 1, in: &s, ten)
        s.look(1, by: true, tick: 2)
        holds("beams set up behind a half beaten gate do not show outside", s.now[1].strength > 0.8 && s.shown(true).now[1].strength == 0.5 && s.seen(1, by: true)!.tick == 2)
        _ = s.hit(1, 0.6)
        s.look(1, by: true, tick: 3)
        holds("nor does it look fallen while they hold", s.now[1].state == .barred && s.shown(true).now[1].strength == 0.5)
        s = State()
        s.tried(0, by: true, tick: 1)
        let bar = s.seen(0, by: true)!.state
        s.put(0, .shut); s.tried(0, by: true, tick: 2)
        holds("who tries again when the bar is off learns that too", bar == .barred && s.seen(0, by: true)!.state == .shut)
        s.look(0, by: true, tick: 3)
        s.look(1, by: true, tick: 3)
        holds("it is told whether the bar is known or only guessed", s.seen(0, by: true)!.sure && !s.seen(1, by: true)!.sure && s.seen(1, by: false)!.sure)
        for order in [[true, false], [false, true]] {
            s = half(0, .unbar, 10, from: .barred)
            _ = s.begin(.unbar, at: 0, by: ember, hands: 2)
            for exact in order { s.look(0, by: true, tick: 9, exact: exact) }
            holds("a look from outside does not wipe one from inside in the same tick, exact first: \(order[0])", s.shown(true).now[0].state == .barred && s.shown(true).now[0].act == .unbar && s.shown(true).now[0].hands == s.now[0].hands)
        }
        s = State(innerLocks: true)
        _ = s.hit(1, 1); s.look(Openings.crownInner, by: true, tick: 1); s.put(1, .barred); s.tried(Openings.crownInner, by: true, tick: 3)
        holds("nobody tries an inner leaf through a shut gate", s.seen(Openings.crownInner, by: true)!.state == .shut && s.seen(Openings.crownInner, by: true)!.tick == 1)
        s = State()
        _ = s.hit(2, 1); _ = s.hit(Openings.eastLeaf, 1); _ = s.choke(2, true)
        holds("rubble in the whole East gate shuts its small leaf too", s.gap(2) == nil && s.standing(2) == 2 && s.gap(Openings.eastLeaf) == nil && s.opensIn(Openings.eastLeaf) == nil && s.standing(Openings.eastLeaf) == 2)
        s = State()
        _ = s.hit(1, 1)
        holds("a grille that is switched off cannot be hit, filled, measured or set", !s.hit(crownGrille, 1) && !s.choke(crownGrille, true) && !s.measure(crownGrille, 0) && { s.put(crownGrille, .shut); return s.gap(1) != nil }())
        s = State()
        _ = s.hit(Openings.westFilling, 1); _ = s.choke(Openings.westFilling, true)
        holds("a filling full of rubble leaves nothing to brace or wall up", s.begin(.brace, at: 0, by: tide, hands: 2) == .noWay && s.begin(.block, at: 0, by: tide, hands: 2) == .noWay)
        s = State()
        s.prepare(1)
        holds("the garrison knows of beams set before the night", s.shown(false).opensIn(1) == 70 && s.shown(false).now[1].beams && s.shown(true).now[1].beams == false)
        s = half(1, .unbar, 12, from: .barred, beams: true)
        s.look(1, by: false, tick: 4)
        holds("its own side is told the same times as the table knows", Openings.plan.indices.allSatisfy { id in s.shown(false).opensIn(id) == s.opensIn(id) || Openings.secret.contains(id) } && OpeningAct.allCases.allSatisfy { s.shown(false).needs($0, at: 1) == s.needs($0, at: 1) })
        holds("no time is told for an order that would be refused", [State(), State(innerLocks: true), half(0, .open, 5, from: .shut), half(Openings.bridge, .lift, 60, from: .open), s].allSatisfy { s in Openings.plan.indices.allSatisfy { id in OpeningAct.allCases.allSatisfy { act in
            var t = s
            let told = s.needs(act, at: id), answer = t.begin(act, at: id, by: 3, hands: 10)
            return (told == nil) == (answer == .noWay || answer == .alreadyDone) && (answer != nil || t.now[id].left == told)
        } } })
    }

    static func sights() {
        var s = State()
        holds("the garrison knows its castle at dusk, but no secret", s.seen[1].allSatisfy { $0.map { $0.exact && $0.tick == 0 && $0.state == s.now[$0.id].state } ?? false || $0 == nil } && s.seen[1].indices.filter { s.seen[1][$0] == nil } == Openings.secret.sorted())
        holds("the attackers know nothing at dusk and are told no bar", s.seen[0].allSatisfy { $0 == nil } && s.shown(true).now.allSatisfy { $0.state != .barred && $0.state != .blocked })
        s.look(0, by: true, tick: 7)
        holds("from outside a barred gate is a shut one", s.seen(0, by: true) == SeenOpening(id: 0, state: .shut, strength: 1, tick: 7))
        s.put(0, .open)
        holds("each side keeps what it saw", s.seen(0, by: true)!.state == .shut && s.seen(0, by: false)!.state == .barred && s.shown(false).now[0].state == .barred)
        _ = s.hit(2, 0.25)
        s.look(2, by: true, tick: 9)
        holds("a scratch is not seen from outside", s.seen(2, by: true)!.strength == 1)
        _ = s.hit(2, 0.25)
        s.look(2, by: true, tick: 9)
        holds("a gate half gone is", s.seen(2, by: true)!.strength == 0.5 && s.shown(true).now[2].strength == 0.5)
        s.look(2, by: true, tick: 10, exact: true)
        holds("who stands behind the gate sees all of it", s.seen(2, by: true)!.state == .barred && s.seen(2, by: true)!.strength == 0.5 && s.seen(2, by: true)!.exact)
        _ = s.begin(.unbar, at: 2, by: 5, hands: 2)
        s.now[2].holder = true
        s.look(2, by: true, tick: 11)
        s.look(2, by: false, tick: 11)
        holds("work and holder are seen from close by only", s.shown(true).now[2].act == nil && s.shown(true).now[2].holder == nil && s.shown(false).now[2].act == .unbar && s.shown(false).now[2].left == s.now[2].left && s.shown(false).now[2].hands == 2 && s.shown(false).now[2].holder == true)
        let enemy = s.shown(true), own = s.shown(false)
        holds("nobody is shown what the other side saw", enemy.seen[1].allSatisfy { $0 == nil } && own.seen[0].allSatisfy { $0 == nil } && s.shown(nil) == s)
        holds("what was read from close by is not forgotten further off", s.seen(2, by: true)!.state == .barred && !s.seen(2, by: true)!.exact && s.seen(2, by: true)!.tick == 11)
        s.put(2, .shut)
        s.look(2, by: true, tick: 12)
        holds("a bar taken off unseen is still believed", s.seen(2, by: true)!.state == .barred)
        s.put(2, .open)
        s.look(2, by: true, tick: 13)
        s.put(2, .shut)
        s.look(2, by: true, tick: 14)
        holds("until the gate was seen open", s.seen(2, by: true)!.state == .shut)
        s.put(2, .barred)
        (s.now[2].strength, s.now[2].face) = (0.7, 0.7)
        _ = s.begin(.brace, at: 2, by: 5, hands: 2)
        s.tried(2, by: true, tick: 15)
        holds("who tries a barred gate from outside learns that it is barred, no more", s.seen(2, by: true) == SeenOpening(id: 2, state: .barred, strength: 1, tick: 15, sure: true))
        s.look(2, by: true, tick: 16)
        holds("and does not have to try again", s.seen(2, by: true)!.state == .barred)
        var hurt = State()
        _ = hurt.hit(4, 0.4)
        hurt.survey(tick: 0)
        holds("the garrison knows damage done before dusk once it is surveyed", hurt.seen(4, by: false)!.strength == hurt.now[4].strength && hurt.seen(Openings.trapdoor, by: false) == nil)
        s.put(0, .blocked)
        s.look(0, by: true, tick: 12)
        _ = s.hit(1, 1)
        _ = s.choke(1, true)
        s.look(1, by: true, tick: 12)
        holds("a walled up gate looks shut, rubble looks like rubble", s.seen(0, by: true)!.state == .shut && s.seen(1, by: true)!.state == .blocked && s.seen(1, by: true)!.strength == 0)
        for attacker in [true, false] {
            var m = State()
            m.put(0, .shut)
            _ = m.begin(.bar, at: 0, by: 12, hands: 2)
            _ = m.step(10) { _, _ in .init(hands: 2, companies: [12]) }
            m.look(0, by: attacker, tick: 5, exact: true)
            let close = m.seen(0, by: attacker)!
            _ = m.step(3) { _, _ in .init(hands: 2, companies: [12]) }
            m.look(0, by: attacker, tick: 6, exact: false)
            let far = m.seen(0, by: attacker)!
            holds("\(attacker ? "attackers" : "garrison"): a glance from afar forgets no work and tells no new work", close.act == .bar && close.read == 5 && far.act == .bar && far.left == close.left && far.hands == close.hands && far.toward == close.toward && far.moved == close.moved && far.kept == close.kept && far.read == 5 && far.tick == 6 && !far.exact)
            m.tried(0, by: attacker, tick: 7)
            holds("pushing on it when it is still shut keeps the work too", m.seen(0, by: attacker)!.act == .bar && m.seen(0, by: attacker)!.read == 5)
            m.put(0, .open)
            m.look(0, by: attacker, tick: 8, exact: false)
            holds("when it looks different the old work is forgotten", m.seen(0, by: attacker)!.act == nil && m.seen(0, by: attacker)!.read == nil && m.seen(0, by: attacker)!.state == .open)
        }
        var k = State(innerLocks: true)
        k.look(Openings.crownGrille, by: true, tick: 3)
        k.look(Openings.crownInner, by: true, tick: 3)
        holds("a shut gate hides what is behind it", k.seen(Openings.crownGrille, by: true) == nil && k.seen(Openings.crownInner, by: true) == nil)
        _ = k.hit(1, 1)
        k.look(Openings.crownGrille, by: true, tick: 4)
        k.look(Openings.crownInner, by: true, tick: 4)
        holds("a fallen one does not", k.seen(Openings.crownGrille, by: true)!.state == .open && k.seen(Openings.crownInner, by: true)!.state == .shut)
        for id in Openings.plan.indices {
            let p = Openings.plan[id], bare = [.bridge, .landing, .stair].contains(p.kind)
            holds("\(p.name) \(id): its bar is read from the inside only", p.reads(false, from: p.at + p.out * 5) && p.reads(true, from: p.kind == .hatch ? p.at + SIMD3(0, 1.6, 0) : p.at - p.out * 5) && p.reads(true, from: p.kind == .hatch ? p.at - SIMD3(0, 2, 0) : p.at + p.out * 5) == bare)
        }
        let lid = Openings.plan[Openings.trapdoor], old = Openings.plan[Openings.storeDoor]
        holds("who stands at the trapdoor sees it, on the feet or at eye height", lid.standInside.allSatisfy { p in [Float(-0.05), 1.6].allSatisfy { lid.admits(p + SIMD3(0, $0, 0)) } })
        holds("nobody sees it from the floor above, the cellar, the way below or outside", ![SIMD3<Float>(-15.87, 21.9, -79.64), SIMD3(-15.87, 23.5, -79.64), SIMD3(-14.9, 19.6, -75.5), SIMD3(-17.86, 15.3, -79.64), SIMD3(-22.5, 19.6, -79.64), SIMD3(-15.87, 10, -79.64)].contains { lid.admits($0) })
        holds("the store door is seen from both of its rooms only", (old.standInside + old.standOutside).allSatisfy { old.admits($0) } && !old.admits(SIMD3(-14.9, 23.5, -76.2)) && old.standInside.allSatisfy { Openings.cellar.holds($0) } && old.standOutside.allSatisfy { Openings.store.holds($0) })
        holds("every other opening is seen from anywhere", Openings.plan.allSatisfy { p in p.id == lid.id || p.id == old.id || p.admits(SIMD3(500, 90, 500)) })
        for (name, room) in [("old_store", Openings.store), ("cellar", Openings.cellar)] {
            guard let r = rows("room")[name] else { holds("\(name) is in world.places", false); continue }
            let low = SIMD3<Float>(r[0] - r[5] / 2, r[1], r[2] - r[6] / 2), high = SIMD3<Float>(r[0] + r[5] / 2, room.high.y, r[2] + r[6] / 2)
            near("\(name) lies where the world has it, metres off, less than half the wall between the rooms", max(simd(low, room.low), simd(high, room.high)), 0, 0.3)
        }
        for id in Openings.plan.indices where Openings.plan[id].job(.bar) != nil && !Openings.plan[id].lock {
            var a = State(), b = State()
            a.put(id, .barred)
            b.put(id, .shut)
            _ = b.begin(.bar, at: id, by: 4, hands: 2)
            for k in [id] + Openings.chain[id] { a.look(k, by: true, tick: 5); b.look(k, by: true, tick: 5) }
            var x = a.shown(true), y = b.shown(true)
            holds("\(Openings.plan[id].name) \(id): two nights that differ in one bar look the same and answer the same", x == y && OpeningAct.allCases.allSatisfy { x.begin($0, at: id, by: 30, hands: 2) == y.begin($0, at: id, by: 30, hands: 2) } && x == y)
        }
    }

    static func measured() {
        var s = State()
        holds("a measured strength is written as it is, never above 1 without beams", !s.measure(0, 0.4) && s.now[0].strength == 0.4 && !s.measure(0, 5) && s.now[0].strength == 1 && s.now[0].state == .barred)
        s.prepare(0)
        holds("a gate braced before the night may reach 2", s.now[0].beams && !s.measure(0, 5) && s.now[0].strength == 2)
        holds("a prepared gate answers that it is braced", s.begin(.brace, at: 0, by: 0, hands: 2) == .alreadyDone)
        holds("a measure keeps the work that is under way", s.begin(.unbar, at: 0, by: 3, hands: 2) == nil && !s.measure(0, 0.7) && s.now[0].act == .unbar && s.now[0].companies == [3])
        holds("a gate measured at nothing falls once", s.measure(0, 0) && s.now[0].state == .broken && s.now[0].act == nil && !s.measure(0, 0))
        holds("a measure never raises a fallen gate", !s.measure(0, 1) && s.now[0].state == .broken && s.now[0].strength == 0)
        holds("a bridge and a landing measured at nothing are gone", s.measure(Openings.bridge, 0) && s.now[Openings.bridge].state == .gone && s.measure(Openings.landing, 0) && s.now[Openings.landing].state == .gone)
        holds("a measure does not open a West gate that is stopped up", { var t = State(); t.put(0, .blocked); return !t.measure(0, 0) && t.now[0].state == .blocked && t.gap(0) == nil }())
        holds("numbers without sense change nothing", { var t = State(); let b = t; return !t.measure(1, .nan) && !t.measure(1, .infinity) && !t.measure(-1, 0) && !t.measure(99, 0) && t == b }())
        for rubble in [false, true] {
            var t = State(), shut = 0, seenShut = 0
            _ = t.hit(1, 1)
            t.look(1, by: true, tick: 0)
            _ = t.begin(.brace, at: 1, by: 20, hands: 2)
            for k in 1...(181 * 60) {
                for d in t.step(tick, { _, _ in .init(hands: 2) }) where d.act == .brace { _ = t.measure(d.id, rubble ? 0 : 0.3) }
                t.look(1, by: true, tick: k)
                if t.gap(1) == nil { shut += 1 }
                if t.seen(1, by: true)!.state != .broken { seenShut += 1 }
            }
            holds(rubble ? "with rubble in the gate nobody ever sees or meets a shut gate" : "without rubble the gate stands with the measured strength, seen from outside the same tick as shut and half gone", rubble ? shut == 0 && seenShut == 0 && t.now[1].state == .broken && t.now[1].strength == 0 : shut > 0 && shut == seenShut && t.now[1].state == .barred && t.now[1].strength == 0.3 && t.seen(1, by: true)!.strength == 0.5 && t.seen(1, by: true)!.state == .shut)
        }
        var u = State()
        _ = u.hit(1, 1)
        _ = u.begin(.brace, at: 1, by: 20, hands: 2)
        _ = u.step(180) { _, _ in .init(hands: 2) }
        holds("rubble shuts a fallen gate, stops the repair, and gives the gap back when it is gone", {
            var t = State()
            _ = t.hit(1, 1)
            _ = t.begin(.brace, at: 1, by: 20, hands: 2)
            let full = t.choke(1, true) && t.now[1] == Opening.Now(state: .blocked, strength: 0, face: 0) && t.gap(1) == nil && t.standing(1) == 1
            let idle = t.begin(.brace, at: 1, by: 20, hands: 2) == .noWay && !t.hit(1, 5) && !t.measure(1, 0.05) && !t.choke(1, true)
            return full && idle && t.choke(1, false) && t.now[1].state == .broken && t.gap(1) != nil && t.begin(.brace, at: 1, by: 20, hands: 2) == nil
        }())
        holds("rubble cannot shut a gate that stands, nor undo a West gate walled up on purpose", { var t = State(); t.put(0, .blocked); let b = t; return !t.choke(1, true) && !t.choke(0, false) && !t.choke(99, true) && t == b }())
        holds("a beam never makes a prepared gate weaker", { var t = State(); t.prepare(1); _ = t.begin(.brace, at: 1, by: 20, hands: 2); _ = t.measure(1, 2); _ = t.step(180) { _, _ in .init(hands: 2) }; return t.now[1].strength == 2 }())
        holds("a repair refused for rubble can be ordered again", u.measure(1, 0) && u.begin(.brace, at: 1, by: 20, hands: 2) == nil && u.now[1].left == 180)
    }

    static func nights() {
        func night(_ seed: UInt64, cut: Int?) -> (State, Bool) {
            var x = seed, s = State(innerLocks: seed % 2 == 0), ok = true, was = true
            func roll(_ n: Int) -> Int { x = x &* 6364136223846793005 &+ 1442695040888963407; return Int((x >> 33) % UInt64(n)) }
            for t in 0..<20_000 {
                let id = roll(Openings.plan.count), act = OpeningAct.allCases[roll(OpeningAct.allCases.count)]
                if roll(4) == 0 { _ = s.begin(act, at: id, by: roll(24), hands: roll(6)) }
                if roll(9) == 0 { _ = s.help(act, at: id, person: UInt32(roll(4000))) }
                if roll(9) == 0 { _ = s.hit(id, Float(roll(100)) / 400) }
                if roll(25) == 0 { _ = s.choke(id, roll(2) == 0) }
                if roll(60) == 0 { s.prepare(id) }
                if roll(25) == 0 { _ = s.measure(id, Float(roll(50)) / 20) }
                if roll(5) == 0 { s.look(id, by: roll(2) == 0, tick: t, exact: [nil, false, true][roll(3)]) }
                let hands = roll(12), way = roll(3) == 0, held = roll(2) == 0
                _ = s.step(1) { _, _ in .init(hands: hands, inWay: way, held: held, struck: way && held) }
                for p in Openings.plan {
                    let open = { (id: Int) in s.now[id].state == .open || s.now[id].state == .broken }
                    if p.id == Openings.eastLeaf { continue }
                    let inner = [1: [11, 18], 4: [12, 19]][p.id] ?? [], ways = [p.id] + ([0: [17], 2: [10]][p.id] ?? [])
                    let through = ways.contains { open($0) && !($0 == Openings.eastLeaf && s.now[p.id].state == .blocked) }
                    ok = ok && (s.gap(p.id) != nil) == (inner.allSatisfy(open) && through)
                    ok = ok && s.now[p.id].kept.allSatisfy { k in k.left >= 0 && (s.now[p.id].state == .blocked || p.job(k.act)!.from.contains(s.now[p.id].state)) }
                }
                ok = ok && (s.gap(Openings.eastLeaf) != nil) == ([.open, .broken].contains(s.now[Openings.eastLeaf].state) && s.now[2].state != .blocked) && s.now.allSatisfy { $0.asked.isEmpty }
                ok = ok && s.now.allSatisfy { $0.strength.isFinite && $0.strength >= 0 && $0.strength <= ($0.beams ? 2 : 1) && (!$0.beams || $0.state == .barred) && $0.left.isFinite && $0.left >= 0 && ($0.act != nil || $0.left == 0) && (0...1).contains($0.face) && (0...1).contains($0.moved) && ($0.toward != nil || $0.moved == 0) }
                if !ok, was { print("note night \(seed), step \(t), \(act) at \(id): \(s.now.filter { !(0...1).contains($0.face) || !(0...1).contains($0.moved) || $0.strength > ($0.beams ? 2 : 1) || $0.toward == nil && $0.moved != 0 || $0.beams && $0.state != .barred || !$0.kept.isEmpty })") }
                was = ok
                if t == cut { s = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(s)) }
            }
            return (s, ok)
        }
        var ok = true, same = true
        for seed in 1...20 as ClosedRange<UInt64> {
            let a = night(seed, cut: nil), b = night(seed, cut: Int(seed) * 13), c = night(seed, cut: 7_000 + Int(seed) * 311)
            ok = ok && a.1; same = same && a.0 == b.0 && a.0 == c.0
        }
        holds("20 wild nights: no way past a standing part, numbers stay sound", ok)
        holds("20 wild nights: saved and loaded in the middle, the same end", same)
        var s = State(innerLocks: true)
        for p in Openings.plan { if let job = p.jobs.first(where: { $0.from.contains(s.now[p.id].state) }) { _ = s.begin(job.act, at: p.id, by: 0, hands: 2) } }
        holds("everything but the West filling is at work for the clock", s.now.filter { $0.act != nil }.count == Openings.plan.count - 1)
        var clock = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &clock)
        let from = Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9
        for _ in 0..<100_000 { _ = s.step(0) { _, _ in .init(hands: 8, held: true) } }
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &clock)
        near("one step, microseconds", Float((Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9 - from) * 10), 0, 20)
        for id in Openings.plan.indices { s.look(id, by: true, tick: 1, exact: true) }
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &clock)
        let start = Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9
        var n = 0
        for k in 0..<100_000 { n += s.shown(k % 2 == 0).now.count }
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &clock)
        near("what one side is shown, microseconds", Float((Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9 - start) * 10), 0, 20)
        holds("every row is shown", n == 100_000 * Openings.plan.count)
    }

    static func timber() {
        for (id, cut, lay, least) in [(Openings.crownDeck, Float(540), Float(1350), 4), (Openings.eastDeck, 225, 560, 3)] {
            let p = Openings.plan[id], party = { (act: OpeningAct, held: Bool, more: Int) in { (at: Int, job: Opening.Job) -> Opening.Around in at == id && job.act == act ? .init(hands: least + more, companies: [3], held: held) : .init() } }
            func order(_ act: OpeningAct, _ s: inout State) -> Reason? { s.begin(act, at: id, by: 3, hands: least) }
            let fresh = State()
            holds("\(p.name) lies at dusk, everybody known to pass does, and both sides know it", fresh.now[id].state == .open && p.passes.allSatisfy { fresh.lets($0, through: id) && fresh.perSecond(id, $0) > 0 } && fresh.seen(id, by: false)!.exact && fresh.opensIn(id) == 0)
            holds("\(p.name): nobody lifts, bars or shuts it", [OpeningAct.lift, .open, .shut, .bar, .unbar, .brace, .block, .clear, .burn].allSatisfy { var s = fresh; return order($0, &s) == .noWay && fresh.needs($0, at: id) == nil })
            holds("\(p.name): a deck that lies cannot be laid", { var s = fresh; return order(.lay, &s) == .alreadyDone }())
            holds("\(p.name): laying is slower than cutting", lay > cut && fresh.needs(.cut, at: id) == cut)
            var s = fresh
            holds("\(p.name): too few never cut it", order(.cut, &s) == nil && run(&s, 2000, party(.cut, false, -1)) == nil && s.now[id].left == cut)
            for company in [0, 11, 12, 23] {
                s = fresh
                _ = s.begin(.cut, at: id, by: company, hands: least)
                near("\(p.name): company \(company) cuts it, with people on it, seconds", run(&s, 2000) { at, _ in at == id ? .init(hands: least, companies: [company], inWay: true) : .init() } ?? -1, cut - 0.1, cut + 0.2)
            }
            holds("\(p.name): cut, nobody passes and there is nothing to strike", s.now[id].state == .gone && s.gap(id) == nil && s.standing(id) == nil && !s.hit(id, 1) && !s.measure(id, 1) && order(.cut, &s) == .alreadyDone && s.opensIn(id) == lay && s.needs(.lay, at: id) == lay)
            s.look(id, by: true, tick: 9)
            holds("\(p.name): the other side sees that it is gone", s.seen(id, by: true)!.state == .gone && s.shown(true).gap(id) == nil)
            var one = s
            holds("\(p.name): who does not hold both ends never lays it", order(.lay, &one) == nil && run(&one, 3000, party(.lay, false, 6)) == nil && one.now[id].left == lay && one.now[id].idle)
            holds("\(p.name): laid again it takes its time, bears, and is whole", order(.lay, &s) == nil && { let t = run(&s, 3000, party(.lay, true, 0)) ?? -1; return abs(t - lay) < lay * 0.002 }() && s.now[id].state == .open && s.now[id].strength == 1 && s.gap(id) != nil)
            s = fresh
            _ = order(.cut, &s)
            _ = run(&s, cut / 2, party(.cut, false, 0))
            holds("\(p.name): half cut it still bears", s.gap(id) != nil && abs(s.now[id].left - cut / 2) < 0.1)
            _ = s.step(tick) { _, _ in .init() }
            var mend = s
            holds("\(p.name): half cut it is mended in half the time", abs(mend.needs(.lay, at: id)! - lay / 2) < 0.3 && order(.lay, &mend) == nil && run(&mend, 3000, party(.lay, false, 0)) == nil && { let t = run(&mend, 3000, party(.lay, true, 0)) ?? -1; return abs(t - lay / 2) < 0.4 }() && mend.now[id].state == .open && mend.needs(.cut, at: id) == cut)
            for _ in 0..<600 { _ = s.step(1) { _, _ in .init() } }
            holds("\(p.name): a cut left alone stays where it is", abs(s.needs(.cut, at: id)! - cut / 2) < 0.1 && order(.cut, &s) == nil && abs((run(&s, 2000, party(.cut, false, 0)) ?? -1) - cut / 2) < 0.3)
            s = fresh
            holds("\(p.name): fire weakens it, then takes it, once", !s.measure(id, 0.3) && s.gap(id) != nil && s.now[id].strength == 0.3 && s.measure(id, 0) && s.now[id].state == .gone && !s.measure(id, 0))
            holds("\(p.name): burnt it can be laid again and burn again", order(.lay, &s) == nil && run(&s, 3000, party(.lay, true, 0)) != nil && s.now[id].strength == 1 && s.measure(id, 0) && s.now[id].state == .gone)
            s = fresh
            _ = order(.cut, &s)
            _ = run(&s, 60, party(.cut, false, 0))
            holds("\(p.name): fire ends the work of those who cut it", s.measure(id, 0) && s.now[id].act == nil && s.now[id].companies.isEmpty)
            s = fresh
            _ = order(.cut, &s)
            _ = run(&s, 100, party(.cut, false, 0))
            var copy = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(s))
            let a = run(&s, 2000, party(.cut, false, 0)), b = run(&copy, 2000, party(.cut, false, 0))
            holds("\(p.name): saved half way it goes on the same", s == copy && a == b && a != nil)
            for other in Openings.plan where other.id != id { holds("\(p.name): \(other.name) \(other.id) does not change with it", s.now[other.id] == fresh.now[other.id]) }
        }
    }

    static func arches() {
        for id in [Openings.inlet, Openings.inletInner, Openings.outlet] {
            let p = Openings.plan[id], one = { (at: Int, job: Opening.Job) -> Opening.Around in at == id && job.act == .saw ? .init(hands: 1, people: [9]) : .init() }
            var s = State()
            holds("\(p.name): barred at dusk, only a person fits", s.now[id].state == .barred && s.gap(id) == nil && p.passes == [.man])
            holds("\(p.name): sawing is ordered", s.help(.saw, at: id, person: 9) == nil)
            holds("\(p.name): half sawn it stops, and the cut stays", run(&s, 300, one) == nil && { for _ in 0..<600 { _ = s.step(1) { _, _ in .init() } }; return abs(s.needs(.saw, at: id)! - 300) < 1 }())
            s.look(id, by: false, tick: 3, exact: false)
            holds("\(p.name): from afar the cut does not show", s.seen(id, by: false)!.act != .saw)
            _ = s.help(.saw, at: id, person: 9)
            near("\(p.name): the rest takes the rest, seconds", run(&s, 700, one) ?? -1, 298, 302)
            holds("\(p.name): sawn through, one at a time gets in, no horse", s.lets(.man, through: id) && !s.lets(.horse, through: id) && s.perSecond(id, .man) > 0 && s.perSecond(id, .man) < 1)
            print(String(format: "note %.2f people a second through ", s.perSecond(id, .man)) + p.name + ", dry")
            holds("\(p.name): one person mends it with timber in six minutes, and the saw begins anew", s.help(.brace, at: id, person: 12) == nil && abs((run(&s, 400) { _, _ in .init(hands: 1) } ?? -1) - 360) < 1 && s.gap(id) == nil && s.needs(.saw, at: id) == 600)
            s = State()
            if id == Openings.inletInner {
                near("\(p.name): unlocked and opened from inside, seconds", { let a = work(.unbar, id, in: &s, .init(hands: 1))!; return a + work(.open, id, in: &s, .init(hands: 1))! }(), 8.9, 9.2)
                holds("\(p.name): open it lets people through, and shuts again", s.lets(.man, through: id) && work(.shut, id, in: &s, .init(hands: 1)) != nil && s.gap(id) == nil)
            } else {
                holds("\(p.name): fixed, nobody opens it", s.needs(.open, at: id) == nil && s.needs(.unbar, at: id) == nil && s.opensIn(id) == nil)
            }
            s = State()
            holds("\(p.name): water or a blow can tear it out", s.measure(id, 0) && s.lets(.man, through: id))
        }
        var s = State()
        _ = s.measure(Openings.inlet, 0)
        holds("the inner grating of the inlet still holds when the outer is gone", s.lets(.man, through: Openings.inlet) && !s.lets(.man, through: Openings.inletInner))
        let row = [Openings.inlet, Openings.stopBoards, Openings.inletInner].map { Openings.plan[$0] }
        holds("the stop boards lie between the two gratings and are worked from the castle side", row[0].at.x < row[1].at.x && row[1].at.x < row[2].at.x && row[1].jobs.allSatisfy { $0.place == .inside } && row[1].standInside.allSatisfy { $0.x > row[1].at.x })
        let sluice = Openings.plan[Openings.takeOff]
        holds("the take-off sluice faces up the ditch", -sluice.out.x * 1.5 - sluice.out.z * 1.3 > 1.98)
        for id in [Openings.takeOff, Openings.stopBoards] {
            let name = Openings.plan[id].name
            s = State()
            holds("\(name): open at dusk, so the stream runs", s.now[id].state == .open && s.gap(id) != nil)
            holds("\(name): shut and opened again by one person", work(.shut, id, in: &s, .init(hands: 1)) != nil && s.gap(id) == nil && work(.open, id, in: &s, .init(hands: 1)) != nil && s.gap(id) != nil)
        }
        s = State()
        for id in [Openings.millSlot, Openings.dungHatch] { holds("\(Openings.plan[id].name): slot open and hatch barred at dusk, cannot be sawn, a person fits", s.now[id].state == (id == Openings.millSlot ? .open : .barred) && s.needs(.saw, at: id) == nil && s.measure(id, 0) && s.perSecond(id, .man) > 0) }
    }

    static func main() {
        if trial { shape(); ground(); timber(); arches(); print(bad == 0 ? "OPENINGS PASS" : "OPENINGS FAIL \(bad)"); exit(bad == 0 ? 0 : 1) }
        shape()
        ground(); rates(); parts(); locks(); labour(); crews(); stubborn(); sights(); measured(); nights()
        print(bad == 0 ? "OPENINGS PASS" : "OPENINGS FAIL \(bad)")
        exit(bad == 0 ? 0 : 1)
    }
}
