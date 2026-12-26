import Foundation

typealias Spot = Site.Spot
nonisolated(unsafe) var failures = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") {
    print(ok ? "ok  " : "FAIL", name, note)
    if !ok { failures += 1 }
}
func game(_ seed: UInt64, _ on: Bool, _ real: Bool = false) -> (Siege, Knowledge) {
    var n = Siege.Start()
    n.seed = seed
    n.options.orderDelay = 1
    n.tuning.scouts = on
    if real { (n.hosts, n.machines) = ([18, 12], [3, 2]); n.tuning.reserves = [12, 8] }
    let k = Knowledge()
    return (Siege(n, modules: [k]), k)
}

func walk(_ seeds: ClosedRange<UInt64>) {
    for seed in seeds {
        let (s, k) = game(seed, true)
        var line = "", bare = true, off = 0, jump = 0.0, was: [Int: Spot] = [:], told: [Int: Double] = [:]
        while s.clock < 1500 {
            let homes = Set(k.scouting!.parties.filter(\.told).map(\.id))
            s.tick()
            for w in s.walkers {
                if !s.walkable(w.at, true) || Siege.ring(w.at) > 0 { off += 1 }
                if let o = was[w.id] { jump = max(jump, hypot(o.x - w.at.x, o.z - w.at.z)) }
                was[w.id] = w.at
            }
            for p in k.scouting!.parties where p.told && !homes.contains(p.id) { told[p.id] = s.clock }
            let c = k.side(true)
            if told.isEmpty, !k.scouting!.parties.flatMap(\.men).contains(where: { $0.handing != nil }), c.areas.contains(where: { $0.note.by >= 201_000 }) || c.openings.contains(where: { $0.note.by >= 201_000 }) || c.stretches.contains(where: { $0.note.by >= 201_000 }) { bare = false }
        }
        for p in k.scouting!.parties { line += " \(p.name): \(p.told ? "news at \(Int(told[p.id]!)) s" : "none") back \(p.men.filter(\.back).count) lost \(p.men.filter { !$0.alive }.count);" }
        let got = k.side(true), brought = got.areas.filter { $0.note.by >= 201_000 }.count + got.openings.filter { $0.note.by >= 201_000 }.count + got.stretches.filter { $0.note.by >= 201_000 }.count
        check("1 seed \(seed) scouts walk on open ground, tell only at home", off == 0 && jump < 2.6 && bare && k.scouting!.parties.count == 3, "off \(off) jump \(String(format: "%.2f", jump)) bare \(bare);" + line + " notes from them now \(brought)")
        for n in s.night.notices where n.attacker && n.words.contains("couts") { print("     ", Int(n.at), n.words) }
    }
}

func lost() {
    let (a, ka) = game(21, true), (b, kb) = game(21, false)
    var same = true, tried = false
    while a.clock < 900 {
        if a.night.ticks == 120 * 60 {
            var all = ka.scouting!
            for p in all.parties.indices { for m in all.parties[p].men.indices { ka.fallen(all.parties[p].men[m].id); all.parties[p].men[m].alive = false } }
            ka.scouting = all
            tried = true
        }
        a.tick(); b.tick()
        if a.units != b.units || a.night.dispatches != b.night.dispatches || ka.side(true) != kb.side(true) || a.night.contacts != b.night.contacts { same = false; break }
    }
    check("2 all killed after 2 minutes: the night goes as if none had been sent", same && tried, "compared \(Int(a.clock)) s")
    while a.clock < 2400, !ka.scouting!.parties.allSatisfy(\.over) { a.tick() }
    check("2 the general is told that they did not come back", a.night.notices.filter { $0.words.contains("have not come back") }.count == 3)
}

func twins(_ on: Bool) {
    struct Pair { let name: String; let seed: UInt64; let change: (inout Siege.Save) -> Void }
    let pairs = [Pair(name: "Pass gate stands open", seed: 31) { $0.night.gates[4] = 0 }, Pair(name: "Water gate worn", seed: 32) { $0.night.gates[5] = 0.4 },
                 Pair(name: "north wall fallen", seed: 33) { $0.night.sections[7] = 0 }, Pair(name: "Upper stream shut", seed: 34) { $0.night.shut[9] = 1e9 },
                 Pair(name: "High pasture shut", seed: 35) { $0.night.shut[7] = 1e9 }, Pair(name: "Scree saddle shut", seed: 36) { $0.night.shut[20] = 1e9 }]
    for p in pairs {
        let start = game(p.seed, on).0
        var save = start.whole
        let ka = Knowledge(), a = Siege(save, modules: [ka])
        p.change(&save)
        let kb = Knowledge(), b = Siege(save, modules: [kb])
        var map: Double?, step: Double?, scout: Double?, moved: Double?, felt: Double?
        while a.clock < 1200, step == nil {
            a.tick(); b.tick()
            let sa = (ka.scouting?.parties ?? []).flatMap(\.men), sb = (kb.scouting?.parties ?? []).flatMap(\.men)
            if scout == nil, sa.contains(where: { m in ka.scout(m.id) != kb.scout(m.id) }) { scout = a.clock }
            if moved == nil, sa.map(\.at) != sb.map(\.at) { moved = a.clock }
            if felt == nil, zip(a.units, b.units).contains(where: { $0.attacker && $0.hp != $1.hp }) || zip(a.night.companies, b.night.companies).contains(where: { $0.attacker && $0.morale != $1.morale }) || (0..<12).contains(where: { x in (12..<24).contains { ka.eyes(on: $0).contains(x) != kb.eyes(on: $0).contains(x) } }) { felt = a.clock }
            if map == nil, (0..<12).contains(where: { ka.company($0) != kb.company($0) || a.night.known[0] != b.night.known[0] }) || ka.side(true) != kb.side(true) { map = a.clock }
            if (0..<12).contains(where: { a.units[$0].x != b.units[$0].x || a.units[$0].z != b.units[$0].z || a.night.companies[$0].goal != b.night.companies[$0].goal }) || a.night.dispatches.filter(\.attacker) != b.night.dispatches.filter(\.attacker) { step = a.clock }
        }
        func t(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0) } ?? "never" }
        let blocked = p.name.contains("shut")
        check("3 twins, \(p.name)", (step ?? 1e9) >= min(map ?? 1e9, felt ?? 1e9) - 0.001 && ((moved ?? 1e9) >= (scout ?? 1e9) - 0.001 || blocked), "a scout's own map \(t(scout)), scouts walk otherwise \(t(moved)), host map \(t(map)), garrison men seen or felt otherwise \(t(felt)), first other step \(t(step))")
    }
}

func saved() {
    for (seed, at) in [(41, 100.0), (42, 260), (43, 420)] as [(UInt64, Double)] {
        let (s, k) = game(seed, true)
        while s.clock < at { s.tick() }
        let data = try! s.save(), k2 = Knowledge(), t = try! Siege(resuming: data, modules: [k2]), first = k2.state == k.state, out = s.walkers.count
        for _ in 0..<18000 { s.tick(); t.tick() }
        check("4 saved at \(Int(at)) s with \(out) scouts out: same night", first && s.units == t.units && k.state == k2.state && s.night.notices == t.night.notices)
    }
}

func danger(_ seeds: ClosedRange<UInt64>) {
    var dead = 0, told = 0, gone = 0, silent = true, heard = 0
    for seed in seeds {
        let (s, k) = game(seed, true)
        let g = Site.gates[Int(seed) % 2], end = Siege.behind(g.id, -9)
        var all = k.scouting ?? { s.tick(); return k.scouting! }()
        let z = Site.zones.filter { !$0.inside && s.walkable($0.at, true) }.min { hypot($0.at.x - end.x, $0.at.z - end.z) < hypot($1.at.x - end.x, $1.at.z - end.z) }!
        all.parties = [Scouting.Party(id: 0, name: "the gate", line: [z.at, end], leaves: 1)]
        k.scouting = all
        while s.clock < 600 {
            var x = k.scouting!
            if s.clock < 400 { x.parties[0].turned = false; x.parties[0].restUntil = nil; k.scouting = x }
            s.tick()
            let p = k.scouting!.parties[0]
            if !p.told, k.side(true).areas.contains(where: { $0.note.by >= 201_000 }) { silent = false }
            if p.men.count == 2, p.men.allSatisfy({ !$0.alive }) { break }
        }
        let p = k.scouting!.parties[0]
        dead += p.men.filter { !$0.alive }.count
        gone += p.men.allSatisfy { !$0.alive } ? 1 : 0
        told += p.told ? 1 : 0
        heard += p.men.contains { !$0.alive } == s.night.notices.contains { !$0.attacker && $0.words.contains("was caught") } ? 0 : 1
        if p.men.allSatisfy({ !$0.alive }), k.side(true).areas.contains(where: { $0.note.by >= 201_000 }) { silent = false }
    }
    check("6 held under the wall they are caught; the dead tell nothing", dead > 0 && silent && heard == 0, "\(seeds.count) nights: men caught \(dead) of \(seeds.count * 2), whole parties \(gone), nights where the garrison was not told rightly \(heard)")
}

func order() {
    let (s, k) = game(51, true)
    check("5 all three out: no fourth", s.scout(to: Spot(-80, 12)) == "All scouts are out")
    while s.clock < 2400, k.scouting!.parties.filter({ !$0.over }).count > 2 { s.tick() }
    let bad = s.scout(to: Spot(0, -20)), spot = Spot(Site.zones[8].at.x + 6, Site.zones[8].at.z + 4), good = s.scout(to: spot)
    for _ in 0..<3600 { s.tick() }
    check("5 the player sends one to a point", bad != nil && good == nil && k.scouting!.parties.count == 4 && k.scouting!.parties[3].men.count == 2, "\(bad ?? "-"), \(good ?? "accepted"), sent at \(Int(s.clock) - 60) s")
    let (o, _) = game(52, false)
    check("5 off: none", o.scout(to: Spot(84, 30)) != nil && o.walkers.isEmpty)
}

func nights(_ seeds: ClosedRange<UInt64>, _ on: Bool) {
    for seed in seeds {
        let (s, k) = game(seed, on, true)
        while !s.over { s.tick() }
        let p = k.scouting?.parties ?? []
        print("night", on ? "on " : "off", seed, "winner", s.winner == true ? "host" : "garrison", "at", Int(s.clock / 60), "min, line", s.night.line, "parties back", p.filter(\.told).count, "of", p.count, "men lost", p.flatMap(\.men).filter { !$0.alive }.count)
    }
}

func digest(_ seeds: ClosedRange<UInt64>) {
    for seed in seeds {
        var n = Siege.Start()
        n.seed = seed
        let k = Knowledge(), s = Siege(n, modules: [k]), e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        while s.clock < 900, !s.over { s.tick() }
        print(seed, s.course, Siege.digest(try! e.encode(k.state)))
    }
}

@main struct Check {
    static func main() {
        let a = CommandLine.arguments
        switch a[1] {
        case "walk": walk(UInt64(a[2])!...UInt64(a[3])!)
        case "lost": lost()
        case "twins": twins(a.count < 3)
        case "saves": saved()
        case "cost":
            for on in [false, true] {
                var runs: [[Double]] = []
                for _ in 0..<4 {
                    let (s, k) = game(61, on, true)
                    k.timed = true
                    var v: [Double] = []
                    while s.clock < 600 { s.tick(); v.append(k.spent) }
                    runs.append(v)
                }
                let least = runs[0].indices.map { i in runs.map { $0[i] }.min()! }.sorted()
                print("cost", on ? "on " : "off", String(format: "mean %.4f ms, 99.9 %% %.3f, worst %.3f", least.reduce(0, +) / Double(least.count), least[least.count * 999 / 1000], least.last!))
            }
        case "danger": danger(1...8)
        case "order": order()
        case "nights": nights(UInt64(a[2])!...UInt64(a[3])!, a[4] == "on")
        case "track":
            let (s, k) = game(UInt64(a[2])!, true)
            while s.clock < Double(a[3])! {
                s.tick()
                if s.night.ticks % 3600 == 0 { print(Int(s.clock), k.scouting!.parties.map { p in "\(p.name) \(p.turned ? "home" : "out") of \(Int(p.length)) due \(Int(p.due)): " + p.men.map { "\(Int($0.run))\($0.still ? "s" : "")\($0.handing.map { " hands \(Int($0))" } ?? "")\($0.back ? "b" : "")\($0.alive ? "" : "x")" }.joined(separator: ",") }.joined(separator: " | ")) }
            }
        default: digest(1...4)
        }
        if failures > 0 { print("\(failures) failed"); exit(1) }
    }
}
