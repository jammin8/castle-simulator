import Foundation

enum Note: Sendable {
    case order(Errand)
    case undo
    case answer(intention: Int, yes: Bool)
    case choose(question: Int, choice: Int)
    case deed(Deed)
    case stick(Stick)
    case pass(Reins)
    case freeze(Bool)
    case pace(Int)
    case skip(seconds: Int)

    var changes: Bool {
        switch self {
        case .order, .undo, .answer, .choose, .deed: true
        default: false
        }
    }
}

protocol RunClock: AnyObject, Sendable {
    func now() -> Double
    func wait(_ gate: NSCondition, until: Double?)
}

final class RunWall: RunClock {
    func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
    func wait(_ gate: NSCondition, until: Double?) {
        guard let until else { return gate.wait() }
        let left = until - now()
        if left > 0 { _ = gate.wait(until: Date(timeIntervalSinceNow: left)) }
    }
}

func threadTime() -> Double {
    var t = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
    return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9
}

struct Strain: Sendable, Equatable {
    var steps = 0
    var mean = 0.0
    var worst = 0.0
    var frame = 0.0
    var behind = 0
    var copy = 0.0
    var save = 0.0
    var unsaved = 0
}

struct Coming: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case breaks, falls, crosses, meets, climbs, turnsBack, burns, crash, standard, decision, opens }
    let kind: Kind
    let at: SIMD3<Float>
    let from: Int
    let until: Int
    let companies: [Int]
    let people: [UInt32]
    let weight: Float
}

struct Omens: Sendable {
    private var met: [Int: Int] = [:]
    private var facing: [Bool] = []

    init(_ siege: Siege) { facing = siege.units.map { $0.target != nil } }

    mutating func read(_ siege: Siege, _ news: [Siege.Event], _ tick: Int) -> [Coming] {
        var out: [Coming] = []
        let units = siege.units, all = max(0.01, units.reduce(0) { $0 + $1.hp })
        func say(_ kind: Coming.Kind, _ x: Double, _ y: Double, _ z: Double, _ who: [Int], _ urgent: Bool = false) {
            let share = who.reduce(0) { $0 + units[$1].hp } / all
            out.append(Coming(kind: kind, at: SIMD3(Float(x), Float(y), Float(z)), from: tick, until: tick, companies: who, people: [], weight: urgent ? 1 : Float(share)))
        }
        func aiming(_ aim: Siege.Aim) -> [Int] { siege.night.companies.filter { $0.aim == aim && units[$0.id].hp > 0 }.map(\.id) }
        for e in news {
            let who = units.indices.contains(e.unit) && e.kind != .captain ? [e.unit] : []
            switch e.kind {
            case .break where e.gate >= 0: say(e.source == .climb ? .opens : .breaks, e.x, e.y, e.z, aiming(.gate(e.gate)), true)
            case .break: say(.breaks, e.x, e.y, e.z, e.section >= 0 ? aiming(.section(e.section)) : who, true)
            case .captain: say(.falls, e.x, e.y, e.z, siege.night.companies.filter { $0.wing == e.target && units[$0.id].hp > 0 }.map(\.id), true)
            case .rout: say(.turnsBack, e.x, e.y, e.z, who)
            case .ladder where e.side: say(.climbs, e.x, e.y, e.z, who)
            case .fire: say(.burns, e.x, e.y, e.z, who)
            case .zone: say(.crosses, e.x, e.y, e.z, aiming(.zone(e.zone)))
            case .line, .verdict: say(.decision, e.x, e.y, e.z, [], true)
            case .engine: say(.crash, e.x, e.y, e.z, [])
            case .impact where e.source == .fall: say(.crash, e.x, e.y, e.z, [])
            default: break
            }
        }
        for u in units {
            let now = u.hp > 0 && u.target != nil
            if now, !facing[u.id], tick - (met[u.id] ?? -Scout.lead) >= Scout.lead, let foe = u.target {
                say(.meets, u.x, siege.feet(u.id), u.z, [u.id, foe])
                met[u.id] = tick
            }
            facing[u.id] = now
        }
        return out
    }
}

final class Scout: @unchecked Sendable {
    static let lead = 45 * Night.rate
    static let again = 10.0
    static let slice = 0.005

    private let lock = NSLock()
    private var list: [Coming] = []
    private var stale = false
    private var dropped = false
    private var reached = 0
    private var night: Night?
    private var omens: Omens
    fileprivate var born: Double

    fileprivate init(_ night: Night, at now: Double) {
        self.night = night
        omens = Omens(night.siege)
        born = now
        reached = night.tick
    }

    func coming() -> [Coming] { lock.withLock { stale || dropped ? [] : list } }
    var spoiled: Bool { lock.withLock { stale } }
    var ahead: Int { lock.withLock { reached } }
    var gone: Bool { lock.withLock { dropped } }
    func drop() { lock.withLock { dropped = true; list = [] } }

    fileprivate func spoil() { lock.withLock { stale = true; list = [] } }

    fileprivate func renew(_ night: Night, at now: Double) {
        self.night = night
        omens = Omens(night.siege)
        born = now
        lock.withLock { stale = false; list = []; reached = night.tick }
    }

    fileprivate func put(off now: Double) { born = now }
    fileprivate func release() { night = nil }

    fileprivate func run(from tick: Int, until time: Double, _ clock: RunClock) {
        guard let night else { return }
        var fresh: [Coming] = []
        while night.tick < tick + Scout.lead, night.phase == .council || night.phase == .fighting {
            night.step()
            fresh += omens.read(night.siege, night.take().news, night.tick)
            if clock.now() >= time { break }
        }
        lock.withLock {
            reached = night.tick
            list.removeAll { $0.until < tick }
            if !stale, !dropped { list += fresh }
        }
    }

    fileprivate func behind(_ tick: Int) -> Bool {
        guard !spoiled, !gone, let night else { return false }
        return night.tick < tick + Scout.lead && (night.phase == .council || night.phase == .fighting)
    }
}

final class NightRunner: @unchecked Sendable {
    static let beat = 1.0 / Double(Night.rate)
    static let patience = 15
    static let share = 0.5
    static let every = 60.0
    static let paces = [1, 3]

    private let clock: RunClock
    private let height: @Sendable (Double, Double) -> Double
    private let folder: URL?
    private let gate = NSCondition()
    private let ended = DispatchGroup()
    private let desk = DispatchQueue(label: "vesper.night.file", qos: .utility)

    private var notes: [Note] = []
    private var jobs: [(Night) -> Void] = []
    private var stopping = false
    private var thread: Thread?
    private var frame: Night.Frame
    private var published: Double
    private var news: [Siege.Event] = []
    private var replies: [Reply] = []
    private var settled: [Settled] = []
    private var load = Strain()

    private var night: Night?
    private var frozen: Bool
    private var pace = 1
    private var mark: Double
    private var rush = 0
    private var stick = Stick()
    private var scouts: [Scout] = []
    private var written: Double
    private var changed = true
    private var closed = false

    init(_ night: Night, frozen: Bool = false, folder: URL? = nil, clock: RunClock = RunWall(), height: @escaping @Sendable (Double, Double) -> Double = Site.height) {
        self.clock = clock
        self.height = height
        self.folder = folder
        self.night = night
        self.frozen = frozen
        var first = night.frame(height: height)
        (news, replies, settled) = (first.news, first.replies, first.settled)
        (first.news, first.replies, first.settled) = ([], [], [])
        frame = first
        let now = clock.now()
        published = now
        mark = now
        written = now
        ended.enter()
        let thread = Thread { [self] in run() }
        self.thread = thread
        thread.name = "vesper.night"
        thread.stackSize = 8 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func send(_ note: Note) {
        gate.lock()
        notes.append(note)
        gate.signal()
        gate.unlock()
    }

    func latest() -> Night.Frame {
        gate.lock()
        defer { gate.unlock() }
        var out = frame
        out.share = min(1, max(0, (clock.now() - published) / NightRunner.beat))
        out.news = news
        out.replies = replies
        out.settled = settled
        news.removeAll(keepingCapacity: true)
        replies.removeAll(keepingCapacity: true)
        settled.removeAll(keepingCapacity: true)
        return out
    }

    var strain: Strain {
        gate.lock()
        defer { gate.unlock() }
        return load
    }

    func save(to file: URL) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            gate.lock()
            defer { gate.unlock() }
            guard !stopping else { return done.resume(throwing: NightError.stopped) }
            jobs.append { [desk] night in
                let taken = Result { try night.snapshot() }
                desk.async { done.resume(with: Result { try NightFile.write(NightFile.encode(taken.get()), to: file) }) }
            }
            gate.signal()
        }
    }

    func scout() async throws -> Scout {
        try await ask { [self] night in
            guard night.reins.way == .watch else { throw NightError.notWatching }
            let scout = Scout(try twin(night), at: clock.now())
            scouts.append(scout)
            return scout
        }
    }

    func ask<T>(_ work: @escaping (Night) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<T, Error>) in
            gate.lock()
            defer { gate.unlock() }
            guard !stopping else { return done.resume(throwing: NightError.stopped) }
            jobs.append { night in done.resume(with: Result { try work(night) }) }
            gate.signal()
        }
    }

    func stop() {
        gate.lock()
        stopping = true
        gate.signal()
        gate.unlock()
        guard Thread.current !== thread else { return }
        ended.wait()
        desk.sync {}
    }

    private func run() {
        guard let night else { return }
        while true {
            let (fresh, work, end) = pull(night)
            for note in fresh { heed(note, night) }
            for job in work { job(night) }
            if end { break }
            advance(night)
            tend(night)
        }
        if folder != nil { write(night) }
        scouts.forEach { $0.drop(); $0.release() }
        scouts = []
        self.night = nil
        ended.leave()
    }

    private func pull(_ night: Night) -> ([Note], [(Night) -> Void], Bool) {
        gate.lock()
        defer { gate.unlock() }
        while notes.isEmpty, jobs.isEmpty, !stopping, rush == 0 || frozen, !scouts.contains(where: { $0.behind(night.tick) }) {
            var due = frozen || night.phase == .over ? Double.infinity : mark + NightRunner.beat
            if folder != nil, changed, !night.decided { due = min(due, written + NightRunner.every) }
            for scout in scouts where scout.spoiled { due = min(due, scout.born + Scout.again) }
            if clock.now() >= due { break }
            clock.wait(gate, until: due.isFinite ? due : nil)
        }
        defer { notes = []; jobs = [] }
        return (notes, jobs, stopping)
    }

    private func heed(_ note: Note, _ night: Night) {
        switch note {
        case .order(let errand): night.order(errand)
        case .undo: night.undo()
        case .answer(let id, let yes): night.answer(id, yes)
        case .choose(let id, let choice): night.choose(id, choice)
        case .deed(let deed): _ = night.settle(deed)
        case .stick(let now): stick = now
        case .pass(let next):
            guard night.pass(next) == nil else { break }
            if next.way != .command { pace = 1 }
            if next.way != .fight { rush = 0 }
            if next.way != .watch { scouts.forEach { $0.drop() } }
            changed = true
        case .freeze(let on):
            if frozen, !on { mark = clock.now() }
            frozen = on
        case .pace(let wish): pace = night.reins.way == .command && NightRunner.paces.contains(wish) ? wish : 1
        case .skip(let seconds): if night.reins.way == .fight { rush += max(0, seconds) * Night.rate }
        }
        if note.changes { scouts.forEach { $0.spoil() }; changed = true }
        publish(night)
    }

    private func advance(_ night: Night) {
        if rush > 0, !frozen {
            for _ in 0..<min(rush, Night.rate) where night.phase != .over { step(night); rush -= 1 }
            if night.phase == .over { rush = 0 }
            mark = clock.now()
            return publish(night)
        }
        guard !frozen, night.phase != .over else { return }
        let now = clock.now()
        var owed = Int(((now - mark) / NightRunner.beat + 1e-6).rounded(.down))
        guard owed > 0 else { return }
        if owed > NightRunner.patience {
            mark = now - Double(NightRunner.patience) * NightRunner.beat
            count { $0.behind += owed - NightRunner.patience }
            owed = NightRunner.patience
        }
        for _ in 0..<owed * pace { step(night) }
        mark += Double(owed) * NightRunner.beat
        let load = strain
        if pace > 1, load.steps >= Night.rate, load.mean * Double(Night.rate * pace) > NightRunner.share { pace = 1 }
        publish(night)
    }

    private func step(_ night: Night) {
        let began = threadTime()
        night.step()
        let took = threadTime() - began
        changed = true
        count {
            $0.steps += 1
            $0.mean += (took - $0.mean) / Double(min($0.steps, Night.rate * 3))
            $0.worst = max($0.worst, took)
        }
    }

    private func count(_ change: (inout Strain) -> Void) {
        gate.lock()
        change(&load)
        gate.unlock()
    }

    private func publish(_ night: Night) {
        let began = threadTime()
        var next = night.frame(height: height)
        let took = threadTime() - began
        gate.lock()
        next.stageBefore = next.tick == frame.tick && next.reins == frame.reins ? frame.stageBefore : next.reins.seat == frame.reins.seat ? frame.stage : next.stage
        if next.seen?.attacker != frame.seen?.attacker { news = news.compactMap { night.tell($0, night.viewer) } }
        news += next.news
        replies += next.replies
        settled += next.settled
        next.news = []
        next.replies = []
        next.settled = []
        if next.tick != frame.tick { published = frozen ? published : mark }
        frame = next
        load.frame += (took - load.frame) / 180
        gate.unlock()
    }

    private func tend(_ night: Night) {
        scouts.removeAll { scout in
            guard scout.gone else { return false }
            scout.release()
            return true
        }
        let now = clock.now()
        for scout in scouts {
            if scout.spoiled {
                guard now >= scout.born + Scout.again else { continue }
                guard let fresh = try? twin(night) else { scout.put(off: now); continue }
                scout.renew(fresh, at: now)
            }
            scout.run(from: night.tick, until: now + Scout.slice, clock)
        }
        if folder != nil, night.decided ? !closed : changed && now >= written + NightRunner.every { write(night) }
    }

    private func twin(_ night: Night) throws -> Night {
        let began = threadTime()
        defer { let took = threadTime() - began; count { $0.copy = max($0.copy, took) } }
        return try night.copy()
    }

    private func write(_ night: Night) {
        written = clock.now()
        changed = false
        guard let folder else { return }
        if night.decided {
            closed = true
            desk.async { [plan = night.plan, passages = night.passages, tick = night.tick] in NightFile.forget(plan, passages, tick, in: folder) }
            return
        }
        guard let save = try? night.snapshot() else { return count { $0.unsaved += 1 } }
        let file = folder.appendingPathComponent(NightFile.name(night.reins.way))
        desk.async { [self] in
            let began = threadTime()
            let done = (try? NightFile.write(NightFile.encode(save), to: file)) != nil
            let took = threadTime() - began
            count {
                $0.save = max($0.save, took)
                $0.unsaved = done ? 0 : $0.unsaved + 1
            }
        }
    }
}
