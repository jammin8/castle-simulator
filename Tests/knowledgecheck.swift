import Foundation

typealias Spot = Site.Spot
nonisolated(unsafe) var failures = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") {
    print(ok ? "ok  " : "FAIL", name, note)
    if !ok { failures += 1 }
}
func far(_ a: Spot, _ b: Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
func night(_ seed: UInt64, _ attacker: Bool = true) -> Siege.Start {
    var s = Siege.Start()
    s.seed = seed
    s.attacker = attacker
    s.options.orderDelay = 1
    for name in ["HOMELAND", "SCOUTS"] where ProcessInfo.processInfo.environment[name] == "1" { s.tuning = tuned(s.tuning, name.lowercased()) }
    return s
}

func tuned(_ t: Siege.Tuning, _ name: String) -> Siege.Tuning {
    var d = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(t)) as! [String: Any]
    guard d[name] != nil else { fatalError("this Siege has no \(name) switch") }
    d[name] = true
    return try! JSONDecoder().decode(Siege.Tuning.self, from: JSONSerialization.data(withJSONObject: d))
}

func height(_ p: Spot) -> Double { Siege.Ground.height(p.x, p.z) }

func couldSee(_ s: Siege, _ i: Int, _ at: Spot, _ high: Double, _ limit: Double) -> Bool {
    let u = s.units[i], here = Spot(u.x, u.z), d = far(here, at)
    let gain = min(1.7, 1 + max(0, s.feet(i) - height(here)) * 0.016) * s.night.companies[i].people.night
    guard u.hp > 0, d <= limit * max(1, gain) else { return false }
    return clearSight(s, here, s.feet(i) + 1.7 + (s.night.companies[i].inside.map { Site.buildings[$0].height * 0.6 } ?? 0) + 0.3, at, high, s.night.companies[i].perch)
}

func scoutSees(_ s: Siege, _ at: Spot, _ high: Double, _ limit: Double) -> Int? {
#if SCOUTS
    return s.walkers.first { far($0.at, at) <= limit && clearSight(s, $0.at, height($0.at) + 1.9, at, high, nil) }?.id
#else
    return nil
#endif
}

func clearSight(_ s: Siege, _ here: Spot, _ eye: Double, _ at: Spot, _ high: Double, _ perch: Int?) -> Bool {
    let d = far(here, at)
    if d < 8 { return true }
    let n = max(2, Int(d / 1))
    for k in 1..<n {
        let t = Double(k) / Double(n), x = here.x + (at.x - here.x) * t, z = here.z + (at.z - here.z) * t
        if d * (1 - t) < 6 { break }
        if Siege.Ground.height(x, z) - 1 > eye + (high - eye) * t { return false }
    }
    for w in Site.walls where perch != w.id && Site.distance(at, w.from, w.to) > 3.5 {
        guard let t = Siege.crossing(here, at, w.from, w.to) else { continue }
        let p = Spot(here.x + (at.x - here.x) * t, here.z + (at.z - here.z) * t)
        if Site.gates.contains(where: { far($0.at, p) < $0.width / 2 + 3 && s.night.gates[$0.id] <= 0 }) || Siege.sections.contains(where: { far($0.at, p) < 7 && s.night.sections[$0.id] <= 0 }) { continue }
        if height(p) + w.height - 1.5 > eye + (high - eye) * t { return false }
    }
    return true
}

struct Pair {
    let name: String
    let seed: UInt64
    var side: Bool?
    let at: Spot
    let high: Double
    var skip: Int?
    var limit = 58.0
    let change: (inout Siege.Save) -> Void
}

func gate(_ g: Int, _ v: Double, _ seed: UInt64) -> Pair {
    let w = Siege.gateWall[g]
    return Pair(name: "\(Site.gates[g].name) \(v == 0 ? "stands open" : "worn to \(v)")", seed: seed, at: Site.gates[g].at, high: height(Site.gates[g].at) + Site.walls[w].height) { $0.night.gates[g] = v }
}
func wall(_ s: Int, _ v: Double, _ seed: UInt64) -> Pair {
    let w = Siege.sections[s]
    return Pair(name: "\(Site.walls[w.wall].side) wall section \(s) \(v == 0 ? "fallen" : "worn to \(v)")", seed: seed, at: w.at, high: height(w.at) + Site.walls[w.wall].height) { $0.night.sections[s] = v }
}
func fall(_ z: Int, _ seed: UInt64) -> Pair {
    Pair(name: "\(Site.zones[z].name) shut by a fall", seed: seed, at: Site.zones[z].at, high: height(Site.zones[z].at) + 3) { $0.night.shut[z] = 1e9 }
}
func moved(_ i: Int, _ to: Spot, _ seed: UInt64, _ name: String) -> Pair {
    Pair(name: name, seed: seed, side: !(i < 12), at: to, high: 0, skip: i) { s in
        s.units[i].x = to.x
        s.units[i].z = to.z
        s.night.companies[i].goal = to
        s.night.companies[i].y = height(to)
    }
}
func thick(_ s: Int, _ v: Double, _ seed: UInt64) -> Pair {
    let w = Siege.sections[s]
    return Pair(name: "\(Site.walls[w.wall].side) wall section \(s) secretly \(v) times as thick", seed: seed, at: w.at, high: height(w.at) + Site.walls[w.wall].height) { $0.night.thick[s] = v }
}
func held(_ b: Int, _ side: Bool, _ seed: UInt64) -> Pair {
    let h = Site.buildings[b]
    return Pair(name: "\(h.name) held by \(side ? "the host" : "the garrison")", seed: seed, at: h.at, high: height(h.at) + h.height) { $0.night.places[b].holder = side }
}

let pairs: [Pair] = [
    gate(3, 0, 1), gate(3, 0.5, 2), gate(4, 0, 3), gate(5, 0, 4), gate(9, 0, 5), gate(8, 0.4, 6), gate(6, 0, 7),
    wall(4, 0, 8), wall(7, 0.4, 9), wall(11, 0, 10), wall(17, 0, 11),
    fall(6, 12), fall(19, 13), fall(20, 14), fall(9, 15), fall(21, 16), fall(5, 17),
    moved(18, Siege.by(15), 18, "reserve in the east terrace instead of the north ward"), moved(19, Siege.by(17), 19, "reserve in the keep court"),
    moved(9, Siege.by(4), 20, "host reserve at the mill instead of the camp"),
    thick(7, 0.5, 21), thick(2, 2, 22), held(5, true, 23), held(4, false, 24),
]

func make(_ p: Pair, _ changed: Bool, _ attacker: Bool) -> (Siege, Knowledge) {
    let start = night(p.seed, attacker)
    var save = Siege(start, modules: [Knowledge()]).whole
    if changed { p.change(&save) }
    let k = Knowledge(), s = Siege(save, modules: [k])
    return (s, k)
}

func bright(_ s: Siege, _ i: Int, _ limit: Double) -> Double {
    let c = s.night.companies[i], u = s.units[i]
    let walks = far(c.goal, Spot(u.x, u.z)) > 3 && s.night.wings[c.wing].intent.torches != .dark
    return max(limit, walks ? 100 : 0) + (s.clock - u.lastShot < 2 ? 12 : 0) + (c.perch != nil ? 14 : 0)
}

func trace(_ s: Siege, _ side: Bool?, _ skip: Int?) -> [Double] {
    var out: [Double] = []
    out.reserveCapacity(200)
    for u in s.units where u.id != skip && (side == nil || u.attacker == side) {
        let c = s.night.companies[u.id]
        out += [u.x, u.z, c.goal.x, c.goal.z, Double(c.job.rawValue), c.heading]
    }
    return out
}
func orders(_ s: Siege, _ side: Bool?) -> [Siege.Dispatch] { s.night.dispatches.filter { side == nil || $0.attacker == side } }

func twins(_ list: [Pair], _ minutes: Double) {
    for p in list {
        for seat in [p.seed % 2 == 0] {
            let (a, ka) = make(p, false, seat), (b, kb) = make(p, true, seat)
            var could: Double?, who = "", noticed: String?, apart: Double?, what = "", when = -1.0
            while a.clock < minutes * 60, apart == nil, a.winner == nil, b.winner == nil {
                a.tick()
                b.tick()
                if could == nil, a.night.ticks % 6 == 0 {
                    for (s, tag) in [(a, "A"), (b, "B")] {
                        let at = p.skip.map { Spot(s.units[$0].x, s.units[$0].z) } ?? p.at
                        let high = p.skip.map { s.feet($0) + 2 } ?? p.high
                        if let i = s.units.first(where: { u in u.id != p.skip && (p.side == nil || u.attacker == p.side) && couldSee(s, u.id, at, high, p.skip.map { bright(s, $0, p.limit) } ?? p.limit) })?.id {
                            could = s.clock
                            who = "\(i < 12 ? "host" : "garrison") company \(i) (\(tag))"
                            break
                        }
                        if p.side != false, let w = scoutSees(s, at, high, p.skip.map { bright(s, $0, p.limit) } ?? p.limit) {
                            could = s.clock
                            who = "scout \(w) (\(tag))"
                            break
                        }
                    }
                }
                if noticed == nil {
                    for i in a.units.indices where i != p.skip && (p.side == nil || a.units[i].attacker == p.side) && ka.company(i) != kb.company(i) { noticed = "company \(i)"; when = a.clock; break }
                    for side in [true, false] where noticed == nil && (p.side == nil || p.side == side) && ka.side(side) != kb.side(side) { noticed = "commander"; when = a.clock }
                    if noticed == nil, let k = p.skip, let side = p.side, a.night.seen[side ? 0 : 1] != b.night.seen[side ? 0 : 1] || a.units.contains(where: { u in let v = b.units[u.id]; return u.attacker != side && u.id != k && a.night.seen[side ? 0 : 1][u.id] && (u.x != v.x || u.z != v.z || u.hp != v.hp) }) { noticed = "eyes on company \(k)"; when = a.clock }
                }
                if trace(a, p.side, p.skip) != trace(b, p.side, p.skip) { apart = a.clock; what = "step" }
                if a.night.ticks % 6 == 0, orders(a, p.side) != orders(b, p.side) { apart = a.clock; what = "order" }
            }
            let leak = apart.map { noticed == nil || $0 < when - 0.001 } ?? false, magic = noticed != nil && when < (could ?? .infinity) - 0.11
            if leak, let d = zip(orders(a, p.side), orders(b, p.side)).first(where: { $0 != $1 }) { print("     A", d.0.order, d.0.arrives, "\n     B", d.1.order, d.1.arrives) }
            func t(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0) } ?? "never" }
            check("twins, \(seat ? "host" : "garrison") seat: \(p.name)\(leak ? " LEAK" : magic ? " SEES TOO MUCH" : "")", !leak && !magic, "can be seen: \(t(could)) \(who); on a map: \(noticed.map { "\(t(when)) \($0)" } ?? "never"); first other \(what.isEmpty ? "step" : what): \(t(apart))")
        }
    }
}

func digest(_ minutes: Double, _ seeds: ClosedRange<UInt64>, _ modules: () -> [SiegeModule]) {
    for seed in seeds {
        for seat in [true, false] {
            let with = modules(), s = Siege(night(seed, seat), modules: with)
            while s.clock < minutes * 60, !s.over { s.tick() }
            var x = s.whole
            x.modules = []
            let e = JSONEncoder()
            e.outputFormatting = .sortedKeys
            print("digest", seed, seat, s.night.ticks, Siege.digest(Data(String(decoding: try! e.encode(x), as: UTF8.self).replacingOccurrences(of: "\"homeland\":false,", with: "").utf8)), (with.first as? Knowledge).map { "\(Siege.digest(try! e.encode($0.state)))" } ?? "")
        }
    }
}

func saves() {
    for seed in [31, 32] as [UInt64] {
        let k = Knowledge(), s = Siege(night(seed), modules: [k])
        while s.clock < 500 { s.tick() }
        var worst = 0, half: Data?
        for n in 0..<8 {
            for _ in 0..<17 { s.tick() }
            let data = try! s.save(), k2 = Knowledge(), again = try! Siege(resuming: data, modules: [k2])
            worst = max(worst, k.save()!.count)
            half = data
            if k2.state != k.state { check("saved map is the same map", false, "\(n)") }
            var same = true
            let twin = try! Siege(resuming: data, modules: [Knowledge()])
            for _ in 0..<1800 { again.tick(); twin.tick() }
            same = again.units == twin.units
            check("two loads run alike \(seed).\(n)", same)
        }
        let k3 = Knowledge(), loaded = try! Siege(resuming: half!, modules: [k3])
        for _ in 0..<18000 { s.tick(); loaded.tick() }
        check("night goes on after loading as if never saved, seed \(seed)", s.units == loaded.units && k.state == k3.state, "map \(worst / 1024) KB of \(half!.count / 1024) KB")
    }
}

func line(_ ids: [Int]) -> [Spot] { ids.map { Site.zones[$0].at } }

struct Walk {
    let person: Int
    let way: [Spot]
    let start: Double
    var out = false
    func place(_ t: Double) -> Spot {
        var left = max(0, t - start) * 1.5
        for (a, b) in zip(way, way.dropFirst()) {
            let d = far(a, b)
            if left < d { return Spot(a.x + (b.x - a.x) * left / d, a.z + (b.z - a.z) * left / d) }
            left -= d
        }
        return way.last!
    }
    var home: Double { start + zip(way, way.dropFirst()).reduce(0) { $0 + far($1.0, $1.1) } / 1.5 }
}

func step(_ s: Siege, _ k: Knowledge, _ walks: [Walk], _ veil: Double = 1) {
    s.tick()
    guard s.night.ticks % 60 == 0 else { return }
    for w in walks where s.clock >= w.start {
        let p = w.place(s.clock)
        k.watch(w.person, at: p, eye: height(p) + 1.6, veil: veil)
    }
}

func scouts() {
    let tent = Spot(0, 88), out = [tent, Site.zones[4].at, Site.zones[5].at, Site.zones[6].at], loop = out + out.reversed().dropFirst()
    let walks = [Walk(person: 5000, way: loop, start: 30), Walk(person: 5001, way: loop, start: 30)]
    func game(_ seed: UInt64) -> (Siege, Knowledge) { let k = Knowledge(); return (Siege(night(seed), modules: [k]), k) }
    do {
        let (a, ka) = game(61), (b, kb) = game(61)
        var same = true, saw = 0
        while a.clock < 900 {
            if a.night.ticks == 30 * 60 { ka.depart([5000, 5001], from: true, at: tent) }
            step(a, ka, walks)
            b.tick()
            if a.night.ticks == 200 * 60 { saw = ka.sighted(5000).count + (ka.scout(5000)!.areas.count - ka.side(true).areas.count); ka.fallen(5000); ka.fallen(5001) }
            if a.night.ticks % 60 == 0, orders(a, nil) != orders(b, nil) || a.units != b.units || ka.side(true) != kb.side(true) || a.night.contacts != b.night.contacts { same = false; break }
        }
        check("1 party killed on the way: same night as without it", same && saw > 0, "they had found \(saw) new things; compared \(Int(a.clock)) s")
    }
    do {
        let (s, k) = game(61)
        var bare = false
        while s.clock < walks[0].home {
            if s.night.ticks == 30 * 60 { k.depart([5000, 5001], from: true, at: tent) }
            step(s, k, walks)
            if k.side(true).openings.contains(where: { $0.note.by >= 1000 }) || k.side(true).areas.contains(where: { $0.note.by >= 1000 }) { bare = true }
        }
        let own = k.scout(5000)!, was = k.side(true), men = k.sighted(5000), news = k.deliver([5000], at: s.clock), now = k.side(true)
        let grid = (0..<Siege.Ground.columns * Siege.Ground.rows).map(Siege.Ground.spot)
        let right = grid.allSatisfy { p in now.look(p).rawValue == max(own.look(p).rawValue, was.look(p).rawValue) }
        let aged = own.areas.allSatisfy { a in now.area(a.id)!.note.seenAt == max(a.note.seenAt, was.area(a.id)?.note.seenAt ?? -1) }
        check("2 nothing reaches the tent before they are home", !bare)
        check("2 home: the tent's map gains exactly what they saw, with its age", right && aged && news.men == men && !news.empty, "ground \(Int(news.ground)) m2, places \(news.areas), gates \(news.openings), walls \(news.stretches.count), men \(news.men.count)")
        let before = s.night.companies.indices.filter { s.night.companies[$0].attacker && k.company($0).areas.count >= now.areas.count }.count
        k.brief(Array(0..<12), from: true, arrives: s.clock + 20)
        for _ in 0..<1140 { s.tick() }
        let early = (0..<12).filter { i in news.areas.contains { k.company(i).area($0) != nil } }.count
        for _ in 0..<120 { s.tick() }
        let late = (0..<12).filter { i in news.areas.allSatisfy { k.company(i).area($0) != nil } }.count
        check("2 captains get it when the runner is there", late == 12 && early <= late, "before \(before), under way \(early), after \(late)")
        check("2 the second scout still has to come in", k.scout(5001) != nil)
    }
    do {
        let (s, k) = game(62)
        while s.clock < 200 { if s.night.ticks == 1800 { k.depart([5000, 5001], from: true, at: tent) }; step(s, k, walks) }
        k.post(5001, at: walks[1].place(200), now: s.clock, due: 500)
        _ = k.runner(from: 5001, arrives: 260, again: 240)
        let data = try! s.save(), k2 = Knowledge(), again = try! Siege(resuming: data, modules: [k2])
        let first = k2.state == k.state
        while s.clock < walks[0].home { step(s, k, walks); step(again, k2, walks) }
        let a = k.deliver([5000, 5001], at: s.clock), b = k2.deliver([5000, 5001], at: again.clock)
        for _ in 0..<7200 { s.tick(); again.tick() }
        check("5 saved with scouts out, loaded, continued: same night", first && a == b && s.units == again.units && k.state == k2.state && orders(s, nil) == orders(again, nil))
    }
    do {
        let hut = Site.zones[6].at
        let (trial, eyes) = game(63)
        eyes.depart([5000], from: true, at: tent)
        while trial.clock < 60 { trial.tick() }
        eyes.watch(5000, at: hut, eye: height(hut) + 3)
        trial.tick()
        let aside = [Spot(hut.x + 30, hut.z), Spot(hut.x - 30, hut.z), Spot(hut.x, hut.z + 30), Spot(hut.x, hut.z - 30)].first { p in eyes.scout(5000)!.seenAt(p).map { abs($0 - trial.clock) < 0.05 } ?? false }!
        func watcher(_ stays: Bool, _ fog: Bool, _ dies: Bool, _ sends: Bool = true) -> (Siege, Knowledge, [Double], [Double]) {
            let (s, k) = game(63)
            var ages: [Double] = [], heard: [Double] = []
            k.depart([5000], from: true, at: tent)
            while s.clock < 900 {
                s.tick()
                guard s.night.ticks % 60 == 0 else { continue }
                let t = s.clock, thick = fog && t > 240 && t < 480
                if k.scout(5000) != nil, stays || t < 60 { k.watch(5000, at: hut, eye: height(hut) + 3, veil: thick ? 0.05 : 1) }
                if t == 60 { if stays { k.post(5000, at: hut, now: t, due: 220) } else { _ = k.deliver([5000], at: t) } }
                if stays, dies, t == 300 { k.fallen(5000) }
                if stays, sends, k.scout(5000) != nil, Int(t) % 120 == 0 { _ = k.runner(from: 5000, arrives: t + 40, again: 160) }
                ages.append(k.side(true).seenAt(aside) ?? -1)
                heard.append(k.side(true).posts.first.map { k.side(true).silent($0) ? 1 : 0 } ?? -1)
            }
            return (s, k, ages, heard)
        }
        let once = watcher(false, false, false), stay = watcher(true, false, false), fog = watcher(true, true, false), dead = watcher(true, false, true)
        let place = Site.zones[6].at
        let old = once.1.side(true).freshness(place), new = stay.1.side(true).freshness(place)
        check("7 seen once: the place goes stale; with a post it stays fresh", new > old, String(format: "freshness %.2f against %.2f", old, new))
        let mute = watcher(true, false, false, false), parted = zip(stay.2, mute.2).enumerated().first { $1.0 != $1.1 }?.offset ?? -1
        check("7 the post's news comes only with a runner", parted + 1 >= 160 && parted + 1 <= 162, "first runner due at 160 s, the tent's map first differs from one without runners at \(parted + 1) s")
        func near(_ g: (Siege, Knowledge, [Double], [Double]), _ a: Int, _ b: Int) -> Int { Set(g.2[a..<b]).count }
        check("8 in a fog wave the post's news stops, afterwards it comes again", near(fog, 300, 520) < near(stay, 300, 520) && near(fog, 560, 880) > 1, "\(near(fog, 300, 520)) against \(near(stay, 300, 520)) changes in the fog, \(near(fog, 560, 880)) after")
        let quiet = dead.3.firstIndex(of: 1) ?? -1
        check("9 a killed post is missed only when its runner is overdue", quiet > 330 && !stay.3.contains(1), "killed at 300 s, missed at \(quiet + 1) s")
    }
}

func bounds() {
    for level in [0, 1, 2] {
        var n = night(71)
        n.difficulty = level
        let k = Knowledge(), s = Siege(n, modules: [k]), c = k.side(true)
        let grid = (0..<Siege.Ground.columns * Siege.Ground.rows).map(Siege.Ground.spot)
        let distant = grid.filter { c.look($0) == .far }
        let camp = [Spot(0, 90), Spot(0, 78), Spot(-16, 72), Spot(16, 72)]
        func shows(_ at: Spot, _ wall: Int, _ out: Spot) -> Bool {
            let high = height(at) + Site.walls[wall].height + 1
            return camp.contains { p in
                let eye = height(p) + 2, d = far(p, at)
                guard (p.x - at.x) * out.x + (p.z - at.z) * out.z > 0 else { return false }
                for k in 1..<max(2, Int(d)) {
                    let t = Double(k) / d, x = p.x + (at.x - p.x) * t, z = p.z + (at.z - p.z) * t
                    if d * (1 - t) < 5 { break }
                    if Siege.Ground.height(x, z) - 1 > eye + (high - eye) * t { return false }
                }
                for w in Site.walls where w.id != wall && Site.distance(at, w.from, w.to) > 3.5 {
                    guard let t = Siege.crossing(p, at, w.from, w.to) else { continue }
                    if height(Spot(p.x + (at.x - p.x) * t, p.z + (at.z - p.z) * t)) + w.height - 1.5 > eye + (high - eye) * t { return false }
                }
                return true
            }
        }
        let gates = c.openings.filter { !shows($0.at, Siege.gateWall[$0.id], $0.out) }.map(\.id), walls = c.stretches.filter { !shows($0.at, $0.wall, $0.out) }.map(\.id)
        check("start, level \(level): the host knows only what shows from the camp and its road", gates.isEmpty && walls.isEmpty && s.units.count > 0,
              "known gates \(c.openings.map(\.id)), places \(c.areas.map(\.id)), walls \(c.stretches.map(\.id)); not to be seen: gates \(gates), walls \(walls)")
        check("level \(level): far ground gives no footing and no level", !distant.isEmpty && distant.allSatisfy { c.footing($0) == nil && c.level($0) == nil }, "\(distant.count) far cells")
    }
    let k = Knowledge(), s = Siege(night(72), modules: [k])
    var far_ = 0, loose = 0, ends = 0
    while s.clock < 900 {
        s.tick()
        guard s.night.ticks % 600 == 0 else { continue }
        for i in 0..<12 {
            let c = k.company(i)
            for o in c.openings where !o.note.measured { far_ += 1; if o.width != nil || o.ramp != nil || o.level != nil || o.small != nil || !o.sides.isEmpty { loose += 1 } }
            for a in c.areas where !a.note.measured { far_ += 1; if a.radius != nil || a.level != nil || a.engines != nil { loose += 1 } }
            for w in c.stretches where !w.note.measured { far_ += 1; if w.level != nil || w.height != nil || w.thickness != nil { loose += 1 } }
            for e in c.edges() where c.look(e.at) == .never { loose += 1 }
            for w in c.ways { if w.to == nil || w.from == nil { ends += 1; if w.share != nil { loose += 1 } } }
        }
    }
    check("a far sighting gives no measures", far_ > 20 && loose == 0, "\(far_) far sightings, \(ends) ways with an open end, \(loose) told too much")
    do {
        let k = Knowledge(), s = Siege(night(73), modules: [k])
        while s.clock < 30 { s.tick() }
        k.depart(Array(5000..<5064), from: true, at: Spot(0, 88))
        let from = s.clock
        for t in 0..<130 {
            if t % 60 == 0 {
                for n in 0..<64 { let p = Spot(-60 + Double(n % 16) * 8, 30 + Double(n / 16) * 12); k.watch(5000 + n, at: p, eye: height(p) + 1.6); k.alone(9000 + n, of: n % 24, at: p, eye: height(p) + 1.6) }
            }
            s.tick()
        }
        let eyes = (0..<64).filter { k.man(9000 + $0)!.time > from }.count, more = (0..<64).filter { k.scout(5000 + $0)!.time > from }.count
        check("64 strays and 64 scouts at once all see for themselves", eyes == 64 && more == 64, "\(eyes) strays, \(more) scouts")
    }
    do {
        func game() -> (Siege, Knowledge) { let k = Knowledge(); return (Siege(night(74), modules: [k]), k) }
        let (s, k) = game(), out = Spot(-84, -60)
        while s.clock < 30 { s.tick() }
        s.shift(6, to: out)
        let from = s.clock
        var lone = true, free = false
        while s.clock < from + 40 {
            s.tick()
            if k.friendly(6, s) { lone = false }
            if k.side(true).areas.contains(where: { $0.note.by == 6 && $0.note.seenAt > from }) || k.side(true).stretches.contains(where: { $0.note.by == 6 && $0.note.seenAt > from }) { free = true }
        }
        let news = k.waiting(6)
        check("a company beyond its lines sends nothing by itself", lone && !free && news > 0, "\(news) new things wait for a runner")
        k.leave(7000, from: 6, at: out)
        let before = k.side(true)
        check("one runner at a time", k.waiting(6) == 0)
        k.fallen(7000)
        for _ in 0..<600 { s.tick() }
        check("a caught runner brings nothing, and the news waits again", !k.side(true).areas.contains { $0.note.by == 6 && $0.note.seenAt > from } && k.waiting(6) > 0)
        k.leave(7001, from: 6, at: out)
        let came = k.deliver([7001], at: s.clock)
        check("a runner who arrives brings the company's map", !came.empty && k.side(true) != before && k.side(true).look(out) == .near, "places \(came.areas), walls \(came.stretches.count), ground \(Int(came.ground)) m2")
    }
}

final class Couriers {
    struct Run { let person: Int; let company: Int; let arrives: Double; let from: Spot; let to: Spot; let left: Double }
    var runs: [Run] = [], next = 70000, sent = 0, caught = 0
    func step(_ s: Siege, _ k: Knowledge) {
        guard s.night.ticks % 60 == 0 else { return }
        for r in runs {
            let t = min(1, (s.clock - r.left) / (r.arrives - r.left)), p = Spot(r.from.x + (r.to.x - r.from.x) * t, r.from.z + (r.to.z - r.from.z) * t)
            if s.units.contains(where: { $0.hp > 0 && $0.attacker != s.units[r.company].attacker && far(Spot($0.x, $0.z), p) < 9 }) { k.fallen(r.person); caught += 1; runs.removeAll { $0.person == r.person } }
            else if t >= 1 { _ = k.deliver([r.person], at: s.clock); runs.removeAll { $0.person == r.person } }
        }
        for u in s.units where u.hp > 0.1 && s.night.late[u.id] == nil && k.waiting(u.id) >= 4 {
            let from = Spot(u.x, u.z), to = s.post(u.attacker)
            k.leave(next, from: u.id, at: from)
            runs.append(Run(person: next, company: u.id, arrives: s.clock + max(2, far(from, to) * 1.4 / 1.6), from: from, to: to, left: s.clock))
            next += 1
            sent += 1
        }
    }
}

func cost(_ minutes: Double) {
    var all: [Double] = [], step: [Double] = [], plain: [Double] = []
    func least(_ runs: [[Double]]) -> [Double] { runs[0].indices.map { i in runs.map { $0[i] }.min()! } }
    for (seed, seat) in [(41, true), (42, false)] as [(UInt64, Bool)] {
        var one: [[Double]] = [], two: [[Double]] = [], three: [[Double]] = []
        for _ in 0..<5 {
            let k = Knowledge()
            k.timed = true
            let crowd = minutes < 2
            let s = Siege(night(seed, seat), modules: [k]), q = Siege(night(seed, seat))
            var x: [Double] = [], y: [Double] = [], z: [Double] = []
            while s.clock < minutes * 60, s.winner == nil {
                if crowd, s.night.ticks % 60 == 0 {
                    if s.night.ticks == 60 { k.depart(Array(5000..<5064), from: true, at: Spot(0, 88)) }
                    for n in 0..<64 { let p = Spot(-60 + Double(n % 16) * 8, 30 + Double(n / 16) * 12); k.watch(5000 + n, at: p, eye: height(p) + 1.6); k.alone(9000 + n, of: n % 24, at: p, eye: height(p) + 1.6) }
                }
                let b = DispatchTime.now().uptimeNanoseconds
                s.tick()
                y.append(Double(DispatchTime.now().uptimeNanoseconds - b) / 1e6)
                x.append(k.spent)
            }
            while q.clock < minutes * 60, q.winner == nil {
                let b = DispatchTime.now().uptimeNanoseconds
                q.tick()
                z.append(Double(DispatchTime.now().uptimeNanoseconds - b) / 1e6)
            }
            one.append(x); two.append(y); three.append(z)
        }
        all += least(one); step += least(two); plain += least(three)
    }
    func line(_ n: String, _ v: [Double]) {
        let o = v.sorted()
        print(n, String(format: "mean %.4f ms, 99 %% %.3f, 99.9 %% %.3f, worst %.3f", v.reduce(0, +) / Double(v.count), o[v.count * 99 / 100], o[v.count * 999 / 1000], o.last!))
    }
    line("knowledge", all)
    line("whole step with", step)
    line("whole step without", plain)
}

func nights(_ seeds: ClosedRange<UInt64>, _ on: Bool) {
    for seed in seeds {
        for seat in [true, false] {
            let k = Knowledge(), s = Siege(night(seed, seat), modules: on ? [k] : []), men = Couriers()
            var most = 0, stuck = 0, opened = 0.0, entered = 0
            while !s.over {
                s.tick()
                if on { men.step(s, k) }
                if s.night.ticks % 60 == 0 {
                    most = max(most, s.night.line)
                    stuck += s.night.companies.filter { $0.attacker && $0.stuck && s.units[$0.id].hp > 0 }.count
                    if opened == 0, zip(s.night.gates, Site.gates).contains(where: { $0 <= 0 && $1.ring == .outer }) { opened = s.clock }
                    entered = max(entered, s.units.filter { $0.attacker && $0.hp > 0 && Siege.ring(Spot($0.x, $0.z)) > 0 }.count)
                }
            }
            let map = on ? k.known(k.side(true)) : (0, 0)
            print("night", on ? "own" : "p25", seed, seat ? "host" : "garrison", "winner", s.winner == true ? "host" : "garrison", "line", most, "gate open", Int(opened), "inside", entered, "stuck s", stuck, "runners", men.sent, "caught", men.caught, String(format: "host map near %.0f %% far %.0f %%", map.0 * 100, map.1 * 100))
        }
    }
}

@main struct Check {
    static func main() {
        let a = CommandLine.arguments
        switch a.count > 1 ? a[1] : "" {
        case "twins":
            let part = Int(a[2])!, of = Int(a[3])!
            twins(pairs.enumerated().filter { $0.offset % of == part }.map(\.element), a.count > 4 ? Double(a[4])! : 20)
        case "digest": digest(Double(a[2])!, 1...UInt64(a[3])!) { a.count > 4 ? [Knowledge()] : [] }
        case "saves": saves()
        case "scouts": scouts()
        case "bounds": bounds()
        case "cost": cost(Double(a[2])!)
        case "nights": nights(UInt64(a[2])!...UInt64(a[3])!, a[4] == "on")
        default: print("twins part of [minutes] | digest minutes seeds | saves | cost minutes | nights from to on|off")
        }
        if failures > 0 { print("\(failures) failed"); exit(1) }
    }
}
