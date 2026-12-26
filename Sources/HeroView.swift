import AppKit
import Metal
import SceneKit
import simd

private typealias V2 = SIMD2<Float>
private typealias V3 = SIMD3<Float>
private typealias M3 = simd_float3x3

private func hex(_ value: Int) -> V3 {
    func channel(_ shift: Int) -> Float { powf(Float((value >> shift) & 255) / 255, 2.2) }
    return V3(channel(16), channel(8), channel(0))
}

@inline(__always) private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) private func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
@inline(__always) private func step(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
@inline(__always) private func unit(_ v: V3) -> V3 {
    let l = simd_length_squared(v)
    return l > 1e-12 ? v / l.squareRoot() : V3(0, 1, 0)
}
@inline(__always) private func across(_ v: V3, _ axis: V3) -> V3 {
    let flat = v - axis * simd_dot(v, axis)
    if simd_length_squared(flat) > 1e-7 { return unit(flat) }
    return unit(simd_cross(axis, abs(axis.x) < 0.8 ? V3(1, 0, 0) : V3(0, 0, 1)))
}
private func spin(_ angle: Float, _ axis: V3) -> M3 { M3(simd_quatf(angle: angle, axis: axis)) }
private func euler(_ v: V3) -> M3 { spin(v.y, V3(0, 1, 0)) * spin(v.x, V3(1, 0, 0)) * spin(v.z, V3(0, 0, 1)) }
@inline(__always) private func basis(_ a: V3, _ b: V3) -> M3 {
    let v = across(b, a)
    return M3(columns: (a, v, simd_cross(a, v)))
}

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

private struct Dice {
    var state: UInt64
    mutating func roll(_ low: Float, _ high: Float) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Float((state >> 40) & 0xFFFF) / 65535
    }
}

private enum Bone {
    static let pelvis = 0, spine = 1, chest = 2, neck = 3, head = 4
    static let clavR = 5, upperR = 6, foreR = 7, twistR = 8, handR = 9
    static let clavL = 10, upperL = 11, foreL = 12, twistL = 13, handL = 14
    static let thighR = 15, shinR = 16, footR = 17, toeR = 18
    static let thighL = 19, shinL = 20, footL = 21, toeL = 22
    static let weapon = 23, off = 24, skirt = 25, charm = 31, tail = 32
    static let chain = 34, links = 12, maul = 46, fingers = 47, count = 48
}

private struct Skin {
    var ids: Float
    var a: Float
    var b: Float
    init(_ i: Int, _ j: Int, _ k: Int, _ a: Float, _ b: Float) {
        ids = Float(i + j * 64 + k * 4096)
        self.a = a
        self.b = b
    }
    init(_ bone: Int) { self.init(bone, bone, bone, 1, 0) }
}

private struct Stuff {
    var tint: V3
    var rough: Float
    var metal: Float = 0
    var kind: V3 = .zero
    var glow: Float = 0
    var soak: Float = 0
    var mud: Float = 0
    var wear: Float = 0

    static func skin(_ c: V3) -> Stuff { Stuff(tint: mix(V3(repeating: simd_dot(c, V3(0.3, 0.55, 0.15))), c, 0.8), rough: 0.68, soak: 0.1) }
    static func cloth(_ c: Int, _ rough: Float = 0.92) -> Stuff { Stuff(tint: hex(c), rough: rough, kind: V3(1, 0, 0), soak: 1) }
    static func hide(_ c: Int, _ rough: Float = 0.62) -> Stuff { Stuff(tint: hex(c), rough: rough, kind: V3(0, 1, 0), soak: 0.7) }
    static func ore(_ c: Int, _ rough: Float = 0.42, _ metal: Float = 0.9) -> Stuff { Stuff(tint: hex(c), rough: rough, metal: metal, kind: V3(0, 0, 1), soak: 0.25) }
    static func wood(_ c: Int) -> Stuff { Stuff(tint: hex(c), rough: 0.7, kind: V3(0, 0.6, 0.2), soak: 0.5) }
    static func hair(_ c: Int) -> Stuff { Stuff(tint: hex(c), rough: 0.82, soak: 0.3) }
    func toned(_ f: Float) -> Stuff { var s = self; s.tint *= f; return s }
    func tinted(_ c: V3, _ f: Float) -> Stuff { var s = self; s.tint = mix(s.tint, c, f); return s }
    func worn(_ f: Float) -> Stuff { var s = self; s.wear = f; return s }
}

private struct Blob {
    var kind: Int32 = 0
    var cut = false
    var stuff: Int32 = 0
    var origin = V3.zero
    var x = V3(1, 0, 0), y = V3(0, 1, 0), z = V3(0, 0, 1)
    var inverse = V3(1, 1, 1)
    var span: Float = 0
    var reach: Float = 0
    var taper: Float = 0
    var ratio: Float = 1
    var k: Float = 0

    @inline(__always) func distance(_ p: V3) -> Float {
        let q = p - origin
        if kind == 1 {
            let l = V3(simd_dot(q, x), simd_dot(q, y), simd_dot(q, z)) * inverse
            let a = simd_length(l)
            let b = simd_length(l * inverse)
            return b > 1e-6 ? a * (a - 1) / b : -reach
        }
        if kind == 2 {
            let u = q.x * x.x
            let v = q.y - taper * u
            let e = 1 - (u * inverse.x) * (u * inverse.x)
            return max(max(v - reach * e, -span * e - v), q.z) * 0.75
        }
        var l = V3(simd_dot(q, x) * inverse.x, simd_dot(q, y), simd_dot(q, z) * inverse.z)
        let t = min(1, max(0, l.y * span))
        l.y -= t * inverse.y
        return (simd_length(l) - reach - taper * t) * ratio
    }
}

private final class Form {
    var blobs: [Blob] = []
    var bump: ((V3) -> Float)?
    var slack: Float = 0.012

    func cone(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, _ k: Float, _ stuff: Int, cut: Bool = false, flat: Float = 1, side: V3 = V3(1, 0, 0)) {
        var s = Blob()
        let d = b - a, l = max(1e-5, simd_length(d))
        s.origin = a
        s.y = d / l
        s.x = across(side, s.y)
        s.z = simd_cross(s.x, s.y)
        s.span = 1 / l
        s.inverse = V3(1, l, 1 / flat)
        s.reach = ra
        s.taper = rb - ra
        s.ratio = min(1, flat)
        s.k = k
        s.cut = cut
        s.stuff = Int32(stuff)
        blobs.append(s)
    }

    func egg(_ c: V3, _ r: V3, _ k: Float, _ stuff: Int, cut: Bool = false, turn: M3 = matrix_identity_float3x3) {
        var s = Blob()
        s.kind = 1
        s.origin = c
        s.x = turn.columns.0
        s.y = turn.columns.1
        s.z = turn.columns.2
        s.inverse = 1 / r
        s.reach = min(r.x, min(r.y, r.z))
        s.k = k
        s.cut = cut
        s.stuff = Int32(stuff)
        blobs.append(s)
    }

    func almond(_ c: V3, side: Float, half: Float, up: Float, low: Float, tilt: Float) {
        var s = Blob()
        s.kind = 2
        s.origin = c
        s.x = V3(side, 0, 0)
        s.inverse.x = 1 / half
        s.reach = up
        s.span = low
        s.taper = tilt
        s.k = 0.002
        s.cut = true
        blobs.append(s)
    }

    @inline(__always) static func sum(_ p: V3, _ list: UnsafeBufferPointer<Blob>) -> Float {
        var d: Float = 10
        for i in 0..<list.count {
            let e = list[i].distance(p), k = list[i].k
            if list[i].cut {
                let h = max(0, k - abs(d + e))
                d = max(d, -e) + (k > 0 ? h * h / (4 * k) : 0)
            } else {
                let h = max(0, k - abs(d - e))
                d = min(d, e) - (k > 0 ? h * h / (4 * k) : 0)
            }
        }
        return d
    }

    func value(_ p: V3) -> Float {
        let d = blobs.withUnsafeBufferPointer { Form.sum(p, $0) }
        guard let bump, abs(d) < 0.05 else { return d }
        return d - bump(p)
    }

    func normal(_ p: V3) -> V3 {
        let e: Float = 0.003
        return unit(V3(value(p + V3(e, 0, 0)) - value(p - V3(e, 0, 0)), value(p + V3(0, e, 0)) - value(p - V3(0, e, 0)), value(p + V3(0, 0, e)) - value(p - V3(0, 0, e))))
    }

    func land(_ origin: V3, _ direction: V3, from: Float = 0.45) -> (V3, V3) {
        var p = origin + direction * from
        for _ in 0..<24 {
            let d = value(p)
            if d < 0.0008 { break }
            p -= direction * d * 0.85
        }
        return (p, normal(p))
    }
}

private final class Clay {
    let lod: Int
    var data: [Float] = []
    var faces: [UInt32] = []
    var count: UInt32 = 0
    static let stride = 23

    init(_ lod: Int) { self.lod = lod }

    @discardableResult @inline(__always)
    func add(_ p: V3, _ n: V3, _ s: Stuff, _ skin: Skin, _ ao: Float = 1, _ sway: Float = 0) -> UInt32 {
        data.append(contentsOf: CollectionOfOne(p.x))
        data.append(p.y); data.append(p.z)
        data.append(n.x); data.append(n.y); data.append(n.z)
        data.append(s.tint.x); data.append(s.tint.y); data.append(s.tint.z)
        data.append(skin.ids); data.append(skin.a)
        data.append(skin.b); data.append(sway)
        data.append(s.metal); data.append(s.rough)
        data.append(s.kind.x); data.append(s.kind.y)
        data.append(s.kind.z); data.append(ao)
        data.append(s.glow); data.append(s.soak)
        data.append(s.mud); data.append(s.wear)
        count += 1
        return count - 1
    }

    func twin(_ index: UInt32, _ n: V3) -> UInt32 {
        let o = Int(index) * Clay.stride
        data.append(contentsOf: Array(data[o..<(o + Clay.stride)]))
        let e = data.count - Clay.stride
        data[e + 3] = n.x; data[e + 4] = n.y; data[e + 5] = n.z
        count += 1
        return count - 1
    }

    func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) { faces.append(a); faces.append(b); faces.append(c) }
    func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { tri(a, b, c); tri(a, c, d) }

    func flat(_ p: [V3], _ s: Stuff, _ skin: Skin, _ ao: Float = 1) {
        let n = unit(simd_cross(p[1] - p[0], p[2] - p[0]))
        let i = p.map { add($0, n, s, skin, ao) }
        for k in 1..<(i.count - 1) { tri(i[0], i[k], i[k + 1]) }
    }

    func cast(_ form: Form, _ lo: V3, _ hi: V3, _ cell: Float, hole: (V3, V3)? = nil, shade: Float = 0.022, skin: (V3) -> Skin, paint: (V3, V3, Int, Float) -> Stuff) {
        let size = ((hi - lo) / cell).rounded(.up)
        let nx = Int(size.x), ny = Int(size.y), nz = Int(size.z)
        var ids = [Int32](repeating: -1, count: nx * ny * nz)
        let bound = cell * 4 * 1.7321
        var near: [Blob] = []
        near.reserveCapacity(form.blobs.count)
        let bump = form.bump
        let slack = form.slack, near0 = form.slack * 1.15
        var values = [Float](repeating: 0, count: 729)
        for bz in 0..<((nz + 7) / 8) {
            for by in 0..<((ny + 7) / 8) {
                for bx in 0..<((nx + 7) / 8) {
                    let corner = V3(Float(bx * 8), Float(by * 8), Float(bz * 8))
                    let middle = lo + (corner + 4) * cell
                    let rough = form.blobs.withUnsafeBufferPointer { Form.sum(middle, $0) }
                    if abs(rough) > bound + slack { continue }
                    near.removeAll(keepingCapacity: true)
                    for b in form.blobs {
                        let d = b.distance(middle)
                        if b.cut ? d < bound + b.k + 0.004 : d < rough + 2 * bound + b.k + 0.012 { near.append(b) }
                    }
                    if near.isEmpty { continue }
                    near.withUnsafeBufferPointer { list in
                        @inline(__always) func value(_ p: V3) -> Float {
                            let d = Form.sum(p, list)
                            if let bump, abs(d) < near0 { return d - bump(p) }
                            return d
                        }
                        var o = 0
                        var low = false, high = false
                        for k in 0...8 {
                            for j in 0...8 {
                                for i in 0...8 {
                                    let v = value(lo + (corner + V3(Float(i), Float(j), Float(k))) * cell)
                                    values[o] = v
                                    if v < 0 { low = true } else { high = true }
                                    o += 1
                                }
                            }
                        }
                        guard low && high else { return }
                        values.withUnsafeBufferPointer { v in
                            for k in 0..<8 where bz * 8 + k < nz {
                                for j in 0..<8 where by * 8 + j < ny {
                                    for i in 0..<8 where bx * 8 + i < nx {
                                        let at = i + j * 9 + k * 81
                                        let c = (v[at], v[at + 1], v[at + 9], v[at + 10], v[at + 81], v[at + 82], v[at + 90], v[at + 91])
                                        let mask = (c.0 < 0 ? 1 : 0) + (c.1 < 0 ? 1 : 0) + (c.2 < 0 ? 1 : 0) + (c.3 < 0 ? 1 : 0) + (c.4 < 0 ? 1 : 0) + (c.5 < 0 ? 1 : 0) + (c.6 < 0 ? 1 : 0) + (c.7 < 0 ? 1 : 0)
                                        if mask == 0 || mask == 8 { continue }
                                        var total = V3.zero, hits: Float = 0
                                        @inline(__always) func edge(_ a: Float, _ b: Float, _ p: V3, _ d: V3) {
                                            if (a < 0) != (b < 0) { total += p + d * (a / (a - b)); hits += 1 }
                                        }
                                        let ex = V3(1, 0, 0), ey = V3(0, 1, 0), ez = V3(0, 0, 1)
                                        edge(c.0, c.1, .zero, ex); edge(c.2, c.3, ey, ex); edge(c.4, c.5, ez, ex); edge(c.6, c.7, V3(0, 1, 1), ex)
                                        edge(c.0, c.2, .zero, ey); edge(c.1, c.3, ex, ey); edge(c.4, c.6, ez, ey); edge(c.5, c.7, V3(1, 0, 1), ey)
                                        edge(c.0, c.4, .zero, ez); edge(c.1, c.5, ex, ez); edge(c.2, c.6, ey, ez); edge(c.3, c.7, V3(1, 1, 0), ez)
                                        let whole = SIMD3<Int>(bx * 8 + i, by * 8 + j, bz * 8 + k)
                                        var p = lo + (V3(Float(whole.x), Float(whole.y), Float(whole.z)) + total / hits) * cell
                                        if let hole, all(p .> hole.0 + cell), all(p .< hole.1 - cell) { continue }
                                        let e = cell * 0.45
                                        let d1 = value(p + V3(e, -e, -e)), d2 = value(p + V3(-e, -e, e)), d3 = value(p + V3(-e, e, -e)), d4 = value(p + V3(e, e, e))
                                        let n = unit(V3(d1 - d2 - d3 + d4, -d1 - d2 + d3 + d4, -d1 + d2 - d3 + d4))
                                        p -= n * max(-cell * 0.5, min(cell * 0.5, (d1 + d2 + d3 + d4) * 0.25))
                                        let a1 = value(p + n * shade * 0.35), a2 = value(p + n * shade)
                                        let ao = max(0.25, min(1, 0.35 + 0.65 * (0.5 * a1 / (shade * 0.35) + 0.5 * a2 / shade)))
                                        var best: Float = 10
                                        var stuff = 0
                                        for b in list where !b.cut {
                                            let d = b.distance(p)
                                            if d < best { best = d; stuff = Int(b.stuff) }
                                        }
                                        ids[whole.x + nx * (whole.y + ny * whole.z)] = Int32(add(p, n, paint(p, n, stuff, ao), skin(p), ao))
                                    }
                                }
                            }
                            @inline(__always) func at(_ x: Int, _ y: Int, _ z: Int) -> Int32 {
                                x < 0 || y < 0 || z < 0 ? -1 : ids[x + nx * (y + ny * z)]
                            }
                            @inline(__always) func patch(_ a: Int32, _ b: Int32, _ c: Int32, _ d: Int32, _ out: Bool) {
                                if a < 0 || b < 0 || c < 0 || d < 0 { return }
                                let q = (UInt32(a), UInt32(b), UInt32(c), UInt32(d))
                                if out { quad(q.0, q.1, q.2, q.3) } else { quad(q.3, q.2, q.1, q.0) }
                            }
                            for k in 0..<8 where bz * 8 + k < nz {
                                for j in 0..<8 where by * 8 + j < ny {
                                    for i in 0..<8 where bx * 8 + i < nx {
                                        let o = i + j * 9 + k * 81
                                        let inside = v[o] < 0
                                        let x = bx * 8 + i, y = by * 8 + j, z = bz * 8 + k
                                        if inside != (v[o + 1] < 0) { patch(at(x, y, z), at(x, y - 1, z), at(x, y - 1, z - 1), at(x, y, z - 1), inside) }
                                        if inside != (v[o + 9] < 0) { patch(at(x, y, z), at(x, y, z - 1), at(x - 1, y, z - 1), at(x - 1, y, z), inside) }
                                        if inside != (v[o + 81] < 0) { patch(at(x, y, z), at(x - 1, y, z), at(x - 1, y - 1, z), at(x, y - 1, z), inside) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func sheet(_ columns: Int, _ rows: Int, thick: Float, ring: Bool = false, skin: (V3, Float, Float) -> Skin, sway: (Float, Float) -> Float = { _, _ in 0 }, paint: (V3, Float, Float) -> Stuff, shape: (Float, Float) -> V3) {
        var points = [V3](repeating: .zero, count: (columns + 1) * (rows + 1))
        for r in 0...rows {
            for c in 0...columns { points[c + r * (columns + 1)] = shape(Float(c) / Float(columns), Float(r) / Float(rows)) }
        }
        func at(_ c: Int, _ r: Int) -> V3 { points[c + r * (columns + 1)] }
        var front: [UInt32] = [], back: [UInt32] = []
        for r in 0...rows {
            for c in 0...columns {
                let u = Float(c) / Float(columns), v = Float(r) / Float(rows)
                let left = ring && c == 0 ? columns - 1 : max(0, c - 1), right = ring && c == columns ? 1 : min(columns, c + 1)
                let du = at(right, r) - at(left, r)
                let dv = at(c, min(rows, r + 1)) - at(c, max(0, r - 1))
                let n = unit(simd_cross(dv, du))
                let p = at(c, r)
                let s = paint(p, u, v), k = skin(p, u, v), w = sway(u, v)
                let around = (at(left, r) + at(right, r)) * 0.5
                let ao = max(0.45, min(1, 0.95 - simd_dot(around - p, n) * 22))
                front.append(add(p + n * thick * 0.5, n, s, k, ao, w))
                back.append(add(p - n * thick * 0.5, -n, s.toned(0.6), k, 0.55, w))
            }
        }
        for r in 0..<rows {
            for c in 0..<columns {
                let a = c + r * (columns + 1), b = a + 1, d = a + columns + 1, e = d + 1
                quad(front[a], front[d], front[e], front[b])
                quad(back[b], back[e], back[d], back[a])
            }
        }
        if lod == 2 { return }
        func rim(_ index: Int, _ inner: Int) -> (UInt32, UInt32) {
            let n = unit(points[index] - points[inner])
            return (twin(front[index], n), twin(back[index], n))
        }
        for (row, inner) in [(0, 1), (rows, rows - 1)] {
            var last: (UInt32, UInt32)?
            for c in 0...columns {
                let now = rim(c + row * (columns + 1), c + inner * (columns + 1))
                if let last { if row == 0 { quad(last.1, last.0, now.0, now.1) } else { quad(last.0, last.1, now.1, now.0) } }
                last = now
            }
        }
        if !ring {
            for (column, inner) in [(0, 1), (columns, columns - 1)] {
                var last: (UInt32, UInt32)?
                for r in 0...rows {
                    let now = rim(column + r * (columns + 1), inner + r * (columns + 1))
                    if let last { if column == 0 { quad(last.1, now.1, now.0, last.0) } else { quad(last.0, now.0, now.1, last.1) } }
                    last = now
                }
            }
        }
    }

    func tube(_ points: [V3], _ radius: (Float) -> Float, _ sides: Int, _ s: Stuff, flat: Float = 1, closed: Bool = false, sway: Float = 0, skin: (V3) -> Skin) {
        let sides = max(3, lod == 0 ? sides : (lod == 1 ? sides * 2 / 3 : 3))
        guard points.count > 1 else { return }
        var side = across(V3(0.31, 0.2, 0.93), unit(points[1] - points[0]))
        var last: [UInt32] = [], first: [UInt32] = []
        for (i, p) in points.enumerated() {
            let before = closed && i == 0 ? points[points.count - 2] : points[max(0, i - 1)]
            let after = closed && i == points.count - 1 ? points[1] : points[min(points.count - 1, i + 1)]
            let d = unit(after - before)
            side = across(side, d)
            let up = simd_cross(d, side)
            let r = radius(Float(i) / Float(points.count - 1))
            let k = skin(p)
            var ring: [UInt32] = []
            for j in 0..<sides {
                let a = Float(j) / Float(sides) * 2 * .pi
                let n = side * cosf(a) + up * sinf(a) / flat
                ring.append(add(p + (side * cosf(a) + up * sinf(a) * flat) * r, unit(n), s, k, 0.9, sway))
            }
            if i > 0 {
                for j in 0..<sides { quad(last[j], last[(j + 1) % sides], ring[(j + 1) % sides], ring[j]) }
            } else { first = ring }
            last = ring
        }
        if !closed && lod < 2 {
            let head = add(points[points.count - 1], unit(points[points.count - 1] - points[points.count - 2]), s, skin(points[points.count - 1]))
            let foot = add(points[0], unit(points[0] - points[1]), s, skin(points[0]))
            for j in 0..<sides {
                tri(last[j], last[(j + 1) % sides], head)
                tri(first[(j + 1) % sides], first[j], foot)
            }
        }
    }

    func turn(_ profile: [V2], at o: V3, _ m: M3, _ sides: Int, _ s: Stuff, _ skin: Skin, depth: Float = 1, ao: Float = 1, paint: ((Int, Int) -> Stuff)? = nil) {
        let sides = max(4, lod == 0 ? sides : (lod == 1 ? sides / 2 : sides / 3))
        for k in 0..<(profile.count - 1) {
            let a = profile[k], b = profile[k + 1], d = b - a
            guard simd_length(d) > 1e-6 else { continue }
            var low: [UInt32] = [], high: [UInt32] = []
            for j in 0...sides {
                let t = Float(j) / Float(sides) * 2 * .pi
                let x = cosf(t), z = sinf(t)
                let n = unit(m * V3(d.y * x, -d.x, d.y * z / depth))
                let tone = paint?(k, j) ?? s
                low.append(add(o + m * V3(a.x * x, a.y, a.x * z * depth), n, tone, skin, ao))
                high.append(add(o + m * V3(b.x * x, b.y, b.x * z * depth), n, tone, skin, ao))
            }
            for j in 0..<sides { quad(low[j], high[j], high[j + 1], low[j + 1]) }
        }
    }

    func block(_ c: V3, _ half: V3, _ m: M3, _ s: Stuff, _ skin: Skin, bevel: Float = 0.12) {
        let t = min(half.x, min(half.y, half.z)) * bevel * 2
        let h = half - t
        func p(_ x: Float, _ y: Float, _ z: Float, _ axis: Int) -> V3 {
            var q = V3(x * h.x, y * h.y, z * h.z)
            q[axis] += V3(x, y, z)[axis] * t
            return c + m * q
        }
        let edge = s.worn(max(s.wear, s.metal > 0.3 ? 0.9 : 0.45))
        if lod < 2 {
            for i in 0..<8 {
                let x: Float = i & 1 == 0 ? -1 : 1, y: Float = i & 2 == 0 ? -1 : 1, z: Float = i & 4 == 0 ? -1 : 1
                let q = [p(x, y, z, 0), p(x, y, z, 1), p(x, y, z, 2)]
                flat(x * y * z > 0 ? q : q.reversed(), edge, skin)
            }
        }
        for axis in 0..<3 {
            let u = (axis + 1) % 3, v = (axis + 2) % 3
            for side in [Float(-1), 1] {
                func at(_ a: Float, _ b: Float) -> V3 {
                    var q = V3.zero
                    q[axis] = side; q[u] = a; q[v] = b
                    return p(q.x, q.y, q.z, axis)
                }
                let q = [at(-side, -1), at(side, -1), at(side, 1), at(-side, 1)]
                flat(q, s, skin)
            }
            if lod == 2 { continue }
            for a in [Float(-1), 1] {
                for b in [Float(-1), 1] {
                    func at(_ w: Float, _ face: Int) -> V3 {
                        var q = V3.zero
                        q[axis] = w; q[u] = a; q[v] = b
                        return p(q.x, q.y, q.z, face)
                    }
                    let q = [at(-1, u), at(1, u), at(1, v), at(-1, v)]
                    flat(a * b > 0 ? q.reversed() : q, edge, skin)
                }
            }
        }
    }

    func blade(_ spine0: [V2], _ edge0: [V2], _ thick0: [Float], _ s: Stuff, _ skin: Skin, at o: V3 = .zero, _ m: M3 = matrix_identity_float3x3, ridge: Float = 0.32) {
        var spine = spine0, edge = edge0, thick = thick0
        if lod == 0 && spine0.count > 4 {
            let a = curve(zip(spine0, thick0).map { V3($0.x, $0.y, $1) }, 4), b = curve(edge0.map { V3($0.x, $0.y, 0) }, 4)
            spine = a.map { V2($0.x, $0.y) }
            thick = a.map { max(0.0003, $0.z) }
            edge = b.map { V2($0.x, $0.y) }
        }
        func lift(_ p: V2, _ z: Float) -> V3 { o + m * V3(p.x, p.y, z) }
        let bright = s.worn(1)
        for i in 0..<(spine.count - 1) {
            let r0 = spine[i] + (edge[i] - spine[i]) * ridge, r1 = spine[i + 1] + (edge[i + 1] - spine[i + 1]) * ridge
            let g0 = spine[i] + (edge[i] - spine[i]) * 0.82, g1 = spine[i + 1] + (edge[i + 1] - spine[i + 1]) * 0.82
            for side in [Float(-1), 1] {
                func face(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ s: Stuff) {
                    let n = simd_cross(b - a, c - a), want = m * V3(0, 0, side)
                    if simd_length_squared(n) < 1e-14 {
                        flat(simd_dot(simd_cross(c - a, d - a), want) > 0 ? [a, c, d] : [a, d, c], s, skin)
                    } else { flat(simd_dot(n, want) > 0 ? [a, b, c, d] : [a, d, c, b], s, skin) }
                }
                let t0 = thick[i] * side, t1 = thick[i + 1] * side
                face(lift(spine[i], t0 * 0.7), lift(r0, t0), lift(r1, t1), lift(spine[i + 1], t1 * 0.7), s)
                face(lift(r0, t0), lift(g0, t0 * 0.45), lift(g1, t1 * 0.45), lift(r1, t1), s)
                face(lift(g0, t0 * 0.45), lift(edge[i], 0), lift(edge[i + 1], 0), lift(g1, t1 * 0.45), bright)
            }
            let a = lift(spine[i], -thick[i] * 0.7), b = lift(spine[i], thick[i] * 0.7), c = lift(spine[i + 1], thick[i + 1] * 0.7), d = lift(spine[i + 1], -thick[i + 1] * 0.7)
            let out = m * V3(spine[i].x - edge[i].x, spine[i].y - edge[i].y, 0)
            flat(simd_dot(simd_cross(b - a, c - a), out) > 0 ? [a, b, c, d] : [a, d, c, b], bright, skin)
        }
    }

    func shingle(_ p: V3, _ n: V3, _ up: V3, _ w: Float, _ h: Float, _ s: Stuff, _ skin: Skin, point: Float, lift: Float, tilt: Float = 0.16) {
        let y = across(up, n), x = simd_cross(y, n)
        let m = unit(n + y * tilt)
        let base = p + n * lift
        let outline: [V2] = lod == 0
            ? [V2(-1, 1), V2(-1, -0.35), V2(-0.55, -0.35 - 0.65 * point - (1 - point) * 0.45), V2(0, -1), V2(0.55, -0.35 - 0.65 * point - (1 - point) * 0.45), V2(1, -0.35), V2(1, 1)]
            : [V2(-1, 1), V2(-1, -0.5), V2(0, -1), V2(1, -0.5), V2(1, 1)]
        func at(_ q: V2, _ f: Float, _ z: Float) -> V3 { base + x * (q.x * w * f) + y * (q.y * h * f) + m * (z - q.y * h * tilt) }
        let edge = s.worn(1)
        let rim = outline.map { q in add(at(q, 1, 0), unit(m + (x * q.x + y * q.y) * 0.9), edge, skin, 0.6) }
        let inner = outline.map { q in add(at(q, 0.78, lift * 0.8 + 0.0015), unit(m + (x * q.x + y * q.y) * 0.22), s, skin, 1) }
        let middle = add(at(.zero, 1, lift * 0.8 + 0.003), m, s, skin, 1)
        for i in 0..<outline.count {
            let j = (i + 1) % outline.count
            quad(rim[i], rim[j], inner[j], inner[i])
            tri(inner[i], inner[j], middle)
        }
    }

    func stud(_ p: V3, _ n: V3, _ r: Float, _ s: Stuff, _ skin: Skin) {
        if lod == 2 { return }
        let sides = lod == 0 ? 7 : 4
        let x = across(V3(0.3, 0.9, 0.1), n), y = simd_cross(n, x)
        let top = add(p + n * r * 0.6, n, s.worn(0.8), skin)
        var ring: [UInt32] = []
        for i in 0..<sides {
            let a = Float(i) / Float(sides) * 2 * .pi
            let d = x * cosf(a) + y * sinf(a)
            ring.append(add(p + d * r - n * r * 0.1, unit(d + n * 0.5), s, skin, 0.7))
        }
        for i in 0..<sides { tri(ring[i], ring[(i + 1) % sides], top) }
    }

    func link(_ c: V3, _ y: V3, _ x: V3, length: Float, width: Float, wire: Float, _ s: Stuff, _ skin: Skin) {
        let n = lod == 0 ? 10 : 6, sides = lod == 0 ? 5 : 3
        let z = simd_cross(x, y)
        var last: [UInt32] = []
        for i in 0...n {
            let a = Float(i) / Float(n) * 2 * .pi
            let q = V2(cosf(a), sinf(a))
            let o = c + x * (q.x * width) + y * (q.y * (length - width) * 0.75 + (q.y > 0 ? 1 : (q.y < 0 ? -1 : 0)) * (length - width) * 0.25 + q.y * width)
            let out = x * q.x + y * q.y
            var ring: [UInt32] = []
            for j in 0..<sides {
                let b = Float(j) / Float(sides) * 2 * .pi
                let m = out * cosf(b) + z * sinf(b)
                ring.append(add(o + m * wire, m, s, skin, 0.85))
            }
            if i > 0 { for j in 0..<sides { quad(last[j], ring[j], ring[(j + 1) % sides], last[(j + 1) % sides]) } }
            last = ring
        }
    }

    func strand(_ p: V3, _ d: V3, _ n: V3, _ length: Float, _ width: Float, _ droop: V3, _ s: Stuff, _ skin: Skin, both: Bool = true) {
        let side = across(simd_cross(d, n), d) * width
        let mid = p + d * length * 0.5 + droop * length * 0.12, tip = p + d * length + droop * length * 0.5
        let a = add(p - side, unit(n - side / width * 0.5), s.toned(0.6), skin, 0.6), b = add(p + side, unit(n + side / width * 0.5), s.toned(0.6), skin, 0.6)
        let c = add(mid - side * 0.8, unit(n - side / width * 0.5), s, skin), e = add(mid + side * 0.8, unit(n + side / width * 0.5), s, skin)
        let t = add(tip, n, s.toned(1.2), skin)
        quad(a, b, e, c); tri(c, e, t)
        if both { quad(c, e, b, a); tri(t, e, c) }
    }

    func geometry(_ material: SCNMaterial) -> SCNGeometry {
        let bytes = data.withUnsafeBufferPointer { Data(buffer: $0) }
        func source(_ semantic: SCNGeometrySource.Semantic, _ size: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: bytes, semantic: semantic, vectorCount: Int(count), usesFloatComponents: true, componentsPerVector: size, bytesPerComponent: 4, dataOffset: offset * 4, dataStride: Clay.stride * 4)
        }
        var sources = [source(.vertex, 3, 0), source(.normal, 3, 3), source(.color, 3, 6)]
        for i in 0..<7 { sources.append(source(.texcoord, 2, 9 + i * 2)) }
        let result = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        result.materials = [material]
        return result
    }
}

private func curve(_ keys: [V3], _ steps: Int, closed: Bool = false) -> [V3] {
    let n = keys.count
    let spans = closed ? n : n - 1
    return (0...(spans * steps)).map { i in
        let s = min(spans - 1, i / steps), t = Float(i - s * steps) / Float(steps)
        func key(_ k: Int) -> V3 { closed ? keys[(k + n) % n] : keys[min(n - 1, max(0, k))] }
        let a = key(s - 1), b = key(s), c = key(s + 1), d = key(s + 2)
        let u = (c - a) * 0.5, v = (d - b) * 0.5
        let t2 = t * t, t3 = t2 * t
        return b * (2 * t3 - 3 * t2 + 1) + u * (t3 - 2 * t2 + t) + c * (3 * t2 - 2 * t3) + v * (t3 - t2)
    }
}

private struct Rig {
    var wide: Float = 0.185
    static let armOut: Float = 0.669
    static let armDown: Float = 0.743
    static let upper: Float = 0.285
    static let lower: Float = 0.25
    static let hip = V3(0.092, 0.92, 0)
    static let knee = V3(0.1, 0.5, 0)
    static let ankle = V3(0.104, 0.085, 0.012)
    static let palm: Float = 0.088
    static let sink: Float = 0.034

    func arm(_ side: Float) -> V3 { V3(side * Rig.armOut, -Rig.armDown, 0) }
    func shoulder(_ side: Float) -> V3 { V3(side * wide, 1.42, 0.008) }
    func elbow(_ side: Float) -> V3 { shoulder(side) + arm(side) * Rig.upper }
    func wrist(_ side: Float) -> V3 { elbow(side) + arm(side) * Rig.lower }

    static func skirtAngle(_ i: Int) -> Float { [0.55, 1.57, 2.55, -2.55, -1.57, -0.55][i] }

    func rest() -> [V3] {
        var r = [V3](repeating: .zero, count: Bone.count)
        r[Bone.pelvis] = V3(0, 0.95, 0)
        r[Bone.spine] = V3(0, 1.04, 0.012)
        r[Bone.chest] = V3(0, 1.21, 0.012)
        r[Bone.neck] = V3(0, 1.455, 0.018)
        r[Bone.head] = V3(0, 1.56, 0.004)
        for (side, o, l) in [(Float(1), 5, 15), (Float(-1), 10, 19)] {
            r[o] = V3(side * 0.03, 1.4, 0)
            r[o + 1] = shoulder(side)
            r[o + 2] = elbow(side)
            r[o + 3] = elbow(side)
            r[o + 4] = wrist(side)
            r[l] = Rig.hip * V3(side, 1, 1)
            r[l + 1] = Rig.knee * V3(side, 1, 1)
            r[l + 2] = Rig.ankle * V3(side, 1, 1)
            r[l + 3] = V3(side * 0.106, 0.03, -0.105)
        }
        r[Bone.fingers] = wrist(-1) + arm(-1) * 0.082 + V3(Rig.armDown, -Rig.armOut, 0) * 0.002
        for i in 0..<6 {
            let a = Rig.skirtAngle(i)
            r[Bone.skirt + i] = V3(sinf(a) * 0.12, 0.985, -cosf(a) * 0.1)
        }
        return r
    }

    func limbs() -> [(Int, V3, V3, Float)] {
        var list: [(Int, V3, V3, Float)] = [
            (Bone.pelvis, V3(0, 0.9, 0), V3(0, 0.99, 0), 0.155),
            (Bone.spine, V3(0, 1.06, 0), V3(0, 1.17, 0), 0.145),
            (Bone.chest, V3(0, 1.24, 0), V3(0, 1.41, 0), 0.16),
            (Bone.neck, V3(0, 1.48, 0.015), V3(0, 1.52, 0.01), 0.06),
            (Bone.head, V3(0, 1.6, 0), V3(0, 1.72, 0), 0.1),
        ]
        for (side, o, l) in [(Float(1), 5, 15), (Float(-1), 10, 19)] {
            let s = shoulder(side), e = elbow(side), w = wrist(side), d = arm(side)
            let h = Rig.hip * V3(side, 1, 1), k = Rig.knee * V3(side, 1, 1), a = Rig.ankle * V3(side, 1, 1)
            list.append((o, V3(side * 0.07, 1.42, 0), s - V3(side * 0.05, 0, 0), 0.07))
            list.append((o + 1, s + d * 0.03, e - d * 0.03, 0.055))
            list.append((o + 2, e + d * 0.025, e + d * 0.09, 0.05))
            list.append((o + 3, e + d * 0.17, w - d * 0.02, 0.045))
            list.append((o + 4, w + d * 0.02, w + d * 0.1, 0.045))
            list.append((l, h - V3(0, 0.06, 0), k + V3(0, 0.04, 0), 0.08))
            list.append((l + 1, k - V3(0, 0.04, 0), a + V3(0, 0.05, 0), 0.055))
            list.append((l + 2, a - V3(0, 0.03, -0.02), V3(side * 0.105, 0.035, -0.07), 0.045))
            list.append((l + 3, V3(side * 0.106, 0.03, -0.125), V3(side * 0.106, 0.03, -0.16), 0.04))
        }
        return list
    }
}

private struct Face {
    var width: Float = 1
    var size: Float = 1
    var jaw: Float = 1
    var chin: Float = 1
    var nose: Float = 1
    var bridge: Float = 0
    var wing: Float = 1
    var lips: Float = 1
    var brow: Float = 1
    var cheek: Float = 1
    var age: Float = 0
    var gaunt: Float = 0
    var open: Float = 1
    var tilt: Float = 0.08
    var neck: Float = 1
    var skew: Float = 0.001
    var skin = V3(0.5, 0.3, 0.2)
    var lip = V3(0.35, 0.12, 0.1)
    var flush: Float = 0.3
    var iris = V3(0.1, 0.12, 0.1)
    var browHair = 0x2B2018
    var browThick: Float = 1
    var ear: Float = 0
    var tusk: Float = 0
    var hook: Float = 0
    var lump: Float = 0
}

private enum Mat {
    static let skin = 0, hair = 1, cloth = 2, sleeve = 3, legs = 4, boot = 5, fore = 6, glove = 7, wrap = 8, sole = 9, trim = 10, armor = 11
}

private final class Smith {
    let id: Int
    let lod: Int
    let clay: Clay
    let fine: Clay
    var rig = Rig()
    var dice: Dice
    var body = Form()
    var bones: [(Int, V3, V3, Float)] = []
    var kit = [Stuff](repeating: .cloth(0x555555), count: 12)
    var face = Face()
    var cropped = false
    var hairline: Float = 0.06
    var mane: Float = 0.005
    let eye: V3

    init(_ id: Int, _ lod: Int) {
        self.id = id
        self.lod = lod
        eye = id == 12 ? V3(0, 1.625, -0.062) : V3(0, 1.655, -0.012)
        clay = Clay(lod)
        fine = Clay(lod)
        dice = Dice(state: UInt64(id * 7919 + 17))
    }

    func h(_ x: Float, _ y: Float, _ z: Float) -> V3 {
        eye + V3(x * face.width, y, -z) * face.size
    }

    func bind(_ p: V3) -> Skin {
        var w0: Float = 0, w1: Float = 0, w2: Float = 0
        var i0 = 0, i1 = 0, i2 = 0
        for (bone, a, b, r) in bones {
            let d = b - a
            let t = min(1, max(0, simd_dot(p - a, d) / simd_length_squared(d)))
            let q = simd_length_squared(p - a - d * t) / (r * r) + 0.02
            let w = 1 / (q * q * q)
            if w > w0 { w2 = w1; i2 = i1; w1 = w0; i1 = i0; w0 = w; i0 = bone }
            else if w > w1 { w2 = w1; i2 = i1; w1 = w; i1 = bone }
            else if w > w2 { w2 = w; i2 = bone }
        }
        let sum = w0 + w1 + w2
        return Skin(i0, i1, i2, w0 / sum, w1 / sum)
    }

    func drape(_ p: V3, _ v: Float) -> Skin {
        let a = atan2f(p.x, -p.z)
        let angles: [(Float, Int)] = [(-2.55, 3), (-1.57, 4), (-0.55, 5), (0.55, 0), (1.57, 1), (2.55, 2), (3.73, 3)]
        let b = a < -2.55 ? a + 2 * Float.pi : a
        var i = 0
        while i < 5 && b > angles[i + 1].0 { i += 1 }
        let t = step(0, 1, (b - angles[i].0) / (angles[i + 1].0 - angles[i].0))
        let hold = 1 - step(0, 0.22, v)
        return Skin(Bone.pelvis, Bone.skirt + angles[i].1, Bone.skirt + angles[i + 1].1, hold, (1 - hold) * (1 - t))
    }

    func figure(bulk: Float, belly: Float = 1, pad: Float = 0, limb: Float = 1, gather: Float = 1) {
        bones = rig.limbs()
        let f = body, b = bulk
        f.egg(V3(0, 1.29, 0.004), V3(0.152 * b, 0.175, 0.108 * b) + pad, 0.02, Mat.cloth)
        f.cone(V3(-rig.wide + 0.045, 1.405, 0.008), V3(rig.wide - 0.045, 1.405, 0.008), 0.058 * b + pad, 0.058 * b + pad, 0.07, Mat.cloth)
        f.cone(V3(0, 1.4, 0.012), V3(0, 1.485, 0.016), 0.09, 0.062, 0.05, Mat.cloth)
        f.egg(V3(0, 1.1, 0.0), V3(0.143 * b * belly, 0.18, 0.108 * b * belly) + pad, 0.07, Mat.cloth)
        f.egg(V3(0, 0.945, 0.006), V3(0.15 * b, 0.115, 0.112 * b) + pad, 0.05, Mat.cloth)
        for side in [Float(1), -1] {
            let s = rig.shoulder(side), e = rig.elbow(side), w = rig.wrist(side), d = rig.arm(side)
            let hip = Rig.hip * V3(side, 1, 1), k = Rig.knee * V3(side, 1, 1), a = Rig.ankle * V3(side, 1, 1)
            f.egg(V3(side * 0.07, 1.33, -0.07 * b), V3(0.075, 0.062, 0.045) * b + pad, 0.04, Mat.cloth)
            f.egg(V3(side * 0.072, 0.9, 0.055), V3(0.082, 0.085, 0.07) * b + pad * 0.5, 0.05, Mat.cloth)
            f.cone(s + V3(-side * 0.01, -0.006, 0), s + d * 0.1, 0.056 * b * limb + pad, 0.052 * b * limb + pad, 0.045, Mat.sleeve)
            f.cone(s + d * 0.05, e, 0.05 * b * limb + pad, 0.044 * b * limb + pad * 1.2, 0.03, Mat.sleeve)
            f.cone(e, w - d * 0.012, 0.046 * b * limb + pad * 0.8, 0.0285 * limb + pad * 0.8, 0.025, Mat.fore, flat: 0.92, side: V3(0, 0, 1))
            f.egg(e + d * 0.07 + V3(0, 0, 0.004), V3(0.04, 0.075, 0.039) * b * limb + pad * 0.5, 0.025, Mat.fore, turn: M3(columns: (simd_cross(d, V3(0, 0, 1)), d, V3(0, 0, 1))))
            f.cone(hip, k, 0.088 * b * limb + pad * 0.4, 0.056 * limb + pad * 0.4, 0.045, Mat.legs)
            f.cone(k, a + V3(0, 0.02, 0), 0.056 * limb, 0.041 * limb, 0.03, Mat.legs)
            f.egg(k + V3(0, -0.12, 0.026), V3(0.05, 0.12, 0.05) * limb, 0.03, Mat.legs)
            f.cone(V3(side * 0.103, 0.37, 0.012), V3(side * 0.104, 0.11, 0.014), 0.06 * limb, 0.047, 0.008, Mat.boot)
            f.cone(V3(side * 0.103, 0.375, 0.012), V3(side * 0.103, 0.345, 0.012), 0.064 * limb, 0.063 * limb, 0.004, Mat.trim)
            f.cone(V3(side * 0.104, 0.1, 0.02), V3(side * 0.105, 0.05, -0.1), 0.044, 0.032, 0.035, Mat.boot)
            f.cone(V3(side * 0.104, 0.052, 0.035), V3(side * 0.108, 0.043, -0.145), 0.037, 0.034, 0.025, Mat.boot, flat: 0.82)
            f.egg(V3(side * 0.106, 0.012, -0.05), V3(0.0335, 0.013, 0.119), 0.004, Mat.sole)
            f.egg(V3(side * 0.104, 0.012, 0.045), V3(0.033, 0.018, 0.038), 0.004, Mat.sole)
        }
        let r = rig, seed = V3(Float(id) * 3.1, 7, 2)
        @inline(__always) func ridge(_ q: V3) -> Float {
            let n = abs(noise(q + seed) * 2 - 1)
            return 0.62 - min(1, n * 2.6)
        }
        f.bump = { p in
            if p.y < 0.4 || p.y > 1.5 { return (noise(p * V3(26, 34, 26)) - 0.5) * 0.004 }
            var amount: Float = 0.0016
            var q = p * V3(17, 26, 17) + V3(p.y * 14, p.x * 10, 0)
            let side: Float = p.x < 0 ? -1 : 1
            if p.y > 0.8 {
                let e = p - r.elbow(side), a = r.arm(side)
                let l = simd_length_squared(e), t = simd_dot(e, a)
                if abs(p.x) > 0.23 {
                    q = V3(t * 46 + p.z * 16 * side, (e.x * side * Rig.armDown + e.y * Rig.armOut) * 22, p.z * 20)
                    amount = 0.0024 + 0.0056 * expf(-l * 90)
                } else {
                    let u = p - r.shoulder(side) - V3(-side * 0.03, -0.09, 0), w = p.y - 1.05
                    amount += 0.0045 * expf(-simd_length_squared(u) * 110) + 0.005 * expf(-w * w * 160)
                }
            } else {
                let k = p.y - 0.5
                q = p * V3(20, 36, 20) + V3(0, p.z * 18, 0)
                amount += 0.0052 * expf(-k * k * 110)
            }
            return ridge(q) * amount * gather
        }
    }

    func castBody(extra: Float = 0, paint: @escaping (V3, V3, Int, Stuff) -> Stuff = { _, _, _, s in s }) {
        let cell: Float = [id > 7 && id < 12 ? 0.0175 : 0.0125, 0.024, 0.05][lod]
        let kit = kit
        clay.cast(body, V3(-0.62, -0.02, -0.26), V3(0.62, 1.56, 0.24), cell, shade: 0.04, skin: { self.bind($0) }) { p, n, m, ao in
            var s = paint(p, n, m, kit[m])
            let g = noise(p * 9) * 0.5 + noise(p * 27) * 0.5
            s.tint *= 0.78 + 0.44 * g
            if m != Mat.skin {
                s.mud = max(s.mud, step(0.62, 0.08, p.y + (g - 0.5) * 0.3))
                s.wear = max(s.wear, step(0.86, 1, ao) * step(0.5, 0.8, g) * 0.35)
            }
            return s
        }
    }

    func castHead(back: Float = 0.0068, extraFront: Float = 0, paint: @escaping (V3, V3, V3, Int, Stuff) -> Stuff = { _, _, _, _, s in s }, hair: ((V3, V3) -> Void)? = nil, build: (Form) -> Void = { _ in }, bump: ((V3) -> Float)? = nil) {
        let f = Form(), c = face, s = face.size, S = Mat.skin
        f.slack = 0.006
        func e(_ x: Float, _ y: Float, _ z: Float, _ rx: Float, _ ry: Float, _ rz: Float, _ k: Float, cut: Bool = false, turn: M3 = matrix_identity_float3x3) {
            f.egg(h(x, y, z), V3(rx * c.width, ry, rz) * s, k, S, cut: cut, turn: turn)
        }
        func l(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, _ k: Float, cut: Bool = false) {
            f.cone(h(a.x, a.y, a.z), h(b.x, b.y, b.z), ra * s, rb * s, k, S, cut: cut)
        }
        e(0, 0.036, -0.018, 0.0755, 0.080, 0.094, 0.01)
        e(0, 0.04, 0.03, 0.062, 0.052, 0.05, 0.03)
        e(0, -0.036, 0.026, 0.0545, 0.066, 0.05, 0.03)
        l(V3(0, -0.06, -0.03), V3(0, -0.215, -0.036), 0.05 * c.neck, 0.057 * c.neck, 0.03)
        e(0, -0.066, 0.056, 0.031, 0.03, 0.0275, 0.024)
        for m in [Float(1), -1] {
            l(V3(m * 0.055, -0.056, -0.006), V3(m * 0.016 * c.chin, -0.104, 0.062), 0.0145 * c.jaw, 0.0135, 0.028)
            l(V3(m * 0.062, -0.012, -0.004), V3(m * 0.055, -0.056, -0.004), 0.012 * c.jaw, 0.0145 * c.jaw, 0.024)
            l(V3(m * 0.036, -0.026, 0.0645), V3(m * 0.0655, -0.012, 0.014), 0.0155 * c.cheek, 0.0105, 0.022)
            e(m * 0.031, -0.047, 0.055, 0.021, 0.024, 0.0185, 0.022)
            l(V3(m * 0.012, 0.0195, 0.0755 + (c.brow - 1) * 0.006), V3(m * 0.05, 0.0175, 0.0525 + (c.brow - 1) * 0.004), 0.0085 * c.brow, 0.007 * c.brow, 0.016)
            l(V3(m * 0.05, -0.04, -0.022), V3(m * 0.012, -0.2, 0.012), 0.013, 0.01, 0.022)
        }
        e(0, -0.105, 0.064, 0.0165 * c.chin, 0.0145, 0.0145, 0.018)
        for m in [Float(1), -1] {
            e(m * 0.0325, -0.001, 0.0855, 0.0185, 0.0125, 0.0165, 0.016, cut: true)
            if c.gaunt > 0 { e(m * 0.0585, -0.05, 0.062, 0.012, 0.024, 0.011 * c.gaunt, 0.03, cut: true) }
            e(m * 0.0765, 0.022, 0.05, 0.01, 0.024, 0.02, 0.03, cut: true)
        }
        let out = (c.nose - 1) * 0.021
        l(V3(0, 0.012, 0.0745), V3(0, -0.018, 0.086 + c.bridge + out * 0.5), 0.0068, 0.0078, 0.014)
        l(V3(0, -0.018, 0.086 + c.bridge + out * 0.5), V3(0, -0.037, 0.0975 + out), 0.0078, 0.0092 * (0.5 + 0.5 * c.wing) + max(0, out) * 0.1, 0.012)
        if c.hook > 0 { l(V3(0, -0.03, 0.093 + out), V3(0, -0.0425 - 0.0085 * c.hook, 0.0945 + out * 0.95), 0.0088, 0.007, 0.012) }
        for m in [Float(1), -1] {
            e(m * 0.0118 * c.wing, -0.041, 0.0855 + out * 0.5, 0.0072, 0.0076, 0.0105 + max(0, out) * 0.45, 0.009)
            l(V3(m * 0.0055, -0.016, 0.0775 + out * 0.3), V3(m * 0.0125 * c.wing, -0.039, 0.0785 + out * 0.3), 0.0072, 0.0082, 0.014)
            e(m * 0.027, -0.034, 0.059, 0.018, 0.0205, 0.0165, 0.032)
        }
        l(V3(0, -0.041, 0.0955 + out * 0.9), V3(0, -0.0485, 0.0845), 0.0048, 0.0042, 0.006)
        for m in [Float(1), -1] {
            e(m * 0.0068 * c.wing, -0.0478, 0.0908 + out * 0.6, 0.0042, 0.0036, 0.0058, 0.003, cut: true)
        }
        l(V3(0, -0.053, 0.0865), V3(0, -0.0615, 0.0875), 0.0016, 0.0022, 0.004, cut: true)
        for m in [Float(1), -1] {
            l(V3(m * 0.0035, -0.0655, 0.0842), V3(m * 0.0225, -0.0705, 0.0725), 0.0046 * c.lips, 0.0022, 0.0055)
            l(V3(0, -0.0772, 0.083), V3(m * 0.0205, -0.0732, 0.0725), 0.0056 * c.lips, 0.0024, 0.0055)
        }
        for m in [Float(1), -1] {
            l(V3(0, -0.0711, 0.0912), V3(m * 0.0255, -0.0722, 0.0755), 0.0013, 0.0015, 0.0028, cut: true)
        }
        l(V3(-0.013, -0.0895, 0.0835), V3(0.013, -0.0895, 0.0835), 0.0036, 0.0036, 0.008, cut: true)
        let ball: Float = 0.0123
        for m in [Float(1), -1] {
            let y = m * c.skew
            e(m * 0.0318, y, 0.0592, (ball + 0.0021) / c.width, ball + 0.0021, ball + 0.0021, 0.0055)
            f.almond(h(m * 0.0318, y, 0.0592), side: m, half: 0.0142 * s, up: 0.0056 * c.open * s, low: 0.0044 * c.open * s, tilt: c.tilt)
            if c.ear > 0 {
                let t = V3(0.079 + 0.022 * c.ear, 0.02 + 0.03 * min(1.2, c.ear), -0.03 - 0.012 * c.ear)
                l(V3(m * 0.081, 0.008, -0.013), V3(m * t.x, t.y, t.z), 0.0085, 0.0022, 0.012)
                l(V3(m * 0.081, -0.012, -0.016), V3(m * t.x, t.y, t.z), 0.0065, 0.002, 0.012)
                l(V3(m * 0.0885, 0.005, -0.009), V3(m * (t.x + 0.002), t.y - 0.006, t.z + 0.008), 0.0042, 0.001, 0.005, cut: true)
            }
            if c.tusk > 0 {
                let bend = V3(m * 0.0208, -0.079 + 0.011 * c.tusk, 0.0872)
                l(V3(m * 0.0185, -0.079, 0.077), bend, 0.0035, 0.0028, 0.0008); f.blobs[f.blobs.count - 1].stuff = Int32(Mat.trim)
                l(bend, V3(m * 0.0212, -0.079 + 0.023 * c.tusk, 0.0885), 0.0028, 0.0007, 0.0006); f.blobs[f.blobs.count - 1].stuff = Int32(Mat.trim)
            }
            let ear = spin(m * -0.32, V3(0, 1, 0)) * spin(0.18, V3(1, 0, 0))
            e(m * 0.0775, -0.008, -0.014, 0.0055, 0.0285, 0.0165, 0.006, turn: ear)
            let rim: [V3] = [V3(0.074, 0.003, 0.0035), V3(0.0815, 0.0185, -0.004), V3(0.0865, 0.021, -0.017), V3(0.0885, 0.0095, -0.0275), V3(0.086, -0.0095, -0.0275), V3(0.0795, -0.0275, -0.0165), V3(0.076, -0.0365, -0.008)]
            for i in 0..<(rim.count - 1) { l(rim[i] * V3(m, 1, 1), rim[i + 1] * V3(m, 1, 1), 0.0034, i == 5 ? 0.0055 : 0.0034, 0.003) }
            e(m * 0.087, -0.007, -0.011, 0.0085, 0.0115, 0.0072, 0.004, cut: true)
            e(m * 0.0745, -0.0085, 0.0015, 0.0045, 0.0058, 0.0036, 0.004)
        }
        let age = c.age, wing = c.wing
        var folds: [(V2, V2, Float, Float)] = [
            (V2(0.0195, 0.0098), V2(0.0455, 0.0092), 0.0019, 0.0009),
            (V2(0.0148 * wing, -0.0345), V2(0.0172 * wing, -0.046), 0.0024, 0.0011),
            (V2(0.0268, -0.0715), V2(0.0285, -0.074), 0.0036, 0.0011),
            (V2(0.0195, -0.037), V2(0.0335, -0.069), 0.0046, 0.0004 + 0.0011 * age),
        ]
        if age > 0.05 {
            folds.append((V2(0.02, -0.0175), V2(0.042, -0.0175), 0.0032, 0.0007 * age))
            folds.append((V2(0.021, -0.0115), V2(0.041, -0.0115), 0.0045, -0.0009 * age))
            folds.append((V2(0.0295, -0.079), V2(0.0315, -0.097), 0.0042, 0.0008 * age))
            folds.append((V2(0.0505, 0.002), V2(0.0605, 0.009), 0.002, 0.0004 * age))
            folds.append((V2(0.0505, -0.002), V2(0.061, -0.005), 0.002, 0.0004 * age))
            folds.append((V2(0.007, 0.012), V2(0.0078, 0.025), 0.0022, 0.0006 * age))
            for i in 0..<3 { let y = 0.038 + Float(i) * 0.0115; folds.append((V2(0, y + 0.0015), V2(0.036, y - 0.0015), 0.0028, 0.00055 * age)) }
        }
        let origin = eye, size = V2(c.width, 1) * s
        @inline(__always) func crease(_ p: V3) -> (Float, Float) {
            let q = V2(abs(p.x - origin.x), p.y - origin.y) / size
            guard origin.z - p.z > 0.028, q.y > -0.102, q.y < 0.072, q.x < 0.07 else { return (0, 0) }
            var depth: Float = 0, dark: Float = 0
            let drift = (noise(p * 55) - 0.5) * 0.0035
            for (i, f) in folds.enumerated() {
                let d = f.1 - f.0, g = V2(q.x, q.y + (i > 3 ? drift : drift * 0.3)) - f.0
                let t = min(1, max(0, simd_dot(g, d) / simd_length_squared(d)))
                let w = simd_length_squared(g - d * t) / (f.2 * f.2)
                if w > 7 { continue }
                let v = expf(-w) * f.3 * min(1, 0.35 + 2.6 * min(t, 1 - t) + (i < 4 ? 0.4 : 0))
                depth += v
                dark = max(dark, v)
            }
            return (depth, dark)
        }
        build(f)
        let extra = bump
        f.bump = { p in
            let a = noise(p * 240) - 0.5, b = noise(p * 75) - 0.5
            return a * 0.00025 + b * 0.0006 * (0.4 + c.age) + (extra?(p) ?? 0) - crease(p).0 + self.tress(p) * self.mane + c.lump * (max(0, noise(p * 62 + 4) - 0.55) * 0.011 + (noise(p * 26) - 0.5) * 0.004)
        }
        let kit = kit
        let tone: (V3, V3, Int, Float) -> Stuff = { p, n, m, ao in
            let q = V3((p.x - self.eye.x) / c.width, p.y - self.eye.y, -(p.z - self.eye.z)) / s
            let thatch = m == Mat.skin && self.cropped ? step(-0.004, 0.007, self.scalp(q) + (noise(p * 260) - 0.5) * 0.009) : 0
            let m = thatch > 0.6 ? Mat.hair : m
            var r = kit[m]
            if m == Mat.trim { return Stuff(tint: mix(hex(0x8E8468), hex(0x5A4B36), step(-0.066, -0.08, q.y)), rough: 0.42) }
            if m == Mat.hair { r.rough = 0.95; r.tint *= 0.7 + 0.5 * noise(p * V3(330, 90, 200)); if thatch > 0 { r.tint = mix(c.skin * 0.7, r.tint, step(0.3, 0.95, thatch)) } }
            if m == Mat.skin {
                r = .skin(c.skin)
                r.tint *= 1 - min(self.id == 12 ? 0.85 : 0.5, max(0, crease(p).1) * (self.id == 12 ? 800 : 300))
                let x = abs(q.x)
                let red = V3(1.06, 0.7, 0.62) * c.skin
                let cheek = expf(-(powf((x - 0.038) / 0.017, 2) + powf((q.y + 0.03) / 0.016, 2)))
                let nose = expf(-(x * x / 0.00016 + powf((q.y + 0.038) / 0.013, 2))) * step(0.07, 0.085, q.z)
                let ear = step(0.073, 0.08, x) * step(0.03, 0, q.z)
                r.tint = mix(r.tint, red, min(0.85, (cheek * 0.7 + nose * 0.65 + ear * 0.6) * c.flush))
                let socket = expf(-(powf((x - 0.031) / 0.019, 2) + powf((q.y + 0.002) / 0.0135, 2)))
                r.tint = mix(r.tint, c.skin * V3(0.62, 0.5, 0.5), socket * (0.35 + 0.25 * c.age))
                let mid = -0.0712 - x * 0.03
                let half = 0.0275 * step(0.0275, 0.0, x) + 0.0001
                let up = min(1, max(0, 1 - (q.y - mid) / (0.0088 * c.lips) - x * 12)), low = min(1, max(0, 1 - (mid - q.y) / (0.0108 * c.lips) - x * 10))
                let lip = step(0, 0.3, q.y > mid ? up : low) * (x < 0.0265 ? 1 : 0) * step(0.055, 0.066, q.z) * (half > 0 ? 1 : 0)
                r.tint = mix(r.tint, c.lip, lip * 0.8)
                r.rough = mix(r.rough, 0.48, lip * 0.7)
                let nostril = step(0.0135 * c.wing, 0.009 * c.wing, x) * step(-0.0435, -0.0465, q.y) * step(-0.0535, -0.0505, q.y) * step(0.074, 0.08, q.z)
                r.tint *= 1 - 0.6 * nostril
                r.rough = mix(r.rough, 1, nostril)
                if abs(q.y - mid) < 0.0016 && x < 0.025 && q.z > 0.06 { r.tint *= 0.35 }
                let brow = step(0.0065, 0.002, abs(q.y - 0.0205 + powf(max(0, x - 0.036), 2) * 22 - x * 0.06)) * step(0.008, 0.013, x) * step(0.054, 0.044, x) * step(0.03, 0.05, q.z)
                r.tint = mix(r.tint, hex(c.browHair), brow * 0.55 * min(1, c.browThick))
                r.rough -= 0.08 * expf(-(x * x) / 0.0006) * step(-0.05, 0.05, q.y)
                let mottled = noise(p * 130) - 0.5, broad = noise(p * 38 + 7) - 0.5
                r.tint *= 1 + mottled * 0.14 + broad * 0.12
                r.tint.x *= 1 + broad * 0.12 * c.flush
                r.tint *= mix(V3(0.78, 0.55, 0.5), V3(1, 1, 1), step(0.3, 0.95, ao)).x * 0.5 + 0.5
            }
            if thatch > 0, m == Mat.skin { r.tint = mix(r.tint, kit[Mat.hair].tint, thatch * 0.75) }
            if m == Mat.hair || thatch > 0.2 { hair?(p, n) }
            return paint(p, q, n, m, r)
        }
        let low = V3(-0.125 - 0.05 * c.ear, 1.44, -0.16), high = V3(0.125 + 0.05 * c.ear, 1.85, 0.16)
        let rigid = Skin(Bone.head)
        let hold: (V3) -> Skin = { p in p.y > 1.6 || p.z < -0.05 ? rigid : self.bind(p) }
        if lod == 0 {
            let front = (h(-0.102 - 0.035 * c.ear, -0.132, 0.135), h(0.102 + 0.035 * c.ear, 0.135, -0.034))
            clay.cast(f, low, high, back, hole: front, shade: 0.014, skin: hold, paint: tone)
            clay.cast(f, front.0, front.1, id > 7 && id < 12 ? 0.0055 : 0.0029, shade: 0.014, skin: hold, paint: tone)
        } else {
            clay.cast(f, low, high, lod == 1 ? 0.0115 : 0.028, skin: hold, paint: tone)
        }
        guard lod < 2 else { return }
        for m in [Float(1), -1] { eyeball(m, ball) }
        brows()
    }

    func eyeball(_ m: Float, _ r: Float) {
        let s = face.size
        let o = h(m * 0.0318, m * face.skew, 0.0592)
        let gaze = basis(unit(V3(-m * 0.02, -0.03, -1)), V3(1, 0, 0))
        let rings: [Float] = lod == 0 ? [0, 0.13, 0.2, 0.22, 0.34, 0.45, 0.5, 0.56, 0.8, 1.2, 1.6] : [0, 0.2, 0.22, 0.48, 0.56, 1.0, 1.6]
        let sides = lod == 0 ? 30 : 12
        var last: [UInt32] = []
        for a in rings {
            var ring: [UInt32] = []
            for j in 0...sides {
                let t = Float(j) / Float(sides) * 2 * .pi
                let n = gaze * V3(cosf(a), sinf(a) * cosf(t), sinf(a) * sinf(t))
                let streak = 0.72 + 0.5 * hash(Int32(j), Int32(a * 9), 5)
                var c = (id == 12 ? V3(0.105, 0.078, 0.05) : V3(0.4, 0.355, 0.33)) * mix(1, 0.55, step(0.6, 1.05, a))
                if a < 0.21 { c = V3(0.004, 0.004, 0.005) } else if a < 0.47 { c = mix(V3(repeating: simd_dot(face.iris, V3(0.33, 0.34, 0.33))), face.iris, 0.6) * streak * mix(0.4, 0.8, step(0.45, 0.25, a)) } else if a < 0.53 { c = face.iris * 0.12 } else { c = mix(c, id == 12 ? V3(0.15, 0.05, 0.04) : V3(0.5, 0.25, 0.2), step(0.7, 1.2, a) * 0.5) }
                let p = o + n * r * s
                let lid = step(0.0062 * face.open, -0.001, (p.y - o.y) / s)
                c *= 0.22 + 0.78 * lid
                var stuff = Stuff(tint: c, rough: id == 12 ? 0.15 : 0.11)
                stuff.wear = 0
                ring.append(clay.add(p, n, stuff, Skin(Bone.head), 0.35 + 0.65 * lid))
            }
            if !last.isEmpty { for j in 0..<sides { clay.quad(last[j], ring[j], ring[j + 1], last[j + 1]) } }
            last = ring
        }
        if let first = clay.faces.last { _ = first }
        let lash = Stuff(tint: hex(face.browHair) * 0.35, rough: 0.7)
        func lid(_ t: Float, _ up: Bool) -> V3 {
            let u = (t * 2 - 1) * 0.0137
            let e = 1 - (u / 0.0142) * (u / 0.0142)
            let y = u * face.tilt + (up ? 0.0056 : -0.0044) * face.open * e
            let q = r + 0.0021
            let z = max(0, q * q - u * u - y * y).squareRoot()
            return o + V3(m * u, y, -z - 0.0002) * s
        }
        clay.tube((0...10).map { lid(Float($0) / 10, true) }, { 0.00095 * (0.5 + sinf($0 * .pi)) }, 4, lash) { _ in Skin(Bone.head) }
        guard lod == 0 else { return }
        clay.tube((0...8).map { lid(Float($0) / 8, false) }, { _ in id == 12 ? 0.0013 : 0.0005 }, id == 12 ? 6 : 3, id == 12 ? Stuff(tint: V3(0.13, 0.042, 0.032), rough: 0.25) : .skin(face.skin * V3(0.5, 0.28, 0.26))) { _ in Skin(Bone.head) }
        for i in 1..<20 {
            let t = Float(i) / 20, p = lid(t, true)
            let d = unit(V3(m * (t - 0.42) * 1.1, 0.42, -1))
            fine.strand(p, d, V3(0, 0.5, -0.8), 0.0052 + 0.002 * t, 0.00028, V3(0, 0.6, 0), lash, Skin(Bone.head))
        }
    }

    func brows() {
        guard lod == 0 else { return }
        let hair = Stuff.hair(face.browHair)
        let count = Int(70 * face.browThick)
        for m in [Float(1), -1] {
            for i in 0..<count {
                let t = (Float(i) + dice.roll(0, 1)) / Float(count)
                let x = 0.0125 + t * 0.038
                let y = 0.0195 + x * 0.06 - powf(max(0, x - 0.036), 2) * 22 + dice.roll(-0.003, 0.003) * (1 - t * 0.6)
                let z: Float = 0.0845 - t * t * 0.0215
                let out = unit(V3(m * (0.12 + t * 0.6), 0.1, -1))
                let start = h(m * x, y + m * face.skew, z)
                let d = unit(V3(m * (0.45 + t), 0.75 - t * 0.95 + dice.roll(-0.2, 0.2), -0.1))
                fine.strand(start, d, out, 0.0075, 0.00036, .zero, hair.toned(dice.roll(0.7, 1.4)), Skin(Bone.head))
            }
        }
    }

    func hand(_ side: Float, grip: Float = 0.015, stuff: Stuff, fat: Float = 1, nails: Bool = true, curl: Float = 1, paint: ((V3, V3, Stuff) -> Stuff)? = nil) {
        let f = Form(), w = rig.wrist(side), d = rig.arm(side)
        let n = V3(-side * Rig.armDown, -Rig.armOut, 0), t = V3(0, 0, -1)
        func at(_ a: Float, _ b: Float, _ c: Float) -> V3 { w + d * a + n * b + t * c }
        let core = V2(Rig.palm, Rig.sink)
        f.cone(at(-0.03, 0, 0), at(0.02, 0.002, 0), 0.027 * fat, 0.026 * fat, 0.01, 0, flat: 0.78, side: t)
        let lanes: [Float] = [0.0305, 0.0105, -0.0095, -0.0285]
        let long: [Float] = [0.97, 1.04, 1.0, 0.88]
        for i in 0..<4 {
            let c = lanes[i]
            let q: Float = i == 3 ? 0.93 : 1
            f.cone(at(0.012, 0.002, c * 0.62), at(0.078 * (0.95 + long[i] * 0.05), -0.001 + abs(c) * 0.06, c), 0.0135 * fat, 0.0105 * fat * q, 0.014, 0)
        }
        f.egg(at(0.045, 0.012, 0.024), V3(0.019, 0.03, 0.015) * fat, 0.012, 0, turn: M3(columns: (t, d, n)))
        f.egg(at(0.045, 0.011, -0.022), V3(0.014, 0.032, 0.013) * fat, 0.012, 0, turn: M3(columns: (t, d, n)))
        let rr = grip + 0.0095
        for i in 0..<4 {
            let c = lanes[i], q: Float = (i == 3 ? 0.88 : 1) * fat
            func bend(_ a: Float, _ r: Float) -> V3 {
                let phi = -0.3 + (a + 0.3) * curl
                let open = (1 - curl) * 0.03
                return at(core.x + sinf(phi) * r + open * (a + 0.3) * 0.4, core.y - cosf(phi) * r, c + (a > 1 ? -c * 0.08 : 0))
            }
            let k = bend(-0.3, 0.033)
            let p1 = bend(1.25 * long[i], rr + 0.005), p2 = bend(2.7 * long[i], rr + 0.0012), p3 = bend(3.85 * long[i], rr)
            f.cone(k, p1, 0.0102 * q, 0.0089 * q, 0.004, 0)
            f.egg(k + n * -0.002, V3(repeating: 0.0106 * q), 0.005, 0)
            f.cone(p1, p2, 0.0092 * q, 0.0081 * q, 0.0025, 0)
            f.cone(p2, p3, 0.0082 * q, 0.007 * q, 0.0025, 0)
            if nails {
                let out = unit((p3 + p2 * 0.2) / 1.2 - at(core.x, core.y, c))
                f.egg(p3 + out * 0.0048, V3(0.0052, 0.0068, 0.003) * q, 0.0006, 1, turn: M3(columns: (t, unit(simd_cross(out, t)), out)))
            }
        }
        let loose = curl < 0.9
        let t0 = at(0.02, 0.012, 0.026), t1 = at(0.052, loose ? 0.024 : 0.03, 0.043), t2 = loose ? at(0.083, 0.031, 0.043) : at(0.079, core.y + rr + 0.006, 0.04), t3 = loose ? at(0.108, 0.034, 0.036) : at(0.104, core.y + rr + 0.003, 0.026)
        f.cone(t0, t1, 0.0145 * fat, 0.0118 * fat, 0.012, 0)
        f.cone(t1, t2, 0.0112 * fat, 0.0098 * fat, 0.004, 0)
        f.cone(t2, t3, 0.0102 * fat, 0.0078 * fat, 0.002, 0)
        if nails {
            let out = unit(n + d * 0.25)
            f.egg(t3 + out * 0.0058, V3(0.0062, 0.0085, 0.003) * fat, 0.0006, 1, turn: basis(unit(t3 - t2), out).columns.2 == .zero ? matrix_identity_float3x3 : M3(columns: (unit(simd_cross(unit(t3 - t2), out)), unit(t3 - t2), across(out, unit(t3 - t2)))))
        }
        f.bump = { p in
            let q = simd_dot(p - w, d), s = simd_dot(p - w, t), b = simd_dot(p - w, n)
            var v = (noise(p * 190) - 0.5) * 0.0005
            if b < 0.004 && q > 0.01 && q < 0.08 {
                for c in lanes { v += 0.0011 * expf(-powf((s - c * (0.5 + q * 6)) / 0.0028, 2)) }
            }
            if q > 0.07 { v -= 0.0005 * step(0.6, 1, sinf(q * 900 + b * 500)) }
            return v
        }
        let nail = Stuff(tint: mix(stuff.tint, V3(0.45, 0.33, 0.27), 0.5), rough: 0.3)
        let span: Float = curl < 0.5 ? 0.21 : 0.135
        let lo = simd_min(at(-0.03, 0, 0), at(span, 0.075, 0)) - V3(0.045, 0.045, 0.075), hi = simd_max(at(-0.03, 0, 0), at(span, 0.075, 0)) + V3(0.045, 0.045, 0.075)
        let bone = side > 0 ? Bone.handR : Bone.handL
        let cell: Float = [id > 7 && id < 12 ? 0.0062 : 0.0044, 0.0105, 0.03][lod]
        clay.cast(f, lo, hi, cell, shade: 0.012, skin: { p in
            let q = simd_dot(p - w, d)
            let k = step(-0.025, 0.012, q)
            if side < 0 && (id < 8 || id == 12) && q > 0.066 && simd_dot(p - w, n) < 0.09 {
                let g = simd_dot(p - w, t), thumb = simd_dot(p - w, n) > 0.022 && g > 0.029 && q < 0.112
                if !thumb { let f = step(0.066, 0.092, q); return Skin(Bone.fingers, bone, bone, f, 1 - f) }
            }
            return Skin(bone, bone - 1, bone - 1, k, 1 - k)
        }) { p, normal, m, ao in
            if m == 1 && nails { return nail }
            var s = stuff
            s.tint *= 0.86 + 0.28 * noise(p * 90)
            if s.kind == .zero {
                let q = simd_dot(p - w, d)
                let red = expf(-powf((q - 0.084) / 0.012, 2)) * 0.3 + step(0.09, 0.13, q) * 0.25
                s.tint = mix(s.tint, s.tint * V3(1.1, 0.68, 0.6), red + (1 - ao) * 0.4)
            }
            return paint?(p, normal, s) ?? s
        }
    }

    func belt(_ y: Float, _ height: Float, _ s: Stuff, buckle: Stuff, tilt: Float = 0, grow: Float = 0.004, thick: Float = 0.007) {
        let n = lod == 0 ? 36 : (lod == 1 ? 18 : 9)
        var hits: [(V3, V3)] = []
        for i in 0..<n {
            let a = Float(i) / Float(n) * 2 * .pi
            let d = V3(sinf(a), 0, -cosf(a))
            hits.append(body.land(V3(0, y + tilt * sinf(a), 0), d, from: 0.3))
        }
        clay.sheet(n, lod == 0 ? 3 : 1, thick: thick, ring: true, skin: { p, _, _ in self.bind(p) }, paint: { p, _, v in s.toned(0.8 + 0.4 * noise(p * 40)).worn(abs(v - 0.5) > 0.4 ? 0.7 : 0.1) }) { u, v in
            let h = hits[Int(u * Float(n) + 0.5) % n]
            return h.0 + V3(h.1.x, 0, h.1.z) * (grow + thick * 0.5) + V3(0, (0.5 - v) * height, 0)
        }
        guard lod < 2 else { return }
        let front = hits[0].0 + V3(0, 0, -grow - thick - 0.003)
        let k = Skin(Bone.pelvis, Bone.spine, Bone.spine, 0.5, 0.5)
        let w = height * 0.62
        let loop = [V3(-w, -w, 0), V3(w, -w, 0), V3(w, w, 0), V3(-w, w, 0)].map { front + $0 }
        clay.tube(curve(loop, 4, closed: true), { _ in 0.0042 }, 6, buckle, closed: true) { _ in k }
        clay.tube([front + V3(-w, 0, -0.002), front + V3(w * 1.05, 0, -0.004)], { _ in 0.0028 }, 5, buckle) { _ in k }
    }

    func skirt(top: Float, bottom: Float, flare: V2, open: Float = 0, turns: Float = 9, fold: Float = 0.016, thick: Float = 0.007, grow: Float = 0.008, ragged: Float = 0, back: Float = 0, stuff: Stuff, paint: ((V3, Float, Float, Stuff) -> Stuff)? = nil) {
        let columns = [72, 34, 14][lod], rows = [22, 10, 4][lod]
        let count = columns + 1
        var ring: [V3] = []
        for i in 0..<count {
            let u = Float(i) / Float(columns)
            let a = -Float.pi + open + (2 * Float.pi - 2 * open) * u
            let b = a + .pi
            let d = V3(sinf(b), 0, -cosf(b))
            ring.append(body.land(V3(0, top, 0), d, from: 0.3).0 + d * grow)
        }
        let seed = Float(id) * 1.7
        clay.sheet(columns, rows, thick: thick, ring: open == 0, skin: { p, _, v in self.drape(p, v * (top - bottom) / 0.5) }, sway: { _, v in v * v * min(1, (top - bottom) / 0.6) }, paint: { p, u, v in
            var s = stuff
            s.tint *= 0.8 + 0.42 * noise(p * 11)
            s.mud = step(0.5, 0.12, p.y + (noise(p * 14) - 0.5) * 0.25)
            if v > 0.955 { s = s.toned(0.62); s.wear = 0.5 }
            return paint?(p, u, v, s) ?? s
        }) { u, v in
            let i = u * Float(columns), k = min(columns, Int(i + 0.5))
            let a = ring[k]
            let b = -Float.pi + open + (2 * Float.pi - 2 * open) * u + .pi
            let out = V3(sinf(b), 0, -cosf(b))
            let wave = sinf(b * turns + seed + 0.9 * sinf(b * 3 + seed)) * fold * powf(v, 0.8) + sinf(b * turns * 0.43 + 2 + v * 2.2) * fold * 0.7 * v
            let rear = 0.5 - 0.5 * cosf(b)
            let r = mix(flare.x, flare.y, abs(sinf(b))) * powf(v, 0.86) + wave + back * rear * v
            let low = bottom + ragged * (noise(V3(b * 6, 3, seed)) - 0.5) - 0.03 * rear
            return V3(a.x, mix(top, low, v), a.z) + out * r
        }
    }

    func plate(_ cols: Int, _ rows: Int, thick: Float, _ s: Stuff, _ skin: @escaping (V3) -> Skin, shape: (Float, Float) -> V3) {
        let c = lod == 0 ? cols : max(2, cols / 2), r = lod == 0 ? rows : max(1, rows / 2)
        clay.sheet(c, r, thick: thick, skin: { p, _, _ in skin(p) }, paint: { p, u, v in
            let rim = max(abs(u - 0.5), abs(v - 0.5)) * 2
            return s.toned(0.75 + 0.5 * noise(p * 17)).worn(rim > 0.93 ? 1 : 0.15 * noise(p * 50))
        }, shape: shape)
    }

    func dome(_ side: Float, _ r: V3, drop: Float, _ s: Stuff, layers: Int = 3, lift: Float = 0.0) {
        let o = rig.shoulder(side), d = rig.arm(side)
        let out = unit(V3(side * 0.82, 0.57, 0))
        let m = basis(out, V3(0, 0, 1))
        for i in 0..<layers {
            let t = Float(i)
            let c = o + d * (t * drop) + out * (0.014 + lift)
            plate(12, 5, thick: 0.006, s.toned(1 - t * 0.08), { p in Skin(side > 0 ? Bone.upperR : Bone.upperL, side > 0 ? Bone.clavR : Bone.clavL, Bone.chest, i == 0 ? 0.45 : 0.85, i == 0 ? 0.45 : 0.15) }) { u, v in
                let a = (u - 0.5) * 3.3, b = 0.12 + v * (i == 0 ? 1.45 : 0.85) + (i == 0 ? 0 : 0.62)
                let q = V3(cosf(b), sinf(b) * sinf(a), sinf(b) * cosf(a) * side)
                let local = m * V3(q.x * r.x, q.y * r.z, q.z * r.y)
                return c + V3(local.x, local.y, local.z)
            }
        }
    }

    func locks(_ seeds: [(V3, V3)], _ count: Int, length: Float, width: Float, _ s: Stuff, droop: V3 = V3(0, -0.6, 0), lay: Float = 0.75, trim: (V3) -> Float = { _ in 1 }, flow: (V3) -> V3) {
        guard lod == 0, !seeds.isEmpty else { return }
        for i in 0..<count {
            let q = seeds[(i * 7919 + Int(dice.roll(0, 97))) % seeds.count]
            let jitter = V3(dice.roll(-1, 1), dice.roll(-1, 1), dice.roll(-1, 1))
            let f = across(flow(q.0) + jitter * 0.3, q.1)
            let d = unit(f * lay + q.1 * (1 - lay) + jitter * 0.08)
            fine.strand(q.0 + jitter * 0.0022 - q.1 * 0.001, d, q.1, length * trim(q.0) * dice.roll(0.55, 1.2), width * dice.roll(0.65, 1.2), droop, s.toned(dice.roll(0.5, 1.15)), Skin(Bone.head), both: false)
        }
    }

    func pouch(_ p: V3, _ n: V3, _ half: V3, _ s: Stuff, metal: Stuff, skin: Skin, flap: Bool = true) {
        let up = V3(0, 1, 0), z = across(n, up), m = M3(columns: (simd_cross(up, z), up, z))
        let c = p + z * half.z
        let columns = lod == 0 ? 12 : 6
        if lod < 2 {
            clay.sheet(columns, lod == 0 ? 7 : 3, thick: 0.004, ring: true, skin: { _, _, _ in skin }, paint: { p, _, v in s.toned(0.75 + 0.5 * noise(p * 34)) }) { u, v in
                let a = -u * 2 * Float.pi
                let q = V2(cosf(a), sinf(a)), e: Float = 0.45
                let x = (q.x < 0 ? -1 : 1) * powf(abs(q.x), e), y = (q.y < 0 ? -1 : 1) * powf(abs(q.y), e)
                let r = v > 0.8 ? max(0.01, 1 - powf((v - 0.8) / 0.2, 2)) : 0.88 + 0.12 * sinf(v * 3.2)
                return c + m * V3(x * half.x * r, half.y * (1 - 2 * v), y * half.z * r)
            }
        } else { clay.block(c, half, m, s, skin) }
        guard flap else { return }
        plate(6, 6, thick: 0.004, s.toned(0.8), { _ in skin }) { u, v in
            let x = (u - 0.5) * 2 * half.x * 1.06
            let y: Float = v < 0.35 ? half.y * 1.04 : half.y * (1.04 - (v - 0.35) * 1.7)
            let z = v < 0.35 ? mix(-half.z, half.z * 1.14, v / 0.35) : half.z * 1.16
            return c + m * V3(x, y, z)
        }
        clay.stud(c + m * V3(0, half.y * 0.1, half.z * 1.2), z, 0.007, metal, skin)
    }

    func rope(_ points: [V3], _ radius: Float, _ s: Stuff, strands: Int = 3, pitch: Float = 0.03, closed: Bool = false, skin: @escaping (V3) -> Skin) {
        if lod > 0 {
            clay.tube(points, { _ in radius * 1.5 }, 6, s, closed: closed, skin: skin)
            return
        }
        for k in 0..<strands {
            var run: Float = 0
            var path: [V3] = []
            for i in 0..<points.count {
                let d = unit(points[min(points.count - 1, i + 1)] - points[max(0, i - 1)])
                let x = across(V3(0.2, 0.3, 0.9), d), y = simd_cross(d, x)
                if i > 0 { run += simd_distance(points[i], points[i - 1]) }
                let a = run / pitch * 2 * Float.pi / 2 + Float(k) / Float(strands) * 2 * .pi
                path.append(points[i] + (x * cosf(a) + y * sinf(a)) * radius * 0.62)
            }
            clay.tube(path, { _ in radius * 0.72 }, 5, s.toned(k == 0 ? 0.85 : 1.1), skin: skin)
        }
    }
}

private extension Smith {
    func capelet(_ side: [V2], _ front: [V2], open: Float, stuff: Stuff, thick: Float = 0.006, fold: Float = 0.008, turns: Float = 11) {
        let columns = [56, 26, 12][lod], rows = [14, 6, 3][lod]
        func along(_ k: [V2], _ v: Float) -> V2 {
            let x = v * Float(k.count - 1), i = min(k.count - 2, Int(x))
            let t = x - Float(i)
            let a = k[max(0, i - 1)], b = k[i], c = k[i + 1], d = k[min(k.count - 1, i + 2)]
            let m = (c - a) * 0.5, n = (d - b) * 0.5
            let t2 = t * t, t3 = t2 * t
            return b * (2 * t3 - 3 * t2 + 1) + m * (t3 - 2 * t2 + t) + c * (3 * t2 - 2 * t3) + n * (t3 - t2)
        }
        clay.sheet(columns, rows, thick: thick, ring: open == 0, skin: { p, _, _ in self.bind(p) }, sway: { _, v in v * v * 0.12 }, paint: { p, _, v in
            var s = stuff.toned(0.8 + 0.4 * noise(p * 13))
            if v > 0.94 { s = s.toned(0.65); s.wear = 0.5 }
            return s
        }) { u, v in
            let b = open + (2 * Float.pi - 2 * open) * u
            let w = powf(abs(sinf(b)), 1.6)
            var q = along(front, v) + (along(side, v) - along(front, v)) * w
            q.y -= 0.03 * step(0.12, 0.24, q.x) * step(1.2, 1.4, q.y)
            if q.x > 0.2 { q.x = 0.2 + (q.x - 0.2) * 0.8 }
            let wave = sinf(b * turns + 0.8 * sinf(b * 4)) * fold * v * v
            return V3(sinf(b) * (q.x + wave), q.y - (cosf(b) < 0 ? 0.03 * v * -cosf(b) : 0), -cosf(b) * (q.x + wave) + 0.012)
        }
    }

    func collar(_ low: Float, _ high: Float, _ r0: Float, _ r1: Float, open: Float, stuff: Stuff, thick: Float = 0.007) {
        clay.sheet([32, 16, 8][lod], [6, 3, 1][lod], thick: thick, ring: open == 0, skin: { p, _, _ in self.bind(p) }, paint: { p, _, v in stuff.toned(0.8 + 0.4 * noise(p * 24)).worn(v < 0.1 ? 0.7 : 0) }) { u, v in
            let b = open + (2 * Float.pi - 2 * open) * u
            let r = mix(r1, r0, v) + 0.004 * sinf(b * 5 + 1)
            let edge = open > 0 ? powf(abs(cosf(b)), 4) * (cosf(b) > 0 ? 0.016 : 0) * (1 - v) : 0
            return V3(sinf(b) * r * 1.02, mix(high, low, v) - edge, -cosf(b) * r + 0.012)
        }
    }

    func sash(_ sign: Float, _ width: Float, _ s: Stuff, grow: Float = 0.004, lean: Float = 0.62, center: V3 = V3(0, 1.2, 0), thick: Float = 0.005) {
        let n = lod == 0 ? 44 : (lod == 1 ? 20 : 10)
        let up = V3(sign * sinf(lean), cosf(lean), 0), axis = V3(cosf(lean), -sign * sinf(lean), 0)
        let hits = (0..<n).map { i -> V3 in
            let a = Float(i) / Float(n) * 2 * .pi
            let hit = body.land(center, V3(0, 0, -1) * cosf(a) + up * sinf(a), from: 0.5)
            return hit.0 + hit.1 * grow
        }
        clay.sheet(n, 1, thick: thick, ring: true, skin: { p, _, _ in self.bind(p) }, paint: { p, _, _ in s.toned(0.75 + 0.5 * noise(p * 40)).worn(0.4) }) { u, v in
            hits[Int(u * Float(n) + 0.5) % n] + axis * (v - 0.5) * width * (sign > 0 ? -1 : -1)
        }
    }

    func patch(_ p: V3, _ n: V3, _ half: V2, _ angle: Float, _ s: Stuff, stitch: Stuff) {
        guard lod < 2 else { return }
        let x0 = across(V3(1, 0.1, 0), n), y0 = simd_cross(n, x0)
        let x = x0 * cosf(angle) + y0 * sinf(angle), y = y0 * cosf(angle) - x0 * sinf(angle)
        func at(_ a: Float, _ b: Float, _ lift: Float) -> V3 {
            var q = p + x * a * half.x + y * b * half.y + n * 0.03
            for _ in 0..<5 { q -= n * body.value(q) * 0.9 }
            return q + n * lift
        }
        clay.sheet(lod == 0 ? 7 : 3, lod == 0 ? 7 : 3, thick: 0.003, skin: { p, _, _ in self.bind(p) }, paint: { p, _, _ in s.toned(0.75 + 0.5 * noise(p * 30)) }) { u, v in at(u * 2 - 1, 1 - v * 2, 0.0035) }
        guard lod == 0 else { return }
        for i in 0..<20 {
            let t = (Float(i % 5) + 0.5) / 5 * 2 - 1
            let q: V2 = [V2(t, 0.94), V2(t, -0.94), V2(0.94, t), V2(-0.94, t)][i / 5]
            let out: V2 = i < 10 ? V2(0.03, 0.13) : V2(0.13, 0.03)
            clay.tube([at(q.x - out.x, q.y - out.y, 0.006), at(q.x, q.y, 0.008), at(q.x + out.x, q.y + out.y, 0.004)], { _ in 0.0011 }, 3, stitch) { self.bind($0) }
        }
    }

    func grip(_ low: Float, _ high: Float, _ r: Float, _ s: Stuff) {
        let turns = Int((high - low) / 0.012)
        guard lod == 0, turns > 1 else {
            clay.tube([V3(0, low, 0), V3(0, high, 0)], { _ in r * 1.12 }, 8, s) { _ in Skin(Bone.weapon) }
            return
        }
        let path = (0...(turns * 7)).map { i -> V3 in
            let a = Float(i) / 7 * 2 * .pi
            return V3(cosf(a) * r, mix(low, high, Float(i) / Float(turns * 7)), sinf(a) * r)
        }
        clay.tube(path, { _ in 0.0058 }, 5, s, flat: 0.45) { _ in Skin(Bone.weapon) }
    }

    func chain(_ count: Int, _ s: Stuff, hot: Bool = false, width: Float, wire: Float, length: Float) {
        for i in 0..<count {
            var tone = s
            if hot { tone.glow = powf(Float(i) / Float(count), 3) * 0.5; tone.tint = mix(s.tint, V3(0.9, 0.22, 0.03), tone.glow) }
            let k = Skin(Bone.chain + i)
            if lod == 2 {
                clay.tube([V3.zero, V3(0, length, 0)], { _ in width * 0.8 }, 3, tone) { _ in k }
                continue
            }
            for j in 0..<2 {
                let y = length * (Float(j) * 0.5 + 0.25)
                clay.link(V3(0, y, 0), V3(0, 1, 0), j == 0 ? V3(1, 0, 0) : V3(0, 0, 1), length: length * 0.32 + wire, width: width, wire: wire, tone, k)
            }
        }
    }

    func forge() {
        switch id {
        case 0: orrel()
        case 1: vey()
        case 2: thule()
        case 3: carrow()
        case 4: venn()
        case 5: rusk()
        case 6: coil()
        case 7: ashe()
        case 12: general()
        default: aide(attacker: id > 9, horn: id % 2 == 1)
        }
    }

    func aide(attacker: Bool, horn: Bool) {
        rig.wide = horn ? 0.176 : (attacker ? 0.208 : 0.184)
        let coat = Stuff.cloth(attacker ? 0x5C3D30 : 0x3D5257), dark = Stuff.hide(attacker ? 0x33241A : 0x3C2E22), iron = Stuff.ore(attacker ? 0x5A5653 : 0x747B7D, 0.44), brass = Stuff.ore(0x75613F, 0.45)
        kit[Mat.cloth] = coat; kit[Mat.sleeve] = coat.toned(0.85); kit[Mat.fore] = dark; kit[Mat.legs] = .cloth(attacker ? 0x38322C : 0x30363A)
        kit[Mat.boot] = .hide(0x30241A); kit[Mat.trim] = .hide(0x4A3828); kit[Mat.sole] = .hide(0x14100D)
        figure(bulk: horn ? 0.95 : (attacker ? 1.18 : 1.02), pad: 0.012, gather: 1.2)
        castBody { p, _, m, s in m == Mat.cloth && abs(sinf(atan2f(p.x, -p.z) * 14)) < 0.16 ? s.toned(0.55) : s }
        skirt(top: 0.985, bottom: horn ? 0.6 : 0.54, flare: V2(0.075, 0.075), open: 0.12, turns: 7, fold: 0.013, stuff: coat.toned(0.92))
        belt(1.0, 0.042, dark, buckle: brass)
        sash(horn ? 1 : -1, 0.036, dark, grow: 0.006)
        collar(1.45, 1.52, 0.086, 0.08, open: 0.2, stuff: iron.toned(0.7), thick: 0.012)
        cuffs(dark.toned(0.8), 0.044, length: 0.07)
        pouch(V3(horn ? -0.19 : 0.17, 0.89, 0.03), V3(horn ? -1 : 1, 0, 0.1), V3(0.06, 0.055, 0.026), dark.toned(1.5), metal: brass, skin: Skin(Bone.pelvis, horn ? Bone.skirt + 4 : Bone.skirt + 1, Bone.pelvis, 0.7, 0.3))
        let flesh = hex(attacker ? (horn ? 0xA87A60 : 0x6A6457) : (horn ? 0x9A6A4E : 0xBC8A70))
        let orc = attacker && !horn
        face = Face(width: horn ? 0.97 : 1.02, jaw: horn ? 0.95 : 1.12, chin: horn ? 0.92 : 1.1, nose: horn ? 0.95 : 1.12, bridge: attacker ? 0.002 : 0, wing: 1.05, lips: 1, brow: horn ? 0.85 : 1.1, cheek: 1, age: horn ? 0.15 : 0.5, gaunt: horn ? 0.3 : 0, open: 0.86, tilt: 0.05, neck: horn ? 0.92 : 1.05, skin: flesh, lip: flesh * V3(0.8, 0.5, 0.48), flush: 0.5, iris: hex(attacker ? 0x5A4428 : 0x60747A), browHair: attacker ? 0x201612 : 0x4B3626, browThick: 1)
        if orc { face.brow = 1.6; face.jaw = 1.45; face.wing = 1.5; face.nose = 0.86; face.bridge = -0.004; face.tusk = 0.9; face.ear = 0.5; face.lips = 1.2; face.neck = 1.3; face.lump = 0.3; face.flush = 0.1; face.open = 0.74 }
        kit[Mat.hair] = Stuff.hair(face.browHair).toned(1.1)
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let jaw = step(-0.045, -0.07, q.y) * step(-0.02, 0.02, q.z) * (horn ? 0.3 : 0.6)
            return s.tinted(s.tint * V3(0.5, 0.5, 0.54), jaw * (0.4 + 0.6 * noise(p * 460)))
        }, build: { f in self.crop(f, 0.004, 0.05) })
        let o = h(0, 0.03, -0.016), rise: Float = attacker ? 0.108 : 0.094
        clay.sheet([32, 16, 8][lod], [10, 5, 3][lod], thick: 0.005, ring: true, skin: { _, _, _ in Skin(Bone.head) }, paint: { p, u, v in
            let seam = abs(sinf(u * .pi * (attacker ? 6 : 4))) < 0.12
            return (attacker ? dark.toned(1.5) : iron).toned((0.75 + 0.5 * noise(p * 26)) * (seam ? 0.6 : 1)).worn(v > 0.9 ? 0.9 : 0.15)
        }) { u, v in
            let a = u * 2 * Float.pi, e = (1 - v) * 1.571
            let brim: Float = attacker ? 0 : 0.036 * step(0.82, 1, v)
            let r = powf(max(0, cosf(e)), 0.8)
            return o + V3(sinf(a) * (0.087 * r + brim), 0.012 + sinf(e) * rise - brim * 0.45, -cosf(a) * (0.108 * r + brim))
        }
        if attacker && lod < 2 {
            for m in [Float(1), -1] { plate(5, 7, thick: 0.005, dark.toned(1.4), { _ in Skin(Bone.head) }) { u, v in self.h(m * (0.086 - 0.006 * v), 0.045 - v * 0.09, (0.026 - u * 0.055) * (1 - v * 0.45)) } }
            for i in 0..<14 { let a = Float(i) / 14 * 2 * Float.pi; clay.stud(o + V3(sinf(a) * 0.09, 0.02, -cosf(a) * 0.111), V3(sinf(a), 0, -cosf(a)), 0.0055, iron, Skin(Bone.head)) }
        }
        hand(1, grip: 0.0165, stuff: .skin(flesh * 0.95))
        hand(-1, grip: 0.018, stuff: .skin(flesh * 0.95), curl: 0.46)
        let k = Skin(Bone.weapon)
        if horn {
            let path = curve([V3(0.045, -0.215, 0), V3(0.008, -0.12, 0), V3(-0.002, 0, 0), V3(0.018, 0.12, 0), V3(0.075, 0.24, 0), V3(0.16, 0.33, 0)], lod == 0 ? 6 : 2)
            clay.tube(path, { 0.0075 + 0.036 * powf($0, 1.7) }, 14, Stuff(tint: hex(attacker ? 0x6B563C : 0xA08A66), rough: 0.36, kind: V3(0, 0.4, 0), soak: 0.4)) { _ in k }
            for t in [0.02, 0.3, 0.66, 0.97] as [Float] {
                let i = min(path.count - 2, Int(t * Float(path.count - 1))), d = unit(path[i + 1] - path[i])
                clay.tube([path[i] - d * 0.007, path[i] + d * 0.007], { _ in 0.0095 + 0.036 * powf(t, 1.7) }, 14, brass) { _ in k }
            }
        } else {
            clay.tube((0...12).map { V3(0, mix(-1.06, 1.74, Float($0) / 12), 0) }, { 0.0175 - 0.003 * $0 }, 10, .wood(0x5E4934)) { _ in k }
            grip(-0.08, 0.1, 0.0155, dark)
            clay.tube([V3(-0.29, 1.665, -0.02), V3(0, 1.67, -0.02), V3(0.29, 1.665, -0.02)], { _ in 0.0105 }, 8, .wood(0x5E4934)) { _ in k }
            clay.blade([V2(-0.02, 1.74), V2(-0.03, 1.8), V2(0, 1.93)], [V2(0.02, 1.74), V2(0.03, 1.8), V2(0.0004, 1.9302)], [0.008, 0.007, 0.0005], iron, k, ridge: 0.5)
            clay.turn([V2(0.015, 1.68), V2(0.022, 1.69), V2(0.022, 1.74), V2(0.014, 1.76)], at: .zero, matrix_identity_float3x3, 12, brass, k)
        }
    }

    func crop(_ f: Form, _ grow: Float, _ line: Float) {
        cropped = true
        hairline = line + 0.009
        mane = grow
        f.slack = max(f.slack, grow + 0.001)
        f.egg(h(0, -0.022, -0.075), V3(0.055 * face.width, 0.05, 0.034) * face.size, 0.018, Mat.skin)
    }

    func scalp(_ q: V3) -> Float {
        let x = abs(q.x)
        if x > 0.088 || (x > 0.0775 && q.y < 0.026 && q.y > -0.045 && q.z > -0.045 && q.z < 0.008) || q.y < -0.09 { return -1 }
        let recede = (x - 0.043) / 0.013, peak = x / 0.013
        let front = q.y - hairline - 0.011 * expf(-recede * recede) + 0.0035 * expf(-peak * peak)
        let side = 0.013 + max(0, q.y) * 0.6 - q.z
        let low = mix(mix(-0.02, 0.022, step(0.004, -0.005, q.z)), -0.074, step(-0.031, -0.045, q.z))
        return max(front, min(side, q.y - low))
    }

    func tress(_ p: V3) -> Float {
        guard cropped else { return 0 }
        let d = (p - eye) / face.size
        return step(-0.003, 0.013, scalp(V3(d.x / face.width, d.y, -d.z)))
    }

    func cuffs(_ s: Stuff, _ r: Float, length: Float = 0.055, flare: Float = 0.006) {
        for side in [Float(1), -1] {
            let w = rig.wrist(side), d = rig.arm(side)
            let m = M3(columns: (V3(0, 0, 1), d, simd_cross(V3(0, 0, 1), d)))
            let bone = side > 0 ? Bone.twistR : Bone.twistL
            clay.sheet([20, 10, 6][lod], [4, 2, 1][lod], thick: 0.006, ring: true, skin: { _, _, _ in Skin(bone) }, paint: { p, _, v in s.toned(0.8 + 0.4 * noise(p * 40)).worn(v > 0.9 ? 0.6 : 0) }) { u, v in
                let a = -u * 2 * Float.pi * side
                let q = r + 0.003 + flare * v + 0.0018 * sinf(a * 4)
                return w + m * V3(cosf(a) * q * 0.97, -length * (1 - v) - 0.004, sinf(a) * q)
            }
        }
    }

    func door(_ bronze: Stuff, _ iron: Stuff, _ strap: Stuff) {
        let k = Skin(Bone.off), half = V2(0.33, 0.6), mid = V3(0, 0.02, -0.075)
        func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { mid + V3(x * half.x, y * half.y, -z - 0.055 * (1 - x * x)) }
        let oak = Stuff.wood(0x5C4530)
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 - 1 + 0.008, b = Float(i + 1) / 6 * 2 - 1 - 0.008
            let tone = oak.toned(dice.roll(0.7, 1.15)), dip = dice.roll(-0.01, 0.01)
            clay.sheet(lod == 0 ? 3 : 1, lod == 0 ? 14 : 2, thick: 0.02, skin: { _, _, _ in k }, paint: { p, u, _ in
                let grain = noise(p * V3(130, 9, 20)) * 0.6 + noise(p * V3(40, 4, 9)) * 0.4
                var s = tone.toned(0.55 + 0.9 * grain).worn(u < 0.1 || u > 0.9 ? 0.4 : 0)
                s.mud = step(-0.3, -0.62, p.y + grain * 0.2)
                return s
            }) { u, v in at(mix(a, b, u), 1 - 2 * v + dip, 0) }
        }
        for y in [Float(0.82), 0.27, -0.28, -0.82] {
            clay.sheet(lod == 0 ? 14 : 5, 1, thick: 0.007, skin: { _, _, _ in k }, paint: { p, _, _ in iron.toned(0.7 + 0.6 * noise(p * 26)).worn(0.6) }) { u, v in at(u * 2 - 1, y + (0.5 - v) * 0.1, 0.0145) }
            if lod < 2 { for i in 0..<9 { let x = (Float(i) + 0.5) / 9 * 2 - 1; clay.stud(at(x, y, 0.018), unit(V3(x * 0.3, 0, -1)), 0.0125, bronze, k) } }
        }
        for m in [Float(1), -1] {
            clay.tube((0...6).map { at(m, Float($0) / 3 - 1, 0) }, { _ in 0.0165 }, 7, iron, flat: 1) { _ in k }
            clay.tube((0...6).map { at(Float($0) / 3 - 1, m, 0) }, { _ in 0.0165 }, 7, iron) { _ in k }
            if lod < 2 { for i in 0..<7 { clay.stud(at(m, (Float(i) + 0.5) / 7 * 2 - 1, 0.017), V3(0, 0, -1), 0.011, bronze, k) } }
        }
        let face = M3(columns: (V3(1, 0, 0), V3(0, 0, -1), V3(0, 1, 0)))
        clay.turn([V2(0.135, 0), V2(0.138, 0.012), V2(0.122, 0.018), V2(0.115, 0.012), V2(0.085, 0.022), V2(0.075, 0.045), V2(0.04, 0.066), V2(0.018, 0.07), V2(0, 0.071)], at: at(0, 0, 0.012), face, 30, bronze, k) { i, _ in bronze.toned(i == 3 ? 0.6 : 1).worn(i == 1 || i == 5 ? 0.9 : 0.15) }
        if lod < 2 { for i in 0..<12 { let a = Float(i) / 12 * 2 * Float.pi; clay.stud(at(0, 0, 0.03) + V3(cosf(a) * 0.129, sinf(a) * 0.129, 0), V3(0, 0, -1), 0.007, iron, k) } }
        clay.tube([V3(0, -0.11, -0.07), V3(0, -0.075, 0), V3(0, 0.075, 0), V3(0, 0.11, -0.07)], { _ in 0.0165 }, 8, strap) { _ in k }
    }

    func hipChain(_ iron: Stuff, _ dark: Stuff) {
        let coil = V3(-0.222, 0.885, -0.015), out = unit(V3(-1, 0.15, -0.12))
        let cx = across(V3(0, 0, 1), out), cy = simd_cross(out, cx)
        let hold = Skin(Bone.pelvis, Bone.skirt + 4, Bone.thighL, 0.55, 0.35)
        if lod == 2 {
            clay.tube((0...8).map { i in let a = Float(i) / 8 * 2 * Float.pi; return coil + (cx * cosf(a) + cy * sinf(a)) * 0.075 }, { _ in 0.02 }, 3, iron.toned(0.6), closed: true) { _ in hold }
        } else {
            for loop in 0..<4 {
                let r: Float = 0.07 + Float(loop % 2) * 0.012, shift = (Float(loop) - 1.5) * 0.013, n = lod == 0 ? 19 : 10
                for i in 0..<n {
                    let a = (Float(i) + Float(loop) * 0.4) / Float(n) * 2 * .pi
                    let d = cx * cosf(a) + cy * sinf(a) * 1.15, t = unit(cy * cosf(a) * 1.15 - cx * sinf(a))
                    clay.link(coil + d * r + out * shift, t, i % 2 == 0 ? out : d, length: 0.0165 * 19 / Float(n), width: 0.0085, wire: 0.0032, iron.toned(dice.roll(0.5, 0.85)), hold)
                }
            }
            clay.tube(curve([coil + cy * 0.12 - out * 0.03, coil + cy * 0.1 + out * 0.035, coil + cy * 0.045 + out * 0.03, coil + cy * 0.05 - out * 0.03], 4), { _ in 0.007 }, 6, dark) { _ in hold }
        }
    }

    func braided(_ hair: Stuff, _ brass: Stuff, _ band: Int) {
        let knot = h(0, 0.028, -0.125)
        let tie = M3(columns: (V3(1, 0, 0), unit(V3(0, -0.35, 1)), unit(V3(0, -1, -0.35))))
        clay.turn([V2(0.014, -0.03), V2(0.03, -0.022), V2(0.036, -0.008), V2(0.0355, 0.006), V2(0.029, 0.018), V2(0.016, 0.024), V2(0, 0.025)], at: knot, tie, 22, .cloth(band), Skin(Bone.head)) { i, j in Stuff.cloth(band).toned(0.7 + 0.5 * hash(Int32(i), Int32(j % 22), 4)) }
        for i in 0..<7 {
            let a = (Float(i) - 3) / 3
            let path = curve([knot + V3(a * 0.02, 0.006, -0.004), knot + V3(a * 0.034, 0.002, 0.03), knot + V3(a * 0.045, -0.07, 0.055 - a * a * 0.012), knot + V3(a * 0.05, -0.17, 0.045), knot + V3(a * 0.046, -0.27 - 0.03 * cosf(a * 5), 0.035)], lod == 0 ? 7 : 2)
            func swing(_ p: V3) -> Skin { let t = step(1.68, 1.5, p.y); return Skin(Bone.head, Bone.tail, Bone.tail, 1 - t, t) }
            if lod > 0 { clay.tube(path, { 0.0115 - 0.004 * $0 }, 5, hair, skin: swing) } else {
                for s in 0..<3 {
                    let braid = path.enumerated().map { j, p -> V3 in
                        let t = Float(j) * 0.95 + Float(s) * 2.0944, r = 0.0062 * (1 - 0.35 * Float(j) / Float(path.count))
                        return p + V3(sinf(t) * r, 0, sinf(2 * t) * r * 0.55)
                    }
                    clay.tube(braid, { 0.0062 - 0.002 * $0 }, 5, hair.toned(1 + 0.3 * Float(s)), skin: swing)
                }
            }
            let end = path[path.count - 1]
            clay.tube([end + V3(0, 0.014, 0), end, end + V3(0, -0.012, 0)], { 0.0075 - 0.004 * $0 }, 6, i % 2 == 0 ? brass : .cloth(band), skin: swing)
        }
    }

    func lampStaff(_ brass: Stuff, _ iron: Stuff, _ dark: Stuff) {
        let w = Skin(Bone.weapon), l = Skin(Bone.charm)
        clay.tube((0...16).map { V3(0.0025 * sinf(Float($0) * 0.9), mix(-1.02, 0.86, Float($0) / 16), 0.002 * cosf(Float($0) * 1.3)) }, { 0.0165 - 0.0015 * $0 }, 10, .wood(0x6A5038)) { _ in w }
        grip(-0.09, 0.1, 0.0148, dark)
        clay.turn([V2(0, -1.09), V2(0.009, -1.08), V2(0.02, -1.0), V2(0.02, -0.93), V2(0.0165, -0.92)], at: .zero, matrix_identity_float3x3, 12, iron, w)
        clay.tube(curve([V3(0, 0.82, 0), V3(-0.004, 0.94, 0), V3(0.03, 1.035, 0), V3(0.1, 1.06, 0), V3(0.155, 1.02, 0), V3(0.158, 0.975, 0), V3(0.135, 0.962, 0)], lod == 0 ? 5 : 2), { 0.0125 - 0.006 * $0 }, 8, iron) { _ in w }
        for y in [Float(0.8), 0.86] { clay.turn([V2(0.0155, y), V2(0.02, y + 0.004), V2(0.02, y + 0.016), V2(0.0155, y + 0.02)], at: .zero, matrix_identity_float3x3, 12, brass, w) }
        lantern(brass, iron, l)
    }

    func pelt(_ low: Float, _ high: Float, _ count: Int, _ length: Float, _ s: Stuff, grow: Float, open: Float = 0.3) {
        guard lod == 0 else { return }
        for _ in 0..<count {
            let a = dice.roll(open, 2 * .pi - open), y = dice.roll(low, high)
            let d = unit(V3(sinf(a), 0.1, -cosf(a)))
            let q = body.land(V3(0, y, 0.005), d, from: 0.34)
            let lay = unit(V3(d.x * 0.35 + dice.roll(-0.3, 0.3), -1, d.z * 0.35 + dice.roll(-0.3, 0.3)))
            fine.strand(q.0 + d * grow, lay, unit(d + V3(0, 0.3, 0)), length * dice.roll(0.5, 1.2), 0.0014 * dice.roll(0.7, 1.4), V3(0, -0.3, 0) + d * dice.roll(-0.1, 0.35), s.toned(dice.roll(0.5, 1.5)), bind(q.0), both: false)
        }
    }

    func beard(_ f: Form, _ grow: Float = 1) {
        let s = face.size * grow, w = face.width
        for m in [Float(1), -1] {
            f.cone(h(m * 0.0655, -0.022, 0.0), h(m * 0.058, -0.07, 0.014), 0.0075 * s, 0.0125 * s, 0.004, Mat.hair)
            f.cone(h(m * 0.057, -0.07, 0.014), h(m * 0.018, -0.108, 0.066), 0.0135 * s, 0.0155 * s, 0.006, Mat.hair)
            f.cone(h(m * 0.004, -0.0595, 0.089), h(m * 0.028, -0.071, 0.073), 0.0045 * s, 0.0055 * s, 0.003, Mat.hair)
            f.cone(h(m * 0.029, -0.072, 0.0715), h(m * 0.023, -0.099, 0.0695), 0.0065 * s, 0.009 * s, 0.004, Mat.hair)
        }
        f.egg(h(0, -0.107, 0.072), V3(0.02 * w, 0.018, 0.015) * s, 0.008, Mat.hair)
    }

    func orrel() {
        rig.wide = 0.183
        let coat = Stuff.cloth(0x4C463A), hide = Stuff.hide(0x4A3626), dark = Stuff.hide(0x2B2019), iron = Stuff.ore(0x6C7172, 0.44), wool = Stuff.cloth(0x46505A), linen = Stuff.cloth(0x8A8068)
        kit[Mat.cloth] = coat; kit[Mat.sleeve] = coat.toned(0.9); kit[Mat.fore] = hide; kit[Mat.legs] = .hide(0x3A3026, 0.8)
        kit[Mat.boot] = .hide(0x2E2219); kit[Mat.trim] = .hide(0x4A3828); kit[Mat.sole] = .hide(0x14100D)
        figure(bulk: 0.99, pad: 0.012, gather: 1.3)
        castBody { p, _, m, s in m == Mat.cloth && p.z < 0 && abs(p.x) < 0.03 + (p.y - 1.15) * 0.16 && p.y > 1.12 ? (p.y > 1.4 ? linen : Stuff.ore(0x5A5F60, 0.5)) : s }
        skirt(top: 0.985, bottom: 0.47, flare: V2(0.095, 0.1), open: 0.26, turns: 7, fold: 0.018, ragged: 0.05, back: 0.04, stuff: coat) { p, u, v, s in
            let darn = step(0.62, 0.7, noise(p * 8 + 5))
            return min(u, 1 - u) < 0.03 ? s.tinted(hex(0x8C8068), 0.7) : s.tinted(hex(0x3A3F3C), darn * 0.7)
        }
        for m in [Float(1), -1] {
            let path = (0...10).map { i -> V3 in
                let y = 1.45 - Float(i) * 0.046, q = self.body.land(V3(0, y, 0.01), unit(V3(m * (0.05 + (y - 1.12) * 0.22), 0, -0.115)), from: 0.3)
                return q.0 + q.1 * 0.006
            }
            clay.tube(path, { 0.016 - 0.006 * $0 }, 7, .cloth(0x8C8068), flat: 0.6) { self.bind($0) }
        }
        capelet([V2(0.085, 1.5), V2(0.16, 1.505), V2(0.226, 1.49), V2(0.272, 1.43), V2(0.29, 1.3), V2(0.305, 1.12)], [V2(0.082, 1.48), V2(0.11, 1.45), V2(0.135, 1.4), V2(0.158, 1.3), V2(0.17, 1.2), V2(0.18, 1.05)], open: 0.85, stuff: wool, thick: 0.008, fold: 0.022, turns: 7)
        collar(1.45, 1.545, 0.084, 0.1, open: 0.45, stuff: .cloth(0x877B63), thick: 0.016)
        pelt(1.44, 1.5, 420, 0.03, .hair(0x8E8168), grow: 0.012, open: 0.5)
        belt(1.0, 0.042, dark, buckle: iron)
        sash(-1, 0.036, hide, grow: 0.007)
        cuffs(dark, 0.043, length: 0.11, flare: 0.002)
        pouch(V3(0.17, 0.9, -0.04), unit(V3(1, 0, -0.3)), V3(0.05, 0.055, 0.026), hide, metal: iron, skin: Skin(Bone.pelvis, Bone.skirt, Bone.skirt + 1, 0.7, 0.15))
        let hip = Skin(Bone.pelvis, Bone.skirt + 4, Bone.thighL, 0.55, 0.35)
        let top = V3(-0.2, 0.98, -0.07), end = V3(-0.265, 0.42, 0.2), along = unit(end - top)
        clay.tube((0...6).map { mix(top, end, Float($0) / 6) }, { 0.021 - 0.008 * $0 }, 8, dark, flat: 0.5) { _ in hip }
        clay.tube([top - along * 0.02, top - along * 0.13], { _ in 0.0125 }, 8, hide) { _ in hip }
        clay.block(top - along * 0.012, V3(0.012, 0.007, 0.062), M3(columns: (V3(1, 0, 0), along, unit(simd_cross(V3(1, 0, 0), along)))), iron, hip)
        clay.tube(curve([V3(0.05, 1.47, -0.1), V3(0.03, 1.36, -0.128), V3(0, 1.3, -0.135), V3(-0.03, 1.36, -0.128), V3(-0.05, 1.47, -0.1)], 4), { _ in 0.0024 }, 5, dark) { self.bind($0) }
        clay.link(V3(0, 1.285, -0.14), V3(1, 0, 0), V3(0, 1, 0), length: 0.012, width: 0.012, wire: 0.0032, .ore(0x7E6A45, 0.35), bind(V3(0, 1.285, -0.13)))

        let flesh = hex(0xA57D62)
        face = Face(width: 0.985, jaw: 1.08, chin: 1.08, nose: 1.12, bridge: 0.004, wing: 1.04, lips: 0.88, brow: 1.18, cheek: 1.05, age: 0.8, gaunt: 0.7, open: 0.8, tilt: 0.0, neck: 0.98, skew: 0.0014, skin: flesh, lip: hex(0x84594B), flush: 0.6, iris: hex(0x5E6E66), browHair: 0x3B322A, browThick: 1.15)
        let hair = Stuff.hair(0x4F463D)
        kit[Mat.hair] = hair.toned(0.75)
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let jaw = step(-0.035, -0.06, q.y) * step(-0.02, 0.02, q.z)
            var r = s.tinted(s.tint * V3(0.55, 0.54, 0.55), jaw * (0.35 + 0.5 * noise(p * 430)))
            let scar = expf(-powf((q.x - 0.036 - (q.y + 0.03) * 0.5) / 0.0015, 2)) * step(-0.062, -0.05, q.y) * step(-0.005, -0.02, q.y) * step(0.02, 0.04, q.z)
            r.tint = mix(r.tint, hex(0xC79A88), scar * 0.7)
            return r
        }, hair: { p, n in roots.append((p, n)) }, build: { f in self.crop(f, 0.006, 0.054); self.beard(f, 0.72); f.egg(self.h(0, -0.045, -0.085), V3(0.046, 0.06, 0.03), 0.02, Mat.hair) }, bump: { p in (noise(p * V3(150, 40, 60)) - 0.5) * 0.003 * self.tress(p) })
        locks(roots, 4200, length: 0.034, width: 0.0006, hair, lay: 0.86, trim: { $0.z < -0.045 ? 0.34 : 1.2 }) { p in p.z < -0.045 ? V3(p.x * 2, -1, -0.25) : V3(p.x * 3, -0.75, 0.8) }
        locks(roots, 420, length: 0.03, width: 0.0006, .hair(0x7C766C), lay: 0.86, trim: { $0.z < -0.045 ? 0.4 : 1.2 }) { p in p.z < -0.045 ? V3(p.x * 2, -1, -0.25) : V3(p.x * 3, -0.75, 0.8) }
        hand(1, grip: 0.0165, stuff: .skin(flesh * 0.95))
        hand(-1, grip: 0.0165, stuff: .skin(flesh * 0.95))

        let k = Skin(Bone.weapon)
        clay.tube((0...12).map { V3(0.002 * sinf(Float($0)), mix(-0.82, 0.94, Float($0) / 12), 0.0014 * cosf(Float($0) * 1.7)) }, { _ in 0.0165 }, 10, .wood(0x54432F)) { _ in k }
        grip(-0.08, 0.08, 0.0155, dark)
        grip(0.36, 0.56, 0.0155, dark)
        clay.turn([V2(0, -0.87), V2(0.009, -0.86), V2(0.019, -0.82), V2(0.019, -0.77), V2(0.0165, -0.76)], at: .zero, matrix_identity_float3x3, 12, iron.toned(0.7), k)
        clay.turn([V2(0.0165, 0.82), V2(0.0215, 0.83), V2(0.024, 0.95), V2(0.017, 1.02), V2(0, 1.03)], at: .zero, matrix_identity_float3x3, 14, iron.toned(0.8), k)
        clay.blade([V2(-0.012, 0.99), V2(-0.044, 1.07), V2(-0.04, 1.16), V2(-0.024, 1.27), V2(0, 1.37)], [V2(0.012, 0.99), V2(0.044, 1.07), V2(0.04, 1.16), V2(0.024, 1.27), V2(0.0004, 1.3702)], [0.011, 0.0095, 0.008, 0.006, 0.0005], Stuff.ore(0x9BA2A3, 0.3), k, ridge: 0.5)
        clay.tube(curve([V3(-0.1, 0.9, 0), V3(-0.05, 0.875, 0), V3(0, 0.87, 0), V3(0.05, 0.875, 0), V3(0.1, 0.9, 0)], 3), { 0.0045 + 0.005 * sinf($0 * .pi) }, 7, iron) { _ in k }
    }

    func vey() {
        rig.wide = 0.168
        let dusk = Stuff.cloth(0x3B424C), reed = Stuff.cloth(0x6F6B58), horn = Stuff(tint: hex(0x857B66), rough: 0.5, kind: V3(0, 0.35, 0), soak: 0.4), dark = Stuff.hide(0x2C2520), silver = Stuff.ore(0x8C9090, 0.34)
        kit[Mat.cloth] = dusk; kit[Mat.sleeve] = reed; kit[Mat.fore] = dusk.toned(0.8); kit[Mat.legs] = .cloth(0x34363A)
        kit[Mat.boot] = .hide(0x3A3128, 0.7); kit[Mat.trim] = dark; kit[Mat.sole] = dark.toned(0.5)
        figure(bulk: 0.86, belly: 0.93, pad: 0.007, limb: 0.86, gather: 1.1)
        castBody()
        if lod < 2 {
            for r in 0..<(lod == 0 ? 11 : 6) {
                let drop: Float = lod == 0 ? 0.036 : 0.066, y = 1.4 - Float(r) * drop
                for c in -6...6 {
                    let a = (Float(c) + (r % 2 == 0 ? 0.5 : 0)) * 0.21
                    if abs(a) > 1.35 || (y > 1.33 && abs(a) > 0.9) { continue }
                    let q = body.land(V3(0, y, 0.01), V3(sinf(a), 0, -cosf(a)), from: 0.28)
                    clay.shingle(q.0, q.1, V3(0, 1, 0), 0.0185, drop * 0.92, horn.toned(dice.roll(0.6, 1.2)), bind(q.0), point: 0.75, lift: 0.004)
                }
            }
        }
        skirt(top: 0.985, bottom: 0.4, flare: V2(0.085, 0.1), open: 0.3, turns: 12, fold: 0.014, back: 0.05, stuff: dusk) { p, u, v, s in
            let hem = step(0.8, 0.84, v) * step(0.93, 0.9, v), knot = abs(sinf(u * 90)) * abs(sinf(v * 60))
            return s.tinted(hex(0x9A937C), hem * step(0.35, 0.5, knot) * 0.8)
        }
        belt(1.0, 0.05, reed.toned(0.8), buckle: silver)
        belt(0.968, 0.02, dark, buckle: silver, grow: 0.013)
        collar(1.45, 1.555, 0.072, 0.07, open: 0.12, stuff: dusk.toned(0.8), thick: 0.009)
        cuffs(dark, 0.039, length: 0.15, flare: -0.003)
        dome(-1, V3(0.074, 0.08, 0.085), drop: 0.04, horn.toned(0.8), layers: 3)
        let hip = Skin(Bone.pelvis, Bone.skirt + 1, Bone.pelvis, 0.7, 0.3), mouth = V3(0.205, 0.99, 0.05), base = V3(0.225, 0.56, 0.2), along = unit(mouth - base)
        clay.tube((0...6).map { mix(base, mouth, Float($0) / 6) }, { 0.034 + 0.012 * $0 }, 12, dark.toned(1.4), flat: 0.7) { _ in hip }
        for i in 0..<11 {
            let a = Float(i) * 2.4, q = mouth + V3(cosf(a) * 0.022, 0, sinf(a) * 0.024) * (0.4 + 0.06 * Float(i))
            clay.tube([q - along * 0.1, q + along * (0.13 + 0.008 * Float(i % 4))], { _ in 0.0035 }, 5, .wood(0x7A6B4F)) { _ in hip }
            if lod < 2 { for t in 0..<3 { let b = a + Float(t) * 2.094, d = V3(cosf(b), 0, sinf(b)); clay.flat([q + along * 0.12, q + along * 0.115 + d * 0.012, q + along * 0.065 + d * 0.012, q + along * 0.05], .cloth(i % 3 == 0 ? 0x9A937C : 0x59626B), hip) } }
        }

        let flesh = hex(0x80604A)
        face = Face(width: 0.9, size: 0.97, jaw: 0.72, chin: 0.8, nose: 0.96, bridge: 0.0035, wing: 0.86, lips: 1.08, brow: 0.5, cheek: 1.3, age: 0.16, gaunt: 0.75, open: 0.92, tilt: 0.24, neck: 0.78, skew: 0.0004, skin: flesh, lip: hex(0x6C463C), flush: 0.16, iris: hex(0x8A8C78), browHair: 0x6A675F, browThick: 0.55, ear: 1.0)
        let hair = Stuff.hair(0x7E7C76)
        kit[Mat.hair] = hair.toned(0.55)
        castHead(back: 0.005, paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let mark = step(0.0016, 0.0009, abs(abs(q.x) - 0.046 - (q.y + 0.02) * 0.35)) * step(-0.045, -0.04, q.y) * step(-0.008, -0.013, q.y)
            return s.tinted(hex(0x2E2A2A), mark * 0)
        }, build: { f in self.crop(f, 0.0045, 0.05) }, bump: { p in
            let q = V3(p.x, p.y - 1.69, p.z - 0.035)
            guard q.y > -0.09 else { return 0 }
            let row = abs(sinf(atan2f(q.x, max(0.001, simd_length(V2(q.y + 0.09, 0.02)))) * 13))
            let gate = self.tress(p)
            return p.z > -0.095 && gate > 0 ? ((row * 0.0044 - 0.0022) + 0.0007 * sinf((q.z + abs(q.x)) * 620) * row) * min(1, gate) : 0
        })
        braided(hair, silver, 0x4D5863)
        hand(1, grip: 0.0125, stuff: .skin(flesh * 0.95), fat: 0.88)
        hand(-1, grip: 0.0165, stuff: .skin(flesh * 0.95), fat: 0.88)
        bow(dark, silver)
    }

    func bow(_ dark: Stuff, _ silver: Stuff) {
        let k = Skin(Bone.off), yew = Stuff.wood(0x5B4129)
        clay.tube((0...8).map { V3(0, mix(-0.09, 0.09, Float($0) / 8), 0) }, { 0.0155 + 0.002 * sinf($0 * .pi) }, 10, dark) { _ in k }
        for m in [Float(1), -1] {
            let limb = Skin(m > 0 ? Bone.chain + 3 : Bone.chain + 4)
            let path = curve([V3(0, m * 0.08, 0), V3(0, m * 0.28, 0.012), V3(0, m * 0.5, 0.06), V3(0, m * 0.68, 0.125), V3(0, m * 0.77, 0.12), V3(0, m * 0.8, 0.098)], lod == 0 ? 5 : 2)
            clay.tube(path, { 0.0165 - 0.0105 * $0 }, 8, yew, flat: 0.62) { _ in limb }
            clay.tube([V3(0, m * 0.755, 0.121), V3(0, m * 0.8, 0.098)], { _ in 0.0075 }, 7, silver) { _ in limb }
            for y in [Float(0.3), 0.47] { clay.turn([V2(0.0155, -0.012), V2(0.0165, 0), V2(0.0155, 0.012)], at: V3(0, m * y, y < 0.4 ? 0.014 : 0.052), matrix_identity_float3x3, 10, dark, limb) }
            clay.tube([V3(0, 0, 0), V3(0, 0.77, 0)], { _ in 0.0014 }, 4, .cloth(0x9C937A)) { _ in Skin(m > 0 ? Bone.chain : Bone.chain + 1) }
        }
        let a = Skin(Bone.chain + 2)
        clay.tube([V3(0, -0.01, 0), V3(0, 0.78, 0)], { _ in 0.0036 }, 6, .wood(0x7A6B4F)) { _ in a }
        clay.blade([V2(-0.004, 0.77), V2(-0.009, 0.79), V2(0, 0.83)], [V2(0.004, 0.77), V2(0.009, 0.79), V2(0.0003, 0.8301)], [0.004, 0.0035, 0.0004], silver, a, ridge: 0.5)
        for t in 0..<3 { let b = Float(t) * 2.094, d = V3(cosf(b), 0, sinf(b)); clay.flat([V3(0, 0.03, 0), V3(0, 0.035, 0) + d * 0.012, V3(0, 0.085, 0) + d * 0.012, V3(0, 0.1, 0)], .cloth(0x59626B), a); clay.flat([V3(0, 0.1, 0), V3(0, 0.085, 0) + d * 0.012, V3(0, 0.035, 0) + d * 0.012, V3(0, 0.03, 0)], .cloth(0x59626B), a) }
    }

    func thule() {
        rig.wide = 0.17
        let coat = Stuff.cloth(0x5E4C38), sail = Stuff(tint: hex(0x6E6852), rough: 0.7, kind: V3(0.85, 0.1, 0), soak: 0.8), under = Stuff.cloth(0x3B4650), dark = Stuff.hide(0x3A2A1E), brass = Stuff.ore(0x7E6A45, 0.42), iron = Stuff.ore(0x5C6062, 0.46), thread = Stuff.cloth(0xA0967C)
        kit[Mat.cloth] = coat; kit[Mat.sleeve] = coat; kit[Mat.fore] = under; kit[Mat.legs] = .cloth(0x3C3A35)
        kit[Mat.boot] = .hide(0x3A2B1F, 0.75); kit[Mat.trim] = .cloth(0x6B6350); kit[Mat.sole] = .hide(0x15110E)
        figure(bulk: 0.9, belly: 1.02, pad: 0.014, limb: 0.9, gather: 1.5)
        castBody { p, _, m, s in m == Mat.cloth && p.z < 0 && abs(p.x) < 0.028 + (p.y - 1.0) * 0.1 ? under : s }
        skirt(top: 0.985, bottom: 0.33, flare: V2(0.11, 0.1), open: 0.2, turns: 8, fold: 0.021, ragged: 0.07, back: 0.03, stuff: coat) { p, u, v, s in
            let faded = step(0.45, 0.7, noise(p * 6))
            let patch = max(abs(u - 0.24) / 0.05, abs(v - 0.62) / 0.13) < 1 || max(abs(u - 0.7) / 0.045, abs(v - 0.4) / 0.1) < 1
            return patch ? s.tinted(hex(0x4A5458), 0.8) : s.tinted(hex(0x857353), faded * 0.45)
        }
        capelet([V2(0.09, 1.51), V2(0.165, 1.51), V2(0.23, 1.49), V2(0.278, 1.42), V2(0.3, 1.31), V2(0.325, 1.19)], [V2(0.086, 1.49), V2(0.115, 1.45), V2(0.142, 1.4), V2(0.165, 1.32), V2(0.18, 1.23), V2(0.195, 1.13)], open: 0.34, stuff: sail, thick: 0.006, fold: 0.02, turns: 8)
        collar(1.45, 1.535, 0.086, 0.094, open: 0.3, stuff: under, thick: 0.013)
        cuffs(coat.toned(0.7), 0.05, length: 0.045, flare: 0.012)
        clay.tube((0...40).map { i in let a = Float(i) / 20 * 2 * Float.pi; let q = self.body.land(V3(0, 1.0 + 0.012 * sinf(a * 0.5), 0), V3(sinf(a), 0, -cosf(a)), from: 0.3); return q.0 + V3(sinf(a), 0, -cosf(a)) * 0.012 }, { _ in 0.0085 }, 6, .cloth(0x8C8166)) { self.bind($0) }
        for i in 0..<4 {
            let x = -0.05 + Float(i) * 0.024, q = body.land(V3(x, 0.99, 0), V3(-0.12, 0, -1), from: 0.3).0 + V3(0, 0, -0.022)
            let long = 0.13 + 0.05 * Float((i * 7) % 4)
            clay.tube([q, q + V3(0.002, -long * 0.5, -0.012), q + V3(0, -long, -0.02)], { _ in 0.0042 }, 5, i % 2 == 0 ? thread : .cloth(0x5C3B2C)) { _ in self.drape(q + V3(0, -long * 0.5, 0), 0.3) }
            for k in 0..<3 { clay.turn([V2(0, -0.008), V2(0.009, 0), V2(0, 0.008)], at: q + V3(0, -long * (0.4 + 0.3 * Float(k)), -0.012 - 0.004 * Float(k)), matrix_identity_float3x3, 8, thread, drape(q + V3(0, -long * 0.5, 0), 0.3)) }
        }
        pouch(V3(0.18, 0.9, 0.01), V3(1, 0, 0.05), V3(0.065, 0.06, 0.03), dark.toned(1.4), metal: brass, skin: Skin(Bone.pelvis, Bone.skirt + 1, Bone.pelvis, 0.7, 0.3))
        let tilt = basis(unit(V3(0.05, 0.28, 1)), V3(1, 0, 0)), brim = M3(columns: (tilt.columns.1, tilt.columns.0, simd_cross(tilt.columns.1, tilt.columns.0)))
        clay.turn([V2(0.0, 0.075), V2(0.05, 0.072), V2(0.083, 0.055), V2(0.094, 0.012), V2(0.12, 0.002), V2(0.185, -0.008), V2(0.215, -0.022), V2(0.213, -0.03), V2(0.12, -0.01), V2(0, -0.008)], at: V3(0.01, 1.25, 0.292), brim, 34, .cloth(0x3C352D), Skin(Bone.chest)) { i, j in Stuff.cloth(i == 3 ? 0x6B5A41 : 0x3C352D).toned(0.75 + 0.4 * hash(Int32(i), Int32(j % 34) / 3, 6)) }

        let flesh = hex(0x5E4232)
        face = Face(width: 0.96, jaw: 0.92, chin: 0.98, nose: 1.22, bridge: 0.003, wing: 1.2, lips: 1.0, brow: 1.15, cheek: 1.12, age: 1.3, gaunt: 1.0, open: 0.82, tilt: -0.03, neck: 0.84, skin: flesh, lip: hex(0x583A31), flush: 0.2, iris: hex(0x5A4630), browHair: 0xB3AEA3, browThick: 1.7)
        let white = Stuff.hair(0xAFABA1)
        kit[Mat.hair] = white.toned(0.5)
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let spot = step(0.7, 0.8, noise(p * 85 + 5)) * step(-0.03, 0.0, q.y)
            return s.toned(1 - spot * 0.3)
        }, hair: { p, n in roots.append((p, n)) }, build: { f in
            let s = self.face.size
            f.egg(self.h(0, 0.004, -0.066), V3(0.072, 0.05, 0.054) * s, 0.006, Mat.hair)
            for m in [Float(1), -1] {
                f.egg(self.h(m * 0.071, 0.024, -0.026), V3(0.0095, 0.028, 0.034) * s, 0.006, Mat.hair)
                f.cone(self.h(m * 0.012, -0.112, 0.07), self.h(m * 0.024, -0.168, 0.066), 0.0125 * s, 0.004 * s, 0.006, Mat.hair)
            }
            self.beard(f, 0.8)
        })
        locks(roots, 4200, length: 0.02, width: 0.0005, white, lay: 0.75, trim: { $0.y < 1.56 ? 1.5 : 0.8 }) { p in p.y > 1.62 ? V3(p.x * 8, -0.4, 0.9) : V3(p.x * 2, -1, -0.12) }
        hand(1, grip: 0.0165, stuff: .skin(flesh * 0.95), fat: 0.92)
        hand(-1, grip: 0.018, stuff: .skin(flesh * 0.95), fat: 0.92, curl: 0.42)
        lampStaff(brass, iron, dark)
    }

    func carrow() {
        rig.wide = 0.222
        let bronze = Stuff.ore(0x62605A, 0.5), dark = Stuff.hide(0x35261B), wool = Stuff.cloth(0x55453A), iron = Stuff.ore(0x4F5255, 0.5), brass = Stuff.ore(0x75613F, 0.45)
        kit[Mat.cloth] = Stuff.ore(0x3E3C38, 0.62, 0.4); kit[Mat.sleeve] = wool; kit[Mat.fore] = dark; kit[Mat.legs] = .cloth(0x3B352E)
        kit[Mat.boot] = .hide(0x33251B); kit[Mat.trim] = iron; kit[Mat.sole] = .hide(0x14100D)
        figure(bulk: 1.36, belly: 1.1, pad: 0.008, limb: 1.24)
        castBody()
        if lod < 2 {
            let gap: Float = lod == 0 ? 0.043 : 0.075
            let rows = lod == 0 ? 11 : 6
            for r in 0..<rows {
                let y = 1.42 - Float(r) * gap, n = lod == 0 ? 34 : 18
                for c in 0..<n {
                    let a = (Float(c) + (r % 2 == 0 ? 0.5 : 0)) / Float(n) * 2 * .pi
                    let d = V3(sinf(a), 0, -cosf(a))
                    if y > 1.25 && abs(d.x) > 0.8 { continue }
                    let q = body.land(V3(0, y, 0), d, from: 0.21 + 0.03 * abs(d.x))
                    if simd_dot(q.1, d) < 0.2 { continue }
                    let w = simd_length(V2(q.0.x, q.0.z)) * .pi / Float(n) * 0.97
                    clay.shingle(q.0, unit(V3(q.1.x, q.1.y * 0.4, q.1.z)), V3(0, 1, 0), w, gap * 0.62, bronze.toned(dice.roll(0.62, 1.15)), bind(q.0), point: 0, lift: 0.005, tilt: 0.1)
                }
            }
            for side in [Float(1), -1] {
                let s = rig.shoulder(side), d = rig.arm(side)
                for r in 0..<(lod == 0 ? 5 : 3) {
                    let along = 0.0 + Float(r) * (lod == 0 ? 0.038 : 0.065), n = lod == 0 ? 9 : 6
                    for c in 0..<n {
                        let a = (Float(c) + 0.5 - Float(n) / 2) / Float(n) * 3.5
                        let out = unit(V3(side * Rig.armDown, Rig.armOut, 0)) * cosf(a) + V3(0, 0, 1) * sinf(a)
                        let q = body.land(s + d * along, out, from: 0.2)
                        clay.shingle(q.0, unit(q.1 + out), -d, 0.0175 * 9 / Float(n), 0.027 * (lod == 0 ? 1 : 1.6), bronze.toned(dice.roll(0.65, 1.15)), Skin(side > 0 ? Bone.upperR : Bone.upperL, side > 0 ? Bone.clavR : Bone.clavL, Bone.chest, r == 0 ? 0.5 : 0.85, r == 0 ? 0.4 : 0.15), point: 0, lift: 0.007 + Float(4 - r) * 0.0012, tilt: 0.12)
                    }
                }
            }
        } else {
            for side in [Float(1), -1] { dome(side, V3(0.085, 0.09, 0.1), drop: 0.04, bronze.toned(0.8), layers: 2) }
        }
        skirt(top: 0.985, bottom: 0.5, flare: V2(0.09, 0.075), turns: 7, fold: 0.012, stuff: .cloth(0x4B3B31))
        for panel in 0..<6 {
            let mid = (Float(panel) + 0.5) / 6 * 2 * Float.pi
            for r in 0..<(lod == 0 ? 7 : (lod == 1 ? 4 : 1)) {
                let gap: Float = lod == 0 ? 0.043 : (lod == 1 ? 0.075 : 0.25)
                let y = 0.96 - Float(r) * gap, n = lod == 0 ? 6 : (lod == 1 ? 3 : 2)
                for c in 0..<n {
                    let a = mid + (Float(c) - Float(n - 1) / 2) * 0.93 / Float(n)
                    let d = V3(sinf(a), 0, -cosf(a))
                    let q = body.land(V3(0, 0.985, 0), d, from: 0.35).0
                    let v = (0.985 - y) / 0.485
                    let p = V3(q.x, y, q.z) + d * (0.024 + mix(0.1, 0.085, abs(d.x)) * powf(v, 0.86))
                    let half = simd_length(V2(p.x, p.z)) * 0.93 / Float(n) / 2 * 0.97
                    clay.shingle(p, unit(d + V3(0, 0.12, 0)), V3(0, 1, 0), half, gap * 0.62, bronze.toned(dice.roll(0.55, 1.1)), drape(p, v), point: 0, lift: 0.005, tilt: 0.1)
                }
            }
        }
        belt(1.0, 0.06, dark, buckle: bronze, grow: 0.014, thick: 0.009)
        sash(-1, 0.045, dark, grow: 0.017)
        collar(1.45, 1.515, 0.098, 0.088, open: 0.25, stuff: wool.toned(0.8), thick: 0.012)
        cuffs(iron, 0.058, length: 0.13, flare: -0.004)
        clay.sheet([16, 8, 4][lod], [14, 7, 3][lod], thick: 0.008, skin: { p, _, _ in self.drape(p, (0.985 - p.y) / 0.5) }, sway: { _, v in v * 0.4 }, paint: { p, u, v in
            let lime = step(0.4, 0.75, noise(p * 13) * 0.6 + noise(p * 44) * 0.4)
            return Stuff.hide(0x4E3B2A).toned(0.75 + 0.5 * noise(p * 20)).tinted(hex(0x9A9485), lime * 0.5).worn(abs(u - 0.5) > 0.46 ? 0.6 : 0)
        }) { u, v in
            let y = mix(0.985, 0.4, v), a = (u - 0.5) * 1.15, d = V3(sinf(a), 0, -cosf(a)), q = self.body.land(V3(0, 0.985, 0), d, from: 0.35).0, t = (0.985 - y) / 0.485
            return V3(q.x, y, q.z) + d * (0.038 + 0.105 * powf(t, 0.86) + 0.006 * sinf(a * 9) * t)
        }
        let charm = Skin(Bone.charm)
        clay.link(V3(0, -0.006, 0), V3(0, 1, 0), V3(1, 0, 0), length: 0.018, width: 0.014, wire: 0.004, iron, charm)
        clay.tube([V3(0, -0.02, 0), V3(0, -0.2, 0)], { _ in 0.0125 }, 8, .wood(0x5A4530)) { _ in charm }
        clay.block(V3(0, -0.215, 0), V3(0.062, 0.03, 0.03), matrix_identity_float3x3, iron, charm)

        let flesh = hex(0x94705A)
        face = Face(width: 1.12, size: 1.2, jaw: 1.22, chin: 1.12, nose: 1.22, bridge: 0.001, wing: 1.32, lips: 1.05, brow: 1.05, cheek: 1.35, age: 0.7, gaunt: 0, open: 0.8, tilt: 0.03, neck: 1.4, skew: -0.0008, skin: flesh, lip: hex(0x74493F), flush: 0.6, iris: hex(0x4E5A62), browHair: 0x5A5148, browThick: 1.35)
        let grey = Stuff.hair(0x77706A)
        kit[Mat.hair] = grey.toned(0.6)
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            let dust = step(0.5, 0.78, noise(p * V3(40, 60, 40)) * 0.6 + noise(p * 140) * 0.4)
            return s.tinted(hex(0x9C978B), dust * (m == Mat.skin ? 0.16 : 0.4))
        }, hair: { p, n in roots.append((p, n)) }, build: { f in self.crop(f, 0.006, 0.05); f.egg(self.h(0, 0.012, -0.12), V3(0.045, 0.045, 0.03), 0.01, Mat.hair); self.beard(f, 1.05) }, bump: { p in (noise(p * V3(170, 40, 50)) - 0.5) * 0.003 * self.tress(p) })
        locks(roots, 4600, length: 0.034, width: 0.0006, grey, lay: 0.9, trim: { $0.y < 1.64 ? 1.25 : 1 }) { p in p.y < 1.64 && p.z < 0.02 ? V3(p.x * 2, -1, -0.15) : V3(-p.x * 1.5, 0.05, 1) }
        for m in [Float(1), -1] {
            let top = h(m * 0.021, -0.112, 0.078)
            for k in 0..<(lod == 0 ? 3 : 1) {
                clay.tube((0...12).map { let v = Float($0) / 12, t = Float($0) * 0.95 + Float(k) * 2.094; return top + V3(sinf(t) * 0.0065, -v * 0.085, -0.008 - v * 0.016 + sinf(t * 2) * 0.004) }, { (self.lod == 0 ? 0.0068 : 0.011) * (1 - 0.45 * $0) }, 6, grey.toned(0.6 + 0.12 * Float(k))) { _ in Skin(Bone.head) }
            }
            clay.tube([top + V3(0, -0.083, -0.023), top + V3(0, -0.097, -0.026)], { _ in 0.0072 }, 8, brass) { _ in Skin(Bone.head) }
        }
        for m in [Float(1), -1] {
            let c = h(m * 0.083, 0.012, -0.03)
            let loop = curve((0..<7).map { i in let a = Float(i) / 7 * 2 * Float.pi; return c + V3(m * 0.008, cosf(a) * 0.036, sinf(a) * 0.036) }, lod == 0 ? 7 : 2, closed: true)
            for k in 0..<(lod == 0 ? 3 : 1) {
                clay.tube(loop.enumerated().map { j, p in let t = Float(j) * 0.9 + Float(k) * 2.094; return p + V3(cosf(t) * 0.007, sinf(t) * 0.004, sinf(t * 2) * 0.004) }, { _ in lod == 0 ? 0.0082 : 0.014 }, 6, grey.toned(0.8 + 0.2 * Float(k)), closed: true) { _ in Skin(Bone.head) }
            }
            clay.turn([V2(0.0, -0.004), V2(0.012, -0.003), V2(0.012, 0.003), V2(0, 0.004)], at: c + V3(m * 0.017, 0, 0), M3(columns: (V3(0, 1, 0), V3(m, 0, 0), V3(0, 0, -m))), 12, brass, Skin(Bone.head))
        }
        hand(1, grip: 0.019, stuff: .skin(flesh), fat: 1.3)
        hand(-1, grip: 0.019, stuff: .skin(flesh), fat: 1.3)

        let k = Skin(Bone.weapon), up = matrix_identity_float3x3
        clay.tube((0...10).map { let t = Float($0) / 10; return V3(0.008 * sinf(t * 5), mix(-0.3, 0.76, t), 0) }, { 0.0195 - 0.003 * sinf($0 * .pi) }, 10, .wood(0x4C3727)) { _ in k }
        grip(-0.12, 0.14, 0.017, dark)
        clay.turn([V2(0, -0.33), V2(0.02, -0.325), V2(0.027, -0.3), V2(0.02, -0.285)], at: .zero, up, 12, iron, k)
        clay.block(V3(-0.055, 0.68, 0), V3(0.055, 0.032, 0.03), up, iron, k)
        clay.block(V3(0, 0.68, 0), V3(0.03, 0.046, 0.031), up, iron.toned(0.8), k)
        clay.blade([V2(0.02, 0.63), V2(0.02, 0.65), V2(0.02, 0.68), V2(0.02, 0.71), V2(0.02, 0.73)], [V2(0.12, 0.49), V2(0.165, 0.58), V2(0.178, 0.67), V2(0.17, 0.75), V2(0.14, 0.81)], [0.016, 0.02, 0.022, 0.02, 0.016], .ore(0x8E9494, 0.3), k, ridge: 0.1)
        clay.turn([V2(0.021, 0.73), V2(0.026, 0.735), V2(0.024, 0.775), V2(0, 0.785)], at: .zero, up, 12, brass, k)
        door(iron.toned(1.1), iron, dark)
    }

    func venn() {
        rig.wide = 0.226
        let hide = Stuff.hide(0x33271F, 0.74), soot = Stuff.ore(0x3C3938, 0.46, 0.85), iron = Stuff.ore(0x5A5652, 0.45), dark = Stuff.hide(0x271C15)
        kit[Mat.cloth] = hide; kit[Mat.sleeve] = hide.toned(0.85); kit[Mat.fore] = dark; kit[Mat.legs] = .hide(0x33281F, 0.75)
        kit[Mat.boot] = .hide(0x241A14); kit[Mat.trim] = soot; kit[Mat.sole] = .hide(0x100D0B)
        figure(bulk: 1.26, belly: 1.04, pad: 0.012, limb: 1.22, gather: 0.95)
        castBody()
        let chest: (V3) -> Skin = { p in self.bind(p) }
        plate(16, 12, thick: 0.007, soot, chest) { u, v in
            let y = mix(1.415, 1.075, v), a = (u - 0.5) * mix(1.7, 2.5, step(0, 0.35, v)) * mix(1, 0.8, step(0.6, 1, v))
            let d = V3(sinf(a), 0, -cosf(a)), q = self.body.land(V3(0, y, 0), d, from: 0.24).0
            let keel = expf(-a * a * 30) * 0.012
            return q + d * (0.012 + keel) - V3(0, 0.03 * a * a * v, 0)
        }
        for (i, y) in [Float(1.1), 1.055].enumerated() {
            plate(14, 2, thick: 0.006, soot.toned(0.85), chest) { u, v in
                let a = (u - 0.5) * 2.1, d = V3(sinf(a), 0, -cosf(a))
                return self.body.land(V3(0, y - v * 0.055, 0), d, from: 0.24).0 + d * (0.01 + Float(1 - i) * 0.004 + v * 0.005)
            }
        }
        if lod < 2 { for m in [Float(1), -1] { for y in [Float(1.36), 1.24, 1.13, 1.05] { let d = unit(V3(m * 0.75, 0, -0.65)), q = body.land(V3(0, y, 0), d, from: 0.24).0; clay.stud(q + d * 0.018, d, 0.009, iron, bind(q)) } } }
        dome(1, V3(0.108, 0.115, 0.122), drop: 0.045, soot, layers: 4)
        dome(-1, V3(0.108, 0.115, 0.122), drop: 0.045, soot, layers: 3)
        skirt(top: 0.985, bottom: 0.46, flare: V2(0.075, 0.09), open: 0.12, turns: 5, fold: 0.012, thick: 0.01, stuff: hide) { p, _, _, s in s.tinted(hex(0x0E0B0A), step(0.5, 0.75, noise(p * 9)) * 0.7) }
        for m in [Float(1), -1] {
            for i in 0..<3 {
                plate(8, 4, thick: 0.006, soot.toned(1 - Float(i) * 0.08), { p in self.drape(p, (0.985 - p.y) / 0.5) }) { u, v in
                    let y = 0.985 - Float(i) * 0.088 - v * 0.105, a = m * 0.85 + (u - 0.5) * 1.15, d = V3(sinf(a), 0, -cosf(a))
                    let q = self.body.land(V3(0, 0.985, 0), d, from: 0.35).0
                    return V3(q.x, y, q.z) + d * (0.03 + 0.085 * powf(max(0, 0.985 - y) / 0.52, 0.86) + v * 0.012 + Float(2 - i) * 0.002)
                }
            }
            let bone = m > 0 ? Bone.shinR : Bone.shinL
            plate(8, 8, thick: 0.006, soot, { _ in Skin(bone) }) { u, v in
                let a = (u - 0.5) * 2.5, y = mix(0.475, 0.13, v)
                let r: Float = mix(0.078, 0.062, v) + 0.006 * sinf(v * .pi)
                return V3(m * 0.103 + sinf(a) * r, y, 0.013 - cosf(a) * (r + 0.004 * expf(-a * a * 8)))
            }
            plate(7, 5, thick: 0.007, soot.toned(1.1), { _ in Skin(bone, m > 0 ? Bone.thighR : Bone.thighL, bone, 0.6, 0.4) }) { u, v in
                let a = (u - 0.5) * 2.4, b = (v - 0.5) * 2.0
                return V3(m * 0.1, 0.505, 0) + V3(sinf(a) * cosf(b) * 0.074, -sinf(b) * 0.066, -cosf(a) * cosf(b) * 0.088)
            }
        }
        belt(1.0, 0.055, dark, buckle: iron, grow: 0.012, thick: 0.009)
        sash(1, 0.04, dark, grow: 0.022)
        collar(1.45, 1.53, 0.09, 0.084, open: 0.35, stuff: dark, thick: 0.012)
        pouch(V3(-0.13, 0.93, 0.115), unit(V3(-0.6, 0, 0.8)), V3(0.05, 0.05, 0.03), dark.toned(1.4), metal: iron, skin: Skin(Bone.pelvis, Bone.skirt + 3, Bone.pelvis, 0.8, 0.2))
        for (i, x) in [Float(0.1), 0.135].enumerated() {
            let q = body.land(V3(x, 0.97, 0), V3(0.3, 0, 0.95), from: 0.3).0 + V3(0, -0.02, 0.025)
            clay.tube([q + V3(0, 0.05, 0), q, q + V3(0.01, -0.15, 0.03)], { _ in 0.006 }, 6, iron.toned(0.8 + Float(i) * 0.3)) { _ in Skin(Bone.pelvis, Bone.skirt + 2, Bone.pelvis, 0.6, 0.4) }
        }

        let flesh = hex(0x51493A)
        face = Face(width: 1.08, size: 1.05, jaw: 1.5, chin: 1.3, nose: 0.84, bridge: -0.004, wing: 1.55, lips: 1.25, brow: 1.7, cheek: 1.3, age: 0.75, gaunt: 0.3, open: 0.7, tilt: 0.1, neck: 1.42, skew: -0.0014, skin: flesh, lip: hex(0x4C413C), flush: 0.12, iris: hex(0x8A6A2C), browHair: 0x1C1816, browThick: 0.7, ear: 0.55, tusk: 1.0, lump: 0.22)
        let hair = Stuff.hair(0x262120)
        kit[Mat.hair] = hair
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let soot = step(0.45, 0.75, noise(p * V3(28, 40, 28) + 11) * 0.6 + noise(p * 95) * 0.4 + abs(q.x) * 1.2)
            let burn = step(0.02, 0.05, q.x + (noise(p * 45) - 0.5) * 0.03) * step(-0.09, -0.03, q.y) * step(0.05, 0.02, q.y)
            var r = s.tinted(hex(0x1D1A18), soot * 0.3).tinted(hex(0x6E4A3E), burn * 0.5)
            r.rough += soot * 0.12 - burn * 0.14
            return r
        }, hair: { p, n in roots.append((p, n)) }, build: { f in
            f.egg(self.h(0, 0.06, -0.035), V3(0.042, 0.066, 0.092), 0.004, Mat.hair)
            f.egg(self.h(0, -0.01, -0.095), V3(0.036, 0.05, 0.03), 0.01, Mat.hair)
        }, bump: { p in (noise(p * 120) - 0.5) * 0.0026 * step(0.018, 0.045, p.x) * step(1.69, 1.655, p.y) * step(1.54, 1.58, p.y) })
        locks(roots, 3200, length: 0.05, width: 0.0008, hair, lay: 0.94) { p in V3(-p.x * 3, 0.1, 1) }
        let tail = h(0, 0.0, -0.13)
        for k in 0..<3 { clay.tube((0...16).map { let t = Float($0) * 0.8 + Float(k) * 2.094, v = Float($0) / 16; return tail + V3(sinf(t) * 0.011, -v * 0.24, 0.012 + 0.02 * v + sinf(t * 2) * 0.006) }, { 0.0105 - 0.005 * $0 }, 5, hair.toned(1 + 0.3 * Float(k))) { p in let t = step(1.62, 1.5, p.y); return Skin(Bone.head, Bone.neck, Bone.chest, 1 - t, t * 0.3) } }
        for i in 0..<3 { let q = [V3(0.0785, -0.043, -0.0125), V3(0.0835, -0.0215, -0.0235), V3(0.0885, -0.0045, -0.0295)][i]; clay.link(h(q.x, q.y, q.z), V3(0, 1, 0), unit(V3(0.6, 0, 0.8)), length: 0.0075, width: 0.0065, wire: 0.0017, iron, Skin(Bone.head)) }
        let glove = Stuff.hide(0x3B2A1D, 0.7)
        for side in [Float(1), -1] { hand(side, grip: 0.0165, stuff: glove, fat: 1.34, nails: false) }
        cuffs(glove.toned(0.85), 0.058, length: 0.1, flare: -0.004)

        let k = Skin(Bone.weapon)
        clay.tube((0...6).map { V3(0, mix(-0.2, 0.2, Float($0) / 6), 0) }, { _ in 0.0165 }, 10, .wood(0x3A2A1E)) { _ in k }
        grip(-0.17, 0.12, 0.0155, dark)
        clay.turn([V2(0, -0.235), V2(0.016, -0.232), V2(0.026, -0.215), V2(0.024, -0.195), V2(0.0175, -0.185)], at: .zero, matrix_identity_float3x3, 12, iron, k)
        clay.turn([V2(0.0175, 0.13), V2(0.024, 0.135), V2(0.024, 0.19), V2(0.02, 0.215), V2(0, 0.22)], at: .zero, matrix_identity_float3x3, 12, soot, k)
        clay.link(V3(0, 0.235, 0), V3(0, 1, 0), V3(1, 0, 0), length: 0.024, width: 0.016, wire: 0.0045, iron, k)
        chain(9, soot.toned(0.9), hot: false, width: 0.0125, wire: 0.0046, length: 0.066)
        let m = Skin(Bone.maul)
        clay.link(V3(0, 0.01, 0), V3(0, 1, 0), V3(1, 0, 0), length: 0.025, width: 0.018, wire: 0.0055, soot, m)
        let side = M3(columns: (V3(0, 1, 0), V3(1, 0, 0), V3(0, 0, -1)))
        let ember: (Int, Int) -> Stuff = { i, j in
            let rough = hash(Int32(i), Int32(j), 3)
            let heat: Float = [0.16, 0.3, 0.16, 0.05, 0.0, 0.05, 0.16, 0.3, 0.16][min(8, i)] * (0.6 + 0.8 * rough)
            var s = soot
            s.tint = soot.tint * (0.7 + 0.9 * heat + 0.4 * rough)
            s.wear = heat * 2.6
            s.rough = 0.5
            return s
        }
        clay.turn([V2(0, -0.118), V2(0.062, -0.118), V2(0.073, -0.105), V2(0.073, -0.062), V2(0.058, -0.045), V2(0.058, 0.045), V2(0.073, 0.062), V2(0.073, 0.105), V2(0.062, 0.118), V2(0, 0.118)], at: V3(0, 0.095, 0), side, 16, soot, m, paint: ember)
        clay.turn([V2(0.061, -0.034), V2(0.069, -0.03), V2(0.069, 0.03), V2(0.061, 0.034)], at: V3(0, 0.095, 0), side, 16, iron, m)
        clay.turn([V2(0.022, 0.018), V2(0.026, 0.022), V2(0.026, 0.045), V2(0.02, 0.05)], at: .zero, matrix_identity_float3x3, 10, iron, m)
    }
    func rusk() {
        rig.wide = 0.214
        let hide = Stuff.hide(0x40352B, 0.8), pale = Stuff.hide(0x6A5C4A, 0.85), dark = Stuff.hide(0x231B15), iron = Stuff.ore(0x55534F, 0.5)
        kit[Mat.cloth] = hide; kit[Mat.sleeve] = .skin(hex(0x514F44)); kit[Mat.fore] = pale; kit[Mat.legs] = .cloth(0x35312B)
        kit[Mat.boot] = pale.toned(0.7); kit[Mat.trim] = dark; kit[Mat.sole] = .hide(0x100D0B)
        figure(bulk: 1.12, belly: 1.14, pad: 0.008, limb: 1.12, gather: 0.9)
        let fold = body.bump
        body.bump = { p in (fold?(p) ?? 0) + (abs(p.x) > 0.24 && p.y > 0.8 ? max(0, noise(p * 44) - 0.5) * 0.008 : 0) }
        castBody { p, _, m, s in m == Mat.sleeve ? s.toned(0.7 + 0.6 * noise(p * 36)) : (m == Mat.fore && abs(sinf(simd_dot(p, V3(9, 60, 14)))) < 0.22 ? s.toned(0.45) : s) }
        skirt(top: 0.985, bottom: 0.44, flare: V2(0.1, 0.09), open: 0.1, turns: 5, fold: 0.016, thick: 0.012, ragged: 0.11, back: 0.02, stuff: hide) { p, _, _, s in s.tinted(hex(0x6A5C4A), step(0.5, 0.62, noise(p * V3(7, 5, 7) + 3)) * 0.6) }
        for m in [Float(1), -1] { sash(m, 0.05, dark, grow: 0.01 + 0.006 * m) }
        capelet([V2(0.1, 1.53), V2(0.18, 1.54), V2(0.255, 1.5), V2(0.31, 1.42), V2(0.325, 1.32), V2(0.33, 1.22)], [V2(0.1, 1.5), V2(0.13, 1.46), V2(0.16, 1.41), V2(0.18, 1.35), V2(0.19, 1.29), V2(0.196, 1.22)], open: 0.6, stuff: .hide(0x4A4036, 0.9), thick: 0.016, fold: 0.024, turns: 6)
        pelt(1.24, 1.5, 1500, 0.05, .hair(0x5A5046), grow: 0.045, open: 0.7)
        collar(1.45, 1.525, 0.094, 0.088, open: 0.16, stuff: hide.toned(0.8), thick: 0.012)
        belt(1.0, 0.075, dark, buckle: iron, grow: 0.012, thick: 0.01)
        hipChain(iron, dark)
        let ring = Skin(Bone.pelvis, Bone.skirt, Bone.skirt + 1, 0.6, 0.25), hang = V3(0.13, 0.94, -0.17)
        clay.link(hang, V3(0, 1, 0), V3(1, 0, 0), length: 0.04, width: 0.036, wire: 0.005, iron, ring)
        for i in 0..<5 {
            let x = (Float(i) - 2) * 0.014, long = 0.1 + 0.03 * Float((i * 3) % 4), o = hang + V3(x, -0.035, -0.004 * Float(i % 2))
            clay.tube([o, o + V3(x * 0.6, -long, 0)], { _ in 0.0048 }, 6, iron.toned(0.7 + 0.15 * Float(i))) { _ in ring }
            clay.block(o + V3(x * 0.6 + 0.012, -long + 0.012, 0), V3(0.012, 0.011, 0.0035), matrix_identity_float3x3, iron.toned(0.8), ring)
        }

        let flesh = hex(0x57564A)
        face = Face(width: 1.0, size: 1.04, jaw: 1.18, chin: 1.45, nose: 1.5, bridge: 0.002, wing: 1.5, lips: 0.8, brow: 1.65, cheek: 1.25, age: 1.3, gaunt: 1.2, open: 0.66, tilt: -0.08, neck: 1.2, skew: 0.0022, skin: flesh, lip: hex(0x54504B), flush: 0.08, iris: hex(0x9A9A90), browHair: 0x3A3733, browThick: 0.5, ear: 0.35, tusk: 0.45, hook: 0.7, lump: 0.5)
        let hair = Stuff.hair(0x4C4842)
        kit[Mat.hair] = hair.toned(0.7)
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let moss = step(0.6, 0.78, noise(p * 30 + 8)) * step(0.0, 0.05, q.y + abs(q.x) * 0.5), raw = step(0.66, 0.8, noise(p * 52 + 2))
            return s.tinted(hex(0x55563F), moss * 0.5).tinted(hex(0x7E5F55), raw * 0.35)
        }, hair: { p, n in roots.append((p, n)) }, build: { f in f.egg(self.h(0, 0.005, -0.07), V3(0.074, 0.05, 0.05) * self.face.size, 0.006, Mat.hair) })
        locks(roots, 1500, length: 0.11, width: 0.0009, hair, droop: V3(0, -0.8, 0), lay: 0.7) { p in V3(p.x * 5, -1, 0.3) }
        hand(1, grip: 0.0165, stuff: .skin(flesh * 0.9), fat: 1.24)
        hand(-1, grip: 0.0165, stuff: .skin(flesh * 0.9), fat: 1.24)

        let k = Skin(Bone.weapon)
        clay.tube((0...14).map { V3(0.005 * sinf(Float($0) * 0.8), mix(-0.8, 1.16, Float($0) / 14), 0.004 * cosf(Float($0) * 1.1)) }, { 0.0195 - 0.004 * $0 }, 9, .wood(0x3F3226)) { _ in k }
        grip(-0.1, 0.1, 0.0165, dark)
        grip(0.34, 0.56, 0.0155, dark)
        for y in [Float(-0.74), 0.9, 1.02] { clay.turn([V2(0.016, y), V2(0.023, y + 0.005), V2(0.023, y + 0.03), V2(0.016, y + 0.035)], at: .zero, matrix_identity_float3x3, 10, iron, k) }
        clay.link(V3(0, -0.81, 0), V3(0, 1, 0), V3(1, 0, 0), length: 0.032, width: 0.024, wire: 0.005, iron, k)
        clay.tube(curve([V3(0, 1.12, 0), V3(0.004, 1.22, 0), V3(0.045, 1.31, 0), V3(0.11, 1.31, 0), V3(0.135, 1.24, 0), V3(0.11, 1.18, 0)], lod == 0 ? 6 : 2), { 0.0145 - 0.0125 * powf($0, 1.4) }, 8, iron) { _ in k }
        clay.tube([V3(0, 1.12, 0), V3(-0.004, 1.28, 0), V3(-0.01, 1.44, 0)], { 0.013 * (1 - 0.95 * $0) }, 8, iron.toned(1.2)) { _ in k }
        chain(Bone.links, iron.toned(0.7), width: 0.012, wire: 0.0042, length: 0.1)
    }

    func coil() {
        rig.wide = 0.166
        let coat = Stuff.cloth(0x4A3D30), linen = Stuff.cloth(0xA0937A), dark = Stuff.hide(0x3C2A1D), brass = Stuff.ore(0x75613F, 0.45), iron = Stuff.ore(0x5E6264, 0.42), thread = Stuff.cloth(0xB9A784)
        kit[Mat.cloth] = coat; kit[Mat.sleeve] = coat; kit[Mat.fore] = coat; kit[Mat.legs] = .cloth(0x3B3A36)
        kit[Mat.boot] = .hide(0x35261B); kit[Mat.trim] = .hide(0x4D3826); kit[Mat.sole] = .hide(0x14100D)
        figure(bulk: 0.92, pad: 0.012, limb: 0.9, gather: 1.35)
        castBody { p, _, m, s in m == Mat.cloth && p.z < 0 && abs(p.x) < 0.035 + (p.y - 1.1) * 0.13 && p.y > 1.0 ? (p.y > 1.42 ? linen : Stuff.hide(0x55402C)) : s }
        let patches = [0x7C4B34, 0x46535A, 0x8A7A55, 0x54603F]
        skirt(top: 0.985, bottom: 0.27, flare: V2(0.105, 0.105), open: 0.2, turns: 7, fold: 0.018, ragged: 0.05, back: 0.03, stuff: coat) { _, u, v, s in
            let spots: [(Float, Float, Float, Float, Int)] = [(0.1, 0.5, 0.045, 0.1, 0), (0.31, 0.72, 0.04, 0.12, 1), (0.55, 0.38, 0.05, 0.09, 2), (0.74, 0.8, 0.045, 0.1, 3), (0.9, 0.55, 0.035, 0.13, 1)]
            for q in spots {
                let a = abs(u - q.0) / q.2, b = abs(v - q.1) / q.3
                if max(a, b) < 1 { return max(a, b) > 0.82 ? s.tinted(hex(0xB9A784), 0.45) : s.tinted(hex(patches[q.4]), 0.85) }
            }
            return s
        }
        for (i, q) in [(V3(0, 1.24, 0), V3(-0.55, 0, -0.83), V2(0.04, 0.045)), (V3(0, 1.32, 0), V3(0.35, 0, 0.93), V2(0.055, 0.06)), (V3(0, 1.1, 0), V3(0.9, 0, 0.4), V2(0.035, 0.05)), (V3(0, 1.13, 0), V3(-0.5, 0, 0.86), V2(0.05, 0.04))].enumerated() {
            let hit = body.land(q.0, unit(q.1), from: 0.24)
            patch(hit.0, hit.1, q.2, Float(i) * 0.35 - 0.3, .cloth(patches[i]), stitch: thread)
        }
        for m in [Float(1), -1] {
            let q = rig.elbow(m), out = unit(V3(m * Rig.armDown, Rig.armOut, 0) * 0.5 + V3(0, 0, 0.85))
            let hit = body.land(q, out, from: 0.14)
            patch(hit.0, hit.1, V2(0.03, 0.042), m * 0.7, .hide(0x5A3F29), stitch: thread)
            let lapel = (0...8).map { i -> V3 in
                let y = 1.45 - Float(i) * 0.055, q = self.body.land(V3(0, y, 0.01), unit(V3(m * (0.05 + (y - 1.1) * 0.14), 0, -0.11)), from: 0.3)
                return q.0 + q.1 * 0.004
            }
            clay.sheet(3, lod == 0 ? 12 : 5, thick: 0.005, skin: { p, _, _ in self.bind(p) }, paint: { p, _, _ in coat.toned(0.6 + 0.3 * noise(p * 30)).worn(0.3) }) { u, v in
                let t = v * 8, i = min(7, Int(t)), c = mix(lapel[i], lapel[i + 1], t - Float(i))
                let wide = 0.042 * powf(1 - v, 0.6) + 0.01
                return c + V3((u - 0.35) * wide * 1.3, 0, -0.004 + (m > 0 ? u : 1 - u) * 0.004 + abs(c.x + (u - 0.35) * wide) * 0.08)
            }
        }
        belt(1.0, 0.036, dark, buckle: brass)
        sash(1, 0.032, dark, grow: 0.006)
        sash(-1, 0.032, dark.toned(1.3), grow: 0.011)
        collar(1.45, 1.525, 0.08, 0.09, open: 0.42, stuff: coat.toned(0.75), thick: 0.008)
        cuffs(coat.toned(0.7), 0.041, length: 0.05)
        let hipR = Skin(Bone.pelvis, Bone.skirt + 1, Bone.pelvis, 0.65, 0.35)
        pouch(V3(0.195, 0.86, 0.02), unit(V3(1, 0, 0.1)), V3(0.082, 0.075, 0.036), dark.toned(1.5), metal: brass, skin: hipR)
        fuses(V3(0.225, 0.93, 0.01), hipR, thread)
        let l = Skin(Bone.charm)
        pouch(V3(0.036, -0.09, 0), V3(-1, 0, 0), V3(0.078, 0.08, 0.036), .cloth(0x7A6A4C), metal: brass, skin: l)
        fuses(V3(0, -0.015, 0), l, thread)
        clay.tube(curve([V3(0.01, 0.0, -0.06), V3(0.03, 0.045, 0), V3(0.01, 0, 0.06)], 4), { _ in 0.007 }, 5, dark, flat: 0.5) { _ in l }
        for i in 0..<4 {
            let base = V3(0.1 - Float(i) * 0.024, 0.92 + Float(i % 2) * 0.03, 0.135 + Float(i % 2) * 0.015), dir = unit(V3(-0.27, 1, 0.03 + Float(i) * 0.012))
            let n = lod == 2 ? 1 : 8
            for j in 0..<n {
                let a = Float(j) / Float(n) * 0.72, b = Float(j + 1) / Float(n) * 0.72
                clay.tube([base + dir * a, base + dir * b], { _ in i == 1 ? 0.0075 : 0.006 }, 6, i == 1 ? brass : (j % 2 == 0 ? .wood(0xA88A56) : .wood(0x6E2F22))) { _ in Skin(Bone.chest, Bone.spine, Bone.spine, 0.8, 0.2) }
            }
        }

        let flesh = hex(0x6B5F42)
        face = Face(width: 0.98, size: 1.32, jaw: 0.72, chin: 0.72, nose: 1.62, bridge: 0.004, wing: 1.1, lips: 0.72, brow: 1.1, cheek: 1.25, age: 1.0, gaunt: 1.1, open: 1.08, tilt: 0.12, neck: 0.72, skew: 0.0012, skin: flesh, lip: hex(0x5F4C3A), flush: 0.45, iris: hex(0xA8842E), browHair: 0x2E2820, browThick: 0.6, ear: 2.1, hook: 0.9, lump: 0.15)
        let dark2 = Stuff.hair(0x37302A)
        kit[Mat.hair] = dark2
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s }
            let powder = step(0.52, 0.76, noise(p * 60) * 0.5 + noise(p * 190) * 0.5) * step(0.02, 0.05, q.z)
            let blotch = step(0.55, 0.75, noise(p * 24 + 9))
            return s.tinted(hex(0x5A5236), blotch * 0.45).tinted(hex(0x1E1B19), powder * 0.4)
        }, hair: { p, n in roots.append((p, n)) }, build: { f in f.egg(self.h(0, 0.055, -0.05), V3(0.05, 0.055, 0.055) * self.face.size, 0.006, Mat.hair) })
        locks(roots, 1500, length: 0.045, width: 0.0008, dark2, lay: 0.55) { p in V3(p.x * 6, 0.3, 0.8) }
        spectacles(brass)
        for side in [Float(1), -1] {
            hand(side, grip: 0.018, stuff: .skin(flesh * 0.95), fat: 0.94) { p, n, s in
                let q = simd_dot(p - self.rig.wrist(side), self.rig.arm(side))
                return q < 0.088 ? Stuff.hide(0x4B3524).toned(0.8 + 0.4 * noise(p * 80)) : s
            }
        }
        arbalest(iron, brass, dark)
    }
    func ashe() {
        rig.wide = 0.178
        let flesh = hex(0xA87660)
        let cloth = Stuff.cloth(0x5C4536), ash = Stuff.cloth(0x8B8880), band = Stuff.cloth(0x9C917B), dark = Stuff.hide(0x3A2B1F), iron = Stuff.ore(0x7A7F80, 0.34), hemp = Stuff.cloth(0xA58D62)
        kit[Mat.cloth] = cloth; kit[Mat.sleeve] = .skin(flesh); kit[Mat.fore] = band; kit[Mat.legs] = .cloth(0x393B34); kit[Mat.boot] = band.toned(0.8); kit[Mat.trim] = dark; kit[Mat.sole] = dark.toned(0.4)
        figure(bulk: 0.97, belly: 0.98, pad: 0.008, limb: 1.02, gather: 1.0)
        let fold = body.bump, r = rig
        func turns(_ v: Float) -> Float {
            let f = v - v.rounded(.down)
            return f < 0.86 ? 0.0032 * (0.45 + 0.55 * f) : -0.0022
        }
        body.bump = { p in
            var d = fold?(p) ?? 0
            for side in [Float(1), -1] where p.x * side > 0 {
                let e = p - r.elbow(side), t = simd_dot(e, r.arm(side))
                if t > 0.015 && t < 0.25 && p.y > 0.8 { d = turns(t * 38 + p.z * 9 * side + atan2f(p.z, e.y) * 0.16) }
                if p.y < 0.43 && p.y > 0.1 { d = turns(p.y * 30 + (p.x - side * 0.1) * 6 + p.z * 5) }
            }
            return d
        }
        castBody { p, n, m, s in
            if m == Mat.fore || m == Mat.boot { return s.toned(0.75 + 0.5 * noise(V3(3, p.y * 22, 1))).tinted(hex(0x35312B), step(0.5, 0.8, noise(p * 14)) * 0.5) }
            return s
        }
        skirt(top: 0.985, bottom: 0.66, flare: V2(0.05, 0.05), open: 0.0, turns: 9, fold: 0.013, ragged: 0.1, stuff: cloth.toned(0.85))
        capelet([V2(0.072, 1.5), V2(0.14, 1.495), V2(0.2, 1.478), V2(0.242, 1.43), V2(0.262, 1.36), V2(0.272, 1.29)], [V2(0.076, 1.475), V2(0.098, 1.445), V2(0.118, 1.4), V2(0.132, 1.35), V2(0.142, 1.29), V2(0.148, 1.22)], open: 0.0, stuff: ash, fold: 0.013, turns: 9)
        belt(1.0, 0.034, dark, buckle: iron)
        coilRope(hemp)
        for i in 0..<4 {
            let a = 1.15 + Float(i) * 0.2, d = V3(sinf(a), 0, -cosf(a)), q = body.land(V3(0, 0.975, 0), d, from: 0.3).0 + d * 0.026
            clay.blade([V2(-0.0055, 0), V2(-0.0055, -0.08), V2(0, -0.15)], [V2(0.0055, 0), V2(0.0055, -0.08), V2(0.0003, -0.1502)], [0.0055, 0.005, 0.0004], iron, Skin(Bone.pelvis, Bone.skirt + 1, Bone.skirt, 0.7, 0.2), at: q, ridge: 0.5)
            clay.link(q + V3(0, 0.014, 0), V3(0, 1, 0), V3(cosf(a), 0, sinf(a)), length: 0.016, width: 0.012, wire: 0.0033, iron.toned(0.8), Skin(Bone.pelvis, Bone.skirt + 1, Bone.skirt, 0.7, 0.2))
        }
        for m in [Float(1), -1] {
            let bone = m > 0 ? Bone.toeR : Bone.toeL, foot = m > 0 ? Bone.footR : Bone.footL
            for x in [Float(-0.022), 0.0, 0.022] {
                clay.tube([V3(m * 0.107 + x, 0.03, -0.165), V3(m * 0.107 + x * 1.1, 0.018, -0.205), V3(m * 0.107 + x * 1.1, 0.004, -0.222)], { 0.0058 * (1 - 0.85 * $0) }, 5, iron) { _ in Skin(bone) }
            }
            clay.tube(curve([V3(m * 0.155, 0.03, -0.05), V3(m * 0.12, 0.085, -0.075), V3(m * 0.09, 0.085, -0.075), V3(m * 0.055, 0.03, -0.05)], 4), { _ in 0.008 }, 5, dark, flat: 0.4) { _ in Skin(foot) }
            pouch(V3(m * -0.07, 0.945, 0.12), V3(m * -0.2, 0, 1), V3(0.034, 0.034, 0.02), dark.toned(1.4), metal: iron, skin: Skin(Bone.pelvis))
        }

        face = Face(width: 0.99, jaw: 0.94, chin: 0.92, nose: 1.02, bridge: 0.002, wing: 1.04, lips: 1.05, brow: 0.75, cheek: 1.25, age: 0.5, gaunt: 0.5, open: 0.84, tilt: 0.06, neck: 0.94, skew: -0.001, skin: flesh, lip: hex(0x85493F), flush: 1.0, iris: hex(0x4F6470), browHair: 0x3B2418, browThick: 0.95)
        let hair = Stuff.hair(0x4A2E20)
        kit[Mat.hair] = hair.toned(0.7)
        var roots: [(V3, V3)] = []
        castHead(paint: { p, q, _, m, s in
            guard m == Mat.skin else { return s.tinted(hex(0x6A5A44), step(0.5, 0.75, noise(p * 40)) * 0.5) }
            let rough = (noise(p * 90) - 0.5) * 0.006
            var fingers: Float = 0
            for i in 0..<3 { fingers = max(fingers, step(0.0052, 0.0036, abs(q.x - 0.024 - Float(i) * 0.0135 + (q.y + 0.02) * 0.12 + rough))) }
            fingers *= step(-0.085 , -0.07, q.y + rough) * step(-0.006, -0.014, q.y + rough)
            let freckle = step(0.7, 0.82, noise(p * 260)) * step(0.03, 0.0, q.y)
            return s.toned(1 - freckle * 0.28).tinted(hex(0x7C5A2C), fingers * 0.42 * (0.6 + 0.5 * noise(p * 230)))
        }, hair: { p, n in roots.append((p, n)) }, build: { f in
            self.crop(f, 0.012, 0.052)
            f.egg(self.h(0, -0.03, -0.095), V3(0.078, 0.085, 0.04), 0.02, Mat.hair)
        }, bump: { p in (noise(p * V3(110, 30, 60)) - 0.5) * 0.008 * max(self.tress(p), step(0.03, 0.05, p.z)) })
        locks(roots, 5200, length: 0.075, width: 0.0009, hair, droop: V3(0, -0.7, 0), lay: 0.8) { p in V3(p.x * 6, -0.6, 0.8) }
        for i in 0..<9 {
            let a = (Float(i) - 4) / 4, start = h(a * 0.07, 0.005 - abs(a) * 0.01, -0.105 + abs(a) * 0.07)
            clay.tube(curve([start, start + V3(a * 0.03, -0.08, 0.03), start + V3(a * 0.05, -0.19, 0.045 - abs(a) * 0.03), start + V3(a * 0.06, -0.29 - 0.03 * sinf(Float(i) * 2.3), 0.05 - abs(a) * 0.04)], lod == 0 ? 6 : 2), { 0.013 * (1 - 0.6 * $0) * (1 + 0.15 * sinf($0 * 60)) }, 7, hair.toned(0.8 + 0.07 * Float(i)).tinted(hex(0x7A6A50), 0.3)) { p in let t = step(1.64, 1.48, p.y); return Skin(Bone.head, Bone.tail, Bone.chest, 1 - t, t * 0.4) }
        }
        capelet([V2(0.095, 1.525), V2(0.17, 1.53), V2(0.236, 1.505), V2(0.28, 1.44), V2(0.3, 1.34), V2(0.31, 1.24)], [V2(0.092, 1.5), V2(0.118, 1.46), V2(0.142, 1.41), V2(0.16, 1.35), V2(0.17, 1.28), V2(0.178, 1.2)], open: 0.5, stuff: .hide(0x6E6250, 0.95), thick: 0.016, fold: 0.018, turns: 7)
        pelt(1.27, 1.5, 1700, 0.045, .hair(0x857860), grow: 0.04, open: 0.55)
        clay.tube(curve([V3(-0.09, 1.4, -0.135), V3(0, 1.385, -0.16), V3(0.09, 1.4, -0.135)], 4), { _ in 0.007 }, 6, .wood(0x9A8A6A)) { self.bind($0) }
        for side in [Float(1), -1] {
            hand(side, grip: 0.0155, stuff: .skin(flesh * 0.92), fat: 1.0) { p, _, s in
                let q = simd_dot(p - self.rig.wrist(side), self.rig.arm(side))
                return q < 0.072 ? band.toned(sinf(q * 380 + p.z * 60) > -0.75 ? 0.95 : 0.4) : s.tinted(hex(0x7D7A74), 0.3 * noise(p * 70))
            }
        }
        for k in [Skin(Bone.weapon), Skin(Bone.off)] { hook(k, dark, iron) }
    }
    func lantern(_ brass: Stuff, _ iron: Stuff, _ l: Skin) {
        let up = matrix_identity_float3x3
        clay.link(V3(0, -0.015, 0), V3(0, 1, 0), V3(1, 0, 0), length: 0.02, width: 0.016, wire: 0.003, iron, l)
        clay.turn([V2(0.082, -0.125), V2(0.094, -0.118), V2(0.084, -0.1), V2(0.045, -0.068), V2(0.034, -0.062), V2(0.034, -0.048), V2(0.022, -0.036), V2(0, -0.03)], at: .zero, up, 12, brass, l) { i, _ in brass.toned(i == 4 ? 0.5 : 1).worn(i < 2 ? 0.9 : 0.1) }
        clay.turn([V2(0, -0.345), V2(0.074, -0.345), V2(0.086, -0.335), V2(0.086, -0.315), V2(0.068, -0.305), V2(0, -0.305)], at: .zero, up, 12, brass, l)
        var glass = Stuff(tint: V3(0.9, 0.4, 0.1), rough: 0.16)
        glass.glow = 0.55
        clay.turn([V2(0.052, -0.305), V2(0.06, -0.27), V2(0.062, -0.215), V2(0.056, -0.15), V2(0.045, -0.122)], at: .zero, up, 18, glass, l) { i, _ in
            var g = glass
            g.glow = i == 1 || i == 2 ? 0.8 : 0.42
            return g
        }
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 * Float.pi, d = V3(cosf(a), 0, sinf(a))
            clay.tube([d * 0.077 + V3(0, -0.31, 0), d * 0.08 + V3(0, -0.21, 0), d * 0.077 + V3(0, -0.115, 0)], { _ in 0.0048 }, 5, brass.toned(0.8)) { _ in l }
        }
        if lod < 2 { for y in [Float(-0.25), -0.175] { clay.tube((0...12).map { V3(cosf(Float($0) / 6 * .pi) * 0.079, y, sinf(Float($0) / 6 * .pi) * 0.079) }, { _ in 0.0028 }, 4, brass, closed: true) { _ in l } } }
    }

    func fuses(_ p: V3, _ k: Skin, _ cord: Stuff) {
        guard lod < 2 else { return }
        for i in 0..<4 {
            let x = (Float(i) - 1.5) * 0.028, side: Float = p.x > 0.01 ? 1 : (k.a == 1 ? -1 : 1)
            let end = p + V3(side * (0.045 + 0.008 * Float(i % 2)), -0.045 - 0.02 * Float(i % 3), x * 1.3)
            clay.tube(curve([p + V3(0, -0.01, x), p + V3(side * 0.015, 0.03, x), p + V3(side * 0.04, 0.012, x * 1.2), end], 4), { _ in 0.0036 }, 5, cord) { _ in k }
            var tip = Stuff(tint: V3(0.5, 0.09, 0.03), rough: 0.8)
            tip.glow = 0
            clay.tube([end, end + V3(0, -0.014, 0)], { _ in 0.0048 }, 5, tip) { _ in k }
        }
    }

    func spectacles(_ metal: Stuff) {
        let k = Skin(Bone.head)
        for m in [Float(1), -1] {
            let c = h(m * 0.0325, -0.003, 0.0875)
            let n = lod == 0 ? 22 : 10
            clay.tube((0...n).map { let a = Float($0) / Float(n) * 2 * Float.pi; return c + V3(cosf(a) * 0.0205, sinf(a) * 0.0185, m * cosf(a) * 0.0045) }, { _ in 0.0013 }, 5, metal, closed: true) { _ in k }
            clay.tube(curve([c + V3(m * 0.0205, 0.004, 0.0045), h(m * 0.071, 0.002, 0.05), h(m * 0.0765, 0.002, 0.004), h(m * 0.0795, -0.008, -0.012)], 4), { _ in 0.0012 }, 5, metal) { _ in k }
        }
        clay.tube(curve([h(0.0125, 0.001, 0.0885), h(0, 0.0055, 0.0965), h(-0.0125, 0.001, 0.0885)], 4), { _ in 0.0013 }, 5, metal) { _ in k }
    }

    func arbalest(_ iron: Stuff, _ brass: Stuff, _ dark: Stuff) {
        let k = Skin(Bone.weapon), id = matrix_identity_float3x3, oak = Stuff.wood(0x5E3F28)
        clay.sheet(lod == 0 ? 12 : 6, lod == 0 ? 20 : 8, thick: 0.001, ring: true, skin: { _, _, _ in k }, paint: { p, _, _ in oak.toned(0.6 + 0.8 * noise(p * V3(60, 6, 60))) }) { u, v in
            let a = -u * 2 * Float.pi, y = mix(0.5, -0.36, v)
            let deep: Float = y < -0.1 ? mix(0.02, 0.046, step(-0.1, -0.32, y)) : mix(0.018, 0.027, step(0.02, 0.14, y)), wide: Float = y < 0.03 && y > -0.08 ? 0.016 : 0.021
            let q = V2(cosf(a), sinf(a)), e: Float = 0.6, end: Float = v == 0 || v == 1 ? 0.02 : 1
            let drop: Float = y < -0.1 ? -0.024 * step(-0.1, -0.32, y) : 0
            return V3((q.x < 0 ? -1 : 1) * powf(abs(q.x), e) * deep * end + drop, y, (q.y < 0 ? -1 : 1) * powf(abs(q.y), e) * wide * end)
        }
        clay.block(V3(0.027, 0.24, 0), V3(0.003, 0.25, 0.012), id, iron, k)
        clay.block(V3(0, 0.44, 0), V3(0.033, 0.028, 0.03), id, iron, k)
        for m in [Float(1), -1] {
            let path = curve([V3(0.012, 0.455, 0), V3(0.012, 0.462, m * 0.12), V3(0.012, 0.435, m * 0.25), V3(0.012, 0.37, m * 0.345)], lod == 0 ? 6 : 2)
            clay.tube(path, { 0.019 - 0.009 * $0 }, 8, iron.toned(1.25), flat: 0.55) { _ in k }
            clay.turn([V2(0.0, -0.012), V2(0.014, -0.01), V2(0.014, 0.01), V2(0, 0.012)], at: V3(0.012, 0.37, m * 0.345), id, 8, brass, k)
            let pull = Skin(Bone.off)
            clay.tube((0...6).map { V3(0.034, 0.37 * Float($0) / 6, m * 0.345 * Float($0) / 6) }, { _ in 0.0032 }, 4, .cloth(0xA39472)) { p in
                let t = 1 - abs(p.z) / 0.345
                return Skin(Bone.off, Bone.weapon, Bone.weapon, t, 1 - t)
            }
            _ = pull
            clay.turn([V2(0, -0.006), V2(0.036, -0.006), V2(0.038, 0), V2(0.036, 0.006), V2(0, 0.006)], at: V3(-0.004, -0.13, m * 0.036), M3(columns: (V3(1, 0, 0), V3(0, 0, m), V3(0, -m, 0))), 16, brass, k)
            clay.tube([V3(-0.004, -0.13, m * 0.04), V3(0.055 * m, -0.13, m * 0.046), V3(0.058 * m, -0.13, m * 0.05), V3(0.058 * m, -0.13, m * 0.1)], { $0 > 0.6 ? 0.01 : 0.006 }, 7, iron) { _ in k }
            clay.tube([V3(0.024, 0.02, m * 0.02), V3(0.0, -0.13, m * 0.026)], { _ in 0.003 }, 4, .cloth(0x8A7B5C)) { _ in k }
        }
        if lod == 0 { for m in [Float(1), -1] { for i in 0..<14 { let a = Float(i) / 14 * 2 * Float.pi; clay.block(V3(-0.004 + cosf(a) * 0.039, -0.13 + sinf(a) * 0.039, m * 0.036), V3(0.004, 0.0035, 0.005), spin(a, V3(0, 0, 1)), brass, k) } } }
        clay.tube([V3(-0.03, 0.03, 0), V3(-0.05, 0.0, 0), V3(-0.046, -0.06, 0)], { _ in 0.0045 }, 6, iron) { _ in k }
        clay.tube(curve([V3(0, 0.468, -0.02), V3(-0.01, 0.55, -0.045), V3(-0.01, 0.6, 0), V3(-0.01, 0.55, 0.045), V3(0, 0.468, 0.02)], 4), { _ in 0.007 }, 7, iron) { _ in k }
        let bolt = Skin(Bone.off)
        clay.tube([V3(0.036, 0.01, 0), V3(0.036, 0.4, 0)], { _ in 0.0062 }, 6, .wood(0x9A7B4C)) { _ in bolt }
        clay.blade([V2(-0.012, 0), V2(-0.013, 0.03), V2(0, 0.085)], [V2(0.012, 0), V2(0.013, 0.03), V2(0.0004, 0.0852)], [0.007, 0.007, 0.0005], iron.toned(1.4), bolt, at: V3(0.036, 0.4, 0), ridge: 0.5)
        for m in [Float(1), -1] { clay.block(V3(0.036, 0.07, m * 0.012), V3(0.0012, 0.04, 0.008), id, .cloth(0x9A4A30), bolt) }
        clay.block(V3(0.012, 0.51, 0), V3(0.012, 0.012, 0.02), id, iron, k)
    }

    func coilRope(_ hemp: Stuff) {
        let n = lod == 0 ? 54 : (lod == 1 ? 22 : 10)
        for i in 0..<(lod == 2 ? 2 : 5) {
            let lean: Float = 0.62 + Float(i) * 0.022, shift = (Float(i) - 2) * 0.0155
            let up = V3(sinf(lean), cosf(lean), 0), axis = V3(cosf(lean), -sinf(lean), 0)
            let path = (0...n).map { j -> V3 in
                let a = Float(j) / Float(n) * 2 * .pi
                let d = V3(0, 0, -1) * cosf(a) + up * sinf(a)
                let hit = self.body.land(V3(-0.01, 1.2, 0) + axis * shift, d, from: 0.5)
                let lift: Float = 0.024 + (i % 2 == 0 ? 0 : 0.009) + 0.012 * max(0, sinf(a))
                return hit.0 + d * lift + axis * (0.004 * sinf(a * 3 + Float(i)))
            }
            rope(path, 0.0085, hemp.toned(0.8 + Float(i) * 0.08), pitch: 0.05, closed: true) { self.bind($0) }
        }
        let q = body.land(V3(-0.02, 1.1, 0), unit(V3(-0.5, 0, -0.85)), from: 0.3).0 + V3(-0.022, 0, -0.035)
        let along = unit(V3(0.6, 0.75, 0))
        for i in 0..<(lod == 0 ? 5 : 1) {
            let c = q + along * Float(i) * 0.015, x = across(V3(0.8, -0.6, 0), along), y = simd_cross(along, x)
            clay.tube((0...12).map { let a = Float($0) / 6 * Float.pi; return c + x * cosf(a) * 0.045 + y * sinf(a) * 0.024 }, { _ in 0.0075 }, 5, hemp, closed: true) { self.bind($0) }
        }
    }

    func hook(_ k: Skin, _ dark: Stuff, _ iron: Stuff) {
        let steel = Stuff.ore(0x9AA1A2, 0.28), up = matrix_identity_float3x3
        clay.tube([V3(0, -0.075, 0), V3(0, 0, 0), V3(0, 0.075, 0)], { _ in 0.0135 }, 9, dark) { _ in k }
        if lod == 0 {
            let path = (0...70).map { i -> V3 in let a = Float(i) / 7 * 2 * Float.pi; return V3(cosf(a) * 0.0142, mix(-0.065, 0.065, Float(i) / 70), sinf(a) * 0.0142) }
            clay.tube(path, { _ in 0.005 }, 5, .cloth(0x9C917B), flat: 0.5) { _ in k }
        }
        clay.turn([V2(0, -0.1), V2(0.012, -0.098), V2(0.019, -0.085), V2(0.014, -0.07)], at: .zero, up, 10, iron, k)
        clay.block(V3(0.004, 0.082, 0), V3(0.032, 0.007, 0.012), up, iron, k)
        clay.blade([V2(-0.012, 0.085), V2(-0.014, 0.17), V2(-0.006, 0.26), V2(0.01, 0.345), V2(0.026, 0.41), V2(0.056, 0.462), V2(0.1, 0.478), V2(0.138, 0.455), V2(0.155, 0.41)], [V2(0.02, 0.085), V2(0.027, 0.17), V2(0.037, 0.26), V2(0.05, 0.335), V2(0.063, 0.385), V2(0.08, 0.415), V2(0.103, 0.427), V2(0.127, 0.422), V2(0.1552, 0.4095)], [0.0065, 0.0065, 0.006, 0.0058, 0.0055, 0.005, 0.0042, 0.003, 0.0004], steel, k)
    }
}

private struct Stance {
    var hip = V3(0, -0.04, 0), turn = V3.zero, bend = V3.zero, look = V3.zero
    var grip = V3(0.3, 1, -0.2), aim = V3(0, 1, 0), edge = V3(0, 0, -1)
    var off = V3(-0.3, 1, -0.2), offAim = V3(0, 1, 0), offEdge = V3(1, 0, 0)
    var footR = V3(0.13, 0, 0.12), footL = V3(-0.13, 0, -0.12)
    var mode = V3.zero, more = V3.zero, ball = V3(0, 0.4, -0.8)

    static func blend(_ a: Stance, _ b: Stance, _ t: Float) -> Stance {
        var r = Stance()
        r.hip = mix(a.hip, b.hip, t); r.turn = mix(a.turn, b.turn, t); r.bend = mix(a.bend, b.bend, t); r.look = mix(a.look, b.look, t)
        r.grip = mix(a.grip, b.grip, t); r.aim = mix(a.aim, b.aim, t); r.edge = mix(a.edge, b.edge, t)
        r.off = mix(a.off, b.off, t); r.offAim = mix(a.offAim, b.offAim, t); r.offEdge = mix(a.offEdge, b.offEdge, t)
        r.footR = mix(a.footR, b.footR, t); r.footL = mix(a.footL, b.footL, t)
        r.mode = mix(a.mode, b.mode, t); r.more = mix(a.more, b.more, t); r.ball = mix(a.ball, b.ball, t)
        return r
    }
}

private struct Track {
    enum Ease { case smooth, rush, settle, even }
    var keys: [(Float, Ease, Stance)]

    init(_ first: Stance) { keys = [(0, .smooth, first)] }
    var length: Float { keys[keys.count - 1].0 }

    mutating func to(_ t: Float, _ ease: Ease = .smooth, _ change: (inout Stance) -> Void) {
        var s = keys[keys.count - 1].2
        change(&s)
        keys.append((t, ease, s))
    }

    func at(_ t: Float) -> Stance {
        if t >= length { return keys[keys.count - 1].2 }
        var i = 1
        while keys[i].0 < t { i += 1 }
        let a = keys[i - 1], b = keys[i]
        var u = max(0, (t - a.0) / (b.0 - a.0))
        switch b.1 {
        case .smooth: u = u * u * (3 - 2 * u)
        case .rush: u = u * u * (0.4 + 0.6 * u)
        case .settle: u = 1 - (1 - u) * (1 - u)
        case .even: break
        }
        return Stance.blend(a.2, b.2, u)
    }
}

private struct Moves {
    var rest: Stance
    var calm: Stance
    var direct: Track
    var strike: Track
    var ability: Track
    var stagger: Track
    var fall: Track
    var bond: Float = 0
    var free = false

    static let all: [Moves] = (0..<9).map { Moves($0) }

    init(_ id: Int) {
        var g = Stance()
        switch id {
        case 0:
            bond = 0.45
            g.hip = V3(0, -0.055, 0.02); g.turn = V3(-0.05, -0.42, 0); g.bend = V3(-0.08, -0.2, 0)
            g.grip = V3(0.18, 1.0, 0.0); g.aim = V3(-0.24, 0.42, -0.88); g.edge = V3(0, -0.9, -0.4)
            g.footR = V3(0.15, 0, 0.2); g.footL = V3(-0.12, 0, -0.24); g.mode.y = 1
        case 1:
            g.hip = V3(0, -0.06, 0.01); g.turn = V3(-0.03, -0.3, 0); g.bend = V3(-0.05, -0.05, 0)
            g.grip = V3(0.42, 1.02, -0.14); g.aim = V3(0.2, 0.96, -0.12); g.edge = V3(0, 0, -1)
            g.off = V3(-0.27, 0.96, -0.36); g.offAim = V3(0.02, 1, -0.05); g.offEdge = V3(0.94, 0, -0.34)
            g.footR = V3(0.2, 0, 0.17); g.footL = V3(-0.17, 0, -0.18)
        case 2:
            free = true
            g.hip = V3(0.01, -0.03, 0); g.turn = V3(0, 0.1, 0); g.bend = V3(-0.03, 0.03, 0)
            g.grip = V3(0.33, 1.1, -0.2); g.aim = V3(0.02, 1, -0.03); g.edge = V3(-0.25, 0, -1)
            g.off = V3(-0.23, 1.0, -0.2); g.offAim = V3(0.6, 0.35, -0.7)
            g.footR = V3(0.12, 0, -0.06); g.footL = V3(-0.12, 0, 0.09)
        case 3:
            bond = -0.1
            g.hip = V3(0, -0.065, 0.01); g.turn = V3(-0.04, -0.2, 0); g.bend = V3(-0.1, -0.05, 0)
            g.grip = V3(0.15, 1.0, -0.33); g.aim = V3(0.16, -0.1, -0.98); g.edge = V3(0, -1, 0)
            g.footR = V3(0.17, 0, 0.16); g.footL = V3(-0.16, 0, -0.16); g.mode.y = 1
        case 4:
            bond = 0.27
            g.hip = V3(0, -0.045, 0.01); g.turn = V3(-0.03, -0.35, 0); g.bend = V3(-0.12, -0.12, 0)
            g.grip = V3(0.12, 1.07, -0.16); g.aim = V3(-0.3, -0.12, -0.94); g.edge = V3(0, 1, 0)
            g.footR = V3(0.14, 0, 0.15); g.footL = V3(-0.12, 0, -0.17); g.mode.y = 1
        case 8:
            free = true
            g.hip = V3(0, -0.05, 0.01); g.turn = V3(-0.02, -0.6, 0); g.bend = V3(-0.02, -0.15, 0); g.look = V3(0, 0, 0)
            g.off = V3(-0.26, 1.16, -0.42); g.offAim = V3(0.3, 0.94, -0.12); g.offEdge = V3(0.95, -0.3, -0.25)
            g.grip = V3(0.06, 1.12, -0.3); g.aim = V3(-0.42, 0.02, -0.9); g.edge = V3(0, 1, 0)
            g.footR = V3(0.13, 0, 0.16); g.footL = V3(-0.1, 0, -0.2)
        case 6, 7:
            bond = -0.3
            g.hip = V3(0, -0.03, 0)
            g.grip = V3(0.33, 1.12, -0.2); g.aim = V3(0.02, 1, -0.03); g.edge = V3(1, 0, 0)
            if id == 7 { g.grip = V3(0.25, 1.04, -0.24); g.aim = V3(-0.65, 0.15, -0.74); g.edge = V3(0, 1, 0) }
            g.off = V3(-0.3, 0.92, -0.06); g.offAim = V3(0.1, -0.2, -1)
        default:
            g.hip = V3(0, -0.13, 0.02); g.turn = V3(-0.12, -0.2, 0); g.bend = V3(-0.22, -0.1, 0)
            g.grip = V3(0.32, 1.02, -0.3); g.aim = V3(-0.12, 0.55, -0.82); g.edge = V3(-0.25, -0.8, -0.5)
            g.off = V3(-0.25, 1.14, -0.4); g.offAim = V3(0.2, 0.62, -0.76); g.offEdge = V3(0.25, -0.75, -0.6)
            g.footR = V3(0.17, 0, 0.2); g.footL = V3(-0.15, 0, -0.22)
        }
        rest = g
        var e = g
        switch id {
        case 0:
            e.hip = V3(0.01, -0.025, 0); e.turn = V3(0, 0.08, 0.02); e.bend = V3(-0.02, -0.05, -0.02)
            e.grip = V3(0.34, 1.13, -0.16); e.aim = V3(0.04, 1, -0.04); e.edge = V3(-0.2, 0, -1); e.mode = V3(-0.3, 0, 0)
            e.off = V3(-0.27, 1.02, -0.1); e.offAim = V3(0.25, 0.25, -0.95)
            e.footR = V3(0.13, 0, -0.05); e.footL = V3(-0.13, 0, 0.07)
        case 1:
            e.hip = V3(0, -0.03, 0); e.turn = V3(0, 0.05, 0); e.bend = V3(0.02, 0, 0)
            e.grip = V3(0.33, 1.14, -0.24); e.aim = V3(0.22, 0.62, 0.74); e.edge = V3(0, 0.75, -0.6)
            e.off = V3(-0.42, 0.86, -0.1); e.offAim = V3(0.03, 1, -0.02); e.offEdge = V3(0.42, 0, -0.9)
            e.footR = V3(0.17, 0, -0.06); e.footL = V3(-0.17, 0, 0.05)
        case 3:
            e.hip = V3(0.01, -0.03, 0); e.turn = V3(0, 0.12, 0); e.bend = V3(0, 0, 0)
            e.grip = V3(0.38, 0.9, -0.12); e.aim = V3(0.12, -0.92, -0.35); e.edge = V3(0, -0.3, 1); e.mode.y = 0
            e.off = V3(-0.3, 1.0, -0.03); e.offAim = V3(0.2, 0.5, -0.85)
            e.footR = V3(0.16, 0, 0.07); e.footL = V3(-0.16, 0, -0.07)
        case 4:
            e.hip = V3(0, -0.03, 0); e.turn = V3(0, 0.05, 0); e.bend = V3(-0.06, 0, 0)
            e.grip = V3(0.17, 1.0, -0.2); e.aim = V3(-0.72, 0.34, -0.6); e.edge = V3(0.2, 0.9, -0.2)
            e.footR = V3(0.12, 0, 0.05); e.footL = V3(-0.12, 0, -0.06)
        case 5:
            e.hip = V3(0.01, -0.05, 0); e.turn = V3(-0.02, 0.1, 0); e.bend = V3(-0.1, 0, 0)
            e.grip = V3(0.3, 0.88, -0.14); e.aim = V3(0.06, -0.5, -0.86); e.edge = V3(0, -0.86, 0.5)
            e.off = V3(-0.3, 0.9, -0.12); e.offAim = V3(-0.08, -0.45, -0.89); e.offEdge = V3(0, -0.89, 0.45)
            e.footR = V3(0.13, 0, 0.06); e.footL = V3(-0.13, 0, -0.1)
        case 8:
            e.hip = V3(0.012, -0.018, 0); e.turn = V3(0, -0.12, 0.02); e.bend = V3(0.02, 0.08, -0.02); e.look = .zero
            e.off = V3(-0.31, 0.96, -0.12); e.offAim = V3(-0.06, 0.95, -0.3); e.offEdge = V3(0.95, 0.04, -0.3)
            e.grip = V3(0.27, 0.93, -0.12); e.aim = V3(0.1, -0.55, -0.83); e.edge = V3(1, 0, 0)
            e.footR = V3(0.1, 0, 0.05); e.footL = V3(-0.1, 0, -0.04)
        case 6:
            e.grip = V3(0.33, 1.12, -0.2); e.aim = V3(0.02, 1, -0.03); e.edge = V3(1, 0, 0)
            e.off = V3(-0.3, 0.92, -0.06); e.offAim = V3(0.1, -0.2, -1)
            e.footR = V3(0.12, 0, -0.04); e.footL = V3(-0.12, 0, 0.06)
        case 7:
            e.grip = V3(0.25, 1.04, -0.24); e.aim = V3(-0.65, 0.15, -0.74); e.edge = V3(0, 1, 0)
            e.off = V3(-0.3, 0.92, -0.06); e.offAim = V3(0.1, -0.2, -1)
            e.footR = V3(0.12, 0, 0.05); e.footL = V3(-0.12, 0, -0.05)
        default: break
        }
        calm = e
        var d = Track(e)
        d.to(0.6) {
            $0.turn.y -= 0.12; $0.bend.y -= 0.2; $0.look.y = 0.12
            if id == 1 { $0.grip = V3(0.34, 1.4, -0.48); $0.aim = V3(0.02, 0.3, -0.95); $0.edge = V3(0, -0.95, -0.3); $0.bend.y += 0.45 } else {
                $0.mode.y = 0; $0.off = V3(-0.2, 1.48, -0.58); $0.offAim = id == 5 ? V3(0.05, 0.12, -1) : V3(0.2, 0.95, 0.1); $0.offEdge = V3(0, -1, 0)
            }
        }
        d.to(1.5) { if id == 1 { $0.grip.x = 0.44; $0.aim.x = 0.35 } else { $0.off.x = -0.42; $0.off.z = -0.5; if id == 5 { $0.offAim.x = -0.35 } }; $0.look.y = 0.3 }
        d.to(1.9) { $0.look.y = 0.1 }
        d.to(2.8) { $0 = e }
        direct = d
        var s = Track(g), a = Track(id == 6 || id == 7 ? e : g), h = Track(g), f = Track(g)
        switch id {
        case 0:
            s.to(0.27, .settle) { $0.hip = V3(0.03, -0.12, 0.13); $0.turn.y = -0.6; $0.bend = V3(0.02, -0.4, 0); $0.grip = V3(0.3, 1.13, 0.17); $0.aim = V3(-0.17, 0.12, -0.98) }
            s.to(0.5, .rush) { $0.hip = V3(-0.02, -0.17, -0.24); $0.turn = V3(-0.12, -0.12, 0); $0.bend = V3(-0.24, 0.3, 0); $0.grip = V3(0.1, 1.2, -0.43); $0.aim = V3(-0.02, -0.03, -1); $0.mode.x = 0.24; $0.footL = V3(-0.13, 0, -0.56) }
            s.to(0.6, .settle) { $0.hip.z = -0.27; $0.grip = V3(0.09, 1.15, -0.46); $0.aim = V3(0.05, -0.12, -1) }
            s.to(0.88) { $0.hip = V3(0.02, -0.1, 0.04); $0.turn.y = -0.5; $0.bend = V3(0.03, -0.25, 0.05); $0.grip = V3(0.27, 1.16, 0.06); $0.aim = V3(-0.35, 0.18, -0.92); $0.mode.x = 0; $0.edge = V3(0.5, -0.8, -0.2) }
            s.to(1.4) { $0 = g }
            a = Track(e)
            a.to(0.55) { $0.hip.z = 0.03; $0.grip = V3(0.3, 1.56, -0.2); $0.aim = V3(0.02, 1, 0.05); $0.mode.x = -0.1; $0.bend = V3(0.08, 0.1, 0); $0.look.x = 0.1 }
            a.to(1.15) { $0.grip.y = 1.58 }
            a.to(1.5, .rush) { $0.hip.z = -0.07; $0.grip = V3(0.26, 1.34, -0.44); $0.aim = V3(-0.05, 0.3, -0.95); $0.bend = V3(-0.12, 0.25, 0); $0.look.x = 0; $0.footR = V3(0.13, 0, -0.18) }
            a.to(2.3) { $0.grip.y = 1.32 }
            a.to(3.2) { $0 = e }
        case 1:
            s.to(0.34, .settle) { $0.hip = V3(0.05, -0.09, 0.1); $0.turn.y = -0.5; $0.bend = V3(0.14, -0.35, 0); $0.grip = V3(0.4, 1.6, 0.14); $0.aim = V3(0.2, 0.42, 0.88); $0.edge = V3(0, 0.9, -0.42); $0.off = V3(-0.2, 1.02, -0.5) }
            s.to(0.51, .rush) { $0.hip = V3(0, -0.08, -0.12); $0.bend = V3(-0.08, 0.1, 0); $0.grip = V3(0.3, 1.66, -0.26); $0.aim = V3(0.05, 0.95, -0.3); $0.edge = V3(0, -0.3, -0.95); $0.off = V3(-0.34, 0.98, -0.34); $0.offEdge = V3(0.75, 0, -0.65); $0.footL = V3(-0.18, 0, -0.42) }
            s.to(0.62, .even) { $0.hip = V3(-0.02, -0.2, -0.24); $0.turn = V3(-0.14, 0.05, 0); $0.bend = V3(-0.42, 0.32, 0); $0.grip = V3(0.16, 1.05, -0.56); $0.aim = V3(-0.05, -0.12, -0.99); $0.edge = V3(0, -0.99, 0.12) }
            s.to(0.74, .settle) { $0.hip.y = -0.24; $0.bend.x = -0.52; $0.grip = V3(0.12, 0.86, -0.52); $0.aim = V3(-0.08, -0.46, -0.88); $0.edge = V3(0, -0.88, 0.46) }
            s.to(0.98) { $0.hip = V3(0.01, -0.16, -0.1); $0.bend.x = -0.36; $0.grip = V3(0.22, 0.88, -0.46); $0.aim = V3(0.1, -0.2, -0.97) }
            s.to(1.75) { $0 = g }
            for (i, t) in [Float(0), 0.82].enumerated() {
                a.to(t + 0.26, .settle) { $0.hip = V3(0.04, -0.09, 0.06); $0.turn.y = -0.55; $0.bend = V3(0.04, -0.45, 0); $0.grip = V3(0.6, 1.2, -0.12); $0.aim = V3(0.85, 0.5, -0.2); $0.edge = V3(-0.3, 0, -0.95); $0.off = V3(-0.24, 1.0, -0.42); $0.offAim = V3(0, 1, -0.06); $0.offEdge = V3(0.98, 0, -0.2) }
                a.to(t + 0.38, .rush) { $0.turn.y = -0.1; $0.bend = V3(-0.12, 0.2, 0); $0.grip = V3(0.46, 1.1, -0.62); $0.aim = V3(0.05, 0.25, -0.97); $0.edge = V3(-0.99, 0, -0.1) }
                a.to(t + 0.46, .even) { $0.turn.y = 0.1; $0.bend = V3(-0.14, 0.42, 0); $0.grip = V3(0.32, 1.06, -0.68); $0.aim = V3(-0.95, 0.08, -0.3); $0.edge = V3(-0.3, 0, 0.95) }
                a.to(t + 0.53, .settle) { $0.off.z = -0.34; $0.offAim = V3(0, 1, 0.05); $0.grip = V3(0.38, 1.1, -0.68); $0.aim = V3(-0.8, 0.15, -0.58); $0.look.x = i == 0 ? 0.1 : 0.2; $0.more.z = 1 }
            }
            a.to(2.2) { $0 = g }
        case 2:
            s.to(0.2, .settle) { $0.hip = V3(0.02, -0.08, 0.08); $0.turn.y = -0.35; $0.bend = V3(0.02, -0.3, 0); $0.grip = V3(0.34, 1.18, -0.02); $0.aim = V3(0.1, 0.92, 0.36); $0.off = V3(-0.3, 1.15, -0.32) }
            s.to(0.42, .rush) { $0.hip = V3(-0.01, -0.13, -0.18); $0.turn = V3(-0.1, 0.3, 0); $0.bend = V3(-0.18, 0.35, 0); $0.grip = V3(0.15, 1.08, -0.46); $0.aim = V3(0.12, 0.42, 0.9); $0.mode.x = -0.16; $0.footR = V3(0.12, 0, -0.42); $0.off = V3(-0.36, 1.1, -0.1) }
            s.to(0.53, .settle) { $0.grip.z = -0.5; $0.aim = V3(0.1, 0.34, 0.93) }
            s.to(1.12) { $0 = g }
            a.to(0.62) { $0.hip = V3(0.01, 0.0, -0.02); $0.turn.y = 0.2; $0.bend = V3(0.12, 0.1, 0.04); $0.grip = V3(0.24, 1.68, -0.22); $0.aim = V3(-0.03, 1, -0.1); $0.off = V3(-0.42, 1.5, -0.36); $0.offAim = V3(0.25, 0.95, 0.1); $0.look.x = 0.16; $0.more.z = 1 }
            a.to(1.3) { $0.aim = V3(0.16, 1, -0.12); $0.bend.z = -0.05 }
            a.to(2.0) { $0.aim = V3(-0.14, 1, -0.12); $0.bend.z = 0.04 }
            a.to(2.7) { $0.aim = V3(0.1, 1, -0.1); $0.bend.z = -0.02 }
            a.to(3.5) { $0 = g }
        case 3:
            s.to(0.26, .settle) { $0.hip = V3(0.05, -0.1, 0.12); $0.turn.y = -0.6; $0.bend = V3(0.12, -0.5, 0); $0.grip = V3(0.34, 1.28, 0.0); $0.aim = V3(0.5, 0.35, 0.78); $0.ball = V3(0.75, 1.2, 0.62); $0.more.y = 1 }
            s.to(0.42, .rush) { $0.hip = V3(0.01, -0.05, -0.05); $0.turn.y = -0.2; $0.bend = V3(0.14, -0.1, 0); $0.grip = V3(0.14, 1.66, -0.12); $0.aim = V3(0.05, 0.98, 0.15); $0.ball = V3(0.24, 2.42, 0.22); $0.footL = V3(-0.17, 0, -0.44) }
            s.to(0.51, .even) { $0.hip = V3(0, -0.12, -0.18); $0.bend = V3(-0.2, 0.1, 0); $0.grip = V3(0.08, 1.45, -0.44); $0.aim = V3(0, 0.5, -0.86); $0.ball = V3(0.05, 1.95, -1.0) }
            s.to(0.59, .even) { $0.hip = V3(0, -0.23, -0.26); $0.turn = V3(-0.18, 0.05, 0); $0.bend = V3(-0.5, 0.15, 0); $0.grip = V3(0.06, 0.98, -0.6); $0.aim = V3(0, -0.45, -0.89); $0.ball = V3(0, 0.16, -1.28) }
            s.to(0.84, .settle) { $0.hip.y = -0.25; $0.grip.y = 0.93 }
            s.to(1.2) { $0.hip = V3(0.02, -0.14, -0.02); $0.bend.x = -0.2; $0.grip = V3(0.14, 1.0, -0.4); $0.aim = V3(0.1, 0, -1); $0.ball = V3(0.12, 0.3, -0.9); $0.more.y = 0.35 }
            s.to(1.7) { $0 = g }
            a = Track(e)
            a.to(0.5) { $0.grip = V3(0.34, 1.62, -0.12); $0.aim = V3(0.75, 0.6, -0.2); $0.bend = V3(0.12, 0.1, 0); $0.look.x = 0.12; $0.off = V3(-0.4, 1.4, 0.02); $0.offAim = V3(0, 0.9, 0.3) }
            for k in 0..<2 {
                a.to(0.95 + Float(k) * 0.9, .rush) { $0.off = V3(-0.2, 1.36, -0.58); $0.offAim = V3(0.2, 0.8, -0.5); $0.bend = V3(-0.1, -0.2, 0) }
                a.to(1.4 + Float(k) * 0.9) { $0.off = V3(-0.4, 1.46, -0.02); $0.offAim = V3(0, 0.9, 0.3); $0.bend = V3(0.06, 0.05, 0) }
            }
            a.to(3.1) { $0 = e }
        case 4:
            s.to(0.3) { $0.hip = V3(0.01, -0.07, 0.03); $0.turn.y = -0.6; $0.bend = V3(-0.08, -0.1, -0.03); $0.grip = V3(0.115, 1.42, -0.2); $0.aim = V3(-0.02, 0, -1); $0.look = V3(-0.03, 0, -0.14); $0.footL = V3(-0.12, 0, -0.28) }
            s.to(0.52) { $0.grip.y = 1.425 }
            s.to(0.56, .even) { $0.more.y = 1 }
            s.to(0.64, .settle) { $0.grip = V3(0.12, 1.44, -0.1); $0.aim = V3(-0.02, 0.1, -0.99); $0.bend.x = 0.05; $0.hip.z = 0.08 }
            s.to(0.95) { $0.look = V3(-0.3, 0, 0); $0.turn.y = -0.35; $0.grip = V3(0.2, 1.05, -0.22); $0.aim = V3(-0.3, -0.35, -0.88); $0.bend = V3(-0.26, -0.1, 0); $0.mode.y = 0; $0.off = V3(-0.02, 1.16, -0.22); $0.offAim = V3(0.9, 0.2, 0.3) }
            for i in 1...6 {
                let p = Float(i) * 2.1
                s.to(0.95 + Float(i) * 0.075, .even) { $0.off = V3(-0.02 + sinf(p) * 0.03, 1.13 + cosf(p) * 0.055, -0.2 + sinf(p) * 0.05); $0.more.y = 1 - Float(i) / 6 }
            }
            s.to(1.72) { $0 = g }
            a = Track(e)
            a.to(0.5) { $0.mode.y = 0; $0.grip = V3(0.22, 1.0, -0.2); $0.off = V3(-0.27, 1.92, -0.08); $0.offAim = V3(0.1, 0, -1); $0.look.x = 0.08; $0.bend = V3(0.04, 0.05, 0.04) }
            a.to(1.5) { $0.off.y = 1.93 }
            a.to(1.75, .rush) { $0.off = V3(-0.2, 1.34, -0.6); $0.offAim = V3(0.1, 1, -0.1); $0.bend = V3(-0.14, -0.2, 0); $0.look.x = 0 }
            a.to(2.3) { $0.off.y = 1.32 }
            a.to(3.0) { $0 = e }
        case 8:
            s.to(0.17) { $0.turn.y = -0.95; $0.bend = V3(0, -0.2, 0); $0.off = V3(-0.17, 1.42, -0.58); $0.offAim = V3(0.12, 0.99, 0); $0.offEdge = V3(0.99, -0.12, 0); $0.grip = V3(-0.13, 1.4, -0.42); $0.aim = V3(-0.05, 0.02, -1); $0.more.x = 1; $0.footL = V3(-0.1, 0, -0.3) }
            s.to(0.36, .settle) { $0.hip.z = 0.03; $0.bend = V3(0.05, -0.28, 0.02); $0.off = V3(-0.14, 1.45, -0.62); $0.grip = V3(0.03, 1.47, 0.02); $0.aim = V3(-0.22, 0.0, -0.97); $0.look = V3(0, 0, -0.08) }
            s.to(0.42) { $0.grip.z = 0.035 }
            s.to(0.435, .even) { $0.more = V3(0, 1, 0) }
            s.to(0.54, .settle) { $0.grip = V3(0.12, 1.47, 0.13); $0.aim = V3(-0.2, 0.3, -0.9); $0.off.z = -0.64; $0.offAim = V3(0.16, 0.95, -0.24) }
            s.to(0.95) { $0.grip = V3(0.25, 1.02, 0.02); $0.aim = V3(0.05, -0.75, 0.6) }
            s.to(1.05, .even) { $0.more.y = 0 }
            s.to(1.5) { $0 = g }
            a = Track(e)
            a.to(0.45) { $0.off = V3(-0.3, 1.78, -0.28); $0.offAim = V3(0.96, 0.22, -0.1); $0.offEdge = V3(0.1, 0, -1); $0.bend = V3(0.08, 0.05, 0); $0.look.x = 0.1 }
            a.to(1.3) { $0.off.y = 1.8 }
            a.to(1.7, .rush) { $0.off = V3(-0.26, 1.42, -0.6); $0.offAim = V3(0.1, 0.99, 0.05); $0.offEdge = V3(0.99, -0.1, 0); $0.bend = V3(-0.06, -0.15, 0); $0.look.x = 0 }
            a.to(2.3) { $0.off.y = 1.4 }
            a.to(3.0) { $0 = e }
        case 6:
            a.to(0.5) { $0.mode.y = 1; $0.grip = V3(0.2, 1.42, -0.28); $0.aim = V3(0, 1, 0.02); $0.bend.x = 0.05; $0.look.x = 0.1 }
            for _ in 0..<2 {
                let t = a.length
                a.to(t + 0.5) { $0.aim = V3(0.05, 0.84, -0.54); $0.grip = V3(0.2, 1.3, -0.34); $0.bend.x = -0.12 }
                a.to(t + 1.05) { $0.aim = V3(0, 1, 0.02); $0.grip = V3(0.2, 1.42, -0.28); $0.bend.x = 0.05 }
            }
            a.to(3.4) { $0 = e }
        case 7:
            a.to(0.55) { $0.grip = V3(0.03, 1.665, -0.315); $0.aim = V3(0.12, 0.3, -0.95); $0.edge = V3(0, 0.95, 0.3); $0.bend = V3(0.1, 0, 0); $0.look = V3(0.14, 0, 0); $0.off = V3(-0.3, 1.02, -0.04) }
            a.to(1.6) { $0.bend.x = 0.15 }
            a.to(2.6) { $0.bend.x = 0.08 }
            a.to(3.3) { $0 = e }
        default:
            s.to(0.14, .settle) { $0.hip = V3(0.04, -0.17, 0.06); $0.turn.y = -0.5; $0.bend = V3(-0.05, -0.5, 0); $0.grip = V3(0.5, 1.48, 0.02); $0.aim = V3(0.55, 0.65, 0.5); $0.edge = V3(-0.4, 0.6, -0.7) }
            s.to(0.25, .rush) { $0.hip = V3(0, -0.19, -0.16); $0.turn.y = 0; $0.bend = V3(-0.26, 0.1, 0); $0.grip = V3(0.3, 1.36, -0.46); $0.aim = V3(0.25, 0.3, -0.92); $0.edge = V3(-0.95, -0.2, -0.3); $0.footR = V3(0.15, 0, -0.32); $0.footL = V3(-0.15, 0, 0.1) }
            s.to(0.34, .even) { $0.turn.y = 0.3; $0.bend = V3(-0.3, 0.45, 0); $0.grip = V3(0.0, 1.12, -0.56); $0.aim = V3(-0.72, -0.12, -0.68); $0.edge = V3(-0.6, -0.4, 0.66); $0.off = V3(-0.5, 1.36, -0.1); $0.offAim = V3(-0.6, 0.65, 0.3); $0.offEdge = V3(0.5, 0.5, -0.7) }
            s.to(0.44, .rush) { $0.turn.y = 0.05; $0.bend = V3(-0.28, 0, 0); $0.grip = V3(0.22, 1.02, -0.4); $0.aim = V3(-0.6, 0.1, -0.75); $0.off = V3(-0.28, 1.28, -0.5); $0.offAim = V3(-0.2, 0.25, -0.95); $0.offEdge = V3(0.95, -0.2, -0.3) }
            s.to(0.52, .even) { $0.turn.y = -0.3; $0.bend.y = -0.42; $0.off = V3(0.02, 1.06, -0.56); $0.offAim = V3(0.72, -0.15, -0.67); $0.offEdge = V3(0.6, -0.4, 0.66) }
            s.to(0.95) { $0 = g }
            a = Track(e)
            a.to(0.45) { $0.hip.y = -0.2; $0.bend.x = -0.3; $0.off = V3(-0.32, 1.62, -0.12); $0.offAim = V3(0.05, 1, 0.1); $0.offEdge = V3(0, 0, -1) }
            a.to(1.3) { $0.look.y = 0.3 }
            a.to(1.7, .rush) { $0.look.y = 0; $0.off = V3(-0.3, 1.1, -0.3); $0.offAim = V3(-0.1, 0.1, -1); $0.offEdge = V3(0, -1, 0); $0.grip = V3(0.24, 1.3, -0.52); $0.aim = V3(-0.05, 0.12, -1); $0.edge = V3(0, -1, 0); $0.bend = V3(-0.24, 0.25, 0) }
            a.to(2.3) { $0.grip.x = 0.34; $0.aim.x = 0.2 }
            a.to(3.0) { $0 = e }
        }
        let heavy: Float = id == 1 || id == 3 ? 0.7 : 1
        h.to(0.12, .settle) { $0.hip = g.hip + V3(0.04, -0.08, 0.17 * heavy); $0.turn = g.turn + V3(0.16, 0.25, 0.06); $0.bend = V3(0.34 * heavy, 0.3, 0.1); $0.look = V3(0.3, 0.3, 0.1); $0.grip = g.grip + V3(0.12, 0.1, 0.1); $0.off = g.off + V3(-0.1, 0.08, 0.1); $0.footR = g.footR + V3(0.03, 0, 0.2); $0.aim = g.aim + V3(0.25, 0.1, 0.1) }
        h.to(0.34) { $0.hip = g.hip + V3(0.02, -0.17, 0.12); $0.bend = V3(-0.3, 0.1, -0.06); $0.look = V3(-0.25, 0, 0); $0.grip = g.grip + V3(0.03, -0.1, 0.03); $0.off = g.off + V3(-0.04, -0.08, 0.03); $0.aim = g.aim + V3(0.05, -0.15, 0) }
        h.to(0.62) { $0.hip = g.hip + V3(-0.01, -0.13, 0.05); $0.bend = V3(-0.26, 0, 0.03) }
        h.to(1.05) { $0 = g; $0.hip.y -= 0.03 }
        let back = id % 2 == 0, m: Float = id < 3 ? 1 : -1
        let shield = id == 1
        f.to(0.16, .settle) { $0.hip = g.hip + V3(0.02, -0.06, 0.1); $0.turn = g.turn + V3(0.14, 0.2, 0); $0.bend = V3(0.36, 0.2, 0.05); $0.look = V3(0.35, 0.2, 0); $0.grip = g.grip + V3(0.14, 0.12, 0.08); $0.off = g.off + V3(-0.12, 0.1, 0.05); $0.footR.y = 0; $0.mode.z = 1; $0.mode.x = 0; $0.more = .zero }
        if back {
            f.to(0.52) { $0.hip = V3(0.03, -0.4, 0.2); $0.turn = V3(0.3, 0.1 * m, 0.08 * m); $0.bend = V3(-0.3, 0.1, 0.1 * m); $0.look = V3(-0.35, 0, 0.1); $0.grip = V3(0.44, 0.75, 0.05); $0.mode.y = 0; $0.off = V3(-0.34, 0.8, 0.05); $0.offAim = V3(0, 0, -1); $0.aim = mix(unit(g.aim), V3(0.35, 0.1, -0.94), 0.6) }
            f.to(0.82, .rush) { $0.hip = V3(0.05, -0.78, 0.42); $0.turn = V3(1.05, 0.12 * m, 0.1 * m); $0.bend = V3(-0.25, 0.05, 0.08 * m); $0.grip = V3(0.6, 0.3, 0.5); $0.aim = V3(0.3, 0.03, -0.95); $0.off = V3(-0.5, 0.25, 0.7); $0.footR = V3(0.17, 0.02, -0.2); $0.footL = V3(-0.17, 0, -0.05) }
            f.to(0.94, .even) { $0.hip.y = -0.832; $0.turn.x = 1.5; $0.bend.x = 0.02; $0.look = V3(0.05, 0.4 * m, 0); $0.grip = V3(0.62, 0.05, 0.62); $0.off = V3(-0.56, 0.05, 0.75); $0.aim = V3(0.28, 0.0, -0.96) }
            f.to(1.04, .settle) { $0.hip.y = -0.81; $0.turn.x = 1.42; $0.grip.y = 0.09; $0.off.y = 0.1; $0.look.y = 0.5 * m }
            f.to(1.24) { $0.hip.y = -0.835; $0.turn.x = 1.52; $0.grip.y = 0.045; $0.off.y = 0.045; $0.look.y = 0.75 * m; $0.footR = V3(0.2, 0.02, -0.38); $0.footL = V3(-0.24, 0, -0.02) }
            f.to(1.7) { $0.hip.y = -0.84; $0.footL = V3(-0.3, 0.0, -0.08) }
        } else {
            f.to(0.55) { $0.hip = V3(0.02, -0.45, -0.02); $0.turn = V3(-0.12, 0, 0.06 * m); $0.bend = V3(-0.28, 0.1, 0.1); $0.look = V3(-0.3, 0, 0.1); $0.grip = V3(0.42, 0.62, -0.32); $0.mode.y = 0; $0.off = V3(-0.36, shield ? 0.7 : 0.66, -0.36); $0.footR = V3(0.16, 0.02, 0.3); $0.footL = V3(-0.15, 0.02, 0.24); $0.aim = mix(unit(g.aim), V3(0.3, 0.1, -0.94), 0.7); $0.more.y = 0 }
            f.to(0.74, .settle) { $0.hip.y = -0.49; $0.bend.x = -0.4 }
            f.to(1.02, .rush) { $0.hip = V3(0.03, -0.72, -0.24); $0.turn = V3(-1.05, 0.1 * m, 0.2 * m); $0.bend = V3(-0.1, 0, 0.05); $0.grip = V3(0.5, 0.2, -0.95); $0.aim = V3(0.35, 0.02, -0.94); $0.off = V3(-0.42, 0.24, -0.9); $0.footR = V3(0.17, 0.04, 0.5); $0.footL = V3(-0.13, 0.04, 0.46); if shield { $0.offAim = V3(-0.2, 0.3, -0.93); $0.offEdge = V3(1, 0, -0.2) } }
            f.to(1.13, .even) { $0.hip = V3(0.03, -0.825, -0.3); $0.turn = V3(-1.5, 0.12 * m, 0.24 * m); $0.bend.x = 0.03; $0.look = V3(0.15, 0.7 * m, 0); $0.grip = V3(0.52, 0.045, -1.1); $0.aim = V3(0.4, 0, -0.92); $0.off = V3(-0.46, shield ? 0.14 : 0.045, -0.95); $0.offAim = shield ? V3(-0.2, 0.02, -0.98) : V3(0.2, 0, -0.98); if shield { $0.offEdge = V3(0.98, 0.02, -0.2) } }
            f.to(1.23, .settle) { $0.hip.y = -0.8; $0.turn.x = -1.44; $0.grip.y = 0.075 }
            f.to(1.45) { $0.hip.y = -0.83; $0.turn.x = -1.53; $0.grip.y = 0.045; $0.footR = V3(0.2, 0.05, 0.52); $0.footL = V3(-0.15, 0.05, 0.5) }
        }
        if id == 6 || id == 7 {
            f = Track(e)
            if id == 7 {
                f.to(1.4) { $0.hip.z = -0.05; $0.hip.y = -0.12; $0.look.x = -0.25 }
                f.to(2.2) { $0.hip = V3(0, -0.44, -0.02); $0.footR = V3(0.13, 0.03, 0.42); $0.footL = V3(-0.14, 0, -0.26); $0.bend.x = -0.3; $0.look.x = -0.45; $0.off = V3(-0.1, 0.72, -0.5) }
            } else { f.to(1.6) { $0.look.x = -0.4; $0.bend.x = -0.1; $0.aim = V3(0.05, 1, -0.16) } }
            s = Track(e); h = Track(e)
        }
        strike = s; ability = a; stagger = h; fall = f
    }
}

private struct Step {
    var at = V3.zero, from = V3.zero
    var clock: Float = 1, span: Float = 0.25
    var lift: Float = 0, pitch: Float = 0
    var yaw: Float = 0, start: Float = 0
    var swinging: Bool { clock < 1 }
}

private struct Bob {
    var p = V3.zero, v = V3.zero
}

private final class Actor {
    let id: Int
    let who: Int
    let captain: Bool
    let stoop: Float
    let roll: Float
    let row: Int
    let node = SCNNode()
    let ring = SCNNode()
    let material: SCNMaterial
    let dark: SCNMaterial
    let far: SCNMaterial
    var ready = false, form = 0
    let soft: [SCNMaterial]
    let caster = SCNNode()
    var levels: [SCNNode] = []
    var share: [Float] = [0, 0, 0, 0]
    var tall: Float = 0
    let cuts: [Float]
    var level = -1
    var hairy = false
    var said = -1
    var seen = 0.0
    let size: Float
    let rig: Rig
    let joints: [V3]
    let moves: Moves
    var turnOf = [M3](repeating: matrix_identity_float3x3, count: Bone.count)
    var place = [V3](repeating: .zero, count: Bone.count)
    var stretch = [Float](repeating: 1, count: Bone.count)
    var rows = [SIMD4<Float>](repeating: .zero, count: Bone.count * 3)
    var awake = false
    var time = 0.0
    var root = V3.zero
    var yaw: Float = 0
    var velocity = V3.zero
    var act = 0
    var actAt = 0.0
    var heat = -100.0
    var changed = -10.0
    var ease: Float = 0.16
    var from = Stance()
    var last = Stance()
    var feet = [Step(), Step()]
    var phase: Float = 0, cycling = false
    var tread: [Float] = [0, 0], soil: ((Float, Float) -> Float)?
    var sink: Float = 0, spin0: Float = 0, was = V3.zero, lean = V3.zero, leanAt = V3.zero, aimAt = V3.zero, aimSpeed = V3.zero, clocked = 0.0
    var chain = [Bob](repeating: Bob(), count: Bone.links + 1)
    var bobs = [Bob](repeating: Bob(), count: 2)
    var skirt = [Float](repeating: 0.05, count: 6), skirtSpeed = [Float](repeating: 0, count: 6)
    var air = V3.zero, breeze = V3.zero
    var drag = V3.zero, lamp = Float(0), lampAt = V3.zero
    var slot = 0
    var stamp: (Double, Double, Double, Double, Int, Double, Double) = (0, 0, 0, 0, -1, 0, -1)

    init(_ id: Int, who: Int, row: Int, rig: Rig, shapes: [[SCNGeometry]], shade: SCNGeometry, material: SCNMaterial, far: SCNMaterial, soft: [SCNMaterial]) {
        self.id = id
        self.who = who
        captain = who < 8
        stoop = who < 8 ? [0.0, 0.03, -0.12, 0.0, -0.09, -0.3, -0.17, -0.03][who] : 0
        roll = who < 8 ? [1.0, 0.55, 1.15, 1.7, 1.5, 1.9, 1.25, 1.05][who] : 1
        self.row = row
        self.rig = rig
        self.material = material
        self.soft = soft
        self.far = far
        var rest = rig.rest()
        if who == General.who { rest[General.palm] = rest[Bone.handL] }
        if id == 6 { for i in 0..<Bone.links { rest[Bone.chain + i] = V3(0, Float(i) * Banner.link, 0) } }
        joints = rest
        moves = Moves.all[id]
        size = who == General.who ? 1 : 0.505 * [Float(1.01), 1.07, 0.985, 0.77, 1.1, 1.2, 0.7, 0.99, 1.0, 0.98][who < 8 ? who : (id == 6 ? 8 : 9)]
        cuts = who < 8 ? [380, 105] : (who == General.who ? [340, 80] : [560, 135])
        for (i, set) in shapes.enumerated() {
            let holder = SCNNode()
            holder.name = "level-\(i)"
            holder.isHidden = true
            for shape in set { Actor.fit(shape, holder) }
            node.addChildNode(holder)
            levels.append(holder)
        }
        dark = shade.firstMaterial!
        caster.geometry = shade
        caster.name = "caster"
        caster.renderingOrder = 900
        caster.boundingBox = Actor.bounds
        node.addChildNode(caster)
        node.simdScale = V3(repeating: size)
        node.name = "hero-\(who)"
        node.isHidden = true
        let loop = SCNTorus(ringRadius: 0.62, pipeRadius: 0.016)
        loop.ringSegmentCount = 56
        loop.pipeSegmentCount = 8
        loop.firstMaterial?.lightingModel = .constant
        loop.firstMaterial?.diffuse.contents = NSColor(srgbRed: 0.99, green: 0.82, blue: 0.51, alpha: 1)
        ring.geometry = loop
        ring.castsShadow = false
        ring.isHidden = true
        ring.simdPosition = V3(0, 0.05, 0)
        node.addChildNode(ring)
    }

    static let bounds = (min: SCNVector3(-1.5, -0.05, -1.6), max: SCNVector3(1.5, 3.2, 1.6))

    static func fit(_ shape: SCNGeometry, _ holder: SCNNode) {
        let part = SCNNode(geometry: shape)
        part.castsShadow = false
        part.boundingBox = Actor.bounds
        holder.addChildNode(part)
    }

    func sleep() {
        awake = false
        node.isHidden = true
        ring.isHidden = true
        level = -1
        share = [0, 0, 0, 0]
        stamp.4 = -1
    }

    var pulse: NSValue?, sway: NSValue?

    func choose(_ pixels: Float, _ canvas: V2, _ now: Double) {
        let first = level < 0
        tall = pixels
        var next = level
        if first { next = pixels > cuts[0] ? 1 : (pixels > cuts[1] ? 2 : 3) } else {
            while next > 1 && pixels > cuts[next - 2] * 1.1 { next -= 1 }
            while next < 3 && pixels < cuts[next - 1] * 0.9 { next += 1 }
        }
        if !ready { next = max(2, next) }
        level = next
        let brush: Float = captain ? 520 : 760
        hairy = next == 1 && !levels[0].childNodes.isEmpty && pixels > (hairy ? brush * 0.9 : brush * 1.1)
        let step = first ? 1 : Float(max(0, min(0.1, now - seen))) / 0.35
        seen = now
        var slot = 0
        for i in 0..<4 {
            let goal: Float = i == level || (i == 0 && hairy) ? 1 : 0
            let old = share[i]
            share[i] = goal > 0 ? min(1, old + step) : max(0, old - step)
            let v = share[i]
            if v == old && !first && (v == 0 || v == 1) { continue }
            levels[i].isHidden = v <= 0
            let whole = v >= 1 || slot > 1
            let coat = whole || v <= 0 ? (i > 1 ? far : material) : soft[slot]
            for part in levels[i].childNodes where part.geometry?.firstMaterial !== coat { part.geometry?.firstMaterial = coat }
            if v > 0 { dress(coat) }
            if !whole && v > 0 {
                coat.setValue(NSValue(scnVector4: SCNVector4(goal > 0 ? v : v - 1, 0, canvas.x * 0.5, canvas.y * 0.5)), forKey: "heroFade")
                slot += 1
            }
        }
        if caster.isHidden != (pixels < (captain ? 9 : 24)) { caster.isHidden = pixels < (captain ? 9 : 24) }
    }

    func dress(_ coat: SCNMaterial) {
        guard let pulse, let sway else { return }
        coat.setValue(pulse, forKey: "heroPulse")
        coat.setValue(sway, forKey: "heroDrag")
    }

    func world(_ p: V3) -> V3 {
        let c = cosf(yaw), s = sinf(yaw)
        return root + V3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c) * size
    }

    func local(_ p: V3) -> V3 {
        let q = (p - root) / size, c = cosf(yaw), s = sinf(yaw)
        return V3(q.x * c - q.z * s, q.y, q.x * s + q.z * c)
    }

    func target(_ act: Int, _ clock: Float) -> Stance {
        switch act {
        case 2: return moves.strike.at(clock)
        case 3: return moves.ability.at(clock)
        case 4: return moves.stagger.at(clock)
        case 5: return moves.fall.at(clock)
        default:
            let since = Float(min(60, time - heat))
            if since < 2 { return moves.rest }
            var pose = moves.calm
            if act == 0 && captain {
                let beat = Float((time + Double(row) * 3.3).truncatingRemainder(dividingBy: 13))
                if beat < moves.direct.length && since > 4 { pose = moves.direct.at(beat) }
            }
            return since < 3.2 ? Stance.blend(moves.rest, pose, step(2, 3.2, since)) : pose
        }
    }

    func drive(_ goal: V3, _ heading: Float, _ now: Double) {
        let gap = now - clocked
        clocked = now
        if !awake || gap < 0 || gap > 0.6 || simd_distance(goal, root) > 6 {
            awake = false
            root = goal; aimAt = goal; aimSpeed = .zero; velocity = .zero
            yaw = heading; spin0 = 0
            return
        }
        var left = Float(gap)
        guard left > 1e-5 else { return }
        let heft: Float = who < 8 ? [1.0, 1.15, 0.8, 0.8, 0.78, 0.66, 1.1, 1.12][who] : 1
        let step = (goal - aimAt) / left
        aimAt = goal
        aimSpeed += (V3(step.x, 0, step.z) - aimSpeed) * (1 - expf(-left * 7))
        while left > 1e-5 {
            let h = min(left, 1 / 60)
            left -= h
            let miss = V3(goal.x - root.x, 0, goal.z - root.z), far = simd_length(miss)
            let push = 2.4 * heft, brake = 3.0 * heft
            var want = aimSpeed
            if far > 0.004 { want += miss / far * min(0.7, min(far * 2.0, (1.2 * brake * far).squareRoot())) }
            let need = want - velocity, much = simd_length(need)
            let most = (simd_dot(need, velocity) < 0 ? brake : push) * min(1, 0.35 + much * 0.9) * h
            velocity += much > most ? need * (most / much) : need
            root.x += velocity.x * h
            root.z += velocity.z * h
            root.y += (goal.y - root.y) * (1 - expf(-h * 9))
            let turn = atan2f(sinf(heading - yaw), cosf(heading - yaw))
            let limit = 3.0 * heft / (1 + 0.55 * simd_length(velocity)), gain = 13 * heft * h
            let rate = max(-limit, min(limit, (abs(turn) * gain / h * 1.1).squareRoot() * (turn < 0 ? -1 : 1) * min(1, abs(turn) * 6)))
            spin0 += max(-gain, min(gain, rate - spin0))
            yaw += spin0 * h
        }
        yaw = atan2f(sinf(yaw), cosf(yaw))
    }

    func update(acting: Int, actedAt: Double, hp: Float, now: Double) {
        let gap = now - time
        let fresh = !awake || gap < 0 || gap > 0.6
        let dt = fresh ? 0 : Float(gap)
        time = now
        awake = true
        if fresh {
            was = .zero
            act = acting
            actAt = actedAt
            changed = now - 10
            heat = now - 100
        } else if dt > 0 {
            let pull = (velocity - was) / dt, c = cosf(yaw), s = sinf(yaw)
            was = velocity
            let force = -(pull * 0.03 + velocity * 0.05) / size
            let want = V3(force.x * c - force.z * s, 0, force.x * s + force.z * c)
            drag += (simd_clamp(want, V3(repeating: -0.4), V3(repeating: 0.4)) - drag) * (1 - expf(-dt * 7))
        }
        let wind = Air.shared.wind(x: root.x, y: root.y + size * 1.2, z: root.z)
        breeze = V3(wind.x, 0, wind.y)
        let c = cosf(yaw), w = sinf(yaw)
        air = V3(breeze.x * c - breeze.z * w, 0, breeze.x * w + breeze.z * c)
        let lingering = act == 3 && acting == 0 && Float(now - actAt) < moves.ability.length
        let settling = act == 2 && acting == 0 && Float(now - actAt) < moves.strike.length
        if !lingering && !settling && (acting != act || actedAt != actAt) {
            from = last
            from.turn.y = atan2f(sinf(from.turn.y), cosf(from.turn.y))
            ease = acting == 5 ? 0.24 : (acting == 1 ? 0.5 : (acting == 0 ? 0.65 : (acting == 3 ? 0.32 : 0.18)))
            act = acting
            actAt = actedAt
            changed = now
        }
        let clock = Float(max(0, now - actAt))
        if act == 2 || act == 4 { heat = now }
        var pose = target(act, clock)
        let blend = step(0, ease, Float(now - changed))
        if blend < 1 { pose = Stance.blend(from, pose, blend) }
        last = pose
        walk(pose, dt, fresh)
        for i in 0..<2 {
            let want = soil.map { max(-0.3, min(0.3, ($0(feet[i].at.x, feet[i].at.z) - root.y) / size)) } ?? 0
            tread[i] += (want - tread[i]) * (fresh ? 1 : 1 - expf(-dt * 14))
        }
        let push = fresh ? V3.zero : (velocity - leanAt) / max(dt, 1e-4), cy = cosf(yaw), sy = sinf(yaw)
        leanAt = velocity
        let tip = V3(push.x * cy - push.z * sy, 0, push.x * sy + push.z * cy) * 0.1
        lean += (simd_clamp(tip, V3(repeating: -0.24), V3(repeating: 0.24)) - lean) * (1 - expf(-dt * 6))
        solve(pose, clock, hp, dt, fresh)
    }

    func walk(_ s: Stance, _ dt: Float, _ fresh: Bool) {
        let speed = simd_length(V2(velocity.x, velocity.z))
        let gait = speed / size
        let homes = [s.footR, s.footL]
        let running = step(1.2, 5, gait)
        let span = max(0.17, 0.34 - gait * 0.026)
        if !fresh && s.mode.z < 0.5 && gait > (cycling ? 0.45 : 0.7) {
            let duty = mix(0.62, 0.3, running) - 0.06 * step(5, 9, gait)
            let reach = min(0.62 + 0.14 * running, 0.28 + 0.2 * gait) * size
            let period = reach / (duty * speed), way = velocity / speed, k = min(1, gait * 0.6)
            if !cycling {
                cycling = true
                let rear = simd_dot(feet[0].at - feet[1].at, way) < 0
                phase = rear ? duty : duty + 0.5
                for i in 0..<2 { feet[i].from = feet[i].at; feet[i].start = feet[i].yaw }
            }
            let before = phase
            phase += dt / period
            for i in 0..<2 {
                let shift: Float = i == 0 ? 0 : 0.5
                let old = before + shift - (before + shift).rounded(.down), p = phase + shift - (phase + shift).rounded(.down)
                let goal = world(V3(homes[i].x * (1 - 0.35 * running), 0, 0)) * V3(1, 0, 1) + V3(0, root.y, 0)
                if p >= duty {
                    if old < duty || p < old { feet[i].from = feet[i].at; feet[i].start = feet[i].yaw }
                    let t = min(0.999, (p - duty) / (1 - duty)), q = step(0, 1, t)
                    let landing = goal + way * reach * 0.5 + velocity * ((1 - t) * (1 - duty) * period)
                    feet[i].clock = t
                    feet[i].at = mix(feet[i].from, landing, q)
                    feet[i].lift = sinf(t * .pi) * (0.05 + 0.15 * running)
                    let peak = 0.7 + 0.6 * running
                    feet[i].pitch = (t < 0.35 ? mix(-0.5, -peak, step(0, 0.35, t)) : mix(-peak, 0.24, step(0.35, 0.92, t))) * k
                    feet[i].yaw = feet[i].start + atan2f(sinf(yaw - feet[i].start), cosf(yaw - feet[i].start)) * q
                } else {
                    if old >= duty { feet[i].at = goal + way * (reach * 0.5 - speed * p * period); feet[i].yaw = yaw }
                    feet[i].clock = 1
                    feet[i].lift = 0
                    let error = goal - feet[i].at, far = simd_length(error), most = reach * 0.5 + 0.1 * size
                    if far > most { feet[i].at = goal - error * (most / far) }
                    let along = simd_dot(goal - feet[i].at, way) / (reach * 0.5)
                    feet[i].pitch = (along > 0 ? -0.5 * step(0.25, 1.05, along) : 0.24 * step(-0.6, -1, along)) * k
                }
            }
            return
        }
        if cycling {
            cycling = false
            for i in 0..<2 { feet[i].span = 0.24; if !feet[i].swinging { feet[i].pitch = 0 } }
        }
        for i in 0..<2 {
            var home = homes[i]
            home.x *= 1 - 0.35 * running
            home.z *= 1 - 0.8 * step(0.2, 1.5, gait)
            let goal = world(V3(home.x, 0, home.z)) * V3(1, 0, 1) + V3(0, root.y, 0)
            if fresh || s.mode.z > 0.5 {
                feet[i] = Step(at: goal, from: goal, yaw: yaw, start: yaw)
                feet[i].lift = homes[i].y
                continue
            }
            let other = feet[1 - i]
            if feet[i].swinging {
                feet[i].clock = min(1, feet[i].clock + dt / feet[i].span)
                let t = feet[i].clock
                let landing = goal + velocity * (feet[i].span * 0.62 + feet[i].span * (1 - t))
                let q = step(0, 1, t)
                feet[i].at = mix(feet[i].from, landing, q)
                feet[i].lift = sinf(t * .pi) * (0.055 + 0.13 * running)
                feet[i].pitch = (t < 0.5 ? -sinf(t * 2 * .pi) * (0.3 + 0.75 * running) : sinf((t - 0.5) * 2 * .pi) * 0.28) * min(1, gait)
                feet[i].yaw = feet[i].start + atan2f(sinf(yaw - feet[i].start), cosf(yaw - feet[i].start)) * q
                if t >= 1 { feet[i].lift = 0; feet[i].pitch = 0 }
            } else {
                let error = goal - feet[i].at
                let far = simd_length(V2(error.x, error.z))
                let rival = simd_distance(world(V3(homes[1 - i].x, 0, homes[1 - i].z)) * V3(1, 0, 1) + V3(0, root.y, 0), other.at)
                let limit = max(0.055 * size, speed * span * 0.5)
                let turned = abs(atan2f(sinf(yaw - feet[i].yaw), cosf(yaw - feet[i].yaw))) > 0.5
                let most = 0.42 * size
                if far > most { feet[i].at = goal - error * (most / far) }
                let clear = !other.swinging || (running > 0.6 && other.clock > 0.8)
                if clear && (far > limit || turned) && (far >= rival * 0.98 || other.swinging || other.clock >= 1 && rival < limit) {
                    feet[i].from = feet[i].at
                    feet[i].start = feet[i].yaw
                    feet[i].clock = 0
                    feet[i].span = speed > 0.15 ? span : 0.2
                }
                let trail = max(0, simd_dot(velocity, error)) / max(0.01, speed * limit)
                feet[i].pitch = -min(0.7, trail * trail * 0.4) * min(1, gait * 0.5)
            }
        }
    }

    @inline(__always) func frame(_ bone: Int, _ r: M3, _ p: V3) {
        turnOf[bone] = r
        place[bone] = p
    }

    @inline(__always) func child(_ bone: Int, of parent: Int, _ r: M3) {
        turnOf[bone] = r
        place[bone] = place[parent] + turnOf[parent] * (joints[bone] - joints[parent])
    }

    func hinge(_ a: V3, _ b: V3, _ upper: Float, _ lower: Float, _ pole: V3) -> (V3, V3) {
        let d = b - a
        let l = min(upper + lower - 0.002, max(abs(upper - lower) + 0.03, simd_length(d)))
        let u = unit(d)
        let along = (upper * upper - lower * lower + l * l) / (2 * l)
        let height = max(0, upper * upper - along * along).squareRoot()
        return (a + u * along + across(pole, u) * height, a + u * l)
    }

    func arm(_ side: Float, _ target: V3, _ axis: V3, _ pole: V3) -> V3 {
        let o = side > 0 ? Bone.clavR : Bone.clavL
        let raise = step(1.25, 1.75, target.y - place[Bone.chest].y + joints[Bone.chest].y) * 0.34
        child(o, of: Bone.chest, turnOf[Bone.chest] * spin(side * raise, V3(0, 0, 1)))
        child(o + 1, of: o, turnOf[o])
        let shoulder = place[o + 1], t = unit(axis)
        var f = across(target - shoulder, t)
        var elbow = shoulder, wrist = shoulder
        for i in 0..<4 {
            let n = simd_cross(t, f) * side
            let want = target - f * Rig.palm - n * Rig.sink
            (elbow, wrist) = hinge(shoulder, want, Rig.upper, Rig.lower, pole)
            if i < 3 {
                let fore = unit(wrist - elbow)
                f = unit(f + across(fore + f * 0.15, t) * 1.2)
            }
        }
        let restDir = rig.arm(side), bend = V3(0, 0, -1)
        let upper = unit(elbow - shoulder), lower = unit(wrist - elbow)
        let inward = across(lower + across(-pole, upper) * 0.05, upper)
        let still = basis(restDir, bend).transpose
        frame(o + 1, basis(upper, inward) * still, shoulder)
        frame(o + 2, basis(lower, across(-upper + across(-pole, lower) * 0.05, lower) * 1) * still, elbow)
        frame(o + 3, basis(lower, across(t, lower)) * still, elbow)
        let hand = basis(f, t) * basis(restDir, V3(0, 0, -1)).transpose
        frame(o + 4, hand, wrist)
        return wrist + f * Rig.palm + simd_cross(t, f) * side * Rig.sink
    }

    func leg(_ side: Float, _ step: Step, _ free: Bool, _ s: Stance) {
        let o = side > 0 ? Bone.thighR : Bone.thighL
        child(o, of: Bone.pelvis, turnOf[Bone.pelvis])
        var ground = local(step.at)
        ground.y = step.lift + (s.mode.z < 0.5 ? tread[side > 0 ? 0 : 1] : 0)
        let turn = atan2f(sinf(step.yaw - yaw), cosf(step.yaw - yaw)) - side * 0.2
        var foot = spin(turn, V3(0, 1, 0))
        let lying = abs(s.turn.x) > 0.8
        if lying {
            let toes = s.turn.x > 0 ? V3(side * 0.45, 0.9, -0.3) : V3(side * 0.3, -0.25, 0.95)
            let t = Swift.min(1, (abs(s.turn.x) - 0.8) * 2)
            let forward = unit(mix(foot * V3(0, 0, -1), unit(toes), t))
            foot = M3(columns: (V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)))
            let up = across(s.turn.x > 0 ? V3(0, 0.3, 0.95) : V3(0, 0.95, 0.25), forward)
            foot = M3(columns: (simd_cross(forward, up), up, -forward))
        } else {
            foot = foot * spin(step.pitch, V3(1, 0, 0))
        }
        let toe = V3(side * 0.106, 0.0, -0.11) - Rig.ankle * V3(side, 1, 1)
        var ankle = ground + V3(0, Rig.ankle.y, 0)
        if !lying && step.pitch < 0 { ankle += spin(turn, V3(0, 1, 0)) * toe - foot * toe }
        if lying { ankle.y = max(0.055, ground.y + 0.055) }
        let hip = place[o]
        let forward = turnOf[Bone.pelvis] * V3(side * 0.16, 0.05, -1)
        let pole = lying && s.turn.x < 0 ? V3(side * 0.5, -0.4, -0.4) : unit(forward * 0.7 + foot * V3(0, 0, -0.5) + V3(0, 0.12, 0))
        let restKnee = Rig.knee * V3(side, 1, 1), restHip = Rig.hip * V3(side, 1, 1), restAnkle = Rig.ankle * V3(side, 1, 1)
        let (knee, end) = hinge(hip, ankle, simd_distance(restHip, restKnee), simd_distance(restKnee, restAnkle), pole)
        let upper = unit(knee - hip), lower = unit(end - knee)
        frame(o, basis(upper, across(pole, upper)) * basis(unit(restKnee - restHip), V3(0, 0, -1)).transpose, hip)
        frame(o + 1, basis(lower, across(pole + upper * 0.4, lower)) * basis(unit(restAnkle - restKnee), V3(0, 0, -1)).transpose, knee)
        frame(o + 2, foot, end)
        child(o + 3, of: o + 2, lying ? foot : foot * spin(max(0, -step.pitch) * 0.85, V3(1, 0, 0)))
    }

    func solve(_ s: Stance, _ clock: Float, _ hp: Float, _ dt: Float, _ fresh: Bool) {
        let down = act == 5 && captain
        let t = Float(time.truncatingRemainder(dividingBy: 4096)) + Float(row) * 3.7
        let gait = simd_length(V2(velocity.x, velocity.z)) / size
        let pace = down ? 0 : min(1, gait)
        let running = down ? 0 : step(1.2, 5, gait)
        let calm: Float = down ? 0 : (act < 2 ? 1 : 0.35)
        let hurt = (1 - hp) * (down ? 0 : 1)
        var stride: Float = 0
        if feet[0].swinging { stride += sinf(feet[0].clock * .pi) }
        if feet[1].swinging { stride -= sinf(feet[1].clock * .pi) }
        stride *= pace
        let breath = sinf(t * (1.7 + hurt * 1.3)) * (0.7 + hurt), weight = sinf(t * 0.53) * calm * (1 - pace)
        var hip = V3(0, 0.95, 0) + s.hip
        hip.x += (-stride * 0.022 + weight * 0.014) * roll
        hip.y += abs(stride) * (0.02 + 0.035 * running) - 0.018 * pace - 0.045 * running - hurt * 0.03
        hip.z += -0.035 * running
        let twist = stride * (0.12 + 0.12 * running)
        var turn = s.turn
        turn.x += -0.1 * running + (down ? 0 : lean.z)
        turn.z -= down ? 0 : lean.x
        turn.y = turn.y * (1 - 0.65 * running) + twist
        turn.z += (stride * 0.035 + weight * 0.02) * roll
        let pelvis = euler(turn)
        if !down && s.mode.z < 0.5 {
            let hip0 = hip.y
            for i in 0..<2 {
                let side: Float = i == 0 ? 1 : -1
                let h = hip + pelvis * (Rig.hip * V3(side, 1, 1) - V3(0, 0.95, 0))
                var a = local(feet[i].at)
                a.y = feet[i].lift + tread[i] + Rig.ankle.y + sinf(max(0, -feet[i].pitch)) * 0.14
                let flat = simd_length_squared(V2(h.x - a.x, h.z - a.z))
                let reach = max(0.05, 0.822 * 0.822 - flat).squareRoot()
                hip.y -= max(0, h.y - a.y - reach)
            }
            let sunk = min(0.32, hip0 - hip.y)
            sink = fresh ? sunk : sink + (sunk - sink) * (1 - expf(-dt * 16))
            hip.y = hip0 - sink
        }
        frame(Bone.pelvis, pelvis, hip)
        let bend = V3(s.bend.x + (down ? 0 : stoop) - 0.11 * running - hurt * 0.12 + breath * 0.008, s.bend.y * (1 - 0.6 * running) - twist * 1.7, s.bend.z - stride * 0.03 - weight * 0.02)
        child(Bone.spine, of: Bone.pelvis, pelvis * euler(bend * 0.45))
        child(Bone.chest, of: Bone.spine, turnOf[Bone.spine] * euler(bend * 0.55 + V3(breath * 0.012, 0, 0)))
        let own = simd_quatf(turnOf[Bone.chest])
        let look = simd_quatf(euler(s.look + V3(-0.05 - hurt * 0.12, 0.09 * sinf(t * 0.37) * calm, 0)))
        let free = down ? 1 - step(0.2, 0.8, clock) : Float(1)
        let gaze = down && free < 1 ? simd_slerp(simd_quatf(turnOf[Bone.chest] * euler(s.look)), look, free * 0.8) : simd_slerp(own, look, 0.86)
        child(Bone.neck, of: Bone.chest, M3(simd_slerp(own, gaze, 0.45)))
        child(Bone.head, of: Bone.neck, M3(gaze))
        for (i, side) in [Float(1), -1].enumerated() { leg(side, feet[i], s.mode.z > 0.5, s) }

        let lead = place[Bone.chest] - joints[Bone.chest] - s.hip * V3(1, 0.4, 1) * (down ? 0 : 1)
        let sway = down ? V3.zero : V3(lead.x * 0.6, (hip.y - 0.95 - s.hip.y) * 0.8 + breath * 0.004, lead.z * 0.25)
        let swing = V3(0, 0.012 * abs(stride), stride * 0.07 * (0.4 + running))
        let aim = unit(s.aim + V3(0, 0.02 * breath * calm, 0)), edge = across(s.edge, aim)
        let grip = arm(1, s.grip + sway + swing, aim, pole(1, s))
        let blade = M3(columns: (edge, aim, simd_cross(edge, aim)))
        frame(Bone.weapon, blade, grip + aim * s.mode.x)
        let offAim = unit(s.offAim), offEdge = across(s.offEdge, offAim)
        var hold = s.off + sway - swing * (id == 1 ? 0.3 : 1), axis = offAim
        if s.mode.y > 0 {
            var bond = moves.bond
            let shoulder = place[Bone.chest] + turnOf[Bone.chest] * (joints[Bone.upperL] - joints[Bone.chest])
            for _ in 0..<5 where simd_distance(shoulder, grip + aim * bond) > 0.585 && abs(bond) > 0.12 { bond *= 0.86 }
            hold = mix(hold, grip + aim * bond, s.mode.y)
            axis = unit(mix(axis, aim, s.mode.y))
        }
        let left = arm(-1, hold, axis, pole(-1, s))
        let open: Float = id != 0 && id != 3 && id != 4 ? 0 : (1 - step(0.2, 0.8, s.mode.y)) * 0.95
        child(Bone.fingers, of: Bone.handL, turnOf[Bone.handL] * spin(open, V3(0, 0, 1)))
        if id == 4 {
            let loosed = min(1, max(0, s.more.y))
            frame(Bone.off, blade, place[Bone.weapon] + aim * loosed * 0.34)
        } else { frame(Bone.off, M3(columns: (offEdge, offAim, simd_cross(offEdge, offAim))), left) }
        if id == 4 && act == 2 && s.more.y > 0.02 { turnOf[Bone.off] = blade }
        dangle(s, clock, dt, fresh, left)
        cloth(dt, fresh, running)
    }

    func pole(_ side: Float, _ s: Stance) -> V3 {
        if act == 5 && captain { return V3(side * 0.6, 0.6, 0.1) }
        if id == 4 && side > 0 && s.aim.y > -0.09 { return unit(V3(0.75, -0.6, 0.2)) }
        return unit(V3(side * 0.42, -0.85, 0.42))
    }

    func pendulum(_ i: Int, _ anchor: V3, _ length: Float, _ damping: Float, _ down: V3, _ dt: Float, _ fresh: Bool) -> V3 {
        let rest = anchor + unit(down) * length * size
        if fresh { bobs[i] = Bob(p: rest); return unit(down) }
        var left = min(dt, 0.1)
        while left > 1e-5 {
            let h = min(left, 1 / 120)
            left -= h
            bobs[i].v += (V3(0, -9.8 * 0.6, 0) + (rest - bobs[i].p) * 14 - bobs[i].v * damping) * h
            let next = bobs[i].p + bobs[i].v * h
            let fixed = anchor + unit(next - anchor) * length * size
            bobs[i].v += (fixed - next) / h * 0.98
            bobs[i].p = fixed
            let speed = simd_length(bobs[i].v)
            if speed > 6 { bobs[i].v *= 6 / speed }
        }
        return unit(local(bobs[i].p) - local(anchor))
    }

    func dangle(_ s: Stance, _ clock: Float, _ dt: Float, _ fresh: Bool, _ hand: V3) {
        let weapon = turnOf[Bone.weapon], grip = place[Bone.weapon]
        func hang(_ bone: Int, _ d: V3, _ p: V3, _ side: V3) {
            let up = -d, x = across(side, up)
            frame(bone, M3(columns: (x, up, simd_cross(x, up))), p)
        }
        let chest = turnOf[Bone.chest]
        switch id {
        case 1:
            let p = place[Bone.chest] + chest * (V3(0, 1.23, 0.247) - joints[Bone.chest])
            var d = pendulum(0, world(p), 0.12, 1.1, V3(0, -1, 0), dt, fresh)
            let inward = simd_dot(d, chest * V3(0, 0, 1))
            if inward < -0.12 { d = unit(d - chest * V3(0, 0, 1) * (inward + 0.12)) }
            if s.more.z > 0.5 && !fresh { bobs[0].v.x += sinf(clock * 21) * 2.6 * dt * 10 * size }
            hang(Bone.charm, d, p, chest * V3(1, 0, 0))
        case 2:
            let p = grip + weapon * V3(0.142, 0.966, 0)
            var d = pendulum(0, world(p), 0.24, 0.9, V3(0, -1, 0), dt, fresh)
            if act == 5 && p.y < 0.35 { d = unit(mix(d, unit(V3(0.5, -0.1, -0.6)), step(0.35, 0.1, p.y))) }
            hang(Bone.charm, d, p, weapon * V3(1, 0, 0))
            lampAt = world(p + d * 0.21)
            lamp = 0.4 + 0.3 * s.more.z + 0.04 * sinf(Float(time.truncatingRemainder(dividingBy: 100)) * 11)
        case 3:
            links(9, 0.066, grip + weapon * V3(0, 0.245, 0), nil, s.more.y > 0 ? s.ball : nil, min(1, s.more.y), weapon * V3(1, 0, 0), dt, fresh)
        case 0:
            let p = place[Bone.pelvis] + turnOf[Bone.pelvis] * (V3(-0.225, 0.965, -0.02) - joints[Bone.pelvis])
            if who != 5 { break }
            links(Bone.links, 0.1, grip + weapon * V3(0, -0.83, 0), p, nil, 0, weapon * V3(1, 0, 0), dt, fresh)
        case 8:
            let bow = turnOf[Bone.off], hold = place[Bone.off], pull = s.more.x > 0.5
            let nock = pull ? grip : hold + bow * V3(0, 0, 0.17)
            let flex = pull ? min(0.36, max(0, simd_distance(grip, hold) - 0.17) * 0.62) : 0
            for i in 0..<2 {
                let m: Float = i == 0 ? 1 : -1, limb = bow * spin(m * flex, V3(1, 0, 0))
                frame(Bone.chain + 3 + i, limb, hold)
                let tip = hold + limb * V3(0, m * 0.775, 0.112), d = nock - tip
                hang(Bone.chain + i, -unit(d), tip, bow * V3(1, 0, 0))
                stretch[Bone.chain + i] = simd_length(d) / 0.77
            }
            frame(Bone.chain + 2, weapon, pull ? nock : grip - weapon * V3(0, 0.12, 0))
            stretch[Bone.chain + 2] = s.more.y > 0.5 ? 0.001 : 1
            braid(chest, dt, fresh)
        case 4:
            let p = place[Bone.pelvis] + turnOf[Bone.pelvis] * (V3(-0.185, 0.955, 0.03) - joints[Bone.pelvis])
            frame(Bone.charm, turnOf[Bone.pelvis], p)
        case 5: braid(chest, dt, fresh)
        case 6:
            links(Bone.links, Banner.link, grip + weapon * V3(0, 1.655, -0.032), nil, nil, 0, weapon * V3(1, 0, 0), dt, fresh)
        default: break
        }
    }

    func braid(_ chest: M3, _ dt: Float, _ fresh: Bool) {
        let k = place[Bone.head] + turnOf[Bone.head] * (V3(0, 1.62, 0.1) - joints[Bone.head])
        let body = chest * V3(0, -1, 0.12)
        let e = pendulum(1, world(k), 0.25, 3.2, body, dt, fresh)
        let r = basis(e, chest * V3(0, 0, 1)) * basis(unit(V3(0, -1, 0.12)), V3(0, 0, 1)).transpose
        let anchor = V3(0, 1.62, 0.1)
        frame(Bone.tail, r, k + r * (joints[Bone.tail] - anchor))
    }

    func links(_ n: Int, _ length: Float, _ head: V3, _ tail: V3?, _ goal: V3?, _ pull: Float, _ side: V3, _ dt: Float, _ fresh: Bool) {
        let start = world(head), end = tail.map { world($0) }, wish = goal.map { world($0) }
        let gap = length * size
        if fresh {
            for i in 0...n {
                let t = Float(i) / Float(n)
                chain[i] = Bob(p: end.map { mix(start, $0, t) - V3(0, 0.2 * sinf(t * .pi), 0) } ?? start - V3(0, Float(i) * gap, 0))
            }
        }
        var left = fresh ? Float(0.6) : min(dt, 0.1)
        var bobs = chain, past = chain.map(\.p)
        let begin = bobs[0].p, total = max(left, 1e-5)
        var run: Float = 0
        while left > 1e-5 {
            let h = min(left, 1 / 120)
            left -= h
            run += h
            for i in 0...n { past[i] = bobs[i].p }
            bobs[0].p = mix(begin, start, run / total)
            for i in 1...n {
                let heavy = tail == nil && i == n
                bobs[i].v.y -= 9.8 * 0.62 * h
                bobs[i].v *= heavy ? 0.992 : 0.982
                if id == 6 { bobs[i].v += (breeze * (0.75 + 0.25 * sinf(Float(time.truncatingRemainder(dividingBy: 1000)) * 5.3 - Float(i) * 1.1)) - bobs[i].v) * min(1, 3.2 * h) }
                bobs[i].p += bobs[i].v * h
                if heavy, let wish {
                    bobs[i].p = mix(bobs[i].p, wish, min(1, pull * h * 42))
                }
            }
            if let end { bobs[n].p = end }
            for _ in 0..<7 {
                for i in 0..<n {
                    let d = bobs[i + 1].p - bobs[i].p, l = simd_length(d)
                    if l < 1e-6 { continue }
                    let a: Float = i == 0 ? 0 : (tail == nil && i == n - 1 ? 0.92 : 0.5)
                    let b: Float = i + 1 == n && tail != nil ? 0 : 1 - a
                    let fix = d * ((l - gap) / l)
                    if tail != nil && l < gap && i > 0 { continue }
                    bobs[i].p += fix * a
                    bobs[i + 1].p -= fix * b
                }
                for i in 1...n {
                    let floor = root.y + (tail == nil && i == n && id == 3 ? 0.078 + 0.1 * max(0, unit(bobs[n - 1].p - bobs[n].p).y) : (tail == nil && i == n ? 0.075 : 0.012)) * size
                    if bobs[i].p.y < floor { bobs[i].p.y = floor }
                }
            }
            for i in 0...n {
                bobs[i].v = (bobs[i].p - past[i]) / h
                let speed = simd_length(bobs[i].v)
                if speed > 14 { bobs[i].v *= 14 / speed }
                if bobs[i].p.y < root.y + 0.02 * size { bobs[i].v *= 0.8 }
            }
        }
        chain = bobs
        var x = side
        for i in 0..<n {
            let a = local(chain[i].p), b = local(chain[i + 1].p), d = b - a
            let y = unit(d)
            x = across(x, y)
            frame(Bone.chain + i, M3(columns: (x, y, simd_cross(x, y))), a)
            stretch[Bone.chain + i] = max(0.1, simd_length(d) / length)
        }
        if tail == nil {
            let y = turnOf[Bone.chain + n - 1].columns.1
            let from = local(chain[max(0, n - 3)].p), to = local(chain[n].p)
            let d = unit(mix(y, unit(to - from), 0.6))
            let k = across(x, d)
            frame(Bone.maul, M3(columns: (k, d, simd_cross(k, d))), to)
        }
    }

    func cloth(_ dt: Float, _ fresh: Bool, _ running: Float) {
        let pelvis = turnOf[Bone.pelvis], back = pelvis.transpose
        for i in 0..<6 {
            let a = Rig.skirtAngle(i), out = V3(sinf(a), 0, -cosf(a))
            var push: Float = -0.06
            for o in [Bone.thighR, Bone.thighL] {
                let side: Float = o == Bone.thighR ? 1 : -1
                let share: Float = out.x * side > -0.1 ? 1 : 0.35
                let knee = back * (place[o + 1] - place[o]), foot = back * (place[o + 2] - place[o])
                let k = atan2f(simd_dot(knee, out) - 0.03, max(0.16, -knee.y)), f = atan2f(simd_dot(foot, out) - 0.05, max(0.3, -foot.y))
                push = max(push, max(k * 0.9, min(0.42, f * 0.5)) * share * (act == 5 && captain ? 0.55 : 1))
            }
            let fall = back * V3(0, -1, 0)
            let drop = min(0.5, max(-0.3, simd_dot(fall, out) * 0.35))
            let wind = 0.03 * sinf(Float(time.truncatingRemainder(dividingBy: 1000)) * 2.1 + Float(i) * 1.4)
            let want = min(0.85, max(push, drop + max(-0.12, min(0.16, simd_dot(drag, out) * 0.4)) + wind + max(-0.05, min(0.22, simd_dot(air, out) * 0.022))))
            if fresh { skirt[i] = want; skirtSpeed[i] = 0 } else {
                var left = min(dt, 0.1)
                while left > 1e-5 {
                    let h = min(left, 1 / 120)
                    left -= h
                    skirtSpeed[i] += ((want - skirt[i]) * 190 - skirtSpeed[i] * 15) * h
                    skirt[i] += skirtSpeed[i] * h
                }
                if skirt[i] < push { skirt[i] = push; skirtSpeed[i] = max(0, skirtSpeed[i]) }
            }
            let axis = simd_cross(V3(0, -1, 0), out)
            child(Bone.skirt + i, of: Bone.pelvis, pelvis * spin(min(1.7, skirt[i]), axis))
        }
    }

    func write(_ texture: MTLTexture) {
        slot = (slot + 1) % 4
        rows.withUnsafeMutableBufferPointer { out in
            for i in 0..<Bone.count {
                var m = turnOf[i]
                if i == Bone.charm { m = m * stretch[i] }
                if i >= Bone.chain && i < Bone.maul { m.columns.1 *= stretch[i] }
                let o = place[i] - m * joints[i]
                out[i * 3] = SIMD4(m.columns.0.x, m.columns.1.x, m.columns.2.x, o.x)
                out[i * 3 + 1] = SIMD4(m.columns.0.y, m.columns.1.y, m.columns.2.y, o.y)
                out[i * 3 + 2] = SIMD4(m.columns.0.z, m.columns.1.z, m.columns.2.z, o.z)
            }
            texture.replace(region: MTLRegionMake2D(0, row * 4 + slot, Bone.count * 3, 1), mipmapLevel: 0, withBytes: out.baseAddress!, bytesPerRow: Bone.count * 48)
        }
    }
}

private enum Cloak {
    static let geometry = """
    #pragma arguments
    texture2d<float, access::read> heroBones;
    float4 heroPulse;
    float4 heroDrag;
    #pragma varyings
    float3 heroRest;
    float3 heroBase;
    float4 heroKind;
    float4 heroTone;
    float4 heroGrime;
    #pragma body
    float heroCode = _geometry.texcoords[0].x + 0.5;
    uint heroPack = uint(heroCode);
    uint3 heroId = uint3(heroPack & 63u, (heroPack >> 6) & 63u, (heroPack >> 12) & 63u) * 3u;
    float3 heroWeight = float3(_geometry.texcoords[0].y, _geometry.texcoords[1].x, 0.0);
    heroWeight.z = max(0.0, 1.0 - heroWeight.x - heroWeight.y);
    uint heroRow = uint(heroPulse.y + 0.5);
    float4 heroA = heroBones.read(uint2(heroId.x, heroRow)) * heroWeight.x + heroBones.read(uint2(heroId.y, heroRow)) * heroWeight.y + heroBones.read(uint2(heroId.z, heroRow)) * heroWeight.z;
    float4 heroB = heroBones.read(uint2(heroId.x + 1u, heroRow)) * heroWeight.x + heroBones.read(uint2(heroId.y + 1u, heroRow)) * heroWeight.y + heroBones.read(uint2(heroId.z + 1u, heroRow)) * heroWeight.z;
    float4 heroC = heroBones.read(uint2(heroId.x + 2u, heroRow)) * heroWeight.x + heroBones.read(uint2(heroId.y + 2u, heroRow)) * heroWeight.y + heroBones.read(uint2(heroId.z + 2u, heroRow)) * heroWeight.z;
    float4 heroPoint = float4(_geometry.position.xyz, 1.0);
    float3 heroNormal = _geometry.normal;
    out.heroRest = heroPoint.xyz;
    out.heroBase = heroNormal;
    out.heroKind = float4(max(0.0, 1.0 - _geometry.texcoords[3].x - _geometry.texcoords[3].y - _geometry.texcoords[4].x), _geometry.texcoords[3].x, _geometry.texcoords[3].y, _geometry.texcoords[4].x);
    out.heroTone = float4(_geometry.texcoords[2].x, _geometry.texcoords[2].y, _geometry.texcoords[4].y, _geometry.texcoords[5].x);
    out.heroGrime = float4(_geometry.texcoords[5].y, _geometry.texcoords[6].x, _geometry.texcoords[6].y, 0.0);
    float3 heroPosed = float3(dot(heroA, heroPoint), dot(heroB, heroPoint), dot(heroC, heroPoint));
    float heroSway = _geometry.texcoords[1].y;
    float heroWave = heroPulse.x * 3.1 + heroPoint.x * 9.0 + heroPoint.z * 7.0 - heroPoint.y * 6.0;
    heroPosed += heroSway * (heroDrag.xyz * 0.3 + float3(0.011 * sin(heroWave), 0.0, 0.015 * cos(heroWave * 0.83)));
    heroPosed.y = max(heroPosed.y, 0.008 + 0.01 * heroSway * (1.0 + sin(heroPoint.x * 40.0)));
    _geometry.position.xyz = heroPosed;
    _geometry.normal = normalize(float3(dot(heroA.xyz, heroNormal), dot(heroB.xyz, heroNormal), dot(heroC.xyz, heroNormal)));
    """

    static let silhouette: String = {
        var s = geometry
        let a = s.range(of: "#pragma varyings")!, b = s.range(of: "#pragma body")!
        s.removeSubrange(a.lowerBound..<b.lowerBound)
        s = s.split(separator: "\n").filter { !$0.contains("out.hero") }.joined(separator: "\n")
        return s + "\n_geometry.position.xyz -= _geometry.normal * 0.007;"
    }()

    static let surface = """
    #pragma arguments
    texture2d<float> heroRelief;
    texture2d<float> heroSlopeU;
    texture2d<float> heroSlopeV;
    float4 heroPulse;
    float4 heroLamp;
    float4 heroEmber;
    float4 heroRim;
    float4 heroFade;
    float4 heroOwn;
    texture2d_array<float> heroAlbedo;
    texture2d_array<float> heroNormals;
    texture2d_array<float> heroPacked;
    #pragma body
    constexpr sampler heroWrap(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    float3 heroP = in.heroRest;
    float3 heroN = normalize(in.heroBase);
    float4 heroK = in.heroKind;
    float3 heroW = pow(abs(heroN), float3(6.0));
    heroW = max(heroW / (heroW.x + heroW.y + heroW.z) - 0.18, 0.0);
    heroW /= (heroW.x + heroW.y + heroW.z);
    float3 heroDX = dfdx(heroP), heroDY = dfdy(heroP);
    float4 heroBroad = heroRelief.sample(heroWrap, heroP.xy * 0.9 + heroP.z * float2(0.7, 0.4));
    float4 heroClose = heroRelief.sample(heroWrap, heroP.xy * 4.1 + heroP.z * float2(2.3, 3.1));
    float heroBlot = heroBroad.w * 0.6 + heroBroad.z * 0.4;
    float3 heroG = float3(0.0);
    float3 heroScan = float3(0.0);
    float4 heroPack = float4(0.0);
    if (heroK.x > 0.02) {
        float heroAmp = heroK.x * 0.00022 * 6.25 * 32.0 * 0.6 * (1.0 + 2.2 * heroOwn.x * step(0.25, in.heroTone.y));
        for (int heroI = 0; heroI < 3; heroI++) {
            if (heroW[heroI] < 0.01) continue;
            float2 heroU = (heroI == 0 ? heroP.zy : (heroI == 1 ? heroP.xz : heroP.xy)) * 6.25;
            float2 heroA = (heroI == 0 ? heroDX.zy : (heroI == 1 ? heroDX.xz : heroDX.xy)) * 6.25;
            float2 heroB = (heroI == 0 ? heroDY.zy : (heroI == 1 ? heroDY.xz : heroDY.xy)) * 6.25;
            float2 heroS = (float2(heroSlopeU.sample(heroWrap, heroU, gradient2d(heroA, heroB)).x, heroSlopeV.sample(heroWrap, heroU, gradient2d(heroA, heroB)).x) - 0.5) * heroAmp * heroW[heroI];
            heroG += heroI == 0 ? float3(0.0, heroS.y, heroS.x) : (heroI == 1 ? float3(heroS.x, 0.0, heroS.y) : float3(heroS.x, heroS.y, 0.0));
        }
        heroScan += heroK.x;
        heroPack += heroK.x * float4(0.5, 1.0, 0.5, 0.0);
    }
    for (int heroM = 1; heroM < 4; heroM++) {
        float heroShare = heroK[heroM];
        if (heroShare < 0.04) { heroScan += heroShare; heroPack += heroShare * float4(0.5, 1.0, 0.5, 0.0); continue; }
        float heroSize = heroM == 1 ? 3.7 : (heroM == 2 ? 2.5 : 1.35);
        float heroPush = heroM == 1 ? 0.75 : (heroM == 2 ? 0.8 : 0.4);
        for (int heroI = 0; heroI < 3; heroI++) {
            if (heroW[heroI] < 0.01) continue;
            float2 heroU = (heroI == 0 ? heroP.zy : (heroI == 1 ? heroP.xz : heroP.xy)) * heroSize;
            gradient2d heroSlope((heroI == 0 ? heroDX.zy : (heroI == 1 ? heroDX.xz : heroDX.xy)) * heroSize, (heroI == 0 ? heroDY.zy : (heroI == 1 ? heroDY.xz : heroDY.xy)) * heroSize);
            float3 heroCol; float3 heroLean; float4 heroPk;
            if (heroM == 1) {
                heroCol = heroAlbedo.sample(heroWrap, heroU, 0u, heroSlope).rgb / 0.42; heroLean = heroNormals.sample(heroWrap, heroU, 0u, heroSlope).xyz; heroPk = heroPacked.sample(heroWrap, heroU, 0u, heroSlope);
            } else if (heroM == 2) {
                heroCol = heroAlbedo.sample(heroWrap, heroU, 1u, heroSlope).rgb / float3(0.075, 0.050, 0.034); heroLean = heroNormals.sample(heroWrap, heroU, 1u, heroSlope).xyz; heroPk = heroPacked.sample(heroWrap, heroU, 1u, heroSlope);
            } else {
                heroCol = heroAlbedo.sample(heroWrap, heroU, 2u, heroSlope).rgb / float3(0.27, 0.248, 0.222); heroLean = heroNormals.sample(heroWrap, heroU, 2u, heroSlope).xyz; heroPk = heroPacked.sample(heroWrap, heroU, 2u, heroSlope); heroCol = mix(float3(1.0), mix(float3(dot(heroCol, float3(0.333))), heroCol, 0.35), 0.5); heroPk.x = mix(0.55, heroPk.x, 0.5);
            }
            heroLean = heroLean * 2.0 - 1.0;
            float heroPart = heroShare * heroW[heroI];
            float2 heroS = float2(-heroLean.x, heroLean.y) / max(heroLean.z, 0.3) * heroPart * heroPush;
            heroG += heroI == 0 ? float3(0.0, heroS.y, heroS.x) : (heroI == 1 ? float3(heroS.x, 0.0, heroS.y) : float3(heroS.x, heroS.y, 0.0));
            heroScan += min(heroCol, 2.2) * heroPart;
            heroPack += heroPk * heroPart;
        }
    }
    float3 heroPX = heroDX, heroPY = heroDY;
    float3 heroVX = dfdx(_surface.position), heroVY = dfdy(_surface.position);
    float3 heroUp = _surface.normal;
    float3 heroR1 = cross(heroVY, heroUp), heroR2 = cross(heroUp, heroVX);
    float heroDet = dot(heroVX, heroR1);
    float3 heroBend = sign(heroDet) * (dot(heroG, heroPX) * heroR1 + dot(heroG, heroPY) * heroR2);
    float3 heroFine = normalize(abs(heroDet) * heroUp - heroBend + heroUp * 1e-9);
    _surface.normal = heroFine;
    float3 heroColor = _surface.diffuse.rgb;
    heroColor *= mix(float3(1.0), heroScan, 0.85);
    heroColor *= mix(0.72 + 0.56 * heroBlot, 0.94 + 0.12 * heroBlot, heroK.x);
    float heroRough = clamp(in.heroTone.y + (heroPack.x - 0.55) * 0.45 * (1.0 - heroK.x), 0.08, 1.0);
    float heroMetal = in.heroTone.x;
    float heroTarnish = heroK.w * smoothstep(0.42, 0.62, heroBlot + heroClose.w * 0.25 - in.heroGrime.z * 0.3);
    heroColor = mix(heroColor, heroColor * float3(0.52, 0.42, 0.34), heroTarnish * 0.75);
    heroRough = mix(heroRough, 0.72, heroTarnish * 0.6);
    float heroEdge = saturate(in.heroGrime.z * (0.4 + heroClose.w + 0.3 * heroPack.z));
    heroColor = mix(heroColor, heroColor * 1.7 + 0.02, heroEdge * saturate(heroK.w + heroK.z * 0.5 + heroK.y * 0.3));
    heroRough = mix(heroRough, heroRough * 0.7, heroEdge * heroK.w);
    float heroPores = heroK.x * heroOwn.x * step(0.25, in.heroTone.y);
    heroColor *= 1.0 + heroPores * (heroClose.x * 0.48 - 0.33);
    heroRough = clamp(heroRough + heroPores * (heroBroad.x - heroClose.x) * 0.3, 0.08, 1.0);
    float heroMud = smoothstep(0.35, 0.75, in.heroGrime.y * 1.1 + (heroBlot - 0.5) * 0.7 + (heroPack.z - 0.5) * 0.35);
    heroColor = mix(heroColor, float3(0.062, 0.043, 0.027) * (0.6 + 0.8 * heroClose.z), heroMud * 0.88);
    heroMetal *= 1.0 - heroMud * 0.9;
    heroRough = mix(heroRough, 0.85, heroMud);
    float heroSoak = saturate(in.heroGrime.x + heroMud) * heroPulse.z;
    float heroWet = heroSoak * smoothstep(0.25, 0.7, heroBlot * 0.75 + 0.3 + heroN.y * 0.3);
    heroColor *= mix(1.0, 0.58, heroWet * (1.0 - heroMetal));
    heroRough = mix(heroRough, max(0.34, heroRough * 0.74), heroWet * 0.7);
    heroRough = mix(heroRough, heroRough * 0.93, heroPulse.z * heroK.x);
    _surface.diffuse = float4(heroColor, 1.0);
    _surface.metalness = heroMetal;
    _surface.roughness = clamp(heroRough, 0.05, 1.0);
    _surface.ambientOcclusion = in.heroTone.z * mix(1.0, heroPack.y, 0.8);
    float3 heroView = normalize(-_surface.position);
    float heroFacing = saturate(dot(heroFine, heroView));
    float3 heroWorld = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 heroNormalW = (scn_frame.inverseViewTransform * float4(heroFine, 0.0)).xyz;
    float3 heroTo = heroLamp.xyz - heroWorld;
    float heroFar = dot(heroTo, heroTo);
    float heroLit = heroLamp.w * saturate(dot(heroNormalW, heroTo) / sqrt(heroFar + 1e-4) * 0.8 + 0.2) / (1.0 + heroFar * 14.0);
    float3 heroGlow = heroColor * heroEmber.rgb * heroLit * in.heroTone.z * 3.2;
    heroGlow += heroK.x * (1.0 - heroMetal) * heroColor * float3(0.05, 0.02, 0.014) * (0.4 + 0.8 * heroFacing) * in.heroTone.z;
    heroGlow += heroRim.rgb * pow(1.0 - heroFacing, 3.0) * heroRim.w * in.heroTone.z;
    heroGlow += _surface.diffuse.rgb * in.heroTone.w * heroEmber.w;
    _surface.emission = float4(heroGlow, 1.0);
    """

    static let plain = surface.replacingOccurrences(of: "max_anisotropy(4)", with: "max_anisotropy(1)").replacingOccurrences(of: "float3 heroDX = dfdx(heroP), heroDY = dfdy(heroP);", with: "heroW = heroW.x > heroW.y ? (heroW.x > heroW.z ? float3(1.0, 0.0, 0.0) : float3(0.0, 0.0, 1.0)) : (heroW.y > heroW.z ? float3(0.0, 1.0, 0.0) : float3(0.0, 0.0, 1.0)); float3 heroDX = dfdx(heroP), heroDY = dfdy(heroP);")

    static let melting = surface.replacingOccurrences(of: "#pragma body", with: """
    #pragma body
    float4 heroClip = scn_frame.projectionTransform * float4(_surface.position, 1.0);
    float2 heroDot = floor(heroClip.xy / heroClip.w * heroFade.zw);
    float heroGrain = fract(52.9829189 * fract(dot(heroDot, float2(0.06711056, 0.00583715))));
    if (heroFade.x > 0.0 ? heroGrain >= heroFade.x : heroGrain < -heroFade.x) discard_fragment();
    """)

    static func textures(_ device: MTLDevice) -> [MTLTexture] {
        let n = 256
        var height = [SIMD4<Float>](repeating: .zero, count: n * n)
        func lattice(_ x: Float, _ y: Float, _ period: Int, _ seed: Int32) -> Float {
            let px = x * Float(period), py = y * Float(period)
            let ix = Int(px), iy = Int(py)
            let fx = px - Float(ix), fy = py - Float(iy)
            let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
            func g(_ a: Int, _ b: Int) -> Float { hash(Int32((ix + a) % period), Int32((iy + b) % period), seed) }
            return mix(mix(g(0, 0), g(1, 0), sx), mix(g(0, 1), g(1, 1), sx), sy)
        }
        func cells(_ x: Float, _ y: Float, _ period: Int, _ seed: Int32) -> V2 {
            let px = x * Float(period), py = y * Float(period)
            let ix = Int(px), iy = Int(py)
            var a: Float = 9, b: Float = 9
            for j in -1...1 {
                for i in -1...1 {
                    let cx = Int32((ix + i + period) % period), cy = Int32((iy + j + period) % period)
                    let dx = Float(ix + i) + hash(cx, cy, seed) - px, dy = Float(iy + j) + hash(cx, cy, seed + 9) - py
                    let d = dx * dx + dy * dy
                    if d < a { b = a; a = d } else if d < b { b = d }
                }
            }
            return V2(a.squareRoot(), b.squareRoot())
        }
        height.withUnsafeMutableBufferPointer { out in
            for y in 0..<n {
                for x in 0..<n {
                    let u = Float(x) / Float(n), v = Float(y) / Float(n)
                    let soft = lattice(u, v, 6, 1) * 0.5 + lattice(u, v, 13, 2) * 0.3 + lattice(u, v, 29, 3) * 0.2
                    let grain = lattice(u, v, 90, 4)
                    let pore = cells(u, v, 46, 5)
                    let skin = 0.35 + 0.45 * min(1, pore.x * 1.6) + 0.2 * soft
                    let threads: Float = 32
                    let tx = u * threads, ty = v * threads
                    let over = (Int(tx) + Int(ty)) % 2 == 0
                    let warp = sinf((tx - tx.rounded(.down)) * .pi), weft = sinf((ty - ty.rounded(.down)) * .pi)
                    let weave = (over ? max(warp, weft * 0.55) : max(weft, warp * 0.55)) * (0.6 + 0.4 * lattice(u, v, 32, 6)) * 0.75 + soft * 0.3
                    let c = cells(u, v, 24, 7)
                    let crease = 1 - abs(lattice(u, v, 9, 8) * 2 - 1)
                    let hide = min(1, (c.y - c.x) * 1.5) * 0.55 + soft * 0.35 + grain * 0.1 - powf(crease, 8) * 0.25
                    let dent = cells(u, v, 9, 11)
                    let metal = 0.3 + 0.35 * min(1, dent.x) + 0.3 * soft + 0.08 * grain
                    out[x + y * n] = SIMD4(skin, weave, hide, metal)
                }
            }
            var dice = Dice(state: 77)
            for _ in 0..<150 {
                var x = dice.roll(0, 256), y = dice.roll(0, 256)
                let a = dice.roll(-0.5, 0.9), deep = dice.roll(0.04, 0.16)
                for _ in 0..<Int(dice.roll(12, 80)) {
                    x += cosf(a); y += sinf(a)
                    out[(Int(x) & 255) + (Int(y) & 255) * n].w -= deep
                }
            }
        }
        var maps = [[UInt8]](repeating: [UInt8](repeating: 0, count: n * n * 4), count: 3)
        for y in 0..<n {
            for x in 0..<n {
                let o = x + y * n
                let du = (height[((x + 1) & 255) + y * n] - height[((x + 255) & 255) + y * n]) * Float(n) * 0.5 / 32
                let dv = (height[x + ((y + 1) & 255) * n] - height[x + ((y + 255) & 255) * n]) * Float(n) * 0.5 / 32
                for k in 0..<4 {
                    maps[0][o * 4 + k] = UInt8(max(0, min(1, height[o][k])) * 255)
                    maps[1][o * 4 + k] = UInt8(max(0, min(1, du[k] + 0.5)) * 255)
                    maps[2][o * 4 + k] = UInt8(max(0, min(1, dv[k] + 0.5)) * 255)
                }
            }
        }
        return maps.map { base in
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
            d.usage = .shaderRead
            d.storageMode = .shared
            let texture = device.makeTexture(descriptor: d)!
            var level = base, size = n, index = 0
            while true {
                texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: index, withBytes: level, bytesPerRow: size * 4)
                if size == 1 { break }
                let half = size / 2
                var next = [UInt8](repeating: 0, count: half * half * 4)
                for y in 0..<half {
                    for x in 0..<half {
                        for k in 0..<4 {
                            let a = (x * 2 + y * 2 * size) * 4 + k, b = a + size * 4
                            next[(x + y * half) * 4 + k] = UInt8((Int(level[a]) + Int(level[a + 4]) + Int(level[b]) + Int(level[b + 4]) + 2) / 4)
                        }
                    }
                }
                level = next
                size = half
                index += 1
            }
            return texture
        }
    }
}

private enum Banner {
    static let link: Float = 0.0875

    static func mark(_ id: Int, _ p: V2) -> Float {
        func bar(_ a: V2, _ b: V2, _ r: Float) -> Float {
            let d = b - a, t = min(1, max(0, simd_dot(p - a, d) / simd_length_squared(d)))
            return simd_distance(p, a + d * t) - r
        }
        func ring(_ c: V2, _ r: Float, _ w: Float) -> Float { abs(simd_distance(p, c) - r) - w }
        let m = V2(abs(p.x), p.y)
        func twin(_ a: V2, _ b: V2, _ r: Float) -> Float {
            let d = b - a, t = min(1, max(0, simd_dot(m - a, d) / simd_length_squared(d)))
            return simd_distance(m, a + d * t) - r
        }
        switch id {
        case 0: return min(max(ring(V2(0, 0), 0.1, 0.012), 0.03 - simd_distance(p, V2(0.075, 0.075))), min(bar(V2(-0.05, -0.05), V2(0.05, 0.05), 0.01), bar(V2(0, -0.2), V2(0, -0.135), 0.01)))
        case 1: return min(bar(V2(0, -0.19), V2(0, 0.17), 0.008), min(twin(V2(0, 0.19), V2(0.035, 0.13), 0.009), min(twin(V2(0, -0.1), V2(0.05, -0.16), 0.008), twin(V2(0.09, 0.12), V2(0.12, -0.06), 0.007))))
        case 2: return min(max(abs(p.x) - 0.03, abs(p.y) - 0.055), min(twin(V2(0.062, -0.08), V2(0.062, 0.08), 0.009), min(twin(V2(0, 0.09), V2(0.075, 0.09), 0.012), min(twin(V2(0, -0.16), V2(0.075, -0.09), 0.012), ring(V2(0, -0.185), 0.022, 0.007)))))
        case 3: return min(max(abs(p.x) - 0.085, abs(p.y - 0.09) - 0.035), min(bar(V2(0, 0.06), V2(0, -0.17), 0.012), min(twin(V2(0.05, -0.05), V2(0.11, -0.05), 0.011), twin(V2(0.08, -0.11), V2(0.13, -0.11), 0.011))))
        case 4: return min(max(abs(p.x) - 0.1, abs(p.y + 0.1) - 0.042), min(bar(V2(0, -0.06), V2(0, 0.02), 0.014), min(ring(V2(0, 0.055), 0.026, 0.008), ring(V2(0, 0.115), 0.026, 0.008))))
        case 5: return min(ring(V2(0, -0.13), 0.05, 0.012), min(bar(V2(0, -0.08), V2(0, 0.14), 0.013), min(twin(V2(0, 0.17), V2(0.09, 0.08), 0.013), twin(V2(0, -0.02), V2(0.07, -0.02), 0.011))))
        case 6: return min(twin(V2(0, -0.16), V2(0.12, 0.09), 0.011), min(twin(V2(0, 0.09), V2(0.12, 0.09), 0.011), min(bar(V2(0, -0.1), V2(0, 0.16), 0.008), simd_distance(p, V2(0, 0.0)) - 0.024)))
        default: return min(twin(V2(0.02, 0.16), V2(0.075, -0.05), 0.012), min(twin(V2(0.075, -0.05), V2(0.05, -0.13), 0.012), twin(V2(0.05, -0.13), V2(0.005, -0.12), 0.011)))
        }
    }

    static func cloth(_ id: Int, _ lod: Int) -> Clay {
        let clay = Clay(lod)
        let field = Stuff.cloth([0x3F4A4C, 0x3A424E, 0x57503C, 0x4C4A46, 0x4A231D, 0x35312A, 0x5A4628, 0x5E3B2A][id]), pale = Stuff.cloth([0xA59F8C, 0x9FA3A0, 0xA8925E, 0xA39A88, 0x9C8468, 0x8E8672, 0xA69B80, 0xB0A48A][id])
        let tall = link * 12
        func bias(_ x: Float, _ c: Float) -> Float { let d = x - c; return x - 0.085 * sinf(d * 2 * .pi) }
        clay.sheet([44, 12, 4][lod], [70, 20, 8][lod], thick: 0.003, skin: { p, _, _ in
            let f = max(0, min(10.999, p.y / link - 0.5)), i = Int(f), t = f - Float(i)
            return Skin(Bone.chain + i, Bone.chain + i + 1, Bone.chain + i, 1 - t, t)
        }, sway: { u, v in v * (0.25 + 0.5 * abs(u - 0.5)) }, paint: { p, _, _ in
            let u = 0.5 - p.x / 0.52, v = min(1, p.y / tall)
            let d = mark(id, V2(p.x, p.y - tall * 0.44))
            var s = field.toned(0.72 + 0.5 * noise(p * 11))
            let edge = min(min(u, 1 - u) * 0.52, v * tall)
            s = s.tinted(pale.tint, max(step(0.006, -0.004, d), edge < 0.03 && edge > 0.012 ? 0.7 : 0) * (0.7 + 0.3 * noise(p * 50)))
            let grime = step(0.5, 0.95, v + (noise(p * 9) - 0.5) * 0.5)
            return s.tinted(hex(0x2A231B), grime * 0.6).worn(v > 0.97 ? 0.5 : 0)
        }) { u, v in
            let u = bias(u, 0.5), v = bias(v, 0.46)
            let x = (0.5 - u) * 0.52
            let cut = tall * (1 - 0.13 * (id < 4 ? 1 - abs(u - 0.5) * 2 : abs(sinf(u * .pi * 3))) * v)
            return V3(x * (1 - 0.05 * v), v * cut, 0.014 * sinf(u * 17 + v * 3) * v + 0.008 * sinf(u * 31 + v * 7) * v)
        }
        return clay
    }
}

private struct Aide {
    let actor: Actor
    let offset: V3
    var spot = V3.zero
    var awake = false
}

final class HeroView {
    private let kiln = DispatchQueue(label: "vesper.captains", qos: .utility)
    private let shelf = NSLock()
    private var fresh: [(Int, SCNGeometry?, SCNGeometry, [Int])] = []
    private var asked = [Bool](repeating: false, count: 12)
    private var actors: [Actor] = []
    private var aides: [Aide] = []
    private let bones: MTLTexture
    private(set) var general: GeneralView?
    private var eye = V3(0, 0, 0), facing = V3(0, 0, -1), canvas = V2(2560, 1600), focal: Float = 0
    var quality = 1.0
    private(set) var triangles: [[Int]] = []
    static var trace: ((Int, Int) -> Void)?

    init(root: SCNNode) {
        let device = MTLCreateSystemDefaultDevice()!
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: Bone.count * 3, height: 96, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = .shared
        bones = device.makeTexture(descriptor: d)!
        _ = Moves.all
        var smiths = [Smith?](repeating: nil, count: 36)
        var flags = [Clay?](repeating: nil, count: 24)
        var maps: [MTLTexture] = []
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 49) { i in
            if i == 0 {
                let made = Cloak.textures(device)
                lock.withLock { maps = made }
            } else if i < 25 {
                let smith = Smith((i - 1) % 12, 1 + (i - 1) / 12)
                smith.forge()
                lock.withLock { smiths[i + 11] = smith; if let spent = HeroView.trace { spent((i - 1) % 12, 1 + (i - 1) / 12) } }
            } else {
                let made = Banner.cloth((i - 25) % 8, (i - 25) / 8)
                lock.withLock { flags[i - 25] = made }
            }
        }
        let holder = SCNNode()
        holder.name = "heroes"
        root.addChildNode(holder)
        let scans = [Scans.shared.maps(.cloth), Scans.shared.maps(.leather), Scans.shared.maps(.steel)]
        let queue = device.makeCommandQueue()!
        func stack(_ parts: [MTLTexture?], _ blank: [UInt8]) -> MTLTexture {
            let found = parts.compactMap { $0 }
            let first = found.first
            let whole = found.count == 3 && found.allSatisfy { $0.pixelFormat == first!.pixelFormat && $0.width == $0.height && $0.width >> ($0.mipmapLevelCount - 1) == 1 }
            let least = found.map(\.mipmapLevelCount).min() ?? 1
            let plan = MTLTextureDescriptor()
            plan.textureType = .type2DArray
            plan.arrayLength = 3
            plan.usage = .shaderRead
            plan.pixelFormat = whole ? first!.pixelFormat : .rgba8Unorm
            plan.width = whole ? 1 << (least - 1) : 1
            plan.height = whole ? 1 << (least - 1) : 1
            plan.mipmapLevelCount = whole ? least : 1
            plan.storageMode = whole ? .private : .shared
            let target = device.makeTexture(descriptor: plan)!
            if whole, let work = queue.makeCommandBuffer(), let pen = work.makeBlitCommandEncoder() {
                for (i, part) in found.enumerated() {
                    pen.copy(from: part, sourceSlice: 0, sourceLevel: part.mipmapLevelCount - least, to: target, destinationSlice: i, destinationLevel: 0, sliceCount: 1, levelCount: plan.mipmapLevelCount)
                }
                pen.endEncoding()
                work.commit()
                work.waitUntilCompleted()
            } else {
                for i in 0..<3 { target.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, slice: i, withBytes: blank, bytesPerRow: 4, bytesPerImage: 4) }
            }
            return target
        }
        let stacks = [("heroAlbedo", stack(scans.map { $0?.albedo }, [64, 60, 56, 255])), ("heroNormals", stack(scans.map { $0?.normal }, [128, 128, 255, 255])), ("heroPacked", stack(scans.map { $0?.packed }, [140, 255, 128, 0]))]
        func material(_ id: Int, _ row: Int, _ soft: Bool = false, _ plain: Bool = false, _ own: MTLTexture? = nil) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = NSColor.white
            material.metalness.contents = 0.0
            material.roughness.contents = 0.8
            material.shaderModifiers = [.geometry: Cloak.geometry, .surface: soft ? Cloak.melting : (plain ? Cloak.plain : Cloak.surface)]
            for (key, map) in [("heroBones", own ?? bones), ("heroRelief", maps[0]), ("heroSlopeU", maps[1]), ("heroSlopeV", maps[2])] {
                material.setValue(SCNMaterialProperty(contents: map), forKey: key)
            }
            for (key, map) in stacks {
                let p = SCNMaterialProperty(contents: map)
                p.wrapS = .repeat; p.wrapT = .repeat; p.mipFilter = .linear
                material.setValue(p, forKey: key)
            }
            material.setValue(NSValue(scnVector4: SCNVector4(1, 0, 800, 500)), forKey: "heroFade")
            let ember = id == 2 ? SCNVector4(1.0, 0.5, 0.17, 2.2) : SCNVector4(1.0, 0.27, 0.05, 2.4)
            material.setValue(NSValue(scnVector4: ember), forKey: "heroEmber")
            material.setValue(NSValue(scnVector4: SCNVector4(own == nil ? 0 : 1, 0, 0, 0)), forKey: "heroOwn")
            material.setValue(NSValue(scnVector4: SCNVector4(0.1, 0.12, 0.14, 0.1)), forKey: "heroRim")
            material.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "heroLamp")
            material.setValue(NSValue(scnVector4: SCNVector4(0, Double(row * 4), 1, 0)), forKey: "heroPulse")
            material.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "heroDrag")
            FlameField.shared.adopt(material)
            return material
        }
        func shadow(_ skin: SCNMaterial, _ own: MTLTexture? = nil) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.colorBufferWriteMask = []
            m.writesToDepthBuffer = true
            m.shaderModifiers = [.geometry: Cloak.silhouette]
            m.setValue(SCNMaterialProperty(contents: own ?? bones), forKey: "heroBones")
            m.setValue(NSValue(scnVector4: SCNVector4(0, 0, 1, 0)), forKey: "heroPulse")
            m.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "heroDrag")
            return m
        }
        for id in 0..<12 { triangles.append([0, 0] + (1..<3).map { smiths[id + $0 * 12]!.clay.faces.count / 3 }) }
        triangles.append((0..<3).map { flags[$0 * 8]!.faces.count / 3 })
        func shape(_ clay: Clay, _ skin: SCNMaterial) -> [SCNGeometry] { clay.faces.isEmpty ? [] : [clay.geometry(skin)] }
        func copy(_ base: [SCNGeometry], _ skin: SCNMaterial) -> [SCNGeometry] {
            base.map { let g = $0.copy() as! SCNGeometry; g.materials = [skin]; return g }
        }
        func bodies(_ id: Int, _ skin: SCNMaterial) -> [[SCNGeometry]] { [[], []] + (1..<3).map { shape(smiths[id + $0 * 12]!.clay, skin) } }
        let blank = SCNMaterial()
        let staff = (8..<12).map { bodies($0, blank) }
        let kinds = [0, 8, 2, 1, 3, 0, 4, 5]
        for id in 0..<8 {
            let skin = material(id, id)
            let actor = Actor(kinds[id], who: id, row: id, rig: smiths[id + 12]!.rig, shapes: bodies(id, skin), shade: smiths[id + 24]!.clay.geometry(shadow(skin)), material: skin, far: material(id, id, false, true), soft: [material(id, id, true), material(id, id, true)])
            actor.form = id
            holder.addChildNode(actor.node)
            actors.append(actor)
        }
        for i in 0..<16 {
            let id = i / 2, horn = i % 2, form = (id < 4 ? 0 : 2) + horn
            let skin = material(8, 8 + i)
            var sets = staff[form].map { copy($0, skin) }
            if horn == 0 { for k in 0..<3 { sets[k + 1].append(flags[id + k * 8]!.geometry(skin)) } }
            let actor = Actor(6 + horn, who: 8 + i, row: 8 + i, rig: smiths[20 + form]!.rig, shapes: sets, shade: smiths[32 + form]!.clay.geometry(shadow(skin)), material: skin, far: material(8, 8 + i, false, true), soft: [material(8, 8 + i, true), material(8, 8 + i, true)])
            actor.form = 8 + form
            actor.node.name = "hero-aide-\(i)"
            holder.addChildNode(actor.node)
            let side: Float = id % 2 == 0 ? 1 : -1
            aides.append(Aide(actor: actor, offset: horn == 0 ? V3(side * 0.85, 0, 0.8) : V3(-side * 0.95, 0, 0.62)))
        }
        if let folder = General.locate() {
            d.height = 4
            let own = device.makeTexture(descriptor: d)!
            general = GeneralView(folder: folder, bones: own, skin: material(9, 0, false, false, own), far: material(9, 0, false, true, own), soft: [material(9, 0, true, false, own), material(9, 0, true, false, own)], dark: shadow(blank, own))
            if let general { holder.addChildNode(general.actor.node) }
        }
    }

    func command(_ order: General.Order?, time: Double) {
        guard let general else { return }
        let a = general.actor
        guard let order, order.at.x.isFinite, order.at.y.isFinite, order.at.z.isFinite, time.isFinite else {
            if a.awake || !a.node.isHidden { a.sleep() }
            return
        }
        let rest = sight(a, order.at, time)
        general.cast()
        if a.awake && time > a.time && time - a.time < rest && simd_distance(order.at, a.root) < 0.5 { return }
        if a.awake && time == a.time && order == general.order && !a.share.contains(where: { $0 > 0 && $0 < 1 }) { return }
        general.advance(order, time)
        show(a, time, 1, general.bones)
    }

    private func ask(_ form: Int) {
        guard !asked[form] else { return }
        asked[form] = true
        kiln.async { [weak self] in
            let made = Offstage.build {
                let smith = Smith(form, 0)
                smith.forge()
                let blank = SCNMaterial()
                return (form, smith.fine.faces.isEmpty ? nil : smith.fine.geometry(blank), smith.clay.geometry(blank), [smith.fine.faces.count / 3, smith.clay.faces.count / 3])
            }
            guard let self else { return }
            self.shelf.withLock { self.fresh.append(made) }
        }
    }

    private func adopt() {
        guard asked.contains(true), let made = shelf.withLock({ fresh.isEmpty ? nil : fresh.removeFirst() }) else { return }
        triangles[made.0][0] = made.3[0]
        triangles[made.0][1] = made.3[1]
        for a in actors + aides.map(\.actor) where a.form == made.0 && !a.ready {
            for (i, shape) in [made.1, made.2].enumerated() {
                guard let shape else { continue }
                let own = made.0 < 8 ? shape : shape.copy() as! SCNGeometry
                own.materials = [a.material]
                Actor.fit(own, a.levels[i])
            }
            a.ready = true
        }
    }

    var ground: ((Float, Float) -> Float)?
    private var real: Double?

    func perch(_ id: Int, _ on: Bool) {
        guard actors.indices.contains(id) else { return }
        actors[id].soil = on ? nil : ground
        for i in [id * 2, id * 2 + 1] { aides[i].actor.soil = on ? nil : ground }
    }

    func hide(_ id: Int) {
        guard actors.indices.contains(id), actors[id].awake || !actors[id].node.isHidden else { return }
        actors[id].sleep()
        for i in [id * 2, id * 2 + 1] { aides[i].actor.sleep(); aides[i].awake = false }
    }

    func finish() {
        for form in 0..<12 { ask(form) }
        kiln.sync(flags: .barrier) {}
        for _ in 0..<12 { adopt() }
    }

    func reset() {
        actors.forEach { $0.sleep() }
        for i in aides.indices {
            aides[i].actor.sleep()
            aides[i].awake = false
        }
        general?.actor.sleep()
    }

    func probe(_ id: Int) -> [SIMD3<Float>] { [actors[id].place[Bone.handR] + actors[id].turnOf[Bone.handR] * (actors[id].rig.arm(1) * 0.07), actors[id].place[Bone.handL] + actors[id].turnOf[Bone.handL] * (actors[id].rig.arm(-1) * 0.07)] }

    func gait(_ id: Int) -> [Float] { let a = actors[id]; return [a.place[Bone.pelvis].y] + a.feet.flatMap { [a.local($0.at).z, $0.lift, $0.clock] } }
    func body(_ id: Int) -> ([SIMD3<Float>], Float, Float) { let a = actors[id]; return ([a.root] + a.feet.map { $0.at } + [Bone.head, Bone.handR, Bone.handL, Bone.pelvis].map { a.world(a.place[$0]) }, a.yaw, a.size) }

    func pose(_ id: Int, x: Double, y: Double, z: Double, heading: Double, acting: Int, actedAt: Double, hp: Double, moving: Bool, time: Double) {
        guard actors.indices.contains(id), x.isFinite, y.isFinite, z.isFinite, heading.isFinite, time.isFinite else { return }
        let a = actors[id]
        let stamp = (x, y, z, heading, acting * 2 + (moving ? 1 : 0), actedAt, time)
        if a.awake && a.stamp.0 == x && a.stamp.1 == y && a.stamp.2 == z && a.stamp.3 == heading && a.stamp.4 == stamp.4 && a.stamp.5 == actedAt && a.stamp.6 == time {
            for one in [a, aides[id * 2].actor, aides[id * 2 + 1].actor] where one.awake {
                _ = sight(one, one.root, time)
                if one.share.contains(where: { $0 > 0 && $0 < 1 }) { show(one, time, hp) }
            }
            return
        }
        a.stamp = stamp
        let rest = sight(a, a.awake ? a.root : V3(Float(x), Float(y), Float(z)), time)
        let yaw = atan2f(-cosf(Float(heading)), -sinf(Float(heading)))
        a.drive(V3(Float(x), Float(y), Float(z)), yaw, time)
        if a.awake && rest > 0 && time > a.time && time - a.time < rest && acting == a.said {
            a.node.simdPosition = a.root
            a.node.simdOrientation = simd_quatf(angle: a.yaw, axis: V3(0, 1, 0))
            return
        }
        a.said = acting
        let dt = a.awake ? Float(max(0, min(1, time - a.time))) : 0
        a.update(acting: min(5, max(0, acting)), actedAt: actedAt, hp: Float(min(1, max(0, hp))), now: time)
        show(a, time, hp)
        if id == 2 {
            a.material.setValue(NSValue(scnVector4: SCNVector4(a.lampAt.x, a.lampAt.y, a.lampAt.z, a.lamp)), forKey: "heroLamp")
            (a.soft + [a.far]).forEach { $0.setValue(a.material.value(forKey: "heroLamp"), forKey: "heroLamp") }
        }
        follow(id, a, yaw, acting, actedAt, dt, time)
    }

    func lens(_ camera: SCNNode, width: Double, height: Double, wall: Double? = nil) {
        real = wall
        adopt()
        let at = camera.simdWorldTransform
        eye = V3(at.columns.3.x, at.columns.3.y, at.columns.3.z)
        facing = -V3(at.columns.2.x, at.columns.2.y, at.columns.2.z)
        canvas = V2(Float(width), Float(height))
        let angle = Float(camera.camera?.fieldOfView ?? 48) * .pi / 360
        let across = camera.camera?.projectionDirection == .horizontal
        focal = (across ? canvas.x : canvas.y) * 0.5 / tanf(angle)
    }

    func hands() -> (closed: Float, flat: Float) { guard let a = general?.actor else { return (0, 0) }; return (simd_length(a.turnOf[Bone.handL].columns.0), simd_length(a.turnOf[General.palm].columns.0)) }

    func looks() -> [(shape: SCNGeometry, material: SCNMaterial, shadow: Bool)] {
        guard let a = actors.first, let body = a.levels[2].childNodes.first?.geometry, let shade = a.caster.geometry, let ring = a.ring.geometry, let gold = ring.firstMaterial else { return [] }
        return [(body, a.material, false), (body, a.far, false), (body, a.soft[0], false), (shade, a.dark, true), (ring, gold, false)] + (general?.looks() ?? [])
    }

    private func sight(_ a: Actor, _ at: V3, _ time: Double) -> Double {
        let d = at + V3(0, 0.45, 0) - eye
        let pixels = focal > 0 ? 0.92 * focal / max(0.3, simd_length(d)) * Float(0.6 + 0.4 * min(1, max(0, quality))) : 200
        if !a.ready && focal > 0 && pixels > (a.captain ? 230 : 380) { ask(a.form) }
        a.choose(pixels, canvas, real ?? time)
        if focal > 0 {
            let ahead = simd_dot(d, facing), aside = simd_length(d - facing * ahead)
            if ahead < -1.6 || aside > max(0, ahead) * simd_length(canvas) * 0.5 / focal + 2.5 { return 0.2 }
        }
        return pixels > 90 ? 0 : (pixels > 36 ? 1 / 32.0 : 1 / 16.0)
    }

    private func show(_ a: Actor, _ time: Double, _ hp: Double, _ own: MTLTexture? = nil) {
        a.write(own ?? bones)
        if a.node.isHidden { a.node.isHidden = false }
        a.node.simdPosition = a.root
        a.node.simdOrientation = simd_quatf(angle: a.yaw, axis: V3(0, 1, 0))
        let pulse = NSValue(scnVector4: SCNVector4(time.truncatingRemainder(dividingBy: 512), Double(a.row * 4 + a.slot), 1, 1 - hp)), drag = NSValue(scnVector4: SCNVector4(a.drag.x + a.air.x * 0.012, a.drag.y, a.drag.z + a.air.z * 0.012, 0))
        a.pulse = pulse
        a.sway = drag
        if a.share[0] > 0 || a.share[1] > 0 { a.dress(a.material) }
        if a.share[2] > 0 || a.share[3] > 0 { a.dress(a.far) }
        if a.share.contains(where: { $0 > 0 && $0 < 1 }) { a.soft.forEach { a.dress($0) } }
        a.dark.setValue(pulse, forKey: "heroPulse")
    }

    private func follow(_ id: Int, _ lead: Actor, _ yaw: Float, _ acting: Int, _ actedAt: Double, _ dt: Float, _ time: Double) {
        for i in [id * 2, id * 2 + 1] {
            let spread: Float = lead.act == 2 || lead.act == 4 ? 1.5 : 1
            let o = aides[i].offset * spread * lead.size, c = cosf(lead.yaw), s = sinf(lead.yaw)
            let tight: Float = lead.soil == nil && ground != nil ? 0.62 : 1
            var goal = lead.root + V3(o.x * c + o.z * s, 0, -o.x * s + o.z * c) * tight
            if lead.soil != nil, let ground { goal.y = ground(aides[i].spot.x, aides[i].spot.z) }
            var act = lead.act == 3 ? 3 : (lead.act == 5 ? 5 : 0)
            if !aides[i].awake || dt <= 0 || simd_distance(goal, aides[i].spot) > 6 {
                if !aides[i].awake || dt > 0 { aides[i].spot = goal }
                aides[i].awake = true
            } else if act != 5 {
                aides[i].spot.y = goal.y
                let d = goal - aides[i].spot, far = simd_length(d)
                let pace = min(5.6, max(0, far - 0.12) * 3.4)
                if far > 1e-4 { aides[i].spot += d / far * min(far, pace * dt) }
                if pace > 0.3 && act == 0 { act = 1 }
            }
            let since = act == 3 || act == 5 ? lead.actAt : 0
            let one = aides[i].actor
            let rest = max(sight(one, one.awake ? one.root : aides[i].spot, time), one.tall > 330 ? 0 : 1 / 40.0)
            one.drive(aides[i].spot, yaw, time)
            if one.awake && time > one.time && time - one.time < rest && act == one.said {
                one.node.simdPosition = one.root
                one.node.simdOrientation = simd_quatf(angle: one.yaw, axis: V3(0, 1, 0))
                continue
            }
            one.said = act
            aides[i].actor.update(acting: act, actedAt: since, hp: 1, now: time)
            show(aides[i].actor, time, 1)
        }
    }

    func mark(_ id: Int, selected: Bool) {
        guard actors.indices.contains(id) else { return }
        if actors[id].ring.isHidden == selected { actors[id].ring.isHidden = !selected }
    }
}

private extension Smith {
    static let sheath = (at: V3(-0.232, 0.985, -0.075), along: unit(V3(-0.1, -0.72, 0.6)))

    func rings(_ columns: Int, _ rows: Int, _ s: Stuff, skin: (V3) -> Skin, out facing: (V3) -> V3, shape: (Float, Float) -> V3) {
        clay.sheet(columns, max(4, rows), thick: 0.007, skin: { p, _, _ in skin(p) }, paint: { _, _, _ in s.toned(0.5) }, shape: shape)
        guard lod == 0 else { return }
        for r in (rows - 1)...rows {
            for c in 0..<columns {
                let u = (Float(c) + (r % 2 == 0 ? 0.25 : 0.75)) / Float(columns), v = Float(r) / Float(rows), e: Float = 0.01
                let p = shape(u, v), x = unit(shape(min(1, u + e), v) - shape(max(0, u - e), v)), y0 = unit(shape(u, max(0, v - e)) - shape(u, min(1, v + e)))
                var n = unit(simd_cross(x, y0))
                if simd_dot(n, facing(p)) < 0 { n = -n }
                let y = unit(simd_cross(n, x)), tip = (r % 2 == 0 ? Float(0.42) : -0.42), up = y * cosf(tip) + n * sinf(tip), out = simd_cross(x, up)
                let tone = s.toned(0.7 + 0.6 * hash(Int32(c), Int32(r), 5)), k = skin(p), o = p + n * 0.0045
                var last: [UInt32] = []
                for i in 0...6 {
                    let a = Float(i) / 6 * 2 * .pi, d = x * cosf(a) + up * sinf(a)
                    let ring = (0..<3).map { j -> UInt32 in
                        let b = Float(j) / 3 * 2 * .pi, m = d * cosf(b) + out * sinf(b)
                        return clay.add(o + d * 0.0082 + m * 0.0021, m, tone, k, 0.85)
                    }
                    if i > 0 { for j in 0..<3 { clay.quad(last[j], ring[j], ring[(j + 1) % 3], last[(j + 1) % 3]) } }
                    last = ring
                }
            }
        }
    }

    func slab(_ columns: Int, _ rows: Int, thick: Float, roll: Float, _ s: Stuff, ring: Bool = false, top: Bool = false, skin: @escaping (V3, Float) -> Skin, shape: @escaping (Float, Float) -> V3) {
        clay.sheet(columns, rows, thick: thick, ring: ring, skin: { p, _, v in skin(p, v) }, paint: { p, u, v in s.toned(0.75 + 0.5 * noise(p * 19)).worn(v > 0.94 ? 0.7 : 0) }, shape: shape)
        func hem(_ points: [V3], _ v: Float, _ closed: Bool) {
            clay.tube(points, { roll * (0.86 + 0.32 * noise(V3($0 * 23, v * 5, roll * 900))) }, 8, s.toned(1.15), closed: closed) { skin($0, v) }
        }
        hem((0...columns).map { shape(Float($0) / Float(columns), 1) }, 1, ring)
        if top { hem((0...columns).map { shape(Float($0) / Float(columns), 0) }, 0, ring) }
        if !ring { for u in [Float(0), 1] { hem((0...rows).map { shape(u, Float($0) / Float(rows)) }, 0.5, false) } }
    }

    func kilt(_ base: [V3], from: Float, to: Float, top: Float, bottom: Float, grow: Float, flare: Float, thick: Float, roll: Float, seed: Float, _ s: Stuff) {
        let n = Float(base.count - 1)
        slab(Int((to - from) * 17), 14, thick: thick, roll: roll, s, skin: { p, _ in self.drape(p, (0.985 - p.y) / 0.5) }) { u, v in
            let b = mix(from, to, u), t = (b / (2 * .pi) - (b / (2 * .pi)).rounded(.down)) * n, i = min(Int(n) - 1, Int(t)), a = mix(base[i], base[i + 1], t - Float(i)), d = V3(sinf(b), 0, -cosf(b))
            let edge = min(u, 1 - u) * (to - from)
            let low = bottom + 0.05 * (noise(V3(b * 1.7, seed, 2)) - 0.5) + 0.035 * step(0.22, 0, edge)
            let fold = 0.013 * sinf(b * 5.3 + seed + v) * v + 0.006 * sinf(b * 12 + seed * 3 + v * 3) * v
            return V3(a.x, mix(top, low, v), a.z) + d * (grow + flare * powf(v, 0.85) + fold)
        }
    }

    func leg(_ side: Float, _ y: Float, _ a: Float) -> V3 { body.land(V3(side * 0.103, y, 0.012), V3(sinf(a), 0, -cosf(a)), from: 0.095).0 }

    func puttee(_ side: Float, _ low: Float, _ high: Float, _ s: Stuff) {
        let turns = (high - low) / 0.034, bone = Skin(side > 0 ? Bone.shinR : Bone.shinL), n = Int(turns * 15)
        do {
            slab(n, 2, thick: 0.004, roll: 0.0032, s, skin: { _, _ in bone }) { u, v in
                let a = u * turns * 2 * .pi * side + 0.7, y = mix(high, low, u) - (v - 0.5) * 0.045 + 0.006 * sinf(a * 0.63 + 2)
                return self.leg(side, max(0.1, y), a) + V3(sinf(a), 0, -cosf(a)) * (0.004 + 0.0055 * v + 0.002 * sinf(a * 3.3 + u * 9))
            }
        }
        for k in 0..<2 {
            let y0 = mix(low, high, 0.3 + 0.45 * Float(k))
            clay.tube((0...28).map { let a = Float($0) / 28 * 2 * .pi; return self.leg(side, y0 + 0.02 * sinf(a + Float(k) * 2), a) + V3(sinf(a), 0, -cosf(a)) * 0.0135 }, { _ in 0.0052 }, 5, .hide(0x2A1E16), flat: 0.7, closed: true) { _ in bone }
        }
    }

    func shoe(_ side: Float) {
        let hide = Stuff.hide(0x3A2C20), dark = Stuff.hide(0x1C1510)
        let c = V3(side * 0.105, 0.05, -0.04)
        func out(_ a: Float, _ y: Float) -> V3 { let d = unit(V3(sinf(a) * 0.42, 0, -cosf(a))); return body.land(V3(c.x, y, c.z), d, from: 1 / (powf(d.x / 0.07, 2) + powf(d.z / 0.19, 2)).squareRoot()).0 }
        clay.tube((0...36).map { let a = Float($0) / 36 * 2 * .pi, q = out(a, 0.021); return q + unit(V3(q.x - c.x, 0, q.z - c.z)) * 0.002 }, { 0.0075 + 0.0015 * sinf($0 * 60) }, 6, dark, flat: 0.8, closed: true) { p in Skin(p.z < -0.1 ? (side > 0 ? Bone.toeR : Bone.toeL) : (side > 0 ? Bone.footR : Bone.footL)) }
        slab(12, 6, thick: 0.007, roll: 0.0042, hide, top: true, skin: { p, _ in Skin(side > 0 ? Bone.toeR : Bone.toeL, side > 0 ? Bone.footR : Bone.footL, 0, step(-0.07, -0.11, p.z), 1 - step(-0.07, -0.11, p.z)) }) { u, v in
            let a = (u - 0.5) * 2.7, z = mix(-0.085, -0.152, v)
            return self.body.land(V3(c.x + side * 0.001, 0.035, z), unit(V3(sinf(a), cosf(a) + 0.12, -0.35 * v)), from: 0.12).0 + V3(sinf(a) * 0.004, 0.0045, -0.003 * v)
        }
        for (y, tilt) in [(Float(0.105), Float(0.03)), (0.125, -0.024)] {
            clay.tube((0...26).map { let a = Float($0) / 26 * 2 * .pi, d = V3(sinf(a), 0, -cosf(a)); return body.land(V3(side * 0.104, y + tilt * cosf(a), 0.016), d, from: 0.12).0 + d * 0.004 }, { _ in 0.0062 }, 6, dark.toned(1.5), flat: 0.7, closed: true) { _ in Skin(side > 0 ? Bone.footR : Bone.footL, side > 0 ? Bone.shinR : Bone.shinL, 0, 0.6, 0.4) }
        }
        for m in [Float(-1), 1] { clay.tube(curve([V3(side * 0.104 + m * 0.01, 0.118, -0.045), V3(side * 0.104 + m * 0.032, 0.112, -0.066), V3(side * 0.104 + m * 0.04, 0.088, -0.07)], 4), { _ in 0.0036 }, 5, dark.toned(1.7)) { _ in Skin(side > 0 ? Bone.footR : Bone.footL) } }
        clay.tube((0...30).map { let a = Float($0) / 30 * 2 * .pi; return self.leg(side, 0.385 + 0.008 * sinf(a * 2 + side), a) + V3(sinf(a), 0, -cosf(a)) * 0.006 }, { 0.0155 + 0.003 * sinf($0 * 31) }, 8, hide.toned(1.3), closed: true) { _ in Skin(side > 0 ? Bone.shinR : Bone.shinL) }
    }

    func spoils() {
        let across4: [Float] = [0, 0.23, 0.46, 0.73, 1], down: [[Float]] = [[0, 0.3, 0.66, 1], [0, 0.38, 0.61, 1], [0, 0.27, 0.72, 1], [0, 0.42, 0.7, 1]]
        let cloths = [0x3F4A4C, 0x57503C, 0x4A231D, 0x3A424E, 0x5A4628, 0x4C4A46, 0x35312A, 0x5E3B2A]
        func place(_ u: Float, _ v: Float) -> (Int, Int, Float, V2) {
            var c = 0
            let x = u + 0.012 * sinf(v * 9 + 1)
            while c < 3 && x > across4[c + 1] { c += 1 }
            var r = 0
            let y = v + 0.012 * sinf(u * 14)
            while r < 2 && y > down[c][r + 1] { r += 1 }
            let a = V2(across4[c], down[c][r]), b = V2(across4[c + 1], down[c][r + 1]), size = V2(1.02, 1.2)
            var near: Float = 1
            if c > 0 { near = min(near, (x - a.x) * size.x) }
            if c < 3 { near = min(near, (b.x - x) * size.x) }
            if r > 0 { near = min(near, (y - a.y) * size.y) }
            if r < 2 { near = min(near, (b.y - y) * size.y) }
            return (c, r, near, (V2(x, y) - (a + b) * 0.5) * size)
        }
        func emblem(_ c: Int, _ r: Int, _ q: V2) -> Float {
            let list: [Int: (Int, Float)] = [1: (0, 2.9), 5: (2, 0.25), 6: (6, 3.3), 8: (4, -0.2), 3: (1, 1.6), 10: (5, 0.12)]
            guard let (mark, turn) = list[c * 3 + r] else { return 1 }
            let p = V2(q.x * cosf(turn) + q.y * sinf(turn), q.x * sinf(turn) - q.y * cosf(turn))
            return Banner.mark(mark, p * 1.45) / 1.45
        }
        func form(_ u: Float, _ v: Float) -> V3 {
            let open = mix(1.02, 1.95, step(0.1, 0.42, v)), b = open + (2 * Float.pi - 2 * open) * u
            let side = abs(sinf(b)), fall = max(0, (v - 0.2) / 0.8)
            let wide: Float = v < 0.2 ? mix(0.118, 0.235, sinf(v / 0.2 * 1.571)) : mix(0.235, 0.3, fall)
            let deep: Float = v < 0.2 ? mix(0.118, 0.2, sinf(v / 0.2 * 1.571)) : mix(0.2, 0.33, powf(fall, 0.8))
            let long = 1.12 + 0.07 * noise(V3(u * 7, 2, 5)) - 0.05 * side
            var p = V3(sinf(b) * wide, (v < 0.2 ? 1.51 - 0.085 * powf(v / 0.2, 1.7) : 1.425 - fall * long), 0.02 - cosf(b) * deep)
            let d = V3(sinf(b), 0, -cosf(b))
            for _ in 0..<5 { p += d * max(0, 0.016 - body.value(p)) }
            let hang = powf(fall, 0.7)
            p += d * hang * (0.026 * sinf(b * 6.5 + 0.9 * sinf(b * 2.3) + v * 0.8) + 0.011 * sinf(b * 15 + v * 2.4))
            return p
        }
        func relief(_ u: Float, _ v: Float) -> V3 {
            let (c, r, near, q) = place(u, v), p = form(u, v), e: Float = 0.006
            var n = unit(simd_cross(form(u, min(1, v + e)) - form(u, max(0, v - e)), form(min(1, u + e), v) - form(max(0, u - e), v)))
            if simd_dot(n, V3(p.x, 0.1, p.z)) < 0 { n = -n }
            return p + n * (hash(Int32(c), Int32(r), 9) * 0.005 + 0.005 * step(0.024, 0.014, near) - 0.007 * step(0.009, 0.002, near) + 0.0085 * step(0.004, -0.003, emblem(c, r, q)))
        }
        let skin: (V3, Float) -> Skin = { p, v in
            if p.y > 1.12 {
                let wing = 0.45 * step(0.19, 0.32, abs(p.x)) * step(1.12, 1.28, p.y), arm = step(0.15, 0.25, abs(p.x)) * step(1.3, 1.42, p.y) * 0.4 * (1 - wing), low = (1 - step(1.12, 1.3, p.y)) * (1 - wing)
                return Skin(Bone.chest, p.y > 1.3 ? (p.x > 0 ? Bone.clavR : Bone.clavL) : Bone.spine, p.x > 0 ? Bone.upperR : Bone.upperL, 1 - wing - arm - low, arm + low)
            }
            if p.y > 0.96 { let t = step(0.96, 1.12, p.y); return Skin(Bone.spine, Bone.pelvis, Bone.pelvis, t, 1 - t) }
            return self.drape(p, (0.96 - p.y) / 0.6)
        }
        clay.sheet([124, 44, 14][lod], [124, 40, 9][lod], thick: 0.006, skin: { p, _, v in skin(p, v) }, sway: { _, v in v * v * 0.5 }, paint: { p, u, v in
            let (c, r, near, q) = place(u, v)
            let base = Stuff.cloth(cloths[(c * 3 + r * 5) % 8])
            return base.toned(0.7 + 0.5 * noise(p * 12)).tinted(hex(0x9C907A), step(0.003, -0.002, emblem(c, r, q)) * 0.7).worn(near < 0.008 || v > 0.98 ? 0.6 : 0)
        }, shape: relief)
        if lod == 0 {
            let cord = Stuff.hide(0x54462F)
            func stitch(_ a: V2, _ b: V2) {
                let m = (a + b) * 0.5, p = form(m.x, m.y), e: Float = 0.006
                var n = unit(simd_cross(form(m.x, min(1, m.y + e)) - form(m.x, max(0, m.y - e)), form(min(1, m.x + e), m.y) - form(max(0, m.x - e), m.y)))
                if simd_dot(n, V3(p.x, 0.1, p.z)) < 0 { n = -n }
                clay.tube([form(a.x, a.y) + n * 0.005, p + n * 0.0125, form(b.x, b.y) + n * 0.005], { _ in 0.003 }, 3, cord.toned(0.4 + 0.9 * noise(p * 23) * (0.6 + 0.8 * noise(p * 190)))) { skin($0, m.y) }
            }
            for c in 1..<4 { for i in 1..<30 { let v = Float(i) / 30, u = across4[c] - 0.012 * sinf(v * 9 + 1), s = 0.004 * (hash(Int32(i), Int32(c), 2) - 0.5); stitch(V2(u - 0.015, v + s), V2(u + 0.015, v - s)) } }
            for c in 0..<4 { for r in 1..<3 { for i in 1..<7 { let u = mix(across4[c], across4[c + 1], Float(i) / 7), v = down[c][r] - 0.012 * sinf(u * 14), s = 0.004 * (hash(Int32(i), Int32(c), Int32(r)) - 0.5); stitch(V2(u + s, v - 0.013), V2(u - s, v + 0.013)) } } }
        }
        let roll = Stuff.cloth(0x4C4A46)
        for k in 0..<2 {
            clay.tube((0...30).map { let u = Float($0) / 30; return form(u, 0.03 + Float(k) * 0.035) + V3(0, 0.012 - Float(k) * 0.006, 0) + unit(V3(form(u, 0).x, 0, form(u, 0).z)) * 0.008 }, { t in (0.021 - Float(k) * 0.004) * (0.8 + 0.25 * sinf(t * 23 + Float(k))) * max(0.12, min(1, min(t, 1 - t) * 26)).squareRoot() }, 9, roll.toned(1 - Float(k) * 0.2)) { skin($0, 0) }
        }
        let a = form(0, 0.07), b = form(1, 0.07)
        let tie = (0...14).map { i -> V3 in
            let t = Float(i) / 14, m = mix(b, a, t), d = unit(V3(m.x * 0.8, 0, -0.14)), y = m.y - 0.075 * sinf(t * .pi)
            if i == 0 || i == 14 { return m }
            return body.land(V3(0, y, 0), d, from: 0.4).0 + d * 0.011
        }
        rope(tie, 0.0075, .hide(0x6A5636), skin: { self.bind($0) })
        for p in [a, b] {
            let n = unit(V3(p.x * 0.45, 0.16, -0.14)), y = across(unit(V3(p.x > 0 ? -0.35 : 0.35, 1, 0)), n), x = simd_cross(y, n), o = p + n * 0.026 - V3(0, 0.016, 0), brass = Stuff.ore(0x75613F, 0.45), hold = Skin(Bone.chest)
            clay.tube((0..<20).map { let t = Float($0) / 20 * 2 * .pi, c = cosf(t), q = sinf(t); return o + x * (0.031 * c * (1 + 0.18 * q * q)) + y * (0.026 * q * (1 + 0.18 * c * c)) }, { _ in 0.0058 }, 8, brass, closed: true) { _ in hold }
            clay.tube([o - x * 0.033 + n * 0.003, o + n * 0.008, o + x * 0.033 + n * 0.0065], { 0.0042 - 0.0014 * $0 }, 7, brass.toned(0.85)) { _ in hold }
            clay.block(o - n * 0.006, V3(0.043, 0.017, 0.006), M3(columns: (x, y, simd_cross(x, y))), .hide(0x2A1E16), hold, bevel: 0.35)
            clay.stud(o - x * 0.037, n, 0.0062, brass, hold)
        }
    }

    func brace() {
        let wood = Stuff.wood(0x4A3A2A), strap = Stuff.hide(0x2A1E16), rag = Stuff.cloth(0x6A604C)
        let shin = Skin(Bone.shinL), slats: [Float] = [-1.62, 1.55, 3.1]
        let c = V3(-0.102, 0, 0.01)
        func leg(_ y: Float, _ a: Float) -> V3 { body.land(c + V3(0, y, 0), V3(sinf(a), 0, -cosf(a)), from: 0.095).0 }
        for a in slats {
            let d = V3(sinf(a), 0, -cosf(a)), high = leg(0.53, a) + d * 0.017, low = leg(0.15, a) + d * 0.024, y = unit(high - low), z = across(-d, y)
            clay.block((high + low) * 0.5, V3(0.018, simd_distance(high, low) * 0.5 + 0.02, 0.0075), M3(columns: (simd_cross(y, z), y, z)), wood, shin)
        }
        for y in [Float(0.17), 0.29, 0.435, 0.545] {
            for k in 0..<2 {
                clay.tube((0...30).map { let a = Float($0) / 30 * 2 * .pi, near = slats.map { abs(atan2f(sinf(a - $0), cosf(a - $0))) }.min()!; return leg(y + (Float(k) - 0.5) * 0.013 * sinf(a + y * 9) + Float(k) * 0.012, a) + V3(sinf(a), 0, -cosf(a)) * (y < 0.4 ? 0.0145 : 0.004) + V3(sinf(a), 0, -cosf(a)) * (0.018 * step(0.5, 0.2, near)) }, { _ in 0.0075 }, 6, strap, flat: 0.7, closed: true) { _ in shin }
            }
            clay.stud(leg(y + 0.006, 0.4) + V3(0.39, 0, -0.92) * 0.022, V3(0.39, 0, -0.92), 0.014, strap, shin)
        }
        for i in 0..<3 {
            let y = 0.465 + Float(i) * 0.021
            clay.tube((0...18).map { let a = Float($0) / 18 * 2 * .pi; return leg(y + 0.008 * sinf(a + Float(i)), a) + V3(sinf(a), 0, -cosf(a)) * 0.004 }, { _ in 0.0125 }, 6, rag.toned(0.8 + 0.1 * Float(i)), flat: 0.6, closed: true) { _ in Skin(Bone.shinL, Bone.thighL, Bone.shinL, 0.6, 0.4) }
        }
    }

    func general() {
        rig.wide = 0.234
        let hide = Stuff.hide(0x43362A, 0.8), under = Stuff.hide(0x5C4E3C, 0.85), dark = Stuff.hide(0x241B15), iron = Stuff.ore(0x57544F, 0.5), mail = Stuff.ore(0x4E4B47, 0.52), bone = Stuff(tint: hex(0x463D2C), rough: 0.68)
        kit[Mat.cloth] = hide; kit[Mat.sleeve] = under; kit[Mat.fore] = dark.toned(1.4); kit[Mat.legs] = .hide(0x382E24, 0.8)
        kit[Mat.boot] = .hide(0x2C2119); kit[Mat.trim] = dark; kit[Mat.sole] = .hide(0x100D0B)
        figure(bulk: 1.2, belly: 1.22, pad: 0.012, limb: 1.12, gather: 1.05)
        body.egg(V3(0, 1.4, 0.1), V3(0.2, 0.13, 0.094), 0.06, Mat.cloth)
        for m in [Float(1), -1] {
            let e = rig.elbow(m), d = rig.arm(m), s = rig.shoulder(m)
            body.egg(e + d * 0.085, V3(0.056, 0.1, 0.053), 0.03, Mat.fore, turn: M3(columns: (simd_cross(d, V3(0, 0, 1)), d, V3(0, 0, 1))))
            body.egg(s + d * 0.03 + V3(0, 0.008, 0), V3(0.088, 0.085, 0.088), 0.05, Mat.sleeve)
        }
        let fold = body.bump
        body.bump = { p in
            guard p.y < 0.45 else { return fold?(p) ?? 0 }
            let side: Float = p.x < 0 ? -1 : 1, x = p.x - side * 0.104
            let ankle = expf(-powf((p.y - 0.125) / 0.05, 2)), toe = expf(-powf((p.z + 0.075) / 0.028, 2)) * step(0.03, 0.05, p.y), shaft = step(0.15, 0.24, p.y)
            var v = 0.0062 * ankle * sinf(p.y * 165 + p.z * 32 + x * 22 * side) + 0.0034 * toe * sinf(p.z * 260 + x * 30)
            v += 0.0052 * shaft * sinf(p.y * 74 + sinf(atan2f(x, p.z) * 1.0 + side) * 2.1)
            return v + (noise(p * 24) - 0.5) * 0.005
        }
        body.egg(V3(0, 1.08, -0.05), V3(0.15, 0.13, 0.115), 0.06, Mat.cloth)
        body.cone(V3(0, 1.42, 0.015), V3(0, 1.5, -0.036), 0.128, 0.102, 0.05, Mat.cloth)
        castBody { p, _, m, s in s.toned(m == Mat.cloth ? 0.75 + 0.5 * noise(p * V3(20, 7, 20)) : 1) }
        let base = (0..<65).map { i -> V3 in let b = Float(i) / 64 * 2 * .pi, d = V3(sinf(b), 0, -cosf(b)); return self.body.land(V3(0, 0.985, 0), d, from: 0.4).0 }
        rings(82, 13, mail, skin: { p in self.drape(p, (0.985 - p.y) / 0.5) }, out: { V3($0.x, 0, $0.z) }) { u, v in
            let i = min(63, Int(u * 64)), a = mix(base[i], base[i + 1], u * 64 - Float(i)), b = u * 2 * .pi, d = V3(sinf(b), 0, -cosf(b))
            return V3(a.x, mix(0.8, 0.625, v) + 0.012 * sinf(b * 3), a.z) + d * (0.062 + 0.016 * v + 0.011 * sinf(b * 5 + 0.6))
        }
        for (i, j) in [(Float(0.1), Float(1.62)), (1.5, 3.2), (3.08, 4.8), (4.66, 6.18)] { kilt(base, from: i, to: j, top: 0.985, bottom: 0.5, grow: 0.008 + (i > 1 && i < 4 ? 0.004 : 0), flare: 0.05, thick: 0.013, roll: 0.0105, seed: i * 3, under) }
        for (i, j) in [(Float(0.3), Float(1.75)), (1.6, 3.3), (3.15, 4.75), (4.6, 5.98)] { kilt(base, from: i, to: j, top: 1.0, bottom: 0.745, grow: 0.018 + (i > 1 && i < 4 ? 0.006 : 0), flare: 0.088, thick: 0.017, roll: 0.0135, seed: i * 5 + 1, hide) }
        for side in [Float(1), -1] {
            let s = rig.shoulder(side), d = rig.arm(side), x = V3(0, 0, 1), y = simd_cross(d, x)
            rings(26, 8, mail, skin: { p in self.bind(p) }, out: { let q = $0 - s; return q - d * simd_dot(q, d) }) { u, v in
                let a = u * 2 * Float.pi * side
                return s + d * mix(0.15, 0.255, v) + (x * cosf(a) + y * sinf(a)) * (0.079 + 0.006 * v + 0.003 * sinf(a * 4))
            }
            slab(30, 9, thick: 0.016, roll: 0.012, hide, ring: true, skin: { p, v in let t = step(0.05, 0.5, v), o = side > 0 ? Bone.upperR : Bone.upperL; return Skin(o, o - 1, o, t, 1 - t) }) { u, v in
                let a = -u * 2 * Float.pi * side
                return s + d * mix(0.0, 0.175 + 0.014 * sinf(a * 2 + side), v) + (x * cosf(a) + y * sinf(a)) * (0.094 + 0.012 * v + 0.005 * sinf(a * 4 + 1) * v)
            }
        }
        let trunk = Form()
        trunk.blobs = body.blobs.filter { $0.stuff == Int32(Mat.cloth) }
        for k in 0..<2 {
            let y0: Float = 1.4 - Float(k) * 0.155, wide: Float = k == 0 ? 2.75 : 6.28
            slab(k == 0 ? 34 : 64, 10, thick: 0.018, roll: 0.0135, hide.toned(1.15 - 0.15 * Float(k)), ring: k == 1, skin: { p, _ in self.bind(p) }) { u, v in
                let a = (u - 0.5) * (k == 0 ? mix(1.7, 2.9, step(0, 0.5, v)) : wide), d = V3(sinf(a), 0, -cosf(a)), y = y0 - v * (0.2 + 0.022 * sinf(a * 1.7 + Float(k) * 2) + 0.016 * sinf(a * 3.9 + 1))
                let sag = 0.005 * sinf(v * 11 + a * 2.3) * v + 0.004 * sinf(a * 9 + v * 4)
                return trunk.land(V3(0, y, 0), d, from: 0.34).0 + d * (0.004 + Float(1 - k) * 0.012 + v * 0.013 + sag)
            }
            for i in 0..<4 { let a = (Float(i) / 3 - 0.5) * 1.7, d = V3(sinf(a), 0, -cosf(a)), q = trunk.land(V3(0, y0 - 0.035, 0), d, from: 0.34).0; clay.tube([q + d * 0.027 + V3(-0.017, 0.004, 0), q + d * 0.034, q + d * 0.027 + V3(0.017, -0.004, 0)], { 0.0078 - 0.004 * abs($0 - 0.5) }, 7, bone.toned(0.4 + 0.75 * hash(Int32(i), Int32(y0 * 100), 6))) { _ in self.bind(q) } }
        }
        for i in 0..<3 {
            let o = rig.shoulder(1), d = rig.arm(1), out0 = unit(V3(0.82, 0.57, 0)), m = basis(out0, V3(0, 0, 1)), t = Float(i), c = o + d * (t * 0.052) + out0 * (0.024 - t * 0.003)
            slab(18, 7, thick: 0.015, roll: 0.0115, hide.toned(1.15 - t * 0.08), top: i > 0, skin: { _, _ in Skin(Bone.upperR, Bone.clavR, Bone.chest, i == 0 ? 0.45 : 0.85, i == 0 ? 0.45 : 0.15) }) { u, v in
                let a = (u - 0.5) * 3.3, b = 0.12 + v * (i == 0 ? 1.35 : 0.72) + (i == 0 ? 0 : 0.66)
                let q = V3(cosf(b), sinf(b) * sinf(a), sinf(b) * cosf(a))
                return c + m * V3(q.x * 0.118, q.y * 0.13, q.z * 0.118)
            }
        }
        belt(1.0, 0.062, dark, buckle: iron, grow: 0.034, thick: 0.011)
        sash(-1, 0.045, dark, grow: 0.026)
        for k in 0..<3 {
            let y = 1.452 + Float(k) * 0.029, wide = 0.128 - Float(k) * 0.007
            clay.tube((0...40).map { let a = Float($0) / 40 * 2 * .pi; return V3(sinf(a) * (wide + 0.006 * sinf(a * 3 + Float(k) * 2)), y + 0.012 * sinf(a * 2 + Float(k) * 1.9) + 0.012 * cosf(a) * -1, 0.004 - cosf(a) * (wide + 0.004)) }, { 0.0215 + 0.004 * sinf($0 * 25.13 + Float(k) * 2) }, 9, under.toned(0.8 + 0.15 * Float(k)), flat: 0.8, closed: true) { self.bind($0) }
        }
        for side in [Float(1), -1] {
            let w = rig.wrist(side), d = rig.arm(side), x = V3(0, 0, 1), y = simd_cross(d, x), bone = Skin(side > 0 ? Bone.twistR : Bone.twistL)
            slab(26, 8, thick: 0.011, roll: 0.0085, dark.toned(1.3), ring: true, top: true, skin: { _, _ in bone }) { u, v in
                let a = -u * 2 * Float.pi * side
                return w - d * mix(0.15, 0.008, v) + (x * cosf(a) + y * sinf(a)) * (mix(0.066, 0.05, v) + 0.0022 * sinf(a * 3 + v * 7))
            }
            for v in [Float(0.12), 0.075, 0.035] { clay.tube((0...22).map { let a = Float($0) / 22 * 2 * .pi; return w - d * (v + 0.006 * sinf(a + v * 40)) + (x * cosf(a) + y * sinf(a)) * (0.0565 + v * 0.107) }, { _ in 0.0058 }, 6, dark, flat: 0.7, closed: true) { _ in bone } }
        }
        spoils()
        puttee(1, 0.15, 0.37, under)
        puttee(-1, 0.15, 0.37, under)
        for m in [Float(1), -1] { shoe(m) }
        brace()

        let hang = Skin(Bone.pelvis, Bone.skirt, Bone.skirt + 5, 0.7, 0.15)
        for i in 0..<6 {
            let x = -0.075 + Float(i) * 0.014, q = body.land(V3(x, 0.97, 0), V3(0, 0, -1), from: 0.4).0 + V3(0, -0.02, -0.045), long = 0.1 + 0.022 * Float((i * 5) % 4)
            clay.tube([q + V3(0, 0.03, 0.012), q, q + V3(x * 0.1, -long * 0.6, -0.006), q + V3(x * 0.15, -long, -0.002)], { _ in 0.0034 }, 5, .cloth(0x7A6C50)) { _ in hang }
            if lod < 2 { for k in 0...(i % 3 + 1) { clay.turn([V2(0, -0.008), V2(0.007, -0.004), V2(0.007, 0.004), V2(0, 0.008)], at: q + V3(x * 0.1, -long * (0.3 + 0.22 * Float(k)), -0.005), matrix_identity_float3x3, 6, .cloth(0x7A6C50), hang) } }
        }

        let flesh = hex(0x57533F)
        face = Face(width: 1.15, size: 1.1, jaw: 2.25, chin: 1.95, nose: 0.88, bridge: -0.007, wing: 2.2, lips: 1.2, brow: 2.7, cheek: 1.75, age: 1.25, gaunt: 0.75, open: 0.92, tilt: -0.06, neck: 1.75, skew: -0.002, skin: flesh, lip: hex(0x4F463C), flush: 0.12, iris: hex(0x4A3818), browHair: 0x6A665C, browThick: 1.1, ear: 0.72, hook: 0, lump: 0.5)
        let grey = Stuff.hair(0x6E6A60)
        kit[Mat.hair] = grey
        castHead(paint: { p, q, n, m, r in
            guard m == Mat.skin else { return r }
            var r = r
            let x = abs(q.x), pore = noise(p * 420) - 0.5, patch = noise(p * 48 + 11), speck = step(0.7, 0.86, noise(p * 150 + 5))
            let high = max(expf(-(powf((q.y - 0.024) / 0.011, 2) + powf(max(0, x - 0.03) / 0.018, 2))) * step(0.045, 0.07, q.z), max(expf(-(x * x / 0.00022 + powf((q.y + 0.03) / 0.02, 2))) * step(0.065, 0.085, q.z), expf(-(powf((x - 0.05) / 0.014, 2) + powf((q.y + 0.024) / 0.013, 2))) * step(0.03, 0.05, q.z)))
            let crown = step(0.03, 0.08, q.y) * step(-0.09, 0.02, q.z)
            r.tint *= (1 + pore * 0.3) * mix(0.74, 1.14, patch)
            r.tint = mix(r.tint, r.tint * V3(1.3, 0.82, 0.66), min(0.75, high * 0.55 + step(0.55, 0.8, noise(p * 30 + 21)) * 0.4))
            r.tint *= 1 - 0.38 * speck * step(0.2, 0.7, patch)
            r.rough = mix(r.rough, 0.4 + pore * 0.16, max(high, crown * 0.6 * patch))
            let low = q.y + 0.0044 + 0.35 * powf(max(0, x - 0.0318) / 0.0142, 2) * 0.004, around = sqrtf(powf((x - 0.0318) / 1.7, 2) + powf(q.y - 0.0005, 2))
            let rim = step(0.0115, 0.006, around) * step(0.035, 0.05, q.z)
            r.tint = mix(r.tint, V3(0.13, 0.05, 0.036), rim * 0.5)
            r.rough = mix(r.rough, 0.34, rim * 0.7)
            r.tint = mix(r.tint, V3(0.12, 0.05, 0.045), step(0.004, 0, abs(low + 0.0065)) * step(0.018, 0.008, abs(x - 0.0318)) * step(0.03, 0.05, q.z) * 0.35)
            r.mud = max(r.mud, 0.1 + 0.2 * patch * step(-0.02, -0.1, q.y))
            return r
        }, build: { f in
            for m in [Float(1), -1] {
                f.egg(self.h(m * 0.05, -0.083, 0.024), V3(0.026, 0.03, 0.036), 0.02, Mat.skin)
                f.egg(self.h(m * 0.064, -0.066, 0.012), V3(0.024, 0.032, 0.04), 0.018, Mat.skin)
                f.egg(self.h(m * 0.036, 0.0245, 0.0695), V3(0.027, 0.0105, 0.02), 0.01, Mat.skin, turn: spin(m * 0.2, V3(0, 0, 1)) * spin(m * 0.45, V3(0, 1, 0)))
                f.egg(self.h(m * 0.052, -0.022, 0.05), V3(0.02, 0.012, 0.022), 0.012, Mat.skin)
                f.egg(self.h(m * 0.058, -0.008, -0.052), V3(0.024, 0.04, 0.042), 0.016, Mat.hair)
            }
            f.egg(self.h(0, -0.052, 0.066), V3(0.044, 0.024, 0.022), 0.02, Mat.skin)
            f.egg(self.h(0, -0.092, 0.066), V3(0.05, 0.021, 0.033), 0.016, Mat.skin)
            f.egg(self.h(0, 0.165, 0.125), V3(0.14, 0.098, 0.1), 0.03, Mat.skin, cut: true)
            f.egg(self.h(0, 0.02, 0.072), V3(0.034, 0.0105, 0.021), 0.012, Mat.skin)
            f.cone(self.h(-0.03, -0.0715, 0.0915), self.h(0.03, -0.0715, 0.0915), 0.0022, 0.0022, 0.005, Mat.skin, cut: true)
            f.egg(self.h(0, -0.108, 0.034), V3(0.045, 0.026, 0.036), 0.022, Mat.skin)
            f.egg(self.h(0, -0.13, 0.005), V3(0.062, 0.04, 0.05), 0.03, Mat.skin)
            f.egg(self.h(0, -0.012, -0.088), V3(0.068, 0.048, 0.034), 0.012, Mat.hair)
            f.cone(self.h(0.011, -0.026, 0.0905), self.h(0.002, -0.012, 0.0865), 0.0085, 0.007, 0.008, Mat.skin)
            func scar(_ path: [V2], _ r: Float) {
                let q = path.map { f.land(self.h($0.x, $0.y, 0), V3(0, 0, -1), from: 0.3).0 }
                for i in 0..<(q.count - 1) { f.cone(q[i] + V3(0.0045, 0, 0.0015), q[i + 1] + V3(0.0045, 0, 0.0015), r * 1.15, r * 1.15, 0.006, Mat.skin); f.cone(q[i] - V3(0, 0, 0.0016), q[i + 1] - V3(0, 0, 0.0016), r * (i == 0 ? 0.5 : 1), r * (i == q.count - 2 ? 0.5 : 1), 0.006, Mat.skin, cut: true) }
            }
            scar([V2(-0.052, 0.066), V2(-0.04, 0.045), V2(-0.022, 0.026), V2(-0.004, 0.004), V2(0.018, -0.022), V2(0.04, -0.034), V2(0.054, -0.052)], 0.0042)
            scar([V2(-0.047, -0.03), V2(-0.036, -0.05), V2(-0.024, -0.066), V2(-0.022, -0.09)], 0.0036)
            scar([V2(0.02, 0.085), V2(0.036, 0.066), V2(0.05, 0.05)], 0.0034)
            let ear = V3(0.079 + 0.022 * 0.72, 0.02 + 0.03 * 0.72, -0.03 - 0.012 * 0.72)
            f.egg(self.h(ear.x + 0.002, ear.y - 0.003, ear.z + 0.002), V3(0.014, 0.0115, 0.02), 0.002, Mat.skin, cut: true)
        }, bump: { p in
            let q = V3((p.x - self.eye.x) / self.face.width, p.y - self.eye.y, self.eye.z - p.z) / self.face.size, drift = (noise(p * 34) - 0.5) * 0.013 + (noise(p * 90 + 3) - 0.5) * 0.004
            func fold(_ off: Float, _ w: Float) -> Float { let t = (off + drift) / w; return t * t > 9 ? 0 : 0.55 * expf(-(t - 1.5) * (t - 1.5)) + 0.4 * expf(-(t + 1.6) * (t + 1.6)) - expf(-t * t * 1.6) }
            var v: Float = 0
            let front = step(0.0, 0.035, q.z) * step(0.066, 0.045, abs(q.x))
            if front > 0 { for (y, a) in [(Float(0.049), Float(0.0017)), (0.067, 0.002), (0.09, 0.0012)] { v += front * a * (0.25 + 1.3 * noise(V3(q.x * 42, y * 90, 3))) * fold(q.y - y + 2.5 * q.x * q.x + 0.12 * q.x * (y > 0.06 && y < 0.08 ? -1 : 0.6), 0.0046) } }
            let scalp = step(0.079, 0.074, abs(q.x)), rear = step(-0.02, -0.055, q.z) * scalp
            if rear > 0 { for (y, a) in [(Float(0.088), Float(0.0022)), (0.066, 0.0034), (0.043, 0.004), (0.018, 0.004), (-0.012, 0.004), (-0.045, 0.0045), (-0.08, 0.005)] { v += rear * a * fold(q.y - y + 3 * q.x * q.x, 0.0062) } }
            let side = scalp * step(0.05, 0.064, abs(q.x)) * step(0.045, 0.02, abs(q.z + 0.012))
            if side > 0 { for (y, a) in [(Float(0.052), Float(0.0016)), (0.07, 0.002)] { v += side * a * fold(q.y - y - q.z * 0.35, 0.005) } }
            let throat = step(-0.1, -0.118, q.y) * step(-0.05, -0.01, q.z)
            if throat > 0 { for (y, a) in [(Float(-0.12), Float(0.0045)), (-0.141, 0.005), (-0.163, 0.0045)] { v += throat * a * fold(q.y - y - 0.35 * abs(q.x), 0.0062) } }
            return v
        })
        let ivory = Stuff(tint: hex(0x8E8468), rough: 0.42)
        let head = Skin(Bone.head)
        clay.tube(curve([h(0.03, -0.088, 0.066), h(0.0345, -0.078, 0.098), h(0.0385, -0.056, 0.108), h(0.0405, -0.03, 0.103), h(0.0395, -0.014, 0.096)], 5), { 0.0108 * (1 - 0.9 * powf($0, 1.9)) }, 10, ivory) { _ in head }
        clay.tube(curve([h(-0.03, -0.088, 0.066), h(-0.0345, -0.078, 0.098), h(-0.0375, -0.062, 0.107), h(-0.0385, -0.0535, 0.1075)], 5), { 0.0118 - 0.0012 * $0 }, 9, ivory.toned(0.85)) { _ in head }
        for (x, y, z) in [(Float(-0.034), Float(-0.046), Float(0.111)), (-0.0425, -0.0495, 0.109), (-0.038, -0.0475, 0.1005)] { clay.tube([h(-0.0385, -0.056, 0.1075) + (h(x, y, z) - h(-0.0385, -0.05, 0.107)) * 0.5, h(x, y, z)], { 0.0062 - 0.0052 * $0 }, 5, ivory.toned(0.85)) { _ in head } }
        for i in 0..<19 {
            let t = Float(i) / 18, a = mix(-2.15, 2.15, t), d = V3(sinf(a), 0, cosf(a)), from = h(d.x * 0.064, 0.008 - 0.012 * Float(i % 3), -0.05 - 0.054 * max(-0.2, d.z)), long = 0.12 + 0.07 * hash(Int32(i), 4, 4)
            let r = 0.0085 + 0.003 * hash(Int32(i), 1, 7)
            clay.tube((0...8).map { let v = Float($0) / 8; return from + d * (0.008 + 0.035 * v * v) + V3(0.005 * sinf(v * 7 + Float(i)), -v * long, 0.02 * v * max(0, d.z)) }, { r * min(1, 0.15 + $0 * 4) * (1 - 0.85 * powf($0, 1.6)) }, 6, grey.toned(0.7 + 0.5 * hash(Int32(i), 2, 2)), flat: 0.6) { p in let k = step(1.6, 1.46, p.y); return Skin(Bone.head, Bone.neck, Bone.chest, 1 - k, k * 0.5) }
        }

        let palm = Stuff.skin(flesh * 0.9)
        hand(1, grip: 0.0165, stuff: palm, fat: 1.32)
        hand(-1, grip: 0.0165, stuff: palm, fat: 1.32)
        let start = Int(clay.count)
        hand(-1, grip: 0.0165, stuff: palm, fat: 1.32, curl: 0.22)
        for i in start..<Int(clay.count) {
            let o = i * Clay.stride + 9, k = Int(clay.data[o])
            func swap(_ b: Int) -> Int { b == Bone.handL || b == Bone.fingers ? General.palm : b }
            clay.data[o] = Skin(swap(k & 63), swap((k >> 6) & 63), swap(k >> 12), 0, 0).ids
        }

        let w = Skin(Bone.weapon)
        clay.tube((0...26).map { let y = mix(-General.reach, 0.42, Float($0) / 26); return V3(0.012 * sinf(y * 5 + 1), y, 0.009 * sinf(y * 7.3)) * V3(step(0.12, 0.4, abs(y)), 1, step(0.12, 0.4, abs(y))) }, { t in t < 0.08 ? 0.0035 + 0.0085 * t / 0.08 : 0.012 + 0.006 * t + 0.0016 * sinf(t * 37) }, 14, .wood(0x4A3826)) { _ in w }
        for (y, a) in [(Float(0.33), Float(0.6)), (0.22, 2.7), (-0.34, 4.2), (-0.62, 1.4)] { let d = V3(sinf(a), 0.35, cosf(a)); clay.tube([V3(0, y, 0), V3(0, y, 0) + d * 0.026], { 0.0105 - 0.004 * $0 }, 7, .wood(0x42311F)) { _ in w } }
        grip(-0.1, 0.12, 0.0165, dark)
        clay.turn([V2(0.0165, 0.392)] + (0...12).reversed().map { let t = Float($0) / 12, a = t * 2.62; return V2(0.0305 * sinf(a) * (1 - 0.06 * t), 0.4295 + 0.0325 * cosf(a)) }, at: .zero, matrix_identity_float3x3, 28, .wood(0x42311F), w)

        let along = Smith.sheath.along, at = Smith.sheath.at, x0 = across(V3(0, 0.6, 0.72), along), m = M3(columns: (x0, along, simd_cross(x0, along))), blade = Skin(Bone.maul), case0 = Skin(Bone.pelvis)
        func q(_ x: Float, _ y: Float, _ z: Float) -> V3 { at + m * V3(x, y, z) }
        clay.turn([V2(0.03, 0), V2(0.034, 0.012), V2(0.031, 0.1), V2(0.029, 0.3), V2(0.024, 0.42), V2(0.012, 0.475), V2(0, 0.48)], at: at, m, 12, dark.toned(1.3), case0, depth: 0.42)
        for y in [Float(0.045), 0.17] { clay.turn([V2(0.033, y), V2(0.038, y + 0.004), V2(0.038, y + 0.024), V2(0.033, y + 0.028)], at: at, m, 12, iron, case0, depth: 0.5) }
        rope([q(0, 0.055, 0.02), q(0, 0.0, 0.03) + V3(0.03, 0.04, 0), V3(-0.17, 1.02, -0.09)], 0.006, dark, skin: { _ in case0 })
        clay.block(q(0, -0.012, 0), V3(0.05, 0.0085, 0.011), m, iron, blade)
        clay.tube((0...5).map { q(0, -0.02 - Float($0) * 0.02, 0) }, { 0.0135 + 0.002 * sinf($0 * .pi) }, 9, dark, flat: 0.8) { _ in blade }
        clay.turn([V2(0, -0.152), V2(0.018, -0.147), V2(0.022, -0.132), V2(0.013, -0.12)], at: at, m, 9, iron, blade)
        clay.turn([V2(0, 0.42), V2(0.01, 0.37), V2(0.023, 0.27), V2(0.025, 0.0)], at: at, m, 8, iron.toned(1.3), blade, depth: 0.16)

        let horn = Skin(Bone.tail), o = V3(0.245, 0.94, -0.03)
        let bend = curve([o + V3(-0.02, -0.02, -0.13), o + V3(0.015, -0.09, -0.09), o + V3(0.028, -0.115, -0.01), o + V3(0.02, -0.085, 0.075), o + V3(-0.01, -0.01, 0.13)], lod == 0 ? 6 : 2)
        clay.tube(bend, { 0.037 - 0.0285 * powf($0, 0.8) }, 14, Stuff(tint: hex(0x8E8468) * 0.55, rough: 0.5)) { _ in horn }
        for t in [0, 0.32, 0.72] as [Float] { let i = min(bend.count - 2, Int(t * Float(bend.count - 1))), r = 0.037 - 0.0285 * powf(Float(i) / Float(bend.count - 1), 0.8); clay.tube([bend[i], mix(bend[i], bend[i + 1], 0.8)], { _ in r + 0.0035 }, 14, iron) { _ in horn } }
        rope([bend[2], o + V3(-0.03, 0.05, -0.06), o + V3(-0.035, 0.06, 0.02), bend[bend.count - 4]], 0.005, dark, skin: { _ in case0 })
    }
}

enum General {
    enum Pose { case rest, standing, map }
    struct Mesh { var data: [Float] = [], faces: [UInt32] = [] }
    static let reach: Float = 1.1
    static let table: Float = 0.8
    static let point = SIMD3<Float>(0.12, 0.815, -0.9)
    static let stride = 23
    static let palm = 34
    static let who = 24
    static let driven = Array(0...23) + [32, 34, 46, 47]

    struct Order: Equatable {
        var at: SIMD3<Float>
        var toward: SIMD2<Float>
        var act = "map"
        var since = 0.0
        var mark: SIMD2<Float>?
    }

    static func locate(_ name: String = "near.bin", in folder: String = "General", variable: String = "VESPER_GENERAL") -> URL? {
        var places: [URL] = []
        if let path = ProcessInfo.processInfo.environment[variable] { places.append(URL(fileURLWithPath: path)) }
        if let r = Bundle.main.resourceURL { places += [r.appendingPathComponent(folder), r.appendingPathComponent("Assets/" + folder)] }
        for start in [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(), URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            guard var at = start?.standardizedFileURL else { continue }
            while at.path != "/" { places.append(at.appendingPathComponent("Assets/" + folder)); at.deleteLastPathComponent() }
        }
        return places.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) }
    }

    static func load(_ url: URL, _ material: SCNMaterial) -> SCNGeometry? {
        guard let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
        let (n, t) = data.withUnsafeBytes { (Int($0.loadUnaligned(as: UInt32.self)), Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
        let points = n * stride * 4
        guard n > 0, t > 0, data.count == 8 + points + t * 12 else { return nil }
        let bytes = data.subdata(in: 8..<(8 + points)), order = data.subdata(in: (8 + points)..<data.count)
        guard order.withUnsafeBytes({ $0.bindMemory(to: UInt32.self).allSatisfy { $0 < UInt32(n) } }) else { return nil }
        func source(_ semantic: SCNGeometrySource.Semantic, _ size: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: bytes, semantic: semantic, vectorCount: n, usesFloatComponents: true, componentsPerVector: size, bytesPerComponent: 4, dataOffset: offset * 4, dataStride: stride * 4)
        }
        var sources = [source(.vertex, 3, 0), source(.normal, 3, 3), source(.color, 3, 6)]
        for i in 0..<7 { sources.append(source(.texcoord, 2, 9 + i * 2)) }
        let made = SCNGeometry(sources: sources, elements: [SCNGeometryElement(data: order, primitiveType: .triangles, primitiveCount: t, bytesPerIndex: 4)])
        made.materials = [material]
        return made
    }

    struct Frame {
        var turn: [SIMD4<Float>]
        var place: [SIMD3<Float>]
        var palm: Float = 0
        var load = SIMD4<Float>.zero

        static func + (a: Frame, b: (Frame, Float)) -> Frame {
            var r = a
            let t = b.1
            if t <= 0 { return a }
            if t >= 1 { return b.0 }
            for i in r.turn.indices {
                let q = simd_dot(a.turn[i], b.0.turn[i]) < 0 ? -b.0.turn[i] : b.0.turn[i]
                r.turn[i] = simd_normalize(a.turn[i] + (q - a.turn[i]) * t)
                r.place[i] = a.place[i] + (b.0.place[i] - a.place[i]) * t
            }
            r.palm += (b.0.palm - a.palm) * t
            r.load += (b.0.load - a.load) * t
            return r
        }

        init(_ pose: Pose) {
            let s = still(pose)
            turn = driven.map { simd_quatf(s.turn[$0]).vector }
            place = driven.map { s.place[$0] }
            palm = pose == .map ? 1 : 0
            load = pose == .map ? SIMD4(0.5, 0.35, 0, 0.15) : SIMD4(0.35, 0.5, 0.15, 0)
        }

        init(_ row: UnsafePointer<Float>, _ slots: [Int]) {
            turn = slots.map { let p = row + $0 * 7; return simd_normalize(SIMD4(p[0], p[1], p[2], p[3])) }
            place = slots.map { let p = row + $0 * 7; return SIMD3(p[4], p[5], p[6]) }
        }
    }

    final class Clips {
        struct Clip { let first: Int, count: Int, rate: Float, loops: Bool, travels: Bool, mark: SIMD2<Float> }
        private(set) var clips: [String: Clip] = [:]
        private let floats: [Float]
        private let wide: Int, bones: Int
        private let slots: [Int]

        init?(_ url: URL) {
            guard let data = try? Data(contentsOf: url), data.count > 20, data.prefix(4).elementsEqual("VRGN".utf8) else { return nil }
            func word(_ i: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: i, as: UInt32.self)) } }
            func real(_ i: Int) -> Float { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: Float.self) } }
            let c = word(8), b = word(12), r = word(16), table = 20 + b * 4, start = table + c * 48, wide = b * 7 + 8
            guard word(4) == 1, c < 256, b < 64, r < 1 << 20, data.count == start + r * wide * 4 else { return nil }
            let ids = (0..<b).map { word(20 + $0 * 4) }, found = General.driven.compactMap { ids.firstIndex(of: $0) }
            guard found.count == General.driven.count else { return nil }
            for i in 0..<c {
                let o = table + i * 48, name = String(decoding: data[o..<(o + 24)].prefix { $0 != 0 }, as: UTF8.self), clip = Clip(first: word(o + 24), count: word(o + 28), rate: real(o + 32), loops: word(o + 36) & 1 != 0, travels: word(o + 36) & 2 != 0, mark: SIMD2(real(o + 40), real(o + 44)))
                guard clip.count > 0, clip.first + clip.count <= r, clip.rate > 0 else { return nil }
                clips[name] = clip
            }
            floats = data.withUnsafeBytes { raw in (0..<(r * wide)).map { raw.loadUnaligned(fromByteOffset: start + $0 * 4, as: Float.self) } }
            guard floats.allSatisfy(\.isFinite) else { return nil }
            self.wide = wide; bones = b; slots = found
        }

        func seconds(_ name: String) -> Double? { clips[name].map { Double($0.count - ($0.loops ? 0 : 1)) / Double($0.rate) } }

        func travel(_ name: String, _ clock: Double) -> SIMD3<Float> {
            guard let c = clips[name] else { return .zero }
            let i = min(c.count - 1, max(0, Int(clock * Double(c.rate)))), o = (c.first + i) * wide + bones * 7
            return SIMD3(floats[o], floats[o + 1], floats[o + 2])
        }

        func frame(_ name: String, _ clock: Double) -> Frame? {
            guard let c = clips[name] else { return nil }
            var x = max(0, clock) * Double(c.rate)
            x = c.loops ? x.truncatingRemainder(dividingBy: Double(c.count)) : min(x, Double(c.count - 1))
            let i = min(c.count - 1, Int(x)), j = i + 1 < c.count ? i + 1 : (c.loops ? 0 : i)
            func row(_ k: Int) -> Frame {
                floats.withUnsafeBufferPointer { all in
                    let p = all.baseAddress! + (c.first + k) * wide, e = p + bones * 7
                    var f = Frame(p, slots)
                    f.palm = e[3]; f.load = SIMD4(e[4], e[5], e[6], e[7])
                    return f
                }
            }
            return i == j ? row(i) : row(i) + (row(j), Float(x - Double(i)))
        }

        func aimed(_ name: String, _ mark: SIMD2<Float>, _ clock: Double) -> Frame? {
            let nine = (0..<9).compactMap { clips[name + String($0)]?.mark }
            guard nine.count == 9 else { return nil }
            func share(_ v: Float, _ a: Float, _ b: Float, _ c: Float) -> (Int, Float) {
                let low = (v - a) / (b - a), high = (v - b) / (c - b)
                return low < 1 ? (0, min(1, max(0, low))) : (1, min(1, max(0, high)))
            }
            let (i, u) = share(mark.x, nine[0].x, nine[1].x, nine[2].x), (k, v) = share(mark.y, nine[0].y, nine[3].y, nine[6].y)
            func at(_ a: Int, _ b: Int) -> Frame { frame(name + String(b * 3 + a), clock)! }
            return (at(i, k) + (at(i + 1, k), u)) + (at(i, k + 1) + (at(i + 1, k + 1), u), v)
        }
    }

    static func sculpt() -> Mesh {
        let smith = Smith(12, 0)
        smith.forge()
        var m = Mesh(data: smith.clay.data, faces: smith.clay.faces)
        m.faces += smith.fine.faces.map { $0 + smith.clay.count }
        m.data += smith.fine.data
        return m
    }

    static func still(_ pose: Pose) -> (turn: [simd_float3x3], place: [SIMD3<Float>], joints: [SIMD3<Float>]) {
        var rig = Rig()
        rig.wide = 0.234
        let blank = SCNMaterial(), dot = SCNGeometry()
        dot.materials = [blank]
        let a = Actor(7, who: 9, row: 0, rig: rig, shapes: [], shade: dot, material: blank, far: blank, soft: [])
        var s = Stance()
        var tip = V3(0.42, 0.0, -0.44)
        switch pose {
        case .rest: return (a.turnOf, a.joints, a.joints)
        case .standing:
            s.hip = V3(0.04, -0.05, 0.05); s.turn = V3(-0.14, 0.1, -0.035); s.bend = V3(-0.5, 0.06, 0.05); s.look = V3(-0.04, 0.16, -0.03)
            s.grip = V3(0.39, 1.08, -0.34); s.footR = V3(0.13, 0, 0.05); s.footL = V3(-0.18, 0, -0.1)
        case .map:
            s.hip = V3(0.03, -0.075, 0.1); s.turn = V3(-0.42, 0.06, 0.02); s.bend = V3(-0.5, 0.05, 0.03); s.look = V3(-0.62, -0.1, 0.03)
            s.grip = V3(0.32, 1.06, -0.52); s.footR = V3(0.13, 0, 0.0); s.footL = V3(-0.17, 0, 0.14); tip = point
        }
        s.aim = unit(s.grip - tip); s.edge = V3(0, 0, -1)
        s.offAim = V3(1, 0, 0)
        func ride(_ bone: Int) { a.turnOf[bone] = a.turnOf[Bone.pelvis]; a.place[bone] = a.place[Bone.pelvis] - a.turnOf[Bone.pelvis] * a.joints[Bone.pelvis] + a.turnOf[Bone.pelvis] * a.joints[bone] }
        let grip = s.grip
        for _ in 0..<5 {
            a.walk(s, 0, true)
            a.feet[1].yaw = 0.35
            a.solve(s, 0, 1, 0, true)
            ride(Bone.maul); ride(Bone.tail)
            var want = V3(-0.29, table - 0.022, -0.55)
            if pose == .standing {
                let pelvis = a.turnOf[Bone.pelvis]
                want = a.place[Bone.pelvis] + pelvis * (Smith.sheath.at - Smith.sheath.along * 0.075 - a.joints[Bone.pelvis])
                s.offAim = pelvis * unit(-Smith.sheath.along)
            }
            s.off += want - a.place[Bone.off]
            s.grip += grip - a.place[Bone.weapon]
        }
        let hand = a.place[Bone.weapon], aim = unit(hand - tip), edge = across(V3(0, 0, -1), aim)
        a.frame(Bone.weapon, M3(columns: (edge, aim, simd_cross(edge, aim))), tip + aim * reach)
        var joints = a.joints
        joints[palm] = joints[Bone.handL]
        if pose == .map {
            a.turnOf[palm] = basis(unit(V3(0.1, -0.02, -1)), V3(1, 0, 0.1)) * basis(a.rig.arm(-1), V3(0, 0, -1)).transpose
            a.place[palm] = a.place[Bone.handL]
        } else { a.place[palm] = a.place[Bone.handL]; a.turnOf[palm] = a.turnOf[Bone.handL] }
        return (a.turnOf, a.place, joints)
    }

    static func hands(_ flat: Bool, _ turn: inout [simd_float3x3], _ place: inout [SIMD3<Float>]) {
        let tiny = matrix_identity_float3x3 * 0.0001
        if flat { turn[Bone.handL] = tiny; turn[Bone.fingers] = tiny; place[Bone.fingers] = place[Bone.handL] } else { turn[palm] = tiny; place[palm] = place[Bone.handL] }
    }

    static func frames(_ pose: Pose) -> [simd_float4x4] {
        var (turn, place, joints) = still(pose)
        if pose != .rest { hands(pose == .map, &turn, &place) }
        return (0..<Bone.count).map { i in
            let m = turn[i], o = place[i] - m * joints[i]
            return simd_float4x4(columns: (SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0), SIMD4(o, 1)))
        }
    }

    static func bend(_ mesh: Mesh, _ bones: [simd_float4x4]) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        var spots: [V3] = [], normals: [V3] = []
        let d = mesh.data
        for i in 0..<(d.count / stride) {
            let o = i * stride, p = SIMD4<Float>(d[o], d[o + 1], d[o + 2], 1), n = SIMD4<Float>(d[o + 3], d[o + 4], d[o + 5], 0), packed = Int(d[o + 9])
            let share = SIMD3<Float>(d[o + 10], d[o + 11], 1 - d[o + 10] - d[o + 11])
            let m = bones[packed & 63] * share.x + bones[(packed >> 6) & 63] * share.y + bones[packed >> 12] * max(0, share.z)
            let q = m * p, r = m * n
            spots.append(V3(q.x, q.y, q.z)); normals.append(unit(V3(r.x, r.y, r.z) + V3(0, 1e-9, 0)))
        }
        return (spots, normals)
    }

    static func geometry(_ mesh: Mesh, _ bones: [simd_float4x4], _ material: SCNMaterial) -> SCNGeometry {
        let (p, n) = bend(mesh, bones)
        let made = SCNGeometry(sources: [SCNGeometrySource(vertices: p.map { SCNVector3($0) }), SCNGeometrySource(normals: n.map { SCNVector3($0) })], elements: [SCNGeometryElement(indices: mesh.faces, primitiveType: .triangles)])
        made.materials = [material]
        return made
    }
}

final class GeneralView {
    fileprivate let actor: Actor
    let bones: MTLTexture
    private(set) var order: General.Order?
    private var before: General.Order?, turned = -10.0
    private let shades: [SCNGeometry]
    let clips: General.Clips?
    private let calm = General.Frame(.standing), map = General.Frame(.map)
    private var flat = false
    private(set) var load = SIMD4<Float>.zero

    fileprivate init?(folder: URL, bones: MTLTexture, skin: SCNMaterial, far: SCNMaterial, soft: [SCNMaterial], dark: SCNMaterial) {
        guard let near = General.load(folder.appendingPathComponent("near.bin"), skin), let middle = General.load(folder.appendingPathComponent("middle.bin"), far), let small = General.load(folder.appendingPathComponent("far.bin"), far) else { return nil }
        self.bones = bones
        shades = [middle, small].map { let g = $0.copy() as! SCNGeometry; g.materials = [dark]; return g }
        var rig = Rig()
        rig.wide = 0.234
        actor = Actor(7, who: General.who, row: 0, rig: rig, shapes: [[], [near], [middle], [small]], shade: shades[0], material: skin, far: far, soft: soft)
        actor.ready = true
        actor.node.name = "hero-general"
        clips = General.locate("general.bin", in: "Motion", variable: "VESPER_GENERAL_MOTION").flatMap { General.Clips($0.appendingPathComponent("general.bin")) }
    }

    func looks() -> [(shape: SCNGeometry, material: SCNMaterial, shadow: Bool)] {
        var list = [(actor.levels[1].childNodes[0].geometry!, actor.material, false), (actor.levels[2].childNodes[0].geometry!, actor.far, false), (actor.levels[3].childNodes[0].geometry!, actor.far, false), (actor.levels[2].childNodes[0].geometry!, actor.soft[0], false)]
        list += shades.map { ($0, actor.dark, true) }
        return list.map { (shape: $0.0, material: $0.1, shadow: $0.2) }
    }

    var triangles: [Int] { actor.levels.dropFirst().map { $0.childNodes[0].geometry!.elements[0].primitiveCount } }
    var shares: [Float] { Array(actor.share.dropFirst()) }

    fileprivate func cast() {
        let want = shades[actor.level > 2 ? 1 : 0]
        guard actor.caster.geometry !== want else { return }
        actor.caster.geometry = want
        actor.caster.boundingBox = Actor.bounds
    }

    private func frame(_ o: General.Order, _ time: Double) -> General.Frame {
        let clock = max(0, time - o.since)
        if let clips {
            if let mark = o.mark, let f = clips.aimed(o.act, mark, clock) { return f }
            if let f = clips.frame(o.act, clock) { return f }
        }
        return o.act == "stand" || o.act == "walk" ? calm : map
    }

    fileprivate func advance(_ next: General.Order, _ time: Double) {
        let a = actor, gap = time - a.time, fresh = !a.awake || gap < 0 || gap > 0.6 || simd_distance(next.at, a.root) > 1.5, dt = fresh ? 0 : Float(gap)
        if fresh { before = nil; turned = time - 10 } else if let order, order.act != next.act || order.since != next.since { before = order; turned = time }
        order = next
        var pose = frame(next, time)
        let t = step(0, 0.35, Float(time - turned))
        if t < 1, let before { pose = frame(before, time) + (pose, t) }
        let face = simd_length(next.toward) > 1e-4 ? atan2f(-next.toward.x, -next.toward.y) : a.yaw
        if fresh { a.yaw = face; a.velocity = .zero; a.drag = .zero } else if dt > 0 {
            let off = atan2f(sinf(face - a.yaw), cosf(face - a.yaw))
            a.yaw += max(-2.2 * dt, min(2.2 * dt, off))
            a.velocity = (next.at - a.root) / dt
            let c = cosf(a.yaw), s = sinf(a.yaw), force = a.velocity * -0.05 / a.size
            a.drag += (simd_clamp(V3(force.x * c - force.z * s, 0, force.x * s + force.z * c), V3(repeating: -0.4), V3(repeating: 0.4)) - a.drag) * (1 - expf(-dt * 7))
        }
        a.root = next.at
        a.time = time
        a.awake = true
        let wind = Air.shared.wind(x: a.root.x, y: a.root.y + a.size * 1.2, z: a.root.z), c = cosf(a.yaw), s = sinf(a.yaw)
        a.breeze = V3(wind.x, 0, wind.y)
        a.air = V3(a.breeze.x * c - a.breeze.z * s, 0, a.breeze.x * s + a.breeze.z * c)
        for (i, bone) in General.driven.enumerated() {
            a.turnOf[bone] = M3(simd_quatf(vector: pose.turn[i]))
            a.place[bone] = pose.place[i]
        }
        a.cloth(dt, fresh, 0)
        flat = pose.palm > (flat ? 0.45 : 0.55)
        load = pose.load
        General.hands(flat, &a.turnOf, &a.place)
    }
}
