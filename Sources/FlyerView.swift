import AppKit
import Metal
import SceneKit
import simd

private typealias V2 = SIMD2<Float>
private typealias V3 = SIMD3<Float>
private typealias V4 = SIMD4<Float>
private typealias Quat = simd_quatf

enum FlyerKind: Int, CaseIterable, Codable { case dragon, herald, eagle }

enum FlyerAct: Int, Codable {
    case glide, flap, dive, flare, perch, walk, launch, strike, breathe, carry, fall, dead
}

struct FlyerWound: Equatable {
    var place: SIMD3<Float>
    var size: Float
}

struct FlyerPose {
    var id: Int
    var kind: FlyerKind
    var position: SIMD3<Float>
    var orientation: simd_quatf
    var velocity = SIMD3<Float>()
    var act = FlyerAct.glide
    var actTime: Float = 0
    var phase: Float = 0
    var effort: Float = 0
    var load: Float = 1
    var aim: SIMD3<Float>?
    var jaw: Float = 0
    var fire: Float = 0
    var wingLeft: Float = 1
    var wingRight: Float = 1
    var wounds: [FlyerWound] = []
    var health: Float = 1
    var wet: Float = 0.7
    var soot: Float = 0
    var visible = true
    var floor: Float?

    init(id: Int, kind: FlyerKind, position: SIMD3<Float>, orientation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        self.id = id
        self.kind = kind
        self.position = position
        self.orientation = orientation
    }

    static func heading(_ forward: SIMD3<Float>, bank: Float = 0) -> simd_quatf {
        let f = simd_length_squared(forward) > 1e-8 ? simd_normalize(forward) : SIMD3(0, 0, 1)
        let side = simd_cross(SIMD3<Float>(0, 1, 0), f)
        let x = simd_length_squared(side) > 1e-6 ? simd_normalize(side) : SIMD3<Float>(1, 0, 0)
        return simd_quatf(simd_float3x3(x, simd_cross(f, x), f)) * simd_quatf(angle: bank, axis: SIMD3(0, 0, 1))
    }
}

@inline(__always) private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) private func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
@inline(__always) private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
@inline(__always) private func clamp(_ x: Float, _ a: Float = 0, _ b: Float = 1) -> Float { min(b, max(a, x)) }
@inline(__always) private func unit(_ v: V3) -> V3 {
    let l = simd_length_squared(v)
    return l > 1e-12 ? v / l.squareRoot() : V3(0, 1, 0)
}
@inline(__always) private func flip(_ v: V3, _ s: Float) -> V3 { V3(v.x * s, v.y, v.z) }
private func across(_ v: V3, _ axis: V3) -> V3 {
    let flat = v - axis * simd_dot(v, axis)
    if simd_length_squared(flat) > 1e-7 { return unit(flat) }
    return unit(simd_cross(axis, abs(axis.x) < 0.8 ? V3(1, 0, 0) : V3(0, 0, 1)))
}
private func basis(_ dir: V3, _ pole: V3) -> simd_float3x3 {
    let d = unit(dir), p = across(pole, d)
    return simd_float3x3(d, p, simd_cross(d, p))
}
private func aim(_ from: V3, _ fromPole: V3, _ to: V3, _ toPole: V3) -> Quat {
    Quat(basis(to, toPole) * basis(from, fromPole).transpose)
}
private func turn(_ angle: Float, _ axis: V3) -> Quat { Quat(angle: angle, axis: axis) }
private let still = Quat(ix: 0, iy: 0, iz: 0, r: 1)
private let ex = V3(1, 0, 0), ey = V3(0, 1, 0), ez = V3(0, 0, 1)

@inline(__always) private func hash(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
    var h = UInt32(bitPattern: x &* 374761393 &+ y &* 668265263 &+ z &* 2147483647)
    h = (h ^ (h >> 13)) &* 1274126177
    h ^= h >> 16
    return Float(h & 0xFFFFFF) / 16777215
}
private func noise(_ p: V3) -> Float {
    let f = p.rounded(.down), t = p - f
    let s = t * t * (3 - 2 * t)
    let x = Int32(f.x), y = Int32(f.y), z = Int32(f.z)
    let a = mix(mix(hash(x, y, z), hash(x + 1, y, z), s.x), mix(hash(x, y + 1, z), hash(x + 1, y + 1, z), s.x), s.y)
    let b = mix(mix(hash(x, y, z + 1), hash(x + 1, y, z + 1), s.x), mix(hash(x, y + 1, z + 1), hash(x + 1, y + 1, z + 1), s.x), s.y)
    return mix(a, b, s.z)
}
private func cloudy(_ p: V3) -> Float { noise(p) * 0.55 + noise(p * 2.3 + 11) * 0.3 + noise(p * 5.1 + 37) * 0.15 }

private struct Dice {
    var state: UInt64
    mutating func roll(_ low: Float, _ high: Float) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Float((state >> 40) & 0xFFFF) / 65535
    }
}

private struct Bind {
    var i: Int32 = 0, j: Int32 = 0, k: Int32 = 0
    var a: Float = 1, b: Float = 0
    init(_ i: Int) { self.i = Int32(i); j = self.i; k = self.i }
    init(_ i: Int, _ j: Int, _ t: Float) { self.i = Int32(i); self.j = Int32(j); k = self.j; a = 1 - t; b = t }
    init(_ i: Int32, _ j: Int32, _ k: Int32, _ a: Float, _ b: Float) { self.i = i; self.j = j; self.k = k; self.a = a; self.b = b }
    var packed: Float { Float(i + j * 128 + k * 16384) }
}

private struct Look {
    var tint: V3
    var rough: Float = 0.6
    var relief: Float = 0
    var density: Float = 1
    var plain: Float = 0
    var gloss: Float = 0
    var heat: Float = 0
    var kind: Float = 0

    func toned(_ f: Float) -> Look { var l = self; l.tint *= f; return l }
    func tinted(_ c: V3, _ f: Float) -> Look { var l = self; l.tint = mix(l.tint, c, clamp(f)); return l }
}

private enum Kind { static let hide: Float = 0, eye: Float = 1, bronze: Float = 2, cloth: Float = 3, horn: Float = 4, hair: Float = 5 }

private final class Mesh {
    static let width = 24
    var data: [Float] = []
    var order: [UInt32] = []
    var count: Int { data.count / Mesh.width }

    @discardableResult
    func add(_ p: V3, _ n: V3, _ k: Bind, _ l: Look, ao: Float = 1, uv: V2 = .zero, flex: V3 = .zero, wave: Float = 0) -> UInt32 {
        let at = UInt32(count)
        let u = l.kind == Kind.hide ? V2(l.heat, l.gloss) : uv
        data += [p.x, p.y, p.z, n.x, n.y, n.z, l.tint.x, l.tint.y, l.tint.z, ao,
                 k.packed, k.a, k.b, l.kind, l.rough, l.relief, l.density, l.plain,
                 u.x, u.y, flex.x, flex.y, flex.z, wave]
        return at
    }

    func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { order += [a, b, c, a, c, d] }

    func merge(_ m: Mesh) {
        let base = UInt32(count)
        data += m.data
        order += m.order.map { $0 + base }
    }

    func grid(_ nu: Int, _ nv: Int, ring: Bool = false, turned: Bool = false, _ at: (Int, Int) -> UInt32) {
        var ids: [UInt32] = []
        ids.reserveCapacity((nu + 1) * (nv + 1))
        for v in 0...nv { for u in 0...nu { ids.append(ring && u == nu ? ids[v * (nu + 1)] : at(u, v)) } }
        for v in 0..<nv { for u in 0..<nu {
            let a = ids[v * (nu + 1) + u], b = ids[v * (nu + 1) + u + 1], c = ids[(v + 1) * (nu + 1) + u + 1], d = ids[(v + 1) * (nu + 1) + u]
            if turned { quad(a, d, c, b) } else { quad(a, b, c, d) }
        } }
    }

    func tube(_ path: [V3], _ radius: [Float], _ sides: Int, flat: Float = 1, up: V3 = ey, bind: (Int) -> Bind, look: (Int, Float, V3) -> Look, ao: Float = 1, flex: ((Int) -> (V3, Float))? = nil) {
        guard path.count > 1 else { return }
        var pole = up
        var frames: [(V3, V3, V3)] = []
        for i in path.indices {
            let d = unit(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
            pole = across(pole, d)
            frames.append((d, pole, simd_cross(d, pole)))
        }
        grid(sides, path.count - 1, ring: true, turned: true) { u, v in
            let a = Float(u) / Float(sides) * 2 * .pi
            let (d, y, x) = frames[v]
            let slope = (radius[min(v + 1, radius.count - 1)] - radius[max(v - 1, 0)]) / max(1e-4, simd_distance(path[min(v + 1, path.count - 1)], path[max(v - 1, 0)]))
            let side = x * cosf(a) * flat + y * sinf(a)
            let n = unit(x * cosf(a) / flat + y * sinf(a) - d * slope)
            let p = path[v] + side * radius[v]
            let f = flex?(v) ?? (.zero, 0)
            return self.add(p, n, bind(v), look(v, a, p), ao: ao, uv: V2(Float(u) / Float(sides), Float(v) / Float(path.count - 1)), flex: f.0, wave: f.1)
        }
    }
}

private struct Blob {
    var a = V3.zero, axis = V3.zero
    var length2: Float = 1
    var ra: Float = 1, rb: Float = 1, bulge: Float = 0
    var x = ex, y = ey, z = ez
    var sx: Float = 1, sy: Float = 1
    var k: Float = 0.1
    var cut = false
    var group: Int32 = 0
    var tag: Int32 = 0
    var b0: Int32 = 0, b1: Int32 = 0, b2: Int32 = 0
    var center = V3.zero
    var reach: Float = 0
    var soft: Float = 0.1

    @inline(__always) func distance(_ p: V3) -> (Float, Float) {
        let q = p - a
        let t = min(1, max(0, simd_dot(q, axis) / length2))
        let o = q - axis * t
        let r = ra + (rb - ra) * t + bulge * 4 * t * (1 - t)
        let l = V3(simd_dot(o, x) / (r * sx), simd_dot(o, y) / (r * sy), simd_dot(o, z) / r)
        let k0 = simd_length(l)
        let g = V3(l.x / (r * sx), l.y / (r * sy), l.z / r)
        let k1 = simd_length(g)
        return (k1 > 1e-6 ? k0 * (k0 - 1) / k1 : -r * min(sx, sy), t)
    }
}

private struct Print {
    var value: UInt64 = 0xcbf29ce484222325
    mutating func add(_ v: UInt32) { value = (value ^ UInt64(v)) &* 0x100000001b3 }
    mutating func add(_ v: Float) { add(v.bitPattern) }
    mutating func add(_ v: V3) { add(v.x); add(v.y); add(v.z) }
}

private final class Clay {
    var blobs: [Blob] = []
    var group: Int32 = 0
    var tag: Int32 = 0
    var bump: ((V3) -> Float)?

    func mark() -> UInt64 {
        var h = Print()
        for b in blobs {
            for v in [b.a, b.axis, b.x, b.y, b.z] { h.add(v) }
            for v in [b.ra, b.rb, b.bulge, b.sx, b.sy, b.k, b.soft] { h.add(v) }
            for v in [b.group, b.tag, b.b0, b.b1, b.b2, b.cut ? 1 : 0] { h.add(UInt32(bitPattern: v)) }
        }
        return h.value
    }

    func limb(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, _ bones: (Int, Int, Int), bulge: Float = 0, flat: V2 = V2(1, 1), up: V3 = ey, k: Float = 0.1, cut: Bool = false) {
        var m = Blob()
        m.a = a
        m.axis = b - a
        m.length2 = max(1e-8, simd_length_squared(b - a))
        m.ra = ra; m.rb = rb; m.bulge = bulge
        m.z = unit(b - a)
        m.y = across(up, m.z)
        m.x = simd_cross(m.y, m.z)
        m.sx = flat.x; m.sy = flat.y
        m.k = k; m.cut = cut; m.group = group; m.tag = tag
        m.b0 = Int32(bones.0); m.b1 = Int32(bones.1); m.b2 = Int32(bones.2)
        m.center = (a + b) / 2
        let big = max(ra, rb) + max(0, bulge)
        m.reach = simd_distance(a, b) / 2 + big * max(1, max(flat.x, flat.y))
        m.soft = max(0.012, 0.22 * big)
        blobs.append(m)
    }

    func ball(_ c: V3, _ r: V3, _ bone: Int, along: V3 = ez, up: V3 = ey, k: Float = 0.1, cut: Bool = false) {
        let d = unit(along)
        limb(c - d * 0.0005, c + d * 0.0005, r.z, r.z, (bone, bone, bone), flat: V2(r.x / r.z, r.y / r.z), up: up, k: k, cut: cut)
    }

    @inline(__always) static func field(_ p: V3, _ list: [Blob]) -> Float {
        var d: Float = 1e3
        for m in list {
            let e = m.distance(p).0
            if m.cut {
                let h = max(0, m.k - abs(-e - d)) / m.k
                d = max(d, -e) + h * h * m.k * 0.25
            } else {
                let h = max(0, m.k - abs(e - d)) / m.k
                d = min(d, e) - h * h * m.k * 0.25
            }
        }
        return d
    }

    static func weigh(_ p: V3, _ list: [Blob]) -> (Bind, Int32) {
        var low: Float = 1e9, tag: Int32 = 0
        var got: [(Float, Float, Blob)] = []
        got.reserveCapacity(list.count)
        for m in list {
            let (d, t) = m.distance(p)
            if m.cut {
                if -d > -0.008 - m.k * 0.1, d < 0.01, m.tag != 0 { tag = m.tag }
                continue
            }
            got.append((d, t, m))
            low = min(low, d)
        }
        var near: Int32 = 0
        for g in got where g.0 == low { near = g.2.tag }
        var bones: [(Int32, Float)] = []
        func put(_ b: Int32, _ w: Float) {
            guard w > 0.001 else { return }
            for i in bones.indices where bones[i].0 == b { bones[i].1 += w; return }
            bones.append((b, w))
        }
        for (d, t, m) in got {
            let w = expf(-(d - low) / m.soft)
            guard w > 0.01 else { continue }
            put(m.b1, w * (0.5 + min(t, 1 - t)))
            put(t < 0.5 ? m.b0 : m.b2, w * (0.5 - min(t, 1 - t)))
        }
        bones.sort { $0.1 > $1.1 }
        while bones.count < 3 { bones.append((bones.first?.0 ?? 0, 0)) }
        let sum = max(1e-6, bones[0].1 + bones[1].1 + bones[2].1)
        return (Bind(bones[0].0, bones[1].0, bones[2].0, bones[0].1 / sum, bones[1].1 / sum), tag != 0 ? tag : near)
    }

    struct Spot { var p: V3; var n: V3; var bind: Bind; var tag: Int32; var ao: Float }

    func cast(_ groups: Set<Int32>, step h: Float, thin: Float = 0.55, shade: Float = 1, keep: ((V3) -> Bool)? = nil) -> ([Spot], [UInt32]) {
        var all = blobs.filter { groups.contains($0.group) }
        for i in all.indices where !all[i].cut {
            let slim = min(1, min(all[i].sx, all[i].sy))
            all[i].ra = max(all[i].ra, h * thin / slim)
            all[i].rb = max(all[i].rb, h * thin / slim)
        }
        if h > 0.06 { all.removeAll { $0.cut && max($0.ra, $0.rb) < h * 1.2 } }
        var low = V3(repeating: 1e9), high = V3(repeating: -1e9)
        for m in all where !m.cut { low = simd_min(low, m.center - m.reach); high = simd_max(high, m.center + m.reach) }
        low -= h * 2; high += h * 2
        let n = 10
        let size = (high - low) / (h * Float(n))
        let bx = Int(size.x) + 1, by = Int(size.y) + 1, bz = Int(size.z) + 1
        let half = h * Float(n) * 0.5
        let span = Int64(max(bx, by, bz) * n + 4)
        var parts = [([(Int64, Spot)], [Int64])](repeating: ([], []), count: bx * by * bz)
        let lock = NSLock()
        let bump = self.bump
        DispatchQueue.concurrentPerform(iterations: bx * by * bz) { index in
            let ix = index % bx, iy = (index / bx) % by, iz = index / (bx * by)
            let origin = low + V3(Float(ix * n), Float(iy * n), Float(iz * n)) * h
            let mid = origin + half
            let diag = half * 1.9 + h * 2
            var near = all.filter { simd_distance($0.center, mid) < $0.reach + diag + $0.k + 0.05 }
            guard near.contains(where: { !$0.cut }) else { return }
            if abs(Clay.field(mid, near)) > diag * 1.6 { return }
            let wide = all.filter { simd_distance($0.center, mid) < $0.reach + diag + $0.k + 0.45 * shade }
            near = near.filter { $0.distance(mid).0 < diag * 1.7 + $0.k }
            guard !near.isEmpty else { return }
            func field(_ p: V3) -> Float {
                let d = Clay.field(p, near)
                if let bump, abs(d) < h * 3 + 0.05 { return d - bump(p) }
                return d
            }
            let m = n + 2
            var grid = [Float](repeating: 0, count: m * m * m)
            var signs = 0
            for k in 0..<m { for j in 0..<m { for i in 0..<m {
                let v = field(origin + V3(Float(i - 1), Float(j - 1), Float(k - 1)) * h)
                grid[i + j * m + k * m * m] = v
                if v < 0 { signs += 1 }
            } } }
            guard signs > 0, signs < m * m * m else { return }
            func key(_ i: Int, _ j: Int, _ k: Int) -> Int64 {
                Int64(ix * n + i + 1) + Int64(iy * n + j + 1) * span + Int64(iz * n + k + 1) * span * span
            }
            var spots: [(Int64, Spot)] = []
            var faces: [Int64] = []
            for k in 0..<n { for j in 0..<n { for i in 0..<n {
                var sum = V3.zero, hits: Float = 0
                func edge(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) {
                    let va = grid[i + 1 + a.0 + (j + 1 + a.1) * m + (k + 1 + a.2) * m * m]
                    let vb = grid[i + 1 + b.0 + (j + 1 + b.1) * m + (k + 1 + b.2) * m * m]
                    guard (va < 0) != (vb < 0) else { return }
                    let t = va / (va - vb)
                    sum += mix(V3(Float(a.0), Float(a.1), Float(a.2)), V3(Float(b.0), Float(b.1), Float(b.2)), t)
                    hits += 1
                }
                for q in 0..<2 { for r in 0..<2 {
                    edge((0, q, r), (1, q, r)); edge((q, 0, r), (q, 1, r)); edge((q, r, 0), (q, r, 1))
                } }
                if hits > 0 {
                    var p = origin + (V3(Float(i), Float(j), Float(k)) + sum / hits) * h
                    let e = h * 0.6
                    let q1 = V3(1, -1, -1), q2 = V3(-1, -1, 1), q3 = V3(-1, 1, -1), q4 = V3(1, 1, 1)
                    let g = q1 * field(p + q1 * e) + q2 * field(p + q2 * e) + q3 * field(p + q3 * e) + q4 * field(p + q4 * e)
                    let nn = unit(g)
                    p -= nn * clamp(field(p), -h * 0.5, h * 0.5)
                    var ao: Float = 1
                    for (s, w) in [(Float(0.05), Float(0.3)), (0.13, 0.32), (0.32, 0.3)] {
                        let r = s * shade
                        ao -= w * clamp((r - Clay.field(p + nn * r, wide)) / r)
                    }
                    let (b, t) = Clay.weigh(p, near)
                    spots.append((key(i, j, k), Spot(p: p, n: nn, bind: b, tag: t, ao: max(0.08, ao))))
                }
                let v0 = grid[i + 1 + (j + 1) * m + (k + 1) * m * m]
                let at = origin + V3(Float(i), Float(j), Float(k)) * h
                if let keep, !keep(at) { continue }
                if (v0 < 0) != (grid[i + 2 + (j + 1) * m + (k + 1) * m * m] < 0) {
                    let f = [key(i, j - 1, k - 1), key(i, j, k - 1), key(i, j, k), key(i, j - 1, k)]
                    faces += v0 < 0 ? f : f.reversed()
                }
                if (v0 < 0) != (grid[i + 1 + (j + 2) * m + (k + 1) * m * m] < 0) {
                    let f = [key(i - 1, j, k - 1), key(i - 1, j, k), key(i, j, k), key(i, j, k - 1)]
                    faces += v0 < 0 ? f : f.reversed()
                }
                if (v0 < 0) != (grid[i + 1 + (j + 1) * m + (k + 2) * m * m] < 0) {
                    let f = [key(i - 1, j - 1, k), key(i, j - 1, k), key(i, j, k), key(i - 1, j, k)]
                    faces += v0 < 0 ? f : f.reversed()
                }
            } } }
            lock.lock()
            parts[index] = (spots, faces)
            lock.unlock()
        }
        var ids: [Int64: UInt32] = [:]
        ids.reserveCapacity(parts.reduce(0) { $0 + $1.0.count })
        var spots: [Spot] = []
        for part in parts { for (k, s) in part.0 { ids[k] = UInt32(spots.count); spots.append(s) } }
        var order: [UInt32] = []
        for part in parts {
            for q in stride(from: 0, to: part.1.count, by: 4) {
                guard let a = ids[part.1[q]], let b = ids[part.1[q + 1]], let c = ids[part.1[q + 2]], let d = ids[part.1[q + 3]] else { continue }
                if simd_distance_squared(spots[Int(a)].p, spots[Int(c)].p) < simd_distance_squared(spots[Int(b)].p, spots[Int(d)].p) {
                    order += [a, b, c, a, c, d]
                } else {
                    order += [a, b, d, b, c, d]
                }
            }
        }
        return (spots, order)
    }

    static func pour(_ cast: ([Spot], [UInt32]), into mesh: Mesh, paint: (Spot) -> Look) {
        var map = [UInt32](repeating: .max, count: cast.0.count)
        mesh.data.reserveCapacity(mesh.data.count + cast.0.count * Mesh.width)
        for i in cast.1 {
            if map[Int(i)] == .max {
                let s = cast.0[Int(i)]
                map[Int(i)] = mesh.add(s.p, s.n, s.bind, paint(s), ao: s.ao)
            }
            mesh.order.append(map[Int(i)])
        }
    }
}

private final class Rig {
    var parent: [Int] = []
    var joint: [V3] = []
    func bone(_ parent: Int, _ joint: V3) -> Int {
        self.parent.append(parent)
        self.joint.append(joint)
        return self.joint.count - 1
    }
    func chain(_ parent: Int, _ points: [V3]) -> [Int] {
        var last = parent
        return points.map { last = bone(last, $0); return last }
    }
}

private struct FlyerWing {
    var side: Float
    var hum = 0, fore = 0, hand = 0, strut = -1, prop = -1
    var fingers: [[Int]] = []
    var yawHum: Float = 0, yawFore: Float = 0
    var yawFinger: [Float] = []
    var tips: [V3] = []
    var strutEnd = V3.zero, flank = V3.zero, propEnd = V3.zero
    var flankBone = 0
    var thumb: [Int] = []
    var alula = -1
}

private struct Leg {
    var side: Float
    var upper = 0, lower = 0, foot = 0
    var toes: [[Int]] = []
    var ball = V3.zero
    var knee = ez
    var front = false
    var wing = false
}

private struct Tail {
    var bones: [Int]
    var end: V3
    var stiff: Float
    var drag: Float
    var weight: Float
}

private struct Coat {
    var hide = Mesh()
    var film = Mesh()
    var vane = Mesh()
    var triangles: Int { (hide.order.count + film.order.count + vane.order.count) / 3 }
}

private final class Model {
    let rig = Rig()
    var root = 0, pelvis = 0, mid = 0, chest = 0
    var neck: [Int] = []
    var head = 0, jaw = 0, mouth = V3.zero, crown = V3.zero
    var tongue: [Int] = []
    var eyes: [Int] = [], lids: [Int] = [], ears: [Int] = []
    var lidAxis: [V3] = []
    var wings: [FlyerWing] = []
    var legs: [Leg] = []
    var tail: [Int] = []
    var tailEnd = V3.zero
    var fan: [Int] = []
    var chains: [Tail] = []
    var rider: [String: Int] = [:]
    var stand: Float = 2
    var span: Float = 10
    var shut: Float = 0.1
    var gape: Float = 0.6
    var coats: [Coat] = []
    var scale: Float = 1
    var girth: Float = 0.5

    var skin: [V3] = []
    var mark: UInt64 = 0
    lazy var loose: [Int] = rig.joint.indices.filter { b in !wings.contains { $0.strut == b } }
    func resize(_ k: Float, meshes: Bool) {
        for i in rig.joint.indices { rig.joint[i] *= k }
        mouth *= k; crown *= k; tailEnd *= k
        stand *= k; span *= k; scale *= k; girth *= k
        for i in wings.indices {
            wings[i].tips = wings[i].tips.map { $0 * k }
            wings[i].strutEnd *= k; wings[i].flank *= k; wings[i].propEnd *= k
        }
        for i in legs.indices { legs[i].ball *= k }
        for i in chains.indices { chains[i].end *= k }
        for c in coats where meshes {
            for (part, mesh) in [c.hide, c.film, c.vane].enumerated() {
                let lengths = part == 1 ? [0, 1, 2, 14, 15, 16, 20] : [0, 1, 2, 20, 21, 22]
                for i in stride(from: 0, to: mesh.data.count, by: Mesh.width) { for o in lengths { mesh.data[i + o] *= k } }
            }
        }
    }
}

private func linePoint(_ p: [V3], _ t: Float) -> V3 {
    let x = clamp(t) * Float(p.count - 1), i = min(p.count - 2, Int(x))
    return mix(p[i], p[i + 1], x - Float(i))
}
private func curve(_ p: [V3], _ n: Int) -> [V3] {
    guard p.count > 2 else { return (0...n).map { linePoint(p, Float($0) / Float(n)) } }
    return (0...n).map { k in
        let x = Float(k) / Float(n) * Float(p.count - 1), i = min(p.count - 2, Int(x)), t = x - Float(i)
        let a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(p.count - 1, i + 2)]
        let e = 2 * b + (c - a) * t
        let f = (2 * a - 5 * b + 4 * c - d) * (t * t)
        let g = (3 * b - a - 3 * c + d) * (t * t * t)
        return 0.5 * (e + f + g)
    }
}
private func lineValue(_ p: [Float], _ t: Float) -> Float {
    let x = clamp(t) * Float(p.count - 1), i = min(p.count - 2, Int(x))
    return mix(p[i], p[i + 1], x - Float(i))
}

private struct FlyerWingPlan {
    var shoulder: V3, elbow: V3, wrist: V3
    var fingers: [[V3]]
    var thumb: [V3]
    var body: [(V3, Int)]
    var front: V3
    var radius: Float
    var scallop: Float
    var strutEnd: V3
}

private typealias Rail = (Float) -> (V3, Int, Int, Float)

private func film(_ mesh: Mesh, _ a: Rail, _ b: Rail, _ nu: Int, _ nv: Int, panel: Float, scallop: Float, strut: Int, slack: Float, look: (V3, Float, Float) -> (V3, Float)) {
    mesh.grid(nu, nv) { i, j in
        let u = Float(i) / Float(nu), v = powf(Float(j) / Float(nv), 0.85)
        let w = v * (1 - scallop * powf(4 * u * (1 - u), 0.8))
        let p = a(w), q = b(w)
        let (tint, thick) = look(mix(p.0, q.0, u), u, v)
        let at = UInt32(mesh.count)
        mesh.data += [p.0.x, p.0.y, p.0.z, 0, 1, 0, tint.x, tint.y, tint.z, thick,
                      Float(p.1 + p.2 * 128), p.3, Float(q.1 + q.2 * 128), q.3,
                      q.0.x, q.0.y, q.0.z, u, w, panel, simd_distance(p.0, q.0) * slack, Float(strut), v, 0]
        return at
    }
}

private func leatherWing(_ m: Model, _ clay: Clay, _ plan: FlyerWingPlan, side s: Float, root: Int, tones: (V3, V3), bone: Look, claw: Look, lods: Int) {
    let r = m.rig
    func f(_ v: V3) -> V3 { flip(v, s) }
    var w = FlyerWing(side: s)
    w.hum = r.bone(root, f(plan.shoulder))
    w.fore = r.bone(w.hum, f(plan.elbow))
    w.hand = r.bone(w.fore, f(plan.wrist))
    func yaw(_ a: V3, _ b: V3) -> Float { atan2f(-(b.z - a.z), b.x - a.x) }
    w.yawHum = yaw(plan.shoulder, plan.elbow)
    w.yawFore = yaw(plan.elbow, plan.wrist)
    for p in plan.fingers {
        w.fingers.append(r.chain(w.hand, [f(plan.wrist), f(p[1]), f(p[2])]))
        w.yawFinger.append(yaw(p[0], p[3]))
        w.tips.append(f(p[3]))
    }
    w.strut = r.bone(w.hum, f(plan.elbow))
    w.prop = r.bone(root, f(plan.front))
    w.strutEnd = f(plan.strutEnd)
    w.flank = f(plan.body.last!.0)
    w.flankBone = plan.body.last!.1
    w.propEnd = f(plan.wrist + V3(0, 0, plan.radius * 0.3))
    w.thumb = [r.bone(w.hand, f(plan.thumb[0]))]
    let R = plan.radius
    clay.tag = 1
    clay.ball(f(mix(plan.shoulder, plan.elbow, 0.06)), V3(1.35, 1.25, 1.5) * R, w.hum, k: R)
    clay.limb(f(plan.shoulder), f(plan.elbow), R * 1.12, R * 0.62, (root, w.hum, w.fore), bulge: R * 0.16, k: R * 0.6)
    clay.limb(f(mix(plan.shoulder, plan.elbow, 0.2) - V3(0, 0, R * 0.62)), f(mix(plan.shoulder, plan.elbow, 0.92) - V3(0, 0, R * 0.25)), R * 0.6, R * 0.3, (w.hum, w.hum, w.hum), bulge: R * 0.16, k: R * 0.35)
    clay.limb(f(mix(plan.shoulder, plan.elbow, 0.12) + V3(0, R * 0.2, R * 0.55)), f(mix(plan.elbow, plan.wrist, 0.12) + V3(0, 0, R * 0.2)), R * 0.5, R * 0.22, (w.hum, w.hum, w.fore), bulge: R * 0.22, k: R * 0.3)
    clay.ball(f(plan.elbow - V3(0, 0, R * 0.18)), V3(0.62, 0.55, 0.62) * R, w.fore, k: R * 0.3)
    clay.limb(f(plan.elbow), f(plan.wrist), R * 0.5, R * 0.34, (w.hum, w.fore, w.hand), bulge: R * 0.04, k: R * 0.35)
    clay.limb(f(mix(plan.elbow, plan.wrist, 0.03) + V3(R * 0.1, R * 0.12, R * 0.22)), f(mix(plan.elbow, plan.wrist, 0.7)), R * 0.42, R * 0.12, (w.fore, w.fore, w.fore), bulge: R * 0.17, k: R * 0.25)
    clay.limb(f(mix(plan.elbow, plan.wrist, 0.05) - V3(0, R * 0.16, R * 0.12)), f(mix(plan.elbow, plan.wrist, 0.8) - V3(0, R * 0.12, 0)), R * 0.34, R * 0.09, (w.fore, w.fore, w.fore), bulge: R * 0.12, k: R * 0.2)
    clay.ball(f(plan.wrist), V3(0.5, 0.42, 0.52) * R, w.hand, k: R * 0.3)
    for (k, p) in plan.fingers.enumerated() {
        clay.limb(f(plan.wrist), f(mix(plan.wrist, p[1], min(0.3, R * 1.6 / simd_distance(plan.wrist, p[1])))), R * 0.34, R * 0.2, (w.hand, w.fingers[k][0], w.fingers[k][0]), k: R * 0.2)
    }
    clay.limb(f(plan.wrist), f(plan.thumb[0]), R * 0.3, R * 0.24, (w.hand, w.hand, w.thumb[0]), k: R * 0.2)
    clay.limb(f(plan.thumb[0]), f(plan.thumb[1]), R * 0.25, R * 0.17, (w.hand, w.thumb[0], w.thumb[0]), bulge: R * 0.04, k: R * 0.15)

    for lod in 0..<lods {
        let mesh = m.coats[lod].hide, skin = m.coats[lod].film
        let rings = [30, 14, 7, 4][lod], sides = [12, 8, 5, 3][lod]
        for (k, p) in plan.fingers.enumerated() {
            let path = curve(p.map { f($0) }, rings)
            let ids = w.fingers[k]
            let lens = [simd_distance(p[0], p[1]), simd_distance(p[1], p[2]), simd_distance(p[2], p[3])]
            let total = lens.reduce(0, +)
            let thick: Float = [1.0, 0.86, 0.8, 0.8][k]
            func joint(_ t: Float) -> Float {
                var knob: Float = 0
                for (c, h) in [(lens[0] / total, Float(0.34)), ((lens[0] + lens[1]) / total, 0.3), (0.0, 0.2)] { knob += h * expf(-powf((t - c) * total / (R * 0.42), 2)) }
                return knob
            }
            func bindAt(_ t: Float) -> Bind {
                let d = t * total
                if d < lens[0] * 0.5 { return Bind(ids[0]) }
                if d < lens[0] + lens[1] * 0.5 {
                    return Bind(ids[0], ids[1], ramp(lens[0] - R * 0.8, lens[0] + R * 0.8, d))
                }
                return Bind(ids[1], ids[2], ramp(lens[0] + lens[1] - R * 0.7, lens[0] + lens[1] + R * 0.7, d))
            }
            let widths = (0...rings).map { i -> Float in
                let t = Float(i) / Float(rings)
                let base = R * thick * mix(0.27, 0.045, powf(t, 0.72))
                return max(base * (1 + joint(t)), [0, 0.012, 0.03, 0.06][lod] * m.scale)
            }
            mesh.tube(path, widths, sides, flat: 0.86, bind: { bindAt(Float($0) / Float(rings)) }, look: { i, _, q in
                let t = Float(i) / Float(rings)
                return bone.toned((0.8 + 0.5 * noise(q * 5 / m.scale) + 0.35 * joint(t)) * [1, 0.72, 0.5, 0.45][lod])
            })
        }
        if lod < 3 {
            let tip = f(plan.thumb[1]), dir = unit(tip - f(plan.thumb[0]))
            let hook = (0...8).map { i -> V3 in
                let t = Float(i) / 8
                return tip - dir * R * 0.05 + dir * (t * R * 1.05) + V3(0, -R * 0.85 * t * t, 0)
            }
            mesh.tube(hook, (0...8).map { R * 0.16 * powf(1 - Float($0) / 8.3, 0.7) }, [12, 7, 4][lod], bind: { _ in Bind(w.thumb[0]) }, look: { i, _, _ in claw.toned(1.1 - Float(i) * 0.05) })
        }
        let nu = [16, 8, 8, 4][lod], nv = [30, 14, 14, 7][lod]
        func finger(_ k: Int) -> Rail {
            let p = plan.fingers[k], ids = w.fingers[k]
            let points = curve(p.map { f($0) }, 60)
            let lens = [simd_distance(p[0], p[1]), simd_distance(p[1], p[2]), simd_distance(p[2], p[3])]
            let total = lens.reduce(0, +)
            return { v in
                let q = linePoint(points, v * 0.99), d = v * total
                if d < lens[0] + lens[1] * 0.5 { return (q, ids[0], ids[1], 1 - ramp(lens[0] - R * 0.8, lens[0] + R * 0.8, d)) }
                return (q, ids[1], ids[2], 1 - ramp(lens[0] + lens[1] - R * 0.7, lens[0] + lens[1] + R * 0.7, d))
            }
        }
        let strut: Rail = { v in (mix(f(plan.elbow), f(plan.strutEnd), v), w.strut, w.strut, 1) }
        let body: Rail = { v in
            let n = plan.body.count, x = v * Float(n - 1), i = min(n - 2, Int(x)), t = x - Float(i)
            return (mix(f(plan.body[i].0), f(plan.body[i + 1].0), t), plan.body[i].1, plan.body[i + 1].1, 1 - ramp(0, 1, t))
        }
        let split = simd_distance(plan.shoulder, plan.elbow) / (simd_distance(plan.shoulder, plan.elbow) + simd_distance(plan.elbow, plan.wrist))
        let prop: Rail = { v in (mix(f(plan.front), w.propEnd, v) - V3(0, 0, sinf(v * .pi) * R * 0.5), w.prop, w.prop, 1) }
        let arm: Rail = { v in
            if v < split { return (mix(f(plan.shoulder), f(plan.elbow), v / split) , w.hum, w.fore, 1 - 0.5 * ramp(0.85, 1, v / split)) }
            return (mix(f(plan.elbow), f(plan.wrist), (v - split) / (1 - split)), w.fore, w.hum, 0.5 + 0.5 * ramp(0, 0.15, (v - split) / (1 - split)))
        }
        func tone(_ p: V3, _ u: Float, _ v: Float) -> (V3, Float) {
            let n = cloudy(p * 0.9 / m.scale + s * 7)
            let edge = powf(abs(u * 2 - 1), 3)
            return (mix(tones.0, tones.1, clamp(n * 1.3 - 0.15 + (1 - edge) * 0.15)), clamp(0.24 + 0.5 * edge + 0.42 * (1 - v) + (n - 0.5) * 0.4))
        }
        let offset: Float = s > 0 ? 0 : 8
        for k in 0..<(plan.fingers.count - 1) {
            film(skin, finger(k), finger(k + 1), nu, nv, panel: Float(k) + offset, scallop: plan.scallop, strut: w.strut, slack: 1.02, look: tone)
        }
        film(skin, finger(plan.fingers.count - 1), strut, nu, nv, panel: 3 + offset, scallop: plan.scallop * 0.8, strut: w.strut, slack: 1.03, look: tone)
        film(skin, strut, body, nu, nv, panel: 4 + offset, scallop: plan.scallop, strut: w.strut, slack: 1.05, look: tone)
        film(skin, prop, arm, max(2, nu / 2), nv, panel: 5 + offset, scallop: 0, strut: w.strut, slack: 1.0, look: tone)
    }
    m.wings.append(w)
}

private struct LegPlan {
    var hip: V3, knee: V3, ankle: V3, ball: V3
    var thick: Float
    var toes: [(Float, Float)]
    var toeSize: Float
    var clawSize: Float
    var hind: Bool
}

private func scalyLeg(_ m: Model, _ clay: Clay, _ plan: LegPlan, side s: Float, root: Int, skin: Look, claw: Look, lods: Int) {
    let r = m.rig, T = plan.thick
    func f(_ v: V3) -> V3 { flip(v, s) }
    var l = Leg(side: s)
    l.upper = r.bone(root, f(plan.hip))
    l.lower = r.bone(l.upper, f(plan.knee))
    l.foot = r.bone(l.lower, f(plan.ankle))
    l.ball = f(plan.ball)
    l.front = !plan.hind
    let mid = (plan.hip + plan.ankle) / 2
    l.knee = unit(f(plan.knee - mid))
    clay.tag = 2
    let back = plan.hind ? V3(0, 0, -1) : V3(0, 0, 1)
    clay.limb(f(plan.hip), f(plan.knee), T, T * 0.56, (root, l.upper, l.lower), bulge: T * 0.14, flat: V2(0.82, 1.1), k: T * 0.5)
    clay.limb(f(mix(plan.hip, plan.knee, 0.1) + back * T * 0.42), f(mix(plan.hip, plan.knee, 0.95) + back * T * 0.18), T * 0.62, T * 0.26, (l.upper, l.upper, l.upper), bulge: T * 0.14, k: T * 0.3)
    clay.limb(f(mix(plan.hip, plan.knee, 0.15) - back * T * 0.4), f(plan.knee - back * T * 0.2), T * 0.5, T * 0.3, (l.upper, l.upper, l.upper), bulge: T * 0.1, k: T * 0.25)
    clay.ball(f(plan.knee - back * T * 0.1), V3(0.46, 0.46, 0.46) * T, l.lower, k: T * 0.25)
    clay.limb(f(plan.knee), f(plan.ankle), T * 0.44, T * 0.27, (l.upper, l.lower, l.foot), k: T * 0.25)
    clay.limb(f(mix(plan.knee, plan.ankle, 0.04) + back * T * 0.22), f(mix(plan.knee, plan.ankle, 0.72) + back * T * 0.1), T * 0.36, T * 0.1, (l.lower, l.lower, l.lower), bulge: T * 0.14, k: T * 0.18)
    clay.limb(f(mix(plan.knee, plan.ankle, 0.6) + back * T * 0.17), f(plan.ankle + back * T * 0.2), T * 0.11, T * 0.13, (l.lower, l.lower, l.foot), k: T * 0.1)
    clay.ball(f(plan.ankle), V3(0.32, 0.32, 0.34) * T, l.foot, k: T * 0.15)
    let ballUp = plan.ball + V3(0, plan.toeSize * 0.75, 0)
    clay.limb(f(plan.ankle), f(ballUp), T * 0.27, T * 0.3, (l.lower, l.foot, l.foot), flat: V2(1.15, 0.9), k: T * 0.15)
    for (k, toe) in plan.toes.enumerated() {
        let dir = V3(sinf(toe.0), 0, cosf(toe.0)), t = plan.toeSize
        let base = plan.ball + V3(sinf(toe.0) * T * 0.16, t * 0.8, 0)
        let mid = base + dir * toe.1 * 0.5 + V3(0, t * 0.25, 0), end = base + dir * toe.1 - V3(0, t * 0.22, 0)
        let b0 = r.bone(l.foot, f(base)), b1 = r.bone(b0, f(mid))
        l.toes.append([b0, b1])
        clay.limb(f(base), f(mid), t * 0.86, t * 0.72, (l.foot, b0, b1), k: t * 0.4)
        clay.limb(f(mid), f(end), t * 0.78, t * 0.55, (b0, b1, b1), k: t * 0.25)
        clay.ball(f(mix(base, mid, 0.9) - V3(0, t * 0.25, 0)), V3(0.7, 0.5, 0.75) * t, b0, k: t * 0.25)
        clay.ball(f(end - V3(0, t * 0.12, 0)), V3(0.62, 0.45, 0.6) * t, b1, k: t * 0.2)
        for lod in 0..<min(3, lods) {
            let c = plan.clawSize * (k == 0 ? 1.15 : 1)
            let path = (0...8).map { i -> V3 in
                let q = Float(i) / 8
                return f(end + dir * (q * c - t * 0.15) + V3(0, t * 0.22 + c * (0.2 * q - 0.62 * q * q), 0))
            }
            m.coats[lod].hide.tube(path, (0...8).map { t * 0.46 * powf(1 - Float($0) / 8.3, 0.65) }, [12, 6, 4][lod], flat: 0.72, bind: { _ in Bind(b1) }, look: { i, _, q in claw.toned(0.75 + Float(i) * 0.09 + 0.25 * noise(q * 30)) })
        }
    }
    m.legs.append(l)
}

private func eyeball(_ m: Model, _ mesh: Mesh, _ c: V3, _ gaze: V3, _ r: Float, bone: Int, lid: Int, look: Look, skin: Look, lod: Int, code: Float, open: Float = 0.5) {
    let g = unit(gaze), x = unit(simd_cross(ey, g)), y = simd_cross(g, x)
    let nu = [28, 12, 6][lod], nv = [16, 6, 3][lod]
    var iris = look
    iris.kind = Kind.eye
    iris.relief = code
    mesh.grid(nu, nv, ring: true, turned: true) { i, j in
        let a = Float(i) / Float(nu) * 2 * .pi, b = Float(j) / Float(nv) * 1.75
        let d = x * cosf(a) * sinf(b) + y * sinf(a) * sinf(b)
        let cornea: Float = 1 + 0.07 * ramp(0.75, 0.0, b)
        let n = unit(g * cosf(b) + d)
        return mesh.add(c + (g * cosf(b) + d) * r * cornea, n, Bind(bone), iris, ao: 1 - 0.6 * ramp(0.5, 1.3, b), uv: V2(cosf(a), sinf(a)) * b * (code == 1 ? 0.86 : 1))
    }
    guard lod < 2 else { return }
    let un = [22, 10][lod], vn = [7, 4][lod]
    for top in [Float(1), -1] {
        mesh.grid(un, vn, turned: top < 0) { i, j in
            let s = Float(i) / Float(un) * 2 - 1, v = Float(j) / Float(vn)
            let across = s * 1.5
            let edge = open * cosf(s * 1.45)
            let e = top * mix(edge, 1.45, v)
            let q = unit(x * sinf(across) + (y * sinf(e) + g * cosf(e)) * cosf(across))
            let lip: Float = j == 0 ? 1.03 : 1.09 + 0.05 * sinf(v * 9)
            let fold = skin.toned(0.55 + 0.5 * v + 0.2 * noise(q * 14))
            var l = fold
            l.gloss = j < 2 ? 0.9 : 0.1
            return mesh.add(c + q * r * lip, j == 0 ? unit(y * -top + q * 0.4) : q, Bind(top > 0 ? lid : bone), l, ao: 0.75)
        }
    }
}

private func tooth(_ mesh: Mesh, _ root: V3, _ dir: V3, _ back: V3, _ length: Float, _ width: Float, _ bone: Int, _ look: Look, lod: Int) {
    let n = lod == 0 ? 7 : 3
    let path = (0...n).map { i -> V3 in let t = Float(i) / Float(n); return root + dir * length * t + back * length * 0.28 * t * t }
    mesh.tube(path, (0...n).map { width * powf(1 - Float($0) / (Float(n) + 0.25), 0.62) }, lod == 0 ? 8 : 4, flat: 0.72, up: back, bind: { _ in Bind(bone) }, look: { i, _, q in
        let t = Float(i) / Float(n)
        return look.tinted(V3(0.13, 0.075, 0.035), (1 - ramp(0, 0.55, t)) * 0.8 + 0.25 * noise(q * 60)).toned(0.9)
    }, ao: 0.85)
}

private func plate(_ mesh: Mesh, _ at: V3, _ normal: V3, _ back: V3, _ length: Float, _ width: Float, _ height: Float, _ bind: Bind, _ look: Look, lod: Int, seed: Float) {
    let n = unit(normal), d = across(back, n), x = simd_cross(d, n)
    let nu = lod == 0 ? 8 : 4, nv = lod == 0 ? 8 : 4
    func point(_ u: Float, _ v: Float) -> V3 {
        let half = width * 0.5 * powf(max(0, 1 - powf(abs(v * 2 - 0.9) / 1.12, 2.6)), 0.5)
        let ridge = powf(max(0, 1 - abs(u)), 0.75)
        let rise = height * ridge * (0.22 + 0.78 * ramp(0, 0.72, v) * (1 - 0.75 * ramp(0.78, 1, v)))
        let chip = (noise(V3(u * 2.2, v * 3, seed)) - 0.5) * height * 0.32
        return at + x * u * half + d * (v - 0.42) * length + n * (rise + chip - height * 0.16)
    }
    mesh.grid(nu, nv) { i, j in
        let u = Float(i) / Float(nu) * 2 - 1, v = Float(j) / Float(nv)
        let p = point(u, v), e: Float = 0.04
        let g = unit(simd_cross(point(u, v + e) - point(u, v - e), point(u + e, v) - point(u - e, v)))
        let worn = ramp(0.62, 1, 1 - abs(u)) * 0.55
        return mesh.add(p, simd_dot(g, n) < 0 ? -g : g, bind, look.toned(0.72 + 0.5 * noise(p * 9 + seed)).tinted(V3(0.24, 0.205, 0.16), worn * (0.3 + 0.5 * noise(p * 21))), ao: mix(0.4, 1, ramp(0, 0.5, 1 - abs(u))))
    }
}

private func dragon(_ bare: Bool = false) -> Model {
    let m = Model(), r = m.rig, clay = Clay()
    m.span = 25; m.stand = 2.42; m.scale = 1; m.girth = 1.15
    m.coats = (0..<4).map { _ in Coat() }
    m.root = r.bone(-1, .zero)
    m.pelvis = r.bone(m.root, V3(0, 0.1, -1.3))
    m.mid = r.bone(m.root, V3(0, 0.05, -0.9))
    m.chest = r.bone(m.mid, V3(0, 0.05, 0.1))
    let neckLine: [V3] = [V3(0, 0.28, 1.65), V3(0, 0.48, 2.12), V3(0, 0.64, 2.58), V3(0, 0.76, 3.02), V3(0, 0.85, 3.44), V3(0, 0.92, 3.84)]
    m.neck = r.chain(m.chest, neckLine)
    let H = V3(0, 0.96, 4.24)
    func nape(_ z: Float) -> Float {
        let line = neckLine + [H]
        for i in 0..<(line.count - 1) where z < line[i + 1].z { return mix(line[i].y, line[i + 1].y, clamp((z - line[i].z) / (line[i + 1].z - line[i].z))) }
        return H.y
    }
    m.crown = H
    m.head = r.bone(m.neck.last!, H)
    m.jaw = r.bone(m.head, H + V3(0, -0.13, 0.27))
    m.tongue = r.chain(m.jaw, [H + V3(0, -0.24, 0.55), H + V3(0, -0.25, 0.85), H + V3(0, -0.255, 1.12)])
    let tailLine = (0..<13).map { i -> V3 in let t = Float(i) / 12; return V3(0, mix(0.16, -0.05, t), mix(-2.75, -11.2, t)) }
    m.tail = r.chain(m.pelvis, Array(tailLine.dropLast()))
    m.tailEnd = tailLine.last!
    for s in [Float(1), -1] {
        let c = H + V3(s * 0.232, 0.13, 0.80)
        m.eyes.append(r.bone(m.head, c))
        m.lids.append(r.bone(m.head, c))
        m.lidAxis.append(unit(simd_cross(ey, V3(s * 0.88, 0.16, 0.45))))
    }
    m.mouth = H + V3(0, -0.2, 1.62)
    m.shut = 0.13; m.gape = 0.62

    clay.tag = 0
    let P = m.pelvis, M = m.mid, C = m.chest, R = m.root
    clay.limb(V3(0, 0.12, -2.95), V3(0, 0.12, -2.1), 0.42, 0.60, (m.tail[0], P, P), flat: V2(0.95, 1.06), k: 0.2)
    clay.limb(V3(0, 0.12, -2.1), V3(0, 0.06, -1.0), 0.60, 0.60, (P, P, M), flat: V2(0.94, 1.06), k: 0.2)
    clay.limb(V3(0, 0.06, -1.0), V3(0, -0.14, 0.1), 0.62, 0.95, (P, M, C), flat: V2(0.92, 1.08), k: 0.2)
    clay.limb(V3(0, -0.14, 0.1), V3(0, -0.20, 1.0), 0.95, 1.06, (M, C, C), flat: V2(0.88, 1.14), k: 0.2)
    clay.limb(V3(0, -0.20, 1.0), V3(0, 0.24, 1.75), 1.06, 0.90, (C, C, m.neck[0]), flat: V2(0.84, 1.10), k: 0.2)
    clay.limb(V3(0, -1.26, 1.50), V3(0, -0.98, -0.35), 0.21, 0.13, (C, C, M), k: 0.4)
    for (k, a) in neckLine.enumerated() {
        let count = neckLine.count, b = k + 1 < count ? neckLine[k + 1] : H + V3(0, 0.0, 0.16)
        let t0 = Float(k) / Float(count), t1 = Float(k + 1) / Float(count)
        let w: (Float) -> Float = { lineValue([0.90, 0.72, 0.57, 0.46, 0.38, 0.33, 0.30], $0) }
        let ids = (k == 0 ? C : m.neck[k - 1], m.neck[k], k + 1 < count ? m.neck[k + 1] : m.head)
        clay.limb(a, b, w(t0), w(t1), ids, flat: V2(0.78, 1.12), k: 0.16)
        for s in [Float(1), -1] {
            let r0 = w(t0), r1 = w(t1)
            clay.limb(a + V3(s * 0.40 * r0, 0.58 * r0, 0), b + V3(s * 0.40 * r1, 0.58 * r1, 0), 0.42 * r0, 0.42 * r1, ids, k: 0.10)
            clay.limb(a + V3(s * 0.54 * r0, -0.28 * r0, 0), b + V3(s * 0.54 * r1, -0.28 * r1, 0), 0.40 * r0, 0.40 * r1, ids, k: 0.12)
        }
        clay.limb(a - V3(0, 0.96 * w(t0), 0), b - V3(0, 0.90 * w(t1), 0), 0.26 * w(t0), 0.28 * w(t1), ids, bulge: 0.012, flat: V2(0.7, 1.2), k: 0.16)
    }
    for k in 0..<12 {
        let t0 = Float(k) / 12, t1 = Float(k + 1) / 12
        let w: (Float) -> Float = { mix(0.64, 0.038, powf($0, 0.56)) }
        let ids = (k == 0 ? P : m.tail[k - 1], m.tail[k], m.tail[min(11, k + 1)])
        clay.limb(tailLine[k], tailLine[k + 1], w(t0), w(t1), ids, flat: V2(0.92, 1.08), k: 0.12)
        if k < 10 { for s in [Float(1), -1] {
            clay.limb(tailLine[k] + V3(s * w(t0) * 0.5, 0.04, 0), tailLine[k + 1] + V3(s * w(t1) * 0.5, 0.03, 0), w(t0) * 0.62, w(t1) * 0.55, ids, k: 0.08)
        } }
    }
    for k in 0..<9 {
        let z = mix(-2.4, 1.6, Float(k) / 9), z1 = mix(-2.4, 1.6, Float(k + 1) / 9)
        let y: (Float) -> Float = { lineValue([0.70, 0.68, 0.68, 0.80, 0.92, 0.88], ($0 + 2.4) / 4) }
        let bone = z < -1.4 ? P : z < -0.1 ? M : C
        clay.limb(V3(0, y(z), z), V3(0, y(z1), z1), 0.13, 0.13, (bone, bone, bone), bulge: 0.02, k: 0.14)
    }
    for s in [Float(1), -1] {
        clay.ball(V3(s * 0.56, -0.66, 0.92), V3(0.52, 0.60, 1.0), C, along: V3(s * -0.12, 0.1, 1), k: 0.14)
        clay.limb(V3(s * 0.74, -0.42, 1.05), V3(s * 1.50, 0.62, 0.78), 0.42, 0.25, (C, C, C), bulge: 0.07, k: 0.2)
        clay.ball(V3(s * 0.74, 0.60, 0.72), V3(0.44, 0.40, 0.82), C, along: V3(s * 0.1, 0.25, 1), k: 0.16)
        clay.limb(V3(s * 0.5, 0.42, -0.9), V3(s * 0.95, 0.70, 0.55), 0.17, 0.2, (M, C, C), bulge: 0.05, k: 0.18)
        clay.limb(V3(s * 0.36, 0.78, 1.5), V3(s * 0.2, 0.92, 2.5), 0.22, 0.14, (C, C, m.neck[0]), bulge: 0.04, k: 0.16)
        clay.ball(V3(s * 0.82, -0.34, 1.28), V3(0.38, 0.60, 0.48), C, k: 0.16)
        clay.ball(V3(s * 0.62, -0.12, -1.92), V3(0.42, 0.66, 0.74), P, along: V3(0, -0.25, 1), k: 0.16)
        clay.ball(V3(s * 0.30, 0.60, -1.95), V3(0.13, 0.13, 0.44), P, along: V3(s * 0.12, 0.05, 1), k: 0.12)
        clay.limb(V3(s * 0.42, 0.0, -2.2), V3(s * 0.20, 0.08, -4.4), 0.32, 0.15, (P, m.tail[0], m.tail[2]), bulge: 0.03, k: 0.14)
        clay.limb(V3(s * 0.40, -0.42, -1.5), V3(s * 0.45, -0.62, 0.3), 0.18, 0.2, (P, M, C), k: 0.2)
    }

    let hide = Look(tint: V3(0.10, 0.082, 0.062), rough: 0.58, relief: 1, density: 0.1, plain: 0)
    let horn = Look(tint: V3(0.105, 0.085, 0.062), rough: 0.5, relief: 0.30, density: 1, plain: 1, kind: Kind.horn)
    let claw = Look(tint: V3(0.055, 0.046, 0.038), rough: 0.34, relief: 0.2, kind: Kind.horn)
    let ivory = Look(tint: V3(0.42, 0.33, 0.20), rough: 0.30, relief: 0.05, kind: Kind.horn)

    for s in [Float(1), -1] {
        scalyLeg(m, clay, LegPlan(hip: V3(0.86, -0.46, 1.22), knee: V3(1.50, -1.10, 0.48), ankle: V3(1.34, -1.92, 1.14), ball: V3(1.40, -2.40, 1.44), thick: 0.50, toes: [(0.10, 0.52), (0.52, 0.48), (-0.36, 0.48), (1.05, 0.38)], toeSize: 0.150, clawSize: 0.34, hind: false), side: s, root: C, skin: hide, claw: claw, lods: 4)
        scalyLeg(m, clay, LegPlan(hip: V3(0.68, -0.18, -1.92), knee: V3(1.44, -0.92, -1.00), ankle: V3(1.22, -1.68, -2.22), ball: V3(1.30, -2.40, -1.74), thick: 0.66, toes: [(0.10, 0.60), (0.46, 0.56), (-0.30, 0.54), (-0.80, 0.40)], toeSize: 0.165, clawSize: 0.38, hind: true), side: s, root: P, skin: hide, claw: claw, lods: 4)
    }
    let W = V3(5.05, 0.98, 1.55)
    let plan = FlyerWingPlan(
        shoulder: V3(0.88, 0.78, 0.80), elbow: V3(2.75, 0.86, -0.25), wrist: W,
        fingers: [
            [W, V3(7.9, 0.98, 1.72), V3(10.3, 0.98, 1.08), V3(12.4, 0.98, -0.20)],
            [W, V3(7.4, 0.98, 0.25), V3(9.35, 0.98, -1.35), V3(10.75, 0.98, -3.45)],
            [W, V3(6.45, 0.98, -0.85), V3(7.35, 0.98, -2.75), V3(7.75, 0.98, -4.75)],
            [W, V3(5.25, 0.98, -1.05), V3(5.05, 0.98, -2.95), V3(4.75, 0.98, -4.70)],
        ],
        thumb: [V3(5.28, 1.02, 1.85), V3(5.48, 1.02, 2.22)],
        body: [(V3(0.78, 0.62, 0.30), C), (V3(0.62, 0.50, -0.8), M), (V3(0.56, 0.42, -2.0), P), (V3(0.42, 0.30, -3.1), m.tail[0])],
        front: V3(0.56, 0.80, 1.95), radius: 0.40, scallop: 0.17, strutEnd: V3(2.45, 0.70, -4.25))
    for s in [Float(1), -1] {
        leatherWing(m, clay, plan, side: s, root: C, tones: (V3(0.036, 0.029, 0.026), V3(0.066, 0.050, 0.042)), bone: Look(tint: V3(0.092, 0.074, 0.058), rough: 0.55, relief: 0.55, density: 0.75, plain: 0.35), claw: claw, lods: 4)
    }

    clay.group = 1
    clay.tag = 3
    let h: (Float, Float, Float) -> V3 = { H + V3($0, $1, $2) }
    let one = (m.head, m.head, m.head)
    clay.limb(h(0, 0.01, -0.12), h(0, 0.05, 0.62), 0.27, 0.25, (m.neck.last!, m.head, m.head), flat: V2(1.0, 0.92), k: 0.12)
    clay.limb(h(0, 0.045, 0.55), h(0, -0.02, 1.62), 0.245, 0.145, one, flat: V2(0.98, 0.78), k: 0.1)
    clay.limb(h(0, 0.20, 0.5), h(0, 0.085, 1.52), 0.075, 0.06, one, bulge: 0.012, k: 0.09)
    clay.ball(h(0, -0.035, 1.66), V3(0.135, 0.095, 0.12), m.head, k: 0.07)
    for s in [Float(1), -1] {
        clay.limb(h(s * 0.145, 0.265, 0.36), h(s * 0.205, 0.205, 1.0), 0.082, 0.052, one, bulge: 0.018, k: 0.05)
        clay.limb(h(s * 0.205, 0.205, 1.0), h(s * 0.1, 0.09, 1.45), 0.05, 0.028, one, k: 0.05)
        clay.ball(h(s * 0.085, 0.062, 1.60), V3(0.062, 0.05, 0.085), m.head, along: V3(s * 0.3, 0, 1), k: 0.045)
        clay.limb(h(s * 0.255, -0.02, 0.30), h(s * 0.205, 0.0, 1.0), 0.075, 0.042, one, bulge: 0.01, k: 0.06)
        clay.ball(h(s * 0.205, -0.02, 0.18), V3(0.125, 0.2, 0.26), m.head, k: 0.1)
        clay.limb(h(s * 0.225, -0.115, 0.50), h(s * 0.185, -0.125, 1.05), 0.05, 0.05, one, k: 0.05)
        clay.limb(h(s * 0.185, -0.125, 1.05), h(s * 0.115, -0.115, 1.60), 0.05, 0.045, one, bulge: 0.008, k: 0.05)
        clay.ball(h(s * 0.115, -0.125, 1.52), V3(0.045, 0.05, 0.075), m.head, k: 0.05)
        clay.tag = 5
        clay.ball(h(s * 0.262, 0.13, 0.81), V3(0.10, 0.088, 0.105), m.head, k: 0.05, cut: true)
        clay.limb(h(s * 0.150, 0.075, 1.63), h(s * 0.075, 0.055, 1.52), 0.022, 0.03, one, flat: V2(1, 1), k: 0.02, cut: true)
        clay.limb(h(s * 0.29, 0.075, 0.20), h(s * 0.2, 0.06, 0.22), 0.03, 0.02, one, k: 0.03, cut: true)
        clay.tag = 3
    }
    clay.tag = 4
    clay.limb(h(0, -0.27, 0.34), h(0, -0.25, 1.02), 0.17, 0.14, one, flat: V2(1.12, 1.0), k: 0.05, cut: true)
    clay.limb(h(0, -0.25, 1.02), h(0, -0.215, 1.66), 0.14, 0.085, one, flat: V2(1.12, 1.0), k: 0.04, cut: true)
    clay.limb(h(0, -0.23, -0.05), h(0, -0.24, 0.6), 0.09, 0.12, one, k: 0.05, cut: true)
    clay.group = 2
    clay.tag = 6
    let jj = (m.jaw, m.jaw, m.jaw)
    for s in [Float(1), -1] {
        clay.limb(h(s * 0.225, -0.13, 0.20), h(s * 0.205, -0.30, 0.62), 0.085, 0.085, (m.head, m.jaw, m.jaw), bulge: 0.02, flat: V2(0.7, 1.2), k: 0.07)
        clay.limb(h(s * 0.205, -0.30, 0.62), h(s * 0.155, -0.325, 1.12), 0.078, 0.066, jj, flat: V2(0.85, 1.15), k: 0.06)
        clay.limb(h(s * 0.155, -0.325, 1.12), h(s * 0.065, -0.31, 1.55), 0.066, 0.058, jj, flat: V2(0.9, 1.0), k: 0.06)
    }
    clay.limb(h(0, -0.385, 0.50), h(0, -0.36, 1.45), 0.09, 0.055, jj, flat: V2(1.7, 0.5), k: 0.08)
    clay.ball(h(0, -0.325, 1.52), V3(0.092, 0.055, 0.085), m.jaw, k: 0.06)
    clay.limb(h(0, -0.30, 0.10), h(0, -0.375, 0.62), 0.16, 0.10, (m.neck.last!, m.jaw, m.jaw), flat: V2(1.2, 0.7), k: 0.12)
    clay.tag = 0

    clay.bump = { p in
        var d: Float = 0
        if p.z > -1.2 && p.z < 1.2 && abs(p.x) < 1.05 && p.y < 0.55 {
            let mask = ramp(0.35, 0.6, abs(p.x)) * ramp(-1.2, -0.7, p.z) * ramp(1.15, 0.5, p.z) * ramp(-0.95, -0.55, p.y) * ramp(0.55, 0.2, p.y)
            d += 0.017 * mask * sinf((p.z + (p.y + 0.3) * 0.38) * 22)
        }
        let small = p.z > H.z - 0.5 && p.z < H.z + 2.1
        d += (cloudy(p * (small ? 16 : 3.4)) - 0.5) * (small ? 0.010 : 0.034)
        if !small && p.y > -0.9 { d += (noise(p * 9.5) - 0.5) * 0.012 }
        if p.z > 1.3 && p.z < H.z - 0.1 && abs(p.x) < 1.0 {
            let throat = ramp(0.05, -0.45, p.y - nape(p.z)), base = ramp(1.3, 1.8, p.z) * ramp(3.6, 2.2, p.z)
            d += throat * 0.016 * sinf(p.z * 25 + p.y * 3 + noise(p * 3) * 2)
            d += base * 0.030 * powf(abs(sinf((p.z + 0.22 * p.y) * 6.5 + noise(p * 1.7) * 2.2)), 0.6) * ramp(0.95, 0.4, p.y - nape(p.z))
        }
        for (c, w) in [(V3(1.02, -0.62, 0.86), Float(0.55)), (V3(0.92, -0.50, -1.50), 0.62), (V3(1.44, -1.05, 0.55), 0.34), (V3(1.36, -0.95, -1.05), 0.40), (V3(1.26, -1.75, -2.15), 0.32), (V3(1.34, -1.95, 1.10), 0.30)] {
            let q = V3(abs(p.x), p.y, p.z) - c, e = simd_length(q)
            if e < w { d += 0.022 * ramp(w, w * 0.3, e) * sinf((q.y + q.z * 0.45) * 30 + noise(p * 4) * 4) }
        }
        for (a, b, w) in [(V3(0.85, 0.30, 0.75), V3(1.02, -0.55, 0.0), Float(0.045)), (V3(0.95, 0.15, 0.95), V3(1.08, -0.72, 0.25), 0.04), (V3(-0.40, 1.0, 2.35), V3(-0.46, 0.40, 2.95), 0.035), (V3(-0.62, 0.25, -1.4), V3(-0.95, -0.55, -1.75), 0.04), (H + V3(-0.17, 0.33, 0.62), H + V3(-0.25, -0.02, 0.98), 0.02)] {
            let q = p - a, l = b - a, t = clamp(simd_dot(q, l) / simd_length_squared(l))
            let e = simd_length(q - l * t)
            if e < w * 2.4 { d += (-0.55 * expf(-powf(e / w, 2) * 2.2) + 0.32 * expf(-powf((e - w * 1.2) / (w * 0.45), 2))) * w * (0.6 + 0.4 * sinf(t * 3.1)) }
        }
        return d
    }

    let marks: [(V3, V3, Float)] = [(V3(0.85, 0.30, 0.75), V3(1.02, -0.55, 0.0), 0.05), (V3(0.95, 0.15, 0.95), V3(1.08, -0.72, 0.25), 0.045), (V3(-0.40, 1.0, 2.35), V3(-0.46, 0.40, 2.95), 0.04), (V3(-0.62, 0.25, -1.4), V3(-0.95, -0.55, -1.75), 0.045), (H + V3(-0.17, 0.33, 0.62), H + V3(-0.25, -0.02, 0.98), 0.024), (V3(0.30, 1.05, 3.2), V3(0.34, 0.60, 3.6), 0.03), (V3(0.4, -0.1, -4.2), V3(0.35, 0.3, -5.0), 0.035)]
    func paint(_ s: Clay.Spot) -> Look {
        let p = s.p
        let spine: Float
        if p.z > 1.6 { spine = nape(p.z) }
        else if p.z < -2.7 { spine = mix(0.16, -0.05, (-2.75 - p.z) / 8.5) }
        else { spine = 0 }
        let leg = p.y < -0.9
        let under = ramp(-0.05, -0.75, s.n.y) * (leg ? 0.35 : 1)
        let over = ramp(0.2, 0.9, s.n.y)
        let low = leg || s.tag == 1 ? 0 : ramp(-0.02, -0.62, p.y - spine + (cloudy(p * 1.1 + 9) - 0.5) * 0.5)
        let n = cloudy(p * 1.3), fine = noise(p * 6.5)
        var l = hide
        l.tint = mix(V3(0.118, 0.095, 0.070), V3(0.072, 0.061, 0.050), clamp(over * 0.8 + n * 0.7 - 0.25))
        l.tint *= 1 - 0.28 * over
        l.tint = mix(l.tint, V3(0.235, 0.182, 0.122), max(under * 0.85, low * 0.62))
        l.tint *= 0.78 + 0.45 * fine
        l.tint *= 1 + 0.35 * under
        l.tint *= leg ? 1 : mix(1.22, 0.50, over * ramp(0.62, 0.10, abs(p.x) + (n - 0.5) * 0.3))
        l = l.tinted(V3(0.115, 0.062, 0.036), ramp(0.52, 0.72, cloudy(p * 0.8 + 21)) * 0.5)
        l = l.tinted(V3(0.17, 0.165, 0.135), ramp(0.6, 0.78, cloudy(p * 2.1 + 5)) * over * 0.4)
        l.density = clamp(under * 0.0 + (leg ? 0.8 : 0.15) + (abs(p.x) > 1.2 && p.y > 0 ? 0.6 : 0) + ramp(2.0, 3.8, p.z) * 0.6)
        let pit = leg ? 0 : ramp(0.45, 0.8, abs(p.x)) * ramp(0.0, -0.5, s.n.y) * 0.8
        l.plain = clamp(pit + (1 - s.ao) * 0.7 + (p.z > 1.6 && p.y < spine - 0.3 ? 0.35 : 0))
        l.rough = 0.62 - 0.12 * over
        if s.tag == 3 || s.tag == 5 || s.tag == 6 || (p.z > H.z + 0.05) {
            let q = p - H
            l.density = 1
            l.plain = s.tag == 3 ? 0.12 : 0.3
            l.relief = 0.75
            l.tint = mix(V3(0.105, 0.086, 0.064), V3(0.066, 0.056, 0.046), clamp(over + n * 0.5 - 0.2)) * (0.75 + 0.5 * noise(p * 17))
            if s.tag == 6 { l = l.tinted(V3(0.19, 0.155, 0.11), ramp(-0.1, -0.7, s.n.y) * 0.8) }
            l = l.tinted(V3(0.035, 0.028, 0.024), ramp(1.25, 1.65, q.z) * 0.55)
            let rim: Float = abs(q.y + 0.155) < 0.03 && q.z > 0.45 ? 0.6 : 0
            l = l.tinted(V3(0.10, 0.045, 0.036), rim)
        }
        let inside = s.tag == 4 || (s.tag == 6 && s.n.y > 0.1 && p.z > H.z + 0.42 && abs(p.x) < lineValue([0.185, 0.165, 0.135, 0.075, 0.03], (p.z - H.z - 0.5) / 1.12) + (noise(p * 40) - 0.5) * 0.012)
        if inside {
            l = Look(tint: mix(V3(0.20, 0.062, 0.050), V3(0.075, 0.03, 0.028), noise(p * 7)), rough: 0.35, relief: 0.35, density: 0.9, plain: 1, gloss: 0.9, heat: ramp(H.z + 1.3, H.z + 0.2, p.z))
            l.heat = max(l.heat, 0.15)
        }
        if s.tag == 5 { l = l.toned(0.45); l.gloss = 0.3; l.plain = 0.8 }
        for (a, b, w) in marks {
            let q = p - a, d = b - a, t = clamp(simd_dot(q, d) / simd_length_squared(d))
            let e = simd_length(q - d * t) * (0.7 + 0.6 * noise(p * 14))
            let f = ramp(w * 1.5, w * 0.4, e)
            l = l.tinted(V3(0.29, 0.215, 0.17), f * 0.75)
            l.plain = max(l.plain, f * 0.8); l.relief *= 1 - f * 0.6; l.rough -= f * 0.1
        }
        return l
    }

    let steps: [(Float, Float, Float)] = [(0.036, 0.0125, 0.55), (0.085, 0.034, 0.55), (0.125, 0.055, 0.85), (0.42, 0.24, 0.62)]
    m.mark = clay.mark()
    guard !bare else { return m }
    DispatchQueue.concurrentPerform(iterations: 4) { lod in
        let mesh = m.coats[lod].hide
        let (big, small, thin) = steps[lod]
        let line = H.z - 0.06
        let body = clay.cast([0, 1], step: big, thin: thin) { $0.z < line + big }
        Clay.pour(body, into: mesh, paint: paint)
        let head = clay.cast([0, 1], step: small, thin: thin, shade: 0.5) { $0.z > line - small * 2 && $0.z > H.z - 1.9 }
        Clay.pour(head, into: mesh, paint: paint)
        Clay.pour(clay.cast([2], step: small, thin: thin, shade: 0.4), into: mesh, paint: paint)
        guard lod < 3 else { return }
        for (i, s) in [Float(1), -1].enumerated() {
            eyeball(m, mesh, r.joint[m.eyes[i]], V3(s * 0.88, 0.16, 0.45), 0.088, bone: m.eyes[i], lid: m.lids[i], look: Look(tint: s > 0 ? V3(0.52, 0.27, 0.05) : V3(0.40, 0.42, 0.40), rough: 0.05), skin: hide.toned(0.6), lod: lod, code: s > 0 ? 0 : 3)
        }
        var dice = Dice(state: 77)
        for s in [Float(1), -1] {
            for i in 0..<17 {
                let t = Float(i) / 16, z = mix(0.56, 1.60, t)
                let x = lineValue([0.205, 0.192, 0.172, 0.142, 0.092], t) * s
                let big = [Float(0.055), 0.07, 0.06, 0.09, 0.125, 0.10, 0.07, 0.06, 0.075, 0.06, 0.08, 0.14, 0.165, 0.12, 0.09, 0.08, 0.075][i] * dice.roll(0.82, 1.15)
                if (i == 7 && s > 0) || (i == 12 && s < 0) || i == 9 && s < 0 { continue }
                tooth(mesh, h(x, -0.140, z), unit(V3(s * 0.10, -1, 0.05)), V3(0, 0, -1), big, 0.0205 + big * 0.055, m.head, ivory, lod: lod)
                guard i < 16 else { continue }
                let low = [Float(0.05), 0.055, 0.075, 0.06, 0.07, 0.10, 0.08, 0.055, 0.06, 0.09, 0.07, 0.06, 0.085, 0.14, 0.115, 0.09][i] * dice.roll(0.8, 1.12)
                if (i == 4 && s > 0) || (i == 10 && s < 0) { continue }
                let zz = z - 0.04, xx = lineValue([0.205, 0.188, 0.165, 0.13, 0.062], t) * s
                tooth(mesh, h(xx, -0.262, zz), unit(V3(s * 0.16, 1, 0.08)), V3(0, 0, -1), low, 0.019 + low * 0.055, m.jaw, ivory, lod: lod)
            }
        }
        let wet = Look(tint: V3(0.23, 0.075, 0.062), rough: 0.3, relief: 0.4, density: 0.8, plain: 1, gloss: 1, heat: 0.4)
        let tongue = curve([h(0, -0.31, 0.40), h(0, -0.265, 0.62), h(0, -0.262, 0.9), h(0, -0.268, 1.12), h(0, -0.275, 1.34)], [18, 9, 4][lod])
        mesh.tube(tongue, tongue.indices.map { i in let t = Float(i) / Float(tongue.count - 1); return 0.036 * powf(max(0.02, 1 - powf(t, 3.2)), 0.5) }, [14, 8, 5][lod], flat: 2.3, bind: { i in
            let t = Float(i) / Float(tongue.count - 1) * 3
            return t < 1 ? Bind(m.tongue[0]) : t < 2 ? Bind(m.tongue[0], m.tongue[1], t - 1) : Bind(m.tongue[1], m.tongue[2], t - 2)
        }, look: { i, a, q in wet.toned((0.7 + 0.5 * noise(q * 22)) * (sinf(a) > 0.92 ? 0.6 : 1)) })
        for s in [Float(1), -1] {
            let cheek: Rail = { v in (h(s * mix(0.235, 0.20, v), mix(-0.09, -0.115, v), mix(0.30, 0.60, v)), m.head, m.head, 1) }
            let lower: Rail = { v in (h(s * mix(0.235, 0.215, v), mix(-0.17, -0.25, v), mix(0.30, 0.60, v)), m.jaw, m.jaw, 1) }
            film(m.coats[lod].film, cheek, lower, [8, 4, 2][lod], [8, 4, 2][lod], panel: 7, scallop: 0.25, strut: m.jaw, slack: 1) { p, _, _ in (V3(0.16, 0.055, 0.045) * (0.7 + 0.6 * noise(p * 20)), 0.95) }
        }
        horns(mesh, h, m.head, horn, lod)
        spines(m, mesh, body.0, neckLine, tailLine, H, lod)
    }
    return m
}

private func horns(_ mesh: Mesh, _ h: (Float, Float, Float) -> V3, _ head: Int, _ horn: Look, _ lod: Int) {
    let n = [46, 14, 5][lod], sides = [18, 9, 5][lod]
    func grow(_ path: [V3], _ width: Float, _ broken: Bool, _ seed: Float) {
        let c = curve(path, n)
        mesh.tube(c, c.indices.map { i in
            let t = Float(i) / Float(n)
            let ring = lod == 0 ? 0.05 * powf(abs(sinf((t * t * 8 + t * 30))), 0.6) * (1 - t) : 0
            let taper = broken ? mix(1, 0.72, t) * (i == n ? 0.05 : 1) : powf(max(0.004, 1 - t), 0.72)
            return width * taper * (1 + ring + 0.05 * (noise(c[i] * 9 + seed) - 0.5))
        }, sides, flat: 0.8, bind: { _ in Bind(head) }, look: { i, a, q in
            let t = Float(i) / Float(n)
            var l = horn.toned(0.5 + 0.7 * t + 0.4 * noise(q * V3(60, 60, 9) + seed))
            if broken && i >= n - 1 { l = l.tinted(V3(0.30, 0.25, 0.18), 0.7) }
            return l
        })
    }
    grow([h(0.175, 0.235, 0.20), h(0.27, 0.37, -0.10), h(0.37, 0.43, -0.45), h(0.45, 0.38, -0.80), h(0.49, 0.29, -1.08)], 0.088, false, 1)
    grow([h(-0.175, 0.235, 0.20), h(-0.27, 0.365, -0.08), h(-0.34, 0.415, -0.30)], 0.088, true, 2)
    for s in [Float(1), -1] {
        for i in 0..<4 {
            let t = Float(i)
            if s < 0 && i == 1 { continue }
            let at = h(s * (0.29 - t * 0.012), 0.10 - t * 0.095, 0.02 + t * 0.055)
            let out = V3(s * 0.55, 0.08 - t * 0.12, -1) * (0.27 - t * 0.045)
            let c = curve([at, at + out * 0.5 + V3(s * 0.02, 0.0, 0), at + out + V3(0, 0.02, 0)], max(3, n / 4))
            mesh.tube(c, c.indices.map { 0.034 * powf(max(0.004, 1 - Float($0) / Float(c.count - 1)), 0.7) }, max(4, sides / 2), bind: { _ in Bind(head) }, look: { i, _, q in horn.toned(0.6 + 0.4 * noise(q * 30) + Float(i) * 0.05) })
        }
        for i in 0..<7 {
            let t = Float(i) / 6
            plate(mesh, h(s * mix(0.155, 0.195, t), mix(0.335, 0.252, t), mix(0.36, 0.98, t)), V3(s * 0.35, 1, 0), V3(0, 0, -1), 0.105, 0.075, 0.04 - 0.012 * t, Bind(head), horn.toned(0.85), lod: lod, seed: t * 9 + s)
        }
    }
}

private func spines(_ m: Model, _ mesh: Mesh, _ skin: [Clay.Spot], _ neck: [V3], _ tail: [V3], _ H: V3, _ lod: Int) {
    var bins: [Int: [Clay.Spot]] = [:]
    for s in skin where s.n.y > 0.25 && s.tag != 1 && abs(s.p.x) < 0.8 { bins[Int((s.p.z + 12) * 8), default: []].append(s) }
    func land(_ x: Float, _ z: Float) -> Clay.Spot? {
        let k = Int((z + 12) * 8)
        var best: Clay.Spot?, low: Float = 0.05
        for b in (k - 1)...(k + 1) { for s in bins[b] ?? [] {
            let d = powf(s.p.x - x, 2) + powf(s.p.z - z, 2)
            if d < low { low = d; best = s }
        } }
        return best
    }
    var dice = Dice(state: 5)
    var z = H.z - 0.25
    let look = Look(tint: V3(0.056, 0.046, 0.036), rough: 0.5, relief: 0.35, density: 0.6, plain: 0.2)
    while z > -10.6 {
        let body = ramp(-9.5, -2.5, z) * ramp(H.z + 0.8, 1.2, z)
        let size = mix(0.12, 0.36, body)
        for (row, x) in [(0, Float(0.10)), (0, -0.10), (1, 0.30), (1, -0.30), (2, 0.50), (2, -0.50)] {
            if row > 0 && (body < 0.35 || lod > 1) { continue }
            if row == 2 && (body < 0.62 || lod > 0) { continue }
            if dice.roll(0, 1) < 0.07 { continue }
            let xx = x * mix(0.42, 1.0, body) * dice.roll(0.9, 1.1), zz = z + (row == 1 ? size * 0.5 : 0) + dice.roll(-0.02, 0.02)
            guard let s = land(xx, zz) else { continue }
            let k = size * [Float(1), 0.72, 0.5][row] * dice.roll(0.78, 1.12)
            plate(mesh, s.p, s.n + V3(xx * 0.7, 0, 0), V3(0, 0.0, -1), k * 1.18, k * 0.78, k * [Float(0.52), 0.34, 0.24][row] * dice.roll(0.6, 1.1), s.bind, look.toned(dice.roll(0.75, 1.2)), lod: min(1, lod), seed: dice.roll(0, 90))
        }
        z -= size * 0.93
    }
}

private func hairs(_ mesh: Mesh, _ spots: [Clay.Spot], count: Int, length: (V3) -> Float, width: Float, flow: (V3, V3) -> V3, look: (V3) -> Look, rows: Int, seed: UInt64) {
    guard !spots.isEmpty else { return }
    var dice = Dice(state: seed)
    for _ in 0..<count {
        let s = spots[min(spots.count - 1, Int(dice.roll(0, 1) * Float(spots.count)))]
        let l = length(s.p) * dice.roll(0.55, 1.2)
        guard l > 0.01 else { continue }
        let d = unit(flow(s.p, s.n) + V3(dice.roll(-0.35, 0.35), dice.roll(-0.35, 0.35), dice.roll(-0.35, 0.35)))
        let side = unit(simd_cross(d, s.n + V3(dice.roll(-0.6, 0.6), 0, dice.roll(-0.6, 0.6))))
        let droop = V3(dice.roll(-0.2, 0.2), -0.35, dice.roll(-0.2, 0.2)) * l
        let phase = dice.roll(0, 6.28)
        let tone = look(s.p).toned(dice.roll(0.6, 1.5))
        let first = mesh.order.count
        mesh.grid(1, rows) { i, j in
            let t = Float(j) / Float(rows), w = width * powf(1 - t * 0.96, 0.8)
            let p = s.p - s.n * 0.01 + d * l * t + droop * t * t + side * (Float(i) - 0.5) * w
            return mesh.add(p, unit(s.n + d * 0.25 * t + side * (Float(i) - 0.5) * 0.8), s.bind, tone, ao: mix(0.35, 1, t) * s.ao, uv: V2(Float(i), t), flex: s.n * l * t * t * 0.22, wave: phase)
        }
        mesh.order += mesh.order[first...].reversed()
    }
}

private func herald(_ bare: Bool = false) -> Model {
    let m = Model(), r = m.rig, clay = Clay()
    m.span = 15; m.stand = 1.75; m.scale = 0.6; m.girth = 0.55
    m.coats = (0..<4).map { _ in Coat() }
    m.root = r.bone(-1, .zero)
    m.pelvis = r.bone(m.root, V3(0, 0.02, -0.62))
    m.mid = r.bone(m.root, V3(0, 0.05, -0.45))
    m.chest = r.bone(m.mid, V3(0, 0.08, 0.05))
    let neckLine: [V3] = [V3(0, 0.34, 0.95), V3(0, 0.48, 1.22), V3(0, 0.58, 1.48), V3(0, 0.64, 1.74)]
    m.neck = r.chain(m.chest, neckLine)
    let H = V3(0, 0.66, 1.98)
    m.crown = H
    m.head = r.bone(m.neck.last!, H)
    m.jaw = r.bone(m.head, H + V3(0, -0.075, 0.12))
    m.tongue = r.chain(m.jaw, [H + V3(0, -0.15, 0.24), H + V3(0, -0.155, 0.36), H + V3(0, -0.16, 0.46)])
    let tailLine: [V3] = [V3(0, -0.02, -1.18), V3(0, -0.05, -1.52), V3(0, -0.07, -1.84), V3(0, -0.09, -2.14)]
    m.tail = r.chain(m.pelvis, Array(tailLine.dropLast()))
    m.tailEnd = tailLine.last!
    for s in [Float(1), -1] {
        let c = H + V3(s * 0.108, 0.070, 0.315)
        m.eyes.append(r.bone(m.head, c))
        m.lids.append(r.bone(m.head, c))
        m.lidAxis.append(unit(simd_cross(ey, V3(s * 0.72, 0.1, 0.68))))
        m.ears.append(r.bone(m.head, H + V3(s * 0.115, 0.15, 0.03)))
    }
    m.mouth = H + V3(0, -0.12, 0.70)
    m.shut = 0.14; m.gape = 0.75
    let P = m.pelvis, M = m.mid, C = m.chest
    clay.limb(V3(0, -0.02, -1.22), V3(0, 0.0, -0.72), 0.17, 0.25, (P, P, P), flat: V2(0.95, 1.1), k: 0.1)
    clay.limb(V3(0, 0.0, -0.72), V3(0, 0.04, -0.2), 0.25, 0.30, (P, P, M), flat: V2(0.9, 1.12), k: 0.12)
    clay.limb(V3(0, 0.04, -0.2), V3(0, 0.02, 0.45), 0.30, 0.45, (M, M, C), flat: V2(0.86, 1.18), k: 0.12)
    clay.limb(V3(0, 0.02, 0.45), V3(0, 0.22, 0.98), 0.45, 0.29, (C, C, m.neck[0]), flat: V2(0.86, 1.18), k: 0.12)
    clay.limb(V3(0, -0.50, 0.72), V3(0, -0.30, -0.18), 0.09, 0.05, (C, C, M), k: 0.14)
    clay.limb(V3(0, 0.45, 0.62), V3(0, 0.34, -0.25), 0.21, 0.09, (C, C, M), k: 0.16)
    for k in 0..<4 {
        let a = neckLine[k], b = k < 3 ? neckLine[k + 1] : H + V3(0, 0, 0.05), t = Float(k) / 4, u = Float(k + 1) / 4
        let w: (Float) -> Float = { mix(0.27, 0.15, powf($0, 0.7)) }
        let ids = (k == 0 ? C : m.neck[k - 1], m.neck[k], k < 3 ? m.neck[k + 1] : m.head)
        clay.limb(a, b, w(t), w(u), ids, flat: V2(0.85, 1.14), k: 0.08)
        for s in [Float(1), -1] {
            clay.limb(a + V3(s * w(t) * 0.45, w(t) * 0.55, 0), b + V3(s * w(u) * 0.45, w(u) * 0.55, 0), w(t) * 0.45, w(u) * 0.42, ids, k: 0.045)
            clay.limb(a + V3(s * w(t) * 0.5, -w(t) * 0.55, 0), b + V3(s * w(u) * 0.5, -w(u) * 0.5, 0), w(t) * 0.42, w(u) * 0.36, ids, k: 0.045)
        }
    }
    for k in 0..<3 {
        clay.limb(tailLine[k], tailLine[k + 1], [0.10, 0.065, 0.04][k], [0.065, 0.04, 0.014][k], (k == 0 ? P : m.tail[k - 1], m.tail[k], m.tail[min(2, k + 1)]), k: 0.05)
    }
    for k in 0..<8 {
        let z = mix(-1.0, 0.9, Float(k) / 8), y = lineValue([0.24, 0.27, 0.36, 0.56, 0.63, 0.50], (z + 1) / 1.9)
        clay.ball(V3(0, y, z), V3(0.05, 0.055, 0.07), z < -0.6 ? P : z < 0 ? M : C, k: 0.05)
    }
    for s in [Float(1), -1] {
        clay.ball(V3(s * 0.25, -0.22, 0.50), V3(0.23, 0.24, 0.42), C, along: V3(s * -0.15, 0.12, 1), k: 0.07)
        clay.limb(V3(s * 0.32, -0.12, 0.56), V3(s * 0.78, 0.28, 0.45), 0.15, 0.085, (C, C, C), bulge: 0.03, k: 0.1)
        clay.ball(V3(s * 0.30, 0.34, 0.46), V3(0.17, 0.15, 0.30), C, along: V3(s * 0.12, 0.2, 1), k: 0.07)
        clay.ball(V3(s * 0.20, -0.05, -0.92), V3(0.12, 0.2, 0.22), P, k: 0.08)
        clay.ball(V3(s * 0.13, 0.20, -0.90), V3(0.05, 0.05, 0.17), P, k: 0.05)
    }
    let hide = Look(tint: V3(0.105, 0.088, 0.082), rough: 0.55, relief: 1, density: 0.2, plain: 1)
    let claw = Look(tint: V3(0.05, 0.043, 0.038), rough: 0.3, relief: 0.2, kind: Kind.horn)
    let fang = Look(tint: V3(0.43, 0.35, 0.23), rough: 0.28, relief: 0.05, kind: Kind.horn)
    for s in [Float(1), -1] {
        scalyLeg(m, clay, LegPlan(hip: V3(0.21, -0.06, -0.92), knee: V3(0.50, -0.66, -0.46), ankle: V3(0.44, -1.20, -1.10), ball: V3(0.47, -1.73, -0.92), thick: 0.215, toes: [(0.05, 0.30), (0.42, 0.28), (-0.34, 0.27), (0.85, 0.24)], toeSize: 0.058, clawSize: 0.18, hind: true), side: s, root: P, skin: hide, claw: claw, lods: 4)
    }
    let W = V3(3.0, 0.40, 0.88)
    for (i, s) in [Float(1), -1].enumerated() {
        let plan = FlyerWingPlan(
            shoulder: V3(0.36, 0.30, 0.55), elbow: V3(1.62, 0.34, -0.16), wrist: W,
            fingers: [
                [W, V3(4.75, 0.40, 1.02), V3(6.25, 0.40, 0.66), V3(7.45, 0.40, -0.05)],
                [W, V3(4.40, 0.40, 0.22), V3(5.60, 0.40, -0.80), V3(6.35, 0.40, -2.05)],
                [W, V3(3.86, 0.40, -0.45), V3(4.42, 0.40, -1.62), V3(4.62, 0.40, -2.85)],
                [W, V3(3.10, 0.40, -0.62), V3(3.02, 0.40, -1.72), V3(2.82, 0.40, -2.78)],
            ],
            thumb: [V3(3.14, 0.43, 1.10), V3(3.24, 0.43, 1.38)],
            body: [(V3(0.36, 0.22, 0.20), C), (V3(0.27, 0.08, -0.4), M), (V3(0.23, -0.05, -0.9), P), (V3(0.45, -0.98, -0.94), m.legs[i].lower)],
            front: V3(0.25, 0.32, 1.02), radius: 0.15, scallop: 0.2, strutEnd: V3(1.48, 0.0, -2.35))
        leatherWing(m, clay, plan, side: s, root: C, tones: (V3(0.070, 0.054, 0.052), V3(0.125, 0.092, 0.082)), bone: Look(tint: V3(0.095, 0.078, 0.070), rough: 0.5, relief: 0.55, density: 0.4, plain: 1), claw: claw, lods: 4)
    }
    for i in 0..<2 {
        let w = m.wings[i]
        var l = Leg(side: w.side)
        l.upper = w.hum; l.lower = w.fore; l.foot = w.hand
        l.ball = r.joint[w.hand]
        l.knee = V3(w.side * 0.5, 0.75, -0.6)
        l.front = true; l.wing = true
        m.legs.append(l)
    }

    clay.group = 1
    clay.tag = 3
    let h: (Float, Float, Float) -> V3 = { H + V3($0, $1, $2) }
    let one = (m.head, m.head, m.head)
    clay.ball(h(0, 0.055, 0.08), V3(0.145, 0.14, 0.20), m.head, k: 0.06)
    clay.limb(h(0, 0.05, 0.18), h(0, -0.022, 0.60), 0.125, 0.092, one, flat: V2(0.92, 0.95), k: 0.06)
    clay.ball(h(0, -0.022, 0.67), V3(0.105, 0.078, 0.075), m.head, k: 0.05)
    clay.limb(h(0, 0.045, 0.70), h(0, 0.092, 0.660), 0.040, 0.020, one, flat: V2(1.25, 0.30), up: ez, k: 0.03)
    clay.limb(h(0, 0.13, 0.30), h(0, 0.055, 0.58), 0.03, 0.025, one, k: 0.04)
    for s in [Float(1), -1] {
        clay.limb(h(s * 0.055, 0.155, 0.20), h(s * 0.118, 0.115, 0.37), 0.04, 0.026, one, k: 0.03)
        clay.limb(h(s * 0.142, 0.0, 0.12), h(s * 0.105, 0.0, 0.42), 0.036, 0.022, one, k: 0.028)
        clay.ball(h(s * 0.112, -0.012, 0.06), V3(0.062, 0.10, 0.13), m.head, k: 0.05)
        clay.limb(h(s * 0.092, -0.062, 0.26), h(s * 0.075, -0.075, 0.62), 0.03, 0.034, one, k: 0.03)
        clay.limb(h(s * 0.045, 0.022, 0.735), h(s * 0.085, 0.035, 0.685), 0.026, 0.018, one, k: 0.018)
        clay.ball(h(s * 0.115, 0.155, 0.03), V3(0.045, 0.06, 0.05), m.head, k: 0.04)
        clay.tag = 5
        clay.ball(h(s * 0.120, 0.070, 0.322), V3(0.044, 0.040, 0.046), m.head, k: 0.025, cut: true)
        clay.limb(h(s * 0.032, 0.022, 0.765), h(s * 0.03, 0.01, 0.67), 0.016, 0.018, one, k: 0.01, cut: true)
        clay.tag = 3
    }
    clay.tag = 4
    clay.limb(h(0, -0.145, 0.16), h(0, -0.142, 0.44), 0.085, 0.076, one, flat: V2(1.0, 1.0), k: 0.03, cut: true)
    clay.limb(h(0, -0.142, 0.44), h(0, -0.150, 0.74), 0.076, 0.062, one, flat: V2(1.1, 1.0), k: 0.025, cut: true)
    clay.group = 2
    clay.tag = 6
    let jj = (m.jaw, m.jaw, m.jaw)
    for s in [Float(1), -1] {
        clay.limb(h(s * 0.112, -0.06, 0.09), h(s * 0.096, -0.165, 0.27), 0.042, 0.042, (m.head, m.jaw, m.jaw), flat: V2(0.7, 1.2), k: 0.035)
        clay.limb(h(s * 0.096, -0.165, 0.27), h(s * 0.046, -0.185, 0.63), 0.036, 0.034, jj, flat: V2(0.85, 1.05), k: 0.035)
    }
    clay.ball(h(0, -0.195, 0.645), V3(0.062, 0.034, 0.04), m.jaw, k: 0.035)
    clay.limb(h(0, -0.21, 0.24), h(0, -0.205, 0.60), 0.042, 0.026, jj, flat: V2(1.6, 0.5), k: 0.04)
    clay.limb(h(0, -0.13, 0.02), h(0, -0.205, 0.28), 0.08, 0.045, (m.neck[3], m.jaw, m.jaw), flat: V2(1.1, 0.7), k: 0.06)
    clay.tag = 0
    clay.bump = { p in
        var d: Float = 0
        if p.z > -0.55 && p.z < 0.75 && abs(p.x) < 0.5 && p.y < 0.35 {
            d += 0.016 * ramp(0.16, 0.28, abs(p.x)) * ramp(-0.55, -0.3, p.z) * ramp(0.75, 0.4, p.z) * ramp(0.35, 0.15, p.y) * ramp(-0.5, -0.3, p.y) * sinf((p.z + p.y * 0.4) * 44)
        }
        let small = p.z > 1.75 && p.y > 0.2 && p.y < 0.98
        d += (cloudy(p * (small ? 26 : 7)) - 0.5) * (small ? 0.008 : 0.022)
        if small { d += 0.0028 * sinf(p.z * 88 + p.y * 40 + noise(p * 12) * 4) * ramp(0.6, 0.85, noise(p * 9) + 0.3) }
        if p.z > 0.9 && p.z < 1.9 { d += 0.007 * sinf(p.z * 58 + noise(p * 5) * 3) * ramp(0.35, 0.7, noise(p * 3) + 0.2) }
        return d
    }
    func paint(_ s: Clay.Spot) -> Look {
        let p = s.p, n = cloudy(p * 2.4), over = ramp(0.1, 0.9, s.n.y)
        var l = hide
        l.tint = mix(V3(0.135, 0.108, 0.098), V3(0.072, 0.060, 0.060), clamp(over * 0.7 + n * 0.8 - 0.25)) * (0.72 + 0.55 * noise(p * 11))
        l = l.tinted(V3(0.175, 0.105, 0.088), ramp(0.55, 0.75, cloudy(p * 3.1 + 9)) * 0.55)
        l = l.tinted(V3(0.21, 0.19, 0.165), ramp(0.66, 0.8, cloudy(p * 5 + 40)) * 0.5)
        l.density = s.tag == 2 && p.y < -0.6 ? 0.8 : 0.25
        if p.z > 2.0 && p.y > 0.2 && p.y < 1.2 {
            let q = p - H
            l.density = 1
            l.tint = mix(V3(0.135, 0.105, 0.092), V3(0.062, 0.050, 0.048), clamp(n * 1.2 - 0.1 + over * 0.2)) * (0.75 + 0.5 * noise(p * 30))
            l = l.tinted(V3(0.16, 0.075, 0.062), ramp(0.52, 0.72, q.z) * 0.5)
            l.gloss = 0.35 * ramp(0.5, 0.7, q.z)
        }
        let inside = s.tag == 4 || (s.tag == 6 && s.n.y > 0.3 && abs(p.x) < 0.085 && p.z > H.z + 0.2)
        if inside { l = Look(tint: V3(0.19, 0.055, 0.05) * (0.5 + noise(p * 14)), rough: 0.32, relief: 0.35, density: 1, plain: 1, gloss: 0.9, heat: 0) }
        if s.tag == 5 { l = l.toned(0.35); l.gloss = 0.5 }
        return l
    }

    let seat = V3(0, 0.80, 0.18), Rp = r.bone(C, seat + V3(0, 0.08, 0)), Rc = r.bone(Rp, seat + V3(0, 0.36, 0.0)), Rh = r.bone(Rc, seat + V3(0, 0.80, 0.05))
    m.rider["pelvis"] = Rp; m.rider["chest"] = Rc; m.rider["head"] = Rh
    let robe = Clay()
    let armR = [seat + V3(-0.24, 0.64, 0.0), seat + V3(-0.42, 0.36, 0.10), seat + V3(-0.36, 0.40, 0.40)]
    let armL = [seat + V3(0.24, 0.64, 0.0), seat + V3(0.36, 0.34, 0.06), seat + V3(0.13, 0.22, 0.36)]
    let aR = r.bone(Rc, armR[0]), fR = r.bone(aR, armR[1]), aL = r.bone(Rc, armL[0]), fL = r.bone(aL, armL[1])
    m.rider["armR"] = aR; m.rider["foreR"] = fR; m.rider["armL"] = aL
    robe.limb(seat + V3(0, 0.02, -0.02), seat + V3(0, 0.62, 0.0), 0.185, 0.165, (Rp, Rp, Rc), flat: V2(1.15, 0.85), k: 0.06)
    robe.limb(seat + V3(-0.19, 0.64, 0), seat + V3(0.19, 0.64, 0), 0.10, 0.10, (Rc, Rc, Rc), k: 0.08)
    robe.limb(seat + V3(0, 0.62, 0), seat + V3(0, 0.80, 0.04), 0.13, 0.11, (Rc, Rc, Rh), k: 0.06)
    let wrap = Clay()
    wrap.ball(seat + V3(0, 0.955, 0.012), V3(0.104, 0.138, 0.125), Rh, k: 0.035)
    wrap.limb(seat + V3(0, 0.84, 0.06), seat + V3(0, 0.90, 0.09), 0.062, 0.07, (Rh, Rh, Rh), k: 0.03)
    wrap.limb(seat + V3(0, 0.70, -0.005), seat + V3(0, 0.86, 0.02), 0.085, 0.082, (Rc, Rh, Rh), k: 0.04)
    func band(_ p: V3) -> Float {
        let a = atan2f(p.z - seat.z, p.x)
        return (p.y + 0.030 * sinf(a + 0.6) + 0.012 * sinf(a * 2 + 2) + 0.010 * noise(p * 6)) * 27
    }
    wrap.bump = { p in
        let w = band(p), f = w - w.rounded(.down)
        return 0.0075 * f * ramp(1.0, 0.80, f) * 1.25 + 0.003 * sinf(p.y * 160 + atan2f(p.z - seat.z, p.x) * 7) * noise(p * 22) + (noise(p * 40) - 0.5) * 0.002
    }
    robe.limb(seat + V3(-0.13, 0.735, -0.03), seat + V3(0.13, 0.735, -0.03), 0.055, 0.055, (Rc, Rc, Rc), bulge: 0.02, k: 0.04)
    let arms = Clay()
    for (arm, a, b) in [(armR, aR, fR), (armL, aL, fL)] {
        arms.limb(arm[0], arm[1], 0.088, 0.072, (Rc, a, b), k: 0.05)
        let cuff = mix(arm[1], arm[2], 0.84)
        arms.limb(arm[1], cuff, 0.072, 0.070, (a, b, b), flat: V2(0.8, 1.15), k: 0.04)
        arms.limb(mix(arm[1], cuff, 0.25) - V3(0, 0.05, 0), cuff - V3(0, 0.13, 0.02), 0.045, 0.082, (a, b, b), flat: V2(0.42, 1.5), k: 0.05)
        arms.tag = 1
        arms.limb(cuff + (arm[2] - arm[1]) * 0.10 - V3(0, 0.05, 0), cuff - (arm[2] - arm[1]) * 0.18 - V3(0, 0.05, 0), 0.052, 0.036, (b, b, b), flat: V2(0.55, 1.7), k: 0.012, cut: true)
        arms.tag = 2
        arms.limb(mix(arm[1], arm[2], 0.8), arm[2], 0.03, 0.026, (b, b, b), k: 0.02)
        arms.ball(arm[2], V3(0.04, 0.046, 0.05), b, k: 0.02)
        for q in 0..<4 {
            let o = arm[2] + V3((arm[2].x < 0 ? 1 : -1) * 0.015, 0.03 - Float(q) * 0.021, 0.03)
            arms.limb(o, o + V3((arm[2].x < 0 ? 1 : -1) * 0.055, -0.004, 0.012), 0.0125, 0.0105, (b, b, b), k: 0.008)
        }
        arms.tag = 0
    }
    for s in [Float(1), -1] {
        robe.limb(seat + V3(s * 0.10, 0.03, 0.02), seat + V3(s * 0.43, -0.12, 0.34), 0.125, 0.095, (Rp, Rp, C), k: 0.07)
        robe.limb(seat + V3(s * 0.43, -0.12, 0.34), seat + V3(s * 0.50, -0.55, 0.16), 0.10, 0.12, (C, C, C), flat: V2(0.75, 1.3), k: 0.06)
        robe.tag = 3
        robe.limb(seat + V3(s * 0.49, -0.50, 0.17), seat + V3(s * 0.50, -0.68, 0.16), 0.055, 0.05, (C, C, C), k: 0.02)
        robe.limb(seat + V3(s * 0.50, -0.70, 0.14), seat + V3(s * 0.51, -0.72, 0.34), 0.05, 0.036, (C, C, C), flat: V2(0.95, 0.9), k: 0.03)
        robe.tag = 0
    }
    arms.bump = { p in 0.006 * sinf(p.z * 60 + p.y * 34 + noise(p * 9) * 5) * ramp(0.42, 0.25, p.z - seat.z) + (noise(p * 45) - 0.5) * 0.003 }
    robe.bump = { p in
        let a = atan2f(p.z - seat.z, p.x)
        var d = (noise(p * 9) - 0.5) * 0.012
        d += 0.010 * sinf(a * 9 + p.y * 6 + noise(p * 4) * 4) * ramp(1.75, 1.2, p.y)
        if p.y < 1.45 && p.y > 0.7 { d += 0.006 * abs(sinf(p.x * 34 + p.y * 9 + noise(p * 7) * 4)) }
        return d
    }
    let face = Clay(), F = seat + V3(0, 0.915, 0.10)
    let ff = (Rh, Rh, Rh)
    face.limb(F + V3(0, -0.055, 0), F + V3(0, 0.050, -0.008), 0.080, 0.094, ff, flat: V2(0.93, 0.80), up: ez, k: 0.03)
    face.limb(F + V3(-0.055, 0.032, 0.058), F + V3(0.055, 0.032, 0.058), 0.016, 0.016, ff, bulge: 0.006, k: 0.022)
    face.limb(F + V3(0, 0.040, 0.072), F + V3(0, -0.018, 0.090), 0.008, 0.0095, ff, k: 0.016)
    face.limb(F + V3(-0.009, -0.024, 0.082), F + V3(0.009, -0.024, 0.082), 0.007, 0.007, ff, k: 0.010)
    face.limb(F + V3(-0.021, -0.063, 0.066), F + V3(0.021, -0.063, 0.066), 0.0062, 0.0062, ff, bulge: 0.0015, k: 0.012)
    face.limb(F + V3(-0.017, -0.079, 0.064), F + V3(0.017, -0.079, 0.064), 0.0068, 0.0068, ff, bulge: 0.0015, k: 0.012)
    for s in [Float(1), -1] {
        face.limb(F + V3(s * 0.062, -0.012, 0.045), F + V3(s * 0.034, -0.032, 0.066), 0.017, 0.012, ff, k: 0.02)
        face.tag = 1
        face.limb(F + V3(s * 0.020, 0.009, 0.10), F + V3(s * 0.049, 0.012, 0.085), 0.0095, 0.0085, ff, flat: V2(1, 1), k: 0.006, cut: true)
        face.limb(F + V3(s * 0.034, 0.010, 0.075), F + V3(s * 0.034, 0.010, 0.02), 0.017, 0.02, ff, k: 0.004, cut: true)
        face.tag = 0
    }
    face.tag = 1
    face.ball(F + V3(0.072, -0.080, 0.052), V3(0.034, 0.030, 0.05), Rh, k: 0.003, cut: true)
    face.ball(F + V3(0, 0.0, -0.045), V3(0.082, 0.105, 0.075), Rh, k: 0.004, cut: true)
    face.tag = 0
    let cracks: [[V2]] = [[V2(0.048, -0.055), V2(0.030, -0.030), V2(0.041, -0.004)], [V2(0.030, -0.030), V2(0.012, -0.045), V2(-0.012, -0.040), V2(-0.030, -0.058), V2(-0.070, -0.050)], [V2(-0.040, 0.02), V2(-0.030, 0.045), V2(-0.046, 0.070), V2(-0.034, 0.12)], [V2(-0.030, 0.045), V2(0.004, 0.058), V2(0.018, 0.082)]]
    func crack(_ p: V3) -> Float {
        let q = V2(p.x - F.x, p.y - F.y) + (V2(noise(p * 90), noise(p * 90 + 7)) - 0.5) * 0.008
        var best: Float = 1
        for c in cracks { for i in 0..<(c.count - 1) {
            let a = c[i], d = c[i + 1] - a, t = clamp(simd_dot(q - a, d) / simd_length_squared(d))
            best = min(best, simd_length(q - a - d * t))
        } }
        return best
    }
    face.bump = { p in
        guard p.z > F.z + 0.01 else { return 0 }
        return -0.0045 * ramp(0.0034, 0.0008, crack(p)) + (noise(p * 70) - 0.5) * 0.0018
    }

    var cloak: [Int] = []
    cloak = r.chain(Rc, [seat + V3(0, 0.66, -0.12), seat + V3(0, 0.50, -0.40), seat + V3(0, 0.36, -0.72), seat + V3(0, 0.26, -1.06), seat + V3(0, 0.20, -1.42)])
    m.chains.append(Tail(bones: cloak, end: seat + V3(0, 0.16, -1.85), stiff: 7, drag: 2.6, weight: 0.8))
    let pole = r.bone(fR, armR[2])
    m.rider["pole"] = pole
    let top = armR[2] + V3(-0.12, 1.75, 0.10), foot = armR[2] - V3(-0.06, 0.95, 0.06)
    let pennon = r.chain(pole, [top + V3(0, -0.10, -0.02), top + V3(0, -0.14, -0.35), top + V3(0, -0.18, -0.70), top + V3(0, -0.22, -1.05)])
    m.chains.append(Tail(bones: pennon, end: top + V3(0, -0.26, -1.5), stiff: 2.2, drag: 4, weight: 0.6))
    let bell = r.bone(pole, top + V3(0, 0.06, 0.12))
    m.chains.append(Tail(bones: [bell], end: top + V3(0, -0.10, 0.12), stiff: 1.5, drag: 0.5, weight: 3))

    let cloth = Look(tint: V3(0.225, 0.165, 0.092), rough: 0.88, relief: 0.8, kind: Kind.cloth)
    let madder = Look(tint: V3(0.155, 0.045, 0.030), rough: 0.9, relief: 0.8, kind: Kind.cloth)
    let bronze = Look(tint: V3(0.52, 0.335, 0.155), rough: 0.34, relief: 0.5, kind: Kind.bronze)
    let wood = Look(tint: V3(0.085, 0.060, 0.040), rough: 0.6, relief: 0.4, density: 0.8, plain: 1)
    func drape(_ mesh: Mesh, _ nu: Int, _ nv: Int, bind: (Float, Float) -> Bind, look: (V3, Float, Float) -> Look, flex: Float, _ at: (Float, Float) -> V3) {
        for side in [false, true] {
            mesh.grid(nu, nv, turned: side) { i, j in
                let u = Float(i) / Float(nu), v = Float(j) / Float(nv), e: Float = 0.004
                let p = at(u, v)
                let n = unit(simd_cross(at(u, min(1, v + e)) - at(u, max(0, v - e)), at(min(1, u + e), v) - at(max(0, u - e), v)))
                return mesh.add(p + (side ? n : -n) * 0.003, side ? n : -n, bind(u, v), look(p, u, v), ao: mix(0.7, 1, v), uv: V2(u, v), flex: V3(0.3, 0.5, 1) * flex * v * v, wave: u * 7 - v * 5)
            }
        }
    }
    func stain(_ p: V3, _ hem: Float) -> Look {
        cloth.toned(0.50 + 0.75 * noise(p * 9)).tinted(V3(0.050, 0.036, 0.024), ramp(0.5, 0.75, cloudy(p * 5)) * 0.55 + ramp(0.62, 1, hem) * 0.55)
    }
    func drapery(_ mesh: Mesh, _ fine: Int) {
        let q = [1, 3, 8][fine]
        drape(mesh, 12 * q, 5 * q, bind: { _, v in v < 0.12 ? Bind(Rc) : Bind(Rc) }, look: { p, u, v in u < 0.02 || u > 0.98 || v > 0.965 ? madder.toned(0.8) : stain(p, v) }, flex: 0.02) { u, v0 in
            let a = mix(0.5 * .pi + 0.20 + 0.10 * v0, 2.5 * .pi - 0.20 - 0.10 * v0, u)
            let v = v0 * (1 - 0.13 * noise(V3(cosf(a) * 3, sinf(a) * 3, 2)) - 0.10 * ramp(0.62, 0.8, noise(V3(cosf(a) * 9, sinf(a) * 9, 5))))
            let pleat = sinf(a * 13 + 2.2 * noise(V3(cosf(a) * 2, sinf(a) * 2, v * 1.5)) * 3) * 0.6 + sinf(a * 29 + v * 2) * 0.25
            let wide = mix(0.098, 0.50, powf(v, 0.62)) + 0.034 * pleat * ramp(0.12, 0.8, v), deep = mix(0.105, 0.30, powf(v, 0.62)) + 0.034 * pleat * ramp(0.12, 0.8, v)
            let sag = 0.05 * v + 0.42 * powf(v, 1.9) + 0.03 * sinf(a * 3 + 1) * v
            return seat + V3(cosf(a) * wide, 0.765 - sag, sinf(a) * deep - 0.01 + 0.035 * v)
        }
        for s in [Float(1), -1] {
            let line = [V3(s * 0.05, 0.15, 0.10), V3(s * 0.26, 0.115, 0.25), V3(s * 0.46, -0.005, 0.40), V3(s * 0.545, -0.22, 0.38), V3(s * 0.56, -0.52, 0.30)]
            drape(mesh, 7 * q, 7 * q, bind: { _, v in Bind(Rp, C, ramp(0.55, 0.2, v)) }, look: { p, u, v in v > 0.96 ? madder.toned(0.7) : stain(p, v) }, flex: 0.05) { u0, v0 in
                let u = s > 0 ? 1 - u0 : u0
                let v = v0 * (1 - 0.18 * noise(V3(u * 5, s, 8)) - 0.10 * ramp(0.6, 0.8, noise(V3(u * 14, s, 3))))
                let c = linePoint(line, v)
                let pleat = sinf(u * 21 + 3 * noise(V3(u * 3, v * 2, s))) * 0.024 * ramp(0.15, 0.7, v) + sinf(u * 46 + v * 3) * 0.006
                let out = V3(s * mix(0.25, 1, ramp(0.2, 0.7, v)), mix(1, 0.1, ramp(0.2, 0.7, v)), 0)
                return seat + c + V3(-s * 0.05 * u * (1 - v), -0.03 * u * u, -mix(0.26, 0.50, v) * u) + unit(out) * (pleat + 0.03)
            }
            let bandLine = [V3(s * 0.065, 0.775, 0.075), V3(s * 0.095, 0.66, 0.175), V3(s * 0.095, 0.45, 0.215), V3(s * 0.090, 0.24, 0.215), V3(s * 0.100, 0.12, 0.26), V3(s * 0.115, 0.02, 0.36), V3(s * 0.12, -0.16, 0.42)]
            drape(mesh, max(2, 2 * q), 7 * q, bind: { _, v in Bind(Rc, Rp, ramp(0.7, 0.35, v)) }, look: { p, u, v in
                let mark = powf(abs(sinf(v * 26)), 8) * ramp(0.2, 0.35, abs(u - 0.5) < 0.3 ? 1 : 0)
                return (abs(u - 0.5) > 0.42 ? cloth.toned(0.8) : madder.tinted(V3(0.24, 0.16, 0.06), mark * 0.6)).toned(0.6 + 0.6 * noise(p * 12)).tinted(V3(0.045, 0.032, 0.022), ramp(0.5, 0.75, cloudy(p * 7)) * 0.6)
            }, flex: 0.03) { u, v in
                seat + linePoint(bandLine, v * (1 - 0.06 * noise(V3(u * 9, s, 1)))) + V3((s > 0 ? 0.5 - u : 0.5 - u) * 0.105, 0, 0.010 * sinf(v * 11 + u * 3 + s))
            }
        }
        let belt = (0...(6 * max(2, q))).map { i -> V3 in let a = Float(i) / Float(6 * max(2, q)) * 2 * .pi; return seat + V3(cosf(a) * 0.222, 0.185 + 0.012 * sinf(a * 2), sinf(a) * 0.170 - 0.01) }
        mesh.tube(belt, belt.map { _ in 0.017 }, 4 + 2 * fine, flat: 0.6, up: ey, bind: { _ in Bind(Rp) }, look: { _, _, k in wood.toned(0.5 + 0.7 * noise(k * 40)) })
    }
    let steps: [(Float, Float, Float, Float)] = [(0.020, 0.0066, 0.013, 0.0030), (0.048, 0.019, 0.034, 0.010), (0.11, 0.055, 0.075, 0.032), (0.24, 0.15, 0.15, 0.08)]
    m.mark = clay.mark()
    guard !bare else { return m }
    DispatchQueue.concurrentPerform(iterations: 4) { lod in
        let mesh = m.coats[lod].hide, skin = m.coats[lod].film
        let line = H.z - 0.05
        let body = clay.cast([0, 1], step: steps[lod].0, shade: 0.55) { $0.z < line + steps[lod].0 }
        Clay.pour(body, into: mesh, paint: paint)
        Clay.pour(clay.cast([0, 1], step: steps[lod].1, shade: 0.25) { $0.z > line - steps[lod].1 * 2 && $0.y > 0.2 && $0.z > 1.5 }, into: mesh, paint: paint)
        Clay.pour(clay.cast([2], step: steps[lod].1, shade: 0.22), into: mesh, paint: paint)
        for (i, s) in [Float(1), -1].enumerated() {
            let leg: Rail = { v in (V3(s * mix(0.12, 0.44, v), mix(-0.12, -0.60, v), mix(-1.12, -0.62, v)), P, m.legs[i].upper, 1 - ramp(0.0, 0.5, v)) }
            let tailRail: Rail = { v in
                let q = v * 2.6, k = min(2, Int(q))
                return (linePoint(tailLine, v * 0.95), m.tail[k], m.tail[min(2, k + 1)], 1 - ramp(0.6, 1, q - Float(k)))
            }
            film(skin, leg, tailRail, [8, 4, 2, 1][lod], [12, 6, 3, 2][lod], panel: 6 + (s > 0 ? 0 : 8), scallop: 0.42, strut: m.wings[i].strut, slack: 1.1) { p, u, _ in (V3(0.10, 0.075, 0.068) * (0.7 + 0.6 * noise(p * 5)), 0.6) }
            guard lod < 3 else { continue }
            let e = r.joint[m.ears[i]] - V3(s * 0.015, 0.03, 0), up = unit(V3(s * 0.62, 0.75, -0.55)), front = V3(s * 0.55, 0.0, 0.84)
            let a: Rail = { v in (e + up * 0.37 * v + front * (0.070 + 0.10 * sinf(v * .pi)) * (1 - v * 0.9), m.ears[i], m.ears[i], 1) }
            let b: Rail = { v in (e + up * 0.37 * v - front * (0.065 + 0.045 * sinf(v * .pi)) * (1 - v * 0.9) + V3(s * 0.02, 0, 0) * sinf(v * .pi), m.ears[i], m.ears[i], 1) }
            film(skin, a, b, [8, 4, 2][lod], [14, 7, 3][lod], panel: 7 + (s > 0 ? 0 : 8), scallop: 0, strut: m.ears[i], slack: 1.45) { p, u, v in (V3(0.095, 0.066, 0.058) * (0.6 + 0.7 * noise(p * 12)) * mix(0.6, 1, abs(u * 2 - 1)), mix(0.95, 0.4, v)) }
            eyeball(m, mesh, r.joint[m.eyes[i]], V3(s * 0.72, 0.1, 0.68), 0.036, bone: m.eyes[i], lid: m.lids[i], look: Look(tint: V3(0.40, 0.33, 0.17), rough: 0.05), skin: hide.toned(0.5), lod: min(2, lod), code: 1, open: 0.40)
        }
        guard lod < 3 else { return }
        var dice = Dice(state: 31)
        for s in [Float(1), -1] {
            for i in 0..<11 {
                let t = Float(i) / 10, z = mix(0.27, 0.70, t), x = lineValue([0.088, 0.082, 0.074, 0.050], t) * s
                let long = [Float(0.022), 0.026, 0.03, 0.028, 0.034, 0.03, 0.04, 0.05, 0.115, 0.035, 0.03][i] * dice.roll(0.8, 1.2)
                tooth(mesh, h(x, -0.088, z), unit(V3(s * 0.12, -1, 0.12)), V3(0, 0, -1), long, 0.007 + long * 0.07, m.head, fang, lod: lod)
                let low = [Float(0.02), 0.024, 0.026, 0.03, 0.026, 0.03, 0.034, 0.045, 0.085, 0.03, 0.024][i] * dice.roll(0.8, 1.2)
                tooth(mesh, h(x * 0.88, -0.152, z - 0.035), unit(V3(s * 0.15, 1, 0.1)), V3(0, 0, -1), low, 0.007 + low * 0.07, m.jaw, fang, lod: lod)
            }
        }
        let tongue = curve([h(0, -0.18, 0.16), h(0, -0.158, 0.28), h(0, -0.16, 0.42), h(0, -0.17, 0.60)], [12, 6, 3][lod])
        mesh.tube(tongue, tongue.indices.map { 0.017 * powf(max(0.03, 1 - powf(Float($0) / Float(tongue.count - 1), 3)), 0.5) }, [10, 6, 4][lod], flat: 2.2, bind: { i in let k = Float(i) / Float(tongue.count - 1) * 2.99; return Bind(m.tongue[Int(k)]) }, look: { _, _, q in Look(tint: V3(0.21, 0.07, 0.07) * (0.7 + 0.5 * noise(q * 40)), rough: 0.3, relief: 0.3, density: 1, plain: 1, gloss: 1) })
        let furry = body.0.filter { $0.p.z > -0.75 && $0.p.z < 1.92 && abs($0.p.x) < 0.5 && $0.tag == 0 && ($0.p.y > 0.22 + 0.2 * noise($0.p * 7) || $0.p.z > 0.76 + 0.25 * noise($0.p * 6)) && !($0.p.z > -0.05 && $0.p.z < 0.42) }
        hairs(mesh, furry, count: [9000, 1800, 220][lod], length: { p in (0.07 + 0.15 * ramp(0.2, 0.9, p.z) * ramp(1.75, 1.1, p.z)) * (0.35 + 1.1 * noise(p * 6)) }, width: [0.0056, 0.015, 0.045][lod], flow: { p, n in V3(p.x * 1.2, -0.28, -0.85) + n * 0.42 }, look: { p in Look(tint: mix(V3(0.055, 0.044, 0.038), V3(0.125, 0.095, 0.07), noise(p * 5)), rough: 0.5, kind: Kind.hair) }, rows: lod == 0 ? 4 : 2, seed: 9)

        for (part, size) in [(robe, steps[lod].2), (arms, steps[lod].2 * 0.46)] { Clay.pour(part.cast([0], step: size, shade: 0.35), into: mesh) { s in
            if s.tag == 1 { return cloth.toned(0.12) }
            if s.tag == 2 { return Look(tint: V3(0.105, 0.088, 0.072) * (0.7 + 0.6 * noise(s.p * 60)), rough: 0.6, relief: 0.6, density: 1, plain: 1) }
            if s.tag == 3 { return wood.toned(0.7) }
            let dirt = ramp(0.5, 0.75, cloudy(s.p * 6))
            return cloth.toned((0.55 + 0.7 * noise(s.p * 8)) * mix(0.55, 1, s.ao)).tinted(V3(0.055, 0.042, 0.03), dirt * 0.55 + ramp(1.15, 0.35, s.p.y) * 0.6)
        } }
        Clay.pour(wrap.cast([0], step: [Float(0.0038), 0.013, 0.036, 0.08][lod], shade: 0.12), into: mesh) { s in
            let w = band(s.p), id = w.rounded(.down), f = w - id
            if s.p.z > seat.z + 0.085 && s.p.y > seat.y + 0.84 && s.p.y < seat.y + 1.0 && abs(s.p.x) < 0.075 { return cloth.toned(0.05) }
            let l = cloth.tinted(V3(0.27, 0.205, 0.125), 0.8).toned((0.55 + 0.6 * noise(V3(id * 3.7, 2, 1))) * mix(0.45, 1, ramp(0, 0.22, f)))
            return l.tinted(V3(0.050, 0.034, 0.020), ramp(0.48, 0.75, cloudy(s.p * 14)) * 0.8)
        }
        drapery(mesh, [2, 1, 0][lod])
        Clay.pour(face.cast([0], step: steps[lod].3, shade: 0.12), into: mesh) { s in
            let cut = ramp(0.0042, 0.0012, crack(s.p)) * (s.p.z > F.z + 0.02 ? 1 : 0)
            var l = bronze.toned(0.75 + 0.5 * noise(s.p * 40))
            l = l.tinted(V3(0.10, 0.17, 0.135), max(ramp(0.8, 0.35, s.ao) * 0.7, ramp(0.55, 0.72, cloudy(s.p * V3(26, 9, 26))) * 0.75))
            l.relief = max(ramp(0.8, 0.35, s.ao) * 0.7, ramp(0.55, 0.72, cloudy(s.p * V3(26, 9, 26))) * 0.8)
            if s.tag == 1 || cut > 0.5 { l.tint *= 0.12; l.relief = 1 }
            return l
        }
        let sheetU = [9, 4, 2][lod], sheetV = [44, 18, 7][lod]
        for strip in 0..<5 {
            let fs = Float(strip), mid = (fs - 2) * 0.40, long = [Float(0.86), 1, 0.74, 0.95, 0.66][strip]
            for side in [false, true] {
                mesh.grid(sheetU, sheetV, turned: side) { i, j in
                    let e = Float(i) / Float(sheetU) * 2 - 1, v0 = Float(j) / Float(sheetV)
                    let fray = 1 - 0.16 * noise(V3(e * 4 + fs * 9, 1, 2)) - 0.14 * ramp(0.55, 0.8, noise(V3(e * 11, 5, fs)))
                    let v = v0 * long * fray
                    let spine = linePoint(cloak.map { r.joint[$0] } + [seat + V3(0, 0.16, -1.85)], v)
                    let across = mid * mix(0.52, 1.15, v) + 0.05 * sinf(v * 5 + fs * 2.1) * v
                    let half = mix(0.105, 0.125, v) * (1 - 0.12 * noise(V3(v * 9, fs, 3)))
                    let roll = 0.7 * sinf(v * 6 + fs * 1.7) * v
                    let fold = 0.018 * sinf(e * 5 + v * 7 + fs) * ramp(0, 0.2, v)
                    let p = spine + V3(across + e * half * cosf(roll), e * half * sinf(roll) + fold - 0.16 * across * across * (1 - v * 0.5) + 0.05 * sinf(v * 8 + fs * 1.3) * v, (1 - v) * 0.30 * across * across)
                    let n = unit(V3(-sinf(roll) - 0.5 * cosf(e * 5 + v * 7 + fs) * ramp(0, 0.2, v) + across * 0.5, cosf(roll), 0.3))
                    let k = v * 5, b = min(4, Int(k)), f = k - Float(b)
                    let bind = b < 4 ? Bind(cloak[b], cloak[b + 1], ramp(0.5, 1, f)) : Bind(cloak[4])
                    let band = strip % 2 == 1 ? madder : cloth
                    var look = band.toned(0.55 + 0.7 * noise(p * 6)).tinted(V3(0.050, 0.038, 0.028), ramp(0.35, 1, v) * 0.55 + ramp(0.55, 0.75, cloudy(p * 5)) * 0.4)
                    if abs(e) > 0.86 { look = look.toned(0.6) }
                    return mesh.add(p - (side ? n * 0.004 : .zero), side ? -n : n, bind, look, ao: mix(0.6, 1, ramp(0, 0.3, v)), uv: V2(e, v), flex: V3(0.05, 0.14, 0) * v * v, wave: fs * 2.3 - v * 8)
                }
            }
        }
        for side in [false, true] {
            mesh.grid([20, 8, 4][lod], [8, 4, 2][lod], turned: side) { i, j in
                let u = Float(i) / Float([20, 8, 4][lod]), v = Float(j) / Float([8, 4, 2][lod]) * 2 - 1
                let tear = 1 - 0.35 * ramp(0.45, 0.8, noise(V3(v * 4, 3, 1)))
                let q = linePoint(pennon.map { r.joint[$0] } + [top + V3(0, -0.26, -1.5)], u * tear)
                let p = q + V3(0.012 * sinf(u * 14), v * mix(0.20, 0.07, u), 0), k = u * tear * 4, b = min(3, Int(k))
                let n = V3(side ? -1 : 1, 0, -0.3)
                return mesh.add(p, unit(n), b < 3 ? Bind(pennon[b], pennon[b + 1], ramp(0.4, 1, k - Float(b))) : Bind(pennon[3]), Look(tint: V3(0.13, 0.115, 0.092) * (0.6 + 0.7 * noise(p * 9)), rough: 0.9, relief: 0.8, kind: Kind.cloth), uv: V2(u, v), flex: V3(0.14, 0, 0) * u, wave: -u * 9 + v)
            }
        }
        let sides = [10, 6, 4][lod]
        let hoop = [28, 14, 7][lod], K = seat + V3(0, 0.93, -0.055)
        let arch = (0...hoop).map { i -> V3 in
            let a = mix(-0.42, .pi + 0.42, Float(i) / Float(hoop))
            return K + V3(cosf(a) * 0.235, sinf(a) * 0.265, -0.02 * sinf(a))
        }
        mesh.tube(arch, arch.indices.map { 0.0115 + 0.004 * noise(V3(Float($0) * 0.7, 1, 1)) }, sides, up: ez, bind: { _ in Bind(Rh) }, look: { _, _, q in var l = bronze.toned(0.6 + 0.5 * noise(q * 30)); l.relief = ramp(0.45, 0.7, noise(q * 18)) * 0.8; return l.tinted(V3(0.10, 0.17, 0.135), l.relief * 0.8) })
        for (x, y) in [(Float(-0.235), Float(-0.02)), (0.235, -0.02)] {
            mesh.tube([K + V3(x, y, 0), K + V3(x * 0.45, y + 0.03, 0.05)], [0.008, 0.008], sides, bind: { _ in Bind(Rh) }, look: { _, _, _ in bronze.toned(0.5) })
        }
        for i in 0..<7 where i != 2 {
            let a = mix(0.35, .pi - 0.35, Float(i) / 6), at = K + V3(cosf(a) * 0.235, sinf(a) * 0.265, -0.02 * sinf(a)), drop = V3(cosf(a), sinf(a), -0.1)
            mesh.tube([at, at + drop * 0.030, at + drop * 0.040, at + drop * 0.085, at + drop * 0.115], [0.004, 0.005, 0.014, 0.021, 0.004], sides, flat: 0.35, up: ez, bind: { _ in Bind(Rh) }, look: { _, _, q in bronze.toned(0.5 + 0.7 * noise(q * 45)).tinted(V3(0.10, 0.17, 0.135), noise(q * 25) * 0.6) })
        }
        mesh.tube((0...8).map { mix(foot, top, Float($0) / 8) + V3(0.006 * sinf(Float($0) * 2.1), 0, 0) }, (0...8).map { _ in 0.019 }, sides, bind: { _ in Bind(pole) }, look: { _, _, q in wood.toned(0.7 + 0.6 * noise(q * V3(60, 5, 60))) })
        mesh.tube([top, top + V3(0, 0.13, 0.02), top + V3(0, 0.17, 0.08), top + V3(0, 0.10, 0.13), top + V3(0, 0.06, 0.12)], [0.024, 0.02, 0.016, 0.012, 0.009], sides, bind: { _ in Bind(pole) }, look: { _, _, _ in bronze.toned(0.7) })
        let bellProfile: [(Float, Float)] = [(0.004, 0.0), (0.030, -0.012), (0.042, -0.05), (0.048, -0.10), (0.068, -0.145), (0.062, -0.146), (0.04, -0.10)]
        mesh.tube(bellProfile.map { top + V3(0, 0.05 + $0.1, 0.12) }, bellProfile.map { $0.0 }, sides * 2, up: ez, bind: { _ in Bind(bell) }, look: { i, _, q in var l = bronze.toned(0.8 + 0.4 * noise(q * 30)); l.relief = 0.5 * noise(q * 25); return l })
        for (z, tilt) in [(Float(0.42), Float(0.02)), (-0.12, -0.05)] {
            let ring = (0...28).map { i -> V3 in
                let a = Float(i) / 28 * 2 * .pi
                var lo: Float = 0.1, hi: Float = 1.1
                let d = V3(cosf(a), sinf(a), tilt)
                for _ in 0..<12 { let q = (lo + hi) / 2; if Clay.field(V3(0, 0.05, z) + d * q, clay.blobs.filter { $0.group == 0 && $0.tag == 0 }) < 0 { lo = q } else { hi = q } }
                return V3(0, 0.05, z) + d * (lo + 0.004)
            }
            mesh.tube(ring, ring.map { _ in 0.022 }, sides, flat: 1.7, up: ez, bind: { _ in Bind(z > 0 ? C : M) }, look: { _, _, q in wood.toned(0.6 + 0.5 * noise(q * 30)) })
        }
        let saddle = Clay()
        saddle.limb(V3(0, 0.74, 0.44), V3(0, 0.72, -0.10), 0.16, 0.17, (C, C, C), flat: V2(1.35, 0.62), k: 0.05)
        saddle.limb(V3(0, 0.78, 0.48), V3(0, 0.92, 0.54), 0.06, 0.035, (C, C, C), k: 0.06)
        saddle.limb(V3(-0.16, 0.86, -0.14), V3(0.16, 0.86, -0.14), 0.05, 0.05, (C, C, C), bulge: 0.02, k: 0.08)
        for s in [Float(1), -1] { saddle.limb(V3(s * 0.2, 0.68, 0.15), V3(s * 0.44, 0.32, 0.18), 0.05, 0.05, (C, C, C), flat: V2(0.55, 3.2), up: ez, k: 0.04) }
        Clay.pour(saddle.cast([0], step: steps[lod].2 * 1.2, shade: 0.3), into: mesh) { s in wood.toned(0.7 + 0.5 * noise(s.p * 12)) }
    }
    return m
}

private enum Vane { static let contour: Float = 10, primary: Float = 11, secondary: Float = 12, tail: Float = 13, covert: Float = 14 }

private func vane(_ mesh: Mesh, _ root: V3, _ dir: V3, _ normal: V3, _ length: Float, _ width: Float, _ bind: Bind, _ look: Look, rows: Int, lead: Float = 0, camber: Float = 0.1, droop: Float = 0.08, notch: Float = 0, flex: Float = 0.2, seed: Float, ao: Float = 1, cols: Int = 2, under: Bool = false) {
    let d = unit(dir), n = across(normal, d), x = simd_cross(n, d)
    mesh.grid(cols, rows, turned: !under) { i, j in
        let u = Float(i) / Float(cols) * 2 - 1, v = 1 - powf(1 - Float(j) / Float(rows), 1.7)
        var w: Float
        if look.kind == Vane.primary {
            w = mix(0.34, 1, ramp(0, 0.28, v)) * mix(1, 0.52, notch * ramp(0.46, 0.62, v)) * powf(max(0.05, 1 - powf(v, 9)), 0.5)
            w *= mix(1, 0.86, ramp(0.7, 1, v))
        } else {
            w = mix(0.38, 1, ramp(0, 0.35, v)) * powf(max(0.03, 1 - powf(v, look.kind == Vane.contour ? 3.4 : 6)), 0.5)
        }
        let torn = 1 - 0.16 * ramp(0.60, 0.8, noise(V3(v * 13, seed * 3, u > 0 ? 1 : 4))) * abs(u) * ramp(0.1, 0.4, v)
        let share: Float = u * lead > 0 ? 1 - abs(lead) : 1 + abs(lead)
        let p = root + d * (length * v) + x * (u * width * 0.5 * w * share * torn) - n * (camber * width * u * u * w + droop * length * v * v)
        let nn = unit(n + x * (u * camber * 1.6) + d * (2 * droop * v))
        return mesh.add(p, under ? -nn : nn, bind, look, ao: ao * mix(0.32, 1, ramp(0.0, 0.75, v)), uv: V2(u, v), flex: n * (flex * length * v * v), wave: seed)
    }
}

private func eagle(_ bare: Bool = false) -> Model {
    let m = Model(), r = m.rig, clay = Clay()
    m.span = 9; m.stand = 1.40; m.scale = 0.42; m.girth = 0.42
    m.coats = (0..<4).map { _ in Coat() }
    m.root = r.bone(-1, .zero)
    m.pelvis = r.bone(m.root, V3(0, 0, -0.35))
    m.mid = r.bone(m.root, V3(0, 0, -0.2))
    m.chest = r.bone(m.mid, V3(0, 0, -0.1))
    let neckLine: [V3] = [V3(0, 0.13, 0.72), V3(0, 0.18, 0.85), V3(0, 0.215, 0.98), V3(0, 0.24, 1.09)]
    m.neck = r.chain(m.chest, neckLine)
    let H = V3(0, 0.255, 1.20)
    m.crown = H
    m.head = r.bone(m.neck.last!, H)
    m.jaw = r.bone(m.head, H + V3(0, -0.055, 0.09))
    m.tongue = r.chain(m.jaw, [H + V3(0, -0.07, 0.15), H + V3(0, -0.07, 0.21), H + V3(0, -0.07, 0.26)])
    for s in [Float(1), -1] {
        let c = H + V3(s * 0.094, 0.036, 0.118)
        m.eyes.append(r.bone(m.head, c))
        m.lids.append(r.bone(m.head, c))
        m.lidAxis.append(unit(simd_cross(ey, V3(s * 0.80, 0.0, 0.60))))
    }
    m.mouth = H + V3(0, -0.06, 0.36)
    m.shut = 0.0; m.gape = 0.5
    let P = m.pelvis, C = m.chest
    let rump = r.bone(m.pelvis, V3(0, 0.04, -1.12))
    m.tail = [rump]
    m.tailEnd = V3(0, 0.03, -2.4)
    clay.limb(V3(0, 0.03, -1.28), V3(0, 0.01, -0.75), 0.12, 0.26, (rump, P, P), flat: V2(1.15, 0.9), k: 0.1)
    clay.limb(V3(0, 0.01, -0.75), V3(0, -0.03, -0.05), 0.26, 0.40, (P, P, C), flat: V2(1.02, 1.0), k: 0.12)
    clay.limb(V3(0, -0.03, -0.05), V3(0, -0.02, 0.45), 0.40, 0.36, (C, C, C), flat: V2(1.02, 1.05), k: 0.12)
    clay.limb(V3(0, -0.02, 0.45), V3(0, 0.12, 0.80), 0.36, 0.24, (C, C, m.neck[0]), k: 0.12)
    for k in 0..<4 {
        let a = neckLine[k], b = k < 3 ? neckLine[k + 1] : H + V3(0, 0, -0.02)
        clay.limb(a, b, [0.245, 0.215, 0.185, 0.160][k], [0.215, 0.185, 0.160, 0.142][k], (k == 0 ? C : m.neck[k - 1], m.neck[k], k < 3 ? m.neck[k + 1] : m.head), k: 0.06)
    }
    for s in [Float(1), -1] {
        clay.ball(V3(s * 0.17, -0.17, 0.30), V3(0.21, 0.23, 0.36), C, k: 0.1)
        clay.ball(V3(s * 0.29, 0.12, 0.42), V3(0.14, 0.14, 0.24), C, k: 0.08)
        clay.tag = 2
        clay.ball(V3(s * 0.20, -0.20, -0.30), V3(0.15, 0.24, 0.24), P, k: 0.08)
        clay.tag = 0
        scalyLeg(m, clay, LegPlan(hip: V3(0.19, -0.18, -0.32), knee: V3(0.27, -0.50, 0.06), ankle: V3(0.24, -0.93, -0.34), ball: V3(0.25, -1.385, -0.20), thick: 0.165, toes: [(0.0, 0.29), (0.55, 0.25), (-0.5, 0.25), (3.05, 0.17)], toeSize: 0.044, clawSize: 0.20, hind: true), side: s, root: P, skin: Look(tint: V3(0.35, 0.24, 0.07)), claw: Look(tint: V3(0.028, 0.026, 0.026), rough: 0.22, relief: 0.1, kind: Kind.horn), lods: 4)
    }
    let S = V3(0.33, 0.16, 0.50), E = V3(1.02, 0.22, 0.12), W = V3(1.80, 0.24, 0.66), T = V3(2.30, 0.24, 0.52)
    clay.tag = 1
    for s in [Float(1), -1] {
        func f(_ v: V3) -> V3 { flip(v, s) }
        var w = FlyerWing(side: s)
        w.hum = r.bone(C, f(S)); w.fore = r.bone(w.hum, f(E)); w.hand = r.bone(w.fore, f(W))
        func yaw(_ a: V3, _ b: V3) -> Float { atan2f(-(b.z - a.z), b.x - a.x) }
        w.yawHum = yaw(S, E); w.yawFore = yaw(E, W)
        for k in 0..<10 {
            let t = Float(k) / 9
            w.fingers.append([r.bone(w.hand, f(mix(W + V3(0.02, 0, -0.05), T, powf(t, 0.9))))])
            w.yawFinger.append(mix(1.50, 0.20, powf(t, 0.86)))
        }
        for k in 0..<8 {
            let p = k < 2 ? mix(S, E, 0.35 + 0.4 * Float(k)) : mix(E, W, Float(k - 2) / 5.4)
            w.tips.append(p)
            w.fingers.append([r.bone(k < 2 ? w.hum : w.fore, f(p - V3(0, 0.02, 0.05)))])
            w.yawFinger.append(mix(1.72, 1.50, Float(k) / 7))
        }
        w.alula = r.bone(w.hand, f(W + V3(0.05, 0.02, 0.06)))
        clay.limb(f(S), f(E), 0.135, 0.088, (C, w.hum, w.fore), bulge: 0.02, flat: V2(1.25, 0.8), k: 0.08)
        clay.limb(f(E), f(W), 0.088, 0.062, (w.hum, w.fore, w.hand), bulge: 0.02, flat: V2(1.3, 0.75), k: 0.06)
        clay.limb(f(W), f(T), 0.060, 0.030, (w.fore, w.hand, w.hand), flat: V2(1.3, 0.7), k: 0.05)
        m.wings.append(w)
    }
    clay.tag = 0
    for k in 0..<12 { m.fan.append(r.bone(rump, V3((Float(k) - 5.5) * 0.016, 0.03 - abs(Float(k) - 5.5) * 0.004, -1.20))) }

    clay.group = 1
    clay.tag = 3
    let h: (Float, Float, Float) -> V3 = { H + V3($0, $1, $2) }
    let one = (m.head, m.head, m.head)
    clay.ball(h(0, 0.018, 0.03), V3(0.118, 0.104, 0.150), m.head, k: 0.05)
    clay.limb(h(0, 0.045, 0.02), h(0, 0.030, 0.17), 0.07, 0.048, one, flat: V2(1.15, 0.85), k: 0.04)
    for s in [Float(1), -1] {
        clay.limb(h(s * 0.060, 0.076, 0.03), h(s * 0.093, 0.068, 0.178), 0.026, 0.0115, one, flat: V2(1.3, 0.8), k: 0.034)
        clay.ball(h(s * 0.075, -0.030, 0.06), V3(0.045, 0.06, 0.09), m.head, k: 0.035)
        clay.tag = 5
        clay.ball(h(s * 0.098, 0.036, 0.120), V3(0.034, 0.033, 0.036), m.head, k: 0.012, cut: true)
        clay.tag = 3
    }
    clay.tag = 7
    clay.limb(h(0, 0.010, 0.155), h(0, 0.014, 0.250), 0.058, 0.051, one, flat: V2(0.72, 1.0), k: 0.015)
    clay.tag = 8
    clay.limb(h(0, 0.014, 0.250), h(0, -0.006, 0.335), 0.050, 0.038, one, flat: V2(0.68, 1.02), k: 0.01)
    clay.limb(h(0, -0.006, 0.335), h(0, -0.052, 0.372), 0.038, 0.022, one, flat: V2(0.68, 1.0), k: 0.012)
    clay.limb(h(0, -0.052, 0.372), h(0, -0.108, 0.368), 0.022, 0.004, one, flat: V2(0.7, 1.0), up: ez, k: 0.01)
    clay.tag = 4
    clay.limb(h(0, -0.066, 0.10), h(0, -0.060, 0.335), 0.028, 0.026, one, flat: V2(1.5, 0.75), k: 0.006, cut: true)
    for s in [Float(1), -1] {
        clay.tag = 5
        clay.limb(h(s * 0.048, 0.030, 0.232), h(s * 0.022, 0.026, 0.240), 0.0085, 0.006, one, flat: V2(1, 1.7), k: 0.004, cut: true)
    }
    clay.group = 2
    clay.tag = 6
    let jj = (m.jaw, m.jaw, m.jaw)
    clay.limb(h(0, -0.075, 0.05), h(0, -0.070, 0.20), 0.045, 0.036, (m.head, m.jaw, m.jaw), flat: V2(1.0, 0.62), k: 0.02)
    clay.limb(h(0, -0.070, 0.20), h(0, -0.062, 0.318), 0.036, 0.021, jj, flat: V2(0.92, 0.6), k: 0.01)
    clay.tag = 4
    clay.limb(h(0, -0.040, 0.08), h(0, -0.036, 0.32), 0.024, 0.016, jj, flat: V2(1.1, 0.8), k: 0.006, cut: true)
    clay.tag = 0

    let tarsus: Float = -1.20
    func tone(_ p: V3) -> V3 {
        let n = noise(p * 7), broad = cloudy(p * 2.2)
        var c = mix(V3(0.060, 0.043, 0.031), V3(0.115, 0.079, 0.051), clamp(broad * 1.4 - 0.2))
        let nape = ramp(0.55, 0.98, p.z) * ramp(-0.05, 0.22, p.y)
        c = mix(c, mix(V3(0.27, 0.185, 0.095), V3(0.36, 0.29, 0.19), n), nape * 0.85)
        let breast = ramp(-0.05, -0.35, p.y) * ramp(1.0, 0.5, p.z)
        c = mix(c, V3(0.17, 0.125, 0.085), breast * ramp(0.45, 0.7, noise(p * V3(16, 5, 5))) * 0.7)
        if p.y < -0.35 { c = mix(c, V3(0.155, 0.115, 0.078), 0.6) }
        return c * (0.75 + 0.5 * n)
    }
    func paint(_ s: Clay.Spot) -> Look {
        let p = s.p
        if s.tag == 4 { return Look(tint: V3(0.24, 0.10, 0.08), rough: 0.35, relief: 0.2, plain: 1, gloss: 0.9) }
        if s.tag == 7 || s.tag == 8 || s.tag == 6 || (s.tag == 3 && p.z - H.z > 0.13) {
            let q = p - H, low = s.tag == 6
            let edge = q.z + 0.008 * (noise(p * 55) - 0.5)
            let cere = low ? ramp(0.05, 0.10, edge) : ramp(0.138, 0.172, edge), horn = low ? ramp(0.14, 0.20, edge) : ramp(0.228, 0.266, edge)
            let tip = ramp(0.24, 0.345, q.z)
            let skin = mix(V3(0.085, 0.062, 0.038), V3(0.40, 0.265, 0.060) * (0.7 + 0.4 * noise(p * 60)), cere * ramp(0.066, 0.052, q.y))
            let beak = mix(V3(0.15, 0.145, 0.135), V3(0.022, 0.022, 0.025), tip) * (0.8 + 0.4 * noise(p * V3(90, 30, 30)))
            return Look(tint: mix(skin, beak, horn), rough: mix(0.5, 0.28, horn), relief: mix(0.2, 0.08, horn), density: 1, plain: 1, gloss: 0.2 * horn)
        }
        if s.tag == 5 { return Look(tint: V3(0.03, 0.026, 0.022), rough: 0.5, relief: 0.2, plain: 1, gloss: 0.4) }
        if s.tag == 2 && p.y < tarsus { return Look(tint: V3(0.36, 0.25, 0.075) * (0.7 + 0.5 * noise(p * 26)), rough: 0.5, relief: 1, density: 1, plain: 0.1) }
        return Look(tint: tone(p) * 0.42, rough: 0.92, relief: 0.03, density: 1, plain: 1)
    }
    func flow(_ p: V3, _ tag: Int32) -> V3 {
        if tag == 1 && abs(p.x) > 0.42 { return V3((p.x < 0 ? -1 : 1) * 0.22, 0, -1) }
        if tag == 2 && p.y < -0.30 { return V3(0, -1, mix(-0.95, -0.45, ramp(-0.62, -0.95, p.y))) }
        if p.z > H.z - 0.05 { return V3(p.x * 1.2, p.y > H.y ? -0.12 : -0.45, -1) }
        return V3(p.x * 0.25, -0.12, -1)
    }

    m.mark = clay.mark()
    guard !bare else { return m }
    let cast = clay.cast([0], step: 0.026, shade: 0.4), crown = clay.cast([1], step: 0.0085, shade: 0.18)
    let steps: [(Float, Float)] = [(0.03, 0.0058), (0.06, 0.017), (0.10, 0.04), (0.20, 0.10)]
    DispatchQueue.concurrentPerform(iterations: 4) { lod in
        let mesh = m.coats[lod].hide, quill = m.coats[lod].vane
        Clay.pour(clay.cast([0], step: steps[lod].0, shade: 0.4), into: mesh, paint: paint)
        Clay.pour(clay.cast([1], step: steps[lod].1, shade: 0.16), into: mesh, paint: paint)
        Clay.pour(clay.cast([2], step: steps[lod].1, shade: 0.16), into: mesh, paint: paint)
        if lod < 3 {
            for (i, s) in [Float(1), -1].enumerated() {
                eyeball(m, mesh, r.joint[m.eyes[i]], V3(s * 0.80, 0.0, 0.60), 0.0335, bone: m.eyes[i], lid: m.lids[i], look: Look(tint: V3(0.62, 0.31, 0.035), rough: 0.04), skin: Look(tint: V3(0.07, 0.055, 0.035), rough: 0.5, relief: 0.4, density: 1, plain: 1), lod: lod, code: 2, open: 0.86)
            }
            let tongue = (0...6).map { h(0, -0.052, 0.10 + 0.03 * Float($0)) }
            mesh.tube(tongue, (0...6).map { 0.0105 * powf(1 - Float($0) / 6.3, 0.5) }, 6, flat: 1.8, bind: { Bind(m.tongue[min(2, $0 / 2)]) }, look: { _, _, _ in Look(tint: V3(0.30, 0.12, 0.10), rough: 0.35, plain: 1, gloss: 1) })
        }
        var dice = Dice(state: 12)
        if lod < 3 {
            let gap = [Float(1), 1.75, 3.6][lod], grow = [Float(1), 1.45, 2.5][lod], rows = [5, 3, 1][lod]
            func scatter(_ spots: [Clay.Spot], _ spacing: (Clay.Spot) -> Float, _ size: (Clay.Spot) -> (Float, Float), _ keep: (Clay.Spot) -> Bool) {
                var taken: [SIMD3<Int32>: [V3]] = [:]
                let cell: Float = 0.12 * gap
                var order = Array(spots.indices)
                for i in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(i, min(i, Int(dice.roll(0, 1) * Float(i + 1)))) }
                for i in order {
                    let s = spots[i]
                    guard keep(s) else { continue }
                    let space = spacing(s) * gap
                    let g = (s.p / cell).rounded(.down), c = SIMD3(Int32(g.x), Int32(g.y), Int32(g.z))
                    var free = true
                    search: for x in -1...1 { for y in -1...1 { for z in -1...1 {
                        for q in taken[c &+ SIMD3(Int32(x), Int32(y), Int32(z))] ?? [] where simd_distance_squared(q, s.p) < space * space { free = false; break search }
                    } } }
                    guard free else { continue }
                    taken[c, default: []].append(s.p)
                    let t = across(flow(s.p, s.tag), s.n), (l, w) = size(s)
                    let lift: Float = 0.055 + dice.roll(-0.03, 0.04)
                    let d = unit(t + s.n * lift + simd_cross(s.n, t) * dice.roll(-0.14, 0.14))
                    vane(quill, s.p + s.n * 0.003, d, s.n, l * grow * dice.roll(0.85, 1.15), w * grow * dice.roll(0.9, 1.1), s.bind, Look(tint: tone(s.p) * dice.roll(0.78, 1.22), rough: 0.62, kind: Vane.contour), rows: rows, camber: 0.13, droop: 0.13, flex: 0.12, seed: dice.roll(0, 30), ao: mix(0.5, 1, s.ao))
                }
            }
            scatter(cast.0, { s in s.tag == 1 && abs(s.p.x) > 0.5 ? 0.040 : s.p.y < -0.6 ? 0.036 : s.p.z > 0.8 ? 0.030 : 0.041 }, { s in
                if s.tag == 1 && abs(s.p.x) > 0.5 { return (0.115, 0.062) }
                if s.tag == 2 && s.p.y < -0.25 { let near = ramp(0.34, 0.10, simd_length(V2(s.p.y + 0.52, s.p.z - 0.04))); return s.p.y > -0.8 ? (mix(0.32, 0.15, near), mix(0.110, 0.080, near)) : (0.17, 0.06) }
                if s.p.z > 0.72 { return (0.18, 0.052) }
                return (0.24, 0.118)
            }, { s in !(s.tag == 2 && s.p.y < tarsus) && !(s.p.z > 1.11 && s.n.z > 0.35) })
            scatter(crown.0, { s in 0.0105 + 0.012 * ramp(0.10, -0.08, s.p.z - H.z) }, { s in
                let back = ramp(0.14, -0.10, s.p.z - H.z)
                return (mix(0.034, 0.115, back), mix(0.0145, 0.042, back))
            }, { s in
                let q = s.p - H
                let eye = simd_distance(V3(abs(q.x), q.y, q.z), V3(0.096, 0.036, 0.120))
                return s.tag == 3 && q.z < 0.165 && eye > 0.039 && !(q.z > 0.135 && q.y < 0.05)
            })
        }
        let rows = [18, 8, 4, 2][lod], cols = [4, 2, 2, 1][lod]
        for w in m.wings {
            let s = w.side
            func f(_ v: V3) -> V3 { flip(v, s) }
            let edge = s
            for face in 0..<2 {
                let under = face == 1, off: Float = under ? -0.004 : 0
                for k in 0..<10 {
                    let y = w.yawFinger[k], d = f(V3(cosf(y), 0, -sinf(y)))
                    let len = [Float(1.32), 1.40, 1.50, 1.62, 1.76, 1.90, 2.00, 2.02, 1.92, 1.70][k] * (0.95 + 0.09 * noise(V3(Float(k) * 4.7, s * 3, 8)))
                    let shade = Look(tint: V3(0.052, 0.042, 0.035) * (0.85 + 0.3 * noise(V3(Float(k) * 3, 1, 1))), rough: 0.5, relief: Float(k), kind: Vane.primary)
                    vane(quill, r.joint[w.fingers[k][0]] + V3(0, -0.030 + Float(k) * 0.0055 + off, 0), d, ey, len, 0.35, Bind(w.fingers[k][0]), shade, rows: rows, lead: 0.42 * edge, camber: 0.10, droop: 0.02, notch: ramp(2.5, 6, Float(k)), flex: 0.30, seed: Float(k) * 1.7 + s, cols: cols, under: under)
                }
                for k in 0..<17 {
                    let t = Float(k) / 16 * 6.99, b = Int(t), q = t - Float(b)
                    let i0 = w.fingers[10 + b][0], i1 = w.fingers[10 + min(7, b + 1)][0]
                    let y = mix(w.yawFinger[10 + b], w.yawFinger[10 + min(7, b + 1)], q)
                    vane(quill, mix(r.joint[i0], r.joint[i1], q) + V3(0, -0.045 + Float(k) * 0.0012 + off, 0), f(V3(cosf(y), 0, -sinf(y))), ey, mix(0.98, 1.24, ramp(0, 6, Float(k))) * (0.94 + 0.11 * noise(V3(Float(k) * 3.9, s * 5, 2))), 0.235, Bind(i0, i1, q), Look(tint: V3(0.066, 0.051, 0.040) * (0.8 + 0.4 * noise(V3(Float(k) * 5, 3, 1))), rough: 0.55, relief: Float(k), kind: Vane.secondary), rows: max(2, rows * 2 / 3), lead: 0.2 * edge, camber: 0.10, droop: 0.05, flex: 0.2, seed: Float(k) * 2.3 + s, cols: cols, under: under)
                }
            }
            let sets: [(Float, Float, Int, Float, Float)] = [(-0.06, 0.62, 30, 0.036, 0.165), (0.0, 0.44, 34, 0.062, 0.145), (0.055, 0.30, 38, 0.078, 0.115), (0.095, 0.21, 44, 0.074, 0.088), (0.120, 0.15, 48, 0.052, 0.068)]
            for (row, set) in sets.enumerated() where row < [5, 4, 2, 1][lod] {
                for face in 0..<(lod < 3 ? 2 : 1) {
                    let up: Float = face == 0 ? 1 : -1
                    let count = [set.2, set.2 * 3 / 4, set.2 / 2, 9][lod]
                    for k in 0..<count {
                        let t = (Float(k) + dice.roll(-0.2, 0.2)) / Float(count - 1) * 17
                        let b = Int(clamp(t, 0, 16.99)), q = clamp(t - Float(b))
                        func slot(_ i: Int) -> Int { i < 8 ? 10 + i : i - 8 }
                        let i0 = slot(b), i1 = slot(min(17, b + 1))
                        let y = mix(w.yawFinger[i0], w.yawFinger[i1], q)
                        let arm = mix(r.joint[w.fingers[i0][0]], r.joint[w.fingers[i1][0]], q)
                        let outer = ramp(11, 17, t)
                        let base = arm + V3(0, set.3 * up * mix(1, 0.6, outer), 0.05 + set.0 * mix(1, 0.55, outer))
                        let d = f(V3(cosf(y), 0, -sinf(y))) + V3(0, up * -0.02, 0)
                        let c = mix(tone(arm * 1.4 + V3(0, 0.0, Float(row))), V3(0.20, 0.145, 0.09), row == 1 ? 0.35 : row == 2 ? 0.15 : 0)
                        vane(quill, base, d, V3(0, up, 0), set.1 * mix(1, 0.9, outer) * dice.roll(0.92, 1.08) * [1, 1, 1.25, 1.6][lod], set.4 * [1, 1.35, 2.0, 5][lod], Bind(w.fingers[i0][0], w.fingers[i1][0], q), Look(tint: c * dice.roll(0.8, 1.2) * (face == 0 ? 1 : 1.25), rough: 0.6, kind: Vane.covert), rows: [6, 3, 2, 1][lod], camber: 0.12, droop: 0.05, flex: 0.13, seed: dice.roll(0, 40), ao: 0.95)
                    }
                }
            }
            for k in 0..<3 {
                vane(quill, f(W + V3(0.04 + Float(k) * 0.03, 0.035, 0.07)), f(V3(0.86, 0, -0.42)), ey, 0.42 - Float(k) * 0.07, 0.095, Bind(w.alula), Look(tint: V3(0.05, 0.04, 0.033), rough: 0.5, relief: 2, kind: Vane.secondary), rows: max(2, rows / 3), flex: 0.12, seed: Float(k))
            }
        }
        for k in 0..<12 {
            for face in 0..<2 {
                let c = Float(k) - 5.5
                vane(quill, r.joint[m.fan[k]] + V3(0, face == 1 ? -0.004 : 0, 0), V3(0, 0, -1), ey, 1.28 - 0.012 * c * c, 0.215, Bind(m.fan[k]), Look(tint: V3(0.075, 0.060, 0.048), rough: 0.55, relief: Float(k), kind: Vane.tail), rows: max(2, rows * 2 / 3), lead: c > 0 ? 0.2 : -0.2, camber: 0.08, droop: 0.03, flex: 0.2, seed: Float(k) * 3.1, cols: cols, under: face == 1)
            }
        }
    }
    return m
}

private final class Grain {
    static let shared = Grain()
    let scales: MTLTexture?, folds: MTLTexture?, web: MTLTexture?

    private init() {
        let device = MTLCreateSystemDefaultDevice()
        scales = device.flatMap { d in Larder.texture("scales", d, .rgba16Float, 512, 512, 8) { Grain.relief(d, 512) { u, v in Grain.plates(u, v) } } }
        folds = device.flatMap { d in Larder.texture("folds", d, .rgba16Float, 512, 512, 8) { Grain.relief(d, 512) { u, v in Grain.creases(u, v) } } }
        web = device.flatMap { d in Larder.texture("web", d, .rgba8Unorm, 2048, 1024, 4) { Grain.veins(d) } }
    }

    private static func cells(_ u: Float, _ v: Float, _ g: Int32, _ seed: Int32, _ jitter: Float) -> (Float, Float, Float) {
        let x = u * Float(g), y = v * Float(g), ix = Int32(floorf(x)), iy = Int32(floorf(y))
        var a: Float = 9, b: Float = 9, id: Float = 0
        for j in Int32(-1)...1 { for i in Int32(-1)...1 {
            let cx = ix + i, cy = iy + j
            let wx = ((cx % g) + g) % g, wy = ((cy % g) + g) % g
            let px = Float(cx) + (g == 22 && wy % 2 == 1 ? 1.0 : 0.5) + (hash(wx, wy, seed) - 0.5) * jitter, py = Float(cy) + 0.5 + (hash(wx, wy, seed + 1) - 0.5) * jitter
            let grow = 0.82 + 0.36 * hash(wx, wy, seed + 2)
            let d = hypotf((x - px) * 0.92, (y - py) * 1.08) / grow
            if d < a { b = a; a = d; id = hash(wx, wy, seed + 3) } else if d < b { b = d }
        } }
        return (a, b, id)
    }
    private static func soft(_ u: Float, _ v: Float, _ g: Int32, _ seed: Int32) -> Float {
        let x = u * Float(g), y = v * Float(g), ix = Int32(floorf(x)), iy = Int32(floorf(y))
        let fx = x - Float(ix), fy = y - Float(iy), sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        func h(_ i: Int32, _ j: Int32) -> Float { hash(((i % g) + g) % g, ((j % g) + g) % g, seed) }
        return mix(mix(h(ix, iy), h(ix + 1, iy), sx), mix(h(ix, iy + 1), h(ix + 1, iy + 1), sx), sy)
    }
    private static func plates(_ u: Float, _ v: Float) -> (Float, Float) {
        let wu = u + (soft(u, v, 7, 91) - 0.5) * 0.03, wv = v + (soft(u, v, 7, 92) - 0.5) * 0.03
        let (a, b, id) = cells(wu, wv, 22, 5, 0.52)
        let gap = ramp(0.02, 0.30, b - a)
        let dome = 1 - min(1, a * a * 1.1)
        let keel = powf(max(0, 1 - a * 1.8), 2) * 0.25
        let rough = (soft(u, v, 90, 7) - 0.5) * 0.10 + (soft(u, v, 170, 8) - 0.5) * 0.06
        return (gap * (0.62 + 0.38 * dome + keel + rough) * (0.86 + 0.28 * id), id)
    }
    private static func creases(_ u: Float, _ v: Float) -> (Float, Float) {
        let wu = u + (soft(u, v, 5, 11) - 0.5) * 0.09 + (soft(u, v, 23, 13) - 0.5) * 0.014
        let wv = v + (soft(u, v, 5, 12) - 0.5) * 0.09 + (soft(u, v, 23, 14) - 0.5) * 0.014
        var h: Float = 1, id: Float = 0
        for (g, w, wide) in [(Int32(9), Float(0.42), Float(0.16)), (21, 0.30, 0.24), (48, 0.20, 0.36)] {
            let (a, b, k) = cells(wu, wv, g, 40 + g, 0.95)
            h -= w * powf(1 - ramp(0, wide, b - a), 1.5) * (0.4 + 0.9 * soft(u, v, 4, 60 + g))
            if g == 21 { id = k }
        }
        h += (soft(u, v, 120, 3) - 0.5) * 0.08
        return (h, id)
    }

    private static func relief(_ device: MTLDevice, _ n: Int, _ shape: @escaping (Float, Float) -> (Float, Float)) -> MTLTexture? {
        var field = [(Float, Float)](repeating: (0, 0), count: n * n)
        field.withUnsafeMutableBufferPointer { out in
            let base = UnsafeMutableBufferPointer(rebasing: out[...])
            DispatchQueue.concurrentPerform(iterations: n) { y in
                for x in 0..<n { base[y * n + x] = shape((Float(x) + 0.5) / Float(n), (Float(y) + 0.5) / Float(n)) }
            }
        }
        var level = [V4](repeating: .zero, count: n * n)
        let unit = Float(n) / 22 / 2
        for y in 0..<n { for x in 0..<n {
            let dx = field[y * n + (x + 1) % n].0 - field[y * n + (x + n - 1) % n].0
            let dy = field[((y + 1) % n) * n + x].0 - field[((y + n - 1) % n) * n + x].0
            level[y * n + x] = V4(dx * unit, dy * unit, field[y * n + x].0, field[y * n + x].1)
        } }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: n, height: n, mipmapped: true)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        var size = n, mip = 0
        while size >= 1 {
            let half = level.flatMap { [Float16($0.x), Float16($0.y), Float16($0.z), Float16($0.w)] }
            half.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: mip, withBytes: $0.baseAddress!, bytesPerRow: size * 8) }
            guard size > 1 else { break }
            let s = size / 2
            level = (0..<(s * s)).map { i in
                let x = i % s * 2, y = i / s * 2
                return (level[y * size + x] + level[y * size + x + 1] + level[(y + 1) * size + x] + level[(y + 1) * size + x + 1]) / 4
            }
            size = s
            mip += 1
        }
        return texture
    }

    private static func veins(_ device: MTLDevice) -> MTLTexture? {
        let tile = 512, w = tile * 4, h = tile * 2
        func sheet(_ fill: CGFloat, _ draw: (CGContext, Int, inout Dice) -> Void) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: w * h)
            bytes.withUnsafeMutableBytes { raw in
                guard let g = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
                g.setFillColor(gray: fill, alpha: 1)
                g.fill(CGRect(x: 0, y: 0, width: w, height: h))
                g.translateBy(x: 0, y: CGFloat(h))
                g.scaleBy(x: 1, y: -1)
                g.setLineCap(.round)
                g.setLineJoin(.round)
                for k in 0..<8 {
                    var dice = Dice(state: UInt64(k * 71 + 13))
                    g.saveGState()
                    g.clip(to: CGRect(x: k % 4 * tile, y: k / 4 * tile, width: tile, height: tile))
                    g.translateBy(x: CGFloat(k % 4 * tile), y: CGFloat(k / 4 * tile))
                    draw(g, k, &dice)
                    g.restoreGState()
                }
            }
            return bytes
        }
        let size = Float(tile)
        func vessel(_ g: CGContext, _ from: V2, _ angle: Float, _ width: Float, _ length: Float, _ depth: Int, _ dice: inout Dice) {
            var p = from, a = angle, left = length, w = width
            var branches: [(V2, Float, Float, Float)] = []
            while left > 0 && w > 0.35 {
                let step: Float = 9
                a += dice.roll(-0.20, 0.20)
                let q = p + V2(cosf(a), sinf(a)) * step
                g.setStrokeColor(gray: CGFloat(min(1, 0.35 + w * 0.13)), alpha: 0.85)
                g.setLineWidth(CGFloat(w))
                g.move(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                g.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y)))
                g.strokePath()
                if depth < 5 && dice.roll(0, 1) < 0.135 { branches.append((q, a + (dice.roll(0, 1) < 0.5 ? -1 : 1) * dice.roll(0.45, 1.05), w * dice.roll(0.5, 0.72), left * dice.roll(0.5, 0.8))) }
                p = q
                left -= step
                w *= 0.978
            }
            for b in branches { vessel(g, b.0, b.1, b.2, b.3, depth + 1, &dice) }
        }
        let red = sheet(0) { g, k, dice in
            for i in 0..<7 {
                let side = i % 2 == 0
                vessel(g, V2(side ? 0 : size, size * (0.02 + 0.125 * Float(i))), side ? dice.roll(0.5, 1.0) : .pi - dice.roll(0.5, 1.0), dice.roll(2.4, 4.6), size * dice.roll(0.55, 0.95), 0, &dice)
            }
            for _ in 0..<3 { vessel(g, V2(dice.roll(0.2, 0.8) * size, 0), dice.roll(1.2, 1.9), dice.roll(2, 3.8), size * 0.8, 1, &dice) }
        }
        let green = sheet(0) { g, _, dice in
            for _ in 0..<150 {
                var p = V2(dice.roll(-40, size), dice.roll(0, size)), a = dice.roll(-0.22, 0.22)
                g.setStrokeColor(gray: CGFloat(dice.roll(0.25, 0.8)), alpha: 0.7)
                g.setLineWidth(CGFloat(dice.roll(0.8, 2.4)))
                g.move(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                for _ in 0..<Int(dice.roll(6, 30)) {
                    a += dice.roll(-0.13, 0.13)
                    p += V2(cosf(a), sinf(a)) * 14
                    g.addLine(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                }
                g.strokePath()
            }
        }
        let blue = sheet(1) { g, k, dice in
            g.setFillColor(gray: 0, alpha: 1)
            func gash(_ c: V2, _ r: V2, _ tilt: Float) {
                let n = 26
                for i in 0...n {
                    let a = Float(i) / Float(n) * 2 * .pi, w = dice.roll(0.62, 1.22)
                    let o = V2(cosf(a) * r.x, sinf(a) * r.y) * w
                    let q = c + V2(o.x * cosf(tilt) - o.y * sinf(tilt), o.x * sinf(tilt) + o.y * cosf(tilt))
                    if i == 0 { g.move(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) } else { g.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) }
                }
                g.fillPath()
            }
            guard k < 5 else { return }
            for _ in 0..<[2, 3, 5, 3, 4][k] { gash(V2(dice.roll(0.14, 0.86), dice.roll(0.42, 0.93)) * size, V2(dice.roll(4, 11), dice.roll(9, 30)), dice.roll(-0.5, 0.5)) }
            for _ in 0..<[3, 4, 6, 4, 5][k] { gash(V2(dice.roll(0.1, 0.9), 1.0) * size, V2(dice.roll(6, 20), dice.roll(18, 74)), dice.roll(-0.25, 0.25)) }
            if k == 2 { gash(V2(0.44, 0.74) * size, V2(34, 74), 0.35) }
        }
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) { bytes[i * 4] = red[i]; bytes[i * 4 + 1] = green[i]; bytes[i * 4 + 2] = blue[i] }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan), let queue = device.makeCommandQueue(), let c = queue.makeCommandBuffer(), let blit = c.makeBlitCommandEncoder() else { return nil }
        bytes.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        c.commit()
        c.waitUntilCompleted()
        return texture
    }
}

private enum Row { static let bones = 150, world = 150, wounds = 151, count = 154 }

private let bodyVertex = """
#pragma arguments
texture2d<float> flyerRig;
FLYERWORDS
#pragma varyings
float3 flyerRest;
float3 flyerAxis;
float4 flyerLook;
float4 flyerMore;
float4 flyerSoak;

#pragma body
float fsize = length(scn_node.modelTransform[0].xyz);
uint fband = uint((fsize - 1.0) * 100.0 + 0.5) * 4u;
float2 fa = _geometry.texcoords[0], fb = _geometry.texcoords[1], fc = _geometry.texcoords[2], fd = _geometry.texcoords[3];
float2 fe = _geometry.texcoords[4], ff = _geometry.texcoords[5], fg = _geometry.texcoords[6];
uint fids = uint(fa.x + 0.5);
uint3 fbone = uint3(fids % 128u, (fids / 128u) % 128u, fids / 16384u);
float3 fw = float3(fa.y, fb.x, max(0.0, 1.0 - fa.y - fb.x));
float4 r0 = 0.0, r1 = 0.0, r2 = 0.0, r3 = 0.0;
for (int i = 0; i < 3; ++i) {
    if (fw[i] < 0.002) continue;
    r0 += flyerRig.read(uint2(fband + 0u, fbone[i])) * fw[i];
    r1 += flyerRig.read(uint2(fband + 1u, fbone[i])) * fw[i];
    r2 += flyerRig.read(uint2(fband + 2u, fbone[i])) * fw[i];
    r3 += flyerRig.read(uint2(fband + 3u, fbone[i])) * fw[i];
}
float4 fworld = flyerRig.read(uint2(fband + 0u, 150));
float3 fp = _geometry.position.xyz, fn = _geometry.normal;
out.flyerRest = fp;
out.flyerAxis = fn;
float fwave = sin(fworld.x * 8.3 + fg.y) * 0.62 + sin(fworld.x * 17.9 + fg.y * 2.3 + fp.x * 1.7) * 0.38;
fp += float3(ff, fg.x) * (r3.x + r3.y * fwave);
_geometry.position = float4(dot(r0, float4(fp, 1.0)), dot(r1, float4(fp, 1.0)), dot(r2, float4(fp, 1.0)), 1.0);
_geometry.normal = normalize(float3(dot(r0.xyz, fn), dot(r1.xyz, fn), dot(r2.xyz, fn)));
out.flyerLook = float4(fc, fd);
out.flyerMore = float4(fe, fb.y, _geometry.color.a);
out.flyerSoak = float4(fworld.yzw, flyerRig.read(uint2(fband + 2u, 150)).z);
FLYERCAST
_geometry.position.xyz /= fsize;
_geometry.color.a = 1.0;
"""

private let filmVertex = """
#pragma arguments
texture2d<float> flyerRig;
FLYERWORDS
#pragma varyings
float4 flyerWeb;
float4 flyerSoak;
float flyerThick;

#pragma declaration
static float3 flyerCarry(texture2d<float> rig, uint b, uint k, float3 p) {
    float4 q = float4(p, 1.0);
    return float3(dot(rig.read(uint2(b + 0u, k)), q), dot(rig.read(uint2(b + 1u, k)), q), dot(rig.read(uint2(b + 2u, k)), q));
}
static float3 flyerRise(texture2d<float> rig, uint b, uint k) {
    return float3(rig.read(uint2(b + 0u, k)).y, rig.read(uint2(b + 1u, k)).y, rig.read(uint2(b + 2u, k)).y);
}

#pragma body
float fsize = length(scn_node.modelTransform[0].xyz);
uint fband = uint((fsize - 1.0) * 100.0 + 0.5) * 4u;
float2 fa = _geometry.texcoords[0], fb = _geometry.texcoords[1], fc = _geometry.texcoords[2], fd = _geometry.texcoords[3];
float2 fe = _geometry.texcoords[4], ff = _geometry.texcoords[5], fg = _geometry.texcoords[6];
uint ka = uint(fa.x + 0.5), kb = uint(fb.x + 0.5);
float3 pa = _geometry.position.xyz, pb = float3(fc, fd.x);
float3 qa = flyerCarry(flyerRig, fband, ka % 128u, pa) * fa.y, qb = flyerCarry(flyerRig, fband, kb % 128u, pb) * fb.y;
if (fa.y < 0.999) qa += flyerCarry(flyerRig, fband, ka / 128u, pa) * (1.0 - fa.y);
if (fb.y < 0.999) qb += flyerCarry(flyerRig, fband, kb / 128u, pb) * (1.0 - fb.y);
float3 na = flyerRise(flyerRig, fband, ka % 128u) * fa.y, nb = flyerRise(flyerRig, fband, kb % 128u) * fb.y;
if (fa.y < 0.999) na += flyerRise(flyerRig, fband, ka / 128u) * (1.0 - fa.y);
if (fb.y < 0.999) nb += flyerRise(flyerRig, fband, kb / 128u) * (1.0 - fb.y);
float4 fworld = flyerRig.read(uint2(fband + 0u, 150));
float4 fair = flyerRig.read(uint2(fband + 3u, uint(ff.y + 0.5)));
float fu = fd.y, fv = fe.x, fedge = fg.x;
float3 span = qb - qa;
float cur = max(length(span), 0.0001);
float3 along = span / cur;
float3 up = normalize(mix(normalize(na), normalize(nb), fu) + float3(0.0, 0.0001, 0.0));
up = normalize(up - along * dot(up, along));
float excess = sqrt(max(0.0, ff.x * ff.x - cur * cur));
float hang = 4.0 * fu * (1.0 - fu), hangD = 4.0 - 8.0 * fu;
float depth = smoothstep(0.0, 0.35, fv);
float taut = saturate(1.0 - excess / max(ff.x, 0.001) * 1.6);
float inner = step(3.5, fmod(fe.y, 8.0)) - step(5.5, fmod(fe.y, 8.0));
float bow = fair.x * 0.085 * ff.x * taut * depth;
float many = smoothstep(0.7, 2.3, ff.x + 0.35 * sin(fe.y * 2.4 + 0.6) + 0.12 * sin(fu * 6.28318 + fe.y));
float pleat = excess * 0.275 * saturate(hang * 2.0) * mix(1.0, 0.16, fair.w);
pleat *= 1.0 - 0.65 * inner;
float2 fold = pleat * float2(0.5 * (1.0 - many), 0.33333 * many);
float2 turn = float2(12.56637, 18.84956) * fu;
float drop = excess * 0.10 * inner;
float gust = fair.y * ff.x * 0.018 * fedge * fedge * saturate(hang * 1.5);
float ripple = fworld.x * 15.0 - fv * 11.0 + fe.y * 1.7;
float shiver = sin(ripple + fu * 5.0) * 0.6 + sin(ripple * 1.73 + fu * 11.0) * 0.4;
float lift = (bow - drop) * hang + dot(fold, sin(turn)) + gust * shiver;
float slope = ((bow - drop) * hangD + dot(fold, cos(turn) * float2(12.56637, 18.84956)) + gust * (cos(ripple + fu * 5.0) * 3.0 + cos(ripple * 1.73 + fu * 11.0) * 4.4)) / max(cur, ff.x * 0.12);
_geometry.position = float4(mix(qa, qb, fu) + up * lift, 1.0);
_geometry.normal = normalize(up - along * clamp(slope, -2.2, 2.2));
out.flyerWeb = float4(fu, fv, fe.y, fedge);
out.flyerThick = _geometry.color.a;
out.flyerSoak = float4(fworld.yzw, fair.z);
FLYERCAST
_geometry.position.xyz /= fsize;
_geometry.color.a = 1.0;
"""

private let fadeCode = """
float4 fveil = flyerRig.read(uint2(fband + 2u, 150));
float ffade = flyerRig.read(uint2(fband + 1u, 150))[int(flyerStep + 0.5)];
float fdots = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715)))) / max(fveil.y, 0.0001);
if (fdots > 1.0 || (ffade >= 0.0 ? fdots > ffade : fdots < -ffade)) discard_fragment();
"""

private let castCode = """
float fcast = flyerRig.read(uint2(fband + 2u, 150)).x;
_geometry.position.xyz = (_geometry.position.xyz - _geometry.normal * flyerInset) * fcast;
"""

private let bumpCode = """
static float3 flyerBump(float3 n, float3 px, float3 py, float hx, float hy, float3 v) {
    float3 a = cross(py, n), b = cross(n, px);
    float det = dot(px, a);
    float3 g = (a * hx + b * hy) * (det < 0.0 ? -1.0 : 1.0) / max(abs(det), 1e-12);
    g *= smoothstep(0.04, 0.42, abs(dot(n, v)));
    float steep = length(g);
    g *= min(1.0, 0.85 / max(steep, 0.0001));
    return normalize(n - g);
}
static float3 flyerFace(float3 n, float3 was, float3 v) {
    float side = dot(was, v) < 0.0 ? -1.0 : 1.0;
    float lean = dot(n, v) * side;
    return lean < 0.08 ? normalize(n + v * side * (0.08 - lean)) : n;
}
static float flyerCalm(float rough, float3 n) {
    float3 a = dfdx(n), b = dfdy(n);
    float r = rough * rough;
    float wide = sqrt(sqrt(saturate(r * r + min(dot(a, a) + dot(b, b), 0.6))));
    return wide;
}
static float flyerHash(float3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
static float flyerNoise(float3 x) {
    float3 i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(flyerHash(i), flyerHash(i + float3(1, 0, 0)), f.x), mix(flyerHash(i + float3(0, 1, 0)), flyerHash(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(flyerHash(i + float3(0, 0, 1)), flyerHash(i + float3(1, 0, 1)), f.x), mix(flyerHash(i + float3(0, 1, 1)), flyerHash(i + float3(1, 1, 1)), f.x), f.y), f.z);
}
"""

private let bodySurface = """
#pragma arguments
texture2d<float> flyerRig;
FLYERWORDStexture2d<float> flyerScale;
texture2d<float> flyerFold;
float flyerSize;

#pragma declaration
\(bumpCode)
static float4 flyerTri(texture2d<float> t, float3 p, float3 w, float3 dx, float3 dy, thread float &tag) {
    constexpr sampler s(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(2));
    float4 o = 0.0;
    tag = 0.0;
    if (w.x > 0.02) { float4 a = t.sample(s, p.zy, gradient2d(dx.zy, dy.zy)) * w.x; o += float4(0.0, a.y, a.x, a.z); tag += a.w; }
    if (w.y > 0.02) { float4 a = t.sample(s, p.xz + 0.37, gradient2d(dx.xz, dy.xz)) * w.y; o += float4(a.x, 0.0, a.y, a.z); tag += a.w; }
    if (w.z > 0.02) { float4 a = t.sample(s, p.xy + 0.71, gradient2d(dx.xy, dy.xy)) * w.z; o += float4(a.x, a.y, 0.0, a.z); tag += a.w; }
    return o;
}
static float4 flyerSeen(texture2d<float> t, float3 p, float3 w, float3 dx, float3 dy, float step, thread float &tag) {
    constexpr sampler s(address::repeat, filter::linear, mip_filter::linear);
    float seen = smoothstep(0.075, 0.045, step);
    float4 flat = 0.0;
    if (seen < 1.0) flat = t.sample(s, float2(0.5), level(12.0));
    float4 o = float4(0.0, 0.0, 0.0, flat.z);
    tag = flat.w;
    if (seen > 0.0) {
        float near = 0.0;
        float4 sharp = flyerTri(t, p, w, dx, dy, near);
        o = mix(o, sharp, seen);
        tag = mix(tag, near, seen);
    }
    return o;
}

#pragma body
float fsize = length(scn_node.modelTransform[0].xyz);
uint fband = uint((fsize - 1.0) * 100.0 + 0.5) * 4u;
FLYERFADE
float3 fpos = in.flyerRest;
float3 px = dfdx(_surface.position), py = dfdy(_surface.position);
float3 rx = dfdx(fpos), ry = dfdy(fpos);
float3 fnrm = normalize(_surface.normal);
float3 ftint = _surface.diffuse.rgb;
int fkind = int(in.flyerMore.z + 0.5);
float fao = in.flyerMore.w;
float frough = in.flyerLook.x, fmetal = 0.0, fcav = 1.0;
float fup = (scn_frame.inverseViewTransform * float4(fnrm, 0.0)).y;
float fwet = in.flyerSoak.x * (0.45 + 0.55 * saturate(fup * 0.8 + 0.5));
float3 glow = 0.0;
float foot = max(length(rx), length(ry));
if (fkind == 1) {
    float2 e = in.flyerMore.xy;
    float r = length(e), a = atan2(e.y, e.x);
    int code = int(in.flyerLook.y + 0.5);
    float fibre = 0.5 + 0.5 * sin(a * 47.0 + sin(a * 13.0) * 3.0 + r * 9.0);
    float fine = 0.5 + 0.5 * sin(a * 121.0 + r * 21.0);
    float ring = smoothstep(0.98, 0.86, r);
    float pupil = code == 2 ? r - 0.40 : (code == 1 ? length(float2(e.x * 0.9, e.y * 2.9)) - 0.50 : length(float2(e.x * 5.2, e.y * 1.12)) - 0.72);
    float iris = 0.42 + 0.75 * mix(fibre, fine, 0.4) * smoothstep(0.2, 0.7, r) + 0.35 * smoothstep(0.62, 0.40, r);
    float3 c = ftint * iris * mix(float3(1.0), float3(1.15, 0.72, 0.45), smoothstep(0.55, 0.9, r));
    c *= smoothstep(0.0, 0.09, pupil);
    c = mix(c * 0.12, c, ring);
    float3 sclera = (code == 2 ? float3(0.05, 0.035, 0.025) : float3(0.085, 0.045, 0.030)) * (0.45 + 0.5 * fine);
    c = mix(sclera, c, smoothstep(1.06, 0.97, r));
    if (code == 3) { c = mix(float3(0.36, 0.38, 0.36), c * 0.6, 0.18 + 0.25 * smoothstep(0.5, 0.9, r)) * (0.75 + 0.35 * flyerNoise(fpos * 60.0)); }
    ftint = c;
    frough = code == 3 ? 0.13 : 0.045;
    fwet = 0.0;
} else if (fkind == 3) {
    float weaveX = sin((fpos.x + fpos.z) * 2400.0), weaveY = sin((fpos.y + fpos.z * 0.6) * 2400.0);
    float near = smoothstep(0.0006, 0.00015, foot);
    float slub = flyerNoise(fpos * float3(60.0, 14.0, 60.0));
    ftint *= (0.72 + 0.5 * slub) * (1.0 + near * 0.22 * weaveX * weaveY);
    frough = 0.9;
} else if (fkind == 2) {
    float grime = in.flyerLook.y;
    float patch = flyerNoise(fpos * 55.0) * 0.6 + flyerNoise(fpos * 170.0) * 0.4;
    float green = saturate(grime + (patch - 0.5) * 0.5);
    float h = flyerNoise(fpos * 120.0);
    fnrm = flyerBump(fnrm, px, py, dfdx(h) * 0.0009, dfdy(h) * 0.0009, _surface.view);
    ftint = mix(ftint * (0.8 + 0.4 * patch), float3(0.070, 0.102, 0.082) * (0.7 + 0.6 * patch), smoothstep(0.3, 0.75, green));
    fmetal = 1.0 - smoothstep(0.3, 0.75, green);
    frough = mix(0.24 + 0.22 * patch, 0.78, smoothstep(0.3, 0.75, green));
} else if (fkind == 5) {
    frough = mix(0.5, 0.36, fwet);
    ftint *= 1.0 - 0.35 * fwet;
} else {
    float3 w = pow(abs(normalize(in.flyerAxis)), float3(5.0));
    w /= w.x + w.y + w.z;
    float shade = smoothstep(0.02, -0.25, dot(fnrm, (scn_frame.viewTransform * float4(FLYERMOON, 0.0)).xyz));
    w = max(w - mix(0.18, 0.28, shade), 0.0);
    w /= w.x + w.y + w.z;
    float relief = in.flyerLook.y, fine = smoothstep(0.15, 0.85, in.flyerLook.z), plain = smoothstep(0.08, 0.92, in.flyerLook.w);
    float base = flyerSize;
    float3 slope = 0.0;
    float height = 0.0, tag = 0.0, one = 0.0;
    float coarse = (1.0 - plain) * (1.0 - fine), small = (1.0 - plain) * fine;
    if (coarse > 0.02) { float4 t = flyerSeen(flyerScale, fpos * base, w, rx * base, ry * base, foot * base, one); slope += t.xyz * coarse; height += t.w * coarse; tag += one * coarse; }
    if (small > 0.02) { float k = base * 2.6; float4 t = flyerSeen(flyerScale, fpos * k, w, rx * k, ry * k, foot * k, one); slope += t.xyz * small; height += t.w * small; tag += one * small; }
    if (plain > 0.02) { float k = base * mix(1.5, 3.4, step(0.5, fine)); float4 t = flyerSeen(flyerFold, fpos * k, w, rx * k, ry * k, foot * k, one); slope += t.xyz * plain * 1.2; height += t.w * plain; tag += one * plain; }
    float k2 = base * 7.3;
    float4 micro = flyerSeen(flyerFold, fpos * k2 + 0.31, w, rx * k2, ry * k2, foot * k2 * (1.0 + shade), one);
    slope += micro.xyz * 0.32;
    fcav = mix(1.0, saturate(height * 1.15), 0.85 * relief) * mix(1.0, saturate(micro.w), 0.35 * relief);
    float amount = relief * 0.33;
    slope *= amount;
    slope -= in.flyerAxis * dot(slope, in.flyerAxis);
    fnrm = flyerBump(fnrm, px, py, dot(slope, rx), dot(slope, ry), _surface.view);
    if (fkind == 0) ftint *= mix(1.0, (0.60 + 0.80 * tag) * (0.42 + 0.66 * fcav), saturate(relief * 1.2));
    else ftint *= 0.55 + 0.5 * fcav;
    float lost = smoothstep(0.35, 1.6, foot * base * 22.0);
    frough = saturate(frough + 0.10 * lost * relief + (1.0 - fcav) * 0.12);
    float gloss = fkind == 0 ? in.flyerMore.y : 0.0;
    float film = saturate(fwet * (0.75 + 0.5 * (1.0 - fcav)));
    ftint *= 1.0 - 0.36 * film * (1.0 - gloss);
    frough = mix(frough, mix(0.37, 0.20, 1.0 - fcav) + 0.12 * (tag - 0.4) + 0.10 * lost, film * 0.8);
    frough = mix(frough, 0.13 + 0.12 * lost, gloss);
    if (fkind == 0) {
        float heat = in.flyerMore.x * in.flyerSoak.z;
        glow = float3(1.0, 0.24, 0.035) * heat * heat * (0.35 + 0.9 * fcav) * 5.0;
        ftint = mix(ftint, float3(0.018, 0.016, 0.015), in.flyerSoak.y > 0.001 ? in.flyerSoak.y * (0.35 + 0.5 * flyerNoise(fpos * 3.0)) : 0.0);
    }
    for (int i = 0; i < 8 && in.flyerSoak.w > 0.5; ++i) {
        float4 cut = flyerRig.read(uint2(fband + uint(i) % 4u, 151u + uint(i) / 4u));
        if (cut.w <= 0.0) continue;
        float3 q = fpos - cut.xyz;
        float ragged = (flyerNoise(fpos * (5.0 / cut.w)) - 0.5) * 0.7 + (flyerNoise(fpos * (13.0 / cut.w)) - 0.5) * 0.3;
        float d = length(q * float3(1.0, 0.62, 1.7)) / cut.w + ragged;
        float drip = length(q.xz) / (cut.w * 0.45) + ragged * 1.4 + max(0.0, q.y / cut.w) * 4.0 + max(0.0, -q.y / cut.w) * 0.26;
        float raw = smoothstep(1.0, 0.62, d), blood = max(raw, smoothstep(1.1, 0.55, drip) * 0.9);
        float3 flesh = mix(float3(0.115, 0.012, 0.010), float3(0.26, 0.055, 0.040), flyerNoise(fpos * (22.0 / cut.w)));
        ftint = mix(ftint, float3(0.055, 0.006, 0.005), blood * 0.88);
        ftint = mix(ftint, flesh, raw * 0.85);
        fcav *= 1.0 - 0.45 * smoothstep(0.75, 0.2, d);
        frough = mix(frough, 0.16, max(raw, blood * 0.7));
    }
}
fao = saturate(fao);
fcav = saturate(fcav);
fnrm = flyerFace(fnrm, _surface.view, _surface.view);
_surface.diffuse.rgb = max(ftint, float3(0.003)) * mix(0.75, 1.0, fao);
_surface.normal = fnrm;
_surface.roughness = flyerCalm(clamp(frough, 0.04, 1.0), fnrm);
_surface.metalness = fmetal;
_surface.ambientOcclusion = fao * mix(0.6, 1.0, fcav);
_surface.emission.rgb = glow;
"""

private let hideSurface: String = {
    guard let from = bodySurface.range(of: "if (fkind == 1) {"), let to = bodySurface.range(of: "} else {\n    float3 w = pow") else { return bodySurface }
    return bodySurface.replacingCharacters(in: from.lowerBound..<to.upperBound, with: "{\n    float3 w = pow")
}()

private let filmSurface = """
#pragma arguments
texture2d<float> flyerRig;
FLYERWORDStexture2d<float> flyerFold;
texture2d<float> flyerVein;

#pragma declaration
\(bumpCode)

#pragma body
float fsize = length(scn_node.modelTransform[0].xyz);
uint fband = uint((fsize - 1.0) * 100.0 + 0.5) * 4u;
constexpr sampler fs(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
constexpr sampler fr(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(4));
float fpanel = floor(in.flyerWeb.z + 0.5);
float fslot = fmod(fpanel, 8.0);
float2 fuv = float2(in.flyerWeb.x, in.flyerWeb.y);
float2 fcard = float2(fpanel > 7.5 ? 1.0 - fuv.x : fuv.x, fuv.y);
float2 fgx = dfdx(fuv), fgy = dfdy(fuv);
float2 fat = (clamp(fcard, 0.004, 0.996) + float2(fmod(fslot, 4.0), floor(fslot / 4.0))) * float2(0.25, 0.5);
float4 fweb = flyerVein.sample(fs, fat, gradient2d(fgx * float2(0.25, 0.5), fgy * float2(0.25, 0.5)));
if (fweb.b < mix(0.5, 0.3, smoothstep(2.0, 6.0, max(length(fgx), length(fgy)) * 512.0))) discard_fragment();
FLYERFADE
float3 px = dfdx(_surface.position), py = dfdy(_surface.position);
float2 fine = fuv * float2(2.6, 5.2) + fpanel * 0.37;
float4 fcrease = flyerFold.sample(fr, fine, gradient2d(fgx * float2(2.6, 5.2), fgy * float2(2.6, 5.2)));
float vein = fweb.r, fibre = fweb.g;
float2 fe = float2(1.0 / 512.0, 1.0 / 256.0) * 0.5;
float fwide = max(length(fgx), length(fgy)) * 512.0;
float2 fvg = float2(0.0);
if (fwide < 3.0) {
    float2 vu = flyerVein.sample(fs, fat + float2(fe.x, 0.0), level(max(0.0, log2(fwide)))).rg;
    float2 vv = flyerVein.sample(fs, fat + float2(0.0, fe.y), level(max(0.0, log2(fwide)))).rg;
    float2 v0 = flyerVein.sample(fs, fat, level(max(0.0, log2(fwide)))).rg;
    fvg = float2(dot(vu - v0, float2(1.0, 0.35)) * (fpanel > 7.5 ? -1.0 : 1.0), dot(vv - v0, float2(1.0, 0.35))) * 256.0 * 0.0045;
}
float hx = dot(fvg, fgx), hy = dot(fvg, fgy);
float3 fnrm = normalize(_surface.normal);
float2 fg2 = fcrease.xy * 0.020;
hx += dot(fg2, fgx * float2(2.6, 5.2));
hy += dot(fg2, fgy * float2(2.6, 5.2));
fnrm = flyerBump(fnrm, px, py, hx, hy, _surface.view);
float fup = abs((scn_frame.inverseViewTransform * float4(fnrm, 0.0)).y);
float fwet = in.flyerSoak.x * (0.4 + 0.6 * fup);
float3 ftint = _surface.diffuse.rgb * (0.62 + 0.45 * fcrease.z) * (1.0 - 0.22 * vein) * (0.72 + 0.18 * fibre);
float rim = smoothstep(0.05, 0.0, abs(fweb.b - 0.55));
ftint = mix(ftint, float3(0.055, 0.022, 0.017), rim * 0.7);
ftint = mix(ftint, float3(0.02, 0.018, 0.016), in.flyerSoak.y * 0.6);
float fribWide = max(0.045, 1.6 * (abs(fgx.x) + abs(fgy.x)));
float frib = (1.0 - smoothstep(0.0, fribWide, min(fuv.x, 1.0 - fuv.x))) * min(1.0, 0.07 / fribWide + 0.35);
ftint *= 1.0 - 0.45 * frib;
float thick = saturate(0.45 * frib + in.flyerThick + 0.55 * vein + 0.18 * fibre + 0.2 * (1.0 - fcrease.z));
fnrm = flyerFace(fnrm, _surface.normal, _surface.view);
_surface.diffuse.rgb = max(ftint, float3(0.003)) * (1.0 - 0.32 * fwet);
_surface.normal = fnrm;
_surface.roughness = flyerCalm(mix(0.78, 0.50, fwet) + 0.1 * (1.0 - fcrease.z), fnrm);
_surface.metalness = 0.0;
_surface.shininess = saturate(1.0 - thick);
"""

private let solid = """
    float flNL = saturate(dot(_surface.normal, _light.direction));
    float flNV = max(abs(dot(_surface.normal, _surface.view)), 0.02);
    float3 flHalf = normalize(_light.direction + _surface.view);
    float flNH = saturate(dot(_surface.normal, flHalf));
    float flA = max(_surface.roughness * _surface.roughness, 0.012);
    float flA2 = flA * flA;
    float flD = flA2 / pow(max(flNH * flNH * (flA2 - 1.0) + 1.0, 0.0001), 2.0);
    float flV = 0.5 / max(flNL * sqrt(flNV * flNV * (1.0 - flA2) + flA2) + flNV * sqrt(flNL * flNL * (1.0 - flA2) + flA2), 0.0001);
    float3 flBase = mix(float3(0.04), _surface.diffuse.rgb, _surface.metalness);
    float3 flF = flBase + (1.0 - flBase) * pow(1.0 - saturate(dot(_light.direction, flHalf)), 5.0) * (1.0 - 0.6 * _surface.roughness);
    float3 flTurnX = dfdx(_surface.normal), flTurnY = dfdy(_surface.normal);
    float flTurn = dot(flTurnX, flTurnX) + dot(flTurnY, flTurnY);
    float flEdge = max(smoothstep(0.5, 0.15, flNV) * smoothstep(0.005, 0.06, flTurn), smoothstep(0.08, 0.5, flTurn));
    float3 flShine = min(flD * flV * flF * flNL, float3(mix(3.0, 0.10, flEdge))) * smoothstep(0.0, 0.12, flNL);
    float flTiny = smoothstep(0.35, 1.2, flTurn);
    float flEven = 0.14 * (1.0 + dot(_surface.view, _light.direction));
    float3 flLight = _light.intensity.rgb * (_light._att * 0.31831);
    float flSharp = mix(1.0, smoothstep(0.05, 0.65, flNL), flEdge);
    _lightingContribution.diffuse += flLight * mix(flNL * flSharp, flEven, flTiny) * (1.0 - _surface.metalness);
    _lightingContribution.specular += flLight * flShine * flSharp * (1.0 - flTiny);
    """

private func thin(_ warm: String, _ cold: String, _ gain: Double) -> String {
    """
    float flFacing = dot(_surface.normal, _light.direction);
    float flAhead = pow(saturate(-dot(_surface.view, _light.direction)), 3.0);
    float3 flHalf = normalize(_light.direction + _surface.view);
    float flA = max(_surface.roughness * _surface.roughness, 0.02);
    float flNH = saturate(dot(_surface.normal, flHalf));
    float flD = flA / max(flNH * flNH * (flA * flA - 1.0) + 1.0, 0.0001);
    float flF = 0.04 + 0.96 * pow(1.0 - saturate(dot(_light.direction, flHalf)), 5.0);
    float flPass = _surface.shininess;
    float3 flAlbedo = max(_surface.diffuse.rgb, float3(0.003));
    float flWarm = smoothstep(1.3, 3.0, _light.intensity.r / max(_light.intensity.b, 0.0001));
    float3 flSkin = mix(mix(float3(dot(flAlbedo, float3(0.2126, 0.7152, 0.0722))), flAlbedo, 0.45), flAlbedo, flWarm);
    float3 flThrough = mix(\(cold), \(warm), flWarm) * pow(max(flPass, 0.0001), 1.35) * \(gain) * (0.45 + 1.6 * flAhead);
    float3 flLight = _light.intensity.rgb * (_light._att * 0.31831);
    _lightingContribution.diffuse += flLight * (saturate(flFacing) * flSkin + saturate(-flFacing) * flThrough) / flAlbedo;
    _lightingContribution.specular += flLight * saturate(flFacing) * min(flD * flD, 40.0) * flF * 0.25;
    """
}

private let vaneSurface = """
#pragma arguments
texture2d<float> flyerRig;
FLYERWORDS
#pragma declaration
\(bumpCode)

#pragma body
float fsize = length(scn_node.modelTransform[0].xyz);
uint fband = uint((fsize - 1.0) * 100.0 + 0.5) * 4u;
FLYERFADE
float3 fpos = in.flyerRest;
float3 px = dfdx(_surface.position), py = dfdy(_surface.position);
float2 fuv = in.flyerMore.xy;
int fkind = int(in.flyerMore.z + 0.5);
float fao = in.flyerMore.w, fcode = in.flyerLook.y;
float3 ftint = _surface.diffuse.rgb;
float fu = abs(fuv.x), fv = fuv.y;
float seed = fract(fcode * 0.37 + dot(floor(ftint * 400.0), float3(0.13, 0.29, 0.41)));
bool flight = fkind == 11 || fkind == 12 || fkind == 13;
float reach = flight ? 1.0 : 0.22;
float slant = fv - fu * (flight ? 0.075 : 0.30);
float count = flight ? 150.0 : 34.0;
float barb = slant * count;
float bfoot = fwidth(barb);
float bnear = saturate(1.0 - bfoot * 2.6);
float clump = flyerNoise(float3(slant * count * 0.17, fuv.x > 0.0 ? 3.0 : 9.0, seed * 40.0 + fcode));
float clump2 = flyerNoise(float3(slant * count * 0.45, fuv.x > 0.0 ? 5.0 : 1.0, seed * 60.0 + fcode));
float gapped = smoothstep(0.70, 0.86, clump2) * smoothstep(0.25, 0.9, fu);
float shaft = smoothstep(flight ? 0.055 : 0.075, 0.018, fu / max(0.25, 1.0 - fv * 0.5)) * smoothstep(1.0, 0.75, fv);
shaft *= min(1.0, 0.05 / max(fwidth(fuv.x), 0.0001));
if (fkind == 11) {
    float bars = smoothstep(0.35, 0.75, 0.5 + 0.5 * sin(fv * 42.0 + clump * 1.4 + fcode));
    float pale = smoothstep(0.62, 0.35, fv) * smoothstep(1.0, 0.2, fu * (fuv.x > 0.0 ? 1.0 : 0.8));
    ftint = mix(ftint * 0.62, float3(0.17, 0.145, 0.12) * mix(0.38, 1.0, bars), pale * 0.75);
} else if (fkind == 12) {
    float bars = smoothstep(0.4, 0.8, 0.5 + 0.5 * sin(fv * 30.0 + clump * 1.8 + fcode * 1.3));
    ftint = mix(ftint, float3(0.150, 0.124, 0.098) * mix(0.42, 1.0, bars), smoothstep(0.86, 0.6, fv) * 0.6);
} else if (fkind == 13) {
    float bars = smoothstep(0.35, 0.8, 0.5 + 0.5 * sin(fv * 24.0 + clump * 2.2 + fcode));
    ftint = mix(ftint * 0.7, float3(0.24, 0.205, 0.165) * mix(0.45, 1.0, bars), smoothstep(0.80, 0.70, fv));
} else {
    ftint *= mix(0.74, 1.0, smoothstep(0.0, 0.55, fu));
    ftint = mix(ftint, ftint * 1.55 + 0.012, smoothstep(0.62, 0.98, max(fv, fu * 0.9)) * 0.55);
}
ftint *= (0.74 + 0.46 * clump) * (1.0 - 0.62 * gapped);
ftint *= 1.0 + bnear * 0.28 * sin(barb * 6.28318);
ftint = mix(ftint, fkind == 11 ? float3(0.12, 0.10, 0.08) : float3(0.17, 0.13, 0.09), shaft * (flight ? 0.85 : 0.45));
float3 fnrm = normalize(_surface.normal);
float hw = cos(barb * 6.28318) * 6.28318 * 0.00035 * bnear;
float fside = smoothstep(1.5, 3.0, fu / max(fwidth(fuv.x), 0.00001));
float hx = (dfdx(barb) * hw + dfdx(clump) * 0.006 * reach + dfdx(shaft) * 0.004 * reach) * fside;
float hy = (dfdy(barb) * hw + dfdy(clump) * 0.006 * reach + dfdy(shaft) * 0.004 * reach) * fside;
fnrm = flyerBump(fnrm, px, py, hx, hy, _surface.view);
float fup = (scn_frame.inverseViewTransform * float4(fnrm, 0.0)).y;
float fwet = in.flyerSoak.x * (0.35 + 0.65 * saturate(fup * 0.8 + 0.4));
for (int i = 0; i < 8 && in.flyerSoak.w > 0.5; ++i) {
    float4 cut = flyerRig.read(uint2(fband + uint(i) % 4u, 151u + uint(i) / 4u));
    if (cut.w <= 0.0) continue;
    float d = length((fpos - cut.xyz) * float3(1.0, 0.6, 1.0)) / cut.w + (clump - 0.5) * 0.8;
    ftint = mix(ftint, float3(0.075, 0.007, 0.006), smoothstep(1.2, 0.5, d) * 0.92);
}
fao = saturate(fao);
fnrm = flyerFace(fnrm, _surface.normal, _surface.view);
_surface.diffuse.rgb = max(ftint, float3(0.003)) * (1.0 - 0.30 * fwet) * mix(0.55, 1.0, fao);
_surface.normal = fnrm;
_surface.roughness = flyerCalm(mix(0.80, 0.52, fwet) - 0.10 * shaft, fnrm);
_surface.metalness = 0.0;
_surface.ambientOcclusion = fao;
_surface.shininess = flight ? 0.34 * (1.0 - shaft) * smoothstep(0.05, 0.5, fv) : 0.10;
"""

private struct Mood {
    var v = [Float](repeating: 0, count: 17)
    enum Slot: Int { case fold, furl, amp, lift, sweep, twist, tuck, reach, neck, fan, crouch, limp, stretch, grip, strike, jaw, fire }
    subscript(_ s: Slot) -> Float {
        get { v[s.rawValue] }
        set { v[s.rawValue] = newValue }
    }

    static func of(_ p: FlyerPose, grounded: Bool) -> Mood {
        var m = Mood()
        m[.amp] = p.effort
        m[.lift] = 0.10
        m[.tuck] = 1
        m[.fan] = 0.25
        m[.grip] = 0.55
        m[.jaw] = p.jaw
        m[.fire] = p.fire
        switch p.act {
        case .glide:
            m[.lift] = 0.13; m[.amp] = p.effort * 0.5; m[.fan] = 0.4
        case .flap:
            m[.amp] = max(0.25, p.effort)
        case .dive:
            m[.fold] = 0.62; m[.sweep] = 0.25; m[.lift] = 0.22; m[.amp] = 0; m[.fan] = 0; m[.neck] = -0.1
        case .flare:
            m[.lift] = 0.34; m[.twist] = -0.42; m[.sweep] = -0.22; m[.tuck] = 0; m[.reach] = 1; m[.fan] = 1; m[.amp] = max(0.45, p.effort); m[.neck] = 0.35; m[.grip] = -0.25
        case .perch:
            m[.fold] = 1; m[.furl] = 1; m[.amp] = 0; m[.tuck] = 0; m[.neck] = 0.85; m[.fan] = 0.05; m[.grip] = 0.18; m[.lift] = 0
        case .walk:
            m[.fold] = 1; m[.furl] = 1; m[.amp] = 0; m[.tuck] = 0; m[.neck] = 0.45; m[.fan] = 0.05; m[.grip] = 0; m[.lift] = 0
        case .launch:
            let t = p.actTime
            m[.fold] = t < 0.45 ? 0.7 : 0; m[.furl] = t < 0.45 ? 0.75 : 0; m[.lift] = t < 0.45 ? 0.1 : 0.3
            m[.crouch] = t < 0.45 ? 1 : 0; m[.amp] = t < 0.45 ? 0 : 1; m[.tuck] = t < 0.8 ? 0 : 1; m[.stretch] = t < 0.45 ? 0 : 1; m[.neck] = 0.25; m[.grip] = 0.2
        case .strike:
            m[.tuck] = 0; m[.reach] = 0.8; m[.strike] = 1; m[.lift] = 0.42; m[.twist] = -0.25; m[.fan] = 1; m[.amp] = max(0.5, p.effort); m[.grip] = -0.35; m[.neck] = 0.1; m[.jaw] = max(0.7, p.jaw)
        case .breathe:
            m[.jaw] = max(0.85, p.jaw); m[.neck] = p.actTime < 0.6 ? 0.55 : 0.1; m[.fire] = max(p.fire, ramp(0.2, 0.7, p.actTime))
            if grounded { m[.fold] = 0.75; m[.furl] = 0.8; m[.tuck] = 0; m[.lift] = 0 }
        case .carry:
            m[.tuck] = 0; m[.stretch] = 0.55; m[.grip] = 0.8; m[.amp] = max(0.6, p.effort); m[.fan] = 0.5
        case .fall:
            m[.fold] = 0.42; m[.lift] = 0.85; m[.amp] = 0; m[.limp] = 1; m[.tuck] = 0; m[.stretch] = 0.4; m[.jaw] = 0.45; m[.grip] = 0.35
        case .dead:
            m[.fold] = 0.38; m[.furl] = 0.12; m[.lift] = 0.1; m[.amp] = 0; m[.limp] = 1; m[.tuck] = 0; m[.stretch] = 0.3; m[.jaw] = 0.38; m[.grip] = 0.45
        }
        return m
    }
}

private struct Step {
    var lock = V3.zero, from = V3.zero, goal = V3.zero
    var yaw: Float = 0, fromYaw: Float = 0
    var t: Float = 1, time: Float = 0.4
    var weight: Float = 0
    var down = false
}

private struct Strand { var p: [V3]; var v: [V3] }

private final class Body {
    private static let quick: [Float] = [6, 5, 5, 4, 5, 5, 4, 5, 3.5, 5, 9, 3, 5, 8, 7, 9, 5]
    let model: Model
    var kind: FlyerKind
    var rot: [Quat], pos: [V3], size: [Float], info: [V4]
    var rows = [V4](repeating: .zero, count: Row.count * 4)
    var mood = Mood()
    var fresh = true
    var omega = V3.zero, last = still, lastPlace = V3.zero, speed = V3.zero, accel = V3.zero
    var steps: [Step]
    var strands: [Strand] = []
    var look = V2.zero, lookSpeed = V2.zero
    var settle: Float = 0
    var clock: Float = 0, blink: Float = 2, bank: Float = 0, dip: Float = 0, dipSpeed: Float = 0
    var place = V3.zero
    var grounded = false
    var detail = DetailState()
    var seed: Float

    init(_ model: Model, _ kind: FlyerKind, _ id: Int) {
        self.model = model
        self.kind = kind
        let n = model.rig.joint.count
        rot = .init(repeating: still, count: n)
        pos = .init(repeating: .zero, count: n)
        size = .init(repeating: 1, count: n)
        info = .init(repeating: .zero, count: n)
        steps = .init(repeating: Step(), count: model.legs.count)
        seed = Float(id) * 7.31
    }

    @inline(__always) func world(_ bone: Int, _ rest: V3) -> V3 { pos[bone] + rot[bone].act(rest - model.rig.joint[bone]) * size[bone] }

    private func hang(_ bone: Int) {
        let p = model.rig.parent[bone]
        guard p >= 0 else { return }
        pos[bone] = world(p, model.rig.joint[bone])
    }
    private func set(_ bone: Int, _ local: Quat) {
        hang(bone)
        rot[bone] = rot[model.rig.parent[bone]] * local
    }
    private func force(_ bone: Int, _ global: Quat) {
        hang(bone)
        rot[bone] = global
    }
    private func keepAbove(_ bone: Int, _ end: V3, _ low: Float) {
        let q = world(bone, end), d = q - pos[bone], l = simd_length(d)
        guard q.y < low, l > 0.01 else { return }
        let want = clamp((low - pos[bone].y) / l, -0.95, 0.95)
        let flat = across(d, ey)
        let next = flat * sqrtf(1 - want * want) + ey * want
        rot[bone] = Quat(from: unit(d), to: unit(next)) * rot[bone]
    }

    func animate(_ p: FlyerPose, dt raw: Float, ground land: (Float, Float) -> Float, wind: V3) {
        let dt = min(raw, 0.1), r = model.rig
        let raised = p.floor.map { $0 - land(p.position.x, p.position.z) > 1.5 } ?? false
        func ground(_ x: Float, _ z: Float) -> Float { raised ? max(land(x, z), p.floor ?? 0) : land(x, z) }
        let floor = ground(p.position.x, p.position.z)
        grounded = (p.act == .perch || p.act == .walk || p.act == .dead || (p.act == .launch && (p.actTime < 0.5 || p.position.y - floor < model.stand * 1.12)) || p.act == .breathe || p.act == .strike) && p.position.y - floor < model.stand * 1.6
        let target = Mood.of(p, grounded: grounded)
        if fresh || simd_distance(p.position, lastPlace) > model.span * 2 {
            mood = target
            last = p.orientation
            lastPlace = p.position
            speed = p.velocity
            omega = .zero
            strands = []
            for i in steps.indices { steps[i] = Step() }
        }
        for i in mood.v.indices { mood.v[i] += (target.v[i] - mood.v[i]) * (1 - expf(-dt * Body.quick[i])) }
        clock += dt
        if dt > 1e-5 {
            var d = p.orientation * last.inverse
            if d.real < 0 { d = Quat(vector: -d.vector) }
            let w = d.imag * 2 / dt
            omega += (simd_length(w) < 12 ? w - omega : .zero) * (1 - expf(-dt * 8))
            let v = (p.position - lastPlace) / dt
            accel += ((v - speed) / dt - accel) * (1 - expf(-dt * 5))
            if simd_length(accel) > 60 { accel = unit(accel) * 60 }
            speed = v
        }
        last = p.orientation
        lastPlace = p.position
        place = p.position
        let flow = p.velocity - wind
        let air = simd_length(flow)
        let M = mood, S = model.scale
        let forward = p.orientation.act(ez), level = p.orientation.act(ex)
        let tilt = asinf(clamp(level.y, -1, 1))
        let phi = p.phase - p.phase.rounded(.down)
        let warped = phi < 0.54 ? phi / 0.54 * 0.5 : 0.5 + (phi - 0.54) / 0.46 * 0.5
        let c = cosf(warped * 2 * .pi), s = sinf(warped * 2 * .pi)
        let limpWave = M[.limp] * (grounded ? 0 : 1)

        let hit: Float = grounded && dipSpeed == 0 && dip == 0 && p.velocity.y < -0.5 ? p.velocity.y : 0
        dipSpeed += hit * 0.4
        dipSpeed += (-dip * 60 - dipSpeed * 9) * dt
        dip = clamp(dip + dipSpeed * dt, -model.stand * 0.35, model.stand * 0.1)
        let rest = grounded && p.act != .launch ? floor + model.stand - p.position.y : 0
        settle = fresh ? rest : settle + (rest - settle) * (1 - expf(-dt * 6))
        let sag: Float = p.act == .dead && grounded ? model.stand - model.girth * 0.92 : 0
        pos[0] = V3(0, -c * M[.amp] * 0.045 * S * 2 + dip - M[.crouch] * model.stand * 0.26 - sag * M[.limp] + settle, 0)
        rot[0] = p.orientation * turn(-s * M[.amp] * 0.035 - (kind == .eagle ? 0.30 * M[.furl] * (1 - M[.limp]) : 0), ex)
        let bend = clamp(omega.y * 0.10, -0.25, 0.25), pitch = clamp(simd_dot(omega, level) * 0.08, -0.2, 0.2)
        set(model.mid, turn(bend * 0.5, ey) * turn(M[.amp] * s * 0.03 + pitch * 0.4, ex))
        set(model.chest, turn(bend * 0.5, ey) * turn(-M[.amp] * s * 0.03 + pitch * 0.4 - M[.crouch] * 0.05, ex))
        set(model.pelvis, turn(-bend * 0.4, ey) * turn(M[.amp] * s * 0.045 - pitch * 0.4 + M[.reach] * 0.10, ex))
        if kind == .eagle { for b in [model.head, model.jaw] + model.eyes + model.lids + model.tongue { size[b] = 0.92 } }
        size[model.chest] = 1 + 0.010 * sinf(clock * (1.4 + M[.amp] * 2.2) + seed)
        gaze(p, dt, forward, tilt)
        for (i, w) in model.wings.enumerated() { wing(i, w, p, c, s, warped, limpWave, air, ground) }
        legs(p, dt, ground)
        rump(p, dt, ground, flow, tilt)
        if kind == .herald { herald(p, dt, flow, forward) }
        for ch in model.chains.indices { strand(ch + 1, model.chains[ch], dt, flow, ground, 0) }
        links()
        write(p, air)
        fresh = false
    }

    private func gaze(_ p: FlyerPose, _ dt: Float, _ forward: V3, _ tilt: Float) {
        let M = mood, n = model.neck.count
        var want = V2.zero
        let chest = rot[model.chest]
        if M[.limp] < 0.5 {
            let to = p.aim.map { $0 - p.position - rot[model.chest].act(model.crown) } ?? (forward * V3(1, grounded ? 0 : 0.55, 1) * 60 + V3(sinf(clock * 0.31 + seed), 0.25 * sinf(clock * 0.23 + seed), 0) * (grounded ? 14 : 3))
            let q = unit(chest.inverse.act(to))
            want = V2(clamp(atan2f(q.x, q.z), -2.0, 2.0), clamp(asinf(clamp(q.y, -1, 1)), -1.1, 0.9))
        }
        lookSpeed += ((want - look) * 46 - lookSpeed * 12) * dt
        look += lookSpeed * dt
        if fresh { look = want; lookSpeed = .zero }
        let up = M[.neck] * (kind == .eagle ? 0.52 : kind == .dragon ? 0.52 : 0.78), roll = clamp(-tilt * (kind == .eagle ? 0.85 : 0.45), -0.7, 0.7) * (1 - M[.limp])
        for (i, b) in model.neck.enumerated() {
            let t = Float(i) / Float(n - 1)
            let curl = -up * (1 - t * 2.05) * 4.6 / Float(n)
            let share = 0.72 / Float(n)
            let swallow = M[.fire] * 0.03 * sinf(clock * 9 - t * 5)
            set(b, turn(look.x * share, ey) * turn(curl - look.y * share + swallow + M[.limp] * 0.05, ex) * turn(roll * share, ez))
        }
        let left = -up * 4.6 / Float(n) * (0...(n - 1)).reduce(Float(0)) { $0 + (1 - Float($1) / Float(n - 1) * 2.05) }
        set(model.head, turn(look.x * 0.28, ey) * turn(-look.y * 0.28 - left, ex) * turn(roll * 0.28, ez))
        let open = -model.shut + (M[.jaw] + (M[.amp] > 0.7 ? 0.06 + 0.04 * sinf(clock * 3) : 0)) * model.gape
        set(model.jaw, turn(open, ex))
        for (i, b) in model.tongue.enumerated() { set(b, turn(-0.10 * M[.jaw] * Float(1 - i) + 0.05 * sinf(clock * 2.3 + Float(i)) * M[.jaw] + M[.limp] * 0.2, ex)) }
        blink -= dt
        if blink < -0.22 { blink = 2.2 + 3.7 * abs(sinf(clock * 1.7 + seed)) }
        let shut = max(blink < 0 ? sinf(-blink / 0.22 * .pi) : 0, M[.limp] * (p.act == .dead ? 0.62 : 0.2), M[.fire] * 0.3)
        for i in 0..<2 {
            set(model.eyes[i], turn(clamp(want.x - look.x, -0.25, 0.25), ey))
            set(model.lids[i], turn(shut * 1.05, model.lidAxis[i]))
        }
        for (i, e) in model.ears.enumerated() {
            let s: Float = i == 0 ? 1 : -1
            let flick = powf(max(0, sinf(clock * 1.9 + Float(i) * 2.4 + seed)), 18) * 0.35
            let pinned = clamp(simd_length(p.velocity) / 26) * 0.75
            set(e, turn(-pinned - flick, ex) * turn(s * (0.1 - pinned * 0.25), ez))
        }
    }

    private func wing(_ i: Int, _ w: FlyerWing, _ p: FlyerPose, _ c: Float, _ s: Float, _ warped: Float, _ loose: Float, _ air: Float, _ ground: (Float, Float) -> Float) {
        let M = mood, side = w.side, r = model.rig, bird = kind == .eagle
        func m(_ q: Quat) -> Quat { side > 0 ? q : Quat(ix: q.imag.x, iy: -q.imag.y, iz: -q.imag.z, r: q.real) }
        func wave(_ lag: Float) -> Float { cosf((warped - lag) * 2 * .pi) }
        let health = side > 0 ? p.wingLeft : p.wingRight
        let hurt = 1 - clamp(health), A = M[.amp] * (1 - hurt * 0.45)
        let roll = clamp(simd_dot(omega, p.orientation.act(ez)) * side * 0.10, -0.25, 0.25)
        let load = p.load * (1 - M[.limp]) * (1 - M[.furl])
        let press = max(-0.6, load * (1 + A * 1.15 * s))
        let up = max(0, -s) * A
        let fold = clamp(M[.fold] + up * (bird ? 0.46 : 0.38) + hurt * 0.22 * (1 - M[.fold]) + (bird ? 0 : 0.03))
        let furl = M[.furl]
        let swing: Float = [0.56, 0.64, 0.74][kind.rawValue]
        let flail = loose * (0.16 * sinf(clock * 7 + side * 1.7 + seed) + 0.10 * sinf(clock * 11.3 + side))
        let elevate = M[.lift] * (1 - furl) + A * swing * (c * 0.92 + 0.10) + (load - 1) * 0.045 - hurt * 0.16 + flail - roll - furl * 1.30 + 0.014 * sinf(clock * 1.1 + seed + side)
        let lean = M[.twist] * (1 - furl) + A * 0.26 * s + roll * 0.7 + hurt * 0.05 * sinf(clock * 17)
        let sweep = M[.sweep] + A * 0.10 * s
        let yh = mix(w.yawHum + sweep * 0.5, bird ? 1.92 : mix(1.86, 1.50, furl), fold), yf = mix(w.yawFore + sweep * 0.3, bird ? -1.12 : -1.16, fold)
        let dh = yh - w.yawHum, df = yf - w.yawFore
        let hd = unit(flip(r.joint[w.fore] - r.joint[w.hum], side)), fd = unit(flip(r.joint[w.hand] - r.joint[w.fore], side))
        func lift(_ a: Float, _ d: V3) -> Quat { turn(a, unit(simd_cross(d, ey))) }
        func low(_ q: V3) -> Float { ground(q.x + place.x, q.z + place.z) - place.y + 0.06 * model.scale }
        let lying = p.act == .dead && grounded
        set(w.hum, m(turn(elevate, ez) * turn(dh, ey) * turn(lean, hd)))
        if lying { keepAbove(w.hum, r.joint[w.fore], low(world(w.hum, r.joint[w.fore])) + 0.1 * model.scale) }
        let e2 = A * (0.34 * wave(0.10) - 0.20 - up * 0.2) + 0.035 * press - loose * 0.18 + (bird ? 0 : furl * 0.26)
        set(w.fore, m(turn(df - dh, ey) * lift(e2, fd) * turn(lean * 0.35, fd)))
        if lying { keepAbove(w.fore, r.joint[w.hand], low(world(w.fore, r.joint[w.hand]))) }
        let reachDir = bird ? ex : fd
        let e3 = A * (0.30 * wave(0.17) - 0.12) + 0.04 * press - loose * 0.2 - (bird ? furl * 0.10 : 0)
        let handTurn: Float = bird ? mix(sweep * 0.3, 1.42, fold) - df : 0
        set(w.hand, m(turn(handTurn, ey) * lift(e3, reachDir) * turn(lean * 0.5, reachDir)))
        let handYaw = bird ? df + handTurn : df
        for t in w.thumb { set(t, m(turn(-0.25 * sinf(clock * 0.7 + seed) * 0.3, ey))) }
        if bird {
            for (k, f) in w.fingers.enumerated() {
                let primary = k < 10, rest = w.yawFinger[k]
                let parent = primary ? handYaw : (k < 12 ? dh : df)
                let spreadNow = primary ? mix(rest + (1 - M[.fan]) * 0.02 * Float(k) + sweep * 0.25, 1.50 + Float(9 - k) * 0.012, powf(fold, 0.8)) : mix(rest, 1.60 - Float(k - 10) * 0.012, fold)
                let d = V3(cosf(rest), 0, -sinf(rest))
                let outer = primary ? Float(k) / 9 : 0
                let feather = -up * 0.55 * outer
                set(f[0], m(turn(spreadNow - rest - parent, ey) * lift((primary ? 0.05 * outer * press : 0) + (primary ? (outer - 0.5) * 0.05 * (1 - fold) : 0), d) * turn(feather, d)))
                info[f[0]] = V4((primary ? 0.35 + 0.85 * outer : 0.22) * press * (1 - fold * 0.75) * 0.75 - loose * 0.35, 0.018 + 0.05 * clamp(air / 30) * (0.3 + outer) + M[.twist] * -0.12 + 0.12 * loose, 0, 0)
            }
            if w.alula >= 0 { set(w.alula, m(turn(-M[.fan] * 0.25, ey) * turn(M[.fan] * 0.3, ez))) }
            for b in [w.hum, w.fore, w.hand] { info[b] = V4(0, 0.04, 0, 0) }
        } else {
            for (k, f) in w.fingers.enumerated() {
                let rest = w.yawFinger[k], goal = 1.50 + Float(k) * mix(0.012, 0.008, furl)
                let turnBy = mix(rest + sweep * 0.35 * (1 - Float(k) / 4), goal, powf(fold, 0.92)) - rest - df
                let d = V3(cosf(rest), 0, -sinf(rest))
                let soft = Float(0.055) + 0.02 * Float(k)
                let flex = soft * press + A * 0.13 * wave(0.24) * (1 - 0.15 * Float(k)) - loose * 0.12 + loose * 0.10 * sinf(clock * 9 + Float(k) + side)
                set(f[0], m(turn(turnBy, ey) * lift(flex * 0.6 + furl * (0.28 + 0.008 * Float(k)), d)))
                set(f[1], m(turn(fold * (0.10 - furl * 0.12), ey) * lift(flex * 1.0 - fold * 0.04, d)))
                set(f[2], m(turn(fold * (0.14 - furl * 0.16), ey) * lift(flex * 1.25 - fold * 0.05, d)))
                if lying { for b in 0..<3 { keepAbove(f[b], b < 2 ? r.joint[f[b + 1]] : w.tips[k], low(world(f[b], b < 2 ? r.joint[f[b + 1]] : w.tips[k]))) } }
            }
            info[w.strut] = V4(press * 0.8, 0.35 + clamp(air / 22) * 1.1 + max(0, 0.5 - press) * 1.6 * (1 - furl) + hurt + loose * 2.2, hurt, furl)
        }
    }

    private func legs(_ p: FlyerPose, _ dt: Float, _ ground: (Float, Float) -> Float) {
        let M = mood, r = model.rig
        let flat = across(p.orientation.act(ez), ey), left = simd_cross(ey, flat), heading = atan2f(flat.x, flat.z)
        let walkSpeed = simd_length(V3(p.velocity.x, 0, p.velocity.z))
        let standing = grounded && p.act != .dead && M[.furl] > 0.12 || (p.act == .breathe && grounded) || (p.act == .launch && p.actTime < 0.5)
        let busy = steps.filter { $0.down && $0.t < 1 }.count
        for (i, l) in model.legs.enumerated() {
            var st = steps[i]
            let s = l.side, S = model.scale * (l.wing ? 1 : 1)
            let ballRest = l.ball
            let homeLocal = l.wing ? V3(s * 0.66, -model.stand + 0.05, 0.66) : ballRest
            var free: V3, meta: V3, pole: V3, toe: V3
            let o = p.orientation
            if l.wing {
                free = world(l.lower, r.joint[l.foot]); meta = .zero; pole = .zero; toe = .zero
            } else {
                let hip = r.joint[l.upper], len = simd_distance(hip, r.joint[l.lower]) + simd_distance(r.joint[l.lower], r.joint[l.foot]) + simd_distance(r.joint[l.foot], ballRest)
                let tuck = l.front ? V3(s * 0.10, -0.22, -0.36) * len : kind == .eagle ? V3(s * -0.03, 0.01, -0.975) * len : V3(s * 0.06, -0.07, -0.94) * len
                let reach = l.front ? V3(s * 0.10, -0.70, 0.52) * len : V3(s * 0.10, -0.62, 0.60) * len
                let dangle = V3(s * 0.08, -0.84, l.front ? 0.10 : -0.20) * len
                var q = tuck * M[.tuck] + reach * M[.reach], sum = M[.tuck] + M[.reach]
                q += dangle * M[.stretch]; sum += M[.stretch]
                let rest = ballRest - hip
                let remain = max(0, 1 - sum)
                q = (q + rest * remain) / max(1, sum)
                q += V3(0, sinf(clock * 1.7 + Float(i) * 2 + seed), cosf(clock * 1.3 + Float(i))) * 0.012 * len
                q.y -= M[.limp] * sinf(clock * 6 + Float(i) * 1.9) * 0.05 * len * (grounded ? 0 : 1)
                free = pos[l.upper < 0 ? 0 : model.rig.parent[l.upper]] + rot[model.rig.parent[l.upper]].act(hip - r.joint[model.rig.parent[l.upper]] + q)
                let restMeta = unit(ballRest - r.joint[l.foot])
                let tm = l.front ? V3(0, -0.30, -0.9) : kind == .eagle ? V3(0, 0.02, -1) : V3(0, -0.06, -1), rm = V3(0, -0.35, 1)
                meta = o.act(unit(tm * M[.tuck] + rm * M[.reach] + restMeta * max(0.05, 1 - M[.tuck] - M[.reach])))
                toe = o.act(unit((kind == .eagle ? V3(s * 0.05, -0.8, -0.6) : V3(s * 0.05, -0.75, -0.65)) * M[.tuck] + V3(s * 0.1, 0.75, 0.5) * M[.reach] + ez * max(0.05, 1 - M[.tuck] - M[.reach])))
                pole = o.act(kind == .eagle ? unit(mix(l.knee, V3(s * 0.55, -0.6, 0.3), clamp(M[.tuck]))) : l.knee)
            }
            let homeFlat = place + left * homeLocal.x + flat * homeLocal.z
            let lead = V3(p.velocity.x, 0, p.velocity.z) * 0.22
            var home = homeFlat + lead
            home.y = ground(home.x, home.z)
            let freeWorld = free + place
            let under = ground(freeWorld.x, freeWorld.z)
            let touch = p.act == .flare && !l.wing && freeWorld.y < under + 0.05 * S
            if standing || touch {
                if !st.down {
                    st.down = true
                    st.t = fresh ? 1 : 0
                    st.from = freeWorld
                    st.goal = touch ? V3(freeWorld.x, under, freeWorld.z) : home
                    st.lock = fresh ? homeFlat : st.goal
                    st.lock.y = ground(st.lock.x, st.lock.z)
                    st.yaw = heading; st.fromYaw = heading
                    st.time = touch ? 0.08 : 0.32
                }
                let away = simd_length(V3(st.lock.x - homeFlat.x, 0, st.lock.z - homeFlat.z))
                let twist = abs(atan2f(sinf(heading - st.yaw), cosf(heading - st.yaw)))
                let stride = model.stand * (walkSpeed > 0.3 ? 0.26 : 0.10)
                let pair = i ^ 1
                let other = pair < steps.count ? steps[pair] : st
                if st.t >= 1 && !touch && (away > stride || twist > 0.35) && !(other.down && other.t < 1) && busy < max(1, model.legs.count / 2) {
                    st.t = 0
                    st.from = st.lock
                    st.fromYaw = st.yaw
                    st.time = clamp(stride * 1.5 / max(walkSpeed, 0.4), 0.26, 0.62) * sqrtf(model.stand / 2)
                }
                if st.t < 1 {
                    st.t = min(1, st.t + dt / max(0.05, st.time))
                    if !touch { st.goal = home; st.yaw = heading }
                    let e = st.t * st.t * (3 - 2 * st.t)
                    st.lock = mix(st.from, st.goal, e)
                    st.lock.y += sinf(e * .pi) * model.stand * 0.14
                    if st.t >= 1 { st.lock = st.goal }
                }
                st.weight = min(1, st.weight + dt * 7)
                if fresh { st.weight = 1 }
            } else {
                st.down = false
                st.weight = max(0, st.weight - dt * 5)
            }
            steps[i] = st
            let w = st.weight * st.weight * (3 - 2 * st.weight)
            let locked = st.lock - place
            let goal = mix(free, locked, w)
            let lying = p.act == .dead && grounded
            if l.wing {
                guard w > 0.01 else { continue }
                let l1 = simd_distance(r.joint[l.upper], r.joint[l.lower]), l2 = simd_distance(r.joint[l.lower], r.joint[l.foot])
                let a = pos[l.upper], hinge = unit(left * (s * 0.42) + ey * 0.25 - flat * 0.95)
                let (k, end) = joint(a, goal, l1, l2, hinge)
                let d1 = r.joint[l.lower] - r.joint[l.upper], d2 = r.joint[l.foot] - r.joint[l.lower]
                let q1 = aim(d1, ey, k - a, unit(left * s)), q2 = aim(d2, ey, end - k, unit(left * s))
                rot[l.upper] = simd_slerp(rot[l.upper], q1, w)
                pos[l.lower] = world(l.upper, r.joint[l.lower])
                rot[l.lower] = simd_slerp(rot[l.lower], q2, w)
                pos[l.foot] = world(l.lower, r.joint[l.foot])
                let wingAt = model.wings[i - (model.legs.count - 2)]
                rot[l.foot] = simd_slerp(rot[l.foot], rot[l.lower], w)
                let elbow = k
                for (k, f) in wingAt.fingers.enumerated() {
                    let rest = wingAt.yawFinger[k], d = V3(s * cosf(rest), 0, -sinf(rest))
                    let rise = unit(unit(elbow - end) - flat * (0.10 + Float(k) * 0.03) + left * (s * 0.10)), lie = unit(-flat - ey * (0.10 + Float(k) * 0.02) + left * (s * 0.04))
                    for (b, bone) in f.enumerated() {
                        pos[bone] = b == 0 ? world(l.foot, r.joint[bone]) : world(f[b - 1], r.joint[bone])
                        rot[bone] = simd_slerp(rot[bone], aim(d, ey, unit(mix(rise, lie, [0, 0.62, 1][b])), unit(left * s)), w)
                    }
                }
                for t in wingAt.thumb { pos[t] = world(l.foot, r.joint[t]); rot[t] = simd_slerp(rot[t], aim(V3(s * 0.3, 0, 1), ey, unit(flat + left * s * 0.35), ey), w) }
                continue
            }
            hang(l.upper)
            let a = pos[l.upper]
            let restMeta = unit(ballRest - r.joint[l.foot]), metaLen = simd_distance(ballRest, r.joint[l.foot])
            let yaw = st.t < 1 ? mix(st.fromYaw, st.fromYaw + atan2f(sinf(st.yaw - st.fromYaw), cosf(st.yaw - st.fromYaw)), st.t) : st.yaw
            let face = turn(yaw, ey)
            let peel = st.down && st.t < 1 ? sinf(min(1, st.t * 1.25) * .pi) * 0.6 : 0
            let standMeta = face.act(turn(peel, ex).act(restMeta)), standToe = face.act(turn(peel, ex).act(ez))
            let md = unit(mix(meta, standMeta, w)), td = across(mix(toe, standToe, w), md)
            var ball = goal
            if lying { ball.y = max(ball.y, ground(ball.x + place.x, ball.z + place.z) - place.y + 0.08 * model.scale) }
            let l1 = simd_distance(r.joint[l.upper], r.joint[l.lower]), l2 = simd_distance(r.joint[l.lower], r.joint[l.foot])
            var ankle = ball - md * metaLen
            let far = simd_distance(ankle, a), most = (l1 + l2) * 0.995
            if far > most {
                let away = ankle - a
                let need = acosf(clamp((metaLen * metaLen + simd_length_squared(ball - a) - most * most) / (2 * metaLen * max(0.01, simd_distance(ball, a))), -1, 1))
                let d = unit(a - ball), side = across(-md, d)
                ankle = ball + (d * cosf(need) + side * sinf(need)) * metaLen
                if simd_distance(ball, a) > most + metaLen { ankle = a + unit(away) * most }
            }
            let hinge = unit(mix(pole, p.orientation.act(l.knee), w))
            let (k, end) = joint(a, ankle, l1, l2, hinge)
            let kneeRest = l.knee
            rot[l.upper] = aim(r.joint[l.lower] - r.joint[l.upper], kneeRest, k - a, hinge)
            force(l.lower, aim(r.joint[l.foot] - r.joint[l.lower], kneeRest, end - k, hinge))
            hang(l.foot)
            let foot = ball - pos[l.foot]
            rot[l.foot] = aim(restMeta, ez, foot, td)
            let sole = w > 0.5 ? standToe : td
            let base = simd_slerp(rot[l.foot], aim(ez, ey, sole, w > 0.5 ? ey : unit(-md)), w)
            for (n, t) in l.toes.enumerated() {
                let d = unit(r.joint[t[1]] - r.joint[t[0]]), axis = unit(simd_cross(ey, d))
                let idle = 0.05 * sinf(clock * 0.8 + Float(n) + seed)
                let curl = (1 - w) * (M[.grip] * 0.9 + idle + (kind == .eagle ? 0.75 * M[.tuck] : 0)) + w * (st.t < 1 ? 0.35 * sinf(st.t * .pi) : max(0, M[.grip]) * 0.5)
                force(t[0], base * turn(curl * 0.6, axis))
                force(t[1], base * turn(curl * 1.5, axis))
            }
        }
    }
    private func joint(_ a: V3, _ c: V3, _ l1: Float, _ l2: Float, _ pole: V3) -> (V3, V3) {
        var d = c - a
        let l = clamp(simd_length(d), abs(l1 - l2) * 1.02 + 0.001, (l1 + l2) * 0.999)
        d = unit(d)
        let x = (l1 * l1 - l2 * l2 + l * l) / (2 * l), h = sqrtf(max(0, l1 * l1 - x * x))
        return (a + d * x + across(pole, d) * h, a + d * l)
    }

    private func rump(_ p: FlyerPose, _ dt: Float, _ ground: (Float, Float) -> Float, _ flow: V3, _ tilt: Float) {
        let M = mood
        if kind == .eagle {
            let steer = clamp(omega.y * 0.35, -0.4, 0.4)
            set(model.tail[0], turn(steer * 0.5, ey) * turn(-0.10 - M[.reach] * 0.42 + M[.furl] * 0.16 + 0.05 * M[.amp] * sinf(p.phase * 2 * .pi) + 0.02 * sinf(clock * 1.3), ex) * turn(clamp(tilt * 0.4 + steer, -0.6, 0.6), ez))
            for (k, f) in model.fan.enumerated() {
                let x = Float(k) - 5.5
                set(f, turn(-x * mix(0.018, 0.135, clamp(M[.fan] + M[.limp] * 0.3)), ey) * turn(abs(x) * 0.012, ex))
                info[f] = V4((0.15 + M[.reach] * 0.7) * max(0, p.load), 0.03 + 0.06 * clamp(simd_length(flow) / 30) + M[.limp] * 0.1, 0, 0)
            }
            return
        }
        let t = Tail(bones: model.tail, end: model.tailEnd, stiff: kind == .dragon ? 9.5 : 13, drag: 1.5, weight: 0.35 + M[.limp] * 1.2 + M[.furl] * 0.12)
        strand(0, t, dt, flow, ground, clamp(omega.y * 0.05, -0.08, 0.08) + 0.012 * sinf(clock * 0.9 + seed))
    }

    private func strand(_ slot: Int, _ t: Tail, _ dt: Float, _ flow: V3, _ ground: (Float, Float) -> Float, _ steer: Float) {
        let r = model.rig, n = t.bones.count
        func rest(_ i: Int) -> V3 { i < n ? r.joint[t.bones[i]] : t.end }
        while strands.count <= slot { strands.append(Strand(p: [], v: [])) }
        var s = strands[slot]
        let limp = slot == 0 ? 1 - mood[.limp] * 0.75 : 1
        if s.p.count != n || fresh {
            s.p = []; s.v = []
            for i in 0..<n {
                set(t.bones[i], still)
                s.p.append(world(t.bones[i], rest(i + 1)) + place)
                s.v.append(speed)
            }
        }
        let parts = max(1, Int((dt * 120).rounded(.up))), h = dt / Float(parts)
        let bodyVelocity = speed
        for part in 0..<parts {
            let shift = place - bodyVelocity * h * Float(parts - 1 - part)
            for i in 0..<n {
                let b = t.bones[i]
                hang(b)
                let base = rot[r.parent[b]] * turn(steer * (slot == 0 ? 1 : 0), ey)
                let o = rest(i + 1) - rest(i), start = pos[b] + shift
                let ideal = start + base.act(o)
                let k = t.stiff * limp * mix(1.5, 0.65, Float(i) / Float(max(1, n - 1)))
                var x = s.p[i], v = s.v[i]
                let carried = slot == 0 ? bodyVelocity : mix(bodyVelocity, .zero, 0)
                var a = (ideal - x) * (k * k) - (v - carried) * (k * 0.9)
                a -= ey * 9.81 * t.weight * 0.5
                let breeze = V3(sinf(clock * 3.1 + Float(i) * 0.9 + seed), sinf(clock * 4.3 + Float(i) * 1.3), cosf(clock * 2.7 + Float(i) * 0.7)) * 0.12
                a -= (flow + breeze * simd_length(flow)) * t.drag * (slot == 0 ? 0.10 : 1.0)
                v += a * h
                if simd_length(v - carried) > 40 { v = carried + unit(v - carried) * 40 }
                x += v * h
                let floor = ground(x.x, x.z) + 0.05 * model.scale * (slot == 0 ? 2 : 1)
                if x.y < floor { x.y = floor; v.y = max(0, v.y); v.x *= 0.9; v.z *= 0.9 }
                var dir = unit(x - start)
                if slot == 0 {
                    let straight = unit(base.act(o)), cosine = clamp(simd_dot(dir, straight), -1, 1), most: Float = mix(0.13, 0.30, mood[.limp])
                    if cosine < cosf(most) { dir = unit(straight * cosf(most) + across(dir, straight) * sinf(most)) }
                }
                let fixed = start + dir * simd_length(o)
                v += (fixed - x) / max(h, 1e-4) * 0.6
                s.p[i] = fixed
                s.v[i] = v
                rot[b] = Quat(from: unit(base.act(o)), to: dir) * base
            }
        }
        strands[slot] = s
    }

    private func herald(_ p: FlyerPose, _ dt: Float, _ flow: V3, _ forward: V3) {
        guard let pelvis = model.rider["pelvis"], let chest = model.rider["chest"], let head = model.rider["head"], let aR = model.rider["armR"], let fR = model.rider["foreR"], let aL = model.rider["armL"], let pole = model.rider["pole"] else { return }
        let M = mood
        let flat = across(forward, ey)
        let upright = aim(ez, ey, flat, ey)
        let speedy = clamp(simd_length(flow) / 25)
        let post = 0.06 * sinf(p.phase * 2 * .pi) * M[.amp]
        hang(pelvis)
        rot[pelvis] = simd_slerp(rot[model.chest], upright, 0.30) * turn(0.10 * speedy + post, ex)
        hang(chest)
        rot[chest] = simd_slerp(rot[pelvis], upright, 0.35 * (1 - M[.limp])) * turn(0.16 * speedy + post * 0.7 + M[.limp] * 0.6 + 0.02 * sinf(clock * 0.9 + seed), ex)
        let to = p.aim.map { unit($0 - p.position) } ?? flat
        let look = aim(ez, ey, unit(mix(flat, to, 0.75)), ey)
        hang(head)
        rot[head] = simd_slerp(rot[chest], look, 0.8 * (1 - M[.limp])) * turn(M[.limp] * 0.5, ex)
        set(aR, turn(0.05 * sinf(clock * 0.8), ex))
        set(fR, turn(0.04 * sinf(clock * 1.1), ex))
        set(aL, still)
        if let l = model.rider["armL"].map({ $0 + 1 }) { set(l, still) }
        hang(pole)
        rot[pole] = simd_slerp(rot[chest], upright, 0.55) * turn(-0.24 - 0.22 * speedy + post, ex) * turn(0.12, ez)
    }

    private func links() {
        for w in model.wings where w.strut >= 0 {
            let r = model.rig
            hang(w.strut); hang(w.prop)
            func stretch(_ b: Int, _ rest: V3, _ to: V3, _ pole: V3) {
                let d = rest - r.joint[b], q = to - pos[b]
                rot[b] = aim(d, ey, q, pole)
                size[b] = clamp(simd_length(q) / simd_length(d), 0.12, 1.4)
            }
            let tip = world(w.fingers.last!.last!, w.tips.last!), flank = world(w.flankBone, w.flank)
            let restMid = (w.tips.last! + w.flank) / 2
            let open = clamp(simd_distance(tip, flank) / simd_distance(w.tips.last!, w.flank))
            let slack = rot[0].act(w.strutEnd - restMid) * open - ey * (1 - open) * 0.25 * (1 - 0.8 * mood[.furl]) * model.scale
            let up = unit(rot[w.fore].act(ey) + rot[0].act(ey) * 0.5)
            stretch(w.strut, w.strutEnd, mix(tip, flank, 0.5) + slack, up)
            stretch(w.prop, w.propEnd, mix(world(w.fore, w.propEnd), world(w.fore, r.joint[w.fore]) + rot[w.hum].act(ez) * 0.12 * model.scale, mood[.furl]), up)
        }
    }

    private func write(_ p: FlyerPose, _ air: Float) {
        let r = model.rig
        if kind != .eagle {
            for b in model.loose where info[b].w == 0 { info[b].y = 0.10 + 0.25 * clamp(air / 25) }
            if kind == .herald {
                for e in model.ears { info[e] = V4(0.15, 0.5 + clamp(air / 25), 0, 0) }
                for c in model.chains { for (i, b) in c.bones.enumerated() { info[b].y = (0.12 + 0.75 * clamp(air / 22)) * (0.4 + 0.2 * Float(i)) } }
            }
        } else {
            let ruffle = 0.03 + 0.10 * clamp(air / 28) + mood[.twist] * -0.15 + 0.05 * mood[.furl] * powf(max(0, sinf(clock * 0.37 + seed)), 12) * 5
            for b in [model.root, model.pelvis, model.chest, model.head] + model.neck { info[b] = V4(mood[.furl] * 0.10, ruffle, 0, 0) }
        }
        for b in r.joint.indices {
            let q = simd_float3x3(rot[b]) * size[b], t = pos[b] - q * r.joint[b]
            rows[b * 4] = V4(q.columns.0.x, q.columns.1.x, q.columns.2.x, t.x)
            rows[b * 4 + 1] = V4(q.columns.0.y, q.columns.1.y, q.columns.2.y, t.y)
            rows[b * 4 + 2] = V4(q.columns.0.z, q.columns.1.z, q.columns.2.z, t.z)
            rows[b * 4 + 3] = info[b]
        }
        rows[Row.world * 4] = V4(clock.truncatingRemainder(dividingBy: 600), clamp(p.wet), clamp(p.soot), mood[.fire])
        for i in 0..<8 { rows[Row.wounds * 4 + i] = i < p.wounds.count ? V4(p.wounds[i].place, p.wounds[i].size) : .zero }
    }

    func frame(_ bone: Int, _ rest: V3, _ dir: V3, _ up: V3) -> simd_float4x4 {
        let z = unit(rot[bone].act(dir)), y = across(rot[bone].act(up), z), x = simd_cross(y, z)
        return simd_float4x4(V4(x, 0), V4(y, 0), V4(z, 0), V4(world(bone, rest) + place, 1))
    }
}

private enum Larder {
    static let edition: UInt32 = 2
    private static let fresh = ProcessInfo.processInfo.environment["FLYERS_FRESH"] != nil
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("VesperReach/flyers")
    private static let shipped: [URL] = {
        var places: [URL] = []
        if let inside = Bundle.main.resourceURL { places += [inside.appendingPathComponent("Flyers"), inside.appendingPathComponent("Assets/Flyers")] }
        for start in [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(), URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            guard var at = start?.standardizedFileURL else { continue }
            while at.path != "/" {
                places.append(at.appendingPathComponent("Assets/Flyers"))
                at.deleteLastPathComponent()
            }
        }
        return places.filter { FileManager.default.fileExists(atPath: $0.path) }
    }()

    static func name(_ kind: FlyerKind, _ model: Model) -> String {
        var h = Print()
        h.add(edition + 2)
        for j in model.rig.joint { h.add(j) }
        for p in model.rig.parent { h.add(UInt32(bitPattern: Int32(p))) }
        h.add(UInt32(truncatingIfNeeded: model.mark))
        h.add(UInt32(truncatingIfNeeded: model.mark >> 32))
        return "\(kind)-" + String(h.value, radix: 16)
    }

    static func read(_ name: String) -> Data? {
        guard !fresh else { return nil }
        for place in shipped + [folder].compactMap({ $0 }) {
            if let data = try? Data(contentsOf: place.appendingPathComponent(name + ".bin"), options: .mappedIfSafe) { return data }
        }
        return nil
    }

    static func write(_ name: String, _ data: Data) {
        guard let folder else { return }
        let files = FileManager.default, stem = name.prefix { $0 != "-" } + "-"
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent.hasPrefix(stem) { try? files.removeItem(at: old) }
        try? data.write(to: folder.appendingPathComponent(name + ".bin"), options: .atomic)
    }

    static func load(_ name: String) -> [Coat]? {
        guard let data = read(name) else { return nil }
        return data.withUnsafeBytes { raw -> [Coat]? in
            let head = 24 * 8
            guard raw.count > head else { return nil }
            let sizes = (0..<24).map { Int(truncatingIfNeeded: raw.load(fromByteOffset: $0 * 8, as: UInt64.self)) }
            guard sizes.allSatisfy({ $0 >= 0 && $0 < 1 << 28 }), head + sizes.reduce(0, +) * 4 == raw.count else { return nil }
            var at = head, coats: [Coat] = []
            for lod in 0..<4 {
                let coat = Coat()
                for (part, mesh) in [coat.hide, coat.film, coat.vane].enumerated() {
                    let n = sizes[(lod * 3 + part) * 2], k = sizes[(lod * 3 + part) * 2 + 1]
                    mesh.data = Array(UnsafeRawBufferPointer(rebasing: raw[at..<(at + n * 4)]).bindMemory(to: Float.self))
                    at += n * 4
                    mesh.order = Array(UnsafeRawBufferPointer(rebasing: raw[at..<(at + k * 4)]).bindMemory(to: UInt32.self))
                    at += k * 4
                }
                coats.append(coat)
            }
            return coats
        }
    }

    static func save(_ name: String, _ coats: [Coat]) {
        let meshes = coats.flatMap { [$0.hide, $0.film, $0.vane] }
        var data = Data()
        meshes.flatMap { [UInt64($0.data.count), UInt64($0.order.count)] }.withUnsafeBytes { data.append(contentsOf: $0) }
        for m in meshes {
            m.data.withUnsafeBytes { data.append(contentsOf: $0) }
            m.order.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        write(name, data)
    }

    static func texture(_ name: String, _ device: MTLDevice, _ format: MTLPixelFormat, _ w: Int, _ h: Int, _ bytes: Int, _ make: () -> MTLTexture?) -> MTLTexture? {
        let levels = (0...).prefix { max(w, h) >> $0 > 0 }.map { (max(1, w >> $0), max(1, h >> $0)) }
        let total = levels.reduce(0) { $0 + $1.0 * $1.1 * bytes }, file = "\(name)-\(edition)"
        if let data = read(file), data.count == total {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: true)
            plan.usage = .shaderRead
            plan.storageMode = .shared
            guard let t = device.makeTexture(descriptor: plan) else { return nil }
            data.withUnsafeBytes { raw in
                var at = 0
                for (i, l) in levels.enumerated() {
                    t.replace(region: MTLRegionMake2D(0, 0, l.0, l.1), mipmapLevel: i, withBytes: raw.baseAddress! + at, bytesPerRow: l.0 * bytes)
                    at += l.0 * l.1 * bytes
                }
            }
            return t
        }
        guard let t = make() else { return nil }
        var data = Data(count: total)
        data.withUnsafeMutableBytes { raw in
            var at = 0
            for (i, l) in levels.enumerated() {
                t.getBytes(raw.baseAddress! + at, bytesPerRow: l.0 * bytes, from: MTLRegionMake2D(0, 0, l.0, l.1), mipmapLevel: i)
                at += l.0 * l.1 * bytes
            }
        }
        write(file, data)
        return t
    }
}

private final class Skins {
    static let shade = 2
    let kind: FlyerKind
    let texture: MTLTexture
    let plain: [[SCNGeometry]]
    let soft: [[SCNGeometry]]
    let cast: [SCNGeometry]

    init?(_ kind: FlyerKind, _ shapes: [[SCNGeometry]]) {
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 12, height: Row.count, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let made = MeshStore.device?.makeTexture(descriptor: plan) else { return nil }
        let rig = SCNMaterialProperty(contents: made)
        func dress(_ shape: SCNGeometry, _ m: SCNMaterial) -> SCNGeometry {
            let g = shape.copy() as! SCNGeometry
            g.name = shape.name
            g.materials = [m]
            return g
        }
        func part(_ g: SCNGeometry) -> Int { Int(g.name ?? "0") ?? 0 }
        self.kind = kind
        texture = made
        plain = shapes.enumerated().map { lod, all in all.map { dress($0, Skins.material(part($0), kind, lod, false, rig)) } }
        soft = shapes.enumerated().map { lod, all in all.map { dress($0, Skins.material(part($0), kind, lod, true, rig)) } }
        cast = shapes[Skins.shade].map { dress($0, Skins.shadow(part($0), kind, rig)) }
        clear()
    }

    func clear() {
        let none = [V4](repeating: .zero, count: Row.count * 12)
        none.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, 12, Row.count), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 192) }
    }

    func write(_ rows: [V4], _ slot: Int) {
        rows.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(slot * 4, 0, 4, Row.count), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 64) }
    }

    private static func vertex(_ part: Int, _ words: String, _ cast: String) -> String {
        (part == 1 ? filmVertex : bodyVertex).replacingOccurrences(of: "FLYERWORDS", with: words).replacingOccurrences(of: "FLYERCAST", with: cast)
    }

    private static func shadow(_ place: Int, _ kind: FlyerKind, _ rig: SCNMaterialProperty) -> SCNMaterial {
        let part = place == 3 ? 0 : place
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.colorBufferWriteMask = []
        m.isDoubleSided = part == 1
        m.shaderModifiers = [.geometry: vertex(part, "float flyerInset;\n", castCode)]
        m.setValue(rig, forKey: "flyerRig")
        m.setValue(NSNumber(value: part == 0 ? [Float(0.05), 0.03, 0.02][kind.rawValue] : part == 1 ? 0.04 : 0.015), forKey: "flyerInset")
        return m
    }

    private static func material(_ place: Int, _ kind: FlyerKind, _ lod: Int, _ fading: Bool, _ rig: SCNMaterialProperty) -> SCNMaterial {
        let part = place == 3 ? 0 : place
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor.white
        m.roughness.contents = 0.6
        m.metalness.contents = 0.0
        m.emission.contents = NSColor.black
        m.isDoubleSided = part == 1
        m.cullMode = .back
        let surface = (place == 0 ? hideSurface : [bodySurface, filmSurface, vaneSurface][part]).replacingOccurrences(of: "FLYERFADE", with: fading ? fadeCode : "").replacingOccurrences(of: "FLYERMOON", with: "float3(\(LightScale.moonKey.x), \(LightScale.moonKey.y), \(LightScale.moonKey.z))").replacingOccurrences(of: "FLYERWORDS", with: fading ? "float flyerStep;\n" : "")
        var parts: [SCNShaderModifierEntryPoint: String] = [.geometry: vertex(part, "", ""), .surface: surface]
        if part == 0 { parts[.lightingModel] = solid }
        if part == 1 { parts[.lightingModel] = thin("float3(0.50, 0.165, 0.070)", "float3(0.330, 0.305, 0.275)", 0.62) }
        if part == 2 { parts[.lightingModel] = thin("float3(0.34, 0.24, 0.15)", "float3(0.270, 0.250, 0.225)", 0.8) }
        m.shaderModifiers = parts
        m.setValue(rig, forKey: "flyerRig")
        if fading { m.setValue(NSNumber(value: Float(lod)), forKey: "flyerStep") }
        if part == 0 {
            m.setValue(SCNMaterialProperty(contents: Grain.shared.scales as Any), forKey: "flyerScale")
            m.setValue(NSNumber(value: [Float(0.62), 1.25, 1.7][kind.rawValue]), forKey: "flyerSize")
        }
        if part < 2 { m.setValue(SCNMaterialProperty(contents: Grain.shared.folds as Any), forKey: "flyerFold") }
        if part == 1 { m.setValue(SCNMaterialProperty(contents: Grain.shared.web as Any), forKey: "flyerVein") }
        FlameField.shared.adopt(m)
        if part == 0, let text = m.shaderModifiers?[.surface] {
            let faces = "((dot(_surface.normal, l.dir) > 0.0 || length_squared(dfdx(_surface.normal)) + length_squared(dfdy(_surface.normal)) > 0.35) ? 1.0 : 0.0)"
            m.shaderModifiers?[.surface] = text.replacingOccurrences(of: "#define moonFaces(l) 1.0", with: "#define moonFaces(l) " + faces)
        }
        return m
    }
}

final class FlyerView {
    private final class Actor {
        let skins: Skins
        let root = SCNNode()
        var body: Body
        var pose: FlyerPose
        var nodes: [[SCNNode]] = []
        var cast: [SCNNode] = []
        var lit = [false, false, false, false]
        var soft = false
        var dark = false
        var seen = false
        var veil: Float = 1
        var owed: Float = 0
        var turn = 0

        init(_ skins: Skins, _ body: Body, _ pose: FlyerPose) {
            self.skins = skins
            self.body = body
            self.pose = pose
            func node(_ g: SCNGeometry) -> SCNNode {
                let n = SCNNode(geometry: g)
                n.isHidden = true
                root.addChildNode(n)
                return n
            }
            nodes = skins.plain.map { $0.map(node) }
            nodes.joined().forEach { $0.castsShadow = false }
            cast = skins.cast.map(node)
            cast.forEach { $0.renderingOrder = 900 }
        }

        func begin(_ body: Body, _ pose: FlyerPose, _ veil: Float) {
            self.body = body
            self.pose = pose
            self.veil = veil
            owed = 0
        }

        func show(_ on: [Bool], soft: Bool, dark: Bool) {
            for lod in nodes.indices {
                if on[lod] != lit[lod] { nodes[lod].forEach { $0.isHidden = !on[lod] } }
                if soft != self.soft { for (i, n) in nodes[lod].enumerated() { n.geometry = soft ? skins.soft[lod][i] : skins.plain[lod][i] } }
            }
            if dark != self.dark { cast.forEach { $0.isHidden = !dark } }
            lit = on
            self.soft = soft
            self.dark = dark
        }
    }

    private final class Shelf {
        let lock = NSLock()
        var model: Model?
        var shapes: [[SCNGeometry]] = []
        var spare: [Actor] = []
    }

    private static let shelves = FlyerKind.allCases.map { _ in Shelf() }

    private let root = SCNNode()
    private var actors: [Int: Actor] = [:]
    private var last: Double?
    var ground: (Float, Float) -> Float = { _, _ in 0 }
    var wind: (SIMD3<Float>) -> SIMD3<Float> = { p in
        let w = Air.shared.wind(x: p.x, y: p.y, z: p.z)
        return SIMD3(w.x, 0, w.y)
    }
    var forceLevel: Int?
    var hidden = false { didSet { if hidden != oldValue { root.isHidden = hidden } } }
    private(set) var triangles = 0
    private(set) var draws = 0

    init(root parent: SCNNode) {
        root.name = "flyers"
        parent.addChildNode(root)
    }

    static func prepare(_ kinds: [FlyerKind] = FlyerKind.allCases) {
        _ = Grain.shared
        DispatchQueue.concurrentPerform(iterations: kinds.count) { i in
            Offstage.build {
                let kind = kinds[i], shelf = shelves[kind.rawValue]
                _ = model(kind)
                shelf.lock.lock()
                defer { shelf.lock.unlock() }
                while shelf.spare.count < [1, 3, 3][kind.rawValue] {
                    guard let a = fresh(kind, shelf) else { return }
                    shelf.spare.append(a)
                }
            }
        }
    }

    static func skin(_ kind: FlyerKind, near p: SIMD3<Float>) -> SIMD3<Float> {
        model(kind).skin.min { simd_distance_squared($0, p) < simd_distance_squared($1, p) } ?? p
    }
    static func standHeight(_ kind: FlyerKind) -> Float { [2.42, 1.505, 1.40][kind.rawValue] }
    static func wingspan(_ kind: FlyerKind) -> Float { [25, 12.9, 9][kind.rawValue] }

    private static func fresh(_ kind: FlyerKind, _ shelf: Shelf) -> Actor? {
        guard let model = shelf.model, let skins = Skins(kind, shelf.shapes) else { return nil }
        return Actor(skins, Body(model, kind, 0), FlyerPose(id: 0, kind: kind, position: .zero))
    }

    private static func take(_ p: FlyerPose, _ veil: Float) -> Actor? {
        let shelf = shelves[p.kind.rawValue]
        shelf.lock.lock()
        defer { shelf.lock.unlock() }
        guard let model = shelf.model, let a = shelf.spare.popLast() ?? fresh(p.kind, shelf) else { return nil }
        a.begin(Body(model, p.kind, p.id), p, veil)
        return a
    }

    private static func give(_ a: Actor) {
        a.root.removeFromParentNode()
        a.show([false, false, false, false], soft: false, dark: false)
        let shelf = shelves[a.skins.kind.rawValue]
        shelf.lock.lock()
        shelf.spare.append(a)
        shelf.lock.unlock()
    }

    private static func model(_ kind: FlyerKind) -> Model {
        let shelf = shelves[kind.rawValue]
        shelf.lock.lock()
        defer { shelf.lock.unlock() }
        if let m = shelf.model { return m }
        let make = [dragon, herald, eagle][kind.rawValue]
        var model = make(true)
        let name = Larder.name(kind, model), kept = Larder.load(name)
        if let kept { model.coats = kept } else { model = make(false) }
        precondition(model.rig.joint.count <= 128)
        if kind == .herald { model.resize(0.86, meshes: kept == nil) }
        if kept == nil { Larder.save(name, model.coats) }
        let reach = CGFloat(model.span) * 0.66
        shelf.shapes = model.coats.map { coat -> [SCNGeometry] in
            [coat.hide, coat.film, coat.vane].enumerated().flatMap { i, mesh -> [SCNGeometry] in
                let n = mesh.count
                guard n > 0, let data = mesh.data.withUnsafeBufferPointer({ MeshStore.buffer($0) }) else { return [] }
                var plain: [UInt32] = [], other: [UInt32] = []
                if i == 0 {
                    for t in stride(from: 0, to: mesh.order.count - 2, by: 3) {
                        let k = (0..<3).map { mesh.data[Int(mesh.order[t + $0]) * Mesh.width + 13] }
                        if k[0] == k[1] && k[1] == k[2] && (k[0] == Kind.hide || k[0] == Kind.horn) { plain += mesh.order[t..<(t + 3)] } else { other += mesh.order[t..<(t + 3)] }
                    }
                } else { plain = mesh.order }
                func source(_ s: SCNGeometrySource.Semantic, _ f: MTLVertexFormat, _ o: Int) -> SCNGeometrySource {
                    SCNGeometrySource(buffer: data, vertexFormat: f, semantic: s, vertexCount: n, dataOffset: o * 4, dataStride: Mesh.width * 4)
                }
                return [(i, plain), (3, other)].compactMap { part, order in
                guard let element = MeshStore.element(order, vertices: n) else { return nil }
                let g = SCNGeometry(sources: [source(.vertex, .float3, 0), source(.normal, .float3, 3), source(.color, .float4, 6)] + (0..<7).map { source(.texcoord, .float2, 10 + $0 * 2) }, elements: [element])
                g.name = "\(part)"
                g.boundingBox = (min: SCNVector3(-reach, -reach, -reach), max: SCNVector3(reach, reach, reach))
                return g
                }
            }
        }
        let coarse = model.coats[2].hide
        model.skin = (0..<coarse.count).map { i in V3(coarse.data[i * Mesh.width], coarse.data[i * Mesh.width + 1], coarse.data[i * Mesh.width + 2]) }
        model.coats = []
        shelf.model = model
        return model
    }

    static func looks() -> [(shape: SCNGeometry, shadow: Bool)] {
        [FlyerKind.dragon, .eagle].flatMap { kind -> [(shape: SCNGeometry, shadow: Bool)] in
            let shelf = shelves[kind.rawValue]
            shelf.lock.lock()
            defer { shelf.lock.unlock() }
            guard let skins = shelf.spare.last?.skins else { return [] }
            func wanted(_ g: SCNGeometry) -> Bool { (g.name == "2") == (kind == .eagle) }
            return (skins.plain[0] + skins.soft[0]).filter(wanted).map { ($0, false) } + skins.cast.filter(wanted).map { ($0, true) }
        }
    }

    private var lens: (eye: SIMD3<Float>, forward: SIMD3<Float>)?

    func reset() {
        lens = nil
        actors.values.forEach(FlyerView.give)
        actors = [:]
        last = nil
    }

    func update(_ poses: [FlyerPose], time: Double, view: DetailView) {
        let cut = lens.map { simd_distance($0.eye, view.eye) > 12 || simd_dot($0.forward, view.forward) < 0.8 } ?? true
        lens = (view.eye, view.forward)
        let opening = last == nil || cut
        let dt = Float(min(0.1, max(0, time - (last ?? time))))
        last = time
        triangles = 0
        draws = 0
        if poses.isEmpty && actors.isEmpty { return }
        actors.values.forEach { $0.seen = false }
        for p in poses {
            if let a = actors[p.id], a.skins.kind != p.kind {
                FlyerView.give(a)
                actors[p.id] = nil
            }
            if actors[p.id] == nil {
                guard p.visible, let a = FlyerView.take(p, opening ? 1 : 0) else { continue }
                actors[p.id] = a
                root.addChildNode(a.root)
            }
            actors[p.id]?.seen = p.visible
            actors[p.id]?.pose = p
        }
        for (id, a) in actors {
            a.veil = clamp(a.veil + (a.seen ? dt : -dt) / 0.7)
            if a.veil <= 0 && !a.seen {
                FlyerView.give(a)
                actors[id] = nil
                continue
            }
            if cut {
                a.body.detail = DetailState()
                if a.seen { a.veil = 1 }
            }
            draw(a, dt, view)
        }
    }

    private func draw(_ a: Actor, _ dt: Float, _ view: DetailView) {
        let p = a.pose, body = a.body, kind = p.kind.rawValue
        let span = FlyerView.wingspan(p.kind)
        let limits: SIMD3<Float> = [SIMD3(50, 30, 9), SIMD3(72, 36, 12), SIMD3(90, 42, 14)][kind]
        var level = view.detail(at: p.position, radius: span * 0.12, thresholds: limits, dt: dt, state: &body.detail)
        if let forceLevel { level = DetailLevel(level: forceLevel, nextLevel: forceLevel, blend: 0, pixelsPerMeter: level.pixelsPerMeter) }
        let pixels = span * level.pixelsPerMeter
        let veil = a.veil * ramp(1.0, 3.0, pixels)
        let dark = a.veil * ramp(14, 40, pixels)
        let shown = veil > 0.004 && view.inFrustum(center: p.position, radius: span * 0.62)
        let shadow = dark > 0.004
        a.owed += dt
        let idle = !shown && !shadow && p.fire <= 0 && p.act != .breathe && !body.fresh
        if !idle || a.owed >= 0.08 {
            body.animate(p, dt: a.owed, ground: ground, wind: wind(p.position))
            a.owed = 0
        }
        guard shown || shadow else {
            a.show([false, false, false, false], soft: a.soft, dark: false)
            return
        }
        let changing = level.blend > 0 && level.level != level.nextLevel
        var fades = V4(repeating: 1), on = [false, false, false, false]
        if changing {
            fades[level.level] = -max(0.001, level.blend)
            fades[level.nextLevel] = level.blend
        }
        if shown {
            on[level.level] = true
            if changing { on[level.nextLevel] = true }
        }
        body.rows[Row.world * 4 + 1] = fades
        body.rows[Row.world * 4 + 2] = V4(dark, veil, p.wounds.isEmpty ? 0 : 1, 0)
        a.turn = (a.turn + 1) % 3
        a.skins.write(body.rows, a.turn)
        a.root.simdTransform = simd_float4x4(diagonal: V4(V3(repeating: 1 + Float(a.turn) * 0.01), 1)) + simd_float4x4(.zero, .zero, .zero, V4(p.position, 0))
        a.show(on, soft: changing || veil < 0.998, dark: shadow)
        for lod in on.indices where on[lod] {
            for g in a.skins.plain[lod] { triangles += g.elements[0].primitiveCount; draws += 1 }
        }
    }

    func mouth(_ id: Int) -> simd_float4x4? {
        guard let b = actors[id]?.body else { return nil }
        var f = b.frame(b.model.head, b.model.mouth, ez, ey)
        let gape = max(0, -b.model.shut + b.mood[.jaw] * b.model.gape) * 0.5
        let q = simd_float4x4(simd_quatf(angle: gape, axis: SIMD3(1, 0, 0)))
        let at = f.columns.3
        f.columns.3 = SIMD4(0, 0, 0, 1)
        f = f * q
        f.columns.3 = at
        return f
    }

    func talon(_ id: Int, left: Bool) -> simd_float4x4? {
        guard let b = actors[id]?.body, let l = b.model.legs.first(where: { !$0.front && ($0.side > 0) == left }) else { return nil }
        return b.frame(l.foot, l.ball, ez, ey)
    }

    func anchor(_ id: Int, place: SIMD3<Float>) -> SIMD3<Float>? {
        guard let b = actors[id]?.body else { return nil }
        return b.world(b.model.root, place) + b.place
    }

    func feet(_ id: Int) -> [(place: SIMD3<Float>, planted: Bool)] {
        guard let b = actors[id]?.body else { return [] }
        return b.model.legs.indices.map { i in
            let l = b.model.legs[i], s = b.steps[i]
            return (b.world(l.foot, l.ball) + b.place, s.down && s.t >= 1 && s.weight >= 1)
        }
    }
}
