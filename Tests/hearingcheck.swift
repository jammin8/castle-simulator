import Foundation

typealias Spot = Site.Spot
nonisolated(unsafe) var failures = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") {
    print(ok ? "ok  " : "FAIL", name, note)
    if !ok { failures += 1 }
}
func far(_ a: Spot, _ b: Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
func night(_ seed: UInt64, _ seat: Bool = true) -> Siege.Start {
    var s = Siege.Start()
    s.seed = seed
    s.attacker = seat
    s.options.orderDelay = 1
    return s
}
func game(_ seed: UInt64, _ seat: Bool = true) -> (Siege, Knowledge) { let k = Knowledge(); return (Siege(night(seed, seat), modules: [k]), k) }
func reach(_ s: Chart.Sound) -> Double { [.clash: 60, .beat: 120, .crash: 250, .horn: 300][s]! }
func share(_ s: Chart.Sound) -> Double { [.clash: 1.0 / 6, .beat: 0.1, .crash: 0.1, .horn: 0.2][s]! }
func place(_ s: Siege, _ i: Int) -> Spot { Spot(s.units[i].x, s.units[i].z) }
func quiet(_ c: Chart) -> NSDictionary {
    var d = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
    d["heard"] = nil
    d["time"] = nil
    return d as NSDictionary
}

func twins() {
    for (g, seed) in [(3, 1), (4, 2), (5, 3), (9, 4), (0, 5)] as [(Int, UInt64)] {
        let (a, ka) = game(seed), (b, kb) = game(seed), at = Site.gates[g].at
        var first: Double?, near = Set<Int>(), wrong = 0, other = 0, moved = false, named = false
        while a.clock < 240 {
            if a.night.ticks % 60 == 0, a.clock >= 60, a.clock < 120 { ka.noise(.beat, at: at, side: true) }
            a.tick()
            b.tick()
            for i in a.units.indices {
                let c = ka.company(i), d = kb.company(i)
                let new = c.noises.filter { n in !d.noises.contains(n) }
                if !new.isEmpty {
                    first = first ?? a.clock
                    if new.contains(where: { $0.by == i }) { near.insert(i); if a.clock < 121, far(place(a, i), at) > 121 { wrong += 1 } }
                    if new.contains(where: { $0.sound == .beat && $0.side != nil }) { named = true }
                    if new.contains(where: { far($0.at, at) > $0.doubt + 0.01 }) { wrong += 1 }
                }
                if a.night.ticks % 600 == 0, quiet(c) != quiet(d) { other += 1 }
            }
            if a.units != b.units || a.night.dispatches != b.night.dispatches { moved = true }
        }
        check("1 a ram nobody sees at \(Site.gates[g].name): charts differ only by the noise", !near.isEmpty && first! >= 60 && wrong == 0 && other == 0 && !named && !moved, "first heard \(first.map { String(format: "%.2f", $0) } ?? "never") s, by \(near.count) companies themselves, wrong \(wrong), other differences \(other)")
    }
    let (a, ka) = game(6), (b, kb) = game(6)
    var same = true
    while a.clock < 240 {
        if a.night.ticks % 60 == 0, a.clock >= 60, a.clock < 120 { ka.noise(.beat, at: Spot(900, 900)) }
        a.tick()
        b.tick()
        if a.units != b.units || (0..<a.units.count).contains(where: { ka.company($0) != kb.company($0) }) || ka.side(true) != kb.side(true) || ka.side(false) != kb.side(false) { same = false; break }
    }
    check("1 beyond earshot nothing differs", same)
    do {
        let (a, ka) = game(7), (b, kb) = game(7)
        var clean = true, heard = 0
        while a.clock < 600, clean {
            if a.night.ticks % 60 == 0, a.clock >= 60 { ka.noise(.clash, at: Site.zones[18].at) }
            a.tick()
            b.tick()
            for i in 0..<12 where ka.company(i) != kb.company(i) { clean = false }
            if ka.side(true) != kb.side(true) { clean = false }
            heard = max(heard, ka.side(false).noises.count - kb.side(false).noises.count)
        }
        check("1 what only the garrison hears changes nothing for the host, letters and lost runners included", clean && heard > 0, "compared \(Int(a.clock)) s")
    }
}

func real() {
    var count: [Chart.Sound: Int] = [:], made: [Chart.Sound: Int] = [:], wrong = 0, missed = 0, due = 0, sided = 0, most = 0, old = 0, notes: [String] = []
    for (seed, seat) in [(11, true), (12, false), (13, true)] as [(UInt64, Bool)] {
        let (s, k) = game(seed, seat)
        while !s.over, s.clock < 2400 {
            let loud = k.state.loud
            for l in loud { made[l.sound, default: 0] += 1 }
            let spots = s.units.indices.map { place(s, $0) }, storm = 1 - 0.5 * min(1, max(0, s.night.storm))
            s.tick()
            guard !loud.isEmpty else { continue }
            for i in s.units.indices where s.units[i].hp > 0 {
                let c = k.company(i)
                most = max(most, c.noises.count)
                for n in c.noises where n.by == i && n.heardAt == s.clock {
                    count[n.sound, default: 0] += 1
                    if n.side != nil { sided += n.sound == .horn ? 0 : 1 }
                    if !loud.contains(where: { l in l.sound == n.sound && l.side == n.side && far(l.at, spots[i]) < reach(l.sound) * storm + 2 && far(l.at, n.at) < n.doubt + max(3, far(l.at, spots[i]) * share(l.sound)) * 2 + 27 }) { wrong += 1; notes.append("\(seed) company \(i) \(n)") }
                }
                if s.clock - c.time < 1.1 { old += c.noises.filter { s.clock - $0.heardAt > 121.1 }.count }
                guard !s.units.contains(where: { $0.attacker != s.units[i].attacker && $0.hp > 0 && far(Spot($0.x, $0.z), spots[i]) < 11 }), s.night.late[i] == nil, !s.night.companies[i].gone else { continue }
                for l in loud where far(l.at, spots[i]) < reach(l.sound) * storm * 2 / 3 - 2 && c.noises.count < 8 {
                    due += 1
                    if !c.noises.contains(where: { $0.sound == l.sound && $0.heardAt > s.clock - 0.01 && far($0.at, l.at) < $0.doubt + max(3, far(l.at, spots[i]) * share(l.sound)) * 2 + 30 }) { missed += 1; if notes.count < 6 { notes.append("missed \(seed) \(i) \(l)") } }
                }
            }
        }
    }
    func list(_ d: [Chart.Sound: Int]) -> String { [Chart.Sound.beat, .crash, .horn, .clash].map { "\($0) \(d[$0] ?? 0)" }.joined(separator: ", ") }
    check("2 real nights: every entry has a real noise within earshot and doubt", wrong == 0 && count.values.reduce(0, +) > 50, "made: \(list(made)); heard: \(list(count)); wrong \(wrong)")
    check("2 within two thirds of the range nobody misses it", missed == 0 && due > 50, "\(due) cases, \(missed) missed")
    check("2 only a horn names a side; at most 8 entries, none older than 2 minutes", sided == 0 && most <= 8 && old == 0, "most \(most), sides told \(sided), too old \(old)")
    for n in notes.prefix(6) { print("    ", n) }
}

func arrival() {
    let (s, k) = game(21), out = Spot(-84, -60)
    while s.clock < 30 { s.tick() }
    s.shift(6, to: out)
    for _ in 0..<70 { s.tick() }
    k.noise(.clash, at: Spot(-84, -45))
    s.tick()
    let t = s.clock, heard = k.company(6).noises.contains { $0.by == 6 && $0.heardAt == t }
    func told() -> Bool { k.side(true).noises.contains { $0.by == 6 && $0.sound == .clash } }
    var free = false
    for _ in 0..<1200 { s.tick(); if told() { free = true } }
    check("3 a company beyond its lines keeps the noise to itself", heard && !free && !k.friendly(6, s))
    k.leave(7000, from: 6, at: out)
    for _ in 0..<600 { s.tick(); if told() { free = true } }
    let before = told()
    _ = k.deliver([7000], at: s.clock)
    check("3 it comes with the runner, not before", !free && !before && told(), String(format: "heard %.1f s, told %.1f s", t, s.clock))
    do {
        let (s, k) = game(22)
        while s.clock < 60 { s.tick() }
        let post = s.post(true), at = (0..<12).map { place(s, $0) }.max { far($0, post) < far($1, post) }!
        k.noise(.clash, at: at)
        s.tick()
        let direct = k.side(true).noises.contains { $0.by < 0 }, who = (0..<12).filter { n in k.company(n).noises.contains { $0.by == n } }
        var when: Double?
        while s.clock < 180, when == nil { s.tick(); if k.side(true).noises.contains(where: { $0.by >= 0 }) { when = s.clock } }
        check("3 inside the lines the report brings it after its way", !who.isEmpty && (direct || when != nil && when! > 60.4), "\(who.count) companies heard, tent itself \(direct), report at \(when.map { String(format: "%.1f s", $0) } ?? "none")")
    }
    do {
        let (s, k) = game(23)
        while s.clock < 60 { s.tick() }
        k.noise(.horn, at: s.post(true), side: true)
        s.tick()
        let own = k.side(true).noises.first { $0.sound == .horn }, foe = (12..<s.units.count).compactMap { k.company($0).noises.first { $0.sound == .horn } }
        check("3 a horn names its side, the tent hears it itself", own?.side == true && !foe.isEmpty && foe.allSatisfy { $0.side == true }, "\(foe.count) garrison companies heard it")
        while s.clock < 185 { s.tick() }
        check("3 faded after two minutes", !k.side(true).noises.contains { $0.heardAt < 61 })
    }
}

func saved() {
    for seed in [31, 32] as [UInt64] {
        let (s, k) = game(seed)
        var tries = 0, bad = 0
        while tries < 6, !s.over, s.clock < 3000 {
            s.tick()
            guard !k.state.loud.isEmpty, s.clock > Double(200 + tries * 150) else { continue }
            tries += 1
            let data = try! s.save(), k2 = Knowledge(), k3 = Knowledge(), a = try! Siege(resuming: data, modules: [k2]), b = try! Siege(resuming: data, modules: [k3])
            if k2.state != k.state { bad += 1 }
            for _ in 0..<1800 { a.tick(); b.tick(); }
            if a.units != b.units || k2.state != k3.state { bad += 1 }
            if tries == 6 { for _ in 0..<1800 { s.tick() }; if s.units != a.units || k.state != k2.state { bad += 1 } }
        }
        check("4 saved in the middle of a noise, continued: same night, seed \(seed)", tries == 6 && bad == 0, "\(tries) saves, \(bad) differ")
    }
}

func cost() {
    var runs: [[Double]] = [], loud: [Int] = []
    for r in 0..<5 {
        let (s, k) = game(11)
        k.timed = true
        var x: [Double] = []
        while s.clock < 2400, !s.over {
            if r == 0 { loud.append(k.state.loud.count) }
            s.tick()
            x.append(k.spent)
        }
        runs.append(x)
    }
    let all = runs[0].indices.map { i in runs.map { $0[i] }.min()! }
    for (name, v) in [("steps with a noise", all.indices.filter { loud[$0] > 0 }.map { all[$0] }), ("steps without", all.indices.filter { loud[$0] == 0 }.map { all[$0] })] {
        print(name, v.count, String(format: "mean %.4f ms, worst %.3f ms", v.reduce(0, +) / Double(max(1, v.count)), v.max() ?? 0))
    }
    print("most noises at once", loud.max()!)
    check("5 a fighting night stays under 0.5 ms", all.max()! < 0.5)
}

@main struct Check {
    static func main() {
        switch CommandLine.arguments.dropFirst().first ?? "" {
        case "twins": twins()
        case "real": real()
        case "arrival": arrival()
        case "saves": saved()
        case "cost": cost()
        default: twins(); real(); arrival(); saved()
        }
        if failures > 0 { print("\(failures) failed"); exit(1) }
    }
}
