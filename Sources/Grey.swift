import Foundation

struct GreyPlan: Decodable {
    struct Wall: Decodable { var thick: Double; var line: [[Double]]; var walk: [Double] }
    struct Gate: Decodable { var name: String; var wall: Int; var at: [Double]; var width: Double; var height: Double; var sill: Double }
    struct Tower: Decodable { var name: String; var at: [Double]; var radius: Double; var top: Double }
    struct House: Decodable { var name: String; var at: [Double]; var size: [Double]; var h: Double; var turn: Double; var level: Double }
    struct Road: Decodable { var name: String; var width: Double; var points: [[Double]] }
    var walls: [String: Wall]
    var gates: [String: Gate]
    var towers: [String: Tower]
    var buildings: [String: House]
    var roads: [Road]
}

struct GreyMesh {
    var points: [SIMD3<Float>] = []
    var faces: [UInt32] = []
    var kinds: [UInt8] = []

    init(_ path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        guard data.count > 12, data.prefix(4).elementsEqual("VMSH".utf8) else { throw GreyFault(path + " is not a VMSH file") }
        try data.withUnsafeBytes { raw in
            let n = Int(raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)), m = Int(raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self))
            let corners = 12 + n * 24, sorts = corners + m * 12
            guard raw.count >= sorts + m * 5 else { throw GreyFault(path + " is cut short") }
            points = [SIMD3<Float>](unsafeUninitializedCapacity: n) { out, count in
                for i in 0..<n {
                    let at = 12 + i * 24
                    out[i] = SIMD3(Float(raw.loadUnaligned(fromByteOffset: at, as: Double.self)), Float(raw.loadUnaligned(fromByteOffset: at + 8, as: Double.self)), Float(raw.loadUnaligned(fromByteOffset: at + 16, as: Double.self)))
                }
                count = n
            }
            faces.reserveCapacity(m * 3)
            kinds.reserveCapacity(m)
            for f in 0..<m where raw[sorts + f] != 255 {
                for k in 0..<3 { faces.append(raw.loadUnaligned(fromByteOffset: corners + f * 12 + k * 4, as: UInt32.self)) }
                kinds.append(raw[sorts + f])
            }
        }
        guard faces.allSatisfy({ Int($0) < points.count }) else { throw GreyFault(path + " names points it does not have") }
    }
}

struct GreyFault: Error, CustomStringConvertible {
    var description: String
    init(_ text: String) { description = text }
}

final class GreyFloors {
    static let x0 = -160.0, z0 = -180.0, step = 0.25
    static let columns = 1280, rows = 1160
    static let wallTop: UInt8 = 20

    private(set) var start: [Int32]
    private(set) var level: [Float]
    private(set) var up: [Bool]
    private(set) var steep: [Bool]
    private(set) var kind: [UInt8]
    private(set) var reached: [Bool]
    private(set) var main: [Int32]
    private(set) var land: [Float]
    private(set) var firm: [Bool]

    init(_ mesh: GreyMesh) {
        let w = GreyFloors.columns, h = GreyFloors.rows
        var count = [Int32](repeating: 0, count: w * h + 1)
        GreyFloors.cross(mesh) { cell, _, _, _, _ in count[cell + 1] += 1 }
        for i in 0..<w * h { count[i + 1] += count[i] }
        let total = Int(count[w * h])
        var y = [Float](repeating: 0, count: total), rise = [Bool](repeating: false, count: total), hard = rise
        var sort = [UInt8](repeating: 0, count: total), next = count
        GreyFloors.cross(mesh) { cell, height, isUp, isSteep, k in
            var at = Int(next[cell])
            let low = Int(count[cell])
            next[cell] += 1
            while at > low, y[at - 1] > height {
                (y[at], rise[at], hard[at], sort[at]) = (y[at - 1], rise[at - 1], hard[at - 1], sort[at - 1])
                at -= 1
            }
            (y[at], rise[at], hard[at], sort[at]) = (height, isUp, isSteep, k)
        }
        (start, level, up, steep, kind) = (count, y, rise, hard, sort)
        reached = [Bool](repeating: false, count: total)
        main = [Int32](repeating: -1, count: w * h)
        land = [Float](repeating: 0, count: w * h)
        firm = [Bool](repeating: false, count: w * h)
        walk()
    }

    private static func cross(_ mesh: GreyMesh, _ hit: (Int, Float, Bool, Bool, UInt8) -> Void) {
        let s = Float(step), ox = Float(x0) + s / 2 + 0.000_31, oz = Float(z0) + s / 2 + 0.000_47
        for f in 0..<mesh.kinds.count {
            let a = mesh.points[Int(mesh.faces[f * 3])], b = mesh.points[Int(mesh.faces[f * 3 + 1])], c = mesh.points[Int(mesh.faces[f * 3 + 2])]
            let left = (min(a.x, b.x, c.x) - ox) / s, right = (max(a.x, b.x, c.x) - ox) / s
            let back = (min(a.z, b.z, c.z) - oz) / s, front = (max(a.z, b.z, c.z) - oz) / s
            guard right >= 0, front >= 0, left <= Float(columns - 1), back <= Float(rows - 1) else { continue }
            let area = (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)
            guard abs(area) > 1e-7 else { continue }
            let c0 = max(0, Int(left.rounded(.up))), c1 = min(columns - 1, Int(right.rounded(.down)))
            let r0 = max(0, Int(back.rounded(.up))), r1 = min(rows - 1, Int(front.rounded(.down)))
            guard c0 <= c1, r0 <= r1 else { continue }
            let e = b - a, g = c - a
            let nx = e.y * g.z - e.z * g.y, nz = e.x * g.y - e.y * g.x
            let isUp = area > 0, isSteep = abs(area) < 0.6 * (nx * nx + area * area + nz * nz).squareRoot()
            for r in r0...r1 {
                let z = oz + Float(r) * s
                for q in c0...c1 {
                    let x = ox + Float(q) * s
                    let v = ((z - a.z) * g.x - (x - a.x) * g.z) / area
                    let u = ((b.z - a.z) * (x - a.x) - (b.x - a.x) * (z - a.z)) / area
                    let t = -u
                    let p = v, k = t
                    if p < 0 || k > 0 || p - k > 1 { continue }
                    hit(r * columns + q, a.y + e.y * p - g.y * k, isUp, isSteep, mesh.kinds[f])
                }
            }
        }
    }

    static func cell(_ x: Double, _ z: Double) -> Int {
        let c = min(columns - 1, max(0, Int((x - x0) / step))), r = min(rows - 1, max(0, Int((z - z0) / step)))
        return r * columns + c
    }

    static func spot(_ i: Int) -> Site.Spot { Site.Spot(x0 + (Double(i % columns) + 0.5) * step, z0 + (Double(i / columns) + 0.5) * step) }

    func ceiling(_ i: Int, _ cell: Int) -> Float { i + 1 < Int(start[cell + 1]) ? level[i + 1] : 1e6 }

    func stands(_ i: Int, _ cell: Int) -> Bool { up[i] && !steep[i] && ceiling(i, cell) - level[i] > 1.6 }

    private func walk() {
        let w = GreyFloors.columns, h = GreyFloors.rows
        func flood(_ seeds: [Int32], _ marks: inout [Bool], _ allowed: (Int) -> Bool, _ first: (Int, Int) -> Void) {
            var line = seeds.map { (Int32(GreyFloors.owner($0, start)), $0) }, head = 0
            for s in seeds { marks[Int(s)] = true }
            for (c, i) in line { first(Int(c), Int(i)) }
            while head < line.count {
                let (c, i) = (Int(line[head].0), Int(line[head].1))
                head += 1
                let x = c % w, z = c / w, y = level[i], top = ceiling(i, c)
                for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + dx, nz = z + dz
                    guard nx >= 0, nz >= 0, nx < w, nz < h else { continue }
                    let n = nz * w + nx
                    for j in Int(start[n])..<Int(start[n + 1]) where !marks[j] && abs(level[j] - y) < 0.42 && stands(j, n) && allowed(j) {
                        guard min(top, ceiling(j, n)) - max(y, level[j]) > 1.5 else { continue }
                        marks[j] = true
                        first(n, j)
                        line.append((Int32(n), Int32(j)))
                    }
                }
            }
        }
        var seeds: [Int32] = []
        let camp = GreyFloors.cell(0, 78)
        if let top = (Int(start[camp])..<Int(start[camp + 1])).last(where: { stands($0, camp) }) { seeds = [Int32(top)] }
        var low = [Bool](repeating: false, count: level.count)
        var ground = main, first = main, count: Int32 = 0, far = [Int32](repeating: 0, count: level.count)
        flood(seeds, &low, { self.kind[$0] != GreyFloors.wallTop }) { c, i in
            count += 1
            far[i] = count
            if first[c] < 0 { first[c] = Int32(i) }
            if ground[c] < 0 || (i < Int(ground[c]) && count - far[Int(first[c])] < 160_000) { ground[c] = Int32(i) }
        }
        var all = low
        let edge = low.indices.filter { low[$0] }.map(Int32.init)
        flood(edge, &all, { _ in true }) { _, _ in }
        main = ground
        reached = all
        settle()
    }

    private static func owner(_ i: Int32, _ start: [Int32]) -> Int {
        var lo = 0, hi = start.count - 2
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if start[mid] <= i { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    private func settle() {
        let w = GreyFloors.columns, h = GreyFloors.rows
        var line: [Int32] = [], known = [Bool](repeating: false, count: w * h), head = 0
        for c in 0..<w * h where main[c] >= 0 {
            land[c] = level[Int(main[c])]
            known[c] = true
            line.append(Int32(c))
        }
        for c in line.map(Int.init) {
            let x = c % w, z = c / w
            var ok = true
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, nz = z + dz
                guard nx >= 0, nz >= 0, nx < w, nz < h else { continue }
                let n = nz * w + nx
                if main[n] >= 0, land[c] - level[Int(main[n])] > 0.6 { ok = false }
            }
            firm[c] = ok
        }
        while head < line.count {
            let c = Int(line[head]), x = c % w, z = c / w
            head += 1
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, nz = z + dz
                guard nx >= 0, nz >= 0, nx < w, nz < h, !known[nz * w + nx] else { continue }
                known[nz * w + nx] = true
                land[nz * w + nx] = land[c]
                line.append(Int32(nz * w + nx))
            }
        }
    }

    func ground(_ x: Double, _ z: Double) -> Double {
        let w = GreyFloors.columns, h = GreyFloors.rows
        let u = min(Double(w) - 1.001, max(0, (x - GreyFloors.x0) / GreyFloors.step - 0.5)), v = min(Double(h) - 1.001, max(0, (z - GreyFloors.z0) / GreyFloors.step - 0.5))
        let c = Int(u), r = Int(v), fu = Float(u - Double(c)), fv = Float(v - Double(r)), k = r * w + c
        let a = land[k], b = land[k + 1], d = land[k + w], e = land[k + w + 1]
        if max(a, b, d, e) - min(a, b, d, e) > 0.6 { return Double(land[(fv < 0.5 ? r : r + 1) * w + (fu < 0.5 ? c : c + 1)]) }
        let near = a + (b - a) * fu, far = d + (e - d) * fu
        return Double(near + (far - near) * fv)
    }

    func stood(_ x: Double, _ y: Double, _ z: Double, within r: Double, reach: Double = 0.7) -> Bool {
        let n = Int((r / GreyFloors.step).rounded(.up))
        for dz in -n...n {
            for dx in -n...n where dx * dx + dz * dz <= n * n {
                let c = GreyFloors.cell(x + Double(dx) * GreyFloors.step, z + Double(dz) * GreyFloors.step)
                for i in Int(start[c])..<Int(start[c + 1]) where reached[i] && abs(Double(level[i]) - y) < reach { return true }
            }
        }
        return false
    }

    func column(_ x: Double, _ z: Double) -> String {
        let c = GreyFloors.cell(x, z)
        return (Int(start[c])..<Int(start[c + 1])).map { String(format: "%.1f", level[$0]) + (up[$0] ? steep[$0] ? "/" : reached[$0] ? "*" : "o" : "v") + "\(kind[$0])" }.joined(separator: " ")
    }

    func open(_ x: Double, _ z: Double) -> Bool {
        for dz in [-0.125, 0.125] { for dx in [-0.125, 0.125] where !firm[GreyFloors.cell(x + dx, z + dz)] { return false } }
        return true
    }

    func slope(_ x: Double, _ z: Double) -> Double {
        let a = ground(x + 0.75, z) - ground(x - 0.75, z), b = ground(x, z + 0.75) - ground(x, z - 0.75)
        return min(2, hypot(a, b) / 1.5)
    }

    func surface(_ x: Double, _ z: Double, near y: Double, reach: Double) -> Double? {
        let c = GreyFloors.cell(x, z)
        var best: Double?
        for i in Int(start[c])..<Int(start[c + 1]) where up[i] && !steep[i] {
            let v = Double(level[i])
            if abs(v - y) <= reach, abs(v - y) < abs((best ?? 1e9) - y) { best = v }
        }
        return best
    }

    func buried(_ x: Double, _ y: Double, _ z: Double) -> Double? {
        guard x > GreyFloors.x0, z > GreyFloors.z0, x < GreyFloors.x0 + Double(GreyFloors.columns) * GreyFloors.step, z < GreyFloors.z0 + Double(GreyFloors.rows) * GreyFloors.step else { return nil }
        let c = GreyFloors.cell(x, z)
        for i in Int(start[c])..<Int(start[c + 1]) where Double(level[i]) > y { return up[i] ? Double(level[i]) : nil }
        return nil
    }

    func hidden(_ from: SIMD3<Double>, _ to: SIMD3<Double>, stop: Double = 0.6) -> SIMD3<Double>? {
        let d = to - from, long = (d * d).sum().squareRoot()
        guard long > stop + 0.5 else { return nil }
        var s = 0.5
        while s < long - stop {
            let p = from + d * (s / long)
            if buried(p.x, p.y, p.z) != nil { return p }
            s += 0.3
        }
        return nil
    }
}

struct GreyStair {
    var wall: Int
    var name: String
    var line: [SIMD3<Double>]
}

final class GreyWorld {
    static let root = ProcessInfo.processInfo.environment["VESPER_ROOT"] ?? FileManager.default.currentDirectoryPath
    let folder: String
    let mesh: GreyMesh
    let plan: GreyPlan
    let floors: GreyFloors
    private(set) var stairs: [GreyStair] = []
    private(set) var strange: [GreyStair] = []
    private(set) var walks: [(back: Double, front: Double)] = []
    private(set) var climbs: [Crowd.Stair] = []
    private(set) var mounds: [(x: Double, z: Double, high: Double, wide: Double)] = []
    private var bend: [SIMD2<Float>] = []
    private var lines: [Line] = []

    private struct Line {
        var from: SIMD2<Double>, along: SIMD2<Double>, out: SIMD2<Double>, long: Double
        var points: [SIMD2<Double>], far: [Double], walk: [Double], pins: [(Double, Double)]

        func reach(_ s: Double) -> Double {
            for (a, b) in zip(pins, pins.dropFirst()) where s <= b.0 { return a.1 + (b.1 - a.1) * (s - a.0) / max(1e-9, b.0 - a.0) }
            return far.last!
        }

        func point(_ s: Double) -> SIMD2<Double> {
            let s = min(far.last!, max(0, s)), k = max(1, far.firstIndex { $0 >= s } ?? far.count - 1)
            return points[k - 1] + (points[k] - points[k - 1]) * ((s - far[k - 1]) / max(1e-9, far[k] - far[k - 1]))
        }

        func leg(_ s: Double) -> Int { min(walk.count - 1, max(0, (far.firstIndex { $0 >= s } ?? far.count - 1) - 1)) }

        func normal(_ s: Double) -> SIMD2<Double> {
            let d = point(s + 1.5) - point(s - 1.5), l = max(1e-9, (d * d).sum().squareRoot()), n = SIMD2(-d.y, d.x) / l
            return (n * out).sum() < 0 ? -n : n
        }
    }

    static func newest() -> String? {
        if let own = CommandLine.arguments.first(where: { $0.hasPrefix("--world=") }) { return String(own.dropFirst(8)) }
        let form = root + "/Build/Form"
        let rounds = ((try? FileManager.default.contentsOfDirectory(atPath: form)) ?? []).compactMap { $0.hasPrefix("round-") ? Int($0.dropFirst(6)) : nil }.sorted(by: >)
        return rounds.map { "\(form)/round-\($0)" }.first { f in ["world.vmsh", "plan.json"].allSatisfy { FileManager.default.fileExists(atPath: f + "/" + $0) } }
    }

    init(_ folder: String) throws {
        self.folder = folder
        mesh = try GreyMesh(folder + "/world.vmsh")
        plan = try JSONDecoder().decode(GreyPlan.self, from: Data(contentsOf: URL(fileURLWithPath: folder + "/plan.json")))
        floors = GreyFloors(mesh)
        for w in Site.walls {
            guard let p = plan.walls["\(w.id)"] else { throw GreyFault("the plan has no wall \(w.id)") }
            lines.append(GreyWorld.line(w, p, plan.gates))
        }
        bake()
        walks = Site.walls.map { measure($0) }
        findStairs()
    }

    private func measure(_ w: Site.Wall) -> (back: Double, front: Double) {
        let l = lines[w.id]
        var back: [Double] = [], front: [Double] = []
        for s in stride(from: 4.0, to: l.long - 4, by: 1) {
            let p = l.from + l.along * s, c = crest(w.id, p.x, p.y)
            guard floors.surface(c.at.x, c.at.y, near: c.walk, reach: 0.6) != nil else { continue }
            func reach(_ way: Double) -> Double {
                var d = 0.0
                while d < 4, let y = floors.surface(c.at.x + c.out.x * way * (d + 0.25), c.at.y + c.out.y * way * (d + 0.25), near: c.walk, reach: 3), abs(y - c.walk) < 0.5 { d += 0.25 }
                return d
            }
            back.append(reach(-1))
            front.append(reach(1))
        }
        guard back.count > 3 else { return (1, 1) }
        return (max(0.3, back.sorted()[back.count / 2]), max(0.3, front.sorted()[front.count / 2]))
    }

    func onWalk(_ wall: Int, _ x: Double, _ z: Double) -> (x: Double, z: Double) {
        let p = world(x, z), c = crest(wall, x, z), o = (p.x - c.at.x) * c.out.x + (p.z - c.at.y) * c.out.y, half = Site.walls[wall].thickness / 2
        let to = o > 0 ? min(1, o / half) * max(0, walks[wall].front - 0.3) : -min(1, -o / half) * max(0, walks[wall].back - 0.3)
        return (p.x + c.out.x * (to - o), p.z + c.out.y * (to - o))
    }

    private static func line(_ w: Site.Wall, _ p: GreyPlan.Wall, _ gates: [String: GreyPlan.Gate]) -> Line {
        let from = SIMD2(w.from.x, w.from.z), to = SIMD2(w.to.x, w.to.z), d = to - from, long = (d * d).sum().squareRoot(), n = Siege.outward(w.id)
        var points = p.line.map { SIMD2($0[0], $0[1]) }, walk = p.walk
        func gap(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }
        if gap(points[0], from) + gap(points.last!, to) > gap(points[0], to) + gap(points.last!, from) { points.reverse(); walk.reverse() }
        var far = [0.0]
        for (a, b) in zip(points, points.dropFirst()) { far.append(far.last! + gap(a, b)) }
        var pins = [(0.0, 0.0), (long, far.last!)]
        for g in Site.gates where Siege.gateWall[g.id] == w.id {
            guard let q = gates["\(g.id)"] else { continue }
            let at = SIMD2(q.at[0], q.at[1])
            var best = (gap: Double.infinity, s: 0.0)
            for k in 1..<points.count {
                let a = points[k - 1], e = points[k] - a, l = far[k] - far[k - 1], t = min(1, max(0, ((at - a) * e).sum() / max(1e-9, l * l))), m = gap(at, a + e * t)
                if m < best.gap { best = (m, far[k - 1] + l * t) }
            }
            pins.append((((SIMD2(g.at.x, g.at.z) - from) * d).sum() / long, best.s))
        }
        pins.sort { $0.0 < $1.0 }
        return Line(from: from, along: d / long, out: SIMD2(n.x, n.z), long: long, points: points, far: far, walk: walk, pins: pins)
    }

    private static let west = -160.0, north = -180.0, wide = 321, deep = 291

    private static func pull(_ d: Double) -> Double { let k = d * d + 0.04; return 1 / (k * k.squareRoot()) }

    private func bake() {
        bend = [SIMD2<Float>](repeating: .zero, count: GreyWorld.wide * GreyWorld.deep)
        var pins: [(at: SIMD2<Double>, move: SIMD2<Double>, room: Double)] = []
        for b in Site.buildings {
            guard let h = plan.buildings["\(b.id)"] else { continue }
            pins.append((SIMD2(b.at.x, b.at.z), SIMD2(h.at[0] - b.at.x, h.at[1] - b.at.z), max(b.width, b.depth) / 2))
        }
        for r in 0..<GreyWorld.deep {
            for c in 0..<GreyWorld.wide {
                let p = SIMD2(GreyWorld.west + Double(c), GreyWorld.north + Double(r))
                var sum = SIMD2<Double>.zero, all = 1 / 2744.0
                for l in lines {
                    let raw = ((p - l.from) * l.along).sum(), s = min(l.long, max(0, raw)), foot = l.from + l.along * s, off = p - foot
                    let d = (off * off).sum().squareRoot(), to = l.reach(s)
                    let goal = l.point(to) + off
                    let k = GreyWorld.pull(d)
                    sum += (goal - p) * k
                    all += k
                }
                for q in pins where q.move != .zero {
                    let off = p - q.at, d = max(0, (off * off).sum().squareRoot() - q.room), k = GreyWorld.pull(d)
                    sum += q.move * k
                    all += k
                }
                sum /= all
                bend[r * GreyWorld.wide + c] = SIMD2(Float(sum.x), Float(sum.y))
            }
        }
    }

    func world(_ x: Double, _ z: Double) -> (x: Double, z: Double) {
        let u = min(Double(GreyWorld.wide) - 1.001, max(0, x - GreyWorld.west)), v = min(Double(GreyWorld.deep) - 1.001, max(0, z - GreyWorld.north))
        let c = Int(u), r = Int(v), fu = Float(u - Double(c)), fv = Float(v - Double(r)), k = r * GreyWorld.wide + c
        let near = bend[k] + (bend[k + 1] - bend[k]) * fu, far = bend[k + GreyWorld.wide] + (bend[k + GreyWorld.wide + 1] - bend[k + GreyWorld.wide]) * fu, d = near + (far - near) * fv
        return (x + Double(d.x), z + Double(d.y))
    }

    func battle(_ x: Double, _ z: Double) -> (x: Double, z: Double) {
        var p = (x: x, z: z)
        for _ in 0..<12 {
            let q = world(p.x, p.z)
            p = (p.x + (x - q.x) * 0.8, p.z + (z - q.z) * 0.8)
        }
        return p
    }

    func ground(_ x: Double, _ z: Double) -> Double {
        var y = floors.ground(x, z)
        for m in mounds {
            let d = hypot(x - m.x, z - m.z) / m.wide
            if d < 1 { y += m.high * (1 - d * d) * (1 - d * d) }
        }
        return y
    }

    func under(_ x: Double, _ z: Double) -> Double {
        let p = world(x, z)
        return ground(p.x, p.z)
    }

    func open(_ x: Double, _ z: Double) -> Bool {
        let p = world(x, z)
        return floors.open(p.x, p.z)
    }

    func slope(_ x: Double, _ z: Double) -> Double {
        let p = world(x, z)
        return floors.slope(p.x, p.z)
    }

    func crest(_ wall: Int, _ x: Double, _ z: Double) -> (walk: Double, at: SIMD2<Double>, out: SIMD2<Double>) {
        let l = lines[wall], s = l.reach(min(l.long, max(0, ((SIMD2(x, z) - l.from) * l.along).sum())))
        return (l.walk[l.leg(s)], l.point(s), l.normal(s))
    }

    func deck(_ wall: Int, _ x: Double, _ z: Double) -> Double {
        let c = crest(wall, x, z), p = onWalk(wall, x, z)
        return floors.surface(p.x, p.z, near: c.walk, reach: 1.4) ?? floors.surface(c.at.x, c.at.y, near: c.walk, reach: 1.4) ?? c.walk
    }

    func heap(section: Int) {
        let s = Siege.sections[section], c = crest(s.wall, s.at.x, s.at.z)
        mounds.append((c.at.x, c.at.y, 2.2, 6.5))
    }

    func clearHeaps() { mounds = [] }

    private func findStairs() {
        let ways = (try? String(contentsOfFile: folder + "/world.ways", encoding: .utf8)) ?? ""
        let places = (try? String(contentsOfFile: folder + "/world.places", encoding: .utf8)) ?? ""
        var found: [GreyStair] = []
        for row in ways.split(separator: "\n") where row.hasPrefix("ward_to_wall_") {
            let q = row.split(separator: " ")
            guard let wall = Int(q[0].dropFirst(13).split(separator: "/")[0]) else { continue }
            let line = q.dropFirst(2).map { $0.split(separator: ",").compactMap { Double($0) } }.filter { $0.count >= 3 }.map { SIMD3($0[0], $0[1], $0[2]) }
            guard line.count > 1 else { continue }
            found.append(GreyStair(wall: wall, name: String(q[0]), line: line))
        }
        var doors: [String: SIMD3<Double>] = [:], exits: [(tower: String, wall: Int, at: SIMD3<Double>)] = []
        for row in places.split(separator: "\n") where row.hasPrefix("door ") {
            let q = row.split(separator: " ")
            guard q.count > 4, let x = Double(q[2]), let y = Double(q[3]), let z = Double(q[4]) else { continue }
            let name = String(q[1])
            if name.hasSuffix("_ground_door") { doors[String(name.dropLast(12))] = SIMD3(x, y, z) }
            if let r = name.range(of: "_to_wall_"), let wall = Int(name[r.upperBound...].split(separator: "/")[0]) { exits.append((String(name[..<r.lowerBound]), wall, SIMD3(x, y, z))) }
        }
        for e in exits { if let d = doors[e.tower] { found.append(GreyStair(wall: e.wall, name: e.tower + "_inside", line: [d, e.at])) } }
        let terrace = lines[Siege.terrace.id]
        for k in [0.12, 0.42, 0.58, 0.88] {
            let s = terrace.far.last! * k, at = terrace.point(s), n = terrace.normal(s), foot = at - n * 3.4, top = at - n * 2.3
            found.append(GreyStair(wall: Siege.terrace.id, name: "terrace_step", line: [SIMD3(foot.x, floors.ground(foot.x, foot.y), foot.y), SIMD3(top.x, floors.ground(top.x, top.y), top.y)]))
        }
        for s in found {
            let foot = battle(s.line[0].x, s.line[0].z)
            let high = s.line.map(\.y).max()!, end = s.line.dropFirst().first { $0.y > high - 0.3 } ?? s.line.last!, top = battle(end.x, end.z)
            let wide = hypot(top.x - foot.x, top.z - foot.z), low = s.line[0]
            guard Site.walls.indices.contains(s.wall), wide > 0.5, floors.stood(low.x, low.y, low.z, within: 1.5) else { strange.append(s); continue }
            stairs.append(s)
            climbs.append(Crowd.Stair(wall: s.wall, foot: Site.Spot(foot.x, foot.z), top: Site.Spot(top.x, top.z), lanes: s.name.hasSuffix("_inside") ? 1 : 2))
        }
    }

    func climber(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Double> {
        var best = (gap: 1.4, i: -1, t: 0.0)
        for (i, s) in climbs.enumerated() {
            let dx = s.top.x - s.foot.x, dz = s.top.z - s.foot.z, t = min(1, max(0, ((x - s.foot.x) * dx + (z - s.foot.z) * dz) / (dx * dx + dz * dz)))
            let gap = hypot(x - s.foot.x - dx * t, z - s.foot.z - dz * t)
            if gap < best.gap { best = (gap, i, t) }
        }
        if best.i >= 0 {
            let l = stairs[best.i].line, high = l.map(\.y).max()!, end = l.indices.dropFirst().first { l[$0].y > high - 0.3 } ?? l.count - 1
            let part = Array(l[0...max(1, end)])
            var left = zip(part, part.dropFirst()).reduce(0) { $0 + GreyWorld.span($1.0, $1.1) } * best.t
            for (a, b) in zip(part, part.dropFirst()) {
                let d = GreyWorld.span(a, b)
                if left <= d { return a + (b - a) * (left / max(1e-6, d)) }
                left -= d
            }
            return part.last!
        }
        var wall = 0, near = Double.infinity
        for w in Site.walls {
            let d = Site.distance(Site.Spot(x, z), w.from, w.to)
            if d < near { (near, wall) = (d, w.id) }
        }
        let low = Site.height(x, z), top = Stage.deck(wall, x, z), t = min(1, max(0, (y - low) / max(0.5, top - low)))
        let p = world(x, z), foot = ground(p.x, p.z), crown = deck(wall, x, z)
        return SIMD3(p.x, foot + (crown - foot) * t, p.z)
    }

    static func span(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

    func gate(_ id: Int) -> GreyPlan.Gate? { plan.gates["\(id)"] }

    func outward(gate id: Int) -> SIMD2<Double> {
        let g = Site.gates[id]
        return crest(Siege.gateWall[id], g.at.x, g.at.z).out
    }
}

struct GreyIssue {
    var weight: Double
    var subject: String
    var text: String
}

extension GreyWorld {
    func issues() -> [GreyIssue] {
        var out: [GreyIssue] = []
        func say(_ w: Double, _ s: String, _ t: String) { out.append(GreyIssue(weight: w, subject: s, text: t)) }
        func n(_ v: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", v) }
        for z in Site.zones {
            let p = world(z.at.x, z.at.z), y = floors.ground(p.x, p.z), gap = y - z.height
            var free = 0, all = 0, rough = 0
            for i in -20...20 { for j in -20...20 {
                let dx = Double(i) / 20 * z.radius * 0.7, dz = Double(j) / 20 * z.radius * 0.7
                guard hypot(dx, dz) < z.radius * 0.7 else { continue }
                all += 1
                if open(z.at.x + dx, z.at.z + dz) { free += 1 }
                if slope(z.at.x + dx, z.at.z + dz) > 0.12 { rough += 1 }
            } }
            if abs(gap) > 1 { say(abs(gap), "zone \(z.id)", "\(z.name) (\(n(z.at.x)), \(n(z.at.z))): battle height \(n(z.height)), world \(n(y)), off by \(n(gap)) m") }
            let share = Double(free) / Double(all)
            if share < 0.75 { say((1 - share) * 14, "zone \(z.id)", "\(z.name) (\(n(z.at.x)), \(n(z.at.z))): a man can stand on only \(Int(share * 100)) % of its ground") }
            if !open(z.at.x, z.at.z) { say(12, "zone \(z.id)", "\(z.name): its very middle (\(n(p.x)), \(n(p.z))) is not ground a man can reach") }
            if z.engines, Double(rough) / Double(all) > 0.5 { say(6, "zone \(z.id)", "\(z.name): engines may stand here, but \(rough * 100 / all) % of it is steeper than 12 %") }
        }
        for g in Site.gates {
            guard let q = gate(g.id) else { continue }
            let move = hypot(q.at[0] - g.at.x, q.at[1] - g.at.z), low = Site.height(g.at.x, g.at.z), o = outward(gate: g.id), side = SIMD2(-o.y, o.x)
            if move > 0.8 { say(move * 2, "gate \(g.id)", "\(g.name): battle at (\(n(g.at.x)), \(n(g.at.z))), world at (\(n(q.at[0])), \(n(q.at[1]))), \(n(move)) m apart") }
            if abs(q.width - g.width) > 0.4 { say(abs(q.width - g.width) * 3, "gate \(g.id)", "\(g.name) (\(n(q.at[0])), \(n(q.at[1]))): battle width \(n(g.width)), world \(n(q.width))") }
            if abs(q.sill - low) > 1 { say(abs(q.sill - low), "gate \(g.id)", "\(g.name) (\(n(q.at[0])), \(n(q.at[1]))): battle height \(n(low)), sill \(n(q.sill))") }
            var least = Double.infinity, where_ = 0.0
            for d in stride(from: -7.5, through: 7.5, by: 0.5) {
                let a = SIMD2(q.at[0] + o.x * d, q.at[1] + o.y * d), b = SIMD2(q.at[0] + o.x * (d + 0.5), q.at[1] + o.y * (d + 0.5)), low = floors.ground(a.x, a.y), high = floors.ground(b.x, b.y)
                if abs(high - low) > 1 { say(6 + abs(high - low), "gate \(g.id)", "\(g.name): the ground steps from \(n(low)) to \(n(high)) m, \(n(abs(d + 0.25))) m \(d < 0 ? "inside" : "outside") the door at (\(n(a.x)), \(n(a.y))); the battle walks straight across") }
            }
            for d in stride(from: -4.0, through: 4, by: 0.5) {
                var run = 0.0, best = 0.0
                for k in stride(from: -5.0, through: 5, by: 0.25) {
                    let x = q.at[0] + o.x * d + side.x * k, z = q.at[1] + o.y * d + side.y * k
                    if floors.open(x, z), abs(floors.ground(x, z) - q.sill) < 3 { run += 0.25; best = max(best, run) } else { run = 0 }
                }
                if best < least { (least, where_) = (best, d) }
            }
            if least > 0, least < min(q.width - 0.8, 1.2) { say(least < 0.5 ? 16 : 7, "gate \(g.id)", "\(g.name): the way through is only \(n(least)) m wide \(n(abs(where_))) m \(where_ < 0 ? "inside" : "outside") the gate, at (\(n(q.at[0] + o.x * where_)), \(n(q.at[1] + o.y * where_)))") }
        }
        for w in Site.walls {
            let l = lines[w.id]
            var most = (0.0, SIMD2<Double>.zero, SIMD2<Double>.zero), tall = (-1.0, SIMD2<Double>.zero), small = (99.0, SIMD2<Double>.zero), foot = 0, count = 0
            for s in stride(from: 3.0, to: l.long - 3, by: 1) {
                let p = l.from + l.along * s, at = l.point(l.reach(s)), d = ((at - p) * (at - p)).sum().squareRoot()
                if d > most.0 { most = (d, p, at) }
                let c = crest(w.id, p.x, p.y), out = c.at + c.out * (w.thickness / 2 + 2.6), y = floors.ground(out.x, out.y), high = c.walk - y
                count += 1
                if floors.open(out.x, out.y) { foot += 1 }
                if high > tall.0 { tall = (high, c.at) }
                if high < small.0 { small = (high, c.at) }
            }
            if most.0 > 1.5 { say(most.0 * 1.5, "wall \(w.id)", "\(w.side.rawValue) \(w.ring.rawValue) wall: battle line and world line lie \(n(most.0)) m apart, battle (\(n(most.1.x)), \(n(most.1.y))), world (\(n(most.2.x)), \(n(most.2.y)))") }
            if w.ring != .keep || abs(tall.0 - w.height) > 3 { say(max(tall.0 - w.height, w.height - small.0), "wall \(w.id)", "\(w.side.rawValue) \(w.ring.rawValue) wall: battle height \(n(w.height)), world walk stands \(n(small.0)) m over the ground outside at (\(n(small.1.x)), \(n(small.1.y))) and \(n(tall.0)) m at (\(n(tall.1.x)), \(n(tall.1.y)))") }
            let room = walks[w.id].back + walks[w.id].front
            if room < w.thickness - 0.6 { say((w.thickness - room) * 4, "wall \(w.id)", "\(w.side.rawValue) \(w.ring.rawValue) wall: men have \(n(w.thickness)) m of walk in the battle, \(n(room)) m between the parapets in the world") }
            let share = Double(foot) / Double(max(1, count))
            if w.scalable, share < 0.7 { say((1 - share) * 14, "wall \(w.id)", "\(w.side.rawValue) \(w.ring.rawValue) wall may be climbed by ladder, but only \(Int(share * 100)) % of its foot has ground to stand a ladder on") }
            let ways = climbs.filter { $0.wall == w.id }.count
            if ways == 0 { say(9, "wall \(w.id)", "\(w.side.rawValue) \(w.ring.rawValue) wall: the world has no way up to this walk that a man can use") }
        }
        for s in Siege.sections {
            let c = crest(s.wall, s.at.x, s.at.z)
            if let t = plan.towers.values.first(where: { hypot($0.at[0] - c.at.x, $0.at[1] - c.at.y) < $0.radius + 2.5 }) { say(11, "section \(s.id)", "breach point \(s.id) of the \(Site.walls[s.wall].side.rawValue) wall (\(n(c.at.x)), \(n(c.at.y))) is the \(t.name), not wall") }
            let out = c.at + c.out * 5.5
            if !floors.open(out.x, out.y) { say(7, "section \(s.id)", "breach point \(s.id) of the \(Site.walls[s.wall].side.rawValue) wall: no ground a man can reach in front of it, (\(n(out.x)), \(n(out.y)))") }
        }
        for path in Site.paths {
            let line = Siege.line(path), name = "\(Site.zones[path.from].name) to \(Site.zones[path.to].name)"
            var spans: [(from: SIMD2<Double>, to: SIMD2<Double>, long: Double)] = [], run: (SIMD2<Double>, Double)?, steepest = (0.0, SIMD2<Double>.zero), all = 0.0
            for (a, b) in zip(line, line.dropFirst()) {
                let d = hypot(b.x - a.x, b.z - a.z)
                all += d
                for k in 0..<max(1, Int(d * 2)) {
                    let t = Double(k) / Double(max(1, Int(d * 2))), p = world(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t), at = SIMD2(p.x, p.z)
                    if floors.open(p.x, p.z) {
                        if let r = run { spans.append((r.0, at, r.1)); run = nil }
                        let g = floors.slope(p.x, p.z)
                        if g > steepest.0 { steepest = (g, at) }
                    } else { run = (run?.0 ?? at, (run?.1 ?? 0) + 0.5) }
                }
            }
            let bad = spans.filter { $0.long > 1.5 }
            if let worst = bad.max(by: { $0.long < $1.long }) {
                let total = bad.reduce(0) { $0 + $1.long }
                say(4 + min(12, total * 0.4), "path \(path.from)-\(path.to)", "\(name): \(n(total)) of \(n(all)) m of the battle's line can't be walked, longest \(n(worst.long)) m from (\(n(worst.from.x)), \(n(worst.from.y))) to (\(n(worst.to.x)), \(n(worst.to.y)))")
            }
        }
        for (id, b) in Site.buildings.enumerated() {
            guard let h = plan.buildings["\(id)"] else { continue }
            let move = hypot(h.at[0] - b.at.x, h.at[1] - b.at.z), low = Site.height(b.at.x, b.at.z)
            if move > 1 { say(move, "building \(id)", "\(b.name): battle at (\(n(b.at.x)), \(n(b.at.z))), world at (\(n(h.at[0])), \(n(h.at[1])))") }
            if abs(h.level - low) > 1.5 { say(abs(h.level - low) * 0.6, "building \(id)", "\(b.name) (\(n(b.at.x)), \(n(b.at.z))): battle height \(n(low)), world \(n(h.level))") }
        }
        for s in strange { say(8, "stair", "\(s.name): its foot (\(n(s.line[0].x)), \(n(s.line[0].z))), y \(n(s.line[0].y)), can't be walked to from the camp or the wards") }
        out += patches()
        return out.sorted { $0.weight > $1.weight }
    }

    private func patches() -> [GreyIssue] {
        let w = Siege.Ground.columns, h = Siege.Ground.rows
        var bad = [Bool](repeating: false, count: w * h), seen = bad, out: [GreyIssue] = []
        for i in 0..<w * h where Siege.Ground.map.code[i] == 0 {
            let p = Siege.Ground.spot(i)
            var shut = 0
            for dx in [-1.0, 0, 1] { for dz in [-1.0, 0, 1] where !open(p.x + dx, p.z + dz) { shut += 1 } }
            bad[i] = shut >= 7
        }
        for i in 0..<w * h where bad[i] && !seen[i] {
            var line = [i], head = 0
            seen[i] = true
            while head < line.count {
                let c = line[head] % w, r = line[head] / w
                head += 1
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nc = c + dc, nr = r + dr
                    guard nc >= 0, nr >= 0, nc < w, nr < h, bad[nr * w + nc], !seen[nr * w + nc] else { continue }
                    seen[nr * w + nc] = true
                    line.append(nr * w + nc)
                }
            }
            let spots = line.map(Siege.Ground.spot), area = Double(line.count) * 9, x = spots.map(\.x).reduce(0, +) / Double(line.count), z = spots.map(\.z).reduce(0, +) / Double(line.count)
            let inside = Siege.ring(Site.Spot(x, z)) > 0
            guard area >= (inside ? 27 : 100) else { continue }
            let p = world(x, z), zone = Site.zones[Siege.zone(Site.Spot(x, z))].name
            out.append(GreyIssue(weight: min(10, area / (inside ? 25 : 120)), subject: "ground", text: "\(zone): the battle walks over \(Int(area)) m2 round (\(Int(p.x)), \(Int(p.z))) where the world has \(inside ? "a building, stair or drop" : "cliff, water or a building"), x \(Int(spots.map(\.x).min()!)) to \(Int(spots.map(\.x).max()!)), z \(Int(spots.map(\.z).min()!)) to \(Int(spots.map(\.z).max()!))"))
        }
        return out
    }
}

struct GreyPerson {
    var at = SIMD3<Float>.zero
    var heading: Float = 0
    var stride: Float = 0
    var phase: Float = 0
    var scale: Float = 1
    var girth: Float = 1
    var marks: UInt32 = 0
    var seed: UInt32 = 0
    var fell: Float = -1
    var speed: Float = 0
}

struct GreyCamera {
    var eye = SIMD3<Double>(0, 60, 120)
    var focus = SIMD3<Double>(0, 12, 0)
    var lens = 48.0
    var sway = SIMD3<Double>.zero
    var cut = 0
}

struct GreyArrow {
    var from: SIMD3<Double>
    var to: SIMD3<Double>
    var born: Double
    var flight: Double
    var attacker: Bool

    func at(_ t: Double) -> SIMD3<Double> {
        var p = from + (to - from) * t
        p.y += GreyWorld.span(from, to) * 0.16 * 4 * t * (1 - t)
        return p
    }
}

struct GreyLine {
    var time: Double
    var kind: String
    var text: String
    var at: SIMD2<Double>?
    var big: Bool
}

final class GreyNight {
    enum Seat: String { case watch, attack, defend }

    let world: GreyWorld
    let seat: Seat
    let seed: UInt64
    let siege: Siege
    let crowd: Crowd
    let sky: Weather
    let crew = Cameraman()
    private(set) var stage: Stage
    private(set) var people: [GreyPerson] = []
    private(set) var fallen: [GreyPerson] = []
    private(set) var arrows: [GreyArrow] = []
    private(set) var log: [GreyLine] = []
    private(set) var quiet: [(from: Double, to: Double)] = []
    private(set) var camera = GreyCamera()
    private(set) var blocked = 0.0
    private(set) var filmed = 0.0
    private(set) var bad: [String: (count: Int, at: SIMD2<Double>, why: String)] = [:]
    private(set) var audited = 0
    private(set) var misplaced = 0
    private(set) var fresh: [GreyLine] = []
    private(set) var broken: Set<Int> = []
    private(set) var cost = (siege: 0.0, sight: 0.0, crowd: 0.0, people: 0.0, camera: 0.0)
    private(set) var pose = CameraPose(x: 0, z: -10, rise: 12, angle: 0.3, pitch: 0.5, distance: 130)
    private var before: Stage
    private var after: Stage
    private var carried = 0.0
    private var wall = 0.0
    private var notes: [Cameraman.Note] = []
    private var loud = 0.0
    private var met = false
    private var counted = -60.0
    private var checked = -10.0
    private var body = 0
    private var hidden = 0.0
    private var hiddenAt = SIMD3<Double>.zero
    private var volleys = [0, 0]
    private var stones = [0, 0]

    init(world: GreyWorld, seed: UInt64, seat: Seat = .watch) {
        self.world = world
        self.seat = seat
        self.seed = seed
        var start = Siege.Start()
        start.attacker = seat != .defend
        start.seed = seed
        siege = Siege(start)
        siege.spectating = true
        sky = Weather(seed: seed, length: Stage.length(start.tuning))
        Sight.shared.reset()
        Sight.shared.on = true
        Sight.shared.prepare { world.under($0, $1) }
        crowd = Crowd(seed: seed, ground: { Site.height($0, $1) }, walkable: { world.open($0, $1) }, slope: { world.slope($0, $1) })
        crowd.stairs = world.climbs
        crew.waits = true
        crew.prepare { world.under($0, $1) }
        after = Stage()
        before = after
        stage = after
        after = look()
        before = after
        stage = after
        advance(0)
    }

    var done: Bool { siege.winner != nil }
    var clock: Double { stage.time }

    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    private func look() -> Stage {
        let s = Sight.shared.look(siege, sky: sky.state, open: seat == .watch) { world.under($0, $1) }
        return s
    }

    private func flat(_ s: Stage) -> Stage {
        var out = s
        for i in out.figures.indices {
            let f = out.figures[i], y = Site.height(f.x, f.z)
            out.figures[i].y = f.onWall.map { max(y, Stage.deck($0, f.x, f.z)) } ?? y
        }
        return out
    }

    private func raised(_ s: Stage) -> Stage {
        var out = s
        for i in out.figures.indices { if let w = out.figures[i].onWall { out.figures[i].y = world.deck(w, out.figures[i].x, out.figures[i].z) } }
        return out
    }

    func advance(_ dt: Double) {
        fresh = []
        var left = dt
        repeat {
            let part = min(left, 0.5334)
            left -= part
            stride(part)
        } while left > 1e-9
        place()
        audit()
    }

    private func stride(_ dt: Double) {
        let step = 6 / Siege.rate, a = GreyNight.now()
        carried += dt
        let steps = Int(carried / step + 1e-9)
        var spent = 0.0
        for k in 0..<steps {
            if siege.winner == nil { for _ in 0..<6 { siege.tick() } }
            sky.step(step)
            read(siege.drain())
            if k >= steps - 2 {
                let b = GreyNight.now()
                before = after
                after = look()
                spent += GreyNight.now() - b
            }
        }
        carried = max(0, carried - Double(steps) * step)
        let b = GreyNight.now()
        cost.siege += b - a - spent
        cost.sight += spent
        let now = Stage.between(before, after, carried / step)
        Sight.shared.advance(min(0.1, dt))
        crowd.eye = Crowd.Eye(x: camera.eye.x, y: camera.eye.y, z: camera.eye.z)
        crowd.update(stage: flat(now), dt: dt)
        hear(Sight.shared.veil(crowd.events), now.time)
        cost.crowd += GreyNight.now() - b
        stage = raised(Sight.shared.veil(now))
    }

    private func put(_ x: Float, _ y: Float, _ z: Float, _ flags: UInt16, _ company: Int) -> SIMD3<Float> {
        let bx = Double(x), bz = Double(z), y = Double(y)
        if flags & Crowd.Flags.climbing.rawValue != 0 { return SIMD3<Float>(world.climber(bx, y, bz)) }
        let p = world.world(bx, bz)
        if flags & Crowd.Flags.onWall.rawValue != 0 {
            let w = wallOf(company, bx, bz), p = world.onWalk(w, bx, bz)
            return SIMD3(Float(p.x), Float(world.deck(w, bx, bz) + max(-0.3, y - max(Site.height(bx, bz), Stage.deck(w, bx, bz)))), Float(p.z))
        }
        return SIMD3(Float(p.x), Float(world.ground(p.x, p.z) + max(-0.1, y - Site.height(bx, bz))), Float(p.z))
    }

    private func wallOf(_ company: Int, _ x: Double, _ z: Double) -> Int {
        if after.figures.indices.contains(company), let w = after.figures[company].onWall { return w }
        return Site.walls.min { Site.distance(Site.Spot(x, z), $0.from, $0.to) < Site.distance(Site.Spot(x, z), $1.from, $1.to) }!.id
    }

    private func turned(_ x: Float, _ z: Float, _ h: Float) -> Float {
        let x = Double(x), z = Double(z), dx = sin(Double(h)) * 0.6, dz = cos(Double(h)) * 0.6
        let a = world.world(x - dx, z - dz), b = world.world(x + dx, z + dz)
        return Float(atan2(b.x - a.x, b.z - a.z))
    }

    private func place() {
        let t = GreyNight.now()
        people.removeAll(keepingCapacity: true)
        for s in Sight.shared.veil(crowd.soldiers) where s.y > -400 && s.flags & 4 == 0 {
            var p = GreyPerson()
            p.at = put(s.x, s.y, s.z, s.flags, Int(s.company))
            p.heading = turned(s.x, s.z, s.heading)
            (p.stride, p.phase, p.scale, p.girth, p.seed, p.speed) = (s.stride, s.phase, s.scale, s.girth, s.seed, s.speed)
            p.marks = UInt32(s.action) | UInt32(s.kind) << 8 | UInt32(s.role) << 16 | UInt32(s.flags & 1) << 24 | (s.flags & 128 != 0 ? 1 << 25 : 0) | (s.flags & 16 != 0 ? 1 << 26 : 0)
            people.append(p)
        }
        arrows.removeAll { clock > $0.born + $0.flight + 6 }
        cost.people += GreyNight.now() - t
    }

    private func hear(_ events: UnsafeBufferPointer<Crowd.Event>, _ now: Double) {
        for e in events {
            if e.what == Crowd.What.fall.rawValue {
                var p = GreyPerson()
                p.at = put(e.x, e.y, e.z, e.flags & ~Crowd.Flags.climbing.rawValue, Int(e.company))
                p.heading = turned(e.x, e.z, e.heading)
                (p.scale, p.girth, p.seed) = (e.scale, e.girth, e.seed)
                p.marks = UInt32(e.kind) << 8 | UInt32(e.role) << 16 | UInt32(e.flags & 1) << 24
                p.fell = Float(now)
                if fallen.count < 5000 { fallen.append(p) } else { fallen[body % 5000] = p }
                body += 1
            }
            if e.what == Crowd.What.shot.rawValue, arrows.count < 1500 {
                let c = Int(e.company), from = SIMD3<Double>(put(e.x, e.y, e.z, e.flags, c))
                guard after.figures.indices.contains(c), let t = after.figures[c].target, after.figures.indices.contains(t) else { continue }
                let f = after.figures[t], x = f.x + Double(e.seed & 255) / 255 * 9 - 4.5, z = f.z + Double(e.seed >> 8 & 255) / 255 * 9 - 4.5, p = world.world(x, z)
                let to = SIMD3(p.x, f.onWall.map { world.deck($0, x, z) + 0.4 } ?? world.ground(p.x, p.z) + 0.1, p.z)
                arrows.append(GreyArrow(from: from, to: to, born: now, flight: max(0.3, GreyWorld.span(from, to) / 38), attacker: e.flags & 1 != 0))
            }
        }
    }

    private func side(_ attacker: Bool) -> String { attacker ? "attackers" : "defenders" }

    private func who(_ unit: Int) -> String {
        guard siege.units.indices.contains(unit) else { return "someone" }
        let u = siege.units[unit]
        return "\(u.attacker ? "attacking" : "defending") company \(unit) (\(["foot", "archers", u.attacker ? "engineers" : "keep guard"][min(2, u.kind)]))"
    }

    private func place(_ x: Double, _ z: Double) -> String { Site.zones[Siege.zone(Site.Spot(x, z))].name }

    private func add(_ time: Double, _ kind: String, _ text: String, _ x: Double? = nil, _ z: Double? = nil, big: Bool = false) {
        var at: SIMD2<Double>?
        if let x, let z { let p = world.world(x, z); at = SIMD2(p.x, p.z) }
        let line = GreyLine(time: time, kind: kind, text: text, at: at, big: big)
        log.append(line)
        fresh.append(line)
    }

    private func noise(_ time: Double) {
        if time - loud > 180 { quiet.append((loud, time)); add(time, "quiet", "\(Int(time - loud)) s with no blow, stone, break or fire before this, from \(GreyNight.watch(loud))") }
        loud = time
    }

    private func read(_ events: [Siege.Event]) {
        for e in Sight.shared.veil(events) {
            switch e.kind {
            case .impact where e.source == .shell: notes.append(Cameraman.Note(kind: "boulder", x: e.x, z: e.z, weight: 0.75))
            case .rockfall: notes.append(Cameraman.Note(kind: "boulder", x: e.x, z: e.z, weight: 0.9))
            case .captain: notes.append(Cameraman.Note(kind: "hero", x: e.x, z: e.z, weight: 0.8))
            default: break
            }
        }
        for e in events {
            let t = e.time
            switch e.kind {
            case .volley: if e.source == .arrows { volleys[e.side ? 0 : 1] += 1 } else { stones[e.side ? 0 : 1] += 1 }
            case .impact: if e.source == .shell { noise(t) }
            case .break:
                noise(t)
                let by = e.source.map { "\($0)" } ?? "unknown"
                if e.gate >= 0 { add(t, "gate", "\(Site.gates[e.gate].name) is broken by \(by)", e.x, e.z, big: true) }
                if e.section >= 0 { broken.insert(e.section); world.heap(section: e.section); add(t, "breach", "\(Site.walls[Siege.sections[e.section].wall].side.rawValue) \(Site.walls[Siege.sections[e.section].wall].ring.rawValue) wall falls at section \(e.section), by \(by)", e.x, e.z, big: true) }
            case .death: noise(t); add(t, "lost", "\(who(e.unit)) is destroyed by \(e.source.map { "\($0)" } ?? "unknown")\(e.target >= 0 ? ", " + who(e.target) : "") at \(place(e.x, e.z))", e.x, e.z)
            case .arrival: add(t, "arrive", "\(who(e.unit)) arrives", e.x, e.z)
            case .rout: noise(t); add(t, "rout", "\(who(e.unit)) breaks and runs at \(place(e.x, e.z)), \(Int(e.amount * 100)) % left", e.x, e.z)
            case .rally: add(t, "rally", "\(who(e.unit)) rallies at \(place(e.x, e.z))", e.x, e.z)
            case .line: add(t, "line", "the defenders give up line \(e.target) of 3", big: true)
            case .watch: add(t, "watch", "watch \(e.target + 1) begins")
            case .captain: noise(t); add(t, "captain", "captain \(e.unit) of the \(side(e.side)) falls at \(place(e.x, e.z))", e.x, e.z, big: true)
            case .verdict: add(t, "end", "the \(side(e.side)) win: \(siege.ending.map { "\($0)" } ?? "no reason given"); line \(e.target), keep \(Int(e.amount * 100)) % in attackers' hands", big: true)
            case .ladder: if e.amount > 0 { noise(t); add(t, "ladder", "\(who(e.unit)) raises ladder \(e.target)", e.x, e.z, big: !log.contains { $0.kind == "ladder" && $0.big }) } else { add(t, "ladder", "ladder \(e.target) is thrown down", e.x, e.z) }
            case .zone: add(t, "ground", "\(Site.zones[e.zone].name) passes to the \(side(e.side))", e.x, e.z, big: Site.zones[e.zone].inside)
            case .rockfall: noise(t); add(t, "rocks", "rockfall at \(Site.zones[e.zone].name)", e.x, e.z, big: true)
            case .engine: noise(t); add(t, "engine", "engine \(e.target) of the \(side(e.side)) is lost at \(place(e.x, e.z))", e.x, e.z, big: true)
            case .fire: noise(t); add(t, "fire", "\(Site.buildings[max(0, e.building)].name) is set alight", e.x, e.z, big: true)
            case .building: add(t, "house", e.unit >= 0 ? "\(who(e.unit)) takes \(Site.buildings[max(0, e.building)].name)" : "\(Site.buildings[max(0, e.building)].name) is ruined", e.x, e.z)
            case .notice: break
            }
        }
        let t = siege.clock
        for u in siege.units where u.hp > 0 {
            guard let k = u.target, siege.units.indices.contains(k) else { continue }
            let v = siege.units[k]
            if hypot(u.x - v.x, u.z - v.z) < 7, v.hp > 0 {
                noise(t)
                if !met { met = true; add(t, "contact", "first blows: \(who(u.id)) meets \(who(k)) at \(place(u.x, u.z))", u.x, u.z, big: true) }
                break
            }
        }
        if t - counted >= 60 { counted = t; tally(t) }
    }

    private func tally(_ t: Double) {
        func men(_ a: Bool) -> Int { zip(siege.units, siege.night.companies).filter { $0.0.attacker == a && $0.0.hp > 0 && !$0.1.gone && $0.1.absent <= t }.reduce(0) { $0 + Int($1.0.hp * Double(Siege.companySize)) } }
        let held = Site.zones.filter { $0.inside && siege.night.control[$0.id] > 0 }.map(\.name)
        let gates = Site.gates.filter { siege.night.gates[$0.id] < 1 }.map { "\($0.name) \(Int(max(0, siege.night.gates[$0.id]) * 100)) %" }
        add(t, "count", "\(men(true)) attackers and \(men(false)) defenders in the field; line \(siege.night.line); attackers hold \(held.isEmpty ? "nothing inside" : held.joined(separator: ", ")); \(gates.isEmpty ? "all gates whole" : gates.joined(separator: ", ")); arrows \(volleys[0])/\(volleys[1]) volleys, stones \(stones[0])/\(stones[1])\(siege.lull ? "; lull" : "")")
    }

    func finish() {
        let t = siege.clock
        if t - loud > 180 { quiet.append((loud, t)); add(t, "quiet", "\(Int(t - loud)) s with nothing at the end, from \(GreyNight.watch(loud))") }
        tally(t)
    }

    static func watch(_ t: Double) -> String { String(format: "%02d:%02d", Int(t) / 60, Int(t) % 60) }

    private func audit() {
        guard clock - checked >= 5 || clock < checked else { return }
        checked = clock
        for s in crowd.soldiers where s.y > -400 && s.flags & 20 == 0 {
            audited += 1
            let x = Double(s.x), z = Double(s.z), p = world.world(x, z)
            var why: String?
            if s.flags & 8 != 0 {
                let w = wallOf(Int(s.company), x, z), c = world.crest(w, x, z), p = world.onWalk(w, x, z)
                if world.floors.surface(p.x, p.z, near: c.walk, reach: 1.4) == nil { why = "on wall \(w) with no walk under the feet" }
            } else if !world.floors.open(p.x, p.z) {
                why = world.floors.main[GreyFloors.cell(p.x, p.z)] < 0 ? "in a wall, house, tree or cliff" : "on an edge"
            }
            guard let why, why != "on an edge" else { continue }
            misplaced += 1
            let key = "\(Int((p.x / 5).rounded())) \(Int((p.z / 5).rounded())) \(why)"
            bad[key, default: (0, SIMD2(p.x, p.z), why)].count += 1
        }
    }

    func film(_ dt: Double) {
        let t = GreyNight.now()
        wall += dt
        if let next = crew.film(stage, camera: pose, wall: wall, notes: notes) { pose = next }
        notes = []
        var c = through(pose)
        (c.lens, c.cut) = (crew.shot?.lens ?? 48, crew.shot?.cut ?? 0)
        if let s = crew.shot?.sway { c.sway = SIMD3(s.yaw, s.pitch, s.roll) }
        camera = c
        filmed += dt
        let long = GreyWorld.span(c.eye, c.focus)
        if let hit = world.floors.hidden(c.eye, c.focus, stop: 2.5), GreyWorld.span(hit, c.focus) > max(6, long * 0.15) {
            blocked += dt
            hidden += dt
            hiddenAt = hit
        } else {
            if hidden > 1.5 { add(clock, "camera", String(format: "the director's view was blocked for %.1f film seconds, by what stands at (%.0f, %.0f, %.0f); eye (%.0f, %.0f, %.0f)", hidden, hiddenAt.x, hiddenAt.y, hiddenAt.z, c.eye.x, c.eye.y, c.eye.z), nil, nil) }
            hidden = 0
        }
        cost.camera += GreyNight.now() - t
    }

    func through(_ pose: CameraPose) -> GreyCamera {
        let e = pose.eye, a = world.world(e.x, e.z), b = world.world(pose.x, pose.z)
        var c = GreyCamera(eye: SIMD3(a.x, e.y, a.z), focus: SIMD3(b.x, pose.rise, b.z))
        for _ in 0..<4 { if let over = world.floors.buried(c.eye.x, c.eye.y, c.eye.z) { c.eye.y = over + 0.5 } }
        c.eye.y = max(c.eye.y, world.ground(c.eye.x, c.eye.z) + 0.5)
        return c
    }

    func witness(_ at: SIMD2<Double>, far: Double = 24, up: Double = 9) -> GreyCamera {
        let y = world.ground(at.x, at.y) + 1.6, focus = SIMD3(at.x, y, at.y)
        var best = (score: -1e9, eye: focus + SIMD3(0, up, far))
        for k in 0..<16 {
            for rise in [up, up * 1.8, up * 2.8] {
                let a = Double(k) / 16 * 2 * Double.pi, x = at.x + sin(a) * far, z = at.y + cos(a) * far
                let eye = SIMD3(x, max(y + rise, world.ground(x, z) + 1.7), z)
                var score = -rise * 0.2 + cos(a) * 1.5
                if world.floors.buried(eye.x, eye.y, eye.z) != nil { score -= 60 }
                if let hit = world.floors.hidden(eye, focus, stop: 2) { score -= 10 + GreyWorld.span(hit, focus) }
                if score > best.score { best = (score, eye) }
            }
        }
        return GreyCamera(eye: best.eye, focus: focus)
    }

    func report() -> String {
        var out = "night of seed \(seed), seat \(seat.rawValue), world \((world.folder as NSString).lastPathComponent)\n"
        for l in log.sorted(by: { $0.time < $1.time }) { out += "\(GreyNight.watch(l.time))  \(l.kind.padding(toLength: 8, withPad: " ", startingAt: 0)) \(l.text)\(l.at.map { String(format: "  (%.0f, %.0f)", $0.x, $0.y) } ?? "")\n" }
        out += "\nquiet stretches over three minutes: \(quiet.isEmpty ? "none" : quiet.map { "\(GreyNight.watch($0.from)) to \(GreyNight.watch($0.to))" }.joined(separator: ", "))\n"
        out += String(format: "director: %.0f film seconds, view blocked %.0f %% of them\n", filmed, 100 * blocked / max(1e-9, filmed))
        out += String(format: "feet: %d of %d looks at a soldier (%.1f %%) found him where the world has no ground for him\n", misplaced, audited, 100 * Double(misplaced) / Double(max(1, audited)))
        for b in bad.values.sorted(by: { $0.count > $1.count }).prefix(25) { out += String(format: "  %6d  at (%.0f, %.0f)  %@\n", b.count, b.at.x, b.at.y, b.why as NSString) }
        if let fault = crowd.fault ?? crowd.badGround { out += "crowd fault: \(fault)\n" }
        out += String(format: "seconds spent: siege %.1f, sight %.1f, crowd %.1f, placing %.1f, director %.1f\n", cost.siege, cost.sight, cost.crowd, cost.people, cost.camera)
        return out
    }
}
