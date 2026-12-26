import Foundation

@main
struct PreludeCheck {
    static func check(_ value: Bool, _ message: String) {
        if !value { print("FAIL \(message)"); exit(1) }
    }

    static func data(_ s: SiegeStart) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try! e.encode(s)
    }

    static func spaced(_ posts: [SiegeStart.Post], _ label: String) {
        for (n, a) in posts.enumerated() {
            for b in posts.dropFirst(n + 1) {
                check(abs(a.x - b.x) >= Prelude.spacing.x - 1e-6 || abs(a.z - b.z) >= Prelude.spacing.z - 1e-6, "\(label): \(a.id) and \(b.id) overlap")
            }
        }
    }

    static func stages() {
        for side in [true, false] {
            let p = Prelude(attacking: side, seed: 4)
            check(p.stage == .council && !p.back() && p.beginning.name == "Let them decide", "one choice, already made")
            p.wait()
            check(p.advance() && p.stage == .approach && p.elapsed == -p.duration, "one press starts the approach")
            p.step(20)
            check(p.clock == 20 && !p.takeCues().isEmpty && !p.begin(.decide), "approach clock")
            check(p.back() && p.stage == .council && p.clock == 0, "approach back")
            p.advance()
            p.wait()
            var steps = 0
            while p.stage == .approach {
                p.step(1.0 / 60)
                steps += 1
            }
            check((74...95).contains(p.duration) && abs(Double(steps) / 60 - p.duration) < 0.1, "approach length \(p.duration)")
            check(p.stage == .battle && p.elapsed == 0 && !p.back() && !p.advance(), "battle is last")
            for from in 0..<2 {
                let q = Prelude(attacking: side, seed: 4)
                if from == 1 { q.advance(); q.wait(); q.step(11) }
                q.skip()
                check(q.stage == .battle && q.start == p.start, "skip from \(from)")
            }
            check(Prelude.quick(attacking: side, seed: 4).start == p.start, "quick battle")
            let q = Prelude(attacking: side, seed: 4)
            q.advance()
            q.wait()
            q.step(30)
            let was = (0..<2 * Siege.half).map(q.pose)
            q.interrupt()
            check(q.stage == .battle && (0..<2 * Siege.half).allSatisfy { q.pose($0).x == was[$0].x && q.pose($0).z == was[$0].z }, "an order takes over from where everyone stands")
            check((q.start.attackers.posts + q.start.defenders.posts).allSatisfy { $0.x == was[$0.id].x && $0.z == was[$0.id].z }, "and the battle starts there")
            p.step(.nan)
            p.step(-1)
        }
        print("ok   stages, back, skip")
    }

    static func planning() {
        for side in [true, false] {
            check(Set(Prelude.captains.filter { $0.attacker == side }.flatMap(\.companies)) == Set(side ? 0..<Siege.half : Siege.half..<2 * Siege.half), "every company has a captain")
            for item in Prelude.beginnings(side) {
                for n in 0..<60 {
                    let p = Prelude(attacking: side, seed: UInt64(n + 9)), label = "\(item.id) \(n)"
                    check(p.begin(item.id) && p.beginning.id == item.id, "begin")
                    check((p.host.target != nil) == (item.id == .strike || item.id == .out), "\(label): captains pick the place")
                    spaced(p.host.posts, label)
                    for post in p.host.posts where p.host.column(of: post.id) == nil {
                        check(p.host.attacker ? post.z > 5 && !(abs(post.x) < 50 && post.z < 33.9) : post.z < -8 && abs(post.x) < 47, "\(label): \(post) stands on its own side")
                        check(!Site.buildings.contains { Prelude.covers($0, post.x, post.z, 2.9, 2.9) }, "\(label): company \(post.id) stands in a building")
                    }
                    check(p.host.posts.count == Siege.half && p.host.wings.count == 4 && p.host.wings.allSatisfy { Prelude.legal($0.task) }, "\(label): whole army, real places")
                    check(p.host.effects != SiegeStart.Effects() && !p.host.preparations.isEmpty && p.siege().preparations.count >= p.host.preparations.count && p.host.preparations.allSatisfy(Prelude.working.contains), "every preparation does something")
                    if side { check(p.host.wings.allSatisfy { w in (0...5).contains(w.task.zone) || p.host.columns.contains { $0.wing == w.id && $0.zones.last == w.task.zone } }, "\(label): far wings are on the way") }
                    if n == 0 { print("     \(label): \(p.host.wings.map { "\(Prelude.captains[$0.captain].surname) \($0.task.act) \(Site.zones[$0.task.zone].name)" }.joined(separator: ", "))") }
                }
            }
        }
        for w in Prelude.captains.flatMap({ [$0.title, $0.good, $0.bad] }) + [true, false].flatMap({ s in Prelude.beginnings(s).flatMap { [$0.name, $0.line] } + [Prelude.ending(s)] }) {
            check(!["lane", "unit", "objective", "deploy", "courtyard", "main attack", "!"].contains { w.lowercased().contains($0) }, "plain words: \(w)")
        }
        for side in [true, false] {
            var seen = Set<String>()
            for seed in 0..<300 {
                let p = Prelude(attacking: side, seed: UInt64(seed)), foe = p.start.host(!side)
                seen.insert(foe.beginning.rawValue + (foe.target.map { "\($0.zone)" } ?? ""))
                p.begin(p.beginnings[seed % 4].id)
                check(p.start.host(!side) == foe, "enemy ignores the player")
            }
            check(seen.count >= 6, "enemy varies \(seen)")
        }
        print("ok   beginnings fill in everything")
    }

    static func flanks() {
        let host = Prelude.draft(attacker: true, .decide, nil), orcs = host.wings[0], rams = host.wings[1], goblins = host.wings[2]
        let low = Prelude.route(host, goblins, [0, 5, 6, 7, 10], torches: true)!, high = Prelude.route(host, goblins, [0, 5, 19, 20, 10], torches: true)!
        let dark = Prelude.route(host, goblins, high.zones, torches: false)!, heavy = Prelude.route(host, orcs, high.zones, torches: true)!
        print(String(format: "     goblins to the Pass road: shoulder %.0f to %.0f min, ridge %.0f to %.0f min, ridge in the dark %.0f to %.0f min, orcs on the ridge %.0f to %.0f min",
                     low.earliest / 60, low.latest / 60, high.earliest / 60, high.latest / 60, dark.earliest / 60, dark.latest / 60, heavy.earliest / 60, heavy.latest / 60))
        check(high.latest > low.latest && high.loss > low.loss && high.energy < low.energy && high.hidden > low.hidden, "the ridge costs more and hides better")
        check(dark.latest > high.latest && dark.loss > high.loss && dark.hidden > high.hidden, "going dark is slower, riskier and better hidden")
        check(heavy.latest > high.latest && heavy.loss > high.loss && Prelude.routes(host, rams, to: 10).isEmpty, "goblins climb best, rams stay below")
        for r in Prelude.routes(host, goblins, to: 10) { check(zip(r.zones, r.zones.dropFirst()).allSatisfy { Prelude.path($0, $1) != nil } && r.zones.allSatisfy { !Site.zones[$0].inside }, "a route follows open ground") }
        print("ok   routes and columns")
    }

    static func handover() {
        var columns = 0, bad: [String] = [], slow = 0.0
        for side in [true, false] {
            for seed in 0..<60 {
                let make = { () -> Prelude in
                    let p = Prelude(attacking: side, seed: UInt64(seed))
                    p.begin(p.beginnings[seed % 4].id)
                    p.advance()
                    p.wait()
                    return p
                }
                let began = Date(), p = make()
                slow = max(slow, Date().timeIntervalSince(began))
                let q = make()
                check(data(p.start) == data(q.start), "same seed, same start")
                check(try! JSONDecoder().decode(SiegeStart.self, from: data(p.start)) == p.start, "Codable")
                let start = p.start
                let gone = Set((start.attackers.posts + start.defenders.posts).map(\.id).filter { start.host($0 < Siege.half).column(of: $0) != nil })
                columns += start.attackers.columns.count
                var last = (0..<2 * Siege.half).map(p.pose), look = p.look, worst = 0.0, cues: [Prelude.Cue] = []
                var tight = [99.0, 99.0], pair = ["", ""]
                while p.stage == .approach {
                    p.step(1.0 / 30)
                    q.step(1.0 / 60)
                    q.step(1.0 / 60)
                    cues += p.takeCues()
                    let next = (0..<2 * Siege.half).map(p.pose)
                    check(zip(last, next).allSatisfy { hypot($0.x - $1.x, $0.z - $1.z) < 0.09 }, "no jump on the march \(seed) \(side) \(p.clock) \(p.duration) \(zip(last, next).enumerated().filter { hypot($0.element.0.x - $0.element.1.x, $0.element.0.z - $0.element.1.z) > 0.09 })")
                    check(p.stage == .battle || zip(next, (0..<2 * Siege.half).map(q.pose)).allSatisfy { abs($0.x - $1.x) < 1e-6 && abs($0.z - $1.z) < 1e-6 }, "frame rate independence")
                    for i in 0..<2 * Siege.half {
                        for j in 0..<i where (i < Siege.half) == (j < Siege.half) {
                            let gap = max(abs(next[i].x - next[j].x) / 6, abs(next[i].z - next[j].z) / 5)
                            let side = i < Siege.half ? 0 : 1
                            if gap < tight[side] { tight[side] = gap; pair[side] = "\(i),\(j) at \(Int(p.clock))" }
                        }
                        check(abs(next[i].z) > 3.6 || abs(next[i].x) > 47 || i >= Siege.half && Prelude.gateX.contains { abs($0 - next[i].x) < 0.01 } && p.gateOpen(Prelude.gateX.firstIndex { abs($0 - next[i].x) < 0.01 }!) > 0.99, "walls are solid, gates open")
                    }
                    let now = p.look
                    worst = max(worst, abs(now.x - look.x), abs(now.z - look.z), abs(now.distance - look.distance), abs(now.angle - look.angle) * 30)
                    look = now
                    last = next
                }
                check(worst < 1.8, "camera is smooth \(worst)")
                check(p.look == Prelude.overview(side), "camera lands on the overview")
                for post in p.start.attackers.posts + p.start.defenders.posts {
                    let at = p.pose(post.id)
                    check(at.x == post.x && at.z == post.z && at.moving == gone.contains(post.id), "march ends on the post")
                    check(p.torch(post.id) == 0 || gone.contains(post.id), "torches out")
                }
                check((0..<3).allSatisfy { p.gateOpen($0) == 0 } && p.dusk == 0, "gates shut, night")
                check(!cues.isEmpty && zip(cues, cues.dropFirst()).allSatisfy { $0.time <= $1.time }, "cues in order")
                if tight[0] <= 0.85 || tight[1] <= 0.7 || p.duration > 95 { bad.append("\(side) \(seed) \(p.host.beginning): \(tight) \(pair) \(p.duration) s") }
                let end = p.duration
                check(!cues.contains { $0.time > end - 14 && $0.time < end } && cues.filter { $0.sound == .bowVolley }.count <= 1, "silence before the first volley")
                check(p.start == start, "nothing happens before the battle")
                joined(p, last, "\(side) \(seed)")
                for c in start.attackers.columns {
                    let men = start.attackers.wings.first { $0.id == c.wing }!.companies.map(p.pose), next = Site.zones[c.zones[0]].at
                    if c.zones[0] == 0 || !men.allSatisfy({ hypot($0.x - next.x, $0.z - next.z) < 110 && !($0.z < 52 && abs($0.x) < 47) }) { bad.append("\(side) \(seed): the column is out on its road \(c.zones) \(men)") }
                }
                if seed < 4 || tight[1] < 0.8 { print(String(format: "     march %.0f s, closest attackers %.2f (%@), defenders %.2f (%@), %d cues", p.duration, tight[0], pair[0], tight[1], pair[1], cues.count)) }
            }
        }
        print(String(format: "     slowest plan %.0f ms", slow * 1000))
        check(bad.isEmpty, "companies keep clear and on their roads, 95 s at most:\n" + bad.joined(separator: "\n"))
        check(columns > 10, "columns march")
        print("ok   handover: codable, continuous, no damage or clock before battle")
    }

    static func joined(_ p: Prelude, _ last: [Prelude.Pose], _ label: String) {
        let made = p.siege(), siege = Siege(made)
        check(made.placements.count == 2 * Siege.half && made.intents.count == 8 && made.attacker == p.attacking && made.seed == p.seed, "\(label): whole start")
        for u in siege.units {
            let was = last[u.id]
            check(u.hp == 1 && hypot(u.x - was.x, u.z - was.z) < 3, "\(label): company \(u.id) stands at \(was) but Siege has \(u.x), \(u.z)")
        }
        for host in [p.start.attackers, p.start.defenders] {
            for w in host.wings {
                let s = siege.night.wings[(w.captain + 4) % 8]
                check(s.attacker == host.attacker && s.captain == w.captain && s.name == Prelude.captains[w.captain].surname, "\(label): \(s.name)")
                check(siege.night.companies.filter { $0.wing == s.id }.map(\.id) == w.companies, "\(label): companies of \(s.name)")
                check(s.intent == made.intents[s.id], "\(label): intent of \(s.name)")
                check(siege.send(.intent(wing: s.id, s.intent), for: s.attacker) != nil, "\(label): Siege takes \(s.intent)")
            }
        }
    }

    static func joining() {
        for side in [true, false] {
            for item in Prelude.beginnings(side) {
                for at in [0.5, 14, 33, 60, 999] {
                    let p = Prelude(attacking: side, seed: 7, beginning: item.id)
                    p.advance()
                    p.wait()
                    p.step(at)
                    let was = (0..<2 * Siege.half).map(p.pose)
                    p.interrupt()
                    joined(p, was, "\(item.id) at \(at)")
                    let siege = Siege(p.siege())
                    for _ in 0..<Int(60 * Siege.rate) { siege.tick() }
                    check(siege.winner == nil && siege.units.allSatisfy { $0.x.isFinite && $0.z.isFinite && $0.hp > 0.5 }, "\(item.id) at \(at): a sound first minute")
                    if at == 999 { print("     \(item.id): " + siege.night.wings.map { "\($0.name) \($0.intent.posture) \(Siege.name($0.intent.aim))" }.joined(separator: ", ")) }
                }
            }
        }
        for n in Siege.roster { check(Prelude.captains[n.id].id == n.id && Prelude.captains[n.id].surname == n.name && Prelude.captains[n.id].attacker == (n.id > 3), "same captains as Siege") }
        print("ok   Siege starts from the prelude")
    }

    static func night() {
        var shown = 0, held = 0, far = 0.0, words = Set<String>()
        for seed in 1...16 {
            for side in [true, false] {
                var given = Nightfall.night(seed: UInt64(seed), attacker: side).start
                if seed > 8 { given.arrivals[seed % 12] = Siege.Arrival(at: 300, from: Site.Spot(-37, 0)) }
                let p = Prelude(attacking: side, seed: UInt64(seed), beginning: Prelude.beginnings(side)[seed % 4].id, night: given), label = "night \(seed) \(side)"
                p.advance()
                p.wait()
                let seen = (0..<2 * Siege.half).map { p.pose($0).here }
                if seed % 5 == 0 { p.step(20); p.interrupt() }
                while p.stage == .approach {
                    p.step(0.5)
                    check(seen == (0..<2 * Siege.half).map { p.pose($0).here } && (0..<Siege.half).allSatisfy { seen[$0] || p.torch($0) == 0 }, "\(label): nobody comes or goes")
                }
                if seed > 8 { check(p.pose(seed % 12).here, "\(label): one waits where Siege has it") }
                let last = (0..<2 * Siege.half).map(p.pose), made = p.siege(), siege = Siege(made)
                check(made.seed == given.seed && made.arrivals == given.arrivals && made.tuning == given.tuning && made.attacker == side, "\(label): the night keeps its own numbers")
                if seed % 4 == 0, seed % 5 != 0 {
                    var same = made, base = given
                    same.placements.sort { $0.id < $1.id }
                    base.placements.sort { $0.id < $1.id }
                    base.attacker = side
                    base.difficulty = same.difficulty
                    check(same == base, "\(label): left to the captains, the night stays as it was made")
                    check(side == false || (0..<Siege.half).contains { seen[$0] && p.pose($0).here }, "\(label): somebody marches")
                }
                for q in given.placements { check(made.placements.first { $0.id == q.id }?.morale == q.morale, "\(label): courage of \(q.id)") }
                for u in siege.units { check((u.hp > 0) == last[u.id].here && last[u.id].here == seen[u.id], "\(label): \(u.id) is shown only if Siege has it") }
                for tick in 0...60 {
                    if tick > 0 { siege.tick() }
                    for u in siege.units where last[u.id].here {
                        far = max(far, hypot(u.x - last[u.id].x, u.z - last[u.id].z))
                        check(u.hp > 0 && far < 2, "\(label): \(u.id) is \(far) m away after \(tick) ticks")
                    }
                }
                shown += last.filter(\.here).count
                held += last.filter { !$0.here }.count
                if let w = p.coming { words.insert(w) }
                check((p.coming != nil) == given.arrivals.contains { ($0.key < Siege.half) == side && $0.value.at >= 30 }, "\(label): the plan tells who is still to come")
            }
        }
        print(String(format: "     %d companies shown, %d still to come, farthest in the first second %.2f m", shown, held, far))
        for w in words.sorted().prefix(3) { print("     \(w)") }
        print("ok   the night's arrivals count")
    }

    static func sizes() {
        var far = 0.0, close = 99.0, runs = 0
        for (n, hosts) in [[20, 12], [12, 20], [4, 4], [4, 20], [20, 4], [17, 9], [12, 12]].enumerated() {
            for side in [true, false] {
                for seed in 1...4 {
                    let base = Nightfall.night(seed: UInt64(seed), attacker: side).start
                    var given = base.enlarged(hosts: hosts, machines: [n % 5, (n + 2) % 5])
                    given.difficulty = 3
                    let p = Prelude(attacking: side, difficulty: 3, seed: UInt64(seed), beginning: Prelude.beginnings(side)[seed % 4].id, night: given), label = "\(hosts) \(side) \(seed)"
                    let count = hosts[0] + hosts[1]
                    p.advance()
                    p.wait()
                    check(p.berths.count == count && p.berths.filter(\.attacker).count == hosts[0] && (0..<count).allSatisfy { p.attacks($0) == given.berths[$0].attacker } && !p.attacks(count), "\(label): sides come from the berths")
                    let whole = p.start
                    check(whole.attackers.posts.map(\.id) == given.berths.filter(\.attacker).map(\.id) && whole.defenders.posts.map(\.id) == given.berths.filter { !$0.attacker }.map(\.id), "\(label): everyone has a post")
                    for h in [whole.attackers, whole.defenders] { for q in h.posts { check(q.kind == given.berths[q.id].kind && h.wing(of: q.id).map { Prelude.wing($0.captain) } == given.berths[q.id].wing, "\(label): trade and wing of \(q.id)") } }
                    let seen = (0..<count).map { p.pose($0).here }
                    if seed == 2 { p.step(20); p.interrupt() }
                    while p.stage == .approach {
                        p.step(0.5)
                        check((0..<count).allSatisfy { p.attacks($0) || p.torch($0) == 0 } && p.duration < 120, "\(label): only the host carries torches")
                    }
                    let last = (0..<count).map(p.pose), made = p.siege(), siege = Siege(made)
                    check(made.hosts == given.hosts && made.machines == given.machines && made.difficulty == 3 && siege.units.count == count && siege.night.engines.count == given.engines.reduce(0, +), "\(label): size, engines and level stay")
                    for tick in 0...60 {
                        if tick > 0 { siege.tick() }
                        for u in siege.units {
                            check(tick > 0 || (u.hp > 0) == last[u.id].here && last[u.id].here == seen[u.id], "\(label): \(u.id) is shown only if Siege has it")
                            if last[u.id].here { far = max(far, hypot(u.x - last[u.id].x, u.z - last[u.id].z)) }
                        }
                        check(far < 2, "\(label): nobody jumps, \(far)")
                    }
                    if seed == 1 || seed == 3 {
                        let mine = (side ? whole.attackers : whole.defenders).posts.filter { last[$0.id].here && whole.host(side).column(of: $0.id) == nil }
                        for a in mine { for b in mine where a.id < b.id { close = min(close, max(abs(a.x - b.x) / Prelude.spacing.x, abs(a.z - b.z) / Prelude.spacing.z)) } }
                    }
                    runs += 1
                }
            }
        }
        check(close > 0.99, "own places overlap: \(close)")
        print(String(format: "     %d starts, farthest in the first second %.2f m, closest places %.2f of the spacing", runs, far, close))
        print("ok   any size from 4 to 20 companies a side")
    }

    static func ahead() {
        var calls = [0.0, 0.0, 0.0, 0.0], plan = 0.0, held = 0, runs = 0
        func timed(_ n: Int, _ work: () -> Void) {
            let t = Date()
            work()
            calls[n] = max(calls[n], Date().timeIntervalSince(t) * 1000)
        }
        for side in [true, false] {
            for seed in 0..<5 {
                for id in Prelude.beginnings(side).map(\.id) {
                    let t = Date()
                    var p: Prelude!
                    timed(0) { p = Prelude(attacking: side, seed: UInt64(seed)) }
                    timed(1) { check(p.consider(id) && p.beginning.id == .decide, "a glance chooses nothing") }
                    timed(2) { check(p.begin(id) && p.advance() && p.stage == .approach, "one press") }
                    runs += 1
                    while !p.ready {
                        held += 1
                        timed(3) {
                            p.step(1.0 / 60)
                            _ = (0..<2 * Siege.half).map(p.pose)
                            _ = (p.look, p.duration, p.gateOpen(1), p.torch(0), p.takeCues())
                        }
                        check(p.ready || p.clock == 0, "the march waits for its plan")
                        Thread.sleep(forTimeInterval: 0.004)
                    }
                    plan = max(plan, Date().timeIntervalSince(t) * 1000)
                    let q = Prelude(attacking: side, seed: UInt64(seed), beginning: id)
                    q.advance()
                    q.wait()
                    p.step(30 - p.clock)
                    q.step(30)
                    check(p.start == q.start && p.takeCues() == q.takeCues() && (0..<2 * Siege.half).allSatisfy { p.pose($0) == q.pose($0) }, "planned ahead or not, the same march")
                }
            }
            let p = Prelude(attacking: side, seed: 3), ids = p.beginnings.map(\.id)
            for id in ids { p.consider(id) }
            for id in ids { p.begin(id); p.wait() }
            for id in ids + ids.reversed() { check(p.begin(id) && p.ready, "plans are kept") }
            let q = Prelude(attacking: side, seed: 3)
            q.begin(ids[1])
            q.skip()
            check(q.stage == .battle && q.ready && q.beginning.id == ids[1], "skip does not lose the plan")
        }
        print(String(format: "     longest call: create %.1f ms, consider %.1f, begin and advance %.1f, frame while waiting %.1f; longest plan %.0f ms; %d frames held in %d runs", calls[0], calls[1], calls[2], calls[3], plan, held, runs))
        print("ok   the march is planned ahead")
    }

    static func walls() {
        var dice = Prelude.Chance(913), worst = 0.0
        let shots = Prelude.shots()
        check(shots.count == 78 && Prelude.gateX == [-30, 0, 30], "gates and arrows")
        for (n, s) in shots.enumerated() {
            let from = SIMD3([-30.0, 0, 30][n / 26] + dice.spread(10), 8.6, -1 + dice.spread(0.5)), to = SIMD3(from.x + dice.spread(2), 0.25, 24 + dice.spread(5))
            let delay = dice.next() * 0.7, time = 2.3 + dice.spread(0.15), a = s.from - from, b = s.to - to
            check(s.delay == delay && s.time == time && max(abs(a.x), abs(a.z), abs(b.x), abs(b.z), abs(a.y - Site.height(from.x, 0)), abs(b.y - Site.height(to.x, to.z))) < 1e-9, "arrow \(n) flies as before: \(a) \(b)")
            worst = max(worst, abs(a.y), abs(b.y))
        }
        let volley = Site.deck(Site.Spot(0, -2), on: 0) + 1.6 - 8
        print(String(format: "     arrows start and land within %.4f m of before, volley sound %.4f m", worst, volley))
        check(worst < 0.25 && abs(volley - Site.height(0, 0)) < 1e-9, "only the ground of Site is added")
        for id in 0..<3 { check(Site.course.legs[Site.course.gates[id]].out == Site.Spot(0, 1) && Site.gates[id].width == 7 && Site.gates[id].at.z == 0, "front gates face the field") }
        for side in [true, false] {
            for id in Prelude.beginnings(side).map(\.id) {
                let p = Prelude(attacking: side, seed: 5, beginning: id)
                p.advance()
                p.wait()
                var sounds: [Prelude.Cue] = [], gap = 0.0, low = 99.0
                while p.stage == .approach {
                    p.step(0.1)
                    sounds += p.takeCues()
                    let l = p.look, up = { (_: Double, _: Double) in 7.0 }
                    let flat = p.camera(ground: { _, _ in 0 }, floor: { _, _ in 1.5 }), high = p.camera(ground: up, floor: { _, _ in 8.5 })
                    let plain = CameraPose(x: l.x, z: l.z, rise: 0, angle: l.angle, pitch: l.pitch, distance: l.distance)
                    let a = flat.eye - plain.eye, b = high.eye - flat.eye
                    gap = max(gap, abs(a.x), abs(a.y), abs(a.z), abs(b.x), abs(b.y - 7), abs(b.z))
                    let real = p.camera(ground: Site.height, floor: { Site.height($0, $1) + 1.5 })
                    low = min(low, real.eye.y - Site.height(real.eye.x, real.eye.z))
                }
                check(gap < 1e-6 && low > 1.49, "camera keeps its view on flat ground and rides on raised ground \(gap) \(low)")
                for c in sounds where c.sound != .thunderFar && c.sound != .bowVolley { check((0.9...14.1).contains(c.y - Site.height(c.x, c.z)), "\(c.sound) lies over the ground at \(c.x), \(c.z)") }
            }
        }
        print("ok   today's walls give today's arrows, gates and sounds")
    }

    static func main() {
        let suites: [(String, () -> Void)] = [("stages", stages), ("planning", planning), ("flanks", flanks), ("handover", handover), ("joining", joining), ("walls", walls), ("ahead", ahead), ("night", night), ("sizes", sizes)]
        let chosen = CommandLine.arguments.dropFirst()
        for (name, run) in suites where chosen.isEmpty || chosen.contains(name) { run() }
    }
}
