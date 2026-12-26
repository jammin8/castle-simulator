import Foundation

enum FormSample {
    static func write(_ path: String, grid: Int = 2, detail: Int = 1, errors: [Float] = [0.05, 0.3, 1.2], finer: Bool = false, site: String? = nil) throws {
        let steps = [16 * detail, 8 * detail, 4 * detail], span: Float = 32
        var block = Data()
        func pad(_ n: Int) { while block.count % n != 0 { block.append(0) } }
        func put(_ v: Float) { withUnsafeBytes(of: v) { block.append(contentsOf: $0) } }
        let step: Float = 1.0 / 256
        func snap(_ p: SIMD3<Float>) -> SIMD3<Float> { (p / step).rounded(.toNearestOrAwayFromZero) }
        func place(_ p: SIMD3<Float>, _ o: SIMD3<Float>, _ last: UInt16, _ block: inout Data) {
            let q = snap(p) - o
            for v in [Int16(q.x), Int16(q.y), Int16(q.z)] { withUnsafeBytes(of: v) { block.append(contentsOf: $0) } }
            withUnsafeBytes(of: last) { block.append(contentsOf: $0) }
        }
        func put(_ v: UInt32) { withUnsafeBytes(of: v) { block.append(contentsOf: $0) } }
        func ground(_ x: Float, _ z: Float) -> Float { sin(x * 0.17) * 3 + cos(z * 0.23 + x * 0.05) * 2.5 + sin(x * 0.61 + z * 0.4) * 0.4 }
        struct Point { var p: SIMD3<Float>, n: SIMD3<Float>, kind: UInt8, piece: UInt16, goal: Int }
        func shape(_ tx: Int, _ tz: Int, _ level: Int) -> (points: [Point], faces: [(Int, [UInt32])]) {
            let n = steps[level], d = span / Float(n), ox = Float(tx) * span - span, oz = Float(tz) * span - span
            var points = [Point](), soil = [UInt32](), wall = [UInt32]()
            for j in 0...n {
                for i in 0...n {
                    let x = ox + Float(i) * d, z = oz + Float(j) * d
                    let lift = Float(level) * 0.21
                    let normal = SIMD3(ground(x - 0.1, z) - ground(x + 0.1, z), 0.2, ground(x, z - 0.1) - ground(x, z + 0.1))
                    points.append(Point(p: SIMD3(x, ground(x, z) + lift, z), n: normal / (normal * normal).sum().squareRoot(), kind: FormKind.turf.rawValue, piece: 0, goal: (j / 2) * (n / 2 + 1) + i / 2))
                }
            }
            let w = UInt32(n + 1)
            for j in 0..<UInt32(n) { for i in 0..<UInt32(n) { let k = j * w + i; soil += [k, k + w, k + w + 1, k, k + w + 1, k + 1] } }
            if tz == 1, tx < 2 {
                let ring = 16 >> level, along = 4 >> level, base = UInt32(points.count)
                for a in 0...along {
                    let x = (tx == 0 ? -10 : 0) + 10 * Float(a) / Float(along)
                    for r in 0..<ring {
                        let s = Float(r) / Float(ring) * 4, f = s - floor(s)
                        let c: [SIMD2<Float>] = [[6, 0], [10, 0], [10, 14], [6, 14]]
                        let q = c[Int(s)] + (c[(Int(s) + 1) % 4] - c[Int(s)]) * f
                        let swell = Float(level) * 0.13 * (f == 0 ? 1 : 0.5)
                        points.append(Point(p: SIMD3(x, q.y + swell, q.x), n: SIMD3(0, 1, 0), kind: FormKind.wallFace.rawValue, piece: 1, goal: (n / 2 + 1) * (n / 2 + 1) + (a / 2) * (ring / 2) + r / 2))
                    }
                }
                let m = UInt32(ring)
                for a in 0..<UInt32(along) { for r in 0..<m { let k = base + a * m + r, l = base + a * m + (r + 1) % m; wall += [k, k + m, l + m, k, l + m, l] } }
                let end = tx == 0 ? base : base + UInt32(along) * m
                for r in 1..<(m - 1) { wall += tx == 0 ? [end, end + r, end + r + 1] : [end, end + r + 1, end + r] }
            }
            return (points, wall.isEmpty ? [(0, soil)] : [(0, soil), (1, wall)])
        }
        var tiles = [[String: Any]](), parts = [Data(), Data(), Data(), Data()]
        for tz in 0..<grid {
            for tx in 0..<grid {
                let origin = SIMD3<Float>(Float(tx) * span - span / 2, 0, Float(tz) * span - span / 2) / step
                let shapes = (0..<3).map { shape(tx, tz, $0) }
                var levels: [Any] = finer && tiles.count % 2 == 1 ? [NSNull()] : []
                for k in (finer && tiles.count % 2 == 0 ? -1 : 0)..<3 {
                    let s = shapes[max(k, 0)], level = k + (finer ? 1 : 0), number = UInt16(tiles.count * (errors.count + (finer ? 1 : 0)) + level)
                    var entry: [String: Any] = ["level": level, "vertexCount": s.points.count, "vertices": parts[0].count, "attributes": parts[1].count, "indices": parts[3].count]
                    if k < 2 { entry["glide"] = parts[2].count }
                    for (i, v) in s.points.enumerated() {
                        place(v.p, origin, number, &parts[0])
                        for a in 0..<3 { parts[1].append(UInt8(bitPattern: Int8((v.n[a] * 127).rounded()))) }
                        parts[1].append(finer ? UInt8((i * 37 + tiles.count) & 255) : 0)
                        withUnsafeBytes(of: v.piece) { parts[1].append(contentsOf: $0) }
                        parts[1].append(contentsOf: [v.kind, 0])
                        let to = k < 0 || k == 2 ? v : shapes[k + 1].points[v.goal], n = to.n / (abs(to.n.x) + abs(to.n.y) + abs(to.n.z))
                        var u = n.x, w = n.z
                        if n.y < 0 { u = (1 - abs(n.z)) * (n.x < 0 ? -1 : 1); w = (1 - abs(n.x)) * (n.z < 0 ? -1 : 1) }
                        let a = UInt8(bitPattern: Int8((u * 127).rounded())), b = UInt8(bitPattern: Int8((w * 127).rounded()))
                        place(to.p, origin, UInt16(a) | UInt16(b) << 8, &parts[2])
                    }
                    var ranges = [[Int]](), at = 0
                    for (piece, face) in s.faces { ranges.append([piece, at, face.count]); at += face.count; for i in face { withUnsafeBytes(of: UInt16(i)) { parts[3].append(contentsOf: $0) } } }
                    entry["indexCount"] = at
                    entry["ranges"] = ranges
                    levels.append(entry)
                }
                let all = shapes.flatMap { $0.points.map { snap($0.p) * step } }, first = all[0]
                let low = all.reduce(first) { pointwiseMin($0, $1) }, high = all.reduce(first) { pointwiseMax($0, $1) }
                tiles.append(["min": [low.x, low.y, low.z], "max": [high.x, high.y, high.z], "origin": [Int(origin.x), Int(origin.y), Int(origin.z)], "levels": levels])
            }
        }
        let page = 16384
        var from = [Int]()
        for part in parts { pad(page); from.append(block.count); block.append(part) }
        pad(page)
        let blocks: [String: Any] = ["points": parts[0].count / 8, "corners": parts[3].count / 2, "vertices": from[0], "attributes": from[1], "glide": from[2], "indices": from[3], "end": block.count]
        for t in tiles.indices {
            tiles[t]["levels"] = (tiles[t]["levels"] as! [Any]).map { any -> Any in
                guard var level = any as? [String: Any] else { return any }
                for (name, start) in zip(["vertices", "attributes", "glide", "indices"], from) { if let old = level[name] as? Int { level[name] = old + start } }
                return level
            }
        }
        let columns = 129, heights = block.count
        for j in 0..<columns { for i in 0..<columns { put(ground(Float(i) * 0.5 - 32, Float(j) * 0.5 - 32)) } }
        let kinds = block.count
        for i in 0..<(columns * columns) { block.append(i % columns < 64 ? FormKind.soil.rawValue : FormKind.turf.rawValue) }
        let normals = block.count
        for _ in 0..<(columns * columns) { block.append(contentsOf: [0, 127, 0]) }
        let depth = block.count
        for i in 0..<(columns * columns) { block.append(UInt8(i % columns)) }
        pad(16)
        let farHeights = block.count
        for j in 0..<17 { for i in 0..<17 { put(ground(Float(i) * 8 - 64, Float(j) * 8 - 64)) } }
        let farKinds = block.count
        for _ in 0..<289 { block.append(0) }
        let farNormals = block.count
        for _ in 0..<289 { block.append(contentsOf: [0, 127, 0]) }
        let outer: [String: Any] = ["x0": -64, "z0": -64, "step": 8, "columns": 17, "rows": 17, "heights": farHeights, "kinds": farKinds, "normals": farNormals]
        pad(16)
        let points = block.count
        for y in [Float(4), 14] { for (x, z) in [(Float(-10), Float(6)), (10, 6), (10, 10), (-10, 10)] { put(x); put(y); put(z) } }
        let faces = block.count
        for b in [UInt32(0), 4] {
            for f in [[UInt32(0), 2, 1], [0, 3, 2]] {
                for i in f { put(b + i) }
                block.append(contentsOf: [FormKind.wallTop.rawValue, 1])
                withUnsafeBytes(of: UInt16(1)) { block.append(contentsOf: $0) }
            }
        }
        let starts = block.count
        for i in 0...80 { put(UInt32(i * 4)) }
        let list = block.count
        for _ in 0..<80 { for i in 0..<4 { put(UInt32(i)) } }
        let query: [String: Any] = ["x0": -10, "z0": 6, "cell": 1, "columns": 20, "rows": 4, "points": [8, points], "triangles": [4, faces], "starts": starts, "list": [320, list]]
        var index: [String: Any] = [
            "kinds": FormKind.names, "pieces": ["", "test wall"], "errors": (finer ? [0.002] : []) + errors, "blocks": blocks, "groups": [["step": step, "tiles": tiles]], "query": query, "outer": outer,
            "ground": ["x0": -32, "z0": -32, "step": 0.5, "columns": columns, "rows": columns, "heights": heights, "kinds": kinds, "normals": normals, "depth": depth],
        ]
        if let site { index["site"] = site }
        var text = try JSONSerialization.data(withJSONObject: index)
        while (12 + text.count) % page != 0 { text.append(32) }
        var file = Data(FormWorld.magic)
        withUnsafeBytes(of: UInt32(text.count).littleEndian) { file.append(contentsOf: $0) }
        file.append(text)
        while file.count % 16 != 0 { file.append(0) }
        file.append(block)
        try file.write(to: URL(fileURLWithPath: path))
    }
}
