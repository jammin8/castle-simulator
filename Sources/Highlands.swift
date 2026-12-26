import SceneKit
import simd

private typealias CragVector = SIMD3<Float>

private struct CragVertex {
    var position: CragVector
    var normal: CragVector
    var color: SIMD4<Float>
}

private struct CragMesh {
    var vertices: [CragVertex] = []
    var indices: [UInt32] = []

    mutating func append(_ other: CragMesh) {
        let start = UInt32(vertices.count)
        vertices += other.vertices
        indices += other.indices.map { $0 + start }
    }

    mutating func strip(_ columns: Int, _ rows: [[CragVector]], _ color: CragVector) {
        let start = UInt32(vertices.count)
        var normals = [CragVector](repeating: .zero, count: columns * rows.count)
        let points = rows.flatMap { $0 }
        for j in 0..<(rows.count - 1) {
            for i in 0..<(columns - 1) {
                let a = j * columns + i
                for t in [[a, a + 1, a + columns], [a + 1, a + columns + 1, a + columns]] {
                    let n = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                    let flip = n.y < 0
                    for k in t { normals[k] += flip ? -n : n }
                    indices += (flip ? [t[0], t[2], t[1]] : t).map { start + UInt32($0) }
                }
            }
        }
        for i in points.indices {
            let n = simd_length(normals[i]) > 1e-7 ? simd_normalize(normals[i]) : CragVector(0, 1, 0)
            vertices.append(CragVertex(position: points[i], normal: n, color: SIMD4(color, 1)))
        }
    }

    func node(_ label: String, _ material: SCNMaterial, shadows: Bool) -> SCNNode {
        let data = vertices.withUnsafeBytes { Data($0) }
        func source(_ kind: SCNGeometrySource.Semantic, _ width: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: kind, vectorCount: vertices.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: offset, dataStride: MemoryLayout<CragVertex>.stride)
        }
        let mesh = SCNGeometry(sources: [source(.vertex, 3, 0), source(.normal, 3, 16), source(.color, 4, 32), source(.texcoord, 2, 0)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        mesh.materials = [material]
        let result = SCNNode(geometry: mesh)
        result.name = label
        result.castsShadow = shadows
        return result
    }
}

private struct CragRandom {
    var seed: UInt64
    mutating func value() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40) / 16777216
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * value() }
}

private func cragClamp(_ x: Float) -> Float { max(0, min(1, x)) }

private func cragHash(_ a: Int, _ b: Int) -> Float {
    var v = UInt32(truncatingIfNeeded: a &* 198491317 &+ b &* 6542989)
    v = (v ^ (v >> 16)) &* 0x7feb352d
    v = (v ^ (v >> 15)) &* 0x846ca68b
    return Float((v ^ (v >> 16)) >> 8) / 16777216
}

private func cragNoise(_ x: Float, _ z: Float) -> Float {
    let i = Int(floor(x)), j = Int(floor(z))
    let u = x - Float(i), v = z - Float(j)
    let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
    let a = cragHash(i, j) * (1 - s) + cragHash(i + 1, j) * s
    let b = cragHash(i, j + 1) * (1 - s) + cragHash(i + 1, j + 1) * s
    return a + (b - a) * t
}

private func cragNoise(_ p: CragVector) -> Float {
    let k = Int(floor(p.y))
    let f = p.y - Float(k)
    let t = f * f * (3 - 2 * f)
    func layer(_ n: Int) -> Float {
        cragNoise(p.x + cragHash(n, 71) * 900, p.z + cragHash(n, 137) * 900)
    }
    return layer(k) * (1 - t) + layer(k + 1) * t
}

private func cragMargin(_ x: Float, _ z: Float) -> Float {
    max(abs(x) - 47, -45 - z, z - 76)
}

private struct CragBuffer<T>: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<T>
}

private func cragParallel<T>(_ count: Int, _ blank: T, _ body: @escaping (Int) -> T) -> [T] {
    var result = [T](repeating: blank, count: count)
    result.withUnsafeMutableBufferPointer { buffer in
        let cells = CragBuffer(pointer: buffer.baseAddress!)
        DispatchQueue.concurrentPerform(iterations: count) { cells.pointer[$0] = body($0) }
    }
    return result
}

private struct CragGround: @unchecked Sendable {
    let xs: [Float]
    let zs: [Float]
    let heights: [Float]

    init() {
        let columns = AlpineGrid.columns, rows = AlpineGrid.rows
        xs = columns
        zs = rows
        heights = cragParallel(rows.count, [Float]()) { j in columns.map { alpineGround($0, rows[j]) } }.flatMap { $0 }
    }

    func height(_ x: Float, _ z: Float) -> Float {
        let (i, u) = AlpineGrid.locate(x, xs)
        let (j, v) = AlpineGrid.locate(z, zs)
        let k = j * xs.count + i
        let a = heights[k], b = heights[k + 1], c = heights[k + xs.count], d = heights[k + xs.count + 1]
        return v > u ? a + (d - c) * u + (c - a) * v : a + (b - a) * u + (d - b) * v
    }

    func slope(_ x: Float, _ z: Float, _ r: Float = 2) -> SIMD2<Float> {
        SIMD2(height(x + r, z) - height(x - r, z), height(x, z + r) - height(x, z - r)) / (2 * r)
    }

    func wooded(_ x: Float, _ z: Float) -> Bool {
        alpineCanopy(x, z, height(x, z), simd_length(slope(x, z, 1))) > 0.25
    }
}

private struct CragBlock {
    var center: CragVector
    var half: CragVector
    var cosine: Float
    var sine: Float
    var shear: SIMD2<Float>
    var bed: Float
}

private struct CragSite {
    var x: Float
    var z: Float
    var size: Float
    var down: SIMD2<Float>
}

private let bedding = CragVector(0.133, 0.987, -0.084)

private func buildCrag(_ site: CragSite, _ ground: CragGround, _ seed: Int) -> CragMesh {
    var rng = CragRandom(seed: UInt64(seed * 7919 + 13))
    let along = SIMD2(-site.down.y, site.down.x)
    let size = site.size
    let face = atan2(along.y, along.x)
    var blocks: [CragBlock] = []
    let count = 9 + Int(size * 0.35)
    for k in 0..<count {
        let t = (Float(k) + rng.range(0.2, 0.8)) / Float(count) * 2 - 1
        let back = rng.range(-0.30, 0.30) * size * (1 - 0.5 * abs(t))
        let p = SIMD2(site.x, site.z) + along * t * size * 0.88 + site.down * back
        let h = ground.height(p.x, p.y)
        let limit = 0.80 * min(9, cragMargin(p.x, p.y) * 0.82)
        let crest = (1 - 0.62 * t * t) * (0.46 + 0.54 * rng.value())
        let top = min(limit, size * 0.72 * crest)
        let width = size * rng.range(0.12, 0.24), thickness = size * rng.range(0.13, 0.26)
        let yaw = face + rng.range(-0.34, 0.34)
        let reach = hypot(width, thickness) + 1.6
        var foot = h
        for step in 0..<12 {
            let a = Float(step) * .pi / 6
            foot = min(foot, ground.height(p.x + cos(a) * reach, p.y + sin(a) * reach), ground.height(p.x + cos(a) * reach * 0.5, p.y + sin(a) * reach * 0.5))
        }
        let half = CragVector(width, (h + top - foot + 3) / 2, thickness)
        blocks.append(CragBlock(center: CragVector(p.x, h + top - half.y, p.y), half: half, cosine: cos(yaw), sine: sin(yaw), shear: SIMD2(rng.range(-0.13, 0.13), rng.range(-0.05, 0.20)), bed: rng.range(-0.5, 0.5)))
    }
    let cell: Float = size > 10 ? 0.53 : 0.43
    var low = CragVector(repeating: .infinity), high = CragVector(repeating: -.infinity)
    for b in blocks {
        let r = simd_length(SIMD2(b.half.x, b.half.z)) + 1.3
        low = simd_min(low, CragVector(b.center.x - r, b.center.y - b.half.y, b.center.z - r))
        high = simd_max(high, CragVector(b.center.x + r, b.center.y + b.half.y + 1.4, b.center.z + r))
    }
    let nx = Int((high.x - low.x) / cell) + 2, ny = Int((high.y - low.y) / cell) + 2, nz = Int((high.z - low.z) / cell) + 2
    var field = [Float](repeating: 4, count: nx * ny * nz)
    let offset = Float(seed) * 17.3
    for k in 0..<nz {
        for i in 0..<nx {
            let x = low.x + Float(i) * cell, z = low.z + Float(k) * cell
            let margin = cragMargin(x, z)
            let floorHeight = ground.height(x, z)
            let cap = floorHeight + 0.86 * min(9, max(0, margin) * 0.82)
            for j in 0..<ny {
                let p = CragVector(x, low.y + Float(j) * cell, z)
                if p.y < floorHeight - 2.2 { field[(k * ny + j) * nx + i] = -1; continue }
                var best: Float = 9
                for b in blocks {
                    var q = p - b.center
                    let rise = q.y - b.half.y + 4
                    let lx = q.x * b.cosine + q.z * b.sine + b.shear.x * rise
                    let lz = -q.x * b.sine + q.z * b.cosine + b.shear.y * rise
                    q.x = lx
                    q.z = lz
                    let tilt = q.y + lx * 0.10 + lz * 0.12
                    let e = simd_abs(CragVector(lx, tilt, lz)) - b.half
                    let outside = simd_length(simd_max(e, .zero)) + min(0, max(e.x, e.y, e.z))
                    if outside > best + 0.6 { continue }
                    let layer = (simd_dot(p, bedding) + b.bed) / 0.92
                    let index = floor(layer), part = layer - index
                    let step = (cragHash(Int(index), seed * 31 + Int(b.bed * 40)) - 0.5) * 0.78
                    let seam = 0.24 * max(0, 1 - min(part, 1 - part) * 7)
                    let shift = cragHash(Int(index) >> 1, seed + 5) * 1.7
                    let joint = abs((lx + shift) / 1.75 - ((lx + shift) / 1.75).rounded())
                    let crack = 0.34 * max(0, 1 - joint * 9)
                    best = min(best, outside + step + max(seam, crack))
                }
                if best < 1.6 {
                    best += (cragNoise(p * 0.42 + offset) - 0.5) * 0.62 + (cragNoise(p * 1.25 + offset) - 0.5) * 0.40
                }
                field[(k * ny + j) * nx + i] = max(best, p.y - cap, 3.2 - margin)
            }
        }
    }
    var mesh = CragMesh()
    var lookup = [Int32](repeating: -1, count: field.count)
    let corners = (0..<8).map { ($0 & 1, ($0 >> 1) & 1, $0 >> 2) }
    let edges = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
    let tone = rng.range(0.88, 1.12)
    var depth: [Float] = []
    for k in 0..<(nz - 1) {
        for j in 0..<(ny - 1) {
            for i in 0..<(nx - 1) {
                let at = (k * ny + j) * nx + i
                let v = corners.map { field[at + $0.0 + ($0.1 + $0.2 * ny) * nx] }
                let inside = v.reduce(0) { $0 + ($1 < 0 ? 1 : 0) }
                if inside == 0 || inside == 8 { continue }
                var sum = CragVector.zero
                var hits: Float = 0
                for (a, b) in edges where (v[a] < 0) != (v[b] < 0) {
                    let t = v[a] / (v[a] - v[b])
                    let p = CragVector(Float(corners[a].0), Float(corners[a].1), Float(corners[a].2))
                    let q = CragVector(Float(corners[b].0), Float(corners[b].1), Float(corners[b].2))
                    sum += p + (q - p) * t
                    hits += 1
                }
                let gradient = CragVector(v[1] + v[3] + v[5] + v[7] - v[0] - v[2] - v[4] - v[6], v[2] + v[3] + v[6] + v[7] - v[0] - v[1] - v[4] - v[5], v[4] + v[5] + v[6] + v[7] - v[0] - v[1] - v[2] - v[3])
                let p = low + (CragVector(Float(i), Float(j), Float(k)) + sum / hits) * cell
                let above = p.y - ground.height(p.x, p.z)
                let shade = tone * (0.62 + 0.38 * cragClamp(above * 0.7 + 0.2))
                lookup[at] = Int32(mesh.vertices.count)
                depth.append(above)
                mesh.vertices.append(CragVertex(position: p, normal: simd_length(gradient) > 1e-6 ? simd_normalize(gradient) : CragVector(0, 1, 0), color: SIMD4(shade, shade, shade, 1)))
            }
        }
    }
    let strides = [1, nx, nx * ny]
    for k in 1..<(nz - 1) {
        for j in 1..<(ny - 1) {
            for i in 1..<(nx - 1) {
                let at = (k * ny + j) * nx + i
                for axis in 0..<3 {
                    let a = field[at] < 0, b = field[at + strides[axis]] < 0
                    if a == b { continue }
                    let u = strides[(axis + 1) % 3], w = strides[(axis + 2) % 3]
                    let quad = [lookup[at - u - w], lookup[at - w], lookup[at], lookup[at - u]]
                    if quad.contains(-1) || quad.allSatisfy({ depth[Int($0)] < -0.3 }) { continue }
                    let q = quad.map { UInt32($0) }
                    mesh.indices += a ? [q[0], q[1], q[2], q[0], q[2], q[3]] : [q[0], q[2], q[1], q[0], q[3], q[2]]
                }
            }
        }
    }
    return connected(mesh, depth)
}

private func connected(_ mesh: CragMesh, _ depth: [Float]) -> CragMesh {
    var parent = Array(0..<mesh.vertices.count)
    func find(_ i: Int) -> Int {
        var r = i
        while parent[r] != r {
            parent[r] = parent[parent[r]]
            r = parent[r]
        }
        return r
    }
    for t in stride(from: 0, to: mesh.indices.count, by: 3) {
        let a = find(Int(mesh.indices[t]))
        parent[find(Int(mesh.indices[t + 1]))] = a
        parent[find(Int(mesh.indices[t + 2]))] = a
    }
    var rooted = [Bool](repeating: false, count: parent.count)
    for t in mesh.indices where depth[Int(t)] < -0.1 { rooted[find(Int(t))] = true }
    var result = CragMesh()
    var remap = [Int32](repeating: -1, count: parent.count)
    for t in mesh.indices where rooted[find(Int(t))] {
        let i = Int(t)
        if remap[i] < 0 {
            remap[i] = Int32(result.vertices.count)
            result.vertices.append(mesh.vertices[i])
        }
        result.indices.append(UInt32(remap[i]))
    }
    return result
}

private let cragSphere: ([CragVector], [[Int]]) = {
    let g: Float = 1.618034
    var points = [CragVector(-1, g, 0), CragVector(1, g, 0), CragVector(-1, -g, 0), CragVector(1, -g, 0), CragVector(0, -1, g), CragVector(0, 1, g), CragVector(0, -1, -g), CragVector(0, 1, -g), CragVector(g, 0, -1), CragVector(g, 0, 1), CragVector(-g, 0, -1), CragVector(-g, 0, 1)].map { simd_normalize($0) }
    let faces = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
    var middle: [SIMD2<Int>: Int] = [:]
    func split(_ a: Int, _ b: Int) -> Int {
        let key = SIMD2(min(a, b), max(a, b))
        if let found = middle[key] { return found }
        points.append(simd_normalize(points[a] + points[b]))
        middle[key] = points.count - 1
        return points.count - 1
    }
    let fine = faces.flatMap { f -> [[Int]] in
        let a = split(f[0], f[1]), b = split(f[1], f[2]), c = split(f[2], f[0])
        return [[f[0], a, c], [f[1], b, a], [f[2], c, b], [a, b, c]]
    }
    return (points, faces + fine)
}()

private func addTalus(_ mesh: inout CragMesh, _ center: CragVector, _ radius: Float, _ up: CragVector, _ rng: inout CragRandom) {
    let turn = simd_quatf(from: CragVector(0, 1, 0), to: up) * simd_quatf(angle: rng.value() * 6.28, axis: simd_normalize(CragVector(rng.range(-0.3, 0.3), 1, rng.range(-0.3, 0.3))))
    let stretch = CragVector(rng.range(0.8, 1.35), rng.range(0.5, 0.85), rng.range(0.7, 1.05)) * radius
    let planes = (0..<9).map { _ in
        (simd_normalize(CragVector(rng.range(-1, 1), rng.range(-1, 1), rng.range(-1, 1)) + 0.001), rng.range(0.62, 0.92))
    }
    let points = cragSphere.0.map { p -> CragVector in
        var r: Float = 1.08
        for (n, d) in planes {
            let facing = simd_dot(n, p)
            if facing > 0.05 { r = min(r, d / facing) }
        }
        return turn.act(p * r * stretch)
    }
    let shade = rng.range(0.78, 1.18)
    for f in radius > 0.42 ? cragSphere.1[20...] : cragSphere.1[..<20] {
        let a = points[f[0]], b = points[f[1]], c = points[f[2]]
        let cross = simd_cross(b - a, c - a)
        let n = simd_length(cross) > 1e-8 ? simd_normalize(cross) : up
        let start = UInt32(mesh.vertices.count)
        for p in [a, b, c] {
            let soft = simd_normalize(n * 1.6 + simd_normalize(p))
            let dark = shade * (0.62 + 0.38 * cragClamp(simd_dot(p, up) / radius + 0.6))
            mesh.vertices.append(CragVertex(position: center + p, normal: soft, color: SIMD4(dark, dark, dark, 1)))
        }
        mesh.indices += [start, start + 1, start + 2]
    }
}

private let highlandNoise = """
#pragma declaration
static float cragHash3(float3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}
static float cragValue(float3 p) {
    float3 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = mix(mix(cragHash3(i), cragHash3(i + float3(1, 0, 0)), f.x), mix(cragHash3(i + float3(0, 1, 0)), cragHash3(i + float3(1, 1, 0)), f.x), f.y);
    float b = mix(mix(cragHash3(i + float3(0, 0, 1)), cragHash3(i + float3(1, 0, 1)), f.x), mix(cragHash3(i + float3(0, 1, 1)), cragHash3(i + float3(1, 1, 1)), f.x), f.y);
    return mix(a, b, f.z);
}
static float3 cragBump(float3 position, float3 normal, float relief, float strength) {
    float3 dpx = dfdx(position), dpy = dfdy(position);
    float3 r1 = cross(dpy, normal), r2 = cross(normal, dpx);
    float area = dot(dpx, r1);
    float3 slope = sign(area) * (dfdx(relief) * r1 + dfdy(relief) * r2) * strength;
    float bend = length(slope) / max(abs(area), 1e-7);
    return normalize(mix(normal, normalize(abs(area) * normal - slope), 1.0 / (1.0 + bend * 0.5)));
}
#pragma body
float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
float3 wn = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
float span = length(_surface.position);
float crisp = 1.0 - smoothstep(35.0, 130.0, span);
"""

private let cragScanned = Scans.shared.has(.cliff)

private let cragSurface = (cragScanned ? "#pragma arguments\n\(Scans.arguments([.cliff]))\n" + highlandNoise.replacingOccurrences(of: "#pragma body", with: "\(Scans.shader)\n#pragma body") : highlandNoise) + """

float broad = cragValue(wp * 0.23);
float medium = cragValue(wp * 0.95 + 7.0);
float close = 0.5;
if (crisp > 0.01) { close = mix(0.5, cragValue(wp * 3.7) * 0.6 + cragValue(wp * 8.3 + 3.0) * 0.4, crisp); }
float bed = dot(wp, float3(0.133, 0.987, -0.084)) + (medium - 0.5) * 0.34;
float strata = cragValue(float3(bed * 2.6, broad * 0.8, 4.0));
float thin = 0.5;
if (crisp > 0.01) { thin = mix(0.5, cragValue(float3(bed * 9.5, medium, 9.0)), crisp); }
float3 rock = mix(float3(0.112, 0.109, 0.112), float3(0.236, 0.214, 0.188), strata * 0.62 + broad * 0.38);
rock *= (0.66 + 0.44 * thin) * (0.62 + 0.74 * close);
rock = mix(rock, float3(0.176, 0.118, 0.078), smoothstep(0.62, 0.86, medium * 0.6 + strata * 0.4) * 0.35);
float shelf = smoothstep(0.50, 0.85, wn.y);
float lichen = smoothstep(0.52, 0.74, medium * 0.55 + broad * 0.45) * mix(0.18, 0.75, shelf) * (1.0 - smoothstep(24.0, 40.0, wp.y));
rock = mix(rock, float3(0.074, 0.084, 0.040) * (0.7 + 0.6 * close), lichen);
\(cragScanned ? "ScanTexel face = scanTriplanar(\(Scans.maps(.cliff)), wp / 6.5, dfdx(wp) / 6.5, dfdy(wp) / 6.5, wn, 1.0); rock = face.color * clamp(rock / 0.15, 0.45, 1.8);" : "")
float snow = smoothstep(19.0, 37.0, wp.y + (broad - 0.5) * 17.0) * smoothstep(0.55, 0.80, wn.y + (medium - 0.5) * 0.30);
rock *= _surface.diffuse.r;
_surface.diffuse = float4(mix(rock, float3(0.60, 0.655, 0.735) * (0.9 + 0.1 * close), snow), 1.0);
_surface.metalness = 0.0;
_surface.roughness = mix(0.52 + 0.24 * close, 0.58, snow);
float relief = mix(thin * 0.55 + close * 0.8 + medium * 0.5, medium * 0.4, snow);
_surface.normal = cragBump(_surface.position, _surface.normal, relief, \(cragScanned ? "0.08" : "0.17"));
\(cragScanned ? "_surface.normal = normalize(_surface.normal + (scn_frame.viewTransform * float4(face.normal - wn, 0.0)).xyz * (1.0 - snow)); _surface.roughness = mix(face.rough * 0.88, 0.58, snow); _surface.ambientOcclusion = mix(face.occlusion, 1.0, snow);" : "")
"""

private let snowSurface = highlandNoise + """

float drift = cragValue(wp * float3(0.42, 0.3, 0.42));
float grain = 0.5;
if (crisp > 0.01) { grain = mix(0.5, cragValue(wp * 5.5), crisp); }
float ripple = cragValue(float3(wp.x * 1.4 + wp.z * 0.5, wp.y * 2.6, wp.z * 1.4));
float3 snow = mix(float3(0.50, 0.57, 0.67), float3(0.66, 0.71, 0.78), drift);
float grime = smoothstep(0.55, 0.85, drift * 0.35 + ripple * 0.45 + (1.0 - _surface.diffuse.r) * 0.6);
snow = mix(snow, float3(0.25, 0.25, 0.25), grime * 0.55);
_surface.diffuse = float4(snow * (0.92 + 0.12 * grain), 1.0);
_surface.metalness = 0.0;
_surface.roughness = 0.52 + 0.2 * grain;
_surface.normal = cragBump(_surface.position, _surface.normal, ripple * 0.6 + grain * 0.12, 0.16);
"""

private let trailSurface = highlandNoise + """

float patch = cragValue(wp * 0.7);
float gravel = 0.5;
if (crisp > 0.01) { gravel = mix(0.5, cragValue(wp * 6.5), crisp); }
float chip = 0.5;
if (crisp > 0.01) { chip = mix(0.5, cragValue(wp * 14.0), crisp); }
float wall = 1.0 - smoothstep(0.55, 0.82, wn.y);
float course = smoothstep(0.02, 0.16, abs(fract(wp.y * 3.1 + patch * 0.5) - 0.5));
float3 path = mix(float3(0.128, 0.098, 0.070), float3(0.205, 0.180, 0.148), patch * 0.6 + gravel * 0.4) * (0.62 + 0.62 * chip);
float3 stone = float3(0.172, 0.162, 0.152) * (0.45 + 0.4 * course + 0.45 * gravel);
_surface.diffuse = float4(mix(path, stone, wall), 1.0);
_surface.metalness = 0.0;
_surface.roughness = 0.72;
_surface.normal = cragBump(_surface.position, _surface.normal, gravel * 0.5 + chip * 0.3 + course * wall * 0.8, 0.12);
"""

private func highlandMaterial(_ surface: String) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.shaderModifiers = [.surface: surface]
    return material
}

private func chooseCrags(_ ground: CragGround) -> [CragSite] {
    var rng = CragRandom(seed: 90217)
    var candidates: [(Float, CragSite)] = []
    for _ in 0..<5000 {
        let x = rng.range(-122, 122), z = rng.range(-128, 88)
        let d = cragMargin(x, z)
        if d < 12 || d > 74 || alpineCrowded(x, z) || (abs(z) < 13 && d < 34) { continue }
        let g = ground.slope(x, z, 3)
        let steep = simd_length(g)
        if steep < 0.22 || steep > 1.5 { continue }
        let size = min(5.5 + d * 0.17, 13) * rng.range(0.78, 1.18)
        let down = -g / steep
        let along = SIMD2(-down.y, down.x)
        let trees = [Float(-0.8), -0.4, 0, 0.4, 0.8].filter { ground.wooded(x + along.x * size * $0, z + along.y * size * $0) }.count
        if trees > 1 { continue }
        let h = ground.height(x, z)
        let hump = h - (ground.height(x + along.x * 7, z + along.y * 7) + ground.height(x - along.x * 7, z - along.y * 7)) / 2
        let score = steep * 0.8 + hump * 0.16 - Float(trees) * 0.3 - d * 0.006 + rng.value() * 0.5
        candidates.append((score, CragSite(x: x, z: z, size: size, down: down)))
    }
    var chosen: [CragSite] = []
    for (_, site) in candidates.sorted(by: { $0.0 > $1.0 }) where chosen.count < 24 {
        if chosen.allSatisfy({ hypot($0.x - site.x, $0.z - site.z) > ($0.size + site.size) * 1.02 }) { chosen.append(site) }
    }
    return chosen
}

private func traceSnow(_ ground: CragGround, _ crags: [CragSite]) -> CragMesh {
    var rng = CragRandom(seed: 5519)
    var mesh = CragMesh()
    var used: [SIMD2<Float>] = []
    for _ in 0..<2400 where used.count < 20 {
        var p = SIMD2(rng.range(-125, 125), rng.range(-130, 60))
        let d = cragMargin(p.x, p.y)
        if d < 26 || d > 84 || alpineCrowded(p.x, p.y) || ground.height(p.x, p.y) < 25 { continue }
        let g = ground.slope(p.x, p.y, 4)
        if simd_length(g) < 0.3 { continue }
        let across = SIMD2(-g.y, g.x) / simd_length(g) * 5
        let hollow = (ground.height(p.x + across.x, p.y + across.y) + ground.height(p.x - across.x, p.y - across.y)) / 2 - ground.height(p.x, p.y)
        if hollow < 0.35 || used.contains(where: { simd_distance($0, p) < 15 }) { continue }
        var path = [p]
        var heading = -g / simd_length(g)
        while path.count < 64 {
            let s = ground.slope(p.x, p.y, 2.5)
            if simd_length(s) < 0.16 { break }
            heading = simd_normalize(heading * 0.72 - s / simd_length(s) * 0.28)
            p += heading * 0.7
            if cragMargin(p.x, p.y) < 14 || alpineCrowded(p.x, p.y) || ground.height(p.x, p.y) < 14 || ground.wooded(p.x, p.y) || crags.contains(where: { hypot($0.x - p.x, $0.z - p.y) < $0.size * 0.7 }) { break }
            path.append(p)
        }
        if path.count < 20 { continue }
        used.append(path[0])
        let girth = rng.range(1.5, 2.9), seed = rng.value() * 300
        let columns = 11
        var rows: [[CragVector]] = []
        for i in path.indices {
            let t = Float(i) / Float(path.count - 1)
            let ahead = path[min(path.count - 1, i + 1)] - path[max(0, i - 1)]
            let side = simd_normalize(SIMD2(-ahead.y, ahead.x))
            let taper = min(1, t * 6) * min(1, (1 - t) * 3.2)
            let width = girth * taper.squareRoot() * (0.55 + 0.9 * cragNoise(Float(i) * 0.16 + seed, 2)) + 0.05
            rows.append((0..<columns).map { k in
                let u = Float(k) / Float(columns - 1) * 2 - 1
                let ragged = 1 + 0.35 * (cragNoise(Float(i) * 0.45 + seed, u > 0 ? 9 : 23) - 0.5)
                let q = path[i] + side * u * width * ragged
                let lift = 0.42 * taper.squareRoot() * (1 - u * u * u * u) - 0.14
                return CragVector(q.x, ground.height(q.x, q.y) + lift, q.y)
            })
        }
        mesh.strip(columns, rows, .one)
    }
    return mesh
}

private func traceTrails(_ ground: CragGround, _ crags: [CragSite]) -> (CragMesh, [CragVector]) {
    var rng = CragRandom(seed: 3307)
    var routes: [[SIMD2<Float>]] = []
    for _ in 0..<900 {
        var p = SIMD2(rng.range(-105, 105), rng.range(-105, 66))
        let d = cragMargin(p.x, p.y)
        if d < 8 || d > 50 || alpineCrowded(p.x, p.y) || abs(p.y) < 9 || ground.height(p.x, p.y) > 22 { continue }
        var path = [p]
        let sense: Float = rng.value() < 0.5 ? -1 : 1
        var heading = SIMD2<Float>.zero
        let climb = rng.range(0.05, 0.16)
        while path.count < 95 {
            let g = ground.slope(p.x, p.y, 3.5)
            let steep = simd_length(g)
            if steep < 0.10 || steep > 1.05 { break }
            let n = g / steep
            let want = SIMD2(-n.y, n.x) * sense + n * min(0.5, climb / steep)
            heading = heading == .zero ? simd_normalize(want) : simd_normalize(heading * 0.8 + simd_normalize(want) * 0.2)
            p += heading * 0.8
            let margin = cragMargin(p.x, p.y)
            if margin < 6 || margin > 62 || alpineCrowded(p.x, p.y) || abs(p.y) < 9 || ground.height(p.x, p.y) > 23 || ground.wooded(p.x, p.y) || crags.contains(where: { hypot($0.x - p.x, $0.z - p.y) < $0.size * 0.95 }) { break }
            path.append(p)
        }
        if path.count > 26 { routes.append(path) }
    }
    var mesh = CragMesh()
    var cairns: [CragVector] = []
    var kept: [[SIMD2<Float>]] = []
    for path in routes.sorted(by: { $0.count > $1.count }) where kept.count < 7 {
        if kept.contains(where: { other in other.contains { a in path.contains { simd_distance(a, $0) < 7 } } }) { continue }
        kept.append(path)
        let sides = path.indices.map { i -> SIMD2<Float> in
            let ahead = path[min(path.count - 1, i + 1)] - path[max(0, i - 1)]
            return simd_normalize(SIMD2(-ahead.y, ahead.x))
        }
        let shelf = path.indices.map { i -> Float in
            [Float(-0.75), -0.35, 0, 0.35, 0.75].map { ground.height(path[i].x + sides[i].x * $0, path[i].y + sides[i].y * $0) }.max()! + 0.07
        }
        var rows: [[CragVector]] = []
        for i in path.indices {
            let near = max(0, i - 2)...min(path.count - 1, i + 2)
            let level = max(shelf[i], near.map { shelf[$0] }.reduce(0, +) / Float(near.count))
            let taper = min(1, Float(min(i, path.count - 1 - i)) / 5)
            let wobble = 0.12 * (cragNoise(Float(i) * 0.5, Float(kept.count) * 9) - 0.5)
            rows.append([Float(-1.15), -0.80, -0.35, 0.35, 0.80, 1.15].map { u in
                let q = path[i] + sides[i] * (u * (0.35 + 0.65 * taper) + wobble)
                let h = ground.height(q.x, q.y)
                let sunk = h - 0.35
                let y = abs(u) > 1 ? sunk : level - (abs(u) < 0.5 ? 0.05 : 0)
                return CragVector(q.x, sunk + (y - sunk) * taper, q.y)
            })
            if i % 17 == 8 {
                let u = sides[i] * (i % 2 == 0 ? 1.7 : -1.7)
                let q = path[i] + u
                cairns.append(CragVector(q.x, ground.height(q.x, q.y), q.y))
            }
        }
        mesh.strip(6, rows, .one)
    }
    return (mesh, cairns)
}

func makeHighlands() -> SCNNode {
    let root = SCNNode()
    root.name = "Highlands"
    let ground = CragGround()
    let sites = chooseCrags(ground)
    let crags = cragParallel(sites.count, CragMesh()) { buildCrag(sites[$0], ground, $0 + 1) }
    var chunks: [SIMD2<Int32>: CragMesh] = [:]
    func key(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32(floor(x / 64)), Int32(floor(z / 64))) }
    for (site, mesh) in zip(sites, crags) { chunks[key(site.x, site.z), default: CragMesh()].append(mesh) }

    var rng = CragRandom(seed: 7741)
    for site in sites {
        let along = SIMD2(-site.down.y, site.down.x)
        for _ in 0..<Int(site.size * 4.2) {
            let fall = rng.value()
            let spread = site.size * (0.75 + 0.35 * fall) * rng.range(-1, 1)
            var p = SIMD2(site.x, site.z) + along * spread + site.down * site.size * 0.25
            for _ in 0..<Int(4 + fall * site.size * 1.5) {
                let g = ground.slope(p.x, p.y, 1.5)
                p -= g / max(0.3, simd_length(g)) * 0.8
            }
            let radius = 0.22 + 0.95 * pow(rng.value(), 3.2) * (0.7 + 0.5 * fall)
            if cragMargin(p.x, p.y) < 2.5 + radius * 1.5 || alpineCrowded(p.x, p.y) { continue }
            let g = ground.slope(p.x, p.y, max(0.6, radius))
            let up = simd_normalize(CragVector(-g.x, 1, -g.y))
            let base = CragVector(p.x, ground.height(p.x, p.y) + radius * 0.10, p.y)
            addTalus(&chunks[key(p.x, p.y), default: CragMesh()], base, radius, up, &rng)
        }
    }
    let (trail, cairns) = traceTrails(ground, sites)
    for foot in cairns {
        var y = foot.y + 0.08
        for k in 0..<4 {
            let r = 0.40 - Float(k) * 0.075
            addTalus(&chunks[key(foot.x, foot.z), default: CragMesh()], CragVector(foot.x + rng.range(-0.04, 0.04), y, foot.z + rng.range(-0.04, 0.04)), r, CragVector(0, 1, 0), &rng)
            y += r * 0.72
        }
    }
    let stone = highlandMaterial(cragSurface)
    if cragScanned { Scans.shared.bind(stone, [.cliff]) }
    if CommandLine.arguments.contains("--crags") {
        for mesh in chunks.values where !mesh.indices.isEmpty { root.addChildNode(mesh.node("Fractured crags", stone, shadows: false)) }
    }
    let snow = traceSnow(ground, sites)
    if !snow.indices.isEmpty { root.addChildNode(snow.node("Couloir snow", highlandMaterial(snowSurface), shadows: false)) }
    if !trail.indices.isEmpty { root.addChildNode(trail.node("Shepherd trails", highlandMaterial(trailSurface), shadows: false)) }
    return root
}
