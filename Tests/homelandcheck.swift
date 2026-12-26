import Foundation

typealias Spot = Site.Spot
nonisolated(unsafe) var failures = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") {
    print(ok ? "ok  " : "FAIL", name, note)
    if !ok { failures += 1 }
}
func night(_ seed: UInt64, _ on: Bool = true) -> Siege.Start {
    var s = Siege.Start()
    s.seed = seed
    s.options.orderDelay = 1
    s.tuning.homeland = on
    return s
}
func game(_ seed: UInt64, _ on: Bool = true, _ shape: (inout Siege.Start) -> Void = { _ in }) -> (Siege, Knowledge) {
    var n = night(seed, on)
    shape(&n)
    let k = Knowledge()
    return (Siege(n, modules: [k]), k)
}
let outer = Site.zones.filter { !$0.inside }.map(\.id), high = [19, 20, 21]
let grid = (0..<Siege.Ground.columns * Siege.Ground.rows).map(Siege.Ground.spot)

func start() {
    let (s, k) = game(1), (_, off) = game(1, false), own = s.units.filter { !$0.attacker }.map(\.id), host = s.units.filter(\.attacker).map(\.id)
    check("1 the host starts exactly as without the switch", host.allSatisfy { k.company($0) == off.company($0) && k.places($0).isEmpty } && k.side(true) == off.side(true) && k.places(side: true).isEmpty)
    let known = outer.filter { !high.contains($0) }, c = k.company(own[0]), was = off.company(own[0])
    check("1 every garrison company knows the near valley", own.allSatisfy { i in known.allSatisfy { k.company(i).area($0)?.note.measured == true && k.company(i).look(Site.zones[$0].at) == .near } })
    let share = { (c: Chart) in Double(grid.filter { Siege.ring($0) == 0 && c.look($0) == .near }.count) / Double(grid.filter { Siege.ring($0) == 0 }.count) * 100 }
    check("1 more ground known outside the walls than before", share(c) > share(was), String(format: "%.0f %% near against %.0f %%", share(c), share(was)))
    let fresh = c.areas.filter { was.area($0.id) == nil }, out = c.areas.filter { !Site.zones[$0.id].inside && !high.contains($0.id) }, huts = c.houses.filter { $0.usable != nil }
    check("1 what is new is dated before the night, and nothing is said of tonight", fresh.allSatisfy { $0.note.seenAt == -3600 } && out.allSatisfy { $0.holder == nil && $0.heldAt == -1 && $0.shutAt == -3600 && $0.shut == false }
          && !huts.isEmpty && huts.allSatisfy { $0.readAt == -3600 && $0.holder == nil }, "places new \(fresh.map(\.id)), seen from the walls before \(was.areas.filter { !Site.zones[$0.id].inside }.map(\.id)), houses \(huts.map(\.id))")
    let shown = high.filter { c.look(Site.zones[$0].at) == .near && was.look(Site.zones[$0].at) != .near }
    check("1 nothing of the high paths leaks to all", shown.isEmpty, "seen from the walls anyway: \(high.filter { was.look(Site.zones[$0].at) != .never })")
    let hunt = Set(s.units.indices.filter { !k.hunters($0).isEmpty }), n = hunt.reduce(0) { $0 + k.hunters($1).count }
    check("1 six to ten named hunters in one or two companies", (6...10).contains(n) && (1...2).contains(hunt.count) && Set(hunt.flatMap { k.hunters($0).map(\.name) }).count == n, "\(n) in \(hunt.sorted())")
    let guide = hunt.min()!, plain = own.first { !hunt.contains($0) }!
    check("1 mountain paths: hunters' company yes, others and commander no", !k.places(guide, .mountainPath).isEmpty && k.places(plain, .mountainPath).isEmpty && k.places(side: false, .mountainPath).isEmpty, "\(k.places(guide, .mountainPath).count) places")
    let stands = k.places(plain, .stand)
    check("1 captains know stands with ranges, and ambush places", stands.count == 5 && stands.allSatisfy { !$0.reaches.isEmpty && $0.reaches[0].metres > 5 } && k.places(plain, .ambush).count > 2, stands.map { "\($0.name) \(Int($0.reaches[0].metres)) m to wall \($0.reaches[0].wall)" }.joined(separator: ", "))
    check("1 range to a known stand", k.range(plain, to: Spot(2, 31), wall: 0).map { abs($0 - 30) < 0.01 } == true && k.range(plain, to: Spot(-100, -100), wall: 0) == nil && k.range(host[0], to: Spot(2, 31), wall: 0) == nil)
    k.alone(9000, of: plain, at: Site.zones[11].at, eye: 3)
    check("1 a lone man knows roads and farms, not the captain's places", !k.places(man: 9000, .road).isEmpty && k.places(man: 9000, .stand).isEmpty && k.places(man: 9000, .ambush).isEmpty)
    check("1 no passage and no mine in today's Site", k.homeland.places.allSatisfy { $0.kind != .passage && $0.kind != .mine })
    let (_, r) = game(2) { n in n.arrivals[12] = Siege.Arrival(at: 0.5, from: Site.buildings[6].at); n.arrivals[13] = Siege.Arrival(at: 700, from: Spot(8, -140)) }
    check("1 relief from outside knows nothing, men already posted outside do", r.places(13).isEmpty && r.company(13).areas.isEmpty && r.hunters(13).isEmpty && !r.places(12).isEmpty && r.company(12).areas.count > 10)
    let (_, off2) = game(2, false)
    check("1 off: no homeland anywhere", off2.state.home == nil && off2.places(12).isEmpty && off2.hunters(12).isEmpty)
}

func deaths() {
    let (s, k) = game(3)
    while s.clock < 3 { s.tick() }
    let i = s.units.indices.first { !k.hunters($0).isEmpty }!, other = s.units.indices.first { !s.units[$0].attacker && k.hunters($0).isEmpty }!
    let path = k.places(i, .mountainPath).first { !$0.line.isEmpty }!, two = k.places(i, .mountainPath).last { !$0.line.isEmpty && $0.id != path.id }!
    func knows(_ c: Chart, _ p: Homeland.Place) -> Bool { p.line.allSatisfy { c.look($0) == .near } }
    check("2 the path is in his head, not on the company's map", !knows(k.company(i), path) && !k.guide(other, path.id, by: k.hunters(i)[0].id))
    check("2 he shows it: now the company has it", k.guide(i, path.id, by: k.hunters(i)[0].id) && knows(k.company(i), path) && !knows(k.company(i), two))
    check("2 told to another company and to the commander", k.share(path.id, from: i, to: other) && k.share(path.id, from: i, to: nil) && knows(k.company(other), path) && knows(k.side(false), path))
    check("2 no telling the enemy", !k.share(path.id, from: i, to: 0))
    let lone = k.hunters(i)[0]
    k.depart([5000], from: false, at: s.post(false))
    let sent = k.send(lone.id, as: 5000) && knows(k.scout(5000)!, two) && !k.hunters(i).contains(lone)
    _ = k.deliver([5000], at: s.clock)
    check("2 sent as a scout he uses his paths, comes home, and has told nothing by that alone", sent && k.hunters(i).contains(lone) && !knows(k.side(false), two))
    k.depart([5001], from: false, at: s.post(false))
    _ = k.send(lone.id, as: 5001)
    k.fallen(5001)
    check("2 he falls outside: gone", !k.hunters(i).contains { $0.id == lone.id })
    var save = s.whole
    let left = k.hunters(i).count
    save.units[i].hp = 0.02
    let k2 = Knowledge(), t = Siege(save, modules: [k2])
    k2.state = k.state
    for _ in 0..<70 { t.tick() }
    let some = k2.hunters(i).count, after = k2.places(i, .mountainPath).map(\.id)
    check("2 the company bleeds, hunters die, what they told remains", left > some && k2.places(other, .mountainPath).map(\.id) == [path.id] && (some > 0 || after == [path.id]), "\(left) before, \(some) after")
}

func host() {
    let (s, k) = game(4), (_, b) = game(4)
    while s.clock < 5 { s.tick() }
    let taker = 3, own = s.units.first { !$0.attacker }!.id, before = k.company(taker), got = k.capture(from: own, by: taker), now = k.company(taker)
    let inside = grid.filter { Siege.ring($0) > 0 && before.look($0) == .never && now.look($0) != .never }.count
    check("3 a captured map gives the host a part, nothing inside the walls", !got.isEmpty && got.count <= k.homeland.places.count / 4 && inside == 0 && k.places(taker).map(\.id).sorted() == got.sorted() && now != before, "\(got.count) of \(k.homeland.places.count) places")
    check("3 the rest of the host does not have it yet", k.places(taker + 1).isEmpty && k.places(side: true).isEmpty)
    check("3 it can be told to the general", k.share(got[0], from: taker, to: nil) && k.places(side: true).map(\.id) == [got[0]])
    check("3 never by itself", (0..<12).allSatisfy { b.places($0).isEmpty })
}

func saved() {
    let (s, k) = game(6)
    while s.clock < 200 { s.tick() }
    let i = s.units.indices.first { !k.hunters($0).isEmpty }!
    k.guide(i, k.places(i, .mountainPath)[0].id, by: k.hunters(i)[0].id)
    let data = try! s.save(), k2 = Knowledge(), t = try! Siege(resuming: data, modules: [k2]), same = k2.state == k.state
    let k3 = Knowledge(), u = try! Siege(resuming: data, modules: [k3])
    for _ in 0..<3600 { s.tick(); t.tick(); u.tick() }
    check("4 saved and continued: same night, same hunters", same && t.units == u.units && k2.state == k3.state && s.units == t.units && k.state == k2.state)
}

func data() {
    func load(_ p: String) -> Data? { FileManager.default.contents(atPath: "Build/Form/" + p) }
    guard let front = load("front-14/front-14.json"), let mine = load("mine-14/mine-14.json"), let holes = load("tunnels-14/tunnels-14.json"), let h = Homeland.read(front: front, mine: mine, tunnels: holes) else { return check("5 the new land can be read", false) }
    func n(_ k: Homeland.Kind) -> Int { h.places.filter { $0.kind == k }.count }
    check("5 the new land can be read", n(.road) == 11 && n(.ford) == 4 && n(.forestPath) == 3 && n(.stand) == 16 && n(.ambush) == 6 && n(.lookout) == 4, "roads \(n(.road)), fords \(n(.ford)), farms and marks \(n(.farm)), forest paths \(n(.forestPath)), stands \(n(.stand)), ambushes \(n(.ambush)), lookouts \(n(.lookout)), passages \(n(.passage))")
    let m = h.places.filter { $0.kind == .mine }
    check("5 the mine is only a rumour without a place", m.count == 1 && m[0].at == nil && m[0].line.isEmpty && m[0].rank == .rumour)
    var tree = try! JSONSerialization.jsonObject(with: holes) as! [String: Any], all = tree["passages"] as! [[String: Any]]
    check("5 a passage not marked as in use stays unknown", n(.passage) == 0)
    all[1]["in_use"] = true
    tree["passages"] = all
    let g = Homeland.read(front: front, mine: mine, tunnels: try! JSONSerialization.data(withJSONObject: tree))!, k = Knowledge()
    k.homeland = g
    let s = Siege(night(7), modules: [k]), own = s.units.indices.filter { !s.units[$0].attacker }
    check("5 a marked passage: only the commander has it", k.places(side: false, .passage).map(\.name) == ["\(all[1]["id"]!)"] && own.allSatisfy { k.places($0, .passage).isEmpty })
    check("5 the mine rumour: one old captain only", own.filter { !k.places($0, .mine).isEmpty }.count == 1 && k.places(side: false, .mine).isEmpty)
}

@main struct Check {
    static func main() {
        start()
        deaths()
        host()
        saved()
        data()
        if failures > 0 { print("\(failures) failed"); exit(1) }
    }
}
