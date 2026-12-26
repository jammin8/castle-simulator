import Foundation
#if canImport(Darwin)
import Darwin
#endif

@main struct CoresCheck {
    static func now() -> UInt64 {
        var t = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
        return UInt64(t.tv_sec) * 1_000_000_000 + UInt64(t.tv_nsec)
    }
    static func ms(_ body: () -> Void) -> Double {
        let t = now()
        body()
        return Double(now() - t) / 1e6
    }
    static func line(_ name: String, _ v: [Double], perSecond: Double) {
        guard !v.isEmpty else { return }
        let s = v.sorted(), mean = v.reduce(0, +) / Double(v.count)
        func at(_ q: Double) -> Double { s[min(s.count - 1, Int(q * Double(s.count)))] }
        print(name.padding(toLength: 22, withPad: " ", startingAt: 0) + String(format: " n=%6d mean %.4f p50 %.4f p95 %.4f p99 %.4f max %.3f ms | %.2f ms per battle second", v.count, mean, at(0.5), at(0.95), at(0.99), s.last!, mean * perSecond))
    }
    static func main() {
        let args = CommandLine.arguments
        func value(_ key: String, _ usual: Double) -> Double { args.first { $0.hasPrefix("--\(key)=") }.flatMap { Double($0.dropFirst(key.count + 3)) } ?? usual }
        let seed = UInt64(value("seed", 7)), until = value("until", 50) * 60, from = value("from", 0) * 60
        let linked = args.contains("--masonry"), people = !args.contains("--nocrowd")
        #if canImport(Darwin)
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        #endif
        var start = Siege.Start()
        start.seed = seed
        var siege: Siege!, crowd: Crowd!
        print(String(format: "init siege %.1f ms", ms { siege = Siege(start, modules: linked ? [MasonryLink(seed: seed)] : []) }))
        siege.spectating = true
        print(String(format: "init crowd %.1f ms", ms { crowd = Crowd(seed: seed) }))
        var ticks = [Double](), whole = [Double](), seconds = [Double](), stages = [Double](), betweens = [Double](), crowds = [Double](), minutes = [[Double]](), rows = [String]()
        var before = Stage(siege) { Site.height($0, $1) }, after = before
        let stall = args.contains("--stall")
        var present = Set<Int>(), arrivals = [(Double, Int, Double)](), places = [Int: SIMD2<Float>](), leaps = [Double](), usualLeaps = [Double](), spikes = [(Double, Double, Int, Bool)]()
        crowd.eye = Crowd.Eye(x: 0, y: 30, z: 60)
        while siege.winner == nil, siege.clock < until {
            let measured = siege.clock >= from
            var six = 0.0
            for _ in 0..<6 {
                let t = ms { siege.tick() }
                six += t
                if measured { ticks.append(t); if Int((siege.clock * 60).rounded()) % 60 == 1 { seconds.append(t) } }
            }
            _ = siege.drain()
            before = after
            let s = ms { after = Stage(siege) { Site.height($0, $1) } }
            var crowdMs = 0.0
            for k in 0..<6 {
                var now = after
                let b = ms { now = Stage.between(before, after, Double(k) / 6) }
                if measured { betweens.append(b) }
                if people {
                    let stalled = stall && k == 5 && Int(siege.clock * 10) % 100 == 0
                    let c = ms { crowd.update(stage: now, dt: stalled ? 0.4 : 1 / 60) }
                    let shown = Set(now.figures.filter(\.shown).map(\.id)), new = shown.subtracting(present)
                    if !new.isEmpty, measured { arrivals.append((siege.clock, new.count, c)) }
                    present = shown
                    if measured {
                        var here = [Int: SIMD2<Float>](minimumCapacity: 2000), jump: Float = 0
                        for s in crowd.soldiers {
                            let at = SIMD2(Float(s.x), Float(s.z)), id = Int(s.id)
                            if let old = places[id], !stalled { jump = max(jump, ((at - old) * (at - old)).sum().squareRoot()) }
                            here[id] = at
                        }
                        places = here
                        if !new.isEmpty { leaps.append(Double(jump)) } else { usualLeaps.append(Double(jump)) }
                        spikes.append((siege.clock, c, new.count, stalled))
                    }
                    crowdMs = max(crowdMs, c)
                    if measured { crowds.append(c) }
                }
            }
            if measured { whole.append(six); stages.append(s) }
            let m = Int(siege.clock / 60)
            while minutes.count <= m { minutes.append([]) }
            minutes[m].append(crowdMs + six)
        }
        line("siege tick", ticks, perSecond: 60)
        line("siege tick at 1 Hz", seconds, perSecond: 1)
        line("siege six ticks", whole, perSecond: 10)
        line("stage build", stages, perSecond: 10)
        line("stage between", betweens, perSecond: 60)
        line("crowd update", crowds, perSecond: 60)
        for s in spikes.sorted(by: { $0.1 > $1.1 }).prefix(8) { print(String(format: "spike at %.1f s: %.2f ms, companies arriving %d%@", s.0, s.1, s.2, s.3 ? ", after a stall" : "")) }
        line("crowd, arrivals", arrivals.map(\.2), perSecond: 0)
        line("leap m, arrivals", leaps, perSecond: 0)
        line("leap m, else", usualLeaps, perSecond: 0)
        let heavy = minutes.enumerated().map { ($0.offset, $0.element.isEmpty ? 0 : $0.element.sorted()[$0.element.count * 95 / 100]) }.sorted { $0.1 > $1.1 }
        print("clock", siege.clock, "winner", String(describing: siege.winner), "soldiers", crowd.soldiers.count, "heaviest minutes p95 ms", heavy.prefix(5).map { "\($0.0): \(String(format: "%.2f", $0.1))" })
    }
}
