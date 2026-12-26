#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

#if canImport(Darwin)
typealias MallocLoggerFn = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

nonisolated(unsafe) var gAllocCount: UInt64 = 0
nonisolated(unsafe) var gAllocBytes: UInt64 = 0

func perfMallocLogger(
    _ type: UInt32,
    _ arg1: UInt,
    _ arg2: UInt,
    _ arg3: UInt,
    _ result: UInt,
    _ frames: UInt32
) {
    let flags = type & 6
    if flags == 2 {
        gAllocCount &+= 1
        gAllocBytes &+= UInt64(arg2)
    } else if flags == 6 {
        gAllocCount &+= 1
        gAllocBytes &+= UInt64(arg3)
    }
}
#endif

@inline(__always)
func processCpuTimeNs() -> UInt64 {
    var ts = timespec()
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts)
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

struct AllocTracker {
#if canImport(Darwin)
    let loggerPtr: UnsafeMutablePointer<MallocLoggerFn?>?
    init() {
        let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger")
        loggerPtr = sym?.assumingMemoryBound(to: MallocLoggerFn?.self)
    }
    func reset() {
        gAllocCount = 0
        gAllocBytes = 0
    }
    func start() {
        loggerPtr?.pointee = perfMallocLogger
    }
    func stop() {
        loggerPtr?.pointee = nil
    }
    func read() -> (UInt64, UInt64) {
        (gAllocCount, gAllocBytes)
    }
#else
    let enablePtr: UnsafeMutablePointer<Int32>?
    let countPtr: UnsafeMutablePointer<UInt64>?
    let bytesPtr: UnsafeMutablePointer<UInt64>?
    init() {
        enablePtr = dlsym(nil, "perf_alloc_enable")?.assumingMemoryBound(to: Int32.self)
        countPtr = dlsym(nil, "perf_alloc_count")?.assumingMemoryBound(to: UInt64.self)
        bytesPtr = dlsym(nil, "perf_alloc_bytes")?.assumingMemoryBound(to: UInt64.self)
    }
    func reset() {
        countPtr?.pointee = 0
        bytesPtr?.pointee = 0
    }
    func start() {
        enablePtr?.pointee = 1
    }
    func stop() {
        enablePtr?.pointee = 0
    }
    func read() -> (UInt64, UInt64) {
        (countPtr?.pointee ?? 0, bytesPtr?.pointee ?? 0)
    }
#endif
}

enum RecordedAction {
    case order([Int], Int)
    case rally(Int)
    case breach(Int)
}

struct ScheduledEvent {
    let step: Int
    let action: RecordedAction
}

struct Scenario {
    let name: String
    let attacker: Bool
    let difficulty: Int
    let drive: (Battle, Int, inout [RecordedAction]) -> Void
}

struct TraceRecord {
    let name: String
    let attacker: Bool
    let difficulty: Int
    let steps: Int
    let winner: Bool?
    let hash: UInt64
    let events: [ScheduledEvent]
}

@main
struct Perf {
    static let dt = 1.0 / 60.0

    @inline(__always)
    static func mix(_ h: inout UInt64, _ v: UInt64) {
        h ^= v
        h &*= 0x100000001b3
    }

    static func hashState(_ b: Battle, _ h: inout UInt64) {
        mix(&h, b.remaining.bitPattern)
        mix(&h, b.capture.bitPattern)
        mix(&h, b.cooldown.bitPattern)
        mix(&h, b.winner == nil ? 0 : (b.winner! ? 2 : 1))
        for g in b.gates { mix(&h, g.bitPattern) }
        for br in b.breaches { mix(&h, br ? 1 : 0) }
        for r in b.reserves { mix(&h, UInt64(bitPattern: Int64(r))) }
        for r in b.readyReserves { mix(&h, UInt64(bitPattern: Int64(r))) }
        mix(&h, b.nextWave?.bitPattern ?? UInt64.max)
        for u in b.units {
            mix(&h, UInt64(bitPattern: Int64(u.id)))
            mix(&h, u.attacker ? 1 : 0)
            mix(&h, UInt64(bitPattern: Int64(u.kind)))
            mix(&h, UInt64(bitPattern: Int64(u.lane)))
            mix(&h, u.x.bitPattern)
            mix(&h, u.z.bitPattern)
            mix(&h, u.hp.bitPattern)
            mix(&h, UInt64(bitPattern: Int64(u.target ?? -1)))
            mix(&h, u.rallied.bitPattern)
            mix(&h, UInt64(bitPattern: Int64(u.wave)))
            mix(&h, u.fatigue.bitPattern)
            mix(&h, UInt64(bitPattern: Int64(u.ammo)))
            mix(&h, u.reload.bitPattern)
            mix(&h, u.lastShot.bitPattern)
        }
    }

    static func ids(_ b: Battle, _ team: Bool, _ kind: Int? = nil) -> [Int] {
        b.units.filter { $0.attacker == team && $0.hp > 0 && (kind == nil || $0.kind == kind) }.map(\.id)
    }

    static func emitOrder(_ b: Battle, _ unitIds: [Int], _ lane: Int, _ out: inout [RecordedAction]) {
        guard !unitIds.isEmpty else { return }
        b.order(unitIds, lane: lane)
        out.append(.order(unitIds, lane))
    }

    static func emitRallyBusiest(_ b: Battle, _ team: Bool, _ out: inout [RecordedAction]) {
        guard b.cooldown <= 0 else { return }
        let counts = (0..<3).map { lane in
            b.units.filter { $0.attacker == team && $0.hp > 0 && $0.lane == lane && $0.target != nil }.count
        }
        let lane = counts.indices.max { counts[$0] < counts[$1] }!
        if counts[lane] > 1 {
            b.rally(lane)
            out.append(.rally(lane))
        }
    }

    static func emitBreach(_ b: Battle, _ side: Int, _ out: inout [RecordedAction]) {
        b.breaches[side] = true
        out.append(.breach(side))
    }

    static func emitMatch(_ b: Battle, _ out: inout [RecordedAction]) {
        var need = [0.0, 0.0, 0.0]
        var have = [0.0, 0.0, 0.0]
        for u in b.units where u.hp > 0 {
            if u.attacker { need[u.z < -3.6 ? 1 : u.lane] += u.hp } else { have[u.lane] += u.hp }
        }
        let scale = have.reduce(0, +) / max(0.01, need.reduce(0, +))
        let gap = (0..<3).map { need[$0] * scale - have[$0] }
        let to = gap.indices.max { gap[$0] < gap[$1] }!
        let from = gap.indices.min { gap[$0] < gap[$1] }!
        if gap[to] - gap[from] > 1.1,
           let id = b.units.filter({ !$0.attacker && $0.hp > 0 && $0.lane == from }).max(by: { $0.hp < $1.hp })?.id {
            emitOrder(b, [id], to, &out)
        }
    }

    static func emitPress(_ b: Battle, _ count: Int, _ out: inout [RecordedAction]) {
        guard b.remaining < Battle.duration - 50 else { return }
        let cost = (0..<3).map { lane in
            b.units.filter { !$0.attacker && $0.lane == lane }.reduce(0) { $0 + $1.hp } + b.gates[lane] * 1.5
                - 0.25 * b.units.filter { $0.attacker && $0.lane == lane }.reduce(0) { $0 + $1.hp }
        }
        let lane = cost.indices.min { cost[$0] < cost[$1] }!
        let movers = b.units.filter { $0.attacker && $0.hp > 0 && $0.lane != lane && $0.z > 3.6 && $0.target == nil }
        let pick = Array(movers.map(\.id).prefix(count))
        emitOrder(b, pick, lane, &out)
    }

    static func makeScenarios() -> [Scenario] {
        [
            Scenario(name: "atk-d0-idle", attacker: true, difficulty: 0) { _, _, _ in },
            Scenario(name: "atk-d1-rally", attacker: true, difficulty: 1) { b, _, out in
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d2-mass-centre", attacker: true, difficulty: 2) { b, t, out in
                if t == 0 { emitOrder(b, ids(b, true), 1, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d0-flank-left", attacker: true, difficulty: 0) { b, t, out in
                if t == 50 { emitOrder(b, ids(b, true, 0), 0, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d1-flank-right", attacker: true, difficulty: 1) { b, t, out in
                if t == 56 { emitOrder(b, ids(b, true, 0), 2, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d2-press-5s", attacker: true, difficulty: 2) { b, t, out in
                if t % 5 == 0 { emitPress(b, 2, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d1-breach-left", attacker: true, difficulty: 1) { b, t, out in
                if t == 15 { emitBreach(b, 0, &out) }
                if t == 25 { emitOrder(b, ids(b, true, 0), 0, &out) }
                if t % 10 == 0 { emitPress(b, 3, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "atk-d0-breach-both", attacker: true, difficulty: 0) { b, t, out in
                if t == 20 { emitBreach(b, 0, &out); emitBreach(b, 1, &out) }
                if t % 8 == 0 { emitPress(b, 4, &out) }
                emitRallyBusiest(b, true, &out)
            },
            Scenario(name: "def-d0-idle", attacker: false, difficulty: 0) { _, _, _ in },
            Scenario(name: "def-d1-rally", attacker: false, difficulty: 1) { b, _, out in
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d2-centre", attacker: false, difficulty: 2) { b, t, out in
                if t == 0 { emitOrder(b, ids(b, false), 1, &out) }
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d0-match-1s", attacker: false, difficulty: 0) { b, t, out in
                if t % 1 == 0 { emitMatch(b, &out) }
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d1-match-3s", attacker: false, difficulty: 1) { b, t, out in
                if t % 3 == 0 { emitMatch(b, &out) }
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d2-match-6s", attacker: false, difficulty: 2) { b, t, out in
                if t % 6 == 0 { emitMatch(b, &out) }
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d1-breach-right", attacker: false, difficulty: 1) { b, t, out in
                if t == 25 { emitBreach(b, 1, &out) }
                if t % 2 == 0 { emitMatch(b, &out) }
                emitRallyBusiest(b, false, &out)
            },
            Scenario(name: "def-d2-rotate", attacker: false, difficulty: 2) { b, t, out in
                if t % 12 == 0 { emitOrder(b, ids(b, false, 0), (t / 12) % 3, &out) }
                if t % 4 == 0 { emitMatch(b, &out) }
                emitRallyBusiest(b, false, &out)
            }
        ]
    }

    static func recordTrace(_ s: Scenario) -> TraceRecord {
        let b = Battle(attacker: s.attacker, difficulty: s.difficulty)
        var events: [ScheduledEvent] = []
        var pending: [RecordedAction] = []
        var h: UInt64 = 0xcbf29ce484222325
        var steps = 0
        var second = -1
        var elapsed = 0.0
        let maxSteps = Int(Battle.duration * 60) + 60
        while b.winner == nil && steps < maxSteps {
            let now = Int(elapsed + 1e-6)
            if now != second {
                second = now
                pending.removeAll(keepingCapacity: true)
                s.drive(b, now, &pending)
                for act in pending {
                    events.append(ScheduledEvent(step: steps, action: act))
                }
            }
            b.step(dt)
            elapsed += dt
            steps += 1
            hashState(b, &h)
        }
        return TraceRecord(
            name: s.name,
            attacker: s.attacker,
            difficulty: s.difficulty,
            steps: steps,
            winner: b.winner,
            hash: h,
            events: events
        )
    }

    static func applyAction(_ b: Battle, _ act: RecordedAction) {
        switch act {
        case .order(let ids, let lane):
            b.order(ids, lane: lane)
        case .rally(let lane):
            b.rally(lane)
        case .breach(let side):
            b.breaches[side] = true
        }
    }

    static func measureAllocations(_ traces: [TraceRecord]) -> (steps: Int, allocs: UInt64, bytes: UInt64) {
        let tracker = AllocTracker()
        tracker.reset()
        var totalSteps = 0
        for tr in traces {
            let b = Battle(attacker: tr.attacker, difficulty: tr.difficulty)
            var evIdx = 0
            let evCount = tr.events.count
            var step = 0
            tracker.start()
            while step < tr.steps {
                while evIdx < evCount && tr.events[evIdx].step == step {
                    applyAction(b, tr.events[evIdx].action)
                    evIdx += 1
                }
                let nextStop = evIdx < evCount ? tr.events[evIdx].step : tr.steps
                while step < nextStop {
                    b.step(dt)
                    step += 1
                }
            }
            tracker.stop()
            totalSteps += step
        }
        let (allocs, bytes) = tracker.read()
        return (totalSteps, allocs, bytes)
    }

    static func measureCpuRound(_ traces: [TraceRecord]) -> (steps: Int, cpuNs: UInt64, checksum: Double) {
        var totalSteps = 0
        var totalCpuNs: UInt64 = 0
        var checksum = 0.0
        for tr in traces {
            let b = Battle(attacker: tr.attacker, difficulty: tr.difficulty)
            var evIdx = 0
            let evCount = tr.events.count
            var step = 0
            let t0 = processCpuTimeNs()
            while step < tr.steps {
                while evIdx < evCount && tr.events[evIdx].step == step {
                    applyAction(b, tr.events[evIdx].action)
                    evIdx += 1
                }
                let nextStop = evIdx < evCount ? tr.events[evIdx].step : tr.steps
                while step < nextStop {
                    b.step(dt)
                    step += 1
                }
            }
            let t1 = processCpuTimeNs()
            totalCpuNs &+= (t1 &- t0)
            totalSteps += step
            checksum += b.remaining + b.capture + b.units[0].x
        }
        return (totalSteps, totalCpuNs, checksum)
    }

    static func hex64(_ v: UInt64) -> String {
        let s = String(v, radix: 16)
        return s.count >= 16 ? s : String(repeating: "0", count: 16 - s.count) + s
    }

    static func fmt(_ v: Double, _ digits: Int) -> String {
        var mult = 1.0
        for _ in 0..<digits { mult *= 10.0 }
        let scaled = Int64((v * mult).rounded())
        let neg = scaled < 0
        let mag = neg ? -scaled : scaled
        let scaleInt = Int64(mult)
        let whole = mag / scaleInt
        let frac = mag % scaleInt
        let fracStr = String(frac)
        let pad = fracStr.count < digits ? String(repeating: "0", count: digits - fracStr.count) + fracStr : fracStr
        return (neg ? "-" : "") + "\(whole).\(pad)"
    }

    static func padRight(_ s: String, _ width: Int) -> String {
        s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
    }

    static func padLeft(_ s: String, _ width: Int) -> String {
        s.count >= width ? s : String(repeating: " ", count: width - s.count) + s
    }

    static func main() {
        var rounds = 5
        var expectedHash: String? = nil
        var quiet = false
        var i = 1
        let args = CommandLine.arguments
        while i < args.count {
            if args[i] == "--rounds", i + 1 < args.count, let r = Int(args[i + 1]), r > 0 {
                rounds = r
                i += 2
            } else if args[i] == "--expect", i + 1 < args.count {
                expectedHash = args[i + 1].lowercased()
                i += 2
            } else if args[i] == "--quiet" {
                quiet = true
                i += 1
            } else {
                i += 1
            }
        }

        let scenarios = makeScenarios()
        var traces: [TraceRecord] = []
        var combinedHash: UInt64 = 0xcbf29ce484222325
        var totalSteps = 0
        for s in scenarios {
            let tr = recordTrace(s)
            traces.append(tr)
            mix(&combinedHash, tr.hash)
            totalSteps += tr.steps
            if !quiet {
                let winStr = tr.winner == true ? "ATK" : (tr.winner == false ? "DEF" : "NIL")
                print("\(padRight(tr.name, 20)) d=\(tr.difficulty) steps=\(padLeft(String(tr.steps), 5)) win=\(winStr) hash=\(hex64(tr.hash))")
            }
        }

        let hexCombined = hex64(combinedHash)
        if let exp = expectedHash, exp != hexCombined {
            print("HASH MISMATCH expected=\(exp) actual=\(hexCombined)")
            exit(2)
        }

        let allocResult = measureAllocations(traces)
        let _ = measureCpuRound(traces)

        var nsPerStepSamples: [Double] = []
        var totalCpuNs: UInt64 = 0
        var sink = 0.0
        for _ in 0..<rounds {
            let r = measureCpuRound(traces)
            totalCpuNs &+= r.cpuNs
            sink += r.checksum
            nsPerStepSamples.append(Double(r.cpuNs) / Double(r.steps))
        }
        nsPerStepSamples.sort()
        let medianNs = nsPerStepSamples[nsPerStepSamples.count / 2]
        let minNs = nsPerStepSamples.first!
        let meanNs = Double(totalCpuNs) / Double(totalSteps * rounds)
        let allocsPerStep = Double(allocResult.allocs) / Double(allocResult.steps)
        let bytesPerStep = Double(allocResult.bytes) / Double(allocResult.steps)

        print("SUMMARY scenarios=\(scenarios.count) steps=\(totalSteps) rounds=\(rounds) cpu_ns_per_step_median=\(fmt(medianNs, 1)) cpu_ns_per_step_min=\(fmt(minNs, 1)) cpu_ns_per_step_mean=\(fmt(meanNs, 1)) allocs_per_step=\(fmt(allocsPerStep, 3)) bytes_per_step=\(fmt(bytesPerStep, 1)) trace_hash=\(hexCombined) sink=\(fmt(sink, 3))")
    }
}
