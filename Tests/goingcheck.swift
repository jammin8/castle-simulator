import Foundation

@main struct GoingCheck {
    static var bad = 0
    static func near(_ name: String, _ got: Float, _ low: Float, _ high: Float) {
        let ok = got >= low && got <= high
        if !ok { bad += 1 }
        print(ok ? "ok  " : "BAD ", name, String(format: "%.3f in %.3f...%.3f", got, low, high))
    }
    static func holds(_ name: String, _ ok: Bool) { if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", name) }
    static func busy() -> Double { var t = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
    static func deg(_ d: Float) -> Float { tan(d * .pi / 180) }

    static func main() {
        typealias G = Going
        let crew = G.Body(pack: 22.7, armour: 0, drive: 1), slowCrew = G.Body(pack: 22.7, armour: 0, drive: 0), fastCrew = G.Body(pack: 22.7, armour: 0, drive: 2)
        for (d, slow, mid, fast) in [(Float(0), Float(0.96), Float(1.38), Float(1.68)), (15, 0.62, 0.90, 1.19), (30, 0.32, 0.55, 0.85)] {
            let c = cos(d * .pi / 180)
            near("loaded crew slow \(d) deg", G.pace(.init(ground: .road, rise: deg(d)), slowCrew) / c, slow * 0.88, slow * 1.08)
            near("loaded crew middle \(d) deg", G.pace(.init(ground: .road, rise: deg(d)), crew) / c, mid * 0.88, mid * 1.08)
            near("loaded crew fast \(d) deg", G.pace(.init(ground: .road, rise: deg(d)), fastCrew) / c, fast * 0.88, fast * 1.08)
        }
        near("foot in ranks on a road", G.pace(.init(ground: .road)), 1.08, 1.22)
        let man = G.Body(pack: 4, armour: 0, drive: 1), flat = G.pace(.init(ground: .paving), man)
        func ratio(_ g: G.Ground, _ depth: Float = 0, _ wet: Float = 0) -> Float { G.pace(.init(ground: g, wet: wet, depth: depth), man) / flat }
        near("grass over paving", ratio(.turf), 0.88, 1.0)
        near("bog over paving", ratio(.bog), 0.46, 0.60)
        near("river stones over paving", ratio(.gravel), 0.84, 0.94)
        near("rock strewn trail to quarry", ratio(.broken), 0.60, 0.86)
        near("brush over paving", ratio(.brush), 0.70, 0.88)
        near("snow sinking 0.15", ratio(.snow, 0.15) / 0.92, 0.55, 0.65)
        near("snow sinking 0.35", ratio(.snow, 0.35) / 0.92, 0.19, 0.27)
        for (d, r) in [(Float(0.35), Float(0.586)), (0.60, 0.54), (0.90, 0.467)] { near("wading \(d)", G.wade(d), r * 0.92, r * 1.08) }
        let hiker = G.Body(pack: 0, armour: 0, drive: 1)
        for (d, up, low) in [(Float(24.6), Float(0.76), Float(0.87)), (30.5, 0.63, 0.74), (35.0, 0.56, 0.65), (38.8, 0.48, 0.59)] {
            near("stairs up \(d)", G.pace(.init(ground: .stairs, rise: deg(d)), hiker), up * 0.85, up * 1.5)
            near("stairs down \(d)", G.pace(.init(ground: .stairs, rise: -deg(d)), hiker), low * 0.85, low * 1.4)
        }
        near("level across a 30 deg hillside", G.pace(.init(ground: .turf, cross: deg(30)), crew) / G.pace(.init(ground: .turf), crew), 0.60, 0.85)
        near("starlight on a road", G.sight(0.1, 0.08), 0.76, 0.86)
        near("starlight off the road", G.sight(0.1, 0.45), 0.62, 0.76)
        near("part moon on stony ground", G.sight(0.35, 0.35), 0.78, 0.87)
        near("load 0 against 22 percent", G.haul(0, 0) / G.haul(16.5, 0), 1.02, 1.09)
        near("load 66 percent against 0", G.haul(49.5, 0) / G.haul(0, 0), 0.72, 0.79)
        near("friction needed at 10 deg", G.need(-deg(10), 0), 0.29, 0.35)
        near("friction needed at 20 deg", G.need(-deg(20), 0), 0.42, 0.49)
        near("effort at 1.34 m/s unloaded", G.power(1.34, 0, 1, 0), 3.4, 4.8)
        near("file of men through a neck at 0.5 m/s", G.through(0.8, 0.5), 0.50, 0.62)
        near("crowd through a 2.5 m gate", G.through(2.5, 1.15), 2.2, 4.8)
        near("mule climb in metres an hour", G.pace(.init(ground: .road, rise: 0.25), .init(mover: .horse)) * 0.25 * 3600, 400, 760)

        for g in G.Ground.allCases where g != .cliff && g != .stairs && g != .fineScree {
            var last: Float = 9
            var ok = true
            for i in 0...60 { let v = G.pace(.init(ground: g, rise: Float(i) / 40)); if v > last + 0.0001 { ok = false }; last = v }
            holds("\(g) never gets faster as it steepens", ok)
        }
        for g in G.Ground.allCases {
            var ok = true
            for i in -40...40 { for w in 0...4 { for l in [Float(0), 0.1, 0.35, 1] { for m in G.Mover.allCases {
                let p = G.Place(ground: g, rise: Float(i) / 30, cross: Float(i % 5) / 20, wet: Float(w) / 4), b = G.Body(mover: m, light: l), s = G.step(p, b)
                if s.speed.isNaN || s.speed < 0 || s.speed > 4 || s.slip < 0 || s.slip > 1 || s.effort.isNaN || s.noise.isNaN || s.passable != G.open(p, b) || (s.passable && s.abreast < 1) { ok = false }
                if l < 1, s.speed > G.pace(p, G.Body(mover: m, light: 1)) + 0.0001 { ok = false }
            } } } }
            holds("\(g) stays whole and is never faster in the dark", ok)
        }
        func t(_ g: G.Ground, _ r: Float, _ b: G.Body = .init(), wet: Float = 0) -> G.Step { G.step(.init(ground: g, rise: r, wet: wet), b) }
        holds("loose scree uphill is much harder than grass", t(.fineScree, 0.5).speed < 0.65 * t(.turf, 0.5).speed && t(.fineScree, 0.5).effort / t(.fineScree, 0.5).speed > 1.5 * t(.turf, 0.5).effort / t(.turf, 0.5).speed)
        holds("scree downhill is a run by day", t(.fineScree, -0.55).speed > 1.5 * t(.turf, -0.55).speed)
        holds("coarse blocks are slow both ways", t(.boulders, 0).speed < 0.5 * t(.turf, 0).speed)
        holds("wet grass on a hill slips far more than dry", t(.turf, -0.3, wet: 1).slip > 5 * t(.turf, -0.3).slip)
        let crag = t(.broken, 0.6, wet: 0.9), lane = t(.road, 0.1)
        holds("100 m of wet crag hurts a few men in a hundred, a road nobody", crag.slip * crag.hurt * 100 > 0.005 && crag.slip * crag.hurt * 100 < 0.10 && lane.slip * lane.hurt * 100 < 0.0005)
        holds("down hurts more than up", t(.broken, -0.4).slip * t(.broken, -0.4).hurt > 2.5 * t(.broken, 0.4).slip * t(.broken, 0.4).hurt)
        holds("a cliff stops a man and lets a climber by", !t(.cliff, 3).passable && t(.cliff, 3, .init(armour: 0, climber: true)).passable)
        holds("horses refuse boulders, bog and coarse scree", [.boulders, .bog, .coarseScree, .rubble].allSatisfy { !t($0, 0, .init(mover: .horse)).passable })
        holds("horses take a short 40 in 100 on grass, not 55", t(.turf, 0.4, .init(mover: .horse)).passable && !t(.turf, 0.55, .init(mover: .horse)).passable)
        holds("carts take 1 in 10 on a road, not 1 in 4", t(.road, 0.1, .init(mover: .cart)).passable && !t(.road, 0.25, .init(mover: .cart)).passable)
        holds("a troll team hauls an engine up the 14% Crown road, men alone do not", t(.road, 0.14, .init(mover: .engine, climb: 1.6)).passable && !t(.road, 0.14, .init(mover: .engine)).passable)
        holds("engines take 1 in 12 on a road, not 1 in 6", t(.road, 0.08, .init(mover: .engine)).passable && !t(.road, 0.167, .init(mover: .engine)).passable)
        holds("trolls stay out of bogs and off timber", !t(.bog, 0, .init(mover: .troll)).passable && !t(.timber, 0, .init(mover: .troll)).passable)
        holds("a mailed man cannot ford 1.1 m or a strong current", !G.open(.init(ground: .deep, depth: 1.1), .init()) && !G.open(.init(ground: .shallow, depth: 0.6, flow: 1.6), .init()))
        holds("gravel is heard further than grass", G.heard(t(.gravel, 0).noise, ambient: 30) > 4 * G.heard(t(.turf, 0).noise, ambient: 30))
        holds("rain lays the dust", t(.soil, 0).dust > 0.5 && t(.soil, 0, wet: 0.3).dust == 0)
        let hall = G.pace(.init(ground: .slab)), low = G.pace(.init(ground: .slab, height: 1.2)), creep = G.pace(.init(ground: .slab, height: 0.9))
        holds("a man stoops under 1.2 m at 0.76 of his pace and crawls under 0.9 m at 0.38", abs(low / hall - 0.76) < 0.02 && abs(creep / hall - 0.38) < 0.02)
        let small = G.Body(tall: 1.3), tall = G.Body(tall: 1.9)
        holds("a small person walks upright where a tall one stoops", G.pace(.init(ground: .slab, height: 1.4), small) == G.pace(.init(ground: .slab), small) && G.pace(.init(ground: .slab, height: 1.4), tall) < 0.85 * G.pace(.init(ground: .slab), tall))
        holds("a troll does not fit under 3 m, a horse not under 2 m", G.pace(.init(ground: .road, height: 3), .init(mover: .troll)) == 0 && G.pace(.init(ground: .road, height: 2), .init(mover: .horse)) == 0)
        holds("ranks break on boulders", G.step(.init(ground: .boulders, width: 10)).abreast * 2 < G.step(.init(ground: .road, width: 10)).abreast)
        holds("steep load climbs slower", t(.turf, 0.4, .init(pack: 25, armour: 20)).speed < 0.8 * t(.turf, 0.4, .init(pack: 2, armour: 0)).speed)
        near("share on a flat road", G.share(.init(ground: .road)), 0.97, 1.03)
        for m in G.Mover.allCases { near("share \(m) on a flat road", G.share(.init(ground: .road), .init(mover: m)), 0.85, 1.05) }

        let n = 400_000
        var sum: Float = 0, start = busy()
        for i in 0..<n { sum += G.pace(.init(ground: G.Ground(rawValue: UInt8(i % 21))!, rise: Float(i % 97) / 97 - 0.5, wet: Float(i % 7) / 7), .init(light: 0.3)) }
        let quick = (busy() - start) / Double(n) * 1e9
        start = busy()
        for i in 0..<n { sum += G.step(.init(ground: G.Ground(rawValue: UInt8(i % 21))!, rise: Float(i % 97) / 97 - 0.5, wet: Float(i % 7) / 7), .init(light: 0.3)).slip }
        let full = (busy() - start) / Double(n) * 1e9
        print(String(format: "pace %.0f ns, step %.0f ns", quick, full), sum > 0)
        let chart = G.Chart(.init(light: 0.3), wet: 0.4)
        var total: Float = 0, wide = 0, seen = 0
        for g in G.Ground.allCases where g != .shallow && g != .deep && g != .snow { for i in 0..<400 { for j in 0..<10 {
            let r = Float(i) / 200 - 1, c = Float(j) / 12, a = chart.pace(g, r, c), b = G.pace(.init(ground: g, rise: r, cross: c, wet: 0.4), .init(light: 0.3))
            if (a > 0) != (b > 0) { wide += 1 }
            if b > 0 { total += abs(a - b); seen += 1; if abs(a - b) > 0.06 { wide += 1 } }
        } } }
        near("chart against the full model, mean gap in m/s", total / Float(seen), 0, 0.008)
        near("chart against the full model, share of places more than 0.06 off", Float(wide) / Float(seen), 0, 0.02)
        start = busy()
        for i in 0..<n { sum += chart.pace(G.Ground(rawValue: UInt8(i % 21))!, Float(i % 97) / 97 - 0.5, Float(i % 7) / 20) }
        let look = (busy() - start) / Double(n) * 1e9
        print(String(format: "chart %.0f ns", look), sum > 0)
        near("chart in ns", Float(look), 0, 160)
        near("pace in ns", Float(quick), 0, 700)
        print(bad == 0 ? "GOING PASSES" : "GOING FAILS \(bad)")
        exit(bad == 0 ? 0 : 1)
    }
}
