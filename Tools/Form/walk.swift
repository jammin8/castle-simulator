import Foundation

typealias P2 = SIMD2<Double>
let NX = 513, NZ = 577, NN = NX * NZ
func at(_ i: Int, _ j: Int) -> Int { j * NX + i }
func cell(_ x: Double, _ z: Double) -> Int { at(min(NX - 1, max(0, Int((x + 256).rounded()))), min(NZ - 1, max(0, Int((z + 312).rounded())))) }
func place(_ c: Int) -> P2 { P2(Double(c % NX) - 256, Double(c / NX) - 312) }
func hyp(_ a: P2, _ b: P2) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
func near(_ p: P2, _ a: P2, _ b: P2) -> (d: Double, t: Double) {
    let l = b - a, q = l.x * l.x + l.y * l.y, t = q > 0 ? min(1, max(0, ((p.x - a.x) * l.x + (p.y - a.y) * l.y) / q)) : 0
    return (hyp(p, a + l * t), t)
}

let steps: [(Int, Int)] = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1), (2, 1), (-2, -1), (2, -1), (-2, 1), (1, 2), (-1, -2), (1, -2), (-1, 2)]
let names = ["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut"]
let kinds: [Going.Ground] = [.cliff, .slab, .broken, .boulders, .coarseScree, .fineScree, .gravel, .soil, .turf, .brush, .forest, .mud, .bog, .road, .shallow, .deep, .snow, .slab, .cliff, .cliff, .paving, .paving, .stairs, .slab, .timber, .paving, .boulders, .paving, .rubble, .slab, .slab]

final class World: @unchecked Sendable {
    var fine = [Float](), h = [Float](repeating: 0, count: NN), kind = [Going.Ground](repeating: .turf, count: NN), depth = [Float](repeating: 0, count: NN), flow = [Float](repeating: 0, count: NN)
    var wall = [Bool](repeating: false, count: NN), inside = [Bool](repeating: false, count: NN), growth = [Float](repeating: 0, count: NN)
    var eyes: [(String, SIMD3<Double>)] = [], guards: [SIMD3<Double>] = [], decks: [(a: SIMD3<Double>, b: SIMD3<Double>, wide: Double, floor: Going.Ground)] = [], bench = [Float](repeating: -1, count: NN)
    var passages: [(name: String, pts: [SIMD3<Double>], wide: [Double], tall: [Double])] = []
    let plan: [String: Any]

    init(_ folder: String, _ form: String) {
        plan = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: form + "/plan.json"))) as! [String: Any]
        let fm = FileManager.default, round = fm.fileExists(atPath: folder + "/world.ways"), bare = !fm.fileExists(atPath: folder + "/ground.f32")
        let raw = try! Data(contentsOf: URL(fileURLWithPath: folder + (bare ? "/inner.f32" : "/ground.f32")))
        fine = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let k = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: folder + (bare ? "/inner-kind.u8" : "/ground-kind.u8"))))
        let hard = (try? Data(contentsOf: URL(fileURLWithPath: folder + "/inner-hard.u8"))).map { [UInt8]($0) }
        for j in 0..<NZ { for i in 0..<NX {
            var s: Float = 0, w: Float = 0
            for b in -1...1 { for a in -1...1 { let u = i * 2 + a, v = j * 2 + b; if u >= 0, v >= 0, u < 1025, v < 1153 { let q: Float = a == 0 && b == 0 ? 4 : a == 0 || b == 0 ? 2 : 1; s += fine[v * 1025 + u] * q; w += q } } }
            h[at(i, j)] = s / w
        } }
        for j in 0..<NZ { for i in 0..<NX {
            let c = at(i, j), g = grad(c), slope = (g.x * g.x + g.y * g.y).squareRoot(), v = Int(k[min(1152, j * 2) * 1025 + min(1024, i * 2)]), rock = hard.map { Double($0[min(1152, j * 2) * 1025 + min(1024, i * 2)]) / 255 } ?? 0
            if v < kinds.count { kind[c] = kinds[v] } else { kind[c] = slope > 1.25 ? .cliff : slope > 0.8 ? .broken : rock > 0.5 ? (slope > 0.45 ? .broken : .slab) : slope > 0.62 ? .brush : .turf }
        } }
        paint(form)
        for t in (plan["towers"] as! [String: [String: Any]]).values.sorted(by: { ($0["name"] as! String) < ($1["name"] as! String) }) { let a = t["at"] as! [Double]; eyes.append((t["name"] as! String, SIMD3(a[0], (t["top"] as! Double) + 1.7, a[1]))) }
        let g = plan["great_tower"] as! [String: Any], a = g["at"] as! [Double]
        eyes.append(("Great tower", SIMD3(a[0], (g["top"] as! Double) + 1.7, a[1])))
        guards = eyes.map { $0.1 }
        for q in (plan["walls"] as! [String: [String: Any]]).values { let pts = q["line"] as! [[Double]], walk = q["walk"] as! [Double]; for (n, y) in walk.enumerated() where n + 1 < pts.count { guards.append(SIMD3((pts[n][0] + pts[n + 1][0]) / 2, y + 1.7, (pts[n][1] + pts[n + 1][1]) / 2)) } }
        let files = round ? [folder + "/world.ways"] : ((try? fm.contentsOfDirectory(atPath: form + "/try")) ?? []).filter { $0.hasSuffix(".ways") }.map { form + "/try/" + $0 }
        var seen = Set<String>()
        for f in files.sorted() { for line in ((try? String(contentsOfFile: f, encoding: .utf8)) ?? "").split(separator: "\n") {
            let q = line.split(separator: " "); guard q.count > 2, seen.insert(String(q[0])).inserted else { continue }
            let pts = q.dropFirst(2).map { $0.split(separator: ",").compactMap { Double($0) } }.filter { $0.count >= 5 }
            if pts.count > 1 { passages.append((String(q[0]), pts.map { SIMD3($0[0], $0[1], $0[2]) }, pts.map { $0[3] }, pts.map { $0[4] })) }
        } }
    }

    func grad(_ c: Int) -> P2 {
        let i = c % NX, j = c / NX, a = max(0, i - 1), b = min(NX - 1, i + 1), d = max(0, j - 1), e = min(NZ - 1, j + 1)
        return P2(Double(h[at(b, j)] - h[at(a, j)]) / Double(b - a), Double(h[at(i, e)] - h[at(i, d)]) / Double(e - d))
    }

    func face(_ i: Int, _ j: Int, _ a: Int, _ b: Int) -> Float {
        let n = max(abs(a), abs(b)) * 2; var last = fine[min(1152, j * 2) * 1025 + min(1024, i * 2)], most: Float = 0
        for k in 1...n {
            let u = Double(i * 2) + Double(a * 2 * k) / Double(n), v = Double(j * 2) + Double(b * 2 * k) / Double(n), x = min(1023, Int(u)), z = min(1151, Int(v)), s = Float(u - Double(x)), t = Float(v - Double(z)), q = z * 1025 + x
            let y = (fine[q] * (1 - s) + fine[q + 1] * s) * (1 - t) + (fine[q + 1025] * (1 - s) + fine[q + 1026] * s) * t
            most = max(most, abs(y - last)); last = y
        }
        return most
    }

    func along(_ line: [P2], _ reach: Double, _ f: (Int, Double, Double) -> Void) {
        for (n, (a, b)) in zip(line, line.dropFirst()).enumerated() {
            let r = Int(reach.rounded(.up)) + 1
            for z in Int(min(a.y, b.y)) - r...Int(max(a.y, b.y)) + r { for x in Int(min(a.x, b.x)) - r...Int(max(a.x, b.x)) + r where abs(x) <= 256 && z >= -312 && z <= 264 {
                let q = near(P2(Double(x), Double(z)), a, b); if q.d <= reach { f(cell(Double(x), Double(z)), q.d, Double(n) + q.t) }
            } }
        }
    }

    func paint(_ form: String) {
        if let d = try? Data(contentsOf: URL(fileURLWithPath: form + "/water.json")), let w = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let s = w["streams"] as? [String: [String: Any]] {
            for v in s.values { let p = v["points"] as! [[String: Double]]
                for q in p { let deep = max(0.03, q["surface"]! - q["bed"]!), half = max(q["left"]!, q["right"]!), wide = q["left"]! + q["right"]!
                    let r = Int(half.rounded(.up)); for dz in -r...r { for dx in -r...r where Double(dx * dx + dz * dz) <= max(0.6, half * half) {
                        let c = cell(q["x"]! + Double(dx), q["z"]! + Double(dz)); depth[c] = max(depth[c], Float(deep)); flow[c] = Float(q["flow"]! / max(0.05, wide * deep * 0.7)); kind[c] = depth[c] > 0.5 ? .deep : .shallow
                    } } } }
        }
        let bridges = (plan["crossings"] as! [[String: Any]]).filter { ($0["what"] as! String).contains("bridge") }.map { P2(($0["at"] as! [Double])[0], ($0["at"] as! [Double])[1]) }
        for r in plan["roads"] as! [[String: Any]] { let raw = r["points"] as! [[Double]], pts = raw.map { P2($0[0], $0[1]) }, w = r["width"] as! Double
            along(pts, max(0.75, w / 2)) { c, _, s in
                let k = min(pts.count - 2, Int(s)), t = s - Double(k), p = pts[k] + (pts[k + 1] - pts[k]) * t, y = raw[k][2] + (raw[k + 1][2] - raw[k][2]) * t, l = max(0.1, hyp(pts[k], pts[k + 1])), n = P2(-(pts[k + 1] - pts[k]).y / l, (pts[k + 1] - pts[k]).x / l)
                let over = bridges.contains { hyp($0, p) < 14 } && Double(self.h[c]) < y - 0.5
                if !over, r["trod"] == nil, self.depth[c] < 0.03 || w > 4 { self.kind[c] = w > 4 ? .road : .soil; if w > 4 { self.depth[c] = 0; self.flow[c] = 0 } }
                if !over, w < 4 { self.h[c] = Float(self.height(p.x, p.y)); let a = p + n * 0.5, b = p - n * 0.5; self.bench[c] = Float(abs(self.height(a.x, a.y) - self.height(b.x, b.y))) }
            }
            var run: [SIMD3<Double>] = [], last: SIMD3<Double>?
            for (k, (a, b)) in zip(pts, pts.dropFirst()).enumerated() { let m = max(1, Int(hyp(a, b) * 2)); for e in 0..<m { let t = Double(e) / Double(m), p = a + (b - a) * t, y = raw[k][2] + (raw[k + 1][2] - raw[k][2]) * t, q = SIMD3(p.x, y, p.y)
                if bridges.contains(where: { hyp($0, p) < 14 }), height(p.x, p.y) < y - 0.5 { if run.isEmpty, let last { run.append(last) }; run.append(q) } else { if run.count > 2 { decks.append((run[0], q, min(w, 4.5), .paving)) }; run = []; last = q } } } }
        for q in plan["crossings"] as! [[String: Any]] where (q["what"] as! String).contains("bridge") || (q["what"] as! String).contains("stones") {
            let a = q["at"] as! [Double]; for dz in -4...4 { for dx in -2...2 { let c = cell(a[0] + Double(dx), a[1] + Double(dz)); if depth[c] > 0 { depth[c] = 0; flow[c] = 0; kind[c] = .paving } } } }
        for q in (plan["walls"] as! [String: [String: Any]]).values { let pts = (q["line"] as! [[Double]]).map { P2($0[0], $0[1]) }; along(pts, (q["thick"] as! Double) / 2 + 0.4) { c, _, _ in self.wall[c] = true } }
        for q in (plan["towers"] as! [String: [String: Any]]).values { let a = q["at"] as! [Double], r = (q["radius"] as! Double) + 0.4; along([P2(a[0], a[1]), P2(a[0], a[1])], r) { c, _, _ in self.wall[c] = true } }
        let ring = (plan["ring"] as! [[Double]]).map { P2($0[0], $0[1]) }
        for c in 0..<NN { let p = place(c); var odd = false; for (a, b) in zip(ring, ring.dropFirst() + [ring[0]]) where (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }; inside[c] = odd }
    }

    func height(_ x: Double, _ z: Double) -> Double {
        let u = min(1023.999, max(0, (x + 256) * 2)), v = min(1151.999, max(0, (z + 312) * 2)), i = Int(u), j = Int(v), a = u - Double(i), b = v - Double(j)
        let p = fine
        return (Double(p[j * 1025 + i]) * (1 - a) + Double(p[j * 1025 + i + 1]) * a) * (1 - b) + (Double(p[(j + 1) * 1025 + i]) * (1 - a) + Double(p[(j + 1) * 1025 + i + 1]) * a) * b
    }

    func sees(_ e: SIMD3<Double>, _ p: P2, _ tall: Double) -> Bool {
        let y = height(p.x, p.y) + tall, d = hyp(P2(e.x, e.z), p), n = Int(d / 0.75)
        if n < 2 { return true }
        for k in 1..<n { let t = Double(k) / Double(n), x = p.x + (e.x - p.x) * t, z = p.y + (e.z - p.y) * t; if height(x, z) > y + (e.y - y) * t { return false } }
        return true
    }
}

extension World {
    func tightest(_ path: [Int]) -> (Double, P2) {
        var narrow = 99.0, narrowAt = P2(0, 0)
        for k in stride(from: 1, to: max(2, path.count - 1), by: 2) where path.count > 2 {
            let a = place(path[max(0, k - 2)]), b = place(path[min(path.count - 1, k + 2)]), d = b - a, l = max(0.1, hyp(a, b)), s = P2(-d.y / l, d.x / l), o = place(path[k]); var room = 1.0
            if l > 9 { continue }
            for side in [1.0, -1.0] { for e in 1...12 { let p = o + s * (Double(e) * side), c = cell(p.x, p.y), g = grad(c), cross = abs(g.x * s.x + g.y * s.y); if wall[c] || depth[c] > 0.5 || kind[c] == .cliff || cross > 0.55 { break }; room += 1 } }
            if room < narrow { narrow = room; narrowAt = o }
        }
        return (narrow, narrowAt)
    }
    func torches(_ p: P2) -> Bool { guards.contains { hyp(P2($0.x, $0.z), p) < 110 && sees($0, p, 1.7) } }
    func dark(_ p: P2) -> Bool { let y = height(p.x, p.y); return guards.contains { hyp(P2($0.x, $0.z), p) < min(68, 34.5 + max(0, $0.y - y)) && sees($0, p, 1.7) } }
}

func built(_ name: String) -> Bool { ["passage", "stair", "ward_to", "head"].contains { name.contains($0) } }

func crawl(_ pts: [SIMD3<Double>], _ grounds: [Going.Ground], _ wide: [Double], _ body: Going.Body, wet: Float = 0, tall: [Double] = []) -> Double {
    var t = 0.0
    for k in 1..<pts.count {
        let a = pts[k - 1], b = pts[k], l = max(0.05, hyp(P2(a.x, a.z), P2(b.x, b.z))), dy = b.y - a.y
        if abs(dy) / l > 0.95 { t += abs(dy) / (dy > 0 ? 0.27 : 0.32) + l / 0.5; continue }
        let g = grounds[min(k - 1, grounds.count - 1)], v = Going.pace(.init(ground: g, rise: Float(dy / l), wet: wet, depth: g == .shallow ? 0.25 : 0, width: Float(min(wide[k], wide[k - 1])), height: tall.isEmpty ? 100 : Float(min(tall[k], tall[k - 1]))), body)
        t += v > 0 ? l / Double(v) : .infinity
    }
    return t
}

final class Net: @unchecked Sendable {
    let w: World, body: Going.Body, wet: Float, cost: UnsafeMutablePointer<Float>
    var links = [Int: [(Int, Float)]](), under = [Bool](repeating: false, count: NN)
    init(_ w: World, _ body: Going.Body, wet: Float = 0, closed: Bool = true) {
        self.w = w; self.body = body; self.wet = wet
        cost = .allocate(capacity: NN * 16)
        let chart = Going.Chart(body, wet: wet), room: Float = body.mover == .engine ? 3.5 : body.mover == .troll ? 3 : body.mover == .cart ? 2.4 : 2
        let long = steps.map { (Double($0.0 * $0.0 + $0.1 * $0.1)).squareRoot() }
        let slope = (0..<NN).map { w.grad($0) }
        func free(_ c: Int) -> Bool { !(w.wall[c] || (closed && w.inside[c])) }
        DispatchQueue.concurrentPerform(iterations: 4) { part in
            for c in stride(from: part, to: NN, by: 4) {
                let i = c % NX, j = c / NX
                for k in 0..<16 {
                    cost[c * 16 + k] = .infinity
                    let a = i + steps[k].0, b = j + steps[k].1
                    guard a >= 0, b >= 0, a < NX, b < NZ, free(c) else { continue }
                    let d = at(a, b); guard free(d) else { continue }
                    if k > 7 { let m = at(i + steps[k].0 / 2, j + steps[k].1 / 2), n = at(i + (steps[k].0 + steps[k].0.signum()) / 2, j + (steps[k].1 + steps[k].1.signum()) / 2); if !free(m) || !free(n) { continue } }
                    if body.mover == .man, !body.climber || body.armour >= 5 {
                        let piece = Float(long[k]) / Float(max(abs(steps[k].0), abs(steps[k].1)) * 2)
                        if w.face(i, j, steps[k].0, steps[k].1) > max(0.9, 1.75 * piece) { continue }
                    }
                    let l = long[k], rise = Float(Double(w.h[d] - w.h[c]) / l), mid = (slope[c] + slope[d]) * 0.5, lean = Float(abs(mid.x * Double(-steps[k].1) + mid.y * Double(steps[k].0)) / l), cross = w.bench[c] >= 0 && w.bench[d] >= 0 ? min(lean, (w.bench[c] + w.bench[d]) / 2) : lean
                    var t: Float = 0
                    for e in [c, d] {
                        let v = w.depth[e] > 0 ? Going.pace(.init(ground: w.kind[e], rise: rise, cross: cross, wet: wet, depth: w.depth[e], flow: w.flow[e], width: room), body) : chart.pace(w.kind[e], rise, cross, growth: w.growth[e])
                        if v <= 0 { t = .infinity; break }
                        t += Float(l) / 2 / v
                    }
                    cost[c * 16 + k] = t
                }
            }
        }
        if body.mover != .man || body.climber { narrow() }
        for q in w.decks where q.wide >= Double(room) {
            guard let c = snap(P2(q.a.x, q.a.z), 4), let d = snap(P2(q.b.x, q.b.z), 4), c != d else { continue }
            let l = hyp(P2(q.a.x, q.a.z), P2(q.b.x, q.b.z)), rise = Float((q.b.y - q.a.y) / l), go = Going.pace(.init(ground: q.floor, rise: rise, wet: wet, width: Float(q.wide)), body), back = Going.pace(.init(ground: q.floor, rise: -rise, wet: wet, width: Float(q.wide)), body)
            guard go > 0, back > 0 else { continue }
            links[c, default: []].append((d, Float(l) / go)); links[d, default: []].append((c, Float(l) / back)); under[c] = true; under[d] = true
        }
        if body.mover == .man { for line in w.plan["trods"] as? [[[Double]]] ?? [] {
            var from = 0
            while from + 1 < line.count {
                var to = from + 1, run = 0.0, sheer = 0.0
                while true { let p = line[to - 1], q = line[to], l = hyp(P2(p[0], p[2]), P2(q[0], q[2])); run += l; sheer = max(sheer, abs(q[1] - p[1]) / max(0.25, l)); if run >= 2 || to + 1 >= line.count { break }; to += 1 }
                let pts = line[from...to].map { SIMD3($0[0], $0[1], $0[2]) }, c = cell(pts[0].x, pts[0].z), d = cell(pts.last!.x, pts.last!.z); from = to
                guard c != d, free(c), free(d), sheer <= (body.armour < 5 ? 2.2 : 1.25) else { continue }
                let wet2 = w.depth[c] > w.depth[d] ? c : d, wade: Float = w.depth[wet2] < 0.3 ? 9 : Going.pace(.init(ground: w.kind[wet2], rise: 0, wet: wet, depth: w.depth[wet2], flow: w.flow[wet2]), body); guard wade > 0 else { continue }
                let g = pts.map { w.kind[cell($0.x, $0.z)] == .cliff ? Going.Ground.broken : w.kind[cell($0.x, $0.z)] }, wide = [Double](repeating: 0.7, count: pts.count), go = crawl(pts, g, wide, body, wet: wet), back = crawl(pts.reversed(), g.reversed(), wide, body, wet: wet)
                guard go.isFinite, back.isFinite else { continue }
                links[c, default: []].append((d, Float(go) + Float(run) / wade)); links[d, default: []].append((c, Float(back) + Float(run) / wade)); under[c] = true; under[d] = true
            }
        } }
        if body.mover == .man { for q in w.passages where q.wide.min()! >= 0.5 && q.tall.min()! >= 0.9 {
            let a = q.pts[0], b = q.pts.last!
            guard let c = snap(P2(a.x, a.z), 4), let d = snap(P2(b.x, b.z), 4), c != d, abs(Double(w.h[c]) - a.y) < 2, abs(Double(w.h[d]) - b.y) < 2 else { continue }
            var dark = body; dark.light = 0
            let floor: Going.Ground = built(q.name) ? .stairs : .slab, go = crawl(q.pts, [floor], q.wide, dark, wet: 0.4, tall: q.tall), back = crawl(q.pts.reversed(), [floor], q.wide.reversed(), dark, wet: 0.4, tall: q.tall.reversed())
            links[c, default: []].append((d, Float(go))); links[d, default: []].append((c, Float(back))); under[c] = true; under[d] = true
        } }
    }
    deinit { cost.deallocate() }

    func narrow() {
        let r = body.mover == .engine || body.mover == .troll ? 1 : 0
        guard r > 0 else { return }
        var bad = [Bool](repeating: false, count: NN)
        for c in 0..<NN { bad[c] = (0..<8).allSatisfy { cost[c * 16 + $0].isInfinite } }
        for c in 0..<NN { let i = c % NX, j = c / NX; guard i > 0, j > 0, i < NX - 1, j < NZ - 1 else { continue }
            if (0..<4).contains(where: { bad[at(i + steps[$0].0, j + steps[$0].1)] }) { for k in 0..<16 { cost[c * 16 + k] = .infinity } } }
    }

    func spread(_ from: [Int], back: Bool = false, mask: [Bool]? = nil, weight: [Float]? = nil) -> (t: [Float], via: [Int32]) {
        var t = [Float](repeating: .infinity, count: NN), via = [Int32](repeating: -1, count: NN), heap = [(Float, Int32)]()
        func push(_ v: (Float, Int32)) { heap.append(v); var i = heap.count - 1; while i > 0 { let p = (i - 1) / 2; if heap[p].0 <= heap[i].0 { break }; heap.swapAt(p, i); i = p } }
        func pop() -> (Float, Int32) { let top = heap[0], last = heap.removeLast(); if !heap.isEmpty { heap[0] = last; var i = 0; while true { let l = i * 2 + 1; if l >= heap.count { break }; let m = l + 1 < heap.count && heap[l + 1].0 < heap[l].0 ? l + 1 : l; if heap[i].0 <= heap[m].0 { break }; heap.swapAt(i, m); i = m } }; return top }
        for c in from { t[c] = 0; push((0, Int32(c))) }
        while !heap.isEmpty {
            let (d, c32) = pop(), c = Int(c32); if d > t[c] { continue }
            let i = c % NX, j = c / NX
            for k in 0..<16 {
                let a = i + steps[k].0, b = j + steps[k].1; guard a >= 0, b >= 0, a < NX, b < NZ else { continue }
                let e = at(a, b); if let mask, !mask[e] { continue }
                var v = back ? cost[e * 16 + (k ^ 1)] : cost[c * 16 + k]
                if v.isInfinite { continue }
                if let weight { v *= (weight[c] + weight[e]) * 0.5 }
                if d + v < t[e] { t[e] = d + v; via[e] = Int32(c); push((t[e], Int32(e))) }
            }
            if under[c] { for (e, go) in links[c] ?? [] {
                if let mask, !mask[e] { continue }
                let v = back ? (links[e]?.first { $0.0 == c }?.1 ?? go) : go
                if d + v < t[e] { t[e] = d + v; via[e] = Int32(c); push((t[e], Int32(e))) }
            } }
        }
        return (t, via)
    }

    func trail(_ via: [Int32], _ end: Int) -> [Int] { var p = [end]; while via[p.last!] >= 0 { p.append(Int(via[p.last!])) }; return p.reversed() }
    func seconds(_ path: [Int]) -> Double { zip(path, path.dropFirst()).reduce(0) { s, q in let dx = q.1 % NX - q.0 % NX, dz = q.1 / NX - q.0 / NX; guard let k = steps.firstIndex(where: { $0 == (dx, dz) }) else { return s + Double(links[q.0]?.first { $0.0 == q.1 }?.1 ?? 0) }; return s + Double(cost[q.0 * 16 + k]) } }
    func snap(_ p: P2, _ reach: Double = 4) -> Int? {
        var best: (Double, Int)?; let r = Int(reach)
        for dz in -r...r { for dx in -r...r { let q = p + P2(Double(dx), Double(dz)), c = cell(q.x, q.y); if (0..<8).contains(where: { cost[c * 16 + $0].isFinite }) { let d = hyp(p, place(c)); if d < best?.0 ?? 99 { best = (d, c) } } } }
        return best?.1
    }
}

func r1(_ v: Double) -> Double { v.isFinite ? (v * 10).rounded() / 10 : -1 }

@main struct Walk {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arg = CommandLine.arguments, folder = arg[1], form = arg[2], out = arg[3], w = World(folder, form), clock = Date()
        func say(_ s: String) { print(String(format: "%5.1f ", Date().timeIntervalSince(clock)) + s) }
        let ways = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: form + "/ways.json"))) as! [String: Any]
        let list = ways["ways"] as! [[String: Any]]
        say("world read, \(w.passages.count) passages")
        let bodies: [(String, Going.Body, Float)] = [
            ("man", .init(), 0), ("night", .init(light: 0.1), 0), ("storm", .init(light: 0.1), 0.9), ("scout", .init(pack: 4, armour: 0, drive: 1), 0), ("climber", .init(pack: 4, armour: 0, drive: 1, climber: true), 0),
            ("horse", .init(mover: .horse), 0), ("troll", .init(mover: .troll), 0), ("cart", .init(mover: .cart), 0), ("engine", .init(mover: .engine), 0), ("hauled", .init(mover: .engine, climb: 1.6), 0)]
        var nets = [String: Net]()
        for b in bodies { nets[b.0] = Net(w, b.1, wet: b.2) }
        say("nets built")
        let insideIds: Set<String> = ["west-ramp", "east-ramp", "west-walk", "east-walk", "keep-door", "keep-stair", "second-tower-walk", "secret-tunnel", "sally-tunnel", "trial-drift", "winter-hall", "dripping-stair", "rooks-well"]
        let users: [(String, String)] = [("man", "man"), ("night", "night"), ("storm", "storm"), ("scout", "scout"), ("horse", "horse"), ("troll", "troll"), ("cart", "cart"), ("engine", "engine"), ("hauled", "hauled"), ("climber", "climber")]
        var table = [[String: Any]?](repeating: nil, count: list.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: list.count) { n in
            let y = list[n], id = y["id"] as! String, full = (y["points"] as! [[Any]]).map { SIMD3(($0[0] as! NSNumber).doubleValue, ($0[2] as! NSNumber).doubleValue, ($0[1] as! NSNumber).doubleValue) }
            if insideIds.contains(id) {
                let g = (y["points"] as! [[Any]]).dropLast().map { q in Going.Ground.allCases.first { String(describing: $0) == q[3] as? String } ?? .slab }, clear = (y["clear"] as? [Any])?.map { $0 as? [NSNumber] }, wide = (0..<full.count).map { clear?[$0]?[0].doubleValue ?? (y["width"] as! NSNumber).doubleValue }, tall = (0..<full.count).map { clear?[$0]?[1].doubleValue ?? 9 }, buried = !(y["kind"] as! String == "inside")
                var row: [String: Any] = ["id": id, "drawn": true], up = 0.0, down = 0.0, len = 0.0
                for k in 1..<full.count { let dy = full[k].y - full[k - 1].y; len += (hyp(P2(full[k].x, full[k].z), P2(full[k - 1].x, full[k - 1].z)) * hyp(P2(full[k].x, full[k].z), P2(full[k - 1].x, full[k - 1].z)) + dy * dy).squareRoot(); if dy > 0 { up += dy } else { down -= dy } }
                for (label, body, wet) in [("man", Going.Body(light: buried ? 0.2 : 1), Float(0.2)), ("night", Going.Body(light: buried ? 0 : 0.1), 0.2), ("storm", Going.Body(light: buried ? 0 : 0.1), 0.9), ("scout", Going.Body(pack: 4, armour: 0, light: buried ? 0.2 : 1, drive: 1), 0.2)] {
                    row[label] = r1(crawl(full, g, wide, body, wet: wet, tall: tall)); row[label + "_back"] = r1(crawl(full.reversed(), g.reversed(), wide.reversed(), body, wet: wet, tall: tall.reversed())) }
                row["length"] = r1(len); row["climb"] = r1(up); row["fall"] = r1(down); row["narrow"] = wide.min()!; row["low"] = tall.min()!
                lock.lock(); table[n] = row; lock.unlock(); return
            }
            var open = [[P2]](), run = [P2]()
            for k in 1..<full.count { let a = P2(full[k - 1].x, full[k - 1].z), b = P2(full[k].x, full[k].z), m = max(1, Int(hyp(a, b) * 2)); for e in 0..<m { let p = a + (b - a) * (Double(e) / Double(m)), c = cell(p.x, p.y); if w.inside[c] || w.wall[c] { if run.count > 1 { open.append(run) }; run = [] } else { run.append(p) } } }
            if let l = full.last { let c = cell(l.x, l.z); if !w.inside[c], !w.wall[c] { run.append(P2(l.x, l.z)) } }; if run.count > 1 { open.append(run) }
            guard let pts = open.max(by: { $0.count < $1.count }) else { return }
            var mask = [Bool](repeating: false, count: NN), prog = [Double](repeating: 0, count: NN)
            let wide = max(7, (y["width"] as! NSNumber).doubleValue + 3)
            w.along(pts, wide) { c, d, s in mask[c] = true; prog[c] = max(prog[c], s) }
            var row: [String: Any] = ["id": id], best: [Int]?
            for (label, key) in users {
                let net = nets[key]!
                func pin(_ p: P2) -> Int? { if let c = nets["storm"]!.snap(p, 6), (0..<8).contains(where: { net.cost[c * 16 + $0].isFinite }) { return c }; return net.snap(p, 6) }
                guard let a = pin(pts[0]), let b = pin(pts.last!) else { row[label] = -1; continue }
                mask[a] = true; mask[b] = true
                let go = net.spread([a], mask: mask)
                if go.t[b].isFinite {
                    row[label] = r1(Double(go.t[b])); row[label + "_back"] = r1(Double(net.spread([b], mask: mask).t[a]))
                    if best == nil, label == "man" || label == "climber" { best = net.trail(go.via, b) }
                } else {
                    var far = a; for c in 0..<NN where mask[c] && go.t[c].isFinite && prog[c] > prog[far] { far = c }
                    let p = place(far); row[label] = -1; row[label + "_stuck"] = [p.x, p.y, r1(Double(w.h[far]))]
                }
            }
            if let path = best {
                var len = 0.0, up = 0.0, down = 0.0, steepest = 0.0, spot = P2(0, 0), share = [String: Double](), seen = 0, low = 0, crowd = 0, dim = 0, alone = 0, count = 0, by = [String: Int](), grades = [Double]()
                for q in zip(path, path.dropFirst()) { let l = hyp(place(q.0), place(q.1)), dy = Double(w.h[q.1] - w.h[q.0]); len += l; if dy > 0 { up += dy } else { down -= dy }; share[String(describing: w.kind[q.1]), default: 0] += l }
                for k in stride(from: 0, to: path.count, by: 1) { var m = k, l = 0.0; while m + 1 < path.count, l < 4 { l += hyp(place(path[m]), place(path[m + 1])); m += 1 }; if l >= 3 { let g = Double(w.h[path[m]] - w.h[path[k]]) / l; grades.append(g); if abs(g) > abs(steepest) { steepest = g; spot = place(path[k]) } } }
                var (narrow, narrowAt) = w.tightest(path)
                if let clear = y["clear"] as? [Any] { for (k, q) in clear.enumerated() { if let q = q as? [NSNumber], q[0].doubleValue < narrow { narrow = q[0].doubleValue; narrowAt = P2(full[k].x, full[k].z) } } }
                for k in stride(from: 0, to: path.count, by: 4) { let p = place(path[k]); count += 1; var any = false, crouch = false; for e in w.eyes where hyp(P2(e.1.x, e.1.z), p) < 260 { if w.sees(e.1, p, 1.7) { any = true; by[e.0, default: 0] += 1; if !crouch, w.sees(e.1, p, 1.0) { crouch = true } } }; if any { seen += 1 }; if crouch { low += 1 }
                    if w.torches(p) { crowd += 1; if w.dark(p) { dim += 1 }; if w.guards.contains(where: { hyp(P2($0.x, $0.z), p) < 45 && w.sees($0, p, 1.0) }) { alone += 1 } } }
                var loud: Float = -99; for q in zip(path, path.dropFirst()) { let l = hyp(place(q.0), place(q.1)); let s = Going.step(.init(ground: w.kind[q.1], rise: Float(Double(w.h[q.1] - w.h[q.0]) / l), depth: w.depth[q.1]), .init(light: 0.1)); if s.passable { loud = max(loud, s.noise) } }
                var tired: Float = 0, worst: Float = 0, slips: Float = 0, wetslips: Float = 0, harm: Float = 0, wetharm: Float = 0
                for q in zip(path, path.dropFirst()) { let l = Float(hyp(place(q.0), place(q.1))), rise = (w.h[q.1] - w.h[q.0]) / l
                    let s = Going.step(.init(ground: w.kind[q.1], rise: rise, depth: w.depth[q.1], flow: w.flow[q.1]), .init()); if s.passable { tired = max(0, tired + Going.tire(s.effort, l / s.speed)); worst = max(worst, tired); slips += s.slip * l }
                    let r = Going.step(.init(ground: w.kind[q.1], rise: rise, wet: 0.9, depth: w.depth[q.1], flow: w.flow[q.1]), .init(light: 0.1)); if r.passable { wetslips += r.slip * l; wetharm += r.slip * r.hurt * l }; if s.passable { harm += s.slip * s.hurt * l } }
                row["length"] = r1(len); row["climb"] = r1(up); row["fall"] = r1(down); row["steepest"] = r1(steepest * 100); row["steepest_at"] = [spot.x, spot.y]
                row["profile"] = stride(from: 0, to: 11, by: 1).map { r1(Double(w.h[path[min(path.count - 1, $0 * (path.count - 1) / 10)]])) }
                row["surface"] = share.mapValues { ($0 / max(1, len) * 100).rounded() }; row["seen"] = (Double(seen) / Double(max(1, count)) * 100).rounded(); row["seen_low"] = (Double(low) / Double(max(1, count)) * 100).rounded()
                row["seen_night"] = (Double(crowd) / Double(max(1, count)) * 100).rounded(); row["seen_dark"] = (Double(dim) / Double(max(1, count)) * 100).rounded(); row["seen_alone"] = (Double(alone) / Double(max(1, count)) * 100).rounded()
                row["seen_by"] = by.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \($0.value * 100 / max(1, count))" }
                row["narrow"] = narrow; row["narrow_at"] = [narrowAt.x, narrowAt.y]; row["loud"] = r1(Double(loud)); row["heard20"] = Double(Going.heard(loud, people: 20, ambient: 28)).rounded()
                row["tired"] = (Double(worst) * 100).rounded(); row["slips"] = (Double(slips) * 100).rounded() / 100; row["harm"] = (Double(harm) * 10000).rounded() / 100; row["harm_storm"] = (Double(wetharm) * 10000).rounded() / 100; row["slips_storm"] = (Double(wetslips) * 100).rounded() / 100; row["path"] = path.map { [place($0).x, place($0).y] }
            }
            lock.lock(); table[n] = row; lock.unlock()
        }
        say("ways walked")

        let spots: [(String, P2)] = [("Crown gate", P2(0, 6)), ("West gate", P2(-30, 7)), ("East gate", P2(30, 7)), ("Sheep tower corner", P2(-52, 2)), ("Shepherd's door", P2(-55.5, -30)), ("Watch hut", P2(-90, -30)), ("High pasture", P2(-78, -88)), ("Old tower corner", P2(-54, -108)), ("Pass gate", P2(8, -116)), ("Upper stream", P2(82, -92)), ("Water gate", P2(57, -38)), ("Ridge shelter", P2(-124, -116)), ("Crag Cairn", P2(126, -62)), ("Mill", P2(88, 24)), ("Bridge", P2(0, 124))]
        let starts: [(String, P2)] = [("camp", P2(0, 156)), ("pass", P2(-6, -290))]
        var routes = [[String: Any]](), named = [Bool](repeating: false, count: NN), hallsBy = [String]()
        for y in list { let pts = (y["points"] as! [[Any]]).map { P2(($0[0] as! NSNumber).doubleValue, ($0[1] as! NSNumber).doubleValue) }; w.along(pts, 9) { c, _, _ in named[c] = true } }
        let jobs = starts.flatMap { s in spots.map { (s, $0) } }
        DispatchQueue.concurrentPerform(iterations: jobs.count) { n in
            let (s, g) = jobs[n], net = nets["man"]!
            guard let a = net.snap(s.1, 8), let b = net.snap(g.1, 5) else { lock.lock(); routes.append(["from": s.0, "to": g.0, "none": true]); lock.unlock(); return }
            var weight = [Float](repeating: 1, count: NN), found = [[String: Any]]()
            for _ in 0..<5 {
                let go = net.spread([a], weight: weight); guard go.t[b].isFinite else { break }
                let path = net.trail(go.via, b), t = net.seconds(path)
                var seen = 0, count = 0, off = [[Double]](), run = 0
                for (k, c) in path.enumerated() { if k % 5 == 0 { count += 1; let p = place(c); if w.eyes.contains(where: { hyp(P2($0.1.x, $0.1.z), p) < 260 && w.sees($0.1, p, 1.7) }) { seen += 1 } }
                    if named[c] { if run > 25 { let p = place(path[k - run / 2]); off.append([p.x, p.y, Double(run)]) }; run = 0 } else { run += 1 } }
                found.append(["seconds": r1(t), "length": r1(zip(path, path.dropFirst()).reduce(0) { $0 + hyp(place($1.0), place($1.1)) }), "seen": (Double(seen) / Double(max(1, count)) * 100).rounded(), "unnamed": off, "line": stride(from: 0, to: path.count, by: max(1, path.count / 14)).map { [place(path[$0]).x, place(path[$0]).y] }])
                w.along(path.enumerated().filter { $0.offset % 6 == 0 }.map { place($0.element) }, 14) { c, _, _ in let p = place(c); if hyp(p, place(a)) > 20, hyp(p, place(b)) > 16 { weight[c] = max(weight[c], 1) + 0.35 } }
            }
            lock.lock(); routes.append(["from": s.0, "to": g.0, "ways": found]); lock.unlock()
        }
        say("routes done")

        var faults = [String]()
        for (label, key) in [("armoured man", "man"), ("scout", "scout")] {
            let net = nets[key]!, a = net.snap(P2(0, 156), 8)!, go = net.spread([a]).t, back = net.spread([a], back: true).t
            var tag = [Bool](repeating: false, count: NN)
            func groups(_ test: (Int) -> Bool, _ least: Int, _ word: String) {
                var sizes = [(Int, P2, Float, Float)]()
                for c in 0..<NN { tag[c] = test(c) }
                for c in 0..<NN where tag[c] { var stack = [c], n = 0, s = P2(0, 0), lo: Float = 999, hi: Float = -999; tag[c] = false
                    while let q = stack.popLast() { n += 1; s += place(q); lo = min(lo, w.h[q]); hi = max(hi, w.h[q]); let i = q % NX, j = q / NX; for k in 0..<8 { let u = i + steps[k].0, v = j + steps[k].1; if u >= 0, v >= 0, u < NX, v < NZ, tag[at(u, v)] { tag[at(u, v)] = false; stack.append(at(u, v)) } } }
                    if n >= least { sizes.append((n, s / Double(n), lo, hi)) } }
                for q in sizes.sorted(by: { $0.0 > $1.0 }).prefix(14) { faults.append(String(format: "%@, %@: %d m2 round (%.0f, %.0f), y %.1f to %.1f", word, label, q.0, q.1.x, q.1.y, q.2, q.3)) }
            }
            groups({ go[$0].isFinite && !back[$0].isFinite }, 4, "trap: in but not out")
            groups({ c in !go[c].isFinite && !w.inside[c] && !w.wall[c] && { let g = w.grad(c); return g.x * g.x + g.y * g.y < 0.2 }() }, 60, "level ground nobody reaches")
        }
        var via = [[String: Any]]()
        let net = nets["man"]!
        let pairs = starts.flatMap { s in spots.map { (s, $0) } }, out1 = starts.map { net.spread([net.snap($0.1, 8)!]) }, out2 = spots.map { g in net.snap(g.1, 5).map { net.spread([$0], back: true) } }
        var sight = [Int8](repeating: 0, count: NN * 2); for s in starts { hallsBy.append(s.0) }
        func cached(_ c: Int, _ dark: Bool) -> Bool { let k = c * 2 + (dark ? 1 : 0); lock.lock(); let v = sight[k]; lock.unlock(); if v != 0 { return v > 0 }; let r = dark ? w.dark(place(c)) : w.torches(place(c)); lock.lock(); sight[k] = r ? 1 : -1; lock.unlock(); return r }
        DispatchQueue.concurrentPerform(iterations: pairs.count) { n in
            let (s, g) = pairs[n], from = out1[n / spots.count]
            guard let to = out2[n % spots.count], let b = net.snap(g.1, 5) else { return }
            var rows = [[String: Any]]()
            for (m, y) in list.enumerated() {
                guard let row = table[m], let man = row["man"] as? Double, man > 0, let path = row["path"] as? [[Double]], let p = path.first, let q = path.last else { continue }
                let c = cell(p[0], p[1]), d = cell(q[0], q[1]), one = Double(from.t[c]) + man + Double(to.t[d]), two = Double(from.t[d]) + (row["man_back"] as? Double ?? .infinity) + Double(to.t[c]), t = min(one, two)
                guard t.isFinite, t < Double(from.t[b]) * 1.7 else { continue }
                let way = path.map { cell($0[0], $0[1]) }, first = one <= two ? c : d, last = one <= two ? d : c, trip = net.trail(from.via, first) + (one <= two ? way : way.reversed()) + net.trail(to.via, last).reversed()
                var lit = 0.0, dim = 0.0, whole = 0.0
                for k in stride(from: 0, to: trip.count - 1, by: 3) { let l = zip(trip[k..<min(trip.count - 1, k + 3)], trip[(k + 1)...min(trip.count - 1, k + 3)]).reduce(0.0) { $0 + min(3, hyp(place($1.0), place($1.1))) }; whole += l; if cached(trip[k], false) { lit += l; if cached(trip[k], true) { dim += l } } }
                rows.append(["way": y["id"]!, "seconds": r1(t), "seen": row["seen"]!, "night": row["seen_night"]!, "alone": row["seen_alone"]!, "narrow": row["narrow"]!, "heard": row["heard20"]!, "lit": r1(t * lit / max(1, whole)), "dim": r1(t * dim / max(1, whole)), "tight": min(w.tightest(trip).0, row["narrow"] as! Double)])
            }
            lock.lock(); via.append(["n": n, "from": s.0, "to": g.0, "direct": r1(Double(from.t[b])), "rows": rows.sorted { ($0["seconds"] as! Double) < ($1["seconds"] as! Double) }]); lock.unlock()
        }
        via.sort { ($0["n"] as! Int) < ($1["n"] as! Int) }
        var edges = [String](); let reach = out1[0].t
        for (word, line) in [("west", (0..<NZ).map { at(2, $0) }), ("east", (0..<NZ).map { at(NX - 3, $0) }), ("north", (0..<NX).map { at($0, 2) }), ("south", (0..<NX).map { at($0, NZ - 3) })] {
            var k = 0
            while k < line.count { guard reach[line[k]].isFinite else { k += 1; continue }; var e = k; while e + 1 < line.count, (e + 1...min(line.count - 1, e + 4)).contains(where: { reach[line[$0]].isFinite }) { e += 1 }
                if e - k >= 4 { let a = place(line[k]), b = place(line[e]); edges.append(String(format: "%@ edge: walkable from (%.0f, %.0f) to (%.0f, %.0f), y %.0f to %.0f", word, a.x, a.y, b.x, b.y, w.h[line[k]], w.h[line[e]])) }; k = e + 1 }
        }
        say("targets done")
        let tunnels: [[String: Any]] = w.passages.map { q in ["name": q.name, "from": [q.pts[0].x, q.pts[0].y, q.pts[0].z], "to": [q.pts.last!.x, q.pts.last!.y, q.pts.last!.z], "narrow": q.wide.min()!, "low": q.tall.min()!, "man": r1(crawl(q.pts, [built(q.name) ? .stairs : .slab], q.wide, .init(light: 0), wet: 0.4)), "linked": nets["man"]!.links.values.contains { $0.contains { e in hyp(place(e.0), P2(q.pts.last!.x, q.pts.last!.z)) < 6 } }] }
        try JSONSerialization.data(withJSONObject: ["tunnels": tunnels, "ways": table.compactMap { $0 }, "routes": routes, "targets": via, "faults": faults, "edges": edges], options: [.sortedKeys]).write(to: URL(fileURLWithPath: out))
        for f in faults + edges { print(f) }
        say("done")
    }
}
