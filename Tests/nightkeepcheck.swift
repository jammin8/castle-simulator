import Foundation

final class Leap: RunClock, @unchecked Sendable {
    private let state = NSCondition()
    private var time = 0.0
    private var limit = 0.0
    private var parked = false
    private var gate: NSCondition?

    func now() -> Double { state.withLock { time } }

    func wait(_ gate: NSCondition, until: Double?) {
        state.lock()
        self.gate = gate
        if let until, until <= limit { time = max(time, until); state.unlock(); return }
        time = max(time, limit)
        parked = true
        state.broadcast()
        state.unlock()
        gate.wait()
    }

    func run(to end: Double) {
        rest()
        state.lock()
        let gate = gate!
        state.unlock()
        gate.lock()
        state.lock()
        limit = end
        parked = false
        state.unlock()
        gate.signal()
        gate.unlock()
        rest()
    }

    func rest() {
        state.lock()
        while !parked { state.wait() }
        state.unlock()
    }
}

final class Box<T>: @unchecked Sendable { var value: Result<T, Error>? }

struct Trace: Equatable {
    var marks: [Int: UInt64] = [:]
    var winner: Bool?
    var end = 0

    mutating func mark(_ night: Night) {
        let digest = night.digest
        if digest == 0 { NightKeepCheck.check(false, "no fingerprint at \(night.tick)") }
        marks[night.tick] = digest
        winner = night.winner
        end = night.tick
    }

    func parts(from other: Trace) -> Int? {
        for tick in Set(marks.keys).union(other.marks.keys).sorted() where marks[tick] != other.marks[tick] { return tick }
        return nil
    }
}

@main struct NightKeepCheck {
    nonisolated(unsafe) static var bad = 0
    nonisolated(unsafe) static var kit = Night.kit
    nonisolated(unsafe) static var taken = 0
    static let gap = 600

    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    static func say(_ words: String) { print(words); fflush(stdout) }
    static func check(_ ok: Bool, _ words: String) {
        if !ok { bad += 1 }
        say((ok ? "ok   " : "FAIL ") + words)
    }

    static func grab<T>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
        let box = Box<T>(), done = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.value = .success(try await work()) } catch { box.value = .failure(error) }
            done.signal()
        }
        done.wait()
        return try box.value!.get()
    }

    static func orders(_ night: Night, _ dice: inout Siege.Dice) {
        guard case .commander(let attacker) = night.reins.seat else { return }
        let wings = night.siege.night.wings.filter { $0.attacker == attacker }
        func pick(_ n: Int) -> Int { min(n - 1, Int(dice.next() * Double(n))) }
        let wing = wings[pick(wings.count)].id, zone = pick(Site.zones.count)
        let intent = Siege.Intent(aim: .zone(zone), posture: Siege.Posture.allCases[pick(Siege.Posture.allCases.count)], manner: Siege.Manner.allCases[pick(3)])
        let order: Siege.Order = switch pick(7) {
        case 0, 1, 2: .intent(wing: wing, intent)
        case 3: .rally(wing: wing)
        case 4: .support(wing: wing, Siege.Support.allCases[pick(Siege.Support.allCases.count)])
        case 5: .fallBack(wing: wing)
        default: .trust(wing: wing)
        }
        let when: When = switch pick(5) {
        case 0: .time(night.siege.clock + 90)
        case 1: .horn
        case 2: .zoneLost(zone)
        default: .now
        }
        if night.order(Errand(what: .siege(order), when: when, hand: .commander)).order != nil { taken += 1 }
        if pick(4) == 0 { night.order(Errand(what: .signal(.horn, at: zone), hand: .commander)) }
    }

    static func walk(_ night: Night, busy: UInt64? = nil, given: Int = 0, each: (Night) -> Void = { _ in }) -> Trace {
        var trace = Trace()
        while night.phase != .over {
            if let busy, night.tick > given, night.tick % 2700 == 0 {
                var dice = Siege.Dice(seed: busy, stream: UInt64(night.tick))
                orders(night, &dice)
            }
            each(night)
            night.step()
            if night.tick % gap == 0 { trace.mark(night); _ = night.take() }
        }
        trace.mark(night)
        return trace
    }

    static func fresh(_ seed: Int, _ reins: Reins, start attacker: Bool? = nil) throws -> Night {
        var plan = NightPlan.draw(UInt64(seed), kit: kit)
        if let attacker, attacker != plan.start.attacker {
            var start = plan.start
            start.attacker = attacker
            (start.triggers, start.enemyTriggers) = (start.enemyTriggers, start.triggers)
            start.tuning.reinforcementShift[min(2, max(0, start.difficulty))].swapAt(0, 1)
            plan = NightPlan(plan.fall, start: start, kit: kit)
        }
        let night = try Night(plan)
        if let why = night.pass(reins) { check(false, "seed \(seed) pass \(why)") }
        return night
    }

    static func seats(_ seeds: [Int]) throws {
        for seed in seeds {
            let began = now()
            let base = walk(try fresh(seed, .watching()))
            let took = (now() - began) / Double(base.end)
            let person = UInt32((seed * 1237) % (2 * Siege.half * Siege.companySize))
            let ways: [(String, Reins, Bool?)] = [
                ("idle Attack", .leading(true), true),
                ("idle Defend", .leading(false), nil),
                ("idle Defend with the start turned", .leading(false), false),
                ("untouched person \(person)", .being(person), nil),
            ]
            for (name, reins, start) in ways {
                let other = walk(try fresh(seed, reins, start: start))
                let at = base.parts(from: other)
                check(at == nil && base == other, "seats seed \(seed) \(name): \(base.marks.count) marks to \(base.end), winner \(base.winner.map { "\($0)" } ?? "none")" + (at.map { ", parts at \($0)" } ?? ""))
            }
            for round in 0..<2 {
                var dice = Siege.Dice(seed: UInt64(seed), stream: UInt64(5 + round)), cuts = Set<Int>(), turn = 0, refused = 0
                while cuts.count < 12 { cuts.insert(Int(dice.next() * Double(base.end))) }
                let side = Int(person) / Siege.companySize < Siege.half
                let way: [Reins] = round == 0 ? [.being(person), .watching()] : [.leading(side), .being(person, side: side), .leading(side), .watching(side)]
                var last: Night?
                let roving = walk(try fresh(seed, .watching())) { night in
                    last = night
                    guard cuts.contains(night.tick) else { return }
                    if night.pass(way[turn % way.count]) != nil { refused += 1 }
                    turn += 1
                }
                let at = base.parts(from: roving)
                check(at == nil && base == roving && turn == 12 && refused == 0 && last?.passages.count == 12, "seats seed \(seed) \(last?.passages.count ?? 0) passages in one night, \(refused) refused" + (at.map { ", parts at \($0)" } ?? ""))
            }
            say(String(format: "time seed %d %.4f ms a step with marks", seed, took))
        }
    }

    static func ridden(_ seed: Int, _ reins: Reins, pace: Int = 1, crowd: Crowd? = nil, reader: Bool, sweep: Bool, on end: Int) throws -> (Trace, Int, Int, Double) {
        let clock = Leap(), night = try fresh(seed, reins), turn = Box<Double>()
        turn.value = .success(0)
        let height: @Sendable (Double, Double) -> Double = { x, z in sweep ? Site.height(x, z) + sin(x * 0.01 + ((try? turn.value!.get()) ?? 0)) : Site.height(x, z) }
        let runner = NightRunner(night, clock: clock, height: height)
        if pace != 1 { runner.send(.pace(pace)) }
        var trace = Trace(), heard = 0, people = 0, time = 0.0, dice = Siege.Dice(seed: UInt64(seed), stream: 41)
        let beat = NightRunner.beat
        while true {
            for k in 1...20 {
                let to = time + Double(10 * k) * beat
                clock.run(to: to + beat / 2)
                guard reader, k % 4 == 0 || sweep else { continue }
                let frame = runner.latest()
                heard += frame.news.count
                if sweep { turn.value = .success(to) }
                if let crowd, k % 4 == 0 {
                    crowd.eye = Crowd.Eye(x: dice.next() * 400 - 200, y: 5 + dice.next() * 120, z: dice.next() * 500 - 250)
                    crowd.update(stage: frame.stage, dt: 0.04)
                    people = max(people, crowd.soldiers.count)
                }
            }
            time += 200 * beat
            let (tick, mark, winner, over) = try grab { try await runner.ask { ($0.tick, $0.tick % gap == 0 || $0.phase == .over ? $0.digest : 0, $0.winner, $0.phase == .over) } }
            if tick % gap == 0 || over { trace.marks[tick] = mark }
            if (tick % gap == 0 || over) && mark == 0 { check(false, "no fingerprint at \(tick)") }
            trace.winner = winner
            trace.end = tick
            if over || time > Double(end) * beat * 2 { break }
        }
        runner.stop()
        return (trace, heard, people, time / beat)
    }

    static func views(_ seeds: [Int]) throws {
        for seed in seeds {
            let base = walk(try fresh(seed, .watching()))
            let bare = try ridden(seed, .watching(), reader: false, sweep: false, on: base.end)
            var at = base.parts(from: bare.0)
            check(at == nil && base == bare.0, "views seed \(seed) nobody reads: \(bare.0.marks.count) marks" + (at.map { ", parts at \($0)" } ?? ""))
            let full = try ridden(seed, .watching(), crowd: Crowd(seed: UInt64(seed)), reader: true, sweep: true, on: base.end)
            at = base.parts(from: full.0)
            check(at == nil && base == full.0 && full.1 > 0 && full.2 > 0, "views seed \(seed) sweeping camera and ground, crowd of \(full.2), \(full.1) events read" + (at.map { ", parts at \($0)" } ?? ""))
            for side in [true, false] {
                let fast = try ridden(seed, .leading(side), pace: 3, reader: true, sweep: false, on: base.end)
                at = base.parts(from: fast.0)
                check(at == nil && base == fast.0 && fast.3 <= Double(base.end) / 3 + 201, "views seed \(seed) three times as fast, \(base.end) steps in \(Int(fast.3)) beats, leading \(side ? "the attack" : "the defence")" + (at.map { ", parts at \($0)" } ?? ""))
            }
        }
    }

    static func twins(_ seeds: [Int], each: Int) throws {
        for seed in seeds {
            let busy: UInt64? = seed % 2 == 0 ? UInt64(seed) : nil
            let reins: Reins = busy == nil ? .watching() : .leading(seed % 4 == 0)
            var dice = Siege.Dice(seed: UInt64(seed), stream: 77), breath: Int?, bodies = 0, tries = 0, most = (tick: 0, count: 0), deep = (tick: 0, count: 0)
            taken = 0
            let first = try fresh(seed, reins)
            let whole = walk(first, busy: busy) { night in
                if breath == nil, burns(night) { breath = night.tick }
                guard let now = stonework(night)?.bodies.count else { return }
                if now > most.count { most = (night.tick, now) }
                if now < bodies, tries < 600 {
                    tries += 1
                    let n = slumping(night)
                    if n > deep.count { deep = (night.tick, n) }
                }
                bodies = now
            }
            let last = first.modules.map { $0.save() }
            if busy != nil { check(taken > 0, "twins seed \(seed) \(taken) of the random orders were taken") }
            let fight = Double(whole.end - Int(Night.dying.lowerBound) * Night.rate)
            var cuts = Set<Int>()
            while cuts.count < each { cuts.insert(1 + Int(dice.next() * fight)) }
            if let breath { cuts.insert(breath) }
            if most.count > 0 { cuts.insert(most.tick) }
            if deep.count > 0 { cuts.insert(deep.tick) }
            let night = try fresh(seed, reins)
            var met = 0
            while night.phase != .over {
                if let busy, night.tick > 0, night.tick % 2700 == 0 {
                    var dice = Siege.Dice(seed: busy, stream: UInt64(night.tick))
                    orders(night, &dice)
                }
                if cuts.contains(night.tick) {
                    met += 1
                    for module in night.modules {
                        guard let twin = alone(module) else { continue }
                        if twin === module || twin.save() != module.save() { check(false, "seed \(seed) at \(night.tick) \(type(of: module)) gives a twin that differs") }
                    }
                    for twice in [false, true] { try cleared(night, twice, "twins seed \(seed) at \(night.tick)") }
                    for kind in ["save", "copy"] {
                        let before = try night.save(), began = threadTime()
                        let twin = kind == "save" ? try Night(reading: night.save()) : try night.copy()
                        let took = (threadTime() - began) * 1000, same = try twin.save() == before
                        let rest = walk(twin, busy: busy, given: night.tick), ends = zip(night.modules, zip(twin.modules, last)).filter { $1.0.save() != $1.1 }.map { "\(type(of: $0.0))" }
                        let heap = slumping(night), falling = stonework(night)?.bodies.count ?? 0
                        if !ends.isEmpty { check(false, "\(kind) seed \(seed) at \(night.tick) ends the night with other data in \(ends.joined(separator: ", "))") }
                        let parted = rest.marks.keys.sorted().first { rest.marks[$0] != whole.marks[$0] }
                        check(same && parted == nil && rest.end == whole.end && rest.winner == whole.winner, String(format: "%@ seed %d at %d%@, %@%d marks, %d held, %.1f ms", kind, seed, night.tick, busy == nil ? "" : " with orders", (burns(night) ? "in a breath, " : "") + (falling > 0 ? "\(falling) stones in the air, " : "") + (heap > 0 ? "\(heap) places slumping, " : ""), rest.marks.count, night.state.held.count, took) + (parted.map { ", parts at \($0)" } ?? "") + (same ? "" : ", differs at once"))
                    }
                }
                night.step()
                if night.tick % gap == 0 { _ = night.take() }
            }
            check(met == cuts.count && night.digest == whole.marks[whole.end], "twins seed \(seed) \(met) moments, the saved night itself goes on as before")
        }
    }

    static func stonework(_ night: Night) -> Masonry? { night.modules.lazy.compactMap { ($0 as? MasonryLink)?.masonry }.first }

    static func edges(_ walls: Masonry) -> [(x: Double, z: Double)] {
        walls.rubble(since: 0).flatMap { tile in
            (0..<256).filter { [0, 15].contains($0 & 15) || [0, 15].contains($0 >> 4) }.map { (tile.x + Double($0 & 15) + 0.5, tile.z + Double($0 >> 4) + 0.5) }.filter { walls.rubble($0.0, $0.1) > 0 }
        }
    }

    static func cleared(_ night: Night, _ twice: Bool, _ name: String) throws {
        struct Heap: Decodable {
            struct Tile: Decodable { let at: Int }
            let queue: [Int32], tiles: [Tile]
        }
        let first = try night.copy()
        guard let walls = stonework(first) else { return }
        let spots = edges(walls)
        guard !spots.isEmpty else { return }
        for p in spots { _ = walls.clearRubble(x: p.x, z: p.z, radius: 0, volume: 0.001) }
        let heap = try JSONDecoder().decode(Heap.self, from: JSONEncoder().encode(walls)), touched = Set(heap.tiles.map(\.at))
        let fresh = heap.queue.filter { !touched.contains(Int($0) >> 8) }.count
        let second = try Night(reading: first.save())
        guard let other = stonework(second) else { check(false, "\(name) the walls are gone after loading"); return }
        let same = walls.digest == other.digest
        if twice { for p in spots { for w in [walls, other] { _ = w.clearRubble(x: p.x, z: p.z, radius: 0, volume: 0.001) } } }
        let again = walls.digest == other.digest, whole = first.modules.map { $0.save() } == second.modules.map { $0.save() }
        var parted: Int?
        for k in 0..<1800 where first.phase != .over && parted == nil {
            first.step()
            second.step()
            if (k < 120 || k % 60 == 0) && (walls.digest != other.digest || first.digest != second.digest) { parted = first.tick }
        }
        let ends = first.modules.map { $0.save() } == second.modules.map { $0.save() }
        check(same && again && whole && parted == nil && ends, "\(name) cleared at \(spots.count) edges, " + (fresh > 0 ? "\(fresh) squares woken on untouched ground, " : "") + "saved\(twice ? " and cleared again" : ""): loaded \(same), before the step \(again), data \(whole), half a minute on \(ends)" + (parted.map { ", parts at \($0)" } ?? ""))
    }

    static func slumping(_ night: Night) -> Int {
        struct Heap: Decodable { let queue: [Int32] }
        guard let stones = stonework(night), let data = try? JSONEncoder().encode(stones), let heap = try? JSONDecoder().decode(Heap.self, from: data) else { return 0 }
        return heap.queue.count
    }

    static func burns(_ night: Night) -> Bool { night.modules.contains { !(($0 as? FireLink)?.fire.breaths.isEmpty ?? true) } }

    static func scouts(_ seeds: [Int]) throws {
        for seed in seeds {
            let clock = Leap(), beat = NightRunner.beat
            let runner = NightRunner(try fresh(seed, .watching()), clock: clock)
            var dice = Siege.Dice(seed: UInt64(seed), stream: 31)
            let first = Int(dice.next() * 3600)
            clock.run(to: (Double(first) + 0.5) * beat)
            let scout = try grab { try await runner.scout() }
            _ = try grab { try await runner.ask { $0.tick } }
            var said: [Coming] = [], seen: [Data: Int] = [:], leads: [(at: Int, ahead: Int)] = [], marks: [Int: UInt64] = [:], tick = first
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            func hear() {
                var now: [Data: Int] = [:]
                for c in scout.coming() {
                    let key = (try? encoder.encode(c)) ?? Data()
                    now[key, default: 0] += 1
                    if now[key]! > seen[key] ?? 0 { said.append(c); seen[key] = now[key]! }
                }
            }
            hear()
            while true {
                tick += 600
                clock.run(to: (Double(tick) + 0.5) * beat)
                hear()
                let here = try grab { try await runner.ask { ($0.tick, $0.phase, $0.digest) } }
                marks[here.0] = here.2
                if here.1 == .fighting { leads.append((here.0, scout.ahead)) }
                if here.1 == .over || tick > 300_000 { break }
            }
            runner.stop()
            let truth = try fresh(seed, .watching())
            var omens: Omens?, real: [Coming] = [], parted: Int?, same = 0
            while truth.phase != .over {
                if truth.tick == first { omens = Omens(truth.siege); _ = truth.take() }
                truth.step()
                real += omens?.read(truth.siege, truth.take().news, truth.tick) ?? []
                guard let mark = marks[truth.tick] else { continue }
                if mark == truth.digest { same += 1 } else if parted == nil { parted = truth.tick }
            }
            check(parted == nil && same == marks.count && same > 0, "scout seed \(seed) the night with a scout goes on like the one without, \(same) of \(marks.count) marks" + (parted.map { ", parts at \($0)" } ?? ""))
            let end = leads.map(\.ahead).max() ?? 0, least = leads.filter { $0.ahead < end }.map { $0.ahead - $0.at }.min() ?? 0
            var left = real, missing = 0, late = 0
            for one in said {
                if let i = left.firstIndex(where: { $0.kind == one.kind && $0.companies == one.companies && abs($0.from - one.from) <= 1 && $0.at == one.at }) { late = max(late, abs(left[i].from - one.from)); left.remove(at: i) } else { missing += 1 }
            }
            check(missing == 0 && !said.isEmpty && left.isEmpty && least >= Scout.lead, "scout seed \(seed) from \(first): \(said.count) announced, \(real.count) came, \(missing) did not come, \(left.count) unannounced, at most \(late) steps off, least lead \(least)" + (left.first.map { ", for one \($0)" } ?? ""))
        }
        let clock = Leap(), beat = NightRunner.beat
        let runner = NightRunner(try fresh(seeds[0], .watching()), clock: clock)
        let horn = Note.order(Errand(what: .signal(.horn, at: 0), hand: .commander))
        clock.run(to: 60 + beat / 2)
        let scout = try grab { try await runner.scout() }
        var at = 900.0
        clock.run(to: at + beat / 2)
        while at < 2400, !scout.coming().contains(where: { $0.from > Int(at + 20) * Night.rate }) { at += 10; clock.run(to: at + beat / 2) }
        let filled = scout.ahead, many = scout.coming().count
        check(filled == Int(at) * Night.rate + Scout.lead && many > 0, "scout is \(filled - Int(at) * Night.rate) steps ahead at \(Int(at)) s with \(many) announced")
        runner.send(horn)
        clock.run(to: at + 1 + beat / 2)
        check(!scout.spoiled && scout.coming().count > 0, "after a long time an order brings a new copy at once")
        runner.send(horn)
        clock.run(to: at + 5 + beat / 2)
        check(scout.spoiled && scout.coming().isEmpty, "a second order within ten seconds empties the list")
        clock.run(to: at + 12 + beat / 2)
        let other = try grab { try await runner.scout() }
        clock.run(to: at + 14 + beat / 2)
        func firm(_ c: Coming) -> Bool { c.kind != .meets && c.from > Int(at + 14) * Night.rate }
        let mine = scout.coming(), theirs = other.coming(), extra = theirs.filter { !mine.contains($0) }, full = Int(at + 14) * Night.rate + Scout.lead
        check(!scout.spoiled && scout.ahead == full && other.ahead == full && mine.filter(firm) == theirs.filter(firm) && extra.allSatisfy { $0.kind == .meets }, "ten seconds after the last copy the list is whole again: \(scout.ahead - full) and \(other.ahead - full) steps short, \(mine.count) announced, a new scout says \(theirs.count), only it: \(extra.map { "\($0.kind.rawValue) \($0.companies) in \($0.from - Int(at + 14) * Night.rate) steps" })")
        runner.send(.pass(.leading(true)))
        clock.run(to: at + 15 + beat / 2)
        check(scout.gone && scout.coming().isEmpty, "the scout ends when the way changes")
        let refused = (try? grab { try await runner.scout() }) == nil
        check(refused, "no scout while leading")
        runner.stop()
    }

    static func files(_ seeds: [Int]) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nightkeep-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: folder) }
        for seed in seeds {
            var dice = Siege.Dice(seed: UInt64(seed), stream: 13)
            let night = try fresh(seed, .leading(true))
            for _ in 0..<Int(3600 + dice.next() * 40000) { night.step() }
            let data = try night.save(), file = folder.appendingPathComponent(NightFile.name(.command))
            try NightFile.write(data, to: file)
            check(NightFile.open(file).night?.digest == night.digest, "files seed \(seed) reads back, \(data.count) bytes")
            var moved = try night.snapshot()
            moved.land &+= 1
            try NightFile.write(NightFile.encode(moved), to: file)
            let strange = NightFile.open(file)
            check(NightFile.land != 0 && strange.night == nil && strange.words == NightError.land.words, "files seed \(seed) a night from another map is refused in words")
            try NightFile.write(data, to: file)
            try Data("half".utf8).write(to: file.appendingPathExtension("new"))
            check(NightFile.open(file).night?.digest == night.digest, "files seed \(seed) a half written second file changes nothing")
            try NightFile.write(data, to: file)
            check(!FileManager.default.fileExists(atPath: file.appendingPathExtension("new").path), "files seed \(seed) the second name is gone after the swap")
            var harmed: [(String, Data)] = [("empty", Data()), ("another version", Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\(NightFile.word) \(Night.version) ", with: "\(NightFile.word) \(Night.version + 1) ").utf8)), ("noise", Data((0..<5000).map { _ in UInt8(dice.next() * 255) }))]
            for _ in 0..<20 { harmed.append(("cut short", data.prefix(Int(dice.next() * Double(data.count))))) }
            for _ in 0..<40 {
                var one = data
                one[Int(dice.next() * Double(data.count))] ^= UInt8(1 << Int(dice.next() * 8))
                harmed.append(("one bit turned", one))
            }
            var wrong = 0
            for (_, one) in harmed {
                try NightFile.write(one, to: file)
                let got = NightFile.open(file)
                if got.night != nil || got.words != NightError.damaged.words || FileManager.default.fileExists(atPath: file.path) || !FileManager.default.fileExists(atPath: file.appendingPathExtension("unread").path) { wrong += 1 }
            }
            check(wrong == 0, "files seed \(seed) \(harmed.count) harmed files answered in words, \(wrong) not")
        }
        let clock = Leap(), auto = folder.appendingPathComponent("auto")
        let runner = NightRunner(try fresh(seeds[0], .watching()), folder: auto, clock: clock)
        clock.run(to: 59)
        let watched = auto.appendingPathComponent("watched.night"), led = auto.appendingPathComponent("led.night")
        check(!FileManager.default.fileExists(atPath: watched.path), "no file before a minute")
        clock.run(to: 61)
        try grab { try await runner.save(to: auto.appendingPathComponent("asked.night")) }
        check(NightFile.open(watched).night.map { abs($0.tick - 3600) <= 1 } ?? false, "a file after a minute")
        runner.send(.pass(.leading(false)))
        clock.run(to: 70)
        let mark = try grab { try await runner.ask { $0.digest } }
        runner.stop()
        let last = NightFile.open(led).night
        check(last?.digest == mark && last?.reins == .leading(false), "closing writes the led night")
        check(NightFile.open(watched).night != nil, "the watched night is kept beside it")
        try decided(seeds[0], folder.appendingPathComponent("ended"))
        try branches(seeds[0], folder.appendingPathComponent("branches"))
    }

    static func branches(_ seed: Int, _ folder: URL) throws {
        let led = folder.appendingPathComponent("led.night"), watched = folder.appendingPathComponent("watched.night")
        let first = try fresh(seed, .watching())
        clockwork(first, to: 600)
        let second = try first.copy()
        check(second.pass(.leading(true)) == nil, "files seed \(seed) a watched night is taken over")
        clockwork(second, to: 1200)
        func both() throws -> (Bool, Bool) {
            try NightFile.write(first.save(), to: watched)
            try NightFile.write(second.save(), to: led)
            return (true, true)
        }
        func left() -> (Bool, Bool) { (FileManager.default.fileExists(atPath: watched.path), FileManager.default.fileExists(atPath: led.path)) }
        _ = try both()
        NightFile.forget(first.plan, first.passages, 90000, in: folder)
        check(left() == (false, true), "files seed \(seed) the watched night is decided: the led one goes on, \(left())")
        _ = try both()
        NightFile.forget(second.plan, second.passages, 90000, in: folder)
        check(left() == (false, false), "files seed \(seed) the led night is decided: its own start goes too, \(left())")
        clockwork(first, to: 1800)
        _ = try both()
        NightFile.forget(second.plan, second.passages, 90000, in: folder)
        check(left() == (true, false), "files seed \(seed) the led night is decided: the night watched further stays, \(left())")
    }

    static func decided(_ seed: Int, _ folder: URL) throws {
        let clock = Leap(), led = folder.appendingPathComponent("led.night"), watched = folder.appendingPathComponent("watched.night")
        let other = try fresh(seed + 1, .watching())
        for _ in 0..<600 { other.step() }
        let runner = NightRunner(try fresh(seed, .leading(true)), folder: folder, clock: clock)
        clock.run(to: 130)
        let early = FileManager.default.fileExists(atPath: led.path)
        try NightFile.write(other.save(), to: watched)
        var at = 130.0, ended: Night?
        while ended == nil, at < 5000 {
            at += 5
            clock.run(to: at)
            ended = try grab { try await runner.ask { $0.decided ? try $0.copy() : nil } }
        }
        runner.stop()
        check(early && ended != nil && !FileManager.default.fileExists(atPath: led.path), "a decided night leaves no file, decided before \(Int(at)) s")
        check(NightFile.open(watched).night?.digest == other.digest, "the file of another night stays")
        if let ended {
            let last = ended.frame()
            check(last.remembered && last.ending != nil && last.ending == ended.siege.ending, "the frame says how the night ended")
            try NightFile.write(ended.save(), to: led)
            let got = NightFile.open(led)
            check(got.night == nil && got.words == nil, "a file of a decided night opens as no night, without words")
        }
    }

    static func skies(_ seeds: [Int]) throws {
        var walls = 0, breaths = 0
        for seed in seeds {
            let night = try fresh(seed, .watching())
            for _ in 0..<600 { night.step() }
            let cracks = night.plan.start.sections, off = cracks.map { abs(night.siege.night.sections[$0.key] - $0.value) }.max() ?? 0
            walls += cracks.count
            check(off < 0.01, String(format: "sky seed %d %d cracked walls of the plan stand as planned, off by at most %.4f", seed, cracks.count, off))
            var most = 0.0, looks = 0, lit = 0
            func look(_ one: Night) {
                let sky = Weather(one.sky).state
                for module in one.modules {
                    if let fire = module as? FireLink { let c = fire.conditions(one.siege); most = max(most, abs(c.wind.x - sky.wind.x), abs(c.wind.y - sky.wind.y), abs(c.gust - sky.gust), abs(c.rain - 12 * min(1, max(0, sky.rain))), abs(c.temperature - sky.temperature), abs(c.damp - sky.wetness)); looks += 1 }
                    if let beasts = module as? BeastsLink {
                        guard let w = beasts.wind?(one.siege), beasts.flame != nil || !kit.contains("fire") else { most = 99; continue }
                        most = max(most, abs(Double(w.blow.x) - sky.wind.x), abs(Double(w.blow.y) - sky.wind.y), abs(Double(w.gust) - sky.gust))
                        looks += 1
                    }
                }
            }
            while !night.decided {
                night.step()
                if night.tick % gap == 0 { _ = night.take() }
                if night.tick % 300 == 0, try !night.snapshot().breaths.isEmpty { lit += 1 }
                if night.tick % 18000 == 0 {
                    look(night)
                    look(try night.copy())
                    look(try Night(reading: night.save()))
                }
            }
            breaths += lit
            check(most < 1e-4 && looks > 0, String(format: "sky seed %d %d looks in night, copy and file: fire and beasts feel the weather of the picture, off by at most %.6f, breath burning in %d of the looks every 5 s", seed, looks, most, lit))
        }
        check(walls > 0 && (breaths > 0 || !kit.contains("beasts") || !kit.contains("fire")), "sky \(walls) cracked walls and \(breaths) burning breaths over all nights")
    }

    static func keys(_ seeds: [Int]) throws {
        for seed in seeds {
            let clear = try fresh(seed, .leading(true)), here = mustered(clear, from: 600) ?? 0
            let later = Errand(what: .siege(.trust(wing: here)), when: .time(clear.siege.clock + 8), hand: .commander)
            _ = clear.take()
            let promised = clear.order(later).order
            for _ in 0..<7200 { clear.step() }
            let started = NightRunner(clear, frozen: true, clock: Leap()), opening = started.latest()
            check(promised != nil && opening.replies.count == 2 && !opening.news.isEmpty && started.latest().replies.isEmpty, "keys seed \(seed) what waited in the night is told by the runner, \(opening.replies.count) replies, \(opening.news.count) events")
            started.stop()
            let taking = NightRunner(try fresh(seed, .watching()), frozen: true, clock: Leap())
            taking.send(.order(later))
            taking.send(.pass(.being(7)))
            taking.send(.deed(.help(9)))
            taking.send(.pass(.leading(true)))
            _ = try grab { try await taking.ask { $0.tick } }
            let gathered = taking.latest()
            check(gathered.replies.count == 1 && gathered.settled.count == 1 && gathered.reins == .leading(true), "keys seed \(seed) taking a side loses no answer, \(gathered.replies.count) replies, \(gathered.settled.count) deeds")
            taking.stop()
            let night = try fresh(seed, .leading(true))
            clockwork(night, to: 600 * 60)
            let clock = Leap(), beat = NightRunner.beat, steady = NightRunner(night, frozen: true, clock: clock)
            func tick() throws -> Int { _ = try grab { try await steady.ask { $0.tick } }; return try grab { try await steady.ask { $0.tick } } }
            let before = try tick()
            clock.run(to: 5 + beat / 2)
            check(try tick() == before, "keys seed \(seed) a frozen night stands still")
            steady.send(.freeze(false))
            _ = try tick()
            clock.run(to: 6 + beat)
            check(try tick() == before + Night.rate, "keys seed \(seed) thawed, it goes on without catching up")
            steady.send(.freeze(true))
            _ = try tick()
            clock.run(to: 9 + beat / 2)
            let after = try tick()
            check(after == before + Night.rate, "keys seed \(seed) frozen again")
            steady.send(.skip(seconds: 30))
            steady.send(.freeze(false))
            check(try tick() == after, "keys seed \(seed) no skipping while leading")
            steady.send(.freeze(true))
            _ = try tick()
            let fighter = NightRunner(try fresh(seed, .being(7)), clock: Leap())
            fighter.send(.skip(seconds: 30))
            var gone = 0
            for _ in 0..<40 { gone = try grab { try await fighter.ask { $0.tick } } }
            check(gone == 30 * Night.rate, "keys seed \(seed) a person skips \(gone) steps")
            fighter.stop()
            fighter.stop()
            steady.send(.order(Errand(what: .siege(.rally(wing: night.siege.night.wings.first { !$0.attacker }!.id)), hand: .commander)))
            steady.send(.order(Errand(what: .siege(.rally(wing: night.siege.night.wings.first { $0.attacker }!.id)), hand: .person(4))))
            _ = try grab { try await steady.ask { $0.tick } }
            let said = steady.latest().replies
            check(said.count == 2 && said.allSatisfy { if case .refused = $0 { true } else { false } }, "keys seed \(seed) orders to the other side and from another hand are refused \(said)")
            check(steady.latest().replies.isEmpty, "keys seed \(seed) a reply is told once")
            steady.stop()
            check((try? grab { try await steady.ask { $0.tick } }) == nil, "keys seed \(seed) a closed night answers with an error")
        }
    }

    static func rules(_ seeds: [Int]) throws {
        func why(_ reply: Reply) -> Reason? { if case .refused(_, _, let because) = reply { because } else { nil } }
        func told(_ reply: Reply) -> Int? { switch reply { case .going(_, let captain, _), .doubtful(_, let captain, _, _): captain; case .refused(let captain, _, _): captain } }
        for seed in seeds {
            let night = try fresh(seed, .leading(true)), name = "rules seed \(seed)"
            guard let own = mustered(night, from: 5000) else { check(false, "\(name) no whole wing came"); continue }
            let foe = night.siege.night.wings.first { !$0.attacker }!.id
            let mate = night.siege.units.first { $0.attacker && $0.hp > 0 }!.id, enemy = night.siege.units.first { !$0.attacker && $0.hp > 0 }!.id
            func give(_ what: Errand.What, _ when: When = .now, _ hand: Hand = .commander) -> Reply { night.order(Errand(what: what, when: when, hand: hand)) }
            let horn = give(.signal(.horn, at: 2)), after = give(.siege(.trust(wing: own)), .after(order: horn.order ?? 0)), next = give(.siege(.trust(wing: own)), .horn)
            func went(_ reply: Reply) -> Bool { reply.order.map { $0 >= 0 || (night.state.sent[$0] ?? -1) >= 0 } ?? false }
            check(Set([horn.order, after.order, next.order].compactMap { $0 }).count == 3, "\(name) every order has its own number")
            clockwork(night, to: night.tick + 200)
            check(night.state.held.map(\.id) == [next.order].compactMap { $0 } && went(after), "\(name) what follows the horn goes, what waits for the next horn stays")
            _ = give(.signal(.horn, at: 2))
            clockwork(night, to: night.tick + 900)
            check(night.state.held.isEmpty && went(next), "\(name) the next horn is heard")
            check(why(give(.siege(.fallBack(wing: foe)), .horn)) == .notOurs && told(give(.siege(.fallBack(wing: foe)))) == nil && night.state.held.isEmpty, "\(name) no waiting order for the other side, and no name given away")
            check(why(give(.siege(.trust(wing: own)), .arrived([enemy]))) == .notOurs, "\(name) nobody waits on the steps of an enemy company")
            check(why(give(.siege(.trust(wing: own)), .time(.infinity))) == .noWay && (try? night.save()) != nil && night.digest != 0, "\(name) an endless time is refused and the night can still be saved")
            let first = give(.siege(.trust(wing: own))), waiting = give(.siege(.trust(wing: own)), .time(9000))
            check(first.order != nil && waiting.order != nil && night.state.held.contains { $0.id == waiting.order } && night.undo() && !night.state.held.contains { $0.id == waiting.order }, "\(name) undo takes the newest order, also a waiting one")
            let u = night.siege.units[mate], z = Site.zones.filter { Siege.ring($0.at) == 0 }.max { hypot($0.at.x - u.x, $0.at.z - u.z) < hypot($1.at.x - u.x, $1.at.z - u.z) }!
            let away = give(.siege(.companies([mate], .move(z.at))))
            let follow = give(.siege(.trust(wing: own)), .arrived([mate]))
            clockwork(night, to: night.tick + 120)
            check(away.order != nil && night.state.held.contains { $0.id == follow.order }, "\(name) nobody has arrived two seconds after the order")
            _ = give(.siege(.trust(wing: own)), .zoneLost(12))
            clockwork(night, to: night.tick + 120)
            check(night.state.held.contains { $0.errand.when == .zoneLost(12) }, "\(name) a ward never held is not lost")
            let stranger = UInt32(enemy * Siege.companySize), friend = UInt32(mate * Siege.companySize)
            check(night.pass(.being(stranger, side: true)) != nil && night.pass(.being(stranger, side: false)) != nil && night.pass(.leading(false)) != nil && night.reins == .leading(true), "\(name) no way over to the other side")
            check(night.pass(.being(friend, side: true)) == nil && night.pass(.leading(true)) == nil, "\(name) down into an own person and back")
            _ = night.take()
            _ = give(.siege(.trust(wing: foe)), .now, .captain(night.siege.night.wings.first { !$0.attacker }!.captain!))
            check(night.frame().replies.isEmpty, "\(name) what the enemy's captains answer is not in the frame")
            check(!night.openings.state.shown(true).seen[0].contains { $0?.id == 8 }, "\(name) the Keep door is not seen from the plain")
        }
        for seed in seeds {
            for side in [true, false] {
                let night = try fresh(seed, .leading(side)), foes = 24
                var looks = 0, engines = 0, blanks = 0, early = 0, line = 0, broken = 0, told = 0, plans = 0, news = 0, heard = 0
                while night.phase != .over {
                    night.step()
                    guard night.tick % 300 == 0 else { continue }
                    let frame = night.frame(), siege = night.siege, known = siege.night.known[side ? 0 : 1], seen = siege.night.seen[side ? 0 : 1]
                    looks += 1
                    func near(_ x: Double, _ z: Double) -> Bool { siege.units.contains { $0.attacker == side && $0.hp > 0 && hypot($0.x - x, $0.z - z) < Night.sight } }
                    let knows = night.modules.lazy.compactMap { $0 as? UnderLink }.first?.state.under.facts.knows ?? [false, false]
                    for k in 0..<2 where !knows[k] && Openings.secret.contains(where: { night.openings.state.seen[k][$0] != nil }) { told += 1 }
                    for g in Site.gates where night.openings.state.now[g.id].lets != (siege.night.gates[g.id] <= 1e-4) || abs(Double(night.openings.state.now[g.id].strength) - siege.night.gates[g.id]) > 1e-4 { broken += 1 }
                    line = max(line, frame.stage.line)
                    guard let view = frame.seen, view.attacker == side else { broken += 1; continue }
                    if view.line != frame.stage.line { early += 1 }
                    if !side, !view.axes.isEmpty || !view.spare.isEmpty { plans += 1 }
                    if side, view.axes != night.plan.start.axes { broken += 1 }
                    plans += view.shut.filter { zone in siege.night.shut[zone].map { known.seenAt[zone] < $0 - siege.tuning.rockfallTime } ?? true }.count
                    plans += view.wings.filter { $0.attacker != side }.count + view.engines.filter { $0.attacker != side }.count
                    engines += frame.stage.engines.filter { $0.attacker != side && ($0.mark != nil || !$0.route.isEmpty || !near($0.at.x, $0.at.z)) }.count
                    engines += frame.stage.shells.filter { $0.attacker != side && !near($0.x, $0.z) }.count
                    if !side { engines += frame.stage.ladders.filter { !near($0.at.x, $0.at.z) }.count }
                    blanks += frame.stage.figures.filter { $0.attacker != side && !seen[$0.id] && ($0.hp != 0 || $0.x != 0 || $0.known) }.count
                    heard += frame.news.count
                    news += frame.news.filter { siege.units.indices.contains($0.unit) && $0.kind != .captain && siege.units[$0.unit].attacker != side && !seen[$0.unit] || $0.kind == .notice && $0.side != side }.count
                    if frame.stage.gates != known.gates || frame.stage.sections != known.sections { broken += 1 }
                    if side, known.gates[1] <= 0, siege.night.ticks % Night.rate == 0, !frame.openings.lets(.man, through: 1) { broken += 1 }
                }
                check(engines + blanks + early + broken + told + plans + news == 0 && looks > 0 && heard > 0 && night.siege.units.count == foes, "\(name(seed, side)) \(looks) frames: \(engines) hidden engines, stones or ladders, \(blanks) hidden companies, \(early) lines too early, \(plans) plans of the other side, \(news) of \(heard) events nobody saw, \(broken) gates wrong, \(told) who know the trapdoor without the tunnel, last line \(line)")
            }
            try waits(seed)
            try hands(seed)
        }
        func name(_ seed: Int, _ side: Bool) -> String { "rules seed \(seed) \(side ? "attack" : "defence")" }
    }

    static func leaves(_ thing: Any, _ path: String, _ out: inout [String: String]) {
        let mirror = Mirror(reflecting: thing)
        if mirror.displayStyle == .dictionary {
            out[path] = "\(mirror.children.count)"
            for child in mirror.children {
                let pair = Mirror(reflecting: child.value).children.map(\.value)
                leaves(pair[1], "\(path)[\(pair[0])]", &out)
            }
        } else if mirror.displayStyle == .set {
            out[path] = mirror.children.map { "\($0.value)" }.sorted().joined(separator: ",")
        } else if mirror.children.isEmpty {
            out[path] = "\(thing)"
        } else {
            for (i, child) in mirror.children.enumerated() { leaves(child.value, "\(path).\(child.label ?? String(i))", &out) }
        }
    }

    static func apart(_ a: Any, _ b: Any) -> [String] {
        var x: [String: String] = [:], y: [String: String] = [:]
        leaves(a, "", &x)
        leaves(b, "", &y)
        return Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }.sorted().map { "\($0) \(x[$0] ?? "-") / \(y[$0] ?? "-")" }
    }

    static func labels(_ thing: Any) -> Set<String> { Set(Mirror(reflecting: thing).children.compactMap(\.label)) }

    static func disguise(_ mine: Night.Save, _ other: Night.Save, _ side: Bool, _ near: (Double, Double) -> Bool) -> Night.Save {
        var out = mine
        let e = side ? 1 : 0, own = 1 - e, role = side == mine.plan.start.attacker ? 1 : 0, now = Double(mine.siege.night.ticks) / 60, theirs = other.siege.night
        var start = mine.plan.start, n = mine.siege.night
        let spare = other.plan.start
        if !side { (start.axes, start.spare) = (spare.axes.mapValues { ($0 + 1) % 4 }, [:]); start.tuning.ladders += 3 }
        if side == start.attacker { start.enemyTriggers = spare.enemyTriggers } else { start.triggers = spare.triggers }
        start.tuning.reserves[e] += 2
        start.tuning.reinforcements[e] += 1
        start.tuning.arrows[e] += 3
        start.tuning.stones[e] += 3
        start.tuning.timber[e] += 3
        for level in start.tuning.reinforcementShift.indices { start.tuning.reinforcementShift[level][role] += 17 }
        start.intents = start.intents.filter { ($0.key < 4) == side }
        start.arrivals = start.arrivals.filter { ($0.key < Siege.half) == side }
        start.fates = [:]
        start.placements = []
        start.preparations = []
        var fall = other.plan.fall
        (fall.seed, fall.sky) = (mine.plan.fall.seed, mine.plan.fall.sky)
        out.plan = NightPlan(fall, start: start, kit: mine.plan.kit)
        n.line += 1
        (n.braces, n.thick, n.mantlets, n.control, n.places, n.scorch) = (theirs.braces, theirs.thick, theirs.mantlets, theirs.control, theirs.places, theirs.scorch)
        (n.encircled, n.dice, n.topology, n.serial) = (theirs.encircled + 0.1, theirs.dice, n.topology + 1, n.serial + 5)
        for i in n.gates.indices where n.known[own].gates[i] != n.gates[i] { n.gates[i] = n.known[own].gates[i] }
        for i in n.sections.indices where n.known[own].sections[i] != n.sections[i] { n.sections[i] = n.known[own].sections[i] }
        for zone in 19...21 {
            let fell = n.shut[zone].map { $0 - start.tuning.rockfallTime } ?? now
            if n.known[own].seenAt[zone] < fell - 1 { n.shut[zone] = n.shut[zone] == nil ? now + start.tuning.rockfallTime : nil }
        }
        if !side {
            n.ladders.removeAll { !near($0.at.x, $0.at.z) }
            n.ladders += theirs.ladders.filter { !near($0.at.x, $0.at.z) }
        }
        let veiled = Set(n.engines.filter { $0.attacker != side && !near($0.at.x, $0.at.z) }.map(\.id))
        for i in n.engines.indices where n.engines[i].attacker != side {
            (n.engines[i].ready, n.engines[i].route, n.engines[i].mark, n.engines[i].wish) = (now + 11, [3], .zone(5), 7)
            guard veiled.contains(n.engines[i].id) else { continue }
            let at = Siege.Spot(n.engines[i].at.x + 5, n.engines[i].at.z + 4)
            if !near(at.x, at.z) { n.engines[i].at = at }
            (n.engines[i].health, n.engines[i].zone) = (0.4, 1)
        }
        n.shells = n.shells.compactMap { s in
            guard s.attacker != side, veiled.contains(s.engine) else { return s }
            guard near(s.x, s.z) else { return nil }
            return Siege.Shell(attacker: s.attacker, engine: veiled.first { $0 != s.engine } ?? s.engine, x: s.x, y: s.y, z: s.z, lands: s.lands)
        }
        if let one = veiled.first, let far = Site.zones.first(where: { !near($0.at.x, $0.at.z) }) { n.shells.append(Siege.Shell(attacker: !side, engine: one, x: far.at.x, y: 3, z: far.at.z, lands: now + 2)) }
        for i in out.siege.units.indices where out.siege.units[i].attacker != side {
            if n.seen[own][i] {
                (n.companies[i].goal, n.companies[i].aim, n.companies[i].dispatch, n.companies[i].prey) = (theirs.companies[i].goal, .zone(4), 9, 2)
            } else {
                (out.siege.units[i], n.companies[i]) = (other.siege.units[i], theirs.companies[i])
            }
        }
        for i in n.wings.indices where n.wings[i].attacker != side { n.wings[i] = theirs.wings[i] }
        for i in n.captains.indices where n.captains[i].attacker != side { n.captains[i] = theirs.captains[i] }
        n.late = n.late.filter { out.siege.units[$0.key].attacker == side }
        n.stock[e] = theirs.stock[e]
        n.stock[e].stones += 1
        n.pool[e] += 1
        n.ready[e] += 1
        n.released[e] += 1
        n.draft[e] += 0.3
        n.haste[e] += 9
        n.home[e] += 1
        n.priority[e] = 1
        n.rallyReady[e] += 5
        n.commanded[e].toggle()
        n.triggers[e] = theirs.triggers[e]
        n.reports = [[], []]
        n.contacts[e] = theirs.contacts[e]
        n.statuses[e] = theirs.statuses[e]
        n.known[e] = theirs.known[e]
        n.minds = theirs.minds
        n.seen[e] = theirs.seen[e]
        n.dispatches = n.dispatches.filter { $0.attacker == side } + theirs.dispatches.filter { $0.attacker != side }
        n.aid = n.aid.filter { n.wings[$0.wing].attacker == side }
        n.notices = n.notices.filter { $0.attacker == side }
        out.siege.night = n
        out.siege.start = out.plan.start
        (out.modules, out.breaths, out.ledger) = (other.modules, other.breaths, other.ledger)
        for i in out.openings.now.indices where out.openings.now[i].holder != side {
            let holder = out.openings.now[i].holder
            out.openings.now[i] = other.openings.now[i]
            out.openings.now[i].strength *= 0.5
            out.openings.now[i].holder = holder
        }
        out.openings.seen[e] = other.openings.seen[e]
        out.state.held = []
        out.state.lines[e] += 1
        out.state.horns[e] = Night.Horn(number: 3, tick: 5, at: Site.zones[2].at)
        out.state.blown[e] += 3
        return out
    }

    static let judged: Set<String> = ["ticks", "line", "gates", "sections", "braces", "thick", "mantlets", "control", "shut", "storm", "places", "scorch", "wind", "encircled", "ladders", "nextLadder", "engines", "companies", "wings", "captains", "stock", "pool", "ready", "released", "draft", "haste", "late", "priority", "shells", "rallyReady", "dispatches", "nextDispatch", "triggers", "reports", "contacts", "statuses", "known", "minds", "commanded", "dice", "serial", "topology", "steps", "aid", "notices", "nextNotice", "told", "seen", "home", "ending"]
    static let planned: Set<String> = ["attacker", "difficulty", "seed", "tuning", "options", "placements", "preparations", "intents", "triggers", "enemyTriggers", "led", "rival", "fates", "tempers", "peoples", "arrivals", "gates", "sections", "holders", "axes", "spare", "storm"]

    static func secrets(_ seeds: [Int]) throws {
        for seed in seeds {
            let other = try fresh(seed + 1, .watching())
            clockwork(other, to: 40000)
            guard !other.decided else { check(false, "secrets seed \(seed) the other night is over too early"); continue }
            let donor = try other.snapshot()
            let strange = labels(other.siege.night).symmetricDifference(judged).union(labels(other.plan.start).symmetricDifference(planned))
            check(strange.isEmpty, "secrets seed \(seed) every value of the battle is judged\(strange.isEmpty ? "" : ": \(strange.sorted())")")
            for side in [true, false] {
                let night = try fresh(seed, .leading(side)), name = "secrets seed \(seed) \(side ? "attack" : "defence")", own = side ? 0 : 1
                var looks = 0, fields = 0, leaks: [String] = [], raw = Set<String>(), heard = 0, rumours: [String] = [], unseen: [String] = [], targets = 0, last: Night.Frame?
                var past: [Int: [Siege.Unit]] = [:], judgedAt: [Int: Double] = [:], fresh = 0
                while night.phase == .council || night.phase == .fighting {
                    let before = night.siege.units
                    night.step()
                    let frame = night.frame(), siege = night.siege, seen = siege.night.seen[own], units = siege.units, tick = siege.night.ticks
                    func near(_ x: Double, _ z: Double, _ reach: Double = Night.sight) -> Bool { units.contains { $0.attacker == side && $0.hp > 0 && hypot($0.x - x, $0.z - z) < reach } }
                    func lit(_ id: Int) -> Bool { !units.indices.contains(id) || units[id].attacker == side || seen[id] }
                    for e in frame.news {
                        heard += 1
                        let mine = e.side == side
                        var fair: Bool
                        switch e.kind {
                        case .watch, .verdict, .line: fair = true
                        case .notice: fair = mine
                        case .captain, .engine: fair = mine || near(e.x, e.z)
                        case .volley where e.source == .shell: fair = mine || near(e.x, e.z) && (e.target < 0 || siege.night.engines.contains { $0.id == e.target && near($0.at.x, $0.at.z) })
                        case .volley, .death: fair = lit(e.unit) && lit(e.target)
                        case .break, .zone: fair = near(e.x, e.z) || !side && (e.kind == .break || Site.zones[e.zone].inside)
                        default: fair = units.indices.contains(e.unit) ? lit(e.unit) : near(e.x, e.z)
                        }
                        if !fair { rumours.append("\(tick) \(e.kind) unit \(e.unit) target \(e.target)") }
                    }
                    guard tick % 60 == 1, let view = frame.seen else { continue }
                    past[tick] = before
                    targets += frame.stage.figures.filter { $0.attacker == side && !lit($0.target ?? -1) }.count
                    if let old = last {
                        for g in Site.gates where frame.stage.gates[g.id] != old.stage.gates[g.id] && side && !near(g.at.x, g.at.z) { unseen.append("\(tick) gate \(g.id)") }
                        for s in Siege.sections where frame.stage.sections[s.id] != old.stage.sections[s.id] && side && !near(s.at.x, s.at.z) { unseen.append("\(tick) section \(s.id)") }
                        for b in Site.buildings where frame.stage.places[b.id] != old.stage.places[b.id] && !near(b.at.x, b.at.z) { unseen.append("\(tick) building \(b.id)") }
                        for z in Site.zones where view.known.control[z.id] != old.seen?.known.control[z.id] && !near(z.at.x, z.at.z, z.radius + 34) && !(!side && z.inside) { unseen.append("\(tick) ward \(z.id)") }
                        for i in frame.openings.now.indices where side && frame.openings.now[i] != old.openings.now[i] && !near(Double(Openings.plan[i].at.x), Double(Openings.plan[i].at.z)) { unseen.append("\(tick) opening \(i)") }
                    }
                    for c in view.contacts where c.seenAt > 0.1 && judgedAt[c.id] != c.seenAt {
                        judgedAt[c.id] = c.seenAt
                        fresh += 1
                        guard let u = past[Int((c.seenAt * 60).rounded())]?[c.id], hypot(u.x - c.x, u.z - c.z) < 0.5, u.attacker != side else { unseen.append("\(tick) contact \(c.id) of \(c.seenAt) s"); continue }
                    }
                    for u in units where u.attacker != side && seen[u.id] && !near(u.x, u.z, 150) && !(!side && Site.gates.contains { hypot($0.at.x - u.x, $0.at.z - u.z) < 150 }) { unseen.append("\(tick) company \(u.id) seen from afar") }
                    last = frame
                    guard tick % 1800 == 1 else { continue }
                    let still = night.frame(), twin = try Night(disguise(night.snapshot(), donor, side) { near($0, $1) }), shown = twin.frame()
                    looks += 1
                    var all: [String: String] = [:]
                    leaves(still, "", &all)
                    fields = max(fields, all.count)
                    leaks += apart(still, shown).map { "\(tick) \($0)" }
                    for (name, a, b) in [("Picture", siege.picture(side) as Any, twin.siege.picture(side) as Any), ("Stage", Stage(siege, height: Site.height) as Any, Stage(twin.siege, height: Site.height) as Any)] {
                        for one in apart(a, b) { raw.insert(name + one.prefix { $0 != " " && $0 != "[" }.split(separator: ".").filter { Int($0) == nil }.prefix(2).map { "." + $0 }.joined()) }
                    }
                }
                for one in (leaks + rumours + unseen).prefix(12) { say("     \(name): \(one)") }
                let sharp = raw.contains { $0.hasPrefix("Stage.figures") } && raw.contains { $0.hasPrefix("Stage.engines") } && raw.contains { $0.hasPrefix("Picture.tuning") } && (side || raw.contains { $0.hasPrefix("Picture.axes") })
                check(leaks.isEmpty && looks > 0 && fields > 1000, "\(name) \(looks) frames of up to \(fields) values stay the same when everything unseen about the enemy is changed, \(leaks.count) do not")
                check(sharp, "\(name) the same change does show in the whole battle: \(raw.sorted().joined(separator: " "))")
                check(rumours.isEmpty && heard > 0, "\(name) \(heard) events told, \(rumours.count) of them seen by nobody")
                check(unseen.isEmpty && targets == 0 && fresh > 0, "\(name) \(fresh) sightings and every change of gates, walls, wards, houses and openings have a witness, \(unseen.count) do not, \(targets) aims at the unseen")
            }
        }
    }

    static func waits(_ seed: Int) throws {
        let night = try fresh(seed, .leading(true)), name = "waits seed \(seed)"
        func give(_ order: Siege.Order, _ when: When) -> Int? { night.order(Errand(what: .siege(order), when: when, hand: .commander)).order }
        func crew(_ wing: Int) -> [Int] { night.siege.night.companies.filter { $0.wing == wing }.map(\.id) }
        func holds(_ id: Int?) -> Bool { night.state.held.contains { $0.id == id } }
        let coming = night.siege.night.late, last = coming.max { $0.value.at < $1.value.at }
        if let last {
            let wing = night.siege.night.companies[last.key].wing, all = crew(wing), first = all.map { coming[$0]?.at ?? 0 }.min() ?? 0, end = all.map { coming[$0]?.at ?? 0 }.max() ?? 0
            let plain = night.order(Errand(what: .siege(.trust(wing: wing)), hand: .commander))
            let timed = give(.trust(wing: wing), .time(0.5)), there = give(.trust(wing: wing), .arrived(all))
            var early = 0, went: Double?, met: Double?
            while night.phase == .council || night.phase == .fighting, night.tick < Int(end * 60) + 36000, met == nil || went == nil {
                night.step()
                let now = night.siege.clock
                if went == nil, !holds(timed) { went = now; if now < first || (night.state.sent[timed ?? 0] ?? -1) < 0 { early += 1 } }
                if met == nil, !holds(there) { met = now; if now < end { early += 1 } }
            }
            check(plain.order == nil && timed != nil && there != nil && early == 0 && went != nil, String(format: "%@ wing %d is on the road from %.0f to %.0f s: its order goes at %.0f s, 'when they are there' at %.0f s", name, wing, first, end, went ?? -1, met ?? -1))
        } else { say("none \(name) nobody comes late") }
        let open = Site.zones.indices.filter { Siege.ring(Site.zones[$0].at) == 0 }
        guard let free = night.siege.night.wings.first(where: { w in w.attacker && crew(w.id).allSatisfy { night.siege.units[$0].hp > 0 } }) else { return check(false, "\(name) no whole wing left to send") }
        let all = crew(free.id), here = night.siege.units[all[0]]
        func far(_ zone: Int) -> Double { hypot(Site.zones[zone].at.x - here.x, Site.zones[zone].at.z - here.z) }
        let ways = open.sorted { far($0) < far($1) }, stop = ways[ways.count / 2], goal = ways.first { hypot(Site.zones[$0].at.x - Site.zones[stop].at.x, Site.zones[$0].at.z - Site.zones[stop].at.z) > 60 } ?? ways[0]
        let went = give(.intent(wing: free.id, Siege.Intent(aim: .zone(goal), posture: .hold, via: [stop], lossLimit: 0.05)), .now), follow = give(.trust(wing: free.id), .arrived(all))
        var passed = false, at = 0.0, miss = 0.0, spent = false
        let start = night.tick
        while night.phase == .fighting, holds(follow), night.tick < start + 54000 {
            let living = all.filter { night.siege.units[$0].hp > 0 }
            if !living.isEmpty, living.allSatisfy({ hypot(night.siege.units[$0].x - Site.zones[stop].at.x, night.siege.units[$0].z - Site.zones[stop].at.z) < 22 }) { passed = true }
            at = Double(night.tick - start) / 60
            night.step()
            let up = all.filter { night.siege.units[$0].hp > 0 && night.siege.night.companies[$0].job != .rest }
            miss = up.map { hypot(night.siege.units[$0].x - Site.zones[goal].at.x, night.siege.units[$0].z - Site.zones[goal].at.z) }.max() ?? .infinity
            spent = night.siege.night.wings[free.id].spent
        }
        let waits = holds(follow), living = all.contains { night.siege.units[$0].hp > 0 }
        check(went != nil && follow != nil && (waits || !living || !spent && miss < Site.zones[goal].radius + 30), String(format: "%@ by zone %d to zone %d: %@ after %.0f s, the last man %.0f m from it%@", name, stop, goal, waits ? "still waiting" : living ? "they are there" : "all are lost", at, miss, passed ? ", past the stop" : ""))
        let look = try fresh(seed, .leading(true))
        guard let sure = mustered(look, from: 5000) else { return check(false, "\(name) no whole wing came") }
        var marks: [Int: Int] = [:], fired = 0, wrong = 0
        for zone in Site.zones.indices { if let id = look.order(Errand(what: .siege(.trust(wing: sure)), when: .enemySeen(zone: zone), hand: .commander)).order { marks[zone] = id } }
        let asked = marks.count
        var far = 0
        while look.phase == .fighting, !marks.isEmpty {
            let s = look.siege, z = Site.zones
            let due = look.tick % 60 == 29 ? marks.keys.filter { zone in s.units.contains { !$0.attacker && $0.hp > 0 && s.night.seen[0][$0.id] && hypot($0.x - z[zone].at.x, $0.z - z[zone].at.z) <= z[zone].radius } } : []
            look.step()
            if look.phase != .fighting { break }
            for (zone, id) in marks where !look.state.held.contains(where: { $0.id == id }) { marks[zone] = nil; fired += 1; if hypot(z[zone].at.x - s.post(true).x, z[zone].at.z - s.post(true).z) > 96 { far += 1 }; if !due.contains(zone) { wrong += 1 } }
            wrong += due.filter { marks[$0] != nil }.count
        }
        check(asked == Site.zones.count && fired > 0 && wrong == 0, "\(name) enemies seen in \(fired) of \(asked) wards, \(far) of them more than 96 m from the post, \(wrong) wrong")
    }

    static func hands(_ seed: Int) throws {
        let name = "hands seed \(seed)", night = try fresh(seed, .watching())
        func refused(_ because: Reason) -> Bool { night.take().replies.last.map { if case .refused(_, _, because) = $0 { true } else { false } } ?? false }
        guard let wing = mustered(night, from: 3000), let mate = night.siege.night.companies.first(where: { $0.wing == wing })?.id, let enemy = night.siege.units.first(where: { !$0.attacker && $0.hp > 0 })?.id else { return check(false, "\(name) no whole wing came") }
        let friend = UInt32(mate * Siege.companySize), stranger = UInt32(enemy * Siege.companySize)
        check(night.pass(.being(friend)) == nil && night.reins.side == true, "\(name) whoever becomes a person has their side")
        check(night.order(Errand(what: .siege(.trust(wing: wing)), hand: .person(friend))).order == nil && night.order(Errand(what: .signal(.horn, at: 2), hand: .person(friend))).order == nil && night.state.horns.allSatisfy { $0 == nil }, "\(name) one man commands no wing and blows no horn")
        check(night.pass(.being(stranger)) != nil && night.pass(.watching()) == nil && night.pass(.leading(false)) != nil && night.pass(.being(stranger)) != nil && night.pass(.leading(true)) == nil, "\(name) the side stays for the night, also without a word about it")
        _ = night.take()
        let before = night.siege.night.dispatches
        check(!night.undo() && refused(.alreadyDone) && night.siege.night.dispatches == before, "\(name) nothing given, nothing taken back, \(night.siege.night.steps.count) steps of the captains")
        let zone = Site.zones.indices.filter { Siege.ring(Site.zones[$0].at) == 0 }.first { night.siege.night.wings[wing].intent.aim != .zone($0) }!
        let sent = night.order(Errand(what: .siege(.intent(wing: wing, Siege.Intent(aim: .zone(zone), posture: .hold))), hand: .commander)).order
        let horn = night.order(Errand(what: .signal(.horn, at: 2), hand: .commander)).order
        func state(_ id: Int?) -> Siege.Progress? { night.siege.night.dispatches.first { $0.id == id }?.progress }
        check(sent != nil && horn != nil && !night.undo() && refused(.alreadyDone) && state(sent) == .sent, "\(name) a blown horn stays blown and the order before it stands")
        let other = try fresh(seed, .leading(true))
        clockwork(other, to: night.tick)
        let given = other.order(Errand(what: .siege(.intent(wing: wing, Siege.Intent(aim: .zone(zone), posture: .hold))), hand: .commander)).order
        let own = other.siege.night.steps.last?.ids.contains(given ?? -1) == true
        check(own && other.undo() && other.siege.night.dispatches.first { $0.id == given }?.progress != .sent && other.state.mine.isEmpty, "\(name) an order just sent is taken back")
        _ = other.take()
        check(!other.choose(99999, 0) && other.take().replies.count == 1, "\(name) an answer to no question gets a reply")
        let many = try fresh(seed, .leading(seed % 2 == 0))
        var dice = Siege.Dice(seed: UInt64(seed), stream: 91), asked = 0, waited = 0, told = 0, lost = 0
        while asked < 1000, many.phase == .council || many.phase == .fighting {
            let held = many.state.held.count
            _ = many.take()
            orders(many, &dice)
            let got = many.take().replies
            asked += 1
            waited += many.state.held.count - held
            if got.isEmpty || got.count > 2 { lost += 1 }
            for _ in 0..<30 { many.step() }
            told += many.take().replies.count
        }
        let still = many.state.held.count
        for _ in 0..<Night.rate { many.step() }
        let dead = many.state.held.filter { one in
            guard case .siege(let order) = one.errand.what, let wing = Night.named(order).wings.first else { return false }
            return !many.siege.night.companies.contains { $0.wing == wing && (many.siege.units[$0.id].hp > 0 || many.siege.night.late[$0.id] != nil) }
        }.count
        check(asked > 100 && lost == 0 && dead == 0 && told == waited - still, "\(name) \(asked) random orders: \(lost) without a reply, \(waited) waited, \(told) of them answered later, \(still) still waiting, \(dead) of those for a lost wing")
    }

    static func mustered(_ night: Night, from tick: Int) -> Int? {
        clockwork(night, to: tick)
        while night.phase == .fighting, night.tick < tick + 90000 {
            if let wing = night.siege.night.wings.first(where: { w in w.attacker && night.siege.night.companies.allSatisfy { $0.wing != w.id || night.siege.units[$0.id].hp > 0 && !$0.routed } }) { return wing.id }
            clockwork(night, to: night.tick + Night.rate)
        }
        return nil
    }

    static func clockwork(_ night: Night, to tick: Int) { while night.tick < tick, night.phase != .over { night.step(); if night.tick % gap == 0 { _ = night.take() } } }

    static func alone(_ module: SiegeModule) -> SiegeModule? {
        switch module {
        case let one as MasonryLink: one.twin()
        case let one as FireLink: one.twin()
        case let one as BeastsLink: one.twin()
        default: nil
        }
    }

    static func speed(_ seeds: [Int]) throws {
        func top(_ list: [Double]) -> String { let s = list.sorted(); return String(format: "mean %.4f, median %.4f, 99th %.4f, worst %.3f ms", s.reduce(0, +) / Double(max(1, s.count)), s[s.count / 2], s[min(s.count - 1, s.count * 99 / 100)], s.last ?? 0) }
        var walls: [Double] = [], steps: [Double] = [], copies: [Double] = [], takes: [Double] = [], saves: [Double] = [], reads: [Double] = [], frames: [Double] = [], sizes: [Int] = [], plists: [Double] = [], plistSizes: [Int] = [], parts: [String: [Double]] = [:], after: [Double] = [], kept: Night?
        for seed in seeds {
            let night = try fresh(seed, .leading(true))
            while night.phase == .council || night.phase == .fighting {
                let a = now(), c = threadTime()
                night.step()
                steps.append((threadTime() - c) * 1000)
                walls.append(now() - a)
                if let twin = kept {
                    after.append(steps.last ?? 0)
                    let c = threadTime()
                    twin.step()
                    after.append((threadTime() - c) * 1000)
                    if after.count % 120 == 0 { kept = nil }
                }
                if night.tick % 60 == 0 { let b = now(); _ = night.frame(); frames.append(now() - b) }
                guard night.tick % 9000 == 0 else { continue }
                var b = now()
                kept = try night.copy()
                copies.append(now() - b)
                for (name, module) in zip(night.plan.kit, night.modules) {
                    b = now()
                    _ = alone(module)
                    parts[name, default: []].append(now() - b)
                }
                b = now()
                let snap = try night.snapshot()
                takes.append(now() - b)
                b = now()
                let data = try NightFile.encode(snap)
                saves.append(now() - b)
                sizes.append(data.count)
                b = now()
                _ = try Night(reading: data)
                reads.append(now() - b)
                b = now()
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                plistSizes.append(try encoder.encode(snap).count)
                plists.append(now() - b)
            }
        }
        say("step \(steps.count), own processor time: " + top(steps))
        say("step by the clock on the wall: " + top(walls))
        say("frame \(frames.count): " + top(frames))
        say("copy \(copies.count): " + top(copies))
        for name in kit where name != "under" { say("copy of \(name) alone: " + top(parts[name] ?? [])) }
        say("steps of night and copy in the second after a copy: " + top(after))
        say("snapshot: " + top(takes))
        say("file out: " + top(saves) + " bytes to \(sizes.max() ?? 0)")
        say("file in: " + top(reads))
        say("binary list out: " + top(plists) + " bytes to \(plistSizes.max() ?? 0)")
        let mean = steps.reduce(0, +) / Double(max(1, steps.count))
        check(mean <= 0.08 && (steps.max() ?? 9) <= 2, "a step within 0.08 ms mean and 2 ms worst")
        check((copies.max() ?? 99) <= 30, "a copy within 30 ms")
        check((sizes.max() ?? 0) < 2 << 20, "a file under 2 MB")
    }

    static func peaks(_ seeds: [Int]) throws {
        for seed in seeds {
            let night = try fresh(seed, .watching())
            var list: [(ms: Double, words: String)] = [], over = 0, sums = [Double](repeating: 0, count: 60)
            while night.phase == .council || night.phase == .fighting {
                let before = night.siege.night, c = threadTime()
                night.step()
                let ms = (threadTime() - c) * 1000, after = night.siege.night, news = night.take().news
                sums[night.tick % 60] += ms
                guard ms > 1 else { continue }
                if ms > 2 { over += 1 }
                let paths = after.companies.indices.filter { after.companies[$0].pathStamp != before.companies[$0].pathStamp || after.companies[$0].pathGoal != before.companies[$0].pathGoal }.count
                list.append((ms, "tick \(night.tick) second part \(night.tick % 60), new ways \(paths), ground changed \(after.topology != before.topology), orders arrived \(zip(before.dispatches, after.dispatches).filter { $0.progress == .sent && $1.progress != .sent }.count), sent \(after.dispatches.count - before.dispatches.count), news \(news.map { "\($0.kind)" }.prefix(6))"))
            }
            say("seed \(seed): \(night.tick) steps, \(list.count) over 1 ms, \(over) over 2 ms")
            for one in list.sorted(by: { $0.ms > $1.ms }).prefix(25) { say(String(format: "%.2f ms ", one.ms) + one.words) }
            say("heaviest parts of the second: " + sums.enumerated().sorted { $0.element > $1.element }.prefix(6).map { String(format: "%d: %.0f ms", $0.offset, $0.element) }.joined(separator: ", "))
        }
    }

    static func main() throws {
        var args = Array(CommandLine.arguments.dropFirst())
        if let i = args.firstIndex(of: "--kit") { kit = args[i + 1].split(separator: ",").map(String.init); args.removeSubrange(i...i + 1) }
        let mode = args.first ?? "seats", from = args.count > 1 ? Int(args[1].prefix { $0 != "," })! : 1, to = args.count > 2 ? Int(args[2])! : from
        let seeds = args.count > 1 && args[1].contains(",") ? args[1].split(separator: ",").compactMap { Int($0) } : Array(from...max(from, to))
        switch mode {
        case "seats": try seats(seeds)
        case "views": try views(seeds)
        case "twins": try twins(seeds, each: args.count > 3 ? Int(args[3])! : 5)
        case "scout": try scouts(seeds)
        case "files": try files(seeds)
        case "keys": try keys(seeds)
        case "rules": try rules(seeds)
        case "sky": try skies(seeds)
        case "secrets": try secrets(seeds)
        case "speed": try speed(seeds)
        case "peaks": try peaks(seeds)
        default: say("seats, views, twins, scout, files, keys, rules, secrets, sky or speed"); exit(64)
        }
        say((bad == 0 ? "all right" : "\(bad) FAILED") + ": \(mode) \(seeds.map(String.init).joined(separator: " ")), modules \(kit.isEmpty ? "none" : kit.joined(separator: ","))")
        exit(bad == 0 ? 0 : 1)
    }
}
