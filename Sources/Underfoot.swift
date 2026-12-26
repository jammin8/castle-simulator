import Foundation

final class Underfoot: @unchecked Sendable {
    static let grounds: [Going.Ground] = [.cliff, .slab, .broken, .boulders, .coarseScree, .fineScree, .gravel, .soil, .turf, .brush, .forest, .mud, .bog, .road, .shallow, .deep, .snow, .slab, .cliff, .cliff, .paving, .paving, .stairs, .slab, .timber, .paving, .boulders, .paving, .rubble, .slab, .slab]

    let west: Float, north: Float, step: Float, columns: Int, rows: Int
    private(set) var height: [Float]
    private(set) var ground: [Going.Ground]
    private(set) var depth: [Float]
    private(set) var flow: [Float]
    private(set) var growth: [Float]
    private(set) var trod: [Float]
    var wet: Float = 0
    var passages: [Passage] = []

    init(west: Float = -256, north: Float = -312, step: Float = 1, columns: Int = 513, rows: Int = 577, height at: (Float, Float) -> Float, kind: (Float, Float) -> UInt8) {
        (self.west, self.north, self.step, self.columns, self.rows) = (west, north, step, columns, rows)
        let n = columns * rows
        height = [Float](repeating: 0, count: n)
        ground = [Going.Ground](repeating: .turf, count: n)
        depth = [Float](repeating: 0, count: n)
        flow = depth
        growth = depth
        trod = depth
        for i in 0..<n { height[i] = at(west + Float(i % columns) * step, north + Float(i / columns) * step) }
        for i in 0..<n {
            let x = west + Float(i % columns) * step, z = north + Float(i / columns) * step, k = Int(kind(x, z))
            if k < Underfoot.grounds.count { ground[i] = Underfoot.grounds[k]; continue }
            let g = slope(x, z), steep = (g.x * g.x + g.y * g.y).squareRoot()
            ground[i] = steep > 1.25 ? .cliff : steep > 0.8 ? .broken : steep > 0.62 ? .brush : .turf
        }
    }

    convenience init?(folder: URL, mark: UInt64? = nil) {
        guard let (h, k) = Underfoot.files(folder), mark.map({ Underfoot.fault(folder, mark: $0) == nil }) ?? true else { return nil }
        let heights = h.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, kinds = [UInt8](k)
        func spot(_ x: Float, _ z: Float) -> Int { min(1152, max(0, Int(((z + 312) * 2).rounded()))) * 1025 + min(1024, max(0, Int(((x + 256) * 2).rounded()))) }
        self.init(height: { heights[spot($0, $1)] }, kind: { kinds[spot($0, $1)] })
    }

    private static func files(_ folder: URL) -> (height: Data, kind: Data)? {
        guard let h = drawn(folder) ?? (try? Data(contentsOf: folder.appendingPathComponent("inner.f32"))), let k = try? Data(contentsOf: folder.appendingPathComponent("inner-kind.u8")), h.count == 1025 * 1153 * 4, k.count == 1025 * 1153 else { return nil }
        return (h, k)
    }

    private static func drawn(_ folder: URL) -> Data? {
        guard let top = try? Data(contentsOf: folder.appendingPathComponent("top.f32"), options: .alwaysMapped) else { return nil }
        guard top.count == 2049 * 2305 * 4 else { return Data() }
        var out = Data(count: 1025 * 1153 * 4)
        out.withUnsafeMutableBytes { to in top.withUnsafeBytes { from in
            for r in 0..<1153 { for c in 0..<1025 { to.storeBytes(of: from.loadUnaligned(fromByteOffset: (r * 2 * 2049 + c * 2) * 4, as: UInt32.self), toByteOffset: (r * 1025 + c) * 4, as: UInt32.self) } }
        } }
        return out
    }

    private static func seal(_ mark: UInt64, _ files: (height: Data, kind: Data)) -> [String] {
        var sum: UInt64 = 0xcbf2_9ce4_8422_2325
        for file in [files.height, files.kind] { file.withUnsafeBytes { raw in
            for i in 0..<raw.count / 8 { sum = (sum ^ UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self))) &* 0x100_0000_01b3; sum ^= sum >> 29 }
            for i in raw.count / 8 * 8..<raw.count { sum = (sum ^ UInt64(raw[i])) &* 0x100_0000_01b3 }
        } }
        return [String(mark, radix: 16), String(sum, radix: 16)]
    }

    static func stamp(_ folder: URL, mark: UInt64) -> Bool {
        guard let files = files(folder) else { return false }
        return (try? Data(seal(mark, files).joined(separator: " ").utf8).write(to: folder.appendingPathComponent("underfoot.mark"), options: .atomic)) != nil
    }

    static func fault(_ folder: URL, mark: UInt64) -> String? {
        guard let files = files(folder) else { return "the ground files are missing or have the wrong size" }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("underfoot.mark")) else { return "the ground carries no mark of a plan" }
        let found = String(decoding: data, as: UTF8.self).split(separator: " ").map(String.init), want = seal(mark, files)
        guard found.count == 2 else { return "the mark of the ground cannot be read" }
        if found[0] != want[0] { return "the ground was made for another plan" }
        return found[1] == want[1] ? nil : "the ground was changed after it was marked"
    }

    func cell(_ x: Float, _ z: Float) -> Int {
        min(rows - 1, max(0, Int(((z - north) / step).rounded()))) * columns + min(columns - 1, max(0, Int(((x - west) / step).rounded())))
    }

    func level(_ x: Float, _ z: Float) -> Float {
        let fx = min(Float(columns) - 1.001, max(0, (x - west) / step)), fz = min(Float(rows) - 1.001, max(0, (z - north) / step)), c = Int(fx), r = Int(fz), u = fx - Float(c), v = fz - Float(r), i = r * columns + c
        return (height[i] * (1 - u) + height[i + 1] * u) * (1 - v) + (height[i + columns] * (1 - u) + height[i + columns + 1] * u) * v
    }

    func slope(_ x: Float, _ z: Float) -> SIMD2<Float> {
        SIMD2(level(x + step, z) - level(x - step, z), level(x, z + step) - level(x, z - step)) / (2 * step)
    }

    func place(_ x: Float, _ z: Float, toward: SIMD2<Float>, width: Float = 1000) -> Going.Place {
        let i = cell(x, z), g = slope(x, z), l = (toward.x * toward.x + toward.y * toward.y).squareRoot(), d = l > 0.0001 ? toward / l : SIMD2(0, 0)
        let rise = g.x * d.x + g.y * d.y, cross = l > 0.0001 ? abs(g.x * d.y - g.y * d.x) : (g.x * g.x + g.y * g.y).squareRoot()
        return Going.Place(ground: ground[i], rise: rise, cross: cross, wet: wet, depth: depth[i], flow: flow[i], growth: growth[i], width: width)
    }

    func going(_ x: Float, _ z: Float, toward: SIMD2<Float>, _ body: Going.Body, width: Float = 1000) -> Going.Step {
        Going.step(place(x, z, toward: toward, width: width), body)
    }

    func share(_ x: Float, _ z: Float, toward: SIMD2<Float>, _ chart: Going.Chart) -> Float {
        let p = place(x, z, toward: toward)
        return (p.depth > 0 ? Going.pace(p, chart.body) : chart.pace(p.ground, p.rise, p.cross, growth: p.growth)) / chart.own
    }

    func share(from a: SIMD2<Float>, to b: SIMD2<Float>, _ chart: Going.Chart) -> Float {
        let d = b - a, l = (d.x * d.x + d.y * d.y).squareRoot(), n = max(1, Int((l / step).rounded(.up)))
        var time: Float = 0
        for k in 0..<n {
            let p = a + d * ((Float(k) + 0.5) / Float(n)), v = share(p.x, p.y, toward: d, chart)
            guard v > 0 else { return 0 }
            time += 1 / v
        }
        return Float(n) / time
    }

    struct Stance: Sendable {
        var rise: Float = 0
        var cross: Float = 0
        var roof: Float = 9
        var hands: UInt8 = 0
        var back: Float = 0
        var downhill = SIMD2<Float>(0, 0)
    }

    func downhill(_ x: Float, _ z: Float) -> SIMD2<Float> {
        let g = slope(x, z), l = (g.x * g.x + g.y * g.y).squareRoot()
        return l > 0.01 ? -g / l : SIMD2(0, 0)
    }

    func roof(_ x: Float, _ y: Float, _ z: Float, toward: SIMD2<Float> = SIMD2(0, 0), ahead: Float = 1) -> Float {
        for q in passages {
            let n = q.near(SIMD3(x, y, z))
            guard n.away < 1.6 else { continue }
            let next = q.near(SIMD3(x + toward.x * 0.2, y, z + toward.y * 0.2)).along
            return q.low(n.along, ahead: next < n.along ? -ahead : ahead)
        }
        return 9
    }

    func stance(_ x: Float, _ z: Float, toward: SIMD2<Float>, _ body: Going.Body, roof: Float = 9, ahead: Float = 1) -> Stance {
        let l = (toward.x * toward.x + toward.y * toward.y).squareRoot(), d = l > 0.0001 ? toward / l : SIMD2(0, 0), g = slope(x, z), here = going(x, z, toward: toward, body)
        var s = Stance(rise: g.x * d.x + g.y * d.y, cross: g.x * d.y - g.y * d.x, roof: roof, hands: here.hands, back: here.back, downhill: downhill(x, z))
        if l > 0.0001, ahead > 0 { for k in 1...2 { s.hands = max(s.hands, going(x + d.x * ahead * Float(k) / 2, z + d.y * ahead * Float(k) / 2, toward: toward, body).hands) } }
        return s
    }

    struct Passage: Sendable {
        let points: [SIMD3<Float>], along: [Float], width: [Float], roof: [Float], ground: [Going.Ground]
        var length: Float { along.last ?? 0 }

        init?(points: [SIMD3<Float>], width: [Float], roof: [Float], ground: [Going.Ground]) {
            guard points.count > 1, width.count == points.count, roof.count == points.count, ground.count == points.count else { return nil }
            var total: Float = 0, along: [Float] = [0]
            for (a, b) in zip(points, points.dropFirst()) { let d = b - a; total += max(0.01, (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()); along.append(total) }
            (self.points, self.along, self.width, self.roof, self.ground) = (points, along, width, roof, ground)
        }

        static func all(_ file: URL) -> [String: Passage] {
            guard let data = try? Data(contentsOf: file), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let ways = root["ways"] as? [[String: Any]] else { return [:] }
            var out: [String: Passage] = [:]
            for way in ways {
                guard let id = way["id"] as? String, let raw = way["points"] as? [[Any]], let clear = way["clear"] as? [Any], let wide = (way["width"] as? NSNumber)?.floatValue else { continue }
                let points = raw.compactMap { q -> SIMD3<Float>? in
                    guard q.count > 2, let x = q[0] as? NSNumber, let z = q[1] as? NSNumber, let y = q[2] as? NSNumber else { return nil }
                    return SIMD3(x.floatValue, y.floatValue, z.floatValue)
                }
                let room = clear.map { ($0 as? [NSNumber])?.map(\.floatValue) }, ground = raw.map { q in Going.Ground.allCases.first { q.count > 3 && String(describing: $0) == q[3] as? String } ?? .slab }
                if let p = Passage(points: points, width: room.map { $0?.first ?? wide }, roof: room.map { $0?.last ?? 9 }, ground: ground) { out[id] = p }
            }
            return out
        }

        private func part(_ s: Float) -> Int { max(0, (along.firstIndex { $0 > s } ?? points.count - 1) - 1) }

        func spot(_ s: Float) -> SIMD3<Float> {
            let k = part(s), t = min(1, max(0, (s - along[k]) / (along[k + 1] - along[k])))
            return points[k] + (points[k + 1] - points[k]) * t
        }

        func place(_ s: Float, back: Bool = false, wet: Float = 0.3) -> Going.Place {
            let k = part(s), d = points[k + 1] - points[k], flat = max(0.05, (d.x * d.x + d.z * d.z).squareRoot())
            return Going.Place(ground: ground[k], rise: (back ? -1 : 1) * d.y / flat, wet: wet, depth: ground[k] == .shallow ? 0.25 : 0, width: width[k], height: roof[k])
        }

        func near(_ p: SIMD3<Float>) -> (along: Float, away: Float) {
            var best: (along: Float, away: Float) = (0, .infinity)
            for k in 1..<points.count {
                let a = points[k - 1], d = points[k] - a, q = p - a, l = max(0.0001, d.x * d.x + d.y * d.y + d.z * d.z), t = min(1, max(0, (q.x * d.x + q.y * d.y + q.z * d.z) / l)), o = q - d * t, away = (o.x * o.x + o.y * o.y + o.z * o.z).squareRoot()
                if away < best.away { best = (along[k - 1] + (along[k] - along[k - 1]) * t, away) }
            }
            return best
        }

        func low(_ s: Float, ahead: Float = 1) -> Float { roof[part(min(s, s + ahead))...part(max(s, s + ahead))].min() ?? 9 }
    }

    func set(_ x: Float, _ z: Float, radius: Float, _ change: (inout Going.Ground, inout Float, inout Float, inout Float) -> Void) {
        let r = Int((radius / step).rounded(.up)), c = Int(((x - west) / step).rounded()), l = Int(((z - north) / step).rounded())
        for j in max(0, l - r)...max(0, min(rows - 1, l + r)) { for i in max(0, c - r)...max(0, min(columns - 1, c + r)) {
            let ox = west + Float(i) * step - x, oz = north + Float(j) * step - z, k = j * columns + i
            if j < rows, i < columns, ox * ox + oz * oz <= max(step * step / 2, radius * radius) { change(&ground[k], &height[k], &depth[k], &growth[k]) }
        } }
    }

    func water(_ x: Float, _ z: Float, radius: Float, deep: Float, flow speed: Float) {
        set(x, z, radius: radius) { g, _, d, _ in d = max(d, deep); if deep > 0 { g = d > 0.5 ? .deep : .shallow } }
        flow[cell(x, z)] = speed
    }

    func tread(_ x: Float, _ z: Float, passes: Float) {
        let i = cell(x, z)
        trod[i] += passes
        switch ground[i] {
        case .turf where wet > 0.3 && trod[i] > 150, .soil where wet > 0.3 && trod[i] > 150: ground[i] = .mud
        case .turf where trod[i] > 400: ground[i] = .soil
        case .brush where trod[i] > 60: growth[i] = max(0, growth[i] - passes / 200)
        default: break
        }
    }
}
