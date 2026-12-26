import Foundation

@main struct UnderCheck {
    nonisolated(unsafe) static var bad = 0
    static func holds(_ name: String, _ ok: Bool, _ note: String = "") { if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", name, note) }

    struct Run { var won = false, lost = 0.0, men = 40.0, clock = 0.0, alarm = false, stage = Under.Stage.creeping }

    static func one(_ seed: UInt64, _ facts: Under.Facts, attacker: Bool = true, errand: Under.Errand = .unbar, scene: Under.Scene, light: Double = 0.2, soaked: Int = 0) -> Run {
        var u = Under(facts, seed: seed), r = Run()
        for _ in 0..<soaked { _ = u.step(1, scene) }
        guard u.enter(attacker, company: 9, men: 40, errand: errand, light: light, at: 0) else { return r }
        while r.clock < 4000, let p = u.party, p.stage != .home, p.stage != .taken {
            for d in u.step(1, scene) { if d == .alarm { r.alarm = true } }
            r.clock += 1
        }
        r.won = u.party!.won; r.lost = u.party!.lost; r.men = u.party!.men; r.stage = u.party!.stage
        return r
    }

    static func many(_ name: String, _ facts: (UInt64) -> Under.Facts, n: Int = 400, errand: Under.Errand = .unbar, attacker: Bool = true, scene: Under.Scene, soaked: Int = 0) -> (won: Double, lost: Double, time: Double) {
        let runs = (0..<n).map { one(UInt64($0) + 1, facts(UInt64($0) + 1), attacker: attacker, errand: errand, scene: scene, soaked: soaked) }
        let won = Double(runs.filter(\.won).count) / Double(n), lost = runs.reduce(0) { $0 + $1.lost } / Double(n), time = runs.reduce(0) { $0 + $1.clock } / Double(n), alarm = Double(runs.filter(\.alarm).count) / Double(n)
        print(String(format: "     %-46@ did it %3.0f%%  heard %3.0f%%  lost %4.1f of 40  %4.0f s", name as NSString, won * 100, alarm * 100, lost, time))
        for r in runs { if abs(r.men + r.lost - 40) > 0.01 || r.men < 0 { holds("men are never made or lost from the count", false, "\(r)"); break } }
        return (won, lost, time)
    }

    static func model() {
        var known = Under.Facts(); known.knows = [true, true]
        let calm = Under.Scene(clock: 0, storm: 0, din: 0.3, gate: 9, help: 70, men: 40)
        print(String(format: "     one man in light kit with a lantern %.0f s, in the dark %.0f s, in mail in the dark %.0f s", Under.seconds("mouth", "ladder", light: 0.2), Under.seconds("mouth", "ladder", light: 0), Under.seconds("mouth", "ladder", light: 0, armour: 13)))
        let clear = many("clear way, nobody listening", { _ in known }, scene: calm)
        let guarded = many("clear way, six men posted", { _ in var f = known; f.post = 6; return f }, scene: calm)
        let listened = many("clear way, two men listening", { _ in var f = known; f.post = 2; return f }, scene: calm)
        let barred = many("store barred, nobody listening", { _ in var f = known; f.barred = true; return f }, scene: calm)
        let drawn = many("as nights are drawn, host knows", { s in var f = Under.Facts.draw(s); f.knows[0] = true; return f }, scene: calm)
        var wet = calm; wet.storm = 0.95
        let storm = many("after eight minutes of storm", { _ in known }, scene: wet, soaked: 480)
        var none = calm; none.gate = nil
        let alone = many("no friends at any gate", { s in var f = Under.Facts.draw(s); f.knows[0] = true; return f }, scene: none)
        let sally = many("the ward goes out to strike", { s in var f = Under.Facts.draw(s); f.knows[1] = true; return f }, errand: .strike, attacker: false, scene: Under.Scene(clock: 0, storm: 0, din: 0, gate: nil, help: 60, men: 60, prey: 3))
        let single = (0..<400).map { k -> Run in
            var u = Under(known, seed: UInt64(k) + 1), o = Run()
            guard u.enter(true, company: 9, men: 1, errand: .look, at: 0) else { return o }
            while o.clock < 3000, let q = u.party, q.stage != .home, q.stage != .taken { for d in u.step(1, calm) where d == .alarm { o.alarm = true }; o.clock += 1 }
            o.won = u.party!.won; return o
        }
        holds("one person alone can come up, look round and leave, mostly unheard", Double(single.filter { $0.won && !$0.alarm }.count) / 400 > 0.75, "\(single.filter(\.won).count) of 400, \(single.filter(\.alarm).count) heard")
        holds("an open, unheard way mostly works", clear.won > 0.6)
        holds("six posted men mostly end it", guarded.won < 0.15 && guarded.lost < 25, String(format: "%.2f", guarded.won))
        holds("listeners cut the chance at least in half", listened.won < clear.won * 0.6)
        holds("a barred store costs chance", barred.won < clear.won)
        holds("as drawn it is a gamble", drawn.won > 0.2 && drawn.won < 0.5, String(format: "%.2f", drawn.won))
        holds("a storm makes it slower or worse", storm.won < clear.won || storm.time > clear.time * 1.1)
        holds("without friends at a gate it still can burn the stores", alone.won > 0.1 && alone.won < 0.5)
        holds("the ward's way out works both ways", sally.won > 0.3)
        let a = one(7, Under.Facts.draw(7), scene: calm), b = one(7, Under.Facts.draw(7), scene: calm)
        holds("the same seed gives the same night", a.clock == b.clock && a.men == b.men)
        var who = [0, 0, 0, 0]
        for s in 1...4000 { let f = Under.Facts.draw(UInt64(s)); who[(f.knows[0] ? 1 : 0) + (f.knows[1] ? 2 : 0)] += 1 }
        holds("who knows: nobody about half, one side four in ten, both one in ten", abs(who[0] - 2000) < 120 && abs(who[1] - 800) < 100 && abs(who[2] - 800) < 100 && abs(who[3] - 400) < 80, "\(who)")
        print(bad == 0 ? "UNDER PASSES" : "UNDER FAILS \(bad)")
    }

    static func night(_ seed: UInt64, _ kind: String) -> String {
        let evening = Nightfall.night(seed: seed, attacker: true)
        var start = evening.start
        start.led = true
        start.rival = true
        var f = Under.Facts.draw(seed), host = UnderLink.Play.none, ward = UnderLink.Play.none
        switch kind {
        case "none": break
        case "walk": host = .walk
        case "host": f.knows = [true, false]; host = .always
        case "clean": f = Under.Facts(); f.knows = [true, false]; host = .always
        case "posted": f.knows = [true, true]; f.post = 6; host = .always
        case "ward": f.knows = [false, true]; ward = .always
        default: host = .natural; ward = .natural
        }
        let link = UnderLink(seed: seed, facts: f, host: host, ward: ward, rain: evening.sky.beats), s = Siege(start, modules: kind == "bare" ? [] : [link])
        s.spectating = true
        while s.winner == nil { s.tick(); if s.night.ticks % 600 == 0 { _ = s.drain() } }
        return "\(kind),\(seed),\(s.winner! ? 1 : 0),\(Int(s.clock)),\(s.night.line),\(link.state.log.joined(separator: "; "))"
    }

    static func saved(_ nights: Int) {
        var quiet = 0, busy = 0, wrong = 0
        for n in 1...nights {
            let seed = UInt64(n) &* 7919, evening = Nightfall.night(seed: seed, attacker: true)
            var start = evening.start, dice = Siege.Dice(seed: seed, stream: 0x5AFE)
            start.led = true
            start.rival = true
            var f = Under.Facts.draw(seed)
            if n % 2 == 0 { f.knows = [true, n % 4 == 0] }
            let play: UnderLink.Play = n % 2 == 0 ? .always : .natural, link = UnderLink(seed: seed, facts: f, host: play, ward: play, rain: evening.sky.beats), s = Siege(start, modules: [link]), stop = 60 + 1900 * dice.next()
            s.spectating = true
            while s.winner == nil && s.clock < stop { s.tick(); if s.night.ticks % 600 == 0 { _ = s.drain() } }
            let other = UnderLink(seed: seed &+ 1, host: .none, ward: .none)
            guard let a = link.save() else { wrong += 1; print("night \(seed) at \(Int(s.clock)): nothing saved"); continue }
            other.resume(a)
            if other.state != link.state || other.save() != a || link.save() != a { wrong += 1; print("night \(seed) at \(Int(s.clock)): not the same") }
            if link.state.due.contains(where: { $0 == nil }) { quiet += 1 }
            if link.state.plan != nil || link.state.under.party != nil { busy += 1 }
        }
        holds("save, load, save gives the same bytes", wrong == 0 && quiet > 0 && busy > 0, "\(nights) nights, \(wrong) wrong, \(quiet) with a side that never goes, \(busy) with a party on its way")
    }

    static func main() {
        let a = CommandLine.arguments
        if a.count == 2, a[1] == "saved" { saved(50); exit(bad == 0 ? 0 : 1) }
        guard a.count >= 4 else { model(); exit(bad == 0 ? 0 : 1) }
        let kinds = a[1].split(separator: ",").map(String.init), from = Int(a[2])!, to = Int(a[3])!, jobs = kinds.flatMap { k in (from...to).map { (k, UInt64($0)) } }
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 4) { part in
            for n in stride(from: part, to: jobs.count, by: 4) { let line = night(jobs[n].1, jobs[n].0); lock.lock(); print(line); lock.unlock() }
        }
    }
}
