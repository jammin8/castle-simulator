import Foundation

@main struct UnderfootCheck {
    static func main() {
        var bad = 0
        func holds(_ name: String, _ ok: Bool, _ note: String = "") { if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", name, note) }
        let f = Underfoot(height: { x, z in x > 0 ? x * 0.3 : 0 }, kind: { x, z in z > 100 ? 5 : z < -100 ? 255 : 8 })
        let man = Going.Chart(Going.Body()), scout = Going.Chart(Going.Body(pack: 4, armour: 0, drive: 1))
        let flat = f.share(-50, 0, toward: SIMD2(1, 0), man), up = f.share(50, 0, toward: SIMD2(1, 0), man), side = f.share(50, 0, toward: SIMD2(0, 1), man), down = f.share(50, 0, toward: SIMD2(-1, 0), man)
        holds("flat turf is close to a man's own pace", flat > 0.85 && flat <= 1.01, "\(flat)")
        holds("uphill is slowest, across lies between", up < down && up < side && side < flat, "\(up) \(side) \(down)")
        holds("loose stones are slower than grass on the same slope", f.share(50, 150, toward: SIMD2(1, 0), man) < up * 0.9)
        let p = f.place(50, 0, toward: SIMD2(1, 1))
        holds("slope splits into rise and cross", abs(p.rise - 0.2121) < 0.002 && abs(p.cross - 0.2121) < 0.002, "\(p.rise) \(p.cross)")
        holds("a long leg equals its middle on even ground", abs(f.share(from: SIMD2(20, 0), to: SIMD2(80, 0), man) - up) < 0.003)
        holds("own pace drops out of the share", abs(f.share(-50, 0, toward: SIMD2(1, 0), scout) - flat) < 0.05)
        f.water(-80, 0, radius: 3, deep: 1.6, flow: 1)
        holds("deep water stops a leg", f.share(from: SIMD2(-100, 0), to: SIMD2(-60, 0), man) == 0)
        f.wet = 0.8
        for _ in 0..<20 { f.tread(-20, 0, passes: 8) }
        holds("wet grass turns to mud under two companies' feet", f.ground[f.cell(-20, 0)] == .mud && f.ground[f.cell(-22, 0)] == .turf)
        let wetman = Going.Chart(Going.Body(), wet: 0.8)
        holds("and the mud slows the next one", f.share(-20, 0, toward: SIMD2(1, 0), wetman) < f.share(-24, 0, toward: SIMD2(1, 0), wetman) * 0.85)
        f.set(0, 50, radius: 2) { g, h, _, _ in g = .rubble; h += 1 }
        holds("a heap can be laid", f.ground[f.cell(1, 50)] == .rubble && f.level(0, 50) > 0.9)
        let d = f.downhill(50, 0), lean = f.stance(50, 0, toward: SIMD2(0, 1), Going.Body())
        holds("downhill points down and a stance knows its slope", d.x < -0.99 && abs(lean.rise) < 0.001 && abs(lean.cross - 0.3) < 0.002 && lean.hands == 0, "\(lean)")
        let cliff = Underfoot(height: { x, _ in max(0, x - 10) * 1.2 }, kind: { _, _ in 2 })
        holds("hands come a metre before the steep part", cliff.stance(9.2, 0, toward: SIMD2(1, 0), Going.Body()).hands > 0 && cliff.stance(7, 0, toward: SIMD2(1, 0), Going.Body()).hands == 0)
        let hole = Underfoot.Passage(points: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(20, -4, 0)], width: [1, 0.8, 0.8], roof: [2, 1.1, 1.1], ground: [.slab, .broken, .broken])!
        holds("a roof is seen a metre ahead, both ways", hole.low(8.5) == 2 && hole.low(9.5) == 1.1 && hole.low(9.5, ahead: -1) == 2 && hole.low(10.5, ahead: -1) == 1.1 && abs(hole.spot(5).x - 5) < 0.01 && abs(hole.place(12).rise + 0.4) < 0.001)
        f.passages = [hole]
        holds("the roof is found from where a person stands", f.roof(9.5, 0, 0.3, toward: SIMD2(1, 0)) == 1.1 && f.roof(9.5, 0, 0, toward: SIMD2(-1, 0)) == 2 && f.roof(9.5, 5, 0) == 9)
        if CommandLine.arguments.count > 2 {
            let file = URL(fileURLWithPath: CommandLine.arguments[2]), all = Underfoot.Passage.all(file), secret = all["secret-tunnel"]
            let ways = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any])?["ways"] as? [[String: Any]], drawn = ways?.first { $0["id"] as? String == "secret-tunnel" }
            let room = (drawn?["clear"] as? [Any] ?? []).compactMap { ($0 as? [NSNumber])?.map(\.floatValue) }, least = room.compactMap(\.last).min() ?? -1, thin = min(room.compactMap(\.first).min() ?? -1, (drawn?["width"] as? NSNumber)?.floatValue ?? 99)
            holds("the drawn ways load with width and roof", all.count >= 10 && (secret?.length ?? 0) > 130 && abs((secret?.roof.min() ?? 9) - least) < 0.001 && abs((secret?.width.min() ?? 9) - thin) < 0.001, "\(all.count) ways, tunnel roof \(least) width \(thin)")
        }
        holds("the rim is safe", f.share(-900, 900, toward: SIMD2(1, 0), man) >= 0 && f.level(900, 900).isFinite)
        if CommandLine.arguments.count > 1, let w = Underfoot(folder: URL(fileURLWithPath: CommandLine.arguments[1])) {
            let road = w.share(from: SIMD2(4, 200), to: SIMD2(-6, 150), man)
            holds("the real ground loads", w.level(0, -22) > 5, "\(w.level(0, -22)) \(road)")
        }
        let box = FileManager.default.temporaryDirectory.appendingPathComponent("underfoot-\(UUID().uuidString)"), high = box.appendingPathComponent("inner.f32"), sort = box.appendingPathComponent("inner-kind.u8")
        try? FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
        var tall = [Float](repeating: 2, count: 1025 * 1153)
        tall[600_000] = 3
        try? tall.withUnsafeBytes { Data($0) }.write(to: high)
        try? Data(repeating: 8, count: 1025 * 1153).write(to: sort)
        holds("unmarked ground loads only when nobody asks for a mark", Underfoot(folder: box) != nil && Underfoot(folder: box, mark: 7) == nil && Underfoot.fault(box, mark: 7) == "the ground carries no mark of a plan")
        holds("marked ground loads for its own plan only", Underfoot.stamp(box, mark: 7) && Underfoot(folder: box, mark: 7) != nil && Underfoot(folder: box, mark: 8) == nil && Underfoot.fault(box, mark: 8) == "the ground was made for another plan")
        tall[600_001] = 2.01
        try? tall.withUnsafeBytes { Data($0) }.write(to: high)
        holds("a height changed later is noticed", Underfoot(folder: box, mark: 7) == nil && Underfoot.fault(box, mark: 7) == "the ground was changed after it was marked")
        var sorts = Data(repeating: 8, count: 1025 * 1153)
        _ = Underfoot.stamp(box, mark: 7)
        sorts[sorts.count - 1] = 9
        try? sorts.write(to: sort)
        holds("a surface changed later is noticed, to the last cell", Underfoot(folder: box, mark: 7) == nil)
        let fine = box.appendingPathComponent("top.f32")
        var drawn = [Float](repeating: 5, count: 2049 * 2305)
        for r in 0..<2305 { for c in 0..<2049 where r % 2 == 0 && c % 2 == 0 { drawn[r * 2049 + c] = Float(c) / 4 - 256 } }
        _ = Underfoot.stamp(box, mark: 7)
        try? drawn.withUnsafeBytes { Data($0) }.write(to: fine)
        let seen = Underfoot(folder: box)
        holds("the drawn ground goes before the planned one", abs((seen?.level(100, 50) ?? 0) - 100) < 0.01 && abs((seen?.level(-37, -200) ?? 0) + 37) < 0.01, "\(seen?.level(100, 50) ?? -1)")
        holds("a mark of the planned ground does not cover the drawn one", Underfoot(folder: box, mark: 7) == nil && Underfoot.stamp(box, mark: 7) && Underfoot(folder: box, mark: 7) != nil)
        try? Data([1, 2, 3]).write(to: fine)
        holds("a broken drawn ground is refused, not replaced", Underfoot(folder: box) == nil)
        try? FileManager.default.removeItem(at: fine)
        try? Data([1, 2, 3]).write(to: sort)
        holds("a short file is refused", Underfoot(folder: box) == nil && !Underfoot.stamp(box, mark: 7))
        try? FileManager.default.removeItem(at: box)
        var t = timespec(), e = timespec(), sum: Float = 0
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
        for k in 0..<200_000 { sum += f.share(Float(k % 400) - 200, Float(k % 300) - 150, toward: SIMD2(Float(k % 7) - 3, 1), man) }
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &e)
        let ns = (Double(e.tv_sec - t.tv_sec) * 1e9 + Double(e.tv_nsec - t.tv_nsec)) / 200_000
        holds("one look under a microsecond", ns < 1000 && sum > 0, "\(Int(ns)) ns")
        print(bad == 0 ? "UNDERFOOT PASSES" : "UNDERFOOT FAILS \(bad)")
        exit(bad == 0 ? 0 : 1)
    }
}
