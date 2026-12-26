import Metal
import SceneKit
import simd

private typealias ArmyVec = SIMD3<Float>

private func armyHex(_ hex: Int) -> ArmyVec {
    func channel(_ shift: Int) -> Float {
        powf(Float((hex >> shift) & 255) / 255, 2.2)
    }
    return ArmyVec(channel(16), channel(8), channel(0))
}

private func armyShade(_ hex: Int) -> String {
    let c = armyHex(hex) * 1.35
    return "\(c.x), \(c.y), \(c.z)"
}

private struct ArmyPalette {
    var primary: ArmyVec
    var bright: ArmyVec
    var deep: ArmyVec
    var steel: ArmyVec
    var gold = armyHex(0x74603F)
    var leather = armyHex(0x4B3728)
    var wood = armyHex(0x6E553C)
    let iron = armyHex(0x4C4E51)
    let cream = armyHex(0xB3A68A)
    var skins = [armyHex(0xC29878), armyHex(0x9C6E50), armyHex(0x6B4735), armyHex(0xB08263)]

    init(attacker: Bool, people: ArmyPeople) {
        primary = armyHex(attacker ? 0x693A32 : 0x36565C)
        bright = armyHex(attacker ? 0x7E5345 : 0x5D7779)
        deep = armyHex(attacker ? 0x41292A : 0x26383F)
        steel = armyHex(attacker ? 0x64625F : 0x7D8385)
        switch people {
        case .men: break
        case .elves:
            primary = armyHex(0x46605A)
            bright = armyHex(0x788C7C)
            deep = armyHex(0x33453F)
            steel = armyHex(0x8B9394)
            leather = armyHex(0x5A4634)
        case .dwarves:
            primary = armyHex(0x3B4A5E)
            deep = armyHex(0x2B3340)
            steel = armyHex(0x77756F)
            gold = armyHex(0x86693C)
        case .orcs:
            primary = armyHex(0x5C342B)
            deep = armyHex(0x352724)
            steel = armyHex(0x514D49)
            leather = armyHex(0x3C2D23)
            skins = [armyHex(0x67645F), armyHex(0x6E5B4D), armyHex(0x4D4C4B), armyHex(0x786D5F)]
        case .goblins:
            primary = armyHex(0x65482F)
            bright = armyHex(0x80603F)
            deep = armyHex(0x453628)
            steel = armyHex(0x5B4F45)
            skins = [armyHex(0x887A56), armyHex(0x787258), armyHex(0x8D7053), armyHex(0x6B6A54)]
        case .clans:
            primary = armyHex(0x70402F)
            bright = armyHex(0x8A6A4C)
            deep = armyHex(0x574738)
            steel = armyHex(0x66625C)
        }
    }

    func worn(_ cloth: Float, _ fade: Float, _ metal: Float, _ hide: Float) -> ArmyPalette {
        var result = self
        let dust = armyHex(0x80715A)
        result.primary = simd_mix(primary * cloth, dust, ArmyVec(repeating: fade))
        result.bright = simd_mix(bright * cloth, dust, ArmyVec(repeating: fade))
        result.deep = simd_mix(deep * cloth, dust, ArmyVec(repeating: fade * 0.7))
        result.steel = steel * metal
        result.gold = gold * metal
        result.leather = leather * hide
        result.wood = wood * hide
        return result
    }
}

private struct ArmyRandom {
    var state: UInt64
    mutating func next(_ low: Float, _ high: Float) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Float((state >> 40) & 0xFFFF) / 65535
    }
}

private struct ArmyLook {
    let stride: Float
    let spread: Float
    let hem: Float
    let helmet: Int
    let skin: Int
    let crest: Bool
    let cape: Bool
    let plate: Bool
    let tabard: Bool
    let beard: Bool
    let pouch: Float
}

private struct NearVertex {
    var x: Float, y: Float, z: Float
    var normal: UInt32
    var color: UInt32
    var u: Int16, v: Int16
    var code: Float, weight: Float
    var soldier: Float16, wear: Float16
}

private struct NearPart {
    var vertices: [NearVertex] = []
    var indices: [UInt32] = []
    var slim = false
}

private enum NearSkin: Int {
    case face, cloth, leather, steel, mail, wood, brass, hair, shield, quilt, banner, scales, plain, spare, tabard, wool
}

private struct ArmySlot {
    var x: Float, z: Float, yaw: Float, size: Float
    var lean: Float, roll: Float
    var style: Int, skin: Int
    var worn: SIMD4<Float>
    var look: ArmyLook
    var bearer: Bool
    var seed: Float
    var rank: Int
}

private func armyStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func armyBell(_ x: Float, _ w: Float) -> Float { expf(-(x / w) * (x / w)) }

private func armyTrack(_ keys: [(Float, SIMD4<Float>)], _ t: Float) -> SIMD4<Float> {
    guard t > keys[0].0 else { return keys[0].1 }
    guard t < keys[keys.count - 1].0 else { return keys[keys.count - 1].1 }
    var i = 0
    while keys[i + 1].0 < t { i += 1 }
    let a = keys[i], b = keys[i + 1], span = b.0 - a.0, f = (t - a.0) / span
    let before = i > 0 ? (b.1 - keys[i - 1].1) / (b.0 - keys[i - 1].0) : (b.1 - a.1) / span
    let after = i + 2 < keys.count ? (keys[i + 2].1 - a.1) / (keys[i + 2].0 - a.0) : (b.1 - a.1) / span
    let f2 = f * f, f3 = f2 * f
    let p: SIMD4<Float> = a.1 * (2 * f3 - 3 * f2 + 1) + before * (span * (f3 - 2 * f2 + f))
    return p + b.1 * (3 * f2 - 2 * f3) + after * (span * (f3 - f2))
}

private func armyOval(_ angle: Float, _ rx: Float, _ front: Float, _ back: Float, _ e: Float = 1) -> SIMD2<Float> {
    let c = cosf(angle), s = sinf(angle)
    if e == 1 { return [rx * c, (s > 0 ? back : front) * s] }
    return [rx * copysignf(powf(abs(c), e), c), (s > 0 ? back : front) * copysignf(powf(abs(s), e), s)]
}

private final class NearForge {
    typealias Bind = (ArmyVec) -> (Int, Int, Float)
    let coarse: Bool
    let distant: Bool
    let soft: Bool
    var share: Float = 0.58
    let attacker: Bool
    let tone: ArmyPalette
    var part = NearPart()
    var mirror: Float = 1
    var frame: simd_float4x4?
    var soldier: Float16 = 0

    let people: ArmyPeople

    init(attacker: Bool, people: ArmyPeople, level: Int) {
        self.attacker = attacker
        self.people = people
        coarse = level >= 2
        distant = level == 3
        soft = level == 1
        tone = ArmyPalette(attacker: attacker, people: people)
    }

    var steel: ArmyVec { tone.steel * (attacker ? 2.0 : 2.3) }
    var iron: ArmyVec { tone.iron * 2.2 }
    var brass: ArmyVec { tone.gold * 2.1 }

    static func rigid(_ bone: Int) -> Bind { { _ in (bone, bone, 0) } }

    func sheet(_ nu: Int, _ nv: Int, closed: Bool = true, _ skin: NearSkin, _ color: ArmyVec, core: ArmyVec? = nil, inside: Bool = false, us: [Float]? = nil, vs: [Float]? = nil, shade: ((Float, Float) -> Float)? = nil, wear: ((Float, Float) -> Float)? = nil, tint: ((Float, Float) -> ArmyVec)? = nil, uv: ((Float, Float) -> SIMD2<Float>)? = nil, bind: Bind, point: (Float, Float) -> ArmyVec) {
        var nu = nu, nv = nv, us = us, vs = vs
        if coarse {
            nu = distant ? (closed ? (nu >= 30 ? 6 : 3) : 1) : max(closed ? 5 : 2, nu / 3)
            nv = distant ? (nv < 5 ? 1 : 2) : max(1, (nv + 1) / 3)
            us = us.map { u in
                let last = u.count - 1, n = u.count > 28 ? (distant ? 6 : 10) : u.count > 12 ? (distant ? 4 : 7) : (distant ? 1 : 2)
                return (0...n).map { u[last * $0 / n] }
            }
            vs = vs.map { v in
                if v.count > 12 { return (distant ? [0, 0.42, 0.83, 1] : [0, 0.25, 0.42, 0.65, 0.86, 1]).map { v[Int((Float(v.count - 1) * $0).rounded())] } }
                return distant ? (v.count < 4 ? v : [v[0], v[v.count / 2], v[v.count - 1]]) : (v.count < 5 ? v : [v[0], v[v.count / 3], v[v.count * 2 / 3], v[v.count - 1]])
            }
        } else if soft {
            func thin(_ list: [Float]) -> [Float] {
                guard list.count > 5, share < 0.8 else { return list }
                return list.indices.filter { $0 == 0 || $0 == list.count - 1 || (share > 0.6 && ($0 == 1 || $0 == list.count - 2)) || ($0 % 2 == 0 && $0 < list.count - 2) }.map { list[$0] }
            }
            nu = min(nu, max(closed ? 5 : 2, Int((Float(nu) * share).rounded())))
            nv = min(nv, max(2, Int((Float(nv) * share).rounded())))
            us = us.map(thin)
            vs = vs.map(thin)
        }
        let ua = us ?? (0...nu).map { Float($0) / Float(nu) }, va = vs ?? (0...nv).map { Float($0) / Float(nv) }
        nu = ua.count - 1
        nv = va.count - 1
        let w = nu + 1, count = w * (nv + 1)
        var p = [ArmyVec](repeating: .zero, count: count)
        for r in 0...nv {
            for c in 0...nu {
                var q = point(ua[c], va[r])
                if let frame {
                    let f = frame * SIMD4<Float>(q, 1)
                    q = [f.x, f.y, f.z]
                }
                q.x *= mirror
                p[r * w + c] = q
            }
        }
        var middle = ArmyVec.zero
        for q in p { middle += q }
        middle /= Float(count)
        if var core {
            if let frame {
                let f = frame * SIMD4<Float>(core, 1)
                core = [f.x, f.y, f.z]
            }
            core.x *= mirror
            middle = core
        }
        var n = [ArmyVec](repeating: .zero, count: count)
        var sign: Float = 0
        for r in 0..<nv {
            for c in 0..<nu {
                let a = r * w + c, b = a + 1, d = a + w, e = d + 1
                let n1 = simd_cross(p[d] - p[a], p[b] - p[a]), n2 = simd_cross(p[d] - p[b], p[b] - p[e])
                let m1 = n1, m2 = -n2
                n[a] += m1; n[d] += m1; n[b] += m1
                n[b] += m2; n[d] += m2; n[e] += m2
                sign += simd_dot(m1, p[a] + p[b] + p[d] - middle * 3) + simd_dot(m2, p[b] + p[d] + p[e] - middle * 3)
            }
        }
        let flip = (sign < 0) != inside
        for r in 0...nv {
            if closed {
                let s = n[r * w] + n[r * w + nu]
                n[r * w] = s
                n[r * w + nu] = s
            }
            if simd_distance_squared(p[r * w], p[r * w + nu / 2]) < 1e-9 && simd_distance_squared(p[r * w], p[r * w + nu / 3]) < 1e-9 {
                var s = ArmyVec.zero
                for c in 0...nu { s += n[r * w + c] }
                for c in 0...nu { n[r * w + c] = s }
            }
        }
        var around: Float = 0, along: Float = 0
        if uv == nil {
            for r in 0...nv { for c in 0..<nu { around += simd_distance(p[r * w + c], p[r * w + c + 1]) } }
            around /= Float(nv + 1)
        }
        let first = UInt32(part.vertices.count)
        for r in 0...nv {
            if r > 0 && uv == nil {
                var s: Float = 0
                for c in 0...nu { s += simd_distance(p[r * w + c], p[(r - 1) * w + c]) }
                along += s / Float(w)
            }
            for c in 0...nu {
                let i = r * w + c
                let length = simd_length(n[i])
                var m = length > 1e-12 ? n[i] / length : ArmyVec(0, 1, 0)
                if flip { m = -m }
                let q = coarse ? p[i] - m * 0.007 : p[i]
                let (b1, b2, weight) = bind(p[i])
                let t = uv?(ua[c], va[r]) ?? [ua[c] * around, along]
                let ao = shade?(ua[c], va[r]) ?? 1
                part.vertices.append(NearVertex(x: q.x, y: q.y, z: q.z, normal: NearForge.pack(m), color: NearForge.pack(tint?(ua[c], va[r]) ?? color, ao), u: NearForge.short(t.x), v: NearForge.short(t.y), code: Float(b1 + 24 * b2 + 576 * skin.rawValue), weight: weight, soldier: soldier, wear: Float16(wear?(ua[c], va[r]) ?? 0)))
            }
        }
        for r in 0..<nv {
            for c in 0..<nu {
                let a = first + UInt32(r * w + c), b = a + 1, d = a + UInt32(w), e = d + 1
                if simd_distance_squared(p[r * w + c], p[r * w + c + 1]) > 1e-12 {
                    part.indices += flip ? [a, b, d] : [a, d, b]
                }
                if simd_distance_squared(p[(r + 1) * w + c], p[(r + 1) * w + c + 1]) > 1e-12 {
                    part.indices += flip ? [b, e, d] : [b, d, e]
                }
            }
        }
    }

    static func short(_ f: Float) -> Int16 { Int16(max(-32767, min(32767, f * 8191.75))) }

    static func pack(_ n: ArmyVec) -> UInt32 {
        func byte(_ f: Float) -> UInt32 { UInt32(UInt8(bitPattern: Int8(max(-127, min(127, (f * 127).rounded()))))) }
        return byte(n.x) | byte(n.y) << 8 | byte(n.z) << 16
    }

    static func pack(_ c: ArmyVec, _ a: Float) -> UInt32 {
        func byte(_ f: Float) -> UInt32 { UInt32(max(0, min(255, (f * 255).rounded()))) }
        return byte(sqrtf(max(0, c.x))) | byte(sqrtf(max(0, c.y))) << 8 | byte(sqrtf(max(0, c.z))) << 16 | byte(a) << 24
    }

    func plate(_ nu: Int, _ nv: Int, closed: Bool = false, _ skin: NearSkin, _ color: ArmyVec, thick: Float, core: ArmyVec, shade: Float = 1, bind: Bind, point: @escaping (Float, Float, Float) -> ArmyVec) {
        var rows: [(Float, Float)] = [(0, 0), (0, 0.75), (0.035, 1)]
        for r in 1..<nv { rows.append((Float(r) / Float(nv), 1)) }
        rows += [(0.965, 1), (1, 0.75), (1, 0)]
        var columns: [(Float, Float)] = []
        if closed {
            columns = (0...nu).map { (Float($0) / Float(nu), 1) }
        } else {
            columns = [(0, 0), (0, 0.75), (0.03, 1)]
            for c in 1..<nu { columns.append((Float(c) / Float(nu), 1)) }
            columns += [(0.97, 1), (1, 0.75), (1, 0)]
        }
        if coarse {
            sheet(nu, nv, closed: closed, skin, color, core: core, bind: bind) { u, v in point(u, v, thick) }
            return
        }
        let us = (0..<columns.count).map(Float.init), vs = (0..<rows.count).map(Float.init)
        sheet(us.count - 1, vs.count - 1, closed: closed, skin, color, core: core, us: us, vs: vs, shade: { u, v in
            let h = min(columns[Int(u)].1, rows[Int(v)].1)
            return shade * (h < 0.5 ? 0.35 : 1)
        }, wear: { u, v in
            let c = columns[Int(u)], r = rows[Int(v)]
            let edge = min(min(r.0, 1 - r.0) * 6, closed ? 1 : min(c.0, 1 - c.0) * 7)
            return max(0, 1 - edge)
        }, bind: bind) { u, v in
            let c = columns[Int(u)], r = rows[Int(v)]
            return point(c.0, r.0, thick * min(c.1, r.1))
        }
    }

    func revolve(_ path: [SIMD2<Float>], _ segments: Int, _ skin: NearSkin, _ color: ArmyVec, at center: ArmyVec = .zero, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), wear: [Float]? = nil, shade: [Float]? = nil, bind: Bind, warp: ((Float, Int, ArmyVec) -> ArmyVec)? = nil) {
        let vs = (0..<path.count).map(Float.init)
            sheet(segments, path.count - 1, closed: true, skin, color, vs: vs, shade: shade.map { s in { _, v in s[Int(v)] } }, wear: wear.map { s in { _, v in s[Int(v)] } }, bind: bind) { u, v in
                let i = Int(v), a = u * 2 * Float.pi
                var p = ArmyVec(cosf(a) * path[i].x, path[i].y, sinf(a) * path[i].x)
                if let warp { p = warp(a, i, p) }
                return center + turn.act(p)
            }
    }

    func tube(_ points: [ArmyVec], _ radii: [Float], _ segments: Int, _ skin: NearSkin, _ color: ArmyVec, flat: Float = 1, caps: Bool = true, shade: Float = 1, wear: Float = 0, bind: Bind) {
        var spots = points, sizes = radii
        if caps {
            spots.insert(points[0], at: 0)
            sizes.insert(0, at: 0)
            spots.append(points[points.count - 1])
            sizes.append(0)
        }
        var frames: [(ArmyVec, ArmyVec)] = []
        var side = ArmyVec.zero
        for i in points.indices {
            let d = simd_normalize(points[min(points.count - 1, i + 1)] - points[max(0, i - 1)])
            if i == 0 { side = abs(d.y) < 0.9 ? simd_normalize(simd_cross(d, [0, 1, 0])) : simd_normalize(simd_cross(d, [0, 0, 1])) }
            side = simd_normalize(side - d * simd_dot(side, d))
            frames.append((side, simd_cross(d, side)))
        }
        sheet(segments, spots.count - 1, closed: true, skin, color, vs: (0..<spots.count).map(Float.init), shade: { _, _ in shade }, wear: { _, _ in wear }, bind: bind) { u, v in
            let i = Int(v), f = frames[max(0, min(points.count - 1, caps ? i - 1 : i))], a = u * 2 * Float.pi
            return spots[i] + (f.0 * cosf(a) + f.1 * sinf(a) * flat) * sizes[i]
        }
    }

    func prism(_ corners: Int, _ rows: Int, _ skin: NearSkin, _ color: ArmyVec, core: ArmyVec, wear: ((Int, Float) -> Float)? = nil, shade: ((Int, Float) -> Float)? = nil, bind: Bind, point: (Int, Float) -> ArmyVec) {
        for k in 0..<corners {
            if coarse && k % 2 == 1 && corners > 4 { continue }
            let next = coarse && corners > 4 ? (k + 2) % corners : (k + 1) % corners
            sheet(1, rows, closed: false, skin, color, core: core, us: coarse ? [0, 0.5, 1] : [0, 1], shade: shade.map { s in { u, v in s(u < 0.5 ? k : next, v) } }, wear: wear.map { s in { u, v in s(u < 0.5 ? k : next, v) } }, bind: bind) { u, v in
                simd_mix(point(k, v), point(next, v), ArmyVec(repeating: u))
            }
        }
    }

    func board(_ center: ArmyVec, _ size: ArmyVec, _ skin: NearSkin, _ color: ArmyVec, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), bind: Bind) {
        let axis = size.y >= size.x && size.y >= size.z ? 1 : (size.x >= size.z ? 0 : 2)
        let a = (axis + 1) % 3, b = (axis + 2) % 3
        let h = size / 2
        let ring: [SIMD2<Float>] = [[-1, -1], [1, -1], [1, 1], [-1, 1]]
        prism(4, 1, skin, color, core: center, wear: { _, _ in 0.5 }, bind: bind) { k, v in
            var p = ArmyVec.zero
            p[axis] = (v * 2 - 1) * h[axis]
            p[a] = ring[k].x * h[a]
            p[b] = ring[k].y * h[b]
            return center + turn.act(p)
        }
        for end in [Float(-1), 1] {
            sheet(1, 1, closed: false, skin, color * 0.8, core: center, us: [0, 1], vs: [0, 1], bind: bind) { u, v in
                var p = ArmyVec.zero
                p[axis] = end * h[axis]
                p[a] = (u * 2 - 1) * h[a]
                p[b] = (v * 2 - 1) * h[b]
                return center + turn.act(p)
            }
        }
    }

    func rivet(_ at: ArmyVec, _ normal: ArmyVec, _ r: Float, _ color: ArmyVec, _ bind: Bind) {
        guard !coarse && !soft else { return }
        revolve([[r, 0], [r * 0.75, r * 0.5], [0, r * 0.72]], 5, .brass, color, at: at, turn: simd_quatf(from: [0, 1, 0], to: simd_normalize(normal)), wear: [0.2, 0.8, 1], bind: bind)
    }

    static let trunkKeys: [(Float, SIMD4<Float>)] = [
        (0.90, [0.166, 0.112, 0.128, 0.012]), (1.03, [0.142, 0.098, 0.102, 0.008]), (1.17, [0.156, 0.118, 0.106, 0.0]),
        (1.29, [0.176, 0.128, 0.120, 0.0]), (1.385, [0.182, 0.106, 0.118, 0.006]), (1.445, [0.142, 0.078, 0.094, 0.012]), (1.50, [0.070, 0.062, 0.066, 0.016])]

    static func trunk(_ a: Float, _ y: Float, _ h: Float) -> ArmyVec {
        let r = armyTrack(trunkKeys, y)
        let p = armyOval(a, r.x + h, r.y + h, r.z + h, 0.86)
        return [p.x, y, p.y + r.w]
    }

    static let trunkBind: Bind = { p in (1, 0, armyStep(1.15, 1.0, p.y)) }
    static let skirtBind: Bind = { p in
        let drop = armyStep(1.0, 0.62, p.y)
        return (0, p.x < 0 ? 9 : 12, drop * 0.62 * armyStep(0.0, 0.09, abs(p.x)))
    }
    func armBind(_ side: Float) -> Bind {
        let upper = side < 0 ? 3 : 6
        return { p in
            if p.y > 1.38 { return (upper, 1, 0.5 * armyStep(1.38, 1.48, p.y)) }
            return (upper, upper + 1, armyStep(1.185, 1.095, p.y))
        }
    }
    func legBind(_ side: Float) -> Bind {
        let thigh = side < 0 ? 9 : 12
        return { p in
            if p.y > 0.8 { return (thigh, 0, 0.6 * armyStep(0.8, 0.93, p.y)) }
            if p.y > 0.25 { return (thigh, thigh + 1, armyStep(0.555, 0.455, p.y)) }
            return (thigh + 1, thigh + 2, armyStep(0.13, 0.07, p.y))
        }
    }

    func legs(_ style: Int) {
        let cloth = style == 0 ? tone.deep * 0.9 : tone.leather * 0.95
        for side in [Float(-1), 1] {
            mirror = side
            let bind = legBind(side)
            let keys: [(Float, SIMD4<Float>)] = [(0.09, [0.037, 0.040, 0.044, 0.02]), (0.2, [0.041, 0.042, 0.050, 0.016]), (0.33, [0.053, 0.048, 0.071, 0.010]), (0.43, [0.053, 0.052, 0.064, 0.004]), (0.505, [0.056, 0.063, 0.053, -0.002]), (0.62, [0.069, 0.074, 0.070, 0.0]), (0.78, [0.084, 0.086, 0.094, 0.004]), (0.93, [0.088, 0.092, 0.104, 0.006])]
            sheet(10, 11, .cloth, cloth, vs: [0, 0.16, 0.3, 0.4, 0.47, 0.52, 0.57, 0.65, 0.75, 0.87, 1], shade: { _, v in 1 - 0.65 * armyStep(0.62, 0.9, v) }, bind: bind) { u, v in
                let y = 0.09 + v * 0.80, a = u * 2 * Float.pi
                let r = armyTrack(keys, y)
                let loose: Float = 0.006 + 0.006 * sinf(y * 74 + sinf(a * 2) * 1.4) * (armyBell(y - 0.42, 0.12) + armyBell(y - 0.2, 0.09)) + 0.004 * sinf(a * 5 + y * 13)
                let p = armyOval(a, r.x + loose, r.y + loose, r.z + loose)
                return [0.092 + p.x, y, p.y + r.w]
            }
            let leather = tone.leather * 0.62
            sheet(12, 6, .leather, leather, vs: [0, 0.2, 0.45, 0.7, 0.9, 0.97, 1], wear: { _, v in v > 0.92 ? 0.9 : 0.1 }, bind: bind) { u, v in
                let y = 0.06 + v * (style == 1 ? 0.21 : 0.29), a = u * 2 * Float.pi
                let r = armyTrack(keys, max(0.09, y))
                let puff: Float = 0.013 + 0.005 * sinf(y * 95 + a) + (v > 0.95 ? -0.006 : (v > 0.85 ? 0.005 : 0))
                let p = armyOval(a, r.x + puff, r.y + puff, r.z + puff)
                return [0.092 + p.x, y, p.y + r.w]
            }
            if !coarse {
                for y in [Float(0.105), 0.2] where style != 2 {
                    plate(10, 1, closed: true, .leather, leather * 0.6, thick: 0.006, core: [0.092, y, 0.02], bind: bind) { u, v, h in
                        let yy = y + v * 0.022, a = u * 2 * Float.pi, r = armyTrack(keys, max(0.09, yy))
                        let p = armyOval(a, r.x + 0.017 + h, r.y + 0.017 + h, r.z + 0.017 + h)
                        return [0.092 + p.x, yy, p.y + r.w]
                    }
                }
            }
            let foot = side < 0 ? 11 : 14
            for sole in [false, true] {
                let zs: [(Float, SIMD4<Float>)] = [(0, [0.022, 0.035, 0, 0]), (0.08, [0.036, 0.075, 0, 0]), (0.3, [0.039, 0.088, 0, 0]), (0.5, [0.043, 0.068, 0, 0]), (0.72, [0.049, 0.048, 0.004, 0]), (0.9, [0.042, 0.040, 0.004, 0]), (1, [0.018, 0.024, 0.002, 0])]
                sheet(10, 9, sole ? .plain : .leather, sole ? tone.leather * 0.16 : leather, vs: sole ? [0, 0.05, 0.3, 0.6, 0.85, 1] : [0, 0.04, 0.2, 0.42, 0.62, 0.8, 0.94, 1], shade: { _, _ in sole ? 0.5 : 1 }, wear: { _, v in v > 0.8 ? 0.6 : 0.05 }, bind: NearForge.rigid(foot)) { u, v in
                    let r = armyTrack(zs, v), a = u * 2 * Float.pi
                    let shrink: Float = v == 0 || v == 1 ? 0 : 1
                    let grow: Float = sole ? 1.12 : 1
                    var y = sole ? 0.009 + sinf(a) * 0.009 : 0.014 + max(0, 0.5 + 0.62 * sinf(a)) * r.y
                    if shrink == 0 { y = sole ? 0.009 : 0.02 + r.y * 0.4 }
                    return [0.092 + r.z + cosf(a) * r.x * shrink * grow, y, 0.085 - v * (sole ? 0.262 : 0.255) + (sole ? 0.003 : 0)]
                }
            }
            if style == 2 {
                plate(8, 5, .steel, steel, thick: 0.006, core: [0.092, 0.3, 0.04], bind: bind) { u, v, h in
                    let y = 0.115 + v * 0.35, a = -Float.pi / 2 + (u - 0.5) * 3.5, r = armyTrack(keys, y)
                    let ridge = 0.007 * armyBell(u - 0.5, 0.06)
                    let p = armyOval(a, r.x + 0.020 + h, r.y + 0.022 + h + ridge, r.z + 0.018 + h)
                    return [0.092 + p.x, y, p.y + r.w]
                }
                revolve([[0.056, 0], [0.056, 0.006], [0.046, 0.024], [0.025, 0.037], [0, 0.043]], 12, .steel, steel, at: [0.092, 0.51, -0.050], turn: simd_quatf(from: [0, 1, 0], to: [0, 0, -1]), wear: [0.9, 0.9, 0.1, 0.2, 0.6], bind: bind)
                if !coarse {
                    for y in [Float(0.17), 0.4] {
                        tube((0...6).map { i in
                            let a = Float(i) / 6 * Float.pi * 1.1 - 0.05 * Float.pi, r = armyTrack(keys, y)
                            return [0.092 + cosf(a) * (r.x + 0.018), y, sinf(a) * (r.z + 0.016) + r.w]
                        }, [Float](repeating: 0.006, count: 7), 4, .leather, leather * 0.7, bind: bind)
                    }
                }
            } else if style == 1 {
                for turn in 0..<(coarse ? 1 : 2) {
                    let lean: Float = turn == 0 ? 1 : -1
                    sheet(26, 3, closed: false, .cloth, tone.cream * 0.34, core: [0.092, 0.3, 0.01], wear: { _, v in v < 0.1 || v > 0.9 ? 1 : 0.1 }, bind: bind) { u, v in
                        let a = u * 4 * 2 * Float.pi * lean + 1, y = 0.24 + u * 0.19 + v * 0.036
                        let r = armyTrack(keys, y), h: Float = 0.016 + 0.004 * sinf(v * Float.pi) + (turn == 0 ? 0 : 0.003)
                        let p = armyOval(a, r.x + h, r.y + h, r.z + h)
                        return [0.092 + p.x, y, p.y + r.w]
                    }
                }
            }
        }
        mirror = 1
    }

    func trunkLayer(_ style: Int) {
        let skin: NearSkin = style == 0 ? .mail : (style == 1 ? .quilt : (style == 2 ? .leather : .mail))
        let color = style == 0 || style == 3 ? iron : (style == 1 ? tone.primary * 1.1 : tone.leather * 1.25)
        sheet(24, 13, skin, color, shade: { u, v in
            let y = 0.97 + v * 0.53
            let pit = armyBell(y - 1.32, 0.1) * armyBell(abs(cosf(u * 2 * .pi)) - 1, 0.25)
            return 1 - 0.5 * pit - 0.4 * armyStep(1.45, 1.5, y)
        }, bind: NearForge.trunkBind) { u, v in
            let y = 0.97 + v * 0.53, a = u * 2 * Float.pi
            let sag = 0.008 * armyBell(y - 1.06, 0.05) * (1 + sinf(a * 6 + 1)) + 0.0035 * sinf(a * 7 + y * 26) * armyStep(1.42, 1.25, y)
            return NearForge.trunk(a, y, 0.013 + sag)
        }
        if style == 3 {
            if attacker {
                for (k, band) in [(Float(1.0), Float(1.125)), (1.105, 1.24), (1.22, 1.375)].enumerated() {
                    plate(20, 2, closed: true, .scales, steel * 0.8, thick: 0.007, core: [0, band.0, 0], bind: NearForge.trunkBind) { u, v, h in
                        let y = band.0 + v * (band.1 - band.0), a = u * 2 * Float.pi
                        let keel = 0.012 * armyBell(sinf(a) + 1, 0.05)
                        return NearForge.trunk(a, y, 0.026 + h + (1 - v) * 0.011 + keel - Float(k) * 0.001)
                    }
                }
                for side in [Float(-1), 1] {
                    mirror = side
                    plate(3, 5, .leather, tone.leather, thick: 0.008, core: [0.11, 1.3, 0], bind: NearForge.trunkBind) { u, v, h in
                        let t = v * Float.pi
                        return [0.078 + u * 0.05, 1.355 + sinf(t) * (0.108 + h), -cosf(t) * (0.108 + h) + 0.004]
                    }
                }
                mirror = 1
            } else {
                for back in [Float(-1), 1] {
                    plate(18, 6, .steel, steel, thick: 0.007, core: [0, 1.2, 0], bind: NearForge.trunkBind) { u, v, h in
                        let a = back * Float.pi / 2 + (u - 0.5) * 2.75
                        let notch = 0.075 * powf(abs(u - 0.5) * 2, 3) * armyStep(0.5, 1, v)
                        let y = 1.035 + v * 0.375 - notch - 0.02 * armyBell(u - 0.5, 0.2) * v
                        let spread = (u - 0.5) * 12 * (1 + v * 0.5)
                        let flute = back < 0 ? 0.0065 * cosf(spread * 2.1) * armyStep(0.12, 0.42, v) * armyStep(1.02, 0.8, v) * armyBell(u - 0.5, 0.33) : 0
                        let belly = 0.014 * armyBell(v - 0.45, 0.35) * armyBell(u - 0.5, 0.35)
                        return NearForge.trunk(a, y, 0.027 + h + flute + belly)
                    }
                }
                for k in 0..<2 {
                    let low = 0.985 - Float(k) * 0.042
                    plate(20, 2, .steel, steel * 0.92, thick: 0.006, core: [0, low, 0], bind: NearForge.trunkBind) { u, v, h in
                        let a = -Float.pi / 2 + (u - 0.5) * 3.0
                        return NearForge.trunk(a, max(0.91, low + v * 0.062), 0.034 + h - v * 0.01 + Float(k) * 0.005)
                    }
                }
            }
        } else if style == 2 && !coarse {
            for side in [Float(-1), 1] {
                tube((0...7).map { i in
                    let t = Float(i) / 7
                    var p = NearForge.trunk(-Float.pi / 2 + side * (0.12 + 0.05 * sinf(t * 9)), 1.03 + t * 0.35, 0.018)
                    p.x += side * 0.006
                    return p
                }, [Float](repeating: 0.0045, count: 8), 4, .leather, tone.leather * 0.5, bind: NearForge.trunkBind)
            }
        }
    }

    func skirt(_ hem: Float, _ style: Int) {
        let skin: NearSkin = style == 0 || style == 3 ? .mail : (style == 1 ? .quilt : .leather)
        func at(_ a: Float, _ v: Float, _ h: Float, _ hem: Float) -> ArmyVec {
            let y = 1.015 - v * (1.015 - hem)
            let r = armyTrack([(0, [0.150, 0.106, 0.116, 0.008]), (0.3, [0.182, 0.135, 0.150, 0.010]), (1, [0.218, 0.178, 0.198, 0.012])], v)
            let fold = v * (0.012 * sinf(a * 8 + 0.7) + 0.008 * sinf(a * 5 + 2.1))
            let p = armyOval(a, r.x + h + fold, r.y + h + fold, r.z + h + fold, 0.95)
            return [p.x, y + v * 0.008 * sinf(a * 5), p.y + r.w]
        }
        var layers: [(Float, Float, NearSkin, ArmyVec)] = []
        if style == 1 || style == 2 {
            let hide: ArmyVec = style == 1 ? tone.primary * 1.1 : tone.leather * 1.2
            layers.append((hem, Float(0), skin, hide))
        } else {
            layers.append((hem, Float(-0.008), .cloth, tone.primary))
            layers.append((hem + 0.10, Float(0.008), .mail, iron))
        }
        for (low, h, kind, color) in layers {
            sheet(26, 7, kind, color, vs: [0, 0.2, 0.4, 0.6, 0.8, 0.95, 1], shade: { _, v in v < 0.1 ? 0.6 : 1 }, wear: { _, v in v > 0.9 ? 0.9 : 0 }, bind: NearForge.skirtBind) { u, v in at(u * 2 * .pi, v, h, low) }
            if !coarse {
                sheet(26, 2, kind, color * 0.45, inside: true, shade: { _, _ in 0.3 }, bind: NearForge.skirtBind) { u, v in at(u * 2 * .pi, 1 - v * 0.5, h - 0.009 * min(1, v * 4), low) }
            }
        }
    }

    func belt(_ side: Float) {
        let hide = tone.leather
        plate(24, 2, closed: true, .leather, hide * 0.7, thick: 0.009, core: [0, 1, 0], bind: NearForge.trunkBind) { u, v, h in
            NearForge.trunk(u * 2 * .pi, 0.985 + v * 0.042, 0.032 + h)
        }
        guard !coarse else { return }
        let bind = NearForge.trunkBind
        let front = NearForge.trunk(-.pi / 2, 1.006, 0.046)
        tube((0...10).map { i in
            let a = Float(i) / 10 * 2 * Float.pi
            return front + [cosf(a) * 0.027, sinf(a) * 0.025, -0.003]
        }, [Float](repeating: 0.0052, count: 11), 5, .brass, brass, caps: false, wear: 0.6, bind: bind)
        tube([front + [-0.004, 0, -0.006], front + [0.028, 0.002, -0.008]], [0.004, 0.003], 4, .brass, brass, bind: bind)
        sheet(3, 5, closed: false, .leather, hide * 0.7, core: [0.05, 0.9, 0.1], wear: { _, v in v > 0.8 ? 0.8 : 0.2 }, bind: NearForge.skirtBind) { u, v in [0.035 + u * 0.03, 1.0 - v * 0.17, front.z - 0.006 - v * 0.045 + 0.01 * sinf(v * 3)] }
        mirror = side
        sheet(12, 7, .leather, hide * 1.1, vs: [0, 0.02, 0.15, 0.4, 0.7, 0.92, 1], wear: { _, v in v > 0.3 && v < 0.5 ? 0.7 : 0.2 }, bind: NearForge.skirtBind) { u, v in
            let a = u * 2 * Float.pi
            let r: Float = v == 0 || v == 1 ? 0 : (v < 0.1 ? 0.8 : 1)
            let p = armyOval(a, 0.044 * r, 0.032 * r, 0.02 * r, 0.7)
            return [0.168 + p.y * 0.4 + v * 0.02, 0.985 - v * 0.125, -0.062 + p.x - 0.012 * v]
        }
        plate(5, 3, .leather, hide * 0.85, thick: 0.005, core: [0.12, 0.95, -0.06], bind: NearForge.skirtBind) { u, v, h in
            [0.185 + h + 0.018 * sinf(v * 2.2) + v * 0.008, 0.995 - v * 0.07 * (1 - 0.35 * powf(abs(u - 0.5) * 2, 2)), -0.108 + u * 0.09]
        }
        rivet([0.214, 0.938, -0.063], [1, 0, 0], 0.006, brass, NearForge.skirtBind)
        mirror = -side
        let hip = ArmyVec(0.19, 0.99, -0.01), tip = ArmyVec(0.235, 0.72, 0.06)
        tube([hip, simd_mix(hip, tip, ArmyVec(repeating: 0.5)), tip], [0.021, 0.019, 0.009], 7, .leather, hide * 0.55, flat: 0.6, wear: 0.3, bind: NearForge.skirtBind)
        let up = simd_normalize(hip - tip)
        tube([hip + up * 0.012, hip + up * 0.1], [0.012, 0.011], 6, .wood, tone.wood * 0.6, bind: NearForge.skirtBind)
        tube([hip + up * 0.004 - [0, 0, 0.032], hip + up * 0.004 + [0, 0, 0.032]], [0.007, 0.007], 5, .brass, brass, wear: 0.5, bind: NearForge.skirtBind)
        revolve([[0, -0.011], [0.014, -0.004], [0.014, 0.006], [0, 0.012]], 7, .brass, brass, at: hip + up * 0.11, wear: [0, 0.6, 0.6, 0.6], bind: NearForge.skirtBind)
        mirror = 1
    }

    func strap() {
        guard !coarse else { return }
        sheet(3, 26, closed: true, .leather, tone.leather * 0.75, core: [0, 1.2, 0], us: [0, 0.03, 0.97, 1], wear: { u, _ in u < 0.1 || u > 0.9 ? 0.8 : 0.1 }, bind: NearForge.trunkBind) { u, v in
            let a = v * 2 * Float.pi + 0.5
            let y = 1.215 + 0.19 * cosf(a) + (u - 0.5) * 0.04
            return NearForge.trunk(a, y, u == 0 || u == 1 ? 0.028 : 0.043)
        }
    }

    func arms(_ style: Int, bracer: Int, trunk: Int = 2) {
        let skin: NearSkin = style == 3 ? .spare : (style == 0 ? .mail : (style == 1 ? .quilt : .cloth))
        let color = style == 3 ? ArmyVec(repeating: 1) : (style == 0 ? iron : (style == 1 ? tone.primary * 1.0 : tone.deep * 1.35))
        let keys: [(Float, SIMD4<Float>)] = [(0.875, [0.029, 0.027, 0.024, 0]), (0.93, [0.034, 0.031, 0.029, 0]), (1.06, [0.047, 0.045, 0.043, 0]), (1.14, [0.045, 0.044, 0.047, 0]), (1.26, [0.053, 0.056, 0.054, 0]), (1.36, [0.061, 0.063, 0.063, 0]), (1.43, [0.058, 0.060, 0.062, 0]), (1.475, [0.034, 0.038, 0.040, 0]), (1.488, [0, 0, 0, 0])]
        for side in [Float(-1), 1] {
            mirror = side
            let bind = armBind(side)
            func arm(_ a: Float, _ y: Float, _ h: Float) -> ArmyVec {
                let r = armyTrack(keys, y), p = armyOval(a, r.x + h, r.y + h, r.z + h)
                return [0.188 + p.x - 0.012 * armyStep(1.4, 1.49, y), y, 0.01 + p.y]
            }
            let low: Float = style == 0 ? 1.03 : 0.875, cap: Float = 1.375, split: Float = 0.62
            func level(_ v: Float) -> Float { v < split ? low + v / split * (cap - low) : cap + 0.108 * sinf((v - split) / (1 - split) * .pi / 2) }
            if style == 3 {
                sheet(12, 6, skin, color, shade: { u, v in
                    let y = low + v * (cap - low)
                    return (1 - 0.55 * armyStep(0.2, 1, -cosf(u * 2 * .pi)) * armyStep(1.1, 1.34, y)) * (1 - 0.45 * armyStep(1.300, 1.322, y))
                }, bind: bind) { u, v in
                    let y = low + v * (cap - low)
                    return arm(u * 2 * .pi, y, 0.002 + 0.007 * armyBell(y - 1.27, 0.06) + 0.004 * armyBell(y - 1.07, 0.04))
                }
                sheet(12, 8, trunk == 1 ? .quilt : .leather, trunk == 1 ? tone.primary * 1.1 : tone.leather * 1.25, shade: { u, v in
                    (v < 0.05 ? 0.35 : 1) * (1 - 0.45 * armyStep(0.2, 1, -cosf(u * 2 * .pi)))
                }, wear: { _, v in v > 0.05 && v < 0.2 ? 0.8 : 0.1 }, bind: bind) { u, v in
                    let a = u * 2 * Float.pi, k = v * 8
                    if k < 2.5 { return arm(a, k < 0.5 ? 1.324 : (k < 1.5 ? 1.318 : 1.350), k < 0.5 ? 0.003 : 0.015 + 0.002 * sinf(a * 5 + side)) }
                    let t = (k - 2) / 6 * Float.pi / 2, wide = cosf(t), lean = 1 - wide
                    let p = armyOval(a, 0.077 * wide, 0.079 * wide, 0.079 * wide)
                    return [0.184 + p.x - 0.060 * lean, cap + 0.112 * sinf(t), 0.010 + p.y]
                }
            } else { sheet(12, 13, skin, color, vs: (0...6).map { Float($0) / 6 * split } + (1...7).map { split + (1 - split) * Float($0) / 7 }, shade: { u, v in
                let y = level(v)
                return 1 - 0.55 * armyStep(0.2, 1, -cosf(u * 2 * .pi)) * armyStep(1.1, 1.34, y)
            }, wear: { _, v in v < 0.05 ? 0.8 : 0 }, bind: bind) { u, v in
                let y = level(v), a = u * 2 * Float.pi
                let fold = style == 3 ? 0.007 * armyBell(y - 1.27, 0.06) + 0.004 * armyBell(y - 1.07, 0.04) - 0.006 : 0.0055 * sinf(y * 88 + 1.7 * sinf(a)) * (armyBell(y - 1.14, 0.07) + 0.6 * armyBell(y - 0.99, 0.06)) + 0.003 * sinf(a * 4 + y * 21)
                if v > split {
                    let t = (v - split) / (1 - split) * Float.pi / 2, wide = cosf(t), lean = 1 - wide, h: Float = style == 0 ? 0.001 : 0.009
                    let p = armyOval(a, (0.062 + h) * wide, (0.064 + h) * wide, (0.064 + h) * wide)
                    return [0.184 + p.x - 0.060 * lean, y, 0.010 + p.y]
                }
                return arm(a, y, 0.008 + fold + (style == 0 ? 0.008 * armyStep(1.12, 1.03, y) : 0))
            } }
            if style == 0 {
                sheet(8, 3, .cloth, tone.deep * 1.2, bind: bind) { u, v in arm(u * 2 * .pi, 0.875 + v * 0.22, 0.004 + 0.004 * sinf(v * 26 + u * 9)) }
            }
            if bracer > 0 {
                let metal = bracer == 2
                plate(10, 3, closed: true, metal ? .steel : .leather, metal ? steel : tone.leather * 0.9, thick: metal ? 0.006 : 0.007, core: [0.188, 0.98, 0.01], bind: bind) { u, v, h in
                    let y = 0.892 + v * 0.165
                    let ridge: Float = metal ? 0.005 * armyBell(sinf(u * 2 * .pi) + 1, 0.12) : 0
                    return arm(u * 2 * .pi, y, 0.013 + h + ridge + 0.006 * v)
                }
                if !coarse && !metal {
                    for k in 0..<2 {
                        plate(9, 1, closed: true, .leather, tone.leather * 0.45, thick: 0.004, core: [0.188, 0.98, 0.01], bind: bind) { u, v, h in arm(u * 2 * .pi, 0.912 + Float(k) * 0.09 + v * 0.012, 0.021 + h + Float(k) * 0.004) }
                    }
                }
                if metal {
                    revolve([[0.046, -0.004], [0.046, 0.004], [0.036, 0.018], [0.015, 0.029], [0, 0.031]], 10, .steel, steel, at: [0.192, 1.14, 0.048], turn: simd_quatf(from: [0, 1, 0], to: simd_normalize([0.35, 0, 1])), wear: [0.8, 0.8, 0.1, 0.2, 0.5], bind: bind)
                }
            }
        }
        mirror = 1
    }

    func pauldrons(_ big: Bool) {
        for side in [Float(-1), 1] {
            mirror = side
            let bone = side < 0 ? 3 : 6
            let bind: Bind = { p in (bone, 1, 0.45 * armyStep(1.33, 1.44, p.y)) }
            let center = ArmyVec(0.186, 1.418, 0.012)
            let lames = big ? 4 : 2
            for k in (0..<lames).reversed() {
                let start = Float(k) * (big ? 0.40 : 0.60), end = start + (big ? 0.62 : 1.02)
                let radius: Float = (big ? 0.090 : 0.087) - Float(k) * 0.0028
                plate(k == 0 ? 12 : 9, 2, closed: false, attacker && !big ? .leather : .steel, attacker && !big ? tone.leather * 0.9 : steel * (1 - Float(k) * 0.05), thick: 0.006, core: center - [0.03, 0.06, 0], bind: bind) { u, v, h in
                    let polar = end + (start - end) * v
                    let a = (u - 0.5) * (k == 0 ? 6.0 : 4.1)
                    let flute: Float = self.attacker ? 0.006 * armyBell(u - 0.5, 0.045) : 0.0035 * cosf(a * 7) * armyStep(0.15, 0.6, polar)
                    let r = radius + h + flute + (1 - v) * 0.003
                                    let d = ArmyVec(sinf(polar) * cosf(a), cosf(polar), sinf(polar) * sinf(a) * 1.02)
                    let tilt = simd_quatf(angle: -0.42, axis: [0, 0, 1])
                    return center + tilt.act(d) * [r * 1.02, r * 1.0, r]
                }
            }
            if big { rivet(center + [0.052, 0.085, 0], [0.5, 1, 0], 0.008, brass, bind) }
        }
        mirror = 1
    }

    func fists(_ skin: NearSkin) {
        for side in [Float(-1), 1] {
            mirror = side
            let bind = NearForge.rigid(side < 0 ? 5 : 8)
            let color = skin == .leather ? tone.leather * 1.05 : ArmyVec(repeating: 1)
            guard !coarse else {
                revolve([[0, -0.045], [0.034, -0.03], [0.036, 0.03], [0, 0.045]], 5, skin, color, at: [0.01, 0, 0.012], bind: bind)
                continue
            }
            for k in 0..<4 {
                let y = 0.036 - Float(k) * 0.0215, thick: Float = [0.0104, 0.0112, 0.0108, 0.0092][k]
                let path = [0.45, -0.25, -0.95, -1.7, -2.45, -3.15, -3.75].enumerated().map { i, a -> ArmyVec in
                    let r: Float = i == 0 ? 0.040 : (i % 2 == 1 ? 0.0325 : 0.0290)
                    return [cosf(Float(a)) * r, y + 0.002 * Float(i) * (1.5 - Float(k)) * 0.3, sinf(Float(a)) * r]
                }
                tube(path, [thick * 1.05, thick * 1.14, thick, thick * 1.06, thick * 0.95, thick * 0.92, thick * 0.62], 5, skin, color, wear: 0.25, bind: bind)
            }
            tube([[0.026, 0.012, 0.058], [0.012, 0.034, 0.045], [-0.008, 0.046, 0.032], [-0.024, 0.044, 0.014], [-0.03, 0.038, -0.004]], [0.0145, 0.0145, 0.0125, 0.0118, 0.0075], 6, skin, color, wear: 0.25, bind: bind)
            sheet(10, 6, skin, color, shade: { _, _ in 0.95 }, wear: { _, v in v > 0.8 ? 0.6 : 0.1 }, bind: bind) { u, v in
                let a = u * 2 * Float.pi
                let c = simd_mix(ArmyVec(0.022, -0.022, 0.096), ArmyVec(0.036, 0.003, 0.004), ArmyVec(repeating: v)) + ArmyVec(0.011 * sinf(v * .pi), 0, 0)
                let wide: Float = 0.027 + 0.020 * armyStep(0, 0.6, v) - 0.006 * armyStep(0.75, 1, v)
                let deep: Float = 0.026 - 0.011 * armyStep(0, 0.8, v)
                let close: Float = v > 0.99 ? 0.55 : 1
                let p = armyOval(a, deep * close, wide * close, wide * close, 0.8)
                return c + [p.x, p.y, 0]
            }
        }
        mirror = 1
    }

    static func skull(_ x: Float, _ y: Float) -> ArmyVec {
        let t = y / 0.118
        let width: Float = 0.0765 * sqrtf(max(0, 1 - powf(max(0, t), 2.6))) * (1 - 0.30 * armyStep(-0.15, -1.02, t))
        let q = min(1, abs(x)), sx = copysignf(q, x)
        let px = sx * width
        var z: Float = -0.088 * sqrtf(max(0, 1 - powf(q, 2.35))) * (0.86 + 0.14 * armyStep(-1.1, -0.1, t)) * sqrtf(max(0.05, 1 - powf(max(0, t), 3.2)))
        let ax = abs(px)
        z -= 0.0068 * armyBell(y - 0.0245, 0.0095) * armyStep(0.058, 0.03, ax) * (1 - 0.35 * armyBell(ax, 0.007))
        z += 0.0105 * armyBell(ax - 0.0305, 0.0165) * armyBell(y - 0.0075, y < 0.0075 ? 0.0145 : 0.0105)
        z -= 0.0042 * armyBell(ax - 0.0305, 0.011) * armyBell(y - 0.0070, 0.0065)
        let down = min(1, max(0, (0.017 - y) / 0.05))
        let nose = armyStep(0.020, 0.008, y) * armyStep(-0.0445, -0.0365, y)
        z -= nose * (0.006 + 0.0195 * powf(down, 1.15)) * armyBell(ax, 0.0075 + 0.0035 * down)
        z -= 0.0075 * armyBell(ax - 0.0115, 0.0052) * armyBell(y + 0.0335, 0.0062)
        z -= 0.0026 * armyBell(ax - 0.047, 0.024) * armyBell(y + 0.0175, 0.024)
        z += 0.0010 * armyBell(ax - 0.044, 0.020) * armyBell(y + 0.054, 0.024)
        z -= 0.0062 * armyBell(ax, 0.028) * armyBell(y + 0.0605, 0.018)
        z -= 0.0040 * armyBell(ax, 0.017) * (armyBell(y + 0.0545, 0.0042) + 1.15 * armyBell(y + 0.0672, 0.0050))
        z += 0.0036 * armyBell(ax, 0.024) * armyBell(y + 0.0605, 0.0024)
        z += 0.0036 * armyBell(ax, 0.022) * armyBell(y + 0.0775, 0.0058)
        z -= 0.0085 * armyBell(ax, 0.0185) * armyBell(y + 0.0965, 0.0135)
        z += 0.0032 * armyBell(ax - 0.0175 - 0.12 * max(0, -0.036 - y), 0.0045) * armyStep(-0.034, -0.044, y) * armyStep(-0.064, -0.054, y)
        if y < -0.100 { z += powf((-0.100 - y) / 0.028, 1.5) * 0.066 }
        return [px, y, z]
    }

    func visage(_ x: Float, _ y: Float, _ cast: Int) -> ArmyVec {
        var p = NearForge.skull(x, y)
        let ax = abs(p.x), k = Float(cast) - 1
        let jaw = armyStep(-0.02, -0.085, y), tip = armyBell(y + 0.029, 0.013), brow = armyBell(y - 0.0255, 0.010)
        p.x *= 1 + 0.05 * k * jaw
        p.z -= 0.003 * k * armyBell(ax, 0.011) * tip + 0.0018 * k * brow
        switch people {
        case .men: break
        case .elves:
            p.x *= 0.95 - 0.10 * jaw
            p.z -= 0.0035 * armyBell(ax - 0.045, 0.014) * armyBell(y + 0.008, 0.012)
            p.z += 0.003 * brow
        case .dwarves:
            p.x *= 1.07 + 0.06 * jaw
            p.z -= 0.010 * armyBell(ax, 0.0155) * tip + 0.0045 * brow + 0.004 * armyBell(ax - 0.044, 0.016) * armyBell(y + 0.018, 0.014)
        case .orcs:
            p.x *= 1.06 + 0.20 * jaw
            p.z -= 0.0115 * brow * armyStep(0.075, 0.03, ax) + 0.015 * jaw * armyStep(0.07, 0.02, ax)
            p.z += 0.011 * armyBell(ax, 0.009) * armyBell(y + 0.020, 0.018)
            p.z -= 0.0075 * armyBell(ax - 0.015, 0.009) * armyBell(y + 0.031, 0.010)
        case .goblins:
            p.x *= 1.05 - 0.15 * jaw + 0.05 * armyBell(y + 0.010, 0.016)
            p.z -= (0.026 + 0.008 * k) * armyBell(ax, 0.0105) * armyBell(y + 0.026, 0.017) + 0.015 * brow * armyStep(0.068, 0.030, ax)
            p.z -= 0.0030 * armyBell(ax - 0.047, 0.022) * armyBell(y + 0.014, 0.022) + 0.013 * armyBell(ax, 0.020) * armyBell(y + 0.094, 0.018)
            p.z += 0.0022 * armyBell(ax - 0.044, 0.021) * armyBell(y + 0.052, 0.026) + 0.004 * armyBell(ax - 0.0305, 0.016) * armyBell(y - 0.008, 0.010)
        case .clans:
            p.x *= 1.02
            p.z -= 0.0035 * brow + 0.003 * armyBell(ax, 0.009) * armyBell(y + 0.008, 0.012)
        }
        let side = min(1, abs(p.x) / 0.056)
        p.y += (people == .goblins ? 0.040 : 0.026) * side * side * armyStep(-0.062, -0.122, y)
        return p
    }

    func ears() {
        let long: Float, rise: Float, broad: Float
        switch people {
        case .goblins: (long, rise, broad) = (0.125, 0.045, 0.030)
        case .orcs: (long, rise, broad) = (0.050, 0.020, 0.022)
        case .elves: (long, rise, broad) = (0.030, 0.052, 0.015)
        default: (long, rise, broad) = (0.010, 0.026, 0.016)
        }
        for side in [Float(-1), 1] {
            mirror = side
            for inner in [false, true] {
                sheet(8, 5, .spare, ArmyVec(repeating: inner ? 0.68 : 1), core: [0.074 + long * (people == .goblins ? 0.30 : 0.36), 1.632 + rise * 0.55, 0.012 + long * (people == .goblins ? 0.40 : 0.35) + 0.25 * (people == .elves ? rise : 0.024)], wear: { _, v in v }, bind: NearForge.rigid(2)) { u, v in
                    let a = u * 2 * Float.pi, t = v
                    let wide = broad * (sinf(min(1, t * 1.25 + 0.22) * .pi) + 0.02) * (inner ? 0.62 : 1)
let out: Float = people == .goblins ? 0.60 : 0.72, back: Float = people == .goblins ? 0.80 : 0.70
                    let center = ArmyVec(0.074 + long * out * t, 1.632 + rise * t * (1.2 - 0.2 * t), 0.012 + long * back * t + (people == .elves ? 0.5 * rise : 0.012) * t)
                    let side = ArmyVec(back, 0, -out) / sqrtf(out * out + back * back)
                    return center + side * (cosf(a) * 0.0055 + (inner ? 0.0042 : 0) - abs(sinf(a)) * 0.004) + [0, sinf(a) * wide, 0]
                }
            }
        }
        mirror = 1
    }

    func scalp() {
        sheet(20, 9, .spare, [1, 1, 1], core: [0, 1.62, 0.01], shade: { u, v in (v < 0.12 ? 0.6 : 1) * (1 - 0.6 * armyStep(0.2, 0.8, -sinf(u * 2 * .pi)) * armyBell(v - 0.30, 0.11)) }, bind: { p in (2, 1, armyStep(1.54, 1.45, p.y)) }) { u, v in
            let a = u * 2 * Float.pi, y = 1.43 + v * 0.345
            let r = armyTrack([(1.43, [0.104, 0.074, 0.096, 0.016]), (1.465, [0.076, 0.058, 0.084, 0.020]), (1.50, [0.062, 0.050, 0.076, 0.022]), (1.55, [0.061, 0.047, 0.088, 0.018]), (1.62, [0.075, 0.074, 0.104, 0.012]), (1.69, [0.077, 0.080, 0.104, 0.010]), (1.745, [0.052, 0.058, 0.070, 0.012]), (1.775, [0, 0, 0, 0.012])], y)
            let neck: Float = people == .goblins ? 1 - 0.20 * armyStep(1.43, 1.49, y) * armyStep(1.60, 1.55, y) : 1
            let p = armyOval(a, r.x * neck, r.y * neck, r.z * neck)
            return [p.x, y, p.y + r.w]
        }
    }

    func tusks() {
        for side in [Float(-1), 1] {
            mirror = side
            tube([[0.021, 1.576, -0.088], [0.0235, 1.588, -0.103], [0.026, 1.604, -0.104]], [0.0062, 0.0052, 0.0012], 6, .plain, [0.30, 0.25, 0.16], bind: NearForge.rigid(2))
        }
        mirror = 1
    }

    func mane(_ length: Float, _ color: ArmyVec, wild: Float, under: Bool = false) {
        let bind: Bind = { p in (2, 1, armyStep(1.54, 1.42, p.y)) }
        if !coarse && !soft && !under {
            for k in 0..<34 {
                let t = Float(k) / 33, a = -Float.pi / 2 + 1.42 + t * (2 * Float.pi - 2.84), s = sinf(Float(k) * 12.9), c = cosf(Float(k) * 7.3)
                let end = length * (0.72 + 0.3 * abs(s))
                tube((0...4).map { i in
                    let v = Float(i) / 4, fall = 0.045 + v * end, k2 = 1 - min(1, fall / 0.11), dome = sqrtf(max(0, 1 - k2 * k2))
                    let rr = dome * (0.110 + 0.006 * s) * (1 + 0.24 * armyStep(0.17, 0.34, fall)) + 0.012 * v * v * c, turn = a + 0.10 * s * v
                    return [cosf(turn) * rr * 0.92, 1.785 - fall, 0.016 + sinf(turn) * rr * 1.12]
                }, [0.0012, 0.0030, 0.0034, 0.0026, 0.0008], 3, .hair, color * (0.72 + 0.28 * abs(c)), caps: false, bind: bind)
            }
        }
        func lock(_ u: Float, _ v: Float) -> SIMD2<Float> {
            let t = u * 14 + 0.65 * sinf(u * 9.4 + 1.3) + 0.24 * sinf(u * 23.1) + 0.30 * sinf(v * 5 + u * 21), n = floorf(t), f = t - n, r = sinf(n * 12.9898 + 4.1) * 43758.547
            return [min(1, 4.5 * f * (1 - f)), r - floorf(r)]
        }
        for layer in 0..<(coarse ? 1 : 2) {
            sheet(56, 14, closed: false, .hair, color * (layer == 0 ? 1 : 0.6), core: [0, 1.62, 0.01], shade: { u, v in let l = lock(u, v); return (0.58 + 0.42 * l.x * (0.65 + 0.35 * l.y)) * (0.66 + 0.34 * armyStep(0.02, 0.38, v)) }, bind: bind) { u, v in
                let l = lock(u, v), reach = length * (0.70 + 0.30 * l.y + 0.07 * l.x), fall = v * v * (0.55 * reach) + v * 0.45 * reach, y = 1.785 - fall
                let open = 1.12 * armyStep(0.036, 0.062, fall) + 0.30 * armyStep(0.08, 0.2, fall)
                let a = -Float.pi / 2 + open + u * (2 * Float.pi - 2 * open)
                let k = 1 - min(1, fall / 0.11), dome = sqrtf(max(0, 1 - k * k))
                let r = dome * (0.108 + wild * (0.004 + 0.010 * l.x + 0.020 * (l.y - 0.5) * armyStep(0.05, 0.3, fall)) - Float(layer) * 0.007 - (under ? 0.014 * armyStep(0.15, 0.09, fall) : 0))
                let flare = 1 + 0.30 * armyStep(0.17, 0.34, fall) + 0.03 * (l.y - 0.5) * dome
                return [cosf(a) * r * 0.90 * flare, y, 0.016 + sinf(a) * r * 1.10 * flare]
            }
        }
    }

    func mantle(_ color: ArmyVec) {
        let bind: Bind = { p in (1, p.x < 0 ? 3 : 6, 0.45 * armyStep(0.14, 0.24, abs(p.x))) }
        sheet(34, 9, .hair, color, core: [0, 1.35, 0], shade: { u, v in 0.55 + 0.45 * sinf(u * 83 + v * 15) * sinf(v * 11 + u * 20) }, wear: { _, v in v }, bind: bind) { u, v in
            let a = u * 2 * Float.pi, r = armyTrack([(0, [0.085, 0.085, 0.09, 0.012]), (0.18, [0.175, 0.128, 0.135, 0.012]), (0.45, [0.252, 0.165, 0.172, 0.012]), (1, [0.262, 0.178, 0.196, 0.012])], v)
            let shag = 0.012 * sinf(u * 119 + v * 23) + 0.010 * sinf(u * 61 - v * 31)
            let p = armyOval(a, r.x + shag, r.y + shag, r.z + shag)
            return [p.x, 1.492 - v * (0.21 + 0.05 * sinf(u * 47) + 0.06 * abs(cosf(a))), p.y + r.w]
        }
    }

    func face(_ beard: Int, shadow: Float, cast: Int = 1) {
        guard !coarse else {
            let jaw: Float = people == .orcs ? 0.066 : (people == .goblins ? 0.046 : 0.055)
            revolve([[0, -0.122], [jaw, -0.088], [0.079, 0.022], [0, 0.118]], 18, .spare, ArmyVec(repeating: 0.8), at: [0, 1.645, 0], bind: NearForge.rigid(2)) { _, _, p in [p.x, p.y, p.z * 1.2 - (p.y < -0.05 && p.z < 0 ? 0.012 : 0)] }
            if beard > 0 && !distant { chin(beard, cast) }
            return
        }
        let bind = NearForge.rigid(2)
        let center = ArmyVec(0, 1.648, 0.006)
        let us = (0...22).map { i -> Float in
            let t = Float(i) / 11 - 1
            return 0.5 + 0.5 * (t * 0.62 + 0.38 * t * abs(t) * abs(t))
        }
        sheet(22, 28, closed: false, .face, [1, 1, 1], core: center, us: us, shade: { u, v in
            let y = -0.128 + v * 0.218
            return (1 - 0.62 * armyStep(-0.098, -0.124, y)) * (1 - 0.6 * armyStep(0.75, 1, abs(u * 2 - 1))) * (1 - shadow * armyStep(0.012, 0.05, y))
        }, uv: { u, v in
            let p = NearForge.skull(u * 2 - 1, -0.128 + v * 0.218)
            return [p.x, p.y]
        }, bind: bind) { u, v in center + visage(u * 2 - 1, -0.128 + v * 0.218, cast) }
        if beard > 0 { chin(beard, cast) }
    }

    func chin(_ beard: Int, _ cast: Int) {
        let bind = NearForge.rigid(2), center = ArmyVec(0, 1.648, 0.006)
        let long: Float = [0, 0.018, 0.062, 0.185, 0.135][beard]
        let color = [ArmyVec.zero, ArmyVec(0.045, 0.026, 0.014), ArmyVec(0.10, 0.052, 0.024), ArmyVec(0.13, 0.055, 0.02), ArmyVec(0.12, 0.11, 0.10)][beard]
        sheet(14, 7, closed: false, .hair, color, core: center, shade: { _, v in 0.75 + 0.25 * v }, wear: { _, _ in 0 }, bind: bind) { u, v in
            let x = (u * 2 - 1) * 0.93
            let top: Float = -0.074 + 0.060 * powf(abs(x), 1.6)
            let y = top + (-0.118 - top) * v
            var p = visage(x, y, cast)
            let body = sinf(min(1, v * 1.5 + 0.05) * .pi * 0.55) * (1 - powf(abs(x), 5))
            p.z -= body * (0.010 + 0.004 * sinf(x * 31 + v * 4))
            p.x *= 1 + 0.10 * body
            p.y -= long * v * v * (1 - 0.75 * abs(x)) + 0.004 * sinf(x * 23) * v
            p.z -= long * (beard > 2 ? 0.42 : 0.22) * v * (beard > 2 ? 1.35 - v * 0.35 : 1)
            if beard > 2 { p.x *= 1 + 0.22 * sinf(min(1, v * 1.1) * .pi) }
            return center + p - [0, 0, coarse ? 0.012 : 0]
        }
        guard !coarse else { return }
        for side in [Float(-1), 1] {
            mirror = side
            tube([[0.002, -0.0485, -0.103], [0.013, -0.0505, -0.1005], [0.026, -0.0585, -0.0895], [0.032, -0.071, -0.0815]].map { center + $0 }, (beard > 2 ? [0.0075, 0.0095, 0.0078, 0.0025] : [0.0050, 0.0062, 0.0050, 0.0015]), 6, .hair, color, bind: bind)
        }
        mirror = 1
    }

    func coif(_ skin: NearSkin, _ color: ArmyVec, peak: Bool, open: Float, slit: Bool = false) {
        let soft = skin == .cloth || skin == .wool
        let bind: Bind = { p in (2, 1, armyStep(1.555, 1.455, p.y)) }
        let keys: [(Float, SIMD4<Float>)] = [(1.365, [0.222, 0.150, 0.165, 0.012]), (1.40, [0.212, 0.140, 0.158, 0.012]), (1.45, [0.158, 0.104, 0.122, 0.016]), (1.49, [0.098, 0.084, 0.092, 0.018]), (1.53, [0.082, 0.084, 0.088, 0.016]), (1.60, [0.090, 0.099, 0.108, 0.010]), (1.68, [0.095, 0.106, 0.120, 0.008]), (1.735, [0.079, 0.090, 0.104, 0.010]), (1.768, [0.045, 0.052, 0.064, 0.012]), (1.782, [0, 0, 0, 0.014])]
        let vs: [Float] = soft ? (0...24).map { Float($0) / 24 } : [0, 0.06, 0.15, 0.24, 0.31, 0.38, 0.46, 0.54, 0.62, 0.70, 0.78, 0.86, 0.93, 0.975, 1]
        func gap(_ y: Float) -> Float {
            let t = (y - 1.622) / 0.092
            return open * sqrtf(max(0, 1 - t * t))
        }
        func sag(_ turn: Float, _ y: Float) -> Float {
            sinf((y + 0.085 * turn * turn) * 74 + 1.4 * sinf(turn * 5))
        }
        let count = 24
        sheet(count, vs.count - 1, closed: false, skin, color, core: [0, 1.6, 0.01], us: [0, 0.012] + (1..<count).map { Float($0) / Float(count) } + [0.988, 1], vs: vs, shade: { u, v in
            
            if u < 0.01 || u > 0.99 { return 0.35 }
            guard soft else { return v < 0.4 && v > 0.2 ? 0.7 : 1 }
            let turn = abs(u - 0.5) * 2
            let y = 1.365 + v * 0.417, low = armyStep(1.70, 1.52, y)
            return (1 - low * (0.22 - 0.22 * sinf(turn * 15 + 0.7 * sinf(y * 22)))) * (1 - 0.35 * armyBell(y - 1.515, 0.045) * (0.5 - 0.5 * sag(turn, y)))
        }, wear: { u, v in u < 0.03 || u > 0.97 || v < 0.03 ? 0.7 : 0 }, bind: bind) { u, v in
            let y = 1.365 + v * 0.417
            let half = gap(y)
            let a = -Float.pi / 2 + half + u * (2 * .pi - 2 * half)
            let r = armyTrack(keys, y)
            let lip: Float = half > 0.02 && (u == 0 || u == 1) ? -0.020 : 0
            let turn = abs(u - 0.5) * 2, back = armyStep(1, 0.45, turn)
            let fold: Float
            if v < 0.3 { fold = (soft ? 0.016 : 0.010) * sinf(a * (soft ? 9 : 6) + 1) * (0.3 - v) / 0.3 }
            else if soft { fold = 0.007 * sag(turn, y) * armyBell(y - 1.515, 0.045) + 0.026 * back * armyBell(y - 1.525, 0.065) + 0.006 * sinf(turn * 15 + 0.7 * sinf(y * 22)) * armyStep(1.70, 1.52, y) + 0.004 * armyBell(turn, 0.05) * armyStep(1.60, 1.70, y) }
            else { fold = 0.002 * sinf(a * 9 + y * 60) }
            let p = armyOval(a, r.x + lip + fold, r.y + lip + fold, r.z + lip + fold)
            var q = ArmyVec(p.x, y, p.y + r.w)
            if peak {
                let point = armyStep(0.55, 0.0, turn), high = armyStep(1.58, 1.69, y) * armyStep(1.785, 1.715, y)
                q.z += 0.034 * point * high
                q.y -= 0.016 * point * high * armyStep(1.60, 1.74, y)
                q.x *= 1 - 0.10 * point * high
            }
            return q
        }
        guard !coarse else { return }
        if slit {
            let rise: Float = people == .goblins ? 0.012 : 0.004, tall: Float = people == .goblins ? 0.040 : 0.031
            for side in [Float(-1), 1] {
                mirror = side
                sheet(10, 3, skin, color * 0.9, core: [0, 1.64, 0.04], vs: [0, 0.62, 0.82, 1], shade: { _, v in v < 0.7 ? 0.10 : (v < 0.9 ? 1 : 0.6) }, wear: { _, v in v > 0.7 && v < 0.9 ? 0.5 : 0 }, bind: NearForge.rigid(2)) { u, v in
                    let a = u * 2 * Float.pi, z = 0.040 + 0.021 * v * cosf(a), y = 1.632 + rise + tall * v * sinf(a)
                    let r = armyTrack(keys, y), q = min(0.95, (z - r.w) / r.z)
                    return [(r.x + 0.004) * sqrtf(1 - q * q) + (v > 0.7 && v < 0.9 ? 0.007 : (v > 0.9 ? -0.004 : 0.0035)), y, z]
                }
            }
            mirror = 1
        }
        sheet(24, 1, skin, color * 0.4, inside: true, shade: { _, _ in 0.35 }, bind: bind) { u, v in
            let a = u * 2 * Float.pi, r = armyTrack(keys, 1.365 + v * 0.04)
            let fold = 0.010 * sinf(a * 6 + 1) * (0.3 - v * 0.1) / 0.3 - 0.008
            let p = armyOval(a, r.x + fold, r.y + fold, r.z + fold)
            return [p.x, 1.365 + v * 0.04, p.y + r.w]
        }
    }

    func helm(_ style: Int) {
        let bind = NearForge.rigid(2)
        let c = ArmyVec(0, 1.672, 0.010)
        let fluted = !attacker
        func shell(_ path: [SIMD2<Float>], wear: [Float], shade: [Float]? = nil, color: ArmyVec? = nil, skin: NearSkin = .steel, segments: Int = 20, tilt: Float = 0.022, warp: ((Float, Int, ArmyVec) -> ArmyVec)? = nil) {
            revolve(path, segments, skin, color ?? steel, at: c, wear: wear, shade: shade, bind: bind) { a, i, p in
                var q = ArmyVec(p.x * 0.103, p.y - tilt * sinf(a) * max(0, 1 - p.y / 0.12), p.z * (p.z > 0 ? 0.121 : 0.116))
                if fluted && p.y > 0.018 && p.y < 0.128 {
                    let k = 1 + 0.022 * cosf(a * 12) * sinf(min(1, (p.y - 0.018) / 0.06) * .pi * 0.5)
                    q.x *= k
                    q.z *= k
                } else if !fluted && p.y > 0.02 {
                    let k = 1 + 0.05 * armyBell(cosf(a), 0.10)
                    q.x *= k
                    q.z *= k
                    q.y += 0.008 * armyBell(cosf(a), 0.10)
                }
                return warp?(a, i, q) ?? q
            }
        }
        let dome: [SIMD2<Float>]
        switch style {
        case 1: dome = [[0.90, 0.02], [0.98, 0], [1, 0.004], [1, 0.03], [0.965, 0.058], [0.87, 0.085], [0.68, 0.107], [0.38, 0.121], [0, 0.126]]
        case 2: dome = [[0.90, 0.02], [0.98, 0], [1, 0.004], [1, 0.03], [0.94, 0.062], [0.78, 0.098], [0.52, 0.134], [0.24, 0.162], [0.07, 0.178], [0, 0.184]]
        case 3: dome = [[0.92, 0.02], [1.0, 0], [1.03, 0.004], [1.03, 0.03], [0.99, 0.06], [0.88, 0.088], [0.66, 0.112], [0.34, 0.126], [0, 0.130]]
        default: dome = [[0.92, 0.02], [1.0, 0], [1.02, 0.004], [1.02, 0.03], [0.98, 0.062], [0.87, 0.092], [0.64, 0.116], [0.32, 0.130], [0, 0.135]]
        }
        shell(dome, wear: dome.indices.map { $0 < 4 ? 0.8 : ($0 == dome.count - 1 ? 0.7 : 0.05) }, shade: dome.indices.map { $0 == 0 ? 0.3 : 1 })
        if !coarse {
            shell([[1.0, 0.002], [1.045, 0.004], [1.05, 0.011], [1.05, 0.023], [1.04, 0.029], [1.0, 0.031]], wear: [0, 1, 0.4, 0.4, 1, 0], color: style == 1 ? steel * 0.8 : brass, skin: style == 1 ? .steel : .brass)
            for k in 0..<8 {
                let a = (Float(k) + 0.5) / 8 * 2 * Float.pi
                let d = ArmyVec(cosf(a) * 0.1085, 0.0165 - 0.022 * sinf(a) * 0.86, sinf(a) * (sinf(a) > 0 ? 0.127 : 0.1225))
                rivet(c + d, [cosf(a), 0, sinf(a)], 0.0052, style == 1 ? brass : steel, bind)
            }
        }
        if style == 1 {
            shell([[0.98, 0.012], [1.2, -0.006], [1.45, -0.026], [1.6, -0.036], [1.625, -0.034], [1.62, -0.029], [1.46, -0.018], [1.2, 0.004], [1.0, 0.024]], wear: [0, 0, 0.2, 0.9, 1, 0.9, 0.2, 0, 0], shade: [0.35, 0.35, 0.4, 0.6, 1, 1, 1, 1, 0.8], segments: 26)
        }
        if style == 2 {
            plate(4, 5, .steel, steel, thick: 0.006, core: c, bind: bind) { u, v, h in
                let y = 1.700 - v * 0.092
                let wide: Float = 0.0125 + 0.006 * armyStep(0.6, 1, v) + 0.010 * armyStep(0.3, 0, v)
                return [(u * 2 - 1) * wide, y, -0.1135 - 0.006 * sinf(v * 2.2) - h - 0.004 * (1 - abs(u * 2 - 1))]
            }
            if !coarse {
                for side in [Float(-1), 1] {
                    mirror = side
                    tube([[0.010, 1.683, -0.117], [0.030, 1.692, -0.112], [0.055, 1.690, -0.098], [0.074, 1.681, -0.080]], [0.0062, 0.0066, 0.0058, 0.0035], 6, .brass, brass, wear: 0.6, bind: bind)
                }
                mirror = 1
            }
        }
        if style == 3 {
            let keys: [(Float, SIMD4<Float>)] = [(1.505, [0.078, 0.090, 0.10, 0.012]), (1.56, [0.092, 0.120, 0.112, 0.010]), (1.62, [0.102, 0.130, 0.120, 0.010]), (1.70, [0.107, 0.124, 0.126, 0.010])]
            plate(20, 6, closed: false, .steel, steel * 0.95, thick: 0.006, core: [0, 1.6, 0.01], bind: bind) { u, v, h in
                let a = -Float.pi / 2 + (u - 0.5) * 3.9, y = 1.508 + v * 0.140 - 0.018 * armyStep(0.55, 1, abs(u - 0.5) * 2) * v
                let r = armyTrack(keys, y)
                let keel = 0.016 * armyBell(u - 0.5, 0.05) * armyStep(0, 0.4, v)
                let rib: Float = self.attacker ? 0.003 * sinf(v * 38) * armyBell(abs(u - 0.5) - 0.13, 0.07) : 0.004 * cosf((u - 0.5) * 60) * armyBell(v - 0.4, 0.3)
                let p = armyOval(a, r.x + h + rib, r.y + h + keel + rib, r.z + h)
                return [p.x, y, p.y + r.w]
            }
            sheet(18, 1, closed: false, .plain, [0.004, 0.003, 0.003], core: [0, 1.65, 0.01], shade: { _, _ in 0.1 }, bind: bind) { u, v in
                let a = -Float.pi / 2 + (u - 0.5) * 3.6
                return [cosf(a) * 0.094, 1.625 + v * 0.06, sinf(a) * 0.108 + 0.01]
            }
            if !coarse {
                for side in [Float(-1), 1] {
                    mirror = side
                    revolve([[0.017, 0], [0.017, 0.006], [0.011, 0.011], [0, 0.012]], 9, .brass, brass, at: [0.108, 1.668, 0.018], turn: simd_quatf(from: [0, 1, 0], to: [1, 0, 0]), wear: [0.5, 0.9, 0.3, 0.3], bind: bind)
                    for k in 0..<6 {
                        let u: Float = 0.60 + Float(k % 3) * 0.045, a = -Float.pi / 2 + (u - 0.5) * 3.9, y: Float = 1.548 + Float(k / 3) * 0.022 + Float(k % 3) * 0.004
                        let r = armyTrack(keys, y), p = armyOval(a, r.x + 0.0085, r.y + 0.0085, r.z)
                        revolve([[0.0042, 0], [0, 0.0006]], 6, .plain, [0.003, 0.003, 0.003], at: [p.x, y, p.y + r.w], turn: simd_quatf(from: [0, 1, 0], to: simd_normalize([cosf(a), 0, sinf(a)])), shade: [0.1, 0.1], bind: bind)
                    }
                }
                mirror = 1
            }
        }
        if style == 4 {
            for side in [Float(-1), 1] {
                mirror = side
                plate(6, 6, .steel, steel * 0.95, thick: 0.006, core: [0, 1.6, 0], bind: bind) { u, v, h in
                    let y = 1.672 - v * 0.125
                    let front = -0.90 + 0.35 * armyBell(v - 0.35, 0.22) - 0.12 * v
                    let a = front + u * (0.95 - 0.35 * v)
                    let r: Float = 0.107 - 0.012 * v
                    return [cosf(a) * (r + h), y, sinf(a) * (r + 0.012 + h) + 0.01]
                }
                rivet([0.110, 1.655, -0.012], [1, 0, 0], 0.0065, brass, bind)
            }
            mirror = 1
            for k in 0..<3 {
                plate(12, 2, .steel, steel * (0.95 - Float(k) * 0.04), thick: 0.005, core: [0, 1.6, 0], bind: bind) { u, v, h in
                    let y = 1.655 - Float(k) * 0.032 - v * 0.042
                    let a = Float.pi / 2 + (u - 0.5) * 2.7, r = 0.110 + Float(k) * 0.007 + v * 0.010
                    return [cosf(a) * (r + h), y, sinf(a) * (r + 0.014 + h) + 0.008]
                }
            }
        }
    }

    func crest() {
        let bind = NearForge.rigid(2)
        sheet(8, 16, .hair, tone.bright * 1.4, vs: (0...16).map { Float($0) / 16 }, shade: { u, _ in 0.55 + 0.45 * max(0, sinf(u * 2 * .pi)) }, bind: bind) { u, v in
            let t = -0.75 + v * 2.55, a = u * 2 * Float.pi
            let grow = sinf(min(1, max(0, v)) * .pi) + 0.001
            let tall = (0.045 + 0.055 * grow + 0.006 * sinf(v * 60)) * powf(grow, 0.35)
            let r = 0.128 + (0.5 + 0.5 * sinf(a)) * tall
            return [cosf(a) * 0.015 * powf(grow, 0.3), 1.675 + cosf(t) * r * 1.03, 0.012 + sinf(t) * r]
        }
    }

    func tabard() {
        for back in [Float(-1), 1] {
            sheet(8, 14, closed: false, .tabard, back < 0 ? tone.bright * 0.95 : tone.primary, core: [0, 1.1, 0], wear: { u, v in u < 0.05 || u > 0.95 || v > 0.95 ? 1 : 0.1 }, uv: { u, v in [(u - 0.5) * 0.25, back < 0 ? 0.18 - v * 0.80 : 3 - v * 0.80] }, bind: { p in p.y > 1.0 ? NearForge.trunkBind(p) : NearForge.skirtBind(p) }) { u, v in
                let y = 1.43 - v * 0.80, x = u - 0.5
                let half: Float = 0.62 + 0.14 * armyStep(0.4, 0, v)
                let a = back * Float.pi / 2 - back * x * 2 * half
                if y > 1.0 {
                    return NearForge.trunk(a, y, 0.024 + 0.004 * sinf(x * 22 + v * 9) + 0.022 * armyBell(y - 1.0, 0.03))
                }
                let edge = NearForge.trunk(a, 1.0, 0.044), t = (1.0 - y) / 0.37
                return [edge.x * (1 + 0.12 * t), y, edge.z + back * (0.062 * t + 0.014 * t * sinf(x * 25 + 1.3))]
            }
        }
    }

    func cape(_ seed: Float) {
        let bind: Bind = { p in (1, 17, armyStep(1.36, 0.42, p.y)) }
        func gather(_ u: Float, _ v: Float) -> Float {
            let pull = abs(u - 0.5) * 2, spread = u + 0.035 * sinf(v * 3.1 + seed) * v
            let a = sinf(spread * 41 + seed), b = sinf(spread * 23 + seed * 2 + 0.7), c = sinf(spread * 71 + seed * 3)
            let sharp = a * abs(a) * 0.55 + b * 0.5 + 0.18 * c * armyStep(0.7, 0.2, v)
            return sharp * armyStep(0.0, 0.10, v) - 0.45 * armyBell(v - 0.16 - 0.10 * (1 - pull * pull), 0.045) * armyStep(1, 0.4, pull)
        }
        func at(_ u: Float, _ v: Float, _ h: Float) -> ArmyVec {
            let y = 1.452 - v * 1.03, a = Float.pi / 2 + (u - 0.5) * (3.7 - 1.35 * armyStep(0, 0.35, v))
            let r = armyTrack([(0, [0.115, 0.10, 0.105, 0.012]), (0.07, [0.212, 0.150, 0.150, 0.012]), (0.2, [0.262, 0.175, 0.182, 0.014]), (1, [0.330, 0.24, 0.295, 0.03])], v)
            let fold = gather(u, v) * (0.010 + 0.034 * armyStep(0.03, 0.75, v)) + h
            let p = armyOval(a, r.x + fold, r.y + fold, r.z + fold)
            return [p.x, y + 0.02 * sinf(u * 13 + seed) * v, p.y + r.w]
        }
        sheet(44, 13, closed: false, .cloth, tone.primary * 1.15, core: [0, 1, 0], shade: { u, v in 0.66 + 0.34 * min(1, max(-1, gather(u, v))) }, wear: { u, v in v > 0.95 || u < 0.03 || u > 0.97 ? 1 : 0 }, bind: bind) { u, v in at(u, v, 0) }
        guard !coarse else { return }
        sheet(44, 9, closed: false, .cloth, tone.deep * 0.8, core: [0, 1, 0], inside: true, shade: { _, _ in 0.45 }, bind: bind) { u, v in at(u, 0.1 + v * 0.9, -0.007) }
        for side in [Float(-1), 1] {
            mirror = side
            revolve([[0.024, 0], [0.024, 0.006], [0.014, 0.012], [0, 0.013]], 10, .brass, brass, at: [0.092, 1.405, -0.112], turn: simd_quatf(from: [0, 1, 0], to: simd_normalize([0.25, 0.25, -1])), wear: [0.4, 1, 0.3, 0.5], bind: NearForge.rigid(1))
        }
        mirror = 1
        tube((0...6).map { i in
            let t = Float(i) / 6 * 2 - 1
            return [t * 0.09, 1.395 - 0.028 * (1 - t * t), -0.128 - 0.012 * (1 - t * t)]
        }, [Float](repeating: 0.0048, count: 7), 5, .brass, brass, caps: false, bind: NearForge.rigid(1))
    }

    func shield(_ style: Int, _ half: SIMD2<Float>) {
        let bind = NearForge.rigid(16)
        let drop: Float = half.y > 0.5 ? -0.21 : (style == 1 ? -0.05 : 0)
        func outline(_ a: Float) -> SIMD2<Float> {
            let c = cosf(a), s = sinf(a)
            switch style {
            case 0: return [c, s]
            case 1:
                if s >= 0 { return [copysignf(powf(abs(c), 0.62), c), 0.78 * powf(s, 0.75)] }
                return [copysignf(powf(abs(c), 1.12), c), -powf(-s, 0.94)]
            default: return [copysignf(powf(abs(c), 0.42), c) * (s < 0 ? 1 - 0.10 * s * s : 1), copysignf(powf(abs(s), 0.42), s)]
            }
        }
        func at(_ a: Float, _ r: Float, _ h: Float) -> ArmyVec {
            let o = outline(a)
            let chip = 1 - 0.022 * r * r * (armyBell(sinf(a * 0.5 + 0.9), 0.05) + armyBell(sinf(a * 0.5 + 2.2), 0.05) * 0.8)
            let p = o * r * chip
            let bulge = style == 0 ? 0.075 * (1 - r * r) : 0.115 * (1 - p.x * p.x)
            return [p.x * half.x, p.y * half.y + drop, -0.052 - bulge + (style == 0 ? 0 : 0.075) - h]
        }
        let segments = 30
        let middle = ArmyVec(0, drop, 0.35)
        sheet(segments, 6, .shield, tone.primary, core: middle, vs: [0, 0.22, 0.42, 0.62, 0.82, 0.985], shade: { _, v in 1 - 0.3 * armyStep(0.9, 1, v) - 0.35 * armyBell(v - 0.2, 0.1) }, uv: { u, v in outline(u * 2 * .pi) * v }, bind: bind) { u, v in at(u * 2 * .pi, v, 0) }
        sheet(segments, 3, .wood, tone.wood * 0.55, core: middle, inside: true, shade: { _, _ in 0.65 }, bind: bind) { u, v in at(u * 2 * .pi, v * 0.985, -0.013) }
        let rimSkin: NearSkin = attacker ? .steel : .brass
        let ring = coarse ? 4 : 7
        sheet(segments, ring, rimSkin, attacker ? steel * 0.75 : brass * 0.9, core: middle, us: (0...segments).map { Float($0) / Float(segments) }, vs: (0...ring).map { Float($0) / Float(ring) }, wear: { _, v in armyBell(v - 0.4, 0.25) * 0.9 }, bind: bind) { u, v in
            let t = v * 2 * Float.pi, a = u * 2 * Float.pi
            let p = at(a, 0.985, 0), o = simd_normalize(ArmyVec(p.x / half.x, (p.y - drop) / half.y, 0))
            return p + o * (cosf(t) * 0.0145) + ArmyVec(0, 0, 0.006 + sinf(t) * 0.0145)
        }
        guard !coarse else { return }
        let rivets = 14
        for k in 0..<rivets {
            let a = (Float(k) + 0.5) / Float(rivets) * 2 * Float.pi
            rivet(at(a, 0.90, 0), [0, 0, -1], 0.0085, attacker ? iron * 1.2 : brass, bind)
        }
        let hub = at(0, 0, 0) + [0, 0, 0.012]
        let forward = simd_quatf(from: [0, 1, 0], to: [0, 0, -1])
        if attacker {
            revolve([[0.098, 0], [0.098, 0.006], [0.078, 0.010], [0.070, 0.014], [0.062, 0.036], [0.040, 0.056], [0.016, 0.068], [0.009, 0.092], [0, 0.104]], 18, .steel, steel * 0.9, at: hub, turn: forward, wear: [0.6, 1, 0.2, 0.1, 0.1, 0.2, 0.6, 1, 1], bind: bind) { a, i, p in
                let k: Float = i > 2 && i < 7 ? 1 + 0.07 * sinf(a * 5 + Float(i) * 0.8) : 1
                return [p.x * k, p.y, p.z * k]
            }
        } else {
            revolve([[0.100, 0], [0.100, 0.006], [0.080, 0.010], [0.072, 0.016], [0.066, 0.034], [0.046, 0.054], [0.02, 0.064], [0, 0.066]], 24, .steel, steel, at: hub, turn: forward, wear: [0.6, 1, 0.2, 0.1, 0.1, 0.2, 0.4, 0.5], bind: bind) { a, i, p in
                let k: Float = i > 2 && i < 7 ? 1 + 0.06 * cosf(a * 8) : 1
                return [p.x * k, p.y, p.z * k]
            }
        }
        for k in 0..<4 {
            let a = (Float(k) + 0.5) * Float.pi / 2
            rivet(hub + [cosf(a) * 0.089, sinf(a) * 0.089, -0.008], [0, 0, -1], 0.007, brass, bind)
        }
        tube([[0, -0.085, 0.006], [0, -0.05, 0], [0, 0.05, 0], [0, 0.085, 0.006]], [0.011, 0.014, 0.014, 0.011], 7, .wood, tone.wood * 0.7, bind: bind)
        for y in [Float(0.16), -0.16] where abs(y + 0) < half.y {
            board([0, y * 0.6, 0.006], [half.x * 1.1, 0.045, 0.012], .leather, tone.leather * 0.6, bind: bind)
        }
    }

    func shaft(_ low: Float, _ high: Float, _ r0: Float, _ r1: Float, _ bone: Int, tint: ArmyVec? = nil) {
        let steps = 6
        tube((0...steps).map { i in
            let t = Float(i) / Float(steps)
            return [0.0022 * sinf(t * 9), low + (high - low) * t, 0.0022 * cosf(t * 7)]
        }, (0...steps).map { r0 + (r1 - r0) * Float($0) / Float(steps) }, 9, .wood, tint ?? tone.wood * 1.1, wear: 0.2, bind: NearForge.rigid(bone))
    }

    func wrap(_ low: Float, _ high: Float, _ r: Float, _ bone: Int, _ color: ArmyVec) {
        guard !coarse else { return }
        let turns = max(3, Int((high - low) / 0.016))
        var path: [SIMD2<Float>] = [[r - 0.002, low]]
        for k in 0..<turns {
            let y = low + (high - low) * Float(k) / Float(turns), h = (high - low) / Float(turns)
            path += [[r + 0.0042, y + h * 0.35], [r + 0.0012, y + h * 0.98]]
        }
        path.append([r - 0.002, high])
        revolve(path, 9, .leather, color, wear: path.indices.map { $0 % 2 == 1 ? 0.5 : 0 }, shade: path.indices.map { $0 % 2 == 1 ? 1 : 0.55 }, bind: NearForge.rigid(bone))
    }

    func leaf(_ base: Float, _ length: Float, _ width: Float, _ thick: Float, _ bone: Int) {
        prism(4, 8, .steel, steel * 1.15, core: [0, base + length * 0.5, 0], wear: { k, v in k % 2 == 0 ? 1 : 0.1 + 0.3 * armyStep(0.8, 1, v) }, bind: NearForge.rigid(bone)) { k, v in
            let shape = v < 0.28 ? 0.32 + 0.68 * armyStep(0, 0.28, v) : 1 - powf((v - 0.28) / 0.72, 1.7)
            let y = base + v * length
            return k % 2 == 0 ? [0, y, (k == 0 ? -1 : 1) * width * shape] : [(k == 1 ? 1 : -1) * thick * (1 - 0.7 * v) * min(1, shape * 2 + 0.1), y, 0]
        }
    }

    func spear() {
        shaft(-0.98, 1.27, 0.0165, 0.0145, 15)
        wrap(-0.10, 0.10, 0.0165, 15, tone.leather * 0.8)
        revolve([[0, -1.06], [0.006, -1.03], [0.019, -0.97], [0.0195, -0.92], [0.016, -0.918]], 8, .steel, iron, wear: [1, 1, 0.3, 0.6, 0], bind: NearForge.rigid(15))
        revolve([[0.014, 1.13], [0.0205, 1.132], [0.0205, 1.15], [0.018, 1.155], [0.017, 1.24], [0.0145, 1.29], [0.010, 1.33], [0, 1.34]], 9, .steel, steel, wear: [0, 0.8, 0.8, 0.2, 0.1, 0.1, 0.1, 0], bind: NearForge.rigid(15))
        leaf(1.285, 0.29, attacker ? 0.034 : 0.041, 0.0085, 15)
        guard !coarse else { return }
        if attacker {
            for side in [Float(-1), 1] {
                tube([[0, 1.20, side * 0.012], [0, 1.215, side * 0.045], [0, 1.25, side * 0.062]], [0.008, 0.007, 0.002], 5, .steel, steel, flat: 0.6, wear: 0.6, bind: NearForge.rigid(15))
            }
        } else {
            sheet(8, 3, .cloth, tone.bright, bind: NearForge.rigid(15)) { u, v in
                let a = u * 2 * Float.pi, r = 0.018 + 0.013 * v + 0.007 * v * sinf(a * 4)
                return [cosf(a) * r, 1.13 - v * 0.085, sinf(a) * r]
            }
        }
    }

    func sword() {
        let bind = NearForge.rigid(15)
        let length: Float = 0.78, base: Float = 0.078
        let ring: [SIMD2<Float>] = [[-1, 0], [-0.55, 1], [-0.22, 0.95], [0.22, 0.95], [0.55, 1], [1, 0], [0.55, -1], [0.22, -0.95], [-0.22, -0.95], [-0.55, -1]]
        prism(10, 9, .steel, steel * 1.25, core: [0, base + length / 2, 0], wear: { k, _ in k == 0 || k == 5 ? 1 : 0.05 }, shade: { k, v in [2, 3, 7, 8].contains(k) && v < 0.75 ? 0.6 : 1 }, bind: bind) { k, v in
            let taper = v < 0.86 ? 1 - 0.26 * v : (1 - 0.26 * 0.86) * sqrtf(max(0, 1 - powf((v - 0.86) / 0.14, 2)))
            let notch: Float = (k == 0 && v > 0.42 && v < 0.5) ? 0.86 : 1
            let groove = [2, 3, 7, 8].contains(k) ? 1 - 0.72 * armyStep(0.78, 0.68, v) : 1
            return [ring[k].y * 0.0062 * (1 - 0.45 * v) * groove * (v >= 1 ? 0 : 1), base + v * length, ring[k].x * 0.0275 * taper * notch]
        }
        shaft(-0.075, 0.072, 0.0125, 0.0145, 15, tint: tone.leather * 0.5)
        wrap(-0.07, 0.066, 0.0135, 15, tone.leather * 0.7)
        let curve: Float = attacker ? 0.020 : -0.016
        tube((0...6).map { i in
            let t = Float(i) / 3 - 1
            return [0, 0.078 + curve * t * t, t * 0.098]
        }, [0.0095, 0.0072, 0.0085, 0.0112, 0.0085, 0.0072, 0.0095], 7, .brass, brass, wear: 0.6, bind: bind)
        if attacker {
            revolve([[0, -0.116], [0.018, -0.108], [0.026, -0.094], [0.021, -0.08], [0.011, -0.073]], 6, .brass, brass, wear: [1, 0.8, 0.9, 0.3, 0], bind: bind)
        } else {
            revolve([[0, -0.118], [0.022, -0.112], [0.030, -0.096], [0.022, -0.081], [0.011, -0.073]], 14, .brass, brass, wear: [0.6, 0.5, 0.9, 0.4, 0], bind: bind) { a, i, p in
                let k: Float = i == 2 ? 1 + 0.07 * cosf(a * 7) : 1
                return [p.x * 0.75 * k, p.y, p.z * k]
            }
        }
    }

    func axe(_ great: Bool) {
        let bind = NearForge.rigid(15)
        let top: Float = great ? 1.12 : 0.62, low: Float = great ? -0.95 : -0.30
        shaft(low, top, great ? 0.0185 : 0.0165, great ? 0.0175 : 0.0155, 15)
        wrap(-0.11, 0.11, great ? 0.0185 : 0.0165, 15, tone.leather * 0.75)
        if great { wrap(0.36, 0.52, 0.0182, 15, tone.leather * 0.6) }
        revolve([[0, low - 0.018], [0.02, low - 0.012], [0.0235, low + 0.01], [0.0215, low + 0.05], [0.016, low + 0.052]], 8, .steel, iron, wear: [0.8, 0.8, 0.6, 0.6, 0], bind: bind)
        let head = top - 0.085, size: Float = great ? 0.94 : 0.84
        revolve([[0.016, head - 0.055], [0.0265, head - 0.052], [0.029, head], [0.0265, head + 0.052], [0.016, head + 0.055]], 9, .steel, steel * 0.9, wear: [0, 0.7, 0.1, 0.7, 0], bind: bind)
        let ember = attacker
        func corner(_ k: Int, _ v: Float) -> ArmyVec {
            let z = -0.014 - v * 0.175 * size
            let up: Float = ember ? 0.030 + 0.075 * powf(v, 2.4) : 0.032 + 0.125 * powf(v, 1.9)
            let down: Float = ember ? 0.030 + 0.165 * powf(v, 1.7) : 0.032 + 0.115 * powf(v, 1.9)
            let bow = 0.028 * (1 - powf(0, 2)) * armyStep(0.55, 1, v)
            let thick = 0.0155 * (1 - powf(v, 1.25)) + 0.0006
            let y = head + (k == 0 || k == 3 ? up : -down) * size
            return [(k < 2 ? 1 : -1) * thick, y, z + bow * 0.6]
        }
        for side in [0, 1] {
            sheet(6, 8, closed: false, .steel, steel * 1.1, core: [side == 0 ? -1 : 1, head, -0.1], vs: [0, 0.2, 0.4, 0.58, 0.74, 0.85, 0.93, 1], wear: { _, v in armyStep(0.8, 0.9, v) }, bind: bind) { u, v in
                let a = corner(side == 0 ? 0 : 3, v), b = corner(side == 0 ? 1 : 2, v)
                var p = simd_mix(a, b, ArmyVec(repeating: u))
                p.z -= 0.030 * size * armyStep(0.4, 1, v) * (1 - powf(u * 2 - 1, 2))
                return p
            }
        }
        for edge in [(0, 3), (1, 2)] {
            sheet(1, 7, closed: false, .steel, steel, core: [0, head, -0.05], wear: { _, _ in 0.7 }, bind: bind) { u, v in simd_mix(corner(edge.0, v), corner(edge.1, v), ArmyVec(repeating: u)) }
        }
        if great {
            prism(4, 4, .steel, steel, core: [0, head, 0.08], wear: { _, v in v }, bind: bind) { k, v in
                let r = 0.021 * (1 - v) + 0.0008, a = Float(k) * .pi / 2
                return [cosf(a) * r * 0.7, head + sinf(a) * r - 0.035 * v * v, 0.018 + v * 0.075]
            }
            leaf(top - 0.02, 0.22, 0.021, 0.009, 15)
        } else {
            board([0, head, 0.032], [0.026, 0.05, 0.034], .steel, steel * 0.85, bind: bind)
        }
        if !coarse && !attacker {
            for side in [Float(-1), 1] {
                tube([[side * 0.012, head + 0.015, -0.045], [side * 0.0125, head, -0.062], [side * 0.012, head - 0.015, -0.045]], [0.003, 0.003, 0.003], 4, .brass, brass, bind: bind)
            }
        }
    }

    func bow() {
        let bow = NearForge.rigid(16)
        func limb(_ t: Float) -> ArmyVec {
            let s = abs(t)
            return [0, t * 0.62, 0.012 + 0.20 * powf(s, 1.75) - 0.115 * powf(armyStep(0.78, 1.08, s), 1.3)]
        }
        let steps = 18
        tube((0...steps).map { limb(Float($0) / Float(steps) * 2 - 1) }, (0...steps).map { i in
            let s = abs(Float(i) / Float(steps) * 2 - 1)
            return s < 0.14 ? 0.0165 : 0.0185 - 0.0115 * s
        }, 8, .wood, tone.wood * 1.05, flat: 0.72, wear: 0.4, bind: bow)
        wrap(-0.075, 0.075, 0.018, 16, tone.leather * 0.7)
        let end = limb(0.9)
        if !coarse {
            for side in [Float(-1), 1] {
                tube((0...3).map { limb(side * (0.86 + Float($0) * 0.025)) }, [0.011, 0.012, 0.012, 0.011], 6, .leather, tone.cream * 0.5, bind: bow)
                tube((0...2).map { limb(side * (0.36 + Float($0) * 0.02)) }, [0.0165, 0.0175, 0.0165], 6, .leather, tone.bright, bind: bow)
            }
        }
        for side in [Float(-1), 1] {
            let tip = ArmyVec(0, side * end.y, end.z + 0.006), nock = ArmyVec.zero
            sheet(3, 1, .plain, tone.cream * 0.55, us: [0, 0.33, 0.67, 1], vs: [0, 1], uv: { _, v in [0, v] }, bind: { p in abs(p.y) > 0.1 ? (16, 16, 0) : (19, 19, 0) }) { u, v in
                let a = u * 2 * Float.pi, r: Float = 0.0021
                return (v < 0.5 ? tip : nock) + [cosf(a) * r, 0, sinf(a) * r]
            }
        }
        let arrow = NearForge.rigid(18)
        tube([[0, 0, 0.008], [0, 0, -0.36], [0, 0, -0.72]], [0.0044, 0.0046, 0.0042], 6, .wood, tone.wood * 1.5, bind: arrow)
        prism(4, 3, .steel, steel, core: [0, 0, -0.75], wear: { k, _ in k % 2 == 0 ? 1 : 0.2 }, bind: arrow) { k, v in
            let w = (v < 0.3 ? 0.4 + 2 * v : (1 - v) / 0.7) * (k % 2 == 0 ? 0.0135 : 0.0042), a = Float(k) * .pi / 2
            return [sinf(a) * w, cosf(a) * w, -0.71 - v * 0.075]
        }
        guard !coarse else { return }
        for k in 0..<3 {
            let a = Float(k) * 2 * .pi / 3 + .pi / 2
            for face in [false, true] {
                sheet(3, 1, closed: false, .cloth, k == 0 ? tone.bright * 1.6 : tone.cream * 0.75, core: [cosf(a + 1.57), sinf(a + 1.57), -0.07], inside: face, us: [0, 0.2, 0.8, 1], vs: [0, 1], bind: arrow) { u, v in
                    let r: Float = 0.004 + v * (u < 0.1 ? 0.006 : (u > 0.9 ? 0.001 : 0.0165))
                    return [cosf(a) * r, sinf(a) * r, -0.035 - u * 0.105]
                }
            }
        }
    }

    func quiver() {
        let bind = NearForge.rigid(1)
        let low = ArmyVec(-0.075, 1.02, 0.185), high = ArmyVec(0.135, 1.45, 0.205)
        let d = simd_normalize(high - low), turn = simd_quatf(from: [0, 1, 0], to: d), length = simd_distance(high, low)
        revolve([[0, 0], [0.036, 0.001], [0.041, 0.02], [0.050, length * 0.55], [0.054, length * 0.94], [0.058, length * 0.95], [0.058, length], [0.050, length], [0.048, length - 0.06], [0, length - 0.06]], 12, .leather, tone.leather * 1.05, at: low, turn: turn, wear: [0.2, 0.7, 0.3, 0.05, 0.1, 0.9, 1, 0.8, 0, 0], shade: [1, 1, 1, 1, 0.8, 1, 1, 0.8, 0.2, 0.1], bind: bind)
        guard !coarse else { return }
        for t in [Float(0.18), 0.6] {
            revolve([[0.046, length * t], [0.0545, length * t + 0.002], [0.0555, length * t + 0.024], [0.048, length * t + 0.026]], 12, .brass, brass * 0.8, at: low, turn: turn, wear: [0, 1, 1, 0], bind: bind)
        }
        for k in 0..<7 {
            let a = Float(k) * 2.4, r = 0.012 + 0.0045 * Float(k), root = low + turn.act([cosf(a) * r, length - 0.08, sinf(a) * r])
            let out = simd_normalize(d + ArmyVec(cosf(a), 0, sinf(a)) * 0.05), tall: Float = 0.17 + 0.012 * Float(k % 3)
            tube([root, root + out * tall], [0.004, 0.004], 4, .wood, tone.wood * 1.4, bind: bind)
            for v in 0..<2 {
                let spin = Float(v) * 1.57 + a, side = simd_normalize(simd_cross(out, ArmyVec(cosf(spin), 0.1, sinf(spin))))
                for face in [false, true] {
                    sheet(1, 2, closed: false, .cloth, k % 3 == 0 ? tone.bright * 1.6 : tone.cream * 0.75, core: root + simd_cross(side, out), inside: face, us: [0, 1], bind: bind) { u, v in
                        root + out * (tall - 0.012 - 0.075 * (1 - v)) + side * ((u * 2 - 1) * 0.015 * (v < 0.1 ? 0.4 : 1))
                    }
                }
            }
        }
    }

    func standard() {
        let bind = NearForge.rigid(15)
        shaft(-1.02, 2.71, 0.0215, 0.018, 15)
        wrap(-0.12, 0.12, 0.021, 15, tone.leather * 0.8)
        for y in [Float(0.36), 1.27, 2.58] {
            revolve([[0.018, y], [0.030, y + 0.004], [0.033, y + 0.028], [0.030, y + 0.052], [0.018, y + 0.056]], 10, .brass, brass, wear: [0, 0.7, 0.3, 0.7, 0], bind: bind)
        }
        revolve([[0.018, 2.68], [0.045, 2.70], [0.062, 2.735], [0.045, 2.77], [0.016, 2.79]], 12, .brass, brass, wear: [0, 0.4, 0.6, 0.4, 0], bind: bind) { a, _, p in
            let k = 1 + 0.06 * cosf(a * (self.attacker ? 3 : 8))
            return [p.x * k, p.y, p.z * k]
        }
        prism(4, 7, .brass, brass, core: [0, 2.95, 0], wear: { k, _ in k % 2 == 0 ? 1 : 0.2 }, bind: bind) { k, v in
            let w = (v < 0.35 ? 0.3 + 2 * v : (1 - v) / 0.65) * (k % 2 == 0 ? 0.062 : 0.012), a = Float(k) * .pi / 2
            return [cosf(a) * w, 2.78 + v * 0.34, sinf(a) * w]
        }
        for side in [Float(-1), 1] {
            prism(4, 5, .brass, brass, core: [side * 0.12, 2.80, 0], wear: { _, _ in 0.6 }, bind: bind) { k, v in
                let r = 0.017 * (1 - v) + 0.001, a = Float(k) * .pi / 2
                return [side * (0.045 + v * 0.17), 2.735 + 0.13 * v * v + cosf(a) * r, sinf(a) * r]
            }
        }
        tube([[-0.02, 2.60, 0], [0.75, 2.585, 0], [1.60, 2.53, 0]], [0.011, 0.010, 0.007], 7, .wood, tone.wood * 0.9, bind: bind)
        let flow: Bind = { p in (15, 17, max(0, min(1, (p.x - 0.02) / 1.65)) * armyStep(2.60, 2.35, p.y)) }
        func surface(_ u: Float, _ v: Float, _ h: Float) -> ArmyVec {
            let length = 1.65 - 0.42 * (1 - abs(v))
            let torn = armyStep(0.9, 1, u) * (0.05 * abs(sinf(v * 23.7)) + 0.07 * armyBell(v - 0.31, 0.06) + 0.045 * abs(sinf(v * 51.3 + 1)))
            let slack = 0.03 * armyStep(0.1, 0.7, u) * sinf(u * 5.3 + v * 3.1) + 0.012 * sinf(u * 14 + v * 2) * u + 0.02 * u * sinf(v * 6.7 + u * 9)
            return [0.02 + u * length - torn, 1.99 + v * (0.585 - 0.05 * u) - 0.03 * u * u - 0.05 * u * u * armyBell(v - 0.9, 0.4), slack + h]
        }
        for side in [Float(-1), 1] {
            sheet(34, 26, closed: false, .banner, tone.primary, core: [0.8, 2, -side], shade: { u, v in 0.85 + 0.15 * sinf(u * 14 + v * 4) }, wear: { u, v in u > 0.96 || v < 0.04 || v > 0.96 ? 1 : 0.1 }, uv: { u, v in [u, v * 2 - 1] }, bind: flow) { u, v in surface(u, v * 2 - 1, side * 0.0025) }
        }
    }

    func ram() {
        soldier = 80
        frame = simd_float4x4(diagonal: [0.86, 0.8, 0.86, 1])
        let fixed = NearForge.rigid(20), beam = NearForge.rigid(21)
        let wood = tone.wood * 0.8
        let forward = simd_quatf(from: [0, 1, 0], to: [0, 0, -1])
        revolve([[0, -2.1], [0.215, -2.1], [0.235, -2.06], [0.26, 0], [0.27, 1.55]], 18, .wood, wood * 0.8, at: [0, 1.05, 0], turn: forward, wear: [0.3, 0.9, 0.6, 0.1, 0.1], bind: beam) { a, i, p in
            let k = 1 + 0.03 * sinf(a * 3 + Float(i)) + 0.02 * sinf(a * 7)
            return [p.x * k, p.y, p.z * k]
        }
        revolve([[0.26, 1.42], [0.315, 1.43], [0.325, 1.50], [0.325, 1.66], [0.36, 1.70], [0.36, 1.78], [0.325, 1.82], [0.31, 1.95], [0.235, 2.2], [0.12, 2.40], [0.05, 2.47], [0, 2.48]], 20, .steel, iron, at: [0, 1.05, 0], turn: forward, wear: [0, 0.8, 0.2, 0.2, 0.8, 0.8, 0.2, 0.1, 0.3, 0.8, 1, 1], bind: beam) { a, i, p in
            let k: Float = i > 6 && i < 10 ? 1 + 0.08 * cosf(a * 6) : 1
            return [p.x * k, p.y, p.z * k]
        }
        for z in [Float(-1.7), -0.75, 0.75] {
            revolve([[0.25, z - 0.05], [0.285, z - 0.045], [0.285, z + 0.045], [0.25, z + 0.05]], 18, .steel, iron, at: [0, 1.05, 0], turn: forward, wear: [0, 0.8, 0.8, 0], bind: beam)
        }
        for side in [Float(-1), 1] {
            board([side * 0.52, 0.48, 0], [0.13, 0.16, 3.4], .wood, wood * 0.9, bind: fixed)
            tube([[side * 0.62, 1.0, -2.35], [side * 0.62, 1.0, 0], [side * 0.62, 1.0, 2.35]], [0.034, 0.038, 0.034], 10, .wood, wood * 1.1, wear: 0.7, bind: fixed)
            for z in [Float(-1.45), 0, 1.45] {
                board([side * 0.51, 1.16, z], [0.12, 1.42, 0.12], .wood, wood * 0.85, bind: fixed)
                tube([[side * 0.5, 1.85, z], [0, 2.42, z]], [0.055, 0.055], 9, .wood, wood * 0.8, bind: fixed)
                tube((0...8).map { i in
                    let t = Float(i) / 8
                    return [side * (0.5 - 0.27 * t), 1.8 - 0.62 * t, z + 0.012 * sinf(t * 40)]
                }, (0...8).map { $0 % 2 == 0 ? 0.013 : 0.024 }, 6, .steel, iron, bind: fixed)
            }
            for z in [Float(-1.1), 1.1] {
                let axle = simd_quatf(from: [0, 1, 0], to: [side, 0, 0]), at = ArmyVec(side * 0.68, 0.38, z)
                revolve([[0.29, -0.045], [0.36, -0.05], [0.36, 0.05], [0.29, 0.045], [0.29, -0.045]], 26, .wood, wood * 0.8, at: at, turn: axle, bind: fixed)
                revolve([[0.355, -0.054], [0.382, -0.052], [0.382, 0.052], [0.355, 0.054]], 26, .steel, iron, at: at, turn: axle, wear: [0.4, 0.8, 0.8, 0.4], bind: fixed)
                revolve([[0, -0.08], [0.085, -0.07], [0.09, 0.05], [0.05, 0.09], [0, 0.10]], 14, .steel, iron * 1.2, at: at, turn: axle, wear: [0, 0.6, 0.6, 0.6, 0.6], bind: fixed)
                for i in 0..<4 {
                    let a = Float(i) * .pi / 4, d = ArmyVec(0, cosf(a), sinf(a)) * 0.31
                    tube([at - d, at + d], [0.03, 0.03], 8, .wood, wood, bind: fixed)
                }
            }
            for row in 0..<4 {
                for plank in 0..<9 {
                    let t = (Float(row) + 0.5) / 4, k = sinf(Float(plank * 5 + row * 3)), hide = (row + plank) % 3 != 0
                    board([side * (0.66 - t * 0.64), 1.77 + t * 0.7 + 0.006 * k, (Float(plank) - 4) * 0.4], [0.30, 0.03, 0.40 + 0.012 * k], hide ? .leather : .wood, (hide ? tone.leather : wood) * (0.9 + 0.2 * k), turn: simd_quatf(angle: -side * (0.84 + 0.02 * k), axis: [0, 0, 1]), bind: fixed)
                }
            }
        }
        for z in [Float(-1.1), 1.1] { tube([[-0.68, 0.38, z], [0.68, 0.38, z]], [0.045, 0.045], 9, .steel, iron, bind: fixed) }
        tube([[0, 2.47, -1.85], [0, 2.49, 0], [0, 2.47, 1.85]], [0.055, 0.055, 0.055], 9, .wood, wood * 0.7, wear: 0.5, bind: fixed)
        frame = nil
        soldier = 0
    }
}

private final class NearStock {
    let forge: NearForge
    let kind: Int
    private var parts: [String: NearPart] = [:]

    init(attacker: Bool, kind: Int, people: ArmyPeople, level: Int) {
        forge = NearForge(attacker: attacker, people: people, level: level)
        self.kind = kind
    }

    private func get(_ name: String, _ make: (NearForge) -> Void) -> NearPart {
        if let found = parts[name] { return found }
        forge.part = NearPart()
        forge.share = ["face", "scalp", "ears"].contains { name.hasPrefix($0) } ? 0.86 : ["hood", "coif", "padded", "mane", "under"].contains { name.hasPrefix($0) } ? 0.72 : (["legs", "strap", "belt", "skirt"].contains { name.hasPrefix($0) } ? 0.46 : 0.56)
        make(forge)
        forge.part.slim = ["belt", "strap", "tabard", "fists", "tusks", "ears"].contains { name.hasPrefix($0) }
        parts[name] = forge.part
        return forge.part
    }

    func pick(_ slot: ArmySlot, _ index: Int) -> [NearPart] {
        let look = slot.look, archer = kind == 1, people = forge.people
        let heavy = kind == 2 && people != .goblins && people != .clans && people != .elves
        let savage = people == .orcs || people == .goblins || people == .clans
        let lot = Int(slot.seed * 977) & 1023
        let armor = !archer && (heavy || (look.plate && !savage))
        let trunk: Int
        switch people {
        case .goblins: trunk = lot % 3 == 0 ? 1 : 2
        case .clans: trunk = lot % 3 == 0 ? 0 : (lot % 3 == 1 ? 1 : 2)
        case .orcs: trunk = lot % 4 == 0 ? 0 : (archer ? 2 : 3)
        case .elves: trunk = archer ? 2 : (lot % 2 == 0 ? 0 : 2)
        case .dwarves: trunk = lot % 3 == 0 && !archer ? 3 : (archer ? 1 : 0)
        case .men: trunk = armor ? 3 : (archer ? (index % 3 == 0 ? 1 : 2) : (index % 4 == 1 ? 1 : 0))
        }
        var list: [NearPart] = []
        let legs = heavy && people != .orcs || (!savage && people != .elves && !archer && look.plate) ? 2 : (index % 2 == 0 ? 1 : 0)
        list.append(get("legs\(legs)") { $0.legs(legs) })
        list.append(get("trunk\(trunk)") { $0.trunkLayer(trunk) })
        let long: Float = people == .elves ? -0.08 : (people == .goblins ? 0.1 : 0)
        let hem = 0.50 + 0.07 * floorf((look.hem + long - 0.5) / 0.07 + 0.5)
        list.append(get("skirt\(trunk)-\(hem)") { $0.skirt(hem, trunk) })
        list.append(get("belt\(look.pouch)") { $0.belt(look.pouch) })
        let bare = savage && (people == .goblins ? lot % 4 != 0 : lot % 5 < 3)
        let sleeve = bare ? 3 : (armor || trunk == 0 ? 0 : (trunk == 1 ? 1 : 2))
        let bracer = heavy || (armor && index % 2 == 0) ? 2 : (index % 5 == 4 ? 0 : 1)
        list.append(get("arms\(sleeve)-\(bracer)-\(bare ? trunk : 0)") { $0.arms(sleeve, bracer: bracer, trunk: trunk) })
        if (heavy && index % 3 == 1) || (armor && !heavy && index % 2 == 0) { list.append(get("pauldron\(heavy)") { $0.pauldrons(heavy) }) }
        let gloves = !savage && (people != .elves || lot % 2 == 0)
        list.append(get("fists\(gloves)") { $0.fists(gloves ? .leather : .spare) })
        if look.tabard && !savage && people != .elves { list.append(get("tabard") { $0.tabard() }) } else { list.append(get("strap") { $0.strap() }) }
        if (people == .clans && lot % 5 < 3) || (people == .orcs && index % 3 == 0) || (people == .dwarves && index % 3 == 2) {
            let coat = lot % 2
            list.append(get("mantle\(coat)") { $0.mantle(coat == 0 ? [0.075, 0.048, 0.028] : [0.12, 0.105, 0.085]) })
        }
        let cast = (lot / 7) % 3
        let beard: Int
        switch people {
        case .men: beard = look.beard ? 1 + index % 2 : 0
        case .dwarves: beard = lot % 3 == 0 ? 4 : 3
        case .clans: beard = lot % 4 == 0 ? 1 : (lot % 4 == 3 ? 0 : 2)
        default: beard = 0
        }
        if look.helmet != 3 || people == .orcs || people == .goblins || people == .clans {
            let shadow: Float = look.helmet == 1 ? 0.7 : (look.helmet == 5 ? 0.1 : 0.45)
            list.append(get("face\(beard)-\(shadow)-\(cast)") { $0.face(beard, shadow: shadow, cast: cast) })
        }
        let bald = people == .orcs || people == .goblins
        let ears = bald || (people == .elves && look.helmet == 5) || (people == .clans && look.helmet == 5)
        if ears { list.append(get("ears") { $0.ears() }) }
        if people == .orcs { list.append(get("tusks") { $0.tusks() }) }
        if look.helmet == 5 ? !(bald && index % 3 == 0) : (bald && index % 3 == 1) { list.append(get("scalp") { $0.scalp() }) }
        if look.helmet == 5 {
            if bald && index % 3 == 0 {
                list.append(get("hoodrag") { $0.coif(.wool, $0.tone.leather * 0.9, peak: people == .goblins, open: 0.98, slit: true) })
            } else {
                let shades: [ArmyVec] = people == .elves ? [[0.22, 0.15, 0.075], [0.028, 0.022, 0.02], [0.12, 0.06, 0.028], [0.26, 0.25, 0.23]] : [[0.05, 0.028, 0.016], [0.12, 0.045, 0.018], [0.018, 0.015, 0.014], [0.10, 0.075, 0.045]]
                let shade = (lot / 3) % 4, fall: Float = people == .elves ? 0.44 : 0.36, wild: Float = people == .elves ? 0.15 : 1
                list.append(get("mane\(shade)") { $0.mane(fall, shades[shade], wild: wild) })
            }
        } else if look.helmet == 0 {
            list.append(get("hood") { $0.coif(.wool, $0.tone.primary * 1.1, peak: true, open: 0.98, slit: bald) })
        } else {
            let open: Float = look.helmet == 3 ? 0.9 : 0.92, soft = archer || people == .clans
            if bald && index % 3 == 1 {
                let shade = (lot / 3) % 4, shades: [ArmyVec] = [[0.05, 0.028, 0.016], [0.09, 0.04, 0.02], [0.018, 0.015, 0.014], [0.10, 0.075, 0.045]]
                list.append(get("under\(shade)") { $0.mane(0.31, shades[shade], wild: 0.6, under: true) })
            } else if bald { list.append(get("padded\(index % 3)") { $0.coif(index % 3 == 2 ? .mail : .cloth, index % 3 == 2 ? $0.iron : $0.tone.leather * 0.95, peak: false, open: 0.98) }) }
            else { list.append(get("coif\(open)-\(soft)") { soft ? $0.coif(.cloth, $0.tone.deep * 1.4, peak: false, open: open) : $0.coif(.mail, $0.iron, peak: false, open: open) }) }
            list.append(get("helm\(look.helmet)") { $0.helm(look.helmet) })
        }
        if look.crest && look.helmet != 0 && look.helmet != 5 { list.append(get("crest") { $0.crest() }) }
        if look.cape {
            let fold = index % 3
            list.append(get("cape\(fold)") { $0.cape(Float(fold) * 2.1) })
        }
        switch slot.style {
        case 0: list.append(get("spear") { $0.spear() })
        case 1: list.append(get("sword") { $0.sword() })
        case 2: list.append(get("axe") { $0.axe(false) })
        case 3:
            list.append(get("bow") { $0.bow() })
            list.append(get("quiver") { $0.quiver() })
        case 4: list.append(get("standard") { $0.standard() })
        case 6: list.append(get("greataxe") { $0.axe(true) })
        default: break
        }
        if [0, 1, 2, 6].contains(slot.style) {
            list.append(get("shield") { forge in
                forge.shield(forge.attacker ? 0 : (heavy ? 2 : 1), heavy ? [0.33, 0.6] : (forge.attacker ? [0.34, 0.34] : [0.28, 0.48]))
            })
        }
        return list
    }
}
private enum ArmyFabric {
    static func noise(_ x: Float, _ y: Float, _ px: Int, _ py: Int, _ seed: Int) -> Float {
        let ix = Int(floorf(x)), iy = Int(floorf(y))
        var fx = x - Float(ix), fy = y - Float(iy)
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        func value(_ a: Int, _ b: Int) -> Float { spot(((a % px) + px) % px, ((b % py) + py) % py, seed) }
        let top = value(ix, iy) + (value(ix + 1, iy) - value(ix, iy)) * fx
        let low = value(ix, iy + 1) + (value(ix + 1, iy + 1) - value(ix, iy + 1)) * fx
        return top + (low - top) * fy
    }

    static func spot(_ a: Int, _ b: Int, _ seed: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: a &* 374761393 &+ b &* 668265263 &+ seed &* 1274126177)
        h = (h ^ (h >> 13)) &* 1274126177
        return Float((h ^ (h >> 16)) & 0xFFFF) / 65535
    }

    static func make(_ device: MTLDevice, _ fill: (Float, Float) -> SIMD4<Float>, _ scratches: Bool) -> MTLTexture? {
        let size = 256
        var pixels = [SIMD4<UInt16>](repeating: .zero, count: size * size)
        var lines = [Float](repeating: 0, count: scratches ? size * size : 0)
        if scratches {
            for k in 0..<90 {
                var x = spot(k, 1, 5) * Float(size), y = spot(k, 2, 5) * Float(size)
                let a = spot(k, 3, 5) * 6.283, bend = (spot(k, 4, 5) - 0.5) * 0.01, count = 20 + Int(spot(k, 5, 5) * 90), depth = 0.1 + 0.3 * spot(k, 6, 5)
                for s in 0..<count {
                    let turn = a + bend * Float(s)
                    x += cosf(turn)
                    y += sinf(turn)
                    let px = floorf(x), py = floorf(y), u = x - px, v = y - py, fade = depth * min(1, Float(min(s, count - s)) / 8)
                    for (i, j, w) in [(0, 0, (1 - u) * (1 - v)), (1, 0, u * (1 - v)), (0, 1, (1 - u) * v), (1, 1, u * v)] {
                        let at = ((Int(py) + j) & 255) * size + ((Int(px) + i) & 255)
                        lines[at] = max(lines[at], fade * min(1, w * 1.5))
                    }
                }
            }
        }
        for y in 0..<size {
            for x in 0..<size {
                var v = fill((Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size))
                if scratches { v.w -= lines[y * size + x] }
                pixels[y * size + x] = SIMD4<UInt16>(simd_clamp(v, .zero, .one) * 65535)
            }
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: size, height: size, mipmapped: true)
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var side = size, level = 0
        while true {
            texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: level, withBytes: pixels, bytesPerRow: side * 8)
            guard side > 1 else { break }
            let half = side / 2
            var next = [SIMD4<UInt16>](repeating: .zero, count: half * half)
            for y in 0..<half {
                for x in 0..<half {
                    let a = SIMD4<UInt32>(truncatingIfNeeded: pixels[y * 2 * side + x * 2]), b = SIMD4<UInt32>(truncatingIfNeeded: pixels[y * 2 * side + x * 2 + 1])
                    let c = SIMD4<UInt32>(truncatingIfNeeded: pixels[(y * 2 + 1) * side + x * 2]), d = SIMD4<UInt32>(truncatingIfNeeded: pixels[(y * 2 + 1) * side + x * 2 + 1])
                    next[y * half + x] = SIMD4<UInt16>(truncatingIfNeeded: (a &+ b &+ c &+ d) / 4)
                }
            }
            pixels = next
            side = half
            level += 1
        }
        return texture
    }

    static func fine(_ u: Float, _ v: Float) -> SIMD4<Float> {
        var mail: Float = 0
        let mx = u * 8, my = v * 12
        for row in (Int(my) - 1)...(Int(my) + 2) {
            let shift: Float = row & 1 == 0 ? 0 : 0.5
            let dx = mx - shift - (floorf(mx - shift) + 0.5), dy = (my - Float(row)) * 0.667
            let r = sqrtf(dx * dx + dy * dy * 1.15), t = (r - 0.44) / 0.15
            if abs(t) < 1 { mail = max(mail, 0.62 * sqrtf(1 - t * t) + 0.34 * (0.5 + dy * 0.9 * (row & 1 == 0 ? 1 : -1))) }
        }
        var near: Float = 9, second: Float = 9
        let lx = u * 22, ly = v * 22, cx = Int(lx), cy = Int(ly)
        for j in -1...1 {
            for i in -1...1 {
                let a = ((cx + i) + 22) % 22, b = ((cy + j) + 22) % 22
                let dx = Float(cx + i) + 0.1 + 0.8 * spot(a, b, 1) - lx, dy = Float(cy + j) + 0.1 + 0.8 * spot(a, b, 2) - ly
                let d = dx * dx + dy * dy
                if d < near { second = near; near = d } else if d < second { second = d }
            }
        }
        let crease = noise(u * 5, v * 5, 5, 5, 3) * 0.5 + noise(u * 11, v * 11, 11, 11, 4) * 0.25
        let leather = 0.45 * min(1, (sqrtf(second) - sqrtf(near)) * 2.6) + 0.62 * crease
        let wx = u * 24, wy = v * 24, i = Int(wx), j = Int(wy)
        let ax = wx - Float(i) - 0.5, ay = wy - Float(j) - 0.5
        let over = (i + j) % 4 < 2
        let weave = (over ? 1 - 2.6 * ax * ax - 0.7 * ay * ay : 0.86 - 2.6 * ay * ay - 0.7 * ax * ax) * 0.8 + 0.2 * spot(over ? i : j, over ? 7 : 11, 8)
        let steel = 0.5 + 0.32 * (noise(u * 7, v * 7, 7, 7, 12) - 0.5) + 0.22 * (noise(u * 17, v * 17, 17, 17, 13) - 0.5) + 0.12 * (noise(u * 60, v * 60, 60, 60, 14) - 0.5)
        return [mail, leather, weave, steel]
    }

    static func coarse(_ u: Float, _ v: Float) -> SIMD4<Float> {
        var scale: Float = 0
        for row in 0..<3 {
            let y = v * 5 + Float(row) - 1, r = floorf(y), fy = y - r
            let x = u * 6 + (Int(r + 10) & 1 == 0 ? 0 : 0.5), fx = x - floorf(x) - 0.5
            let depth = (Float(row) + fy) / 2.0
            guard depth < 1.35 else { continue }
            let edge = 0.52 - max(abs(fx), 0) - 0.55 * powf(max(0, abs(fx) - 0.2), 1.3)
            let tip = 1.35 - depth - 1.1 * fx * fx
            let inside = min(edge * 6, tip * 6)
            if inside > 0 { scale = max(scale, 0.25 + 0.55 * depth * 0.74 + 0.16 * min(1, inside) - 0.12 * expf(-(fx * fx + (depth - 0.35) * (depth - 0.35)) * 260)) }
        }
        let q = u * 6, fq = q - floorf(q) - 0.5
        let stitch = 0.5 + 0.5 * cosf(v * 2 * .pi * 14)
        let quilt = 0.12 + 0.80 * powf(max(0, 1 - 4 * fq * fq), 0.55) + 0.10 * stitch * expf(-powf((abs(fq) - 0.5) * 9, 2)) + 0.12 * (noise(u * 18, v * 9, 18, 9, 21) - 0.5)
        let strand = 0.5 * noise(u * 52, v * 5, 52, 5, 31) + 0.32 * noise(u * 26, v * 3, 26, 3, 32) + 0.18 * noise(u * 110, v * 9, 110, 9, 33)
        var fog: Float = 0, gain: Float = 0.5, f = 4
        for k in 0..<5 {
            fog += gain * noise(u * Float(f), v * Float(f), f, f, 40 + k)
            gain *= 0.52
            f *= 2
        }
        return [scale, quilt, strand, (fog / 0.98 - 0.5) * 1.35 + 0.5]
    }
}

enum ArmyPeople: Int, CaseIterable, Sendable {
    case men, elves, dwarves, orcs, goblins, clans

    static func usual(attacker: Bool, kind: Int) -> ArmyPeople {
        attacker ? [.clans, .goblins, .orcs][min(2, max(0, kind))] : [.men, .elves, .dwarves][min(2, max(0, kind))]
    }

    fileprivate var size: Float { [1, 1.045, 0.90, 1.07, 0.76, 1.02][rawValue] }
    fileprivate static let height: [Float] = ArmyPeople.allCases.map { 1.76 / (0.84 + 0.92 * $0.frame.x - 0.12 * $0.frame.w + 0.285 * ($0.bulk.z - 1)) }
    fileprivate var frame: SIMD4<Float> {
        switch self {
        case .men: return [1, 1, 1, 0]
        case .elves: return [1.05, 1.03, 1.03, -0.02]
        case .dwarves: return [0.70, 0.92, 1.26, 0.02]
        case .orcs: return [0.94, 1.10, 1.27, 0.18]
        case .goblins: return [0.90, 1.12, 1.05, 0.25]
        case .clans: return [1, 1.02, 1.08, 0.06]
        }
    }
    fileprivate var bulk: SIMD4<Float> {
        switch self {
        case .men: return [1, 0.92, 0.95, 1]
        case .elves: return [0.92, 0.90, 0.94, 0.9]
        case .dwarves: return [1.30, 1.18, 1.00, 1.25]
        case .orcs: return [1.20, 1.18, 0.95, 1.35]
        case .goblins: return [0.96, 0.92, 0.97, 1.35]
        case .clans: return [1.05, 0.98, 0.95, 1.1]
        }
    }
    fileprivate var tall: Float { [1, 1.03, 0.85, 0.93, 0.95, 1][rawValue] }
    fileprivate var broad: Float { [1, 0.92, 1.28, 1.25, 0.95, 1.05][rawValue] }
    fileprivate var pace: Float { [1, 0.92, 1.22, 0.9, 1.4, 1.03][rawValue] }
    fileprivate func helmets(_ kind: Int) -> [Int] {
        switch self {
        case .men: return kind == 1 ? [0, 0, 1, 0, 2] : (kind == 2 ? [3, 4, 3, 4] : [4, 1, 2, 4, 3, 1])
        case .elves: return kind == 1 ? [5, 0, 5, 0, 5] : [2, 5, 2, 0]
        case .dwarves: return [4, 1, 4, 2, 4]
        case .orcs: return [1, 5, 2, 1, 5]
        case .goblins: return [5, 1, 5, 5, 0]
        case .clans: return [5, 5, 2, 5, 0]
        }
    }
}

private let crowdSolver = """
#include <metal_stdlib>
using namespace metal;
struct ArmyActor { float id; float style; float move; float fight; float gait; float time; float fall; float front; float h1; float h2; float h3; float beat; float swing; float4 frame; float4 bulk; };
static float armyHash(float n) { return fract(sin(n * 127.1 + 11.7) * 43758.5453); }
static float armyEase(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
static float armyStature(float4 lens, float3 at, float size) { return 1.9 * size * lens.w / max(length(at - lens.xyz), 0.05); }
static float2 armyBand(float tall, float low, float high) {
    return float2(low <= 0.0 ? 1.0 : smoothstep(low, low * 1.22, tall), high > 9000.0 ? 0.0 : smoothstep(high, high * 1.22, tall));
}
static float3x3 armyRX(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1, 0, 0), float3(0, c, s), float3(0, -s, c)); }
static float3x3 armyRY(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
static float3x3 armyRZ(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, s, 0), float3(-s, c, 0), float3(0, 0, 1)); }
static float2 armyLee(float2 wind) {
    float speed = length(wind);
    float2 way = mix(float2(1.0, 0.05), wind / max(speed, 0.01), saturate(speed * 1.2));
    return way / max(length(way), 0.001);
}
static float3 armyFlow(ArmyActor s, float3 p, float w, bool flag, float2 wind, thread float3 &n) {
    float force = saturate(length(wind) / 5.0);
    float wave = s.time * (flag ? 6.4 : 2.6 + 1.6 * s.move) + s.h1 * 6.28 - w * (flag ? 7.0 : 4.6) + p.x * (flag ? 0.0 : 9.0);
    if (flag) {
        float2 way = armyLee(wind);
        p.z += w * (0.13 * sin(wave) + 0.05 * sin(wave * 1.9 + p.y * 5.0)) * (0.35 + 0.75 * force);
        p.y += w * w * (0.03 * sin(wave * 0.6) - 0.05 - 0.75 * (1.0 - force) * (1.0 - force));
        n = normalize(n + float3(cos(wave) * 0.75 * w * sign(n.z), 0.0, 0.0));
        p.x *= 1.0 - 0.35 * w * (1.0 - force) * (1.0 - force);
        p.xz = way * p.x + float2(-way.y, way.x) * p.z;
        n.xz = way * n.x + float2(-way.y, way.x) * n.z;
    } else {
        float lift = w * w * (0.09 * s.move + 0.03);
        p.z += lift + w * 0.03 * sin(wave) * (0.3 + s.move + force);
        p.x += w * w * clamp(wind.x * 0.028, -0.2, 0.2);
        p.z += w * w * clamp(wind.y * 0.028, -0.05, 0.25);
        p.y += lift * 0.25;
        n = normalize(n + float3(0.0, cos(wave) * 0.2 * w * sign(n.z), 0.0));
    }
    return p;
}
static void armyFall(float fall, float h, float size, thread float3 &p, thread float3 &n) {
    float f = saturate((fall - 0.12) / 0.62);
    float e = f * f;
    float after = saturate((fall - 0.74) / 0.26);
    e -= 0.045 * sin(after * 3.14159) * (1.0 - after);
    float angle = 1.5 * e;
    float way = h < 0.55 ? 3.1416 + (h - 0.27) * 2.6 : (h - 0.77) * 5.0;
    float3 axis = float3(cos(way), 0.0, sin(way));
    float c = cos(angle), t = sin(angle);
    p = p * c + cross(axis, p) * -t + axis * dot(axis, p) * (1.0 - c);
    n = n * c + cross(axis, n) * -t + axis * dot(axis, n) * (1.0 - c);
    p.y += 0.1 * size * e;
    p.y = mix(p.y, max(p.y, 0.012 + 0.12 * max(0.0, p.y)), e);
    p.y -= max(0.0, fall - 1.0) * 0.36;
}

static float3 armyLocal(int bone, float3 p, float4 frame, float4 bulk, float h1, float h2, float h3) {
    if (bone == 0) { p.y -= 0.96; p.xz *= mix(bulk.x, max(bulk.x, 1.02), smoothstep(0.0, -0.12, p.y)); if (p.y < 0.0) { p.y *= frame.x; } return p; }
    if (bone == 1) { p -= float3(0.0, 1.08, 0.01); p.xz *= float2(mix(bulk.x, frame.z, smoothstep(0.1, 0.3, p.y)), bulk.x); return p; }
    if (bone == 2) { return (p - float3(0.0, 1.49, 0.015)) * bulk.z * float3(0.96 + 0.08 * h1, 0.97 + 0.06 * h2, 0.97 + 0.06 * h3); }
    if (bone >= 9 && bone <= 14) {
        float side = bone < 12 ? -1.0 : 1.0;
        int link = bone < 12 ? bone - 9 : bone - 12;
        if (link == 0) { return (p - float3(side * 0.092, 0.93, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        if (link == 1) { return (p - float3(side * 0.092, 0.505, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        return (p - float3(side * 0.092, 0.085, 0.02)) * float3(mix(1.0, bulk.y, 0.7), 1.0, mix(1.0, bulk.y, 0.4));
    }
    if (bone == 3 || bone == 6) { return (p - float3(bone == 3 ? -0.185 : 0.185, 1.425, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 4 || bone == 7) { return (p - float3(bone == 4 ? -0.185 : 0.185, 1.14, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 15 && p.y < 0.0) { p.y *= 1.0 - 0.95 * (1.0 - min(1.0, frame.x)) - 0.3 * max(0.0, frame.y - 1.0); }
    return p;
}
struct ArmyBlow { float wind; float hit; float flinch; float aim; float draw; float fetch; float loose; float shown; };
struct ArmyTrunk { float3 hip; float3x3 hipTurn; float3 rib; float3x3 ribTurn; float3x3 headTurn; };
struct ArmyGrip { float3 at; float3x3 turn; };
static bool armyPushes(ArmyActor s) { return abs(s.style - 5.0) < 0.5 || s.style > 6.5; }
static ArmyTrunk armyTrunk(ArmyActor s, ArmyBlow b) {
    ArmyTrunk o;
    float turn = s.gait * 6.2831853;
    float calm = (1.0 - s.move) * (1.0 - 0.7 * s.fight);
    float sway = clamp(1.7 * sin(s.time * (0.28 + 0.3 * s.h1) + s.h3 * 41.0), -1.0, 1.0);
    float down = armyEase(0.0, 0.55, s.fall);
    float3 hip = float3(0.0, 0.952 - 0.012 * s.h1, 0.0);
    hip.x += 0.034 * sway * calm + 0.02 * sin(turn) * s.move;
    hip.y -= 0.055 * s.fight * (1.0 - s.move) + 0.03 * b.hit + 0.022 * s.move;
    hip.y += 0.02 * cos(turn * 2.0 + 0.6) * s.move;
    hip.z += 0.05 * b.wind - 0.13 * b.hit + 0.07 * b.flinch;
    hip.x += 0.018 * s.fight * sin(s.time * (1.6 + s.h1) + s.h2 * 30.0);
    bool push = armyPushes(s);
    hip.y -= 0.952 * (1.0 - s.frame.x);
    if (push) { hip.y -= 0.03; hip.x += (s.style < 5.5 ? 0.2 : -0.2); }
    hip.y -= 0.24 * down;
    hip.z += 0.05 * down;
    float roll = 0.055 * sway * calm + 0.045 * sin(turn) * s.move;
    float yaw = 0.11 * cos(turn) * s.move - 0.3 * s.fight * (1.0 - s.move) * (s.style < 2.5 || abs(s.style - 6.0) < 0.5 ? 1.0 : 0.0) - 0.45 * b.aim;
    o.hip = hip;
    o.hipTurn = armyRY(yaw) * armyRZ(roll);
    float breath = sin(s.time * (1.3 + 0.7 * s.h2 + 1.2 * s.fight) + s.h1 * 19.0);
    float lean = -0.035 - 0.05 * s.move - 0.13 * s.fight * (1.0 - b.aim) - 0.2 * b.hit + 0.13 * b.wind + 0.3 * b.flinch + 0.012 * breath + (s.h3 - 0.5) * 0.05;
    lean -= s.frame.w * (1.0 - 0.5 * b.aim);
    if (push) lean -= 0.3;
    lean -= 0.25 * down * (s.h2 - 0.3);
    float twist = -0.17 * cos(turn) * s.move - 0.42 * b.wind + 0.62 * b.hit - 0.45 * b.aim + 0.25 * b.flinch * (s.h1 - 0.5) + (s.h2 - 0.5) * 0.14;
    o.rib = hip + o.hipTurn * float3(0.0, 0.12, 0.01);
    o.ribTurn = o.hipTurn * armyRY(twist) * armyRX(lean) * armyRZ(-roll * 1.35);
    float look = sin(s.time * (0.21 + 0.2 * s.h2) + s.h1 * 50.0) + 0.6 * sin(s.time * 0.53 + s.h3 * 70.0);
    look = clamp(look * 1.4, -1.0, 1.0);
    look *= mix(0.42, 0.14, max(s.move * 0.6, s.fight));
    float nod = -0.03 - 0.05 * s.h2 - 0.09 * s.fight + 0.05 * sin(s.time * 0.37 + s.h2 * 33.0) + 0.14 * b.flinch + 0.25 * b.aim * 0.5;
    if (push) nod += 0.05;
    o.headTurn = armyRY(look * (1.0 - down) + 0.8 * down * (s.h1 - 0.5) + 0.2 * b.draw) * armyRX(nod - 0.35 * down * (s.h3 - 0.4)) * armyRZ((s.h3 - 0.5) * 0.12 - 0.12 * b.draw);
    return o;
}
static ArmyGrip armyBlend(ArmyGrip a, float3 at, float3 turn, float w, thread float3 &angles) {
    a.at = mix(a.at, at, w);
    angles = mix(angles, turn, w);
    return a;
}
static float3x3 armyTurn(float3 a) { return armyRY(a.y) * armyRX(a.x) * armyRZ(a.z); }
static ArmyGrip armyRight(ArmyActor s, ArmyBlow b, float3 drift, bool weapon) {
    ArmyGrip g;
    float3 a = float3(0.0);
    float still = 1.0 - s.move;
    float jig = sin(s.time * (2.1 + s.h1) + s.h2 * 40.0) * s.fight;
    float swing = sin((s.gait + 0.19) * 6.2831853) * s.move * s.swing;
    float fight = s.fight;
    if (s.style < 0.5) {
        g.at = float3(0.29, 1.07, -0.2); a = float3(-0.05 + 0.07 * (s.h1 - 0.5), 0.0, -0.05 * s.h2);
        g = armyBlend(g, float3(0.285, 1.13, -0.17), float3(0.1 + 0.1 * s.h3, 0.0, -0.04), s.move * (1.0 - fight), a);
        float pitch = mix(-0.62 - 0.2 * s.h3, -1.42, s.front);
        float3 ready = float3(0.27, mix(1.24, 1.13, s.front) + 0.015 * jig, -0.03);
        g = armyBlend(g, ready, float3(pitch + 0.03 * jig, 0.05, 0.0), fight, a);
        g = armyBlend(g, ready + float3(0.02, 0.05, 0.15), float3(pitch + 0.02, 0.1, 0.0), b.wind, a);
        g = armyBlend(g, float3(0.17, 1.2, -0.44), float3(pitch - 0.06, 0.02, 0.0), b.hit, a);
    } else if (s.style < 2.5) {
        bool axe = s.style > 1.5;
        g.at = float3(0.3, 0.99, -0.2); a = float3(axe ? -0.25 : -0.7, 0.0, -0.16);
        g = armyBlend(g, float3(0.3, 1.02, -0.16 - 0.05 * swing), float3(-0.45, 0.0, -0.18), s.move * (1.0 - fight), a);
        g = armyBlend(g, float3(0.3, 1.22 + 0.015 * jig, -0.16), float3(-0.12 + 0.06 * jig, 0.0, -0.2), fight, a);
        float side = step(0.5, armyHash(s.id + s.beat));
        g = armyBlend(g, float3(0.32, 1.6, 0.03), float3(axe ? 0.6 : 0.85, 0.0, -0.25 - 0.4 * side), b.wind, a);
        g = armyBlend(g, float3(0.05, 1.12, -0.48), float3(axe ? -1.45 : -1.7, 0.35, 0.55 * side), b.hit, a);
    } else if (s.style < 3.5) {
        g.at = float3(0.0); 
    } else if (s.style < 4.5) {
        g.at = float3(0.29, 1.14 + 0.01 * swing, -0.21); a = float3(-0.03 + 0.03 * sin(s.time * 0.8 + s.h1 * 9.0) - 0.05 * s.move, 0.0, 0.02 * sin(s.time * 0.63));
    } else if (s.style > 5.5 && s.style < 6.5) {
        g.at = float3(0.3, 1.06, -0.2); a = float3(-0.04 + 0.05 * (s.h1 - 0.5), 0.0, -0.05);
        g = armyBlend(g, float3(0.3, 1.18, -0.14), float3(0.16, 0.0, -0.06), s.move * (1.0 - fight), a);
        g = armyBlend(g, float3(0.3, 1.24 + 0.015 * jig, -0.14), float3(-0.22 + 0.04 * jig, 0.0, -0.1), fight, a);
        g = armyBlend(g, float3(0.31, 1.52, 0.02), float3(0.5, 0.0, -0.2), b.wind, a);
        g = armyBlend(g, float3(0.15, 1.14, -0.42), float3(-1.3, 0.12, 0.1), b.hit, a);
    } else {
        float inner = s.style < 5.5 ? 1.0 : -1.0;
        g.at = inner > 0.0 ? float3(0.42, 1.55, -0.12) : float3(-0.38, 1.55, -0.4);
        a = float3(-1.45, 0.0, 0.0);
    }
    float slack = armyEase(0.0, 0.4, s.fall);
    if (weapon) {
        g.at = mix(g.at, float3(0.44 + 0.12 * s.h1, 1.02, 0.02), slack);
        a = mix(a, float3(0.12 * (s.h2 - 0.5), 0.0, -0.3 * s.h3), slack);
    } else {
        g.at = mix(g.at, float3(0.36 + 0.14 * s.h2, 1.0 + 0.5 * s.h1, -0.12), slack);
    }
    g.at += drift + float3(0.2 * (s.frame.z - 1.0), 0.0, 0.0);
    g.turn = armyTurn(a);
    return g;
}
static ArmyGrip armyLeft(ArmyActor s, ArmyBlow b, float3 drift) {
    ArmyGrip g;
    float3 a;
    float swing = sin((s.gait + 0.19) * 6.2831853) * s.move * s.swing;
    float slack = armyEase(0.0, 0.4, s.fall);
    if (abs(s.style - 3.0) < 0.5) {
        g.at = float3(-0.13, 1.0 + 0.04 * s.h1, -0.3); a = float3(-0.45, 0.1, 0.62 + 0.2 * s.h2);
        g = armyBlend(g, float3(-0.13, 1.02, -0.28 + 0.03 * swing), float3(-0.5, 0.1, 0.8), s.move * (1.0 - s.fight), a);
        g = armyBlend(g, float3(-0.07, 1.66 + 0.05 * s.h3, -0.66), float3(0.22 + 0.12 * s.h3, 0.14, 0.05), b.aim, a);
        g.at.z -= 0.02 * b.loose;
        a.x -= 0.18 * b.loose;
    } else if (abs(s.style - 4.0) < 0.5) {
        g.at = float3(-0.25, 0.93, -0.12); a = float3(-1.0, 0.3, 0.2);
    } else if (armyPushes(s)) {
        float inner = s.style < 5.5 ? 1.0 : -1.0;
        g.at = inner < 0.0 ? float3(-0.42, 1.55, -0.12) : float3(0.38, 1.55, -0.4);
        a = float3(-1.45, 0.0, 0.0);
    } else {
        bool heavy = s.style > 5.5;
        float3 rest = heavy ? float3(-0.25, 1.05, -0.26) : float3(-0.27, 1.04, -0.23);
        g.at = rest; a = float3(0.05 * (s.h2 - 0.5), 0.12 + 0.3 * s.h1, 0.1 * (s.h3 - 0.5));
        g = armyBlend(g, rest + float3(0.0, 0.02, 0.02 + 0.035 * swing), float3(0.02, 0.3, 0.04 * swing), s.move * (1.0 - s.fight), a);
        float bob = sin(s.time * (1.9 + s.h2) + s.h1 * 30.0);
        g = armyBlend(g, float3(-0.17, 1.2 + 0.02 * bob, -0.35), float3(0.06 + 0.04 * bob, 0.1, 0.0), s.fight, a);
        g = armyBlend(g, float3(-0.12, 1.22, -0.4), float3(0.04, -0.05, 0.0), b.wind, a);
        g = armyBlend(g, float3(-0.32, 1.12, -0.22), float3(0.05, 0.55, 0.1), b.hit, a);
        g.at += float3(0.03, 0.09, 0.1) * b.flinch;
        a.x += 0.25 * b.flinch;
    }
    g.at = mix(g.at, float3(-0.38 - 0.1 * s.h3, 1.02 + 0.3 * s.h2, -0.13), slack);
    g.at += drift;
    if (abs(s.style - 3.0) > 0.5) { g.at.x -= 0.2 * (s.frame.z - 1.0); }
    g.turn = armyTurn(a);
    return g;
}
static ArmyGrip armyNock(ArmyBlow b, ArmyGrip bow) {
    ArmyGrip g;
    g.turn = bow.turn;
    g.at = bow.at + bow.turn * float3(0.0, 0.0, 0.158 + 0.47 * b.draw);
    return g;
}
static void armyReach(float3 a, float3 b, float3 pole, float l1, float l2, float face, thread float3 &mid, thread float3x3 &r1, thread float3x3 &r2) {
    float3 d = b - a;
    float len = length(d);
    float3 n = d / max(len, 1e-4);
    float reach = clamp(len, 0.16, l1 + l2 - 0.003);
    float c = clamp((l1 * l1 + reach * reach - l2 * l2) / (2.0 * l1 * reach), -1.0, 1.0);
    float3 q = normalize(pole - n * dot(pole, n));
    mid = a + n * (l1 * c) + q * (l1 * sqrt(max(0.0, 1.0 - c * c)));
    float3 end = a + n * reach;
    float3 y1 = normalize(a - mid), y2 = normalize(mid - end);
    float3 x = normalize(cross(y1, q * face));
    r1 = float3x3(x, y1, cross(x, y1));
    r2 = float3x3(x, y2, cross(x, y2));
}

struct CrowdBody { float4 place; float4 drive; float4 build; float4 air; float4 extra; int4 code; };
struct CrowdMind { float4 path; float4 legs; float4 way; float4 arm; float4 bow; float4 body; float4 more; float4 pose; };
struct CrowdKit { float4 frame; float4 bulk; };
struct CrowdJob { uint from; uint to; uint count; uint base; };
struct CrowdPulse { float clock; uint fresh; };
struct CrowdHold { float4 left; float4 right; float4 leftAlong; float4 rightAlong; float4 more; };

static float3x3 crowdGrip(float3x3 was, float3 at, float3 along, float3 shoulder, float amount) {
    float span = length(along);
    if (span < 0.001) { return was; }
    float3 y = along / span;
    if (dot(y, was[1]) < 0.0) { y = -y; }
    float3 z = shoulder - at;
    z -= y * dot(z, y);
    if (length(z) < 0.02) { z = was[2] - y * dot(was[2], y); }
    z = normalize(z);
    y = normalize(mix(was[1], y, amount));
    z = mix(was[2], z, amount);
    z -= y * dot(z, y);
    z = length(z) > 0.001 ? normalize(z) : was[2];
    return float3x3(cross(y, z), y, z);
}

kernel void crowdCopy(device const ushort *source [[buffer(0)]], device uint *sink [[buffer(1)]], device const CrowdJob *jobs [[buffer(2)]], uint job [[threadgroup_position_in_grid]], uint lane [[thread_position_in_threadgroup]]) {
    CrowdJob j = jobs[job];
    uint i = lane * 3;
    if (i >= j.count) { return; }
    sink[j.to + i] = j.base + source[j.from + i];
    sink[j.to + i + 1] = j.base + source[j.from + i + 1];
    sink[j.to + i + 2] = j.base + source[j.from + i + 2];
}

static float crowdEase(float now, float goal, float dt, float rate) { return mix(now, goal, 1.0 - exp(-dt * rate)); }

static void crowdLeg(ArmyActor s, CrowdMind m, ArmyBlow b, ArmyTrunk o, float2 slope, float side, thread float3 &hip, thread float3 &knee, thread float3 &ankle, thread float3x3 &r1, thread float3x3 &r2, thread float3x3 &r3) {
    hip = o.hip + o.hipTurn * float3(side * 0.092 * mix(1.0, s.bulk.x, 0.85), -0.03, 0.0);
    float lead = s.h2 > 0.4 ? 1.0 : -1.0;
    float3 rest = float3(side * (0.082 + 0.078 * s.h1), 0.085, 0.02 + side * lead * (0.03 + 0.07 * s.h3));
    float3 brace = float3(side * 0.15 - 0.02, 0.085, 0.02 + side * 0.17 - 0.03);
    brace.z -= side < 0.0 ? 0.12 * b.hit : 0.0;
    float3 foot = mix(rest, brace, s.fight);
    float duty = m.legs.w, span = m.legs.z, run = m.way.z;
    float psi = fract(m.legs.x + (side > 0.0 ? 0.5 : 0.0));
    float air = saturate((psi - duty) / (1.0 - duty));
    float swing = air * air * (3.0 - 2.0 * air);
    float along = psi < duty ? mix(span, -span, psi / duty) : mix(-span, span, swing);
    float heel = armyEase(duty * 0.68, duty + 0.02, psi) * (1.0 - armyEase(duty + 0.05, mix(duty, 1.0, 0.62), psi));
    float toe = psi > duty ? armyEase(mix(duty, 1.0, 0.55), 0.98, psi) : 1.0 - armyEase(0.0, 0.12, psi);
    float lift = sin(air * 3.14159);
    float3 walk = float3(side * mix(0.085, 0.05, run), 0.085 + mix(0.075, 0.21, run) * lift + 0.055 * heel, 0.02);
    walk.xz += m.way.xy * along;
    foot = mix(foot, walk, s.move);
    foot.xz *= float2(s.bulk.w, s.frame.x);
    float ahead = saturate(-m.way.y);
    float pitch = (-mix(0.6, 1.05, run) * heel + 0.3 * toe) * s.move * ahead;
    if (m.more.y > 0.001) {
        float rung = fract(m.legs.x + (side > 0.0 ? 0.5 : 0.0));
        float3 step = float3(side * 0.12, 0.12 + 0.36 * armyEase(0.0, 0.4, rung) * (1.0 - armyEase(0.45, 1.0, rung)), -0.2);
        foot = mix(foot, step, m.more.y);
    }
    if (m.more.x > 0.001) {
        float3 kneel = side < 0.0 ? float3(-0.12, 0.085, -0.24) : float3(0.13, 0.1, 0.34);
        foot = mix(foot, kneel, m.more.x);
        pitch = mix(pitch, side < 0.0 ? 0.0 : -1.1, m.more.x);
    }
    float down = armyEase(0.0, 0.5, s.fall);
    foot.z += down * (0.12 * (s.h1 - 0.3) + side * 0.1 * (s.h3 - 0.5));
    foot.x += side * down * 0.09 * s.h2;
    foot.y += dot(slope, foot.xz) * (1.0 - down);
    pitch -= 0.5 * down;
    float3 pole = float3(side * (0.16 + 0.14 * s.fight + 0.8 * down * s.h2), 0.0, -1.0);
    armyReach(hip, foot, pole, 0.425 * s.frame.x, 0.42 * s.frame.x, -1.0, knee, r1, r2);
    ankle = foot;
    r3 = armyRY(-side * (0.14 + 0.16 * s.h2 * (1.0 - s.move) + 0.12 * s.fight)) * armyRX(pitch + slope.y * (1.0 - down) * (1.0 - air * s.move));
}

struct CrowdPlace { float3x3 turn; float3x3 lay; float3 at; float3 build; float2 slope; float fell; float size; };
static void crowdPut(texture2d<float, access::write> sheet, CrowdPlace w, uint row, uint bone, float3 at, float3x3 turn) {
    float3 p = at * w.build;
    if (w.fell > 0.0) {
        p = w.lay * p;
        p.y += 0.1 * w.size * w.fell;
        float floor0 = (bone == 1 || bone == 0 ? 0.115 : (bone == 2 ? 0.1 : 0.05)) * w.size;
        p.y = mix(p.y, max(p.y, floor0), w.fell);
        p.y = mix(p.y, min(p.y, 0.3 * w.size), w.fell * w.fell);
        turn = w.lay * turn;
    }
    p = w.turn * p;
    p.y += dot(w.slope, p.xz) * w.fell;
    p += w.at;
    turn = w.turn * turn;
    float3 k = w.build;
    sheet.write(float4(turn[0] * k.x, p.x), uint2(bone * 3, row));
    sheet.write(float4(turn[1] * k.y, p.y), uint2(bone * 3 + 1, row));
    sheet.write(float4(turn[2] * k.z, p.z), uint2(bone * 3 + 2, row));
}

kernel void crowdSolve(device const CrowdBody *bodies [[buffer(0)]], device CrowdMind *minds [[buffer(1)]], device const uint *who [[buffer(2)]], constant CrowdPulse &pulse [[buffer(3)]], constant CrowdKit *kits [[buffer(4)]], constant CrowdHold *holds [[buffer(5)]], texture2d<float, access::write> sheet [[texture(0)]], uint lane [[thread_position_in_grid]]) {
    uint id = who[lane];
    CrowdBody c = bodies[id];
    CrowdMind m = minds[id];
    CrowdHold hold = CrowdHold{float4(0.0), float4(0.0), float4(0.0), float4(0.0), float4(0.0)};
    if (c.air.z > 0.5) { hold = holds[int(c.air.z + 0.5) - 1]; }
    float bound = (c.code.x & 255) < 40 ? saturate(hold.left.w) : 0.0, bare = saturate(c.air.z < 0.0 ? -c.air.z : hold.more.x);
    float seed = c.build.y, size = c.build.x, phase = saturate(c.drive.z), tired = c.drive.w;
    int act = c.code.x & 255, flags = (c.code.x >> 8) & 0xFFFF;
    ArmyActor s;
    s.id = fract(seed * 0.61803) * 997.0;
    s.h1 = armyHash(s.id + 0.13); s.h2 = armyHash(s.id * 1.37 + 5.1); s.h3 = armyHash(s.id * 2.11 + 9.7);
    s.style = float(c.code.z & 15);
    s.frame = kits[c.code.w].frame;
    s.bulk = kits[c.code.w].bulk;
    s.frame.x *= 0.97 + 0.06 * s.h2;
    s.frame.z *= 0.96 + 0.09 * s.h3;
    s.bulk.x *= 0.93 + 0.17 * s.h1 * s.h3 + 0.05 * s.h2;
    s.bulk.y *= 0.95 + 0.11 * s.h3;
    s.bulk.xy *= c.build.z;
    s.frame.z *= mix(1.0, c.build.z, 0.6);
    float dt = pulse.clock - m.path.w;
    float2 went = c.place.xz - m.path.xy;
    bool born = (c.code.x & (1 << 30)) != 0 || pulse.fresh > 0 || m.way.w < 0.5;
    if (!born && dt == 0.0) { return; }
    bool fresh = born || dt < 0.0 || (dt > 0.6 && act != 41) || length(went) > 1.5 + 6.0 * dt;
    dt = min(dt, 1.0);
    float2 pace = c.drive.xy / size;
    if (fresh) { dt = 1.0; went = float2(0.0); m = CrowdMind{float4(0.0), float4(c.air.w, 0.0, 0.3, 0.62), float4(0.0, -1.0, 0.0, 1.0), float4(0.0), float4(0.0), float4(0.0), float4(0.0), float4(0.0)}; m.path.z = c.place.w; }
    else { went /= size; pace = mix(pace, went / dt, 0.7); }
    float speed = length(pace);
    if (fresh) { m.legs.y = speed; }
    m.legs.y = crowdEase(m.legs.y, speed, dt, 9.0);
    float flow = m.legs.y;
    m.way.z = crowdEase(m.way.z, smoothstep(2.2, 3.4, flow), dt, 6.0);
    float legs = s.frame.x, gait = c.air.w;
    m.legs.w = mix(0.62, 0.38, m.way.z);
    float walked = fract(gait - m.legs.x + 0.5) - 0.5, covered = length(went);
    if (!fresh && walked > 0.002 && covered > 0.001) {
        float whole = clamp(covered / walked, 0.2, 4.0);
        m.legs.z = crowdEase(m.legs.z, clamp(whole * m.legs.w * 0.5 / legs, 0.05, 0.5), dt, 12.0);
    }
    m.legs.x = gait;
    float3x3 yaw = armyRY(c.place.w);
    if (speed > 0.12) {
        float2 local = (transpose(yaw) * float3(pace.x, 0.0, pace.y)).xz / speed;
        float2 next = mix(m.way.xy, local, 1.0 - exp(-dt * 10.0));
        m.way.xy = length(next) > 0.05 ? next / max(1.0, length(next)) : local;
    }
    m.path = float4(c.place.xz, c.place.w, pulse.clock);
    bool dead = act >= 40;
    float moveTo = dead ? 0.0 : saturate((flow - 0.1) / 0.45);
    bool shoots = act == 14 || act == 15;
    float ready = shoots || (act >= 4 && act <= 9) ? 1.0 : (act == 13 ? 0.4 : 0.0);
    m.body.x = crowdEase(m.body.x, moveTo, dt, 7.0);
    m.body.y = crowdEase(m.body.y, ready * (1.0 - 0.6 * m.way.z), dt, 5.0);
    float4 arm = float4(0.0), bow = float4(0.0);
    if (act == 6) {
        arm.x = armyEase(0.0, 0.3, phase) * (1.0 - armyEase(0.33, 0.45, phase));
        arm.y = armyEase(0.33, 0.45, phase) * (1.0 - armyEase(0.58, 1.0, phase));
        if (phase < m.more.w) { m.bow.w += 1.0; }
        m.more.w = phase;
    } else { if (m.more.w > 0.0) { m.bow.w += 1.0; } m.more.w = 0.0; }
    if (act == 7 || act == 4 || (flags & 128) != 0) { arm.w = act == 7 ? 1.0 : 0.55; }
    if (act == 8) { arm.z = armyEase(0.0, 0.12, phase) * (1.0 - armyEase(0.3, 1.0, phase)) * 1.4; }
    if (act == 13) { arm.z = -1.1 * sin(phase * 3.14159); }
    float shove = act == 9 ? armyEase(0.05, 0.4, phase) * (1.0 - armyEase(0.5, 1.0, phase)) : 0.0;
    float shown = 1.0;
    if (act == 14) {
        bow.x = armyEase(0.25, 0.6, phase);
        bow.y = armyEase(0.5, 0.95, phase);
        bow.z = -armyEase(0.0, 0.15, phase) * (1.0 - armyEase(0.25, 0.5, phase));
        shown = phase < 0.15 ? 0.0 : 1.0;
    }
    if (act == 15) {
        bow.x = 1.0 - armyEase(0.4, 0.9, phase);
        bow.y = 1.0 - step(0.1, phase);
        bow.z = armyEase(0.1, 0.13, phase) * (1.0 - armyEase(0.3, 0.7, phase));
        shown = phase < 0.1 ? 1.0 : 0.0;
    }
    float quick = act == 6 || act == 8 ? 40.0 : 9.0;
    m.arm = mix(m.arm, arm, 1.0 - exp(-dt * quick));
    m.bow.x = crowdEase(m.bow.x, bow.x, dt, 12.0);
    m.bow.y = bow.y < m.bow.y - 0.3 ? bow.y : crowdEase(m.bow.y, bow.y, dt, 14.0);
    m.bow.z = crowdEase(m.bow.z, bow.z, dt, 25.0);
    m.body.z = act == 41 ? 1.0 : (act == 40 ? max(m.body.z, phase) : 0.0);
    m.body.w = crowdEase(m.body.w, act == 16 ? 0.7 : shove, dt, act == 9 ? 30.0 : 6.0);
    m.more.x = crowdEase(m.more.x, act == 11 || act == 1 ? 1.0 : (act == 12 ? 0.75 : (act == 20 ? 1.0 - phase : (act == 10 ? 0.12 : (act == 21 ? 0.9 * (1.0 - moveTo) : 0.0)))), dt, 5.0);
    m.pose.x = crowdEase(m.pose.x, act == 11 ? 1.0 : 0.0, dt, 5.0);
    m.pose.y = crowdEase(m.pose.y, act == 22 || act == 21 ? 1.0 : 0.0, dt, 3.5);
    m.pose.z = crowdEase(m.pose.z, act == 23 ? 1.0 : 0.0, dt, 3.5);
    m.pose.w = crowdEase(m.pose.w, act == 24 ? 1.0 : 0.0, dt, 2.5);
    m.more.y = crowdEase(m.more.y, act == 17 ? 1.0 : 0.0, dt, 6.0);
    m.more.z = crowdEase(m.more.z, act == 18 ? 1.0 : 0.0, dt, 6.0);
    float bent = act == 10 ? 1.0 : (act == 12 ? 0.8 : 0.0);
    m.way.w = max(1.0, 1.0 + crowdEase(m.way.w - 1.0, bent, dt, 4.0));
    s.move = m.body.x * (1.0 - m.body.z);
    s.fight = m.body.y;
    s.gait = m.legs.x;
    s.time = pulse.clock * (0.94 + 0.12 * s.h1) + s.h3 * 50.0;
    s.fall = m.body.z;
    s.front = 1.0;
    s.beat = m.bow.w;
    s.swing = 1.0 + 2.4 * m.way.z;
    ArmyBlow b;
    b.wind = m.arm.x; b.hit = m.arm.y; b.flinch = m.arm.z;
    b.aim = m.bow.x; b.draw = m.bow.y; b.loose = max(0.0, m.bow.z); b.fetch = max(0.0, -m.bow.z); b.shown = shown;
    bool archer = abs(s.style - 3.0) < 0.5;
    if (!archer) { b.aim = 0.0; b.draw = 0.0; b.loose = 0.0; b.fetch = 0.0; }
    if (s.fall > 0.5) { b.aim = 0.0; b.draw = 0.0; b.fetch = 0.0; b.flinch = 0.0; b.shown = 0.0; }
    s.frame.w += 0.17 * tired * (0.5 + s.h2) + 0.16 * m.way.z + 0.45 * m.body.w * (1.0 - bound) + bound * hold.right.w + 0.18 * m.more.x + 0.42 * (m.way.w - 1.0) + 0.38 * m.pose.y - 0.1 * m.pose.z;
    float2 slope = (transpose(yaw) * float3(c.extra.x, 0.0, c.extra.y)).xz;
    ArmyTrunk o = armyTrunk(s, b);
    float bob = m.way.z * s.move;
    o.hip.y += bob * (0.035 * cos((m.legs.x * 2.0 - m.legs.w) * 6.2831853 + 3.14159) - 0.03);
    o.hip.y -= min(0.1, 0.17 * (abs(slope.x) * 0.4 + abs(slope.y))) * (1.0 - s.fall) + (0.42 * m.more.x + 0.2 * m.pose.y * (1.0 - m.more.x) + 0.09 * m.pose.z) * s.frame.x;
    o.hip.y -= 0.05 * saturate(m.legs.z * 2.0 - 0.45) * s.move * (1.0 - m.way.z);
    o.hip.y -= bound * hold.leftAlong.w / size;
    o.ribTurn = o.ribTurn * armyRY(bound * hold.rightAlong.w);
    float idle = (1.0 - bound) * (1.0 - s.move) * (1.0 - s.fight) * (1.0 - s.fall) * (1.0 - saturate(m.more.x)) * (1.0 - saturate(m.more.y)) * (1.0 - saturate(m.pose.y));
    float sway = clamp(2.6 * sin(s.time * 0.11 + s.h1 * 6.2831853), -1.0, 1.0) * (0.55 + 0.45 * s.h3) * idle;
    o.hip.x += 0.048 * sway;
    o.hip.y -= 0.014 * abs(sway);
    o.hipTurn = o.hipTurn * armyRZ(0.085 * sway);
    o.ribTurn = o.ribTurn * armyRZ(-0.045 * sway) * armyRY(0.12 * (s.h2 - 0.5) * idle);
    float3 shift = o.hip - o.rib;
    o.rib = o.hip + o.hipTurn * float3(0.0, 0.12, 0.01);
    shift += o.rib - o.hip;
    if (s.fall < 0.1) { o.headTurn = armyRY(clamp(c.build.w, -1.2, 1.2) * 0.85) * o.headTurn * armyRX(c.extra.z); }
    if (idle > 0.001) {
        float glance = sin(s.time * 0.23 + 9.0 * s.h3) + 0.6 * sin(s.time * 0.41 + 5.0 * s.h2);
        o.headTurn = armyRY(0.5 * clamp(1.6 * glance, -1.2, 1.2) * (0.3 + 0.7 * s.h1) * idle) * o.headTurn * armyRX(-0.10 * s.h2 * idle);
    }
    if (m.pose.w > 0.001 || m.pose.z > 0.001 || m.pose.y > 0.001) {
        float look = sin(s.time * 0.83) * 0.6 + sin(s.time * 0.37 + 6.0 * s.h2) * 0.5;
        o.headTurn = armyRY(look * (0.9 * m.pose.w + 0.45 * m.pose.z)) * o.headTurn * armyRX(0.3 * m.pose.y);
    }
    float3 drift = o.hip - float3(0.0, 0.952, 0.0);
    float drop = 0.952 * (1.0 - s.frame.x);
    drift.y = 0.8 * (drift.y + drop) - drop - 0.35 * (s.frame.y - 1.0) * (1.0 - s.fight);
    drift.z -= 0.2 * s.frame.w;
    minds[id] = m;

    CrowdPlace w;
    w.at = c.place.xyz;
    w.size = size;
    w.build = float3(size * (0.97 + 0.07 * s.h3), size, size * (0.97 + 0.07 * s.h3));
    w.slope = c.extra.xy;
    w.turn = yaw * armyRX((s.h2 - 0.6) * 0.04) * armyRZ((s.h1 - 0.5) * 0.04);
    float f = saturate((s.fall - 0.1) / 0.62), e = f * f, after = saturate((s.fall - 0.72) / 0.28);
    e -= 0.045 * sin(after * 3.14159) * (1.0 - after);
    w.fell = e;
    float angle = 1.5 * e, way = s.h1 < 0.55 ? 3.1416 + (s.h1 - 0.27) * 2.6 : (s.h1 - 0.77) * 5.0;
    float3 axis = float3(cos(way), 0.0, sin(way));
    float ca = cos(angle), sa = sin(angle);
    float3x3 lay;
    for (int i = 0; i < 3; i++) { float3 q = float3(0.0); q[i] = 1.0; lay[i] = q * ca - cross(axis, q) * sa + axis * dot(axis, q) * (1.0 - ca); }
    w.lay = lay;

    crowdPut(sheet, w, id, 0, o.hip, o.hipTurn);
    crowdPut(sheet, w, id, 1, o.rib, o.ribTurn);
    crowdPut(sheet, w, id, 2, o.rib + o.ribTurn * float3(0.0, 0.41, 0.005), o.headTurn);
    for (int i = 0; i < 2; i++) {
        float3 hip, knee, ankle; float3x3 r1, r2, r3;
        crowdLeg(s, m, b, o, slope, i == 0 ? -1.0 : 1.0, hip, knee, ankle, r1, r2, r3);
        uint base = i == 0 ? 9 : 12;
        crowdPut(sheet, w, id, base, hip, r1);
        crowdPut(sheet, w, id, base + 1, knee, r2);
        crowdPut(sheet, w, id, base + 2, ankle, r3);
    }
    ArmyGrip tool = armyRight(s, b, drift, true), left = armyLeft(s, b, drift), right;
    if (idle > 0.001 && (s.style < 2.5 || s.style > 5.5)) {
        bool heavy = s.style > 5.5;
        float down = smoothstep(0.42, 0.38, s.h2), hang = smoothstep(0.66, 0.70, s.h2);
        left.at = mix(left.at, float3(-0.23, heavy ? 0.97 : 0.84, -0.32) + drift, down * idle);
        left.turn = left.turn * armyTurn(float3(0.10, 0.10, 0.05 * (s.h3 - 0.5)) * down * idle);
        left.at = mix(left.at, float3(-0.37, 0.96, -0.10) + drift, hang * idle);
        left.turn = left.turn * armyTurn(float3(0.05, 0.95, 0.10) * hang * idle);
        float lean = smoothstep(0.52, 0.58, s.h3) * (s.style < 0.5 || heavy ? 1.0 : 0.0) * idle;
        tool.at = mix(tool.at, float3(0.17, 1.24, -0.30) + drift, lean);
        tool.turn = tool.turn * armyTurn(float3(0.10, 0.0, 0.06) * lean);
    }
    float3 loose = float3(0.0);
    float rested = archer ? idle : 0.0;
    if (rested > 0.001) {
        float3 was = float3(-0.45, 0.1, 0.62 + 0.2 * s.h2), now = was, at = float3(-0.13, 1.0 + 0.04 * s.h1, -0.3);
        loose = s.h3 < 0.5 ? float3(0.29, 0.82, -0.06) : float3(0.27, 0.99, -0.12);
        if (s.h2 < 0.3) { at = float3(-0.31, 0.70 + 0.03 * s.h1, -0.16 - 0.06 * s.h3); now = float3(0.03, 0.2 + 0.5 * s.h1, 0.10 * (s.h3 - 0.3)); loose = float3(0.31, 0.81, -0.03 - 0.05 * s.h1); }
        else if (s.h2 < 0.52) { at = float3(-0.05, 0.72, -0.35); now = float3(0.13, 0.1 * s.h1, 0.06 * (s.h3 - 0.5)); loose = float3(0.05, 0.93, -0.33); }
        else if (s.h2 < 0.76) { at = float3(-0.35, 0.81 + 0.04 * s.h1, -0.03); now = float3(-1.2 - 0.25 * s.h3, 0.1, 0.1); loose = s.h1 < 0.5 ? float3(0.09, 1.17, -0.21) : float3(0.31, 0.80, -0.02); }
        left.at = mix(left.at, at + drift, rested);
        left.turn = left.turn * transpose(armyTurn(was)) * armyTurn(mix(was, now, rested));
    }
    float guard0 = m.arm.w * (archer ? 0.0 : 1.0);
    left.at = mix(left.at, float3(-0.1, 1.31, -0.4) + drift, guard0);
    if (m.body.w > 0.001 && bound < 0.999) {
        left.at = mix(left.at, float3(-0.2, 1.22, -0.52) + drift, m.body.w);
    }
    if (m.more.z > 0.001) {
        tool.at = mix(tool.at, float3(0.34, 1.72 + 0.07 * sin(s.time * 6.0), -0.1) + drift, m.more.z);
        tool.turn = armyRX(0.1 * sin(s.time * 6.0)) * tool.turn;
    }
    right = armyRight(s, b, drift, false);
    ArmyGrip nock = armyNock(b, left);
    if (archer) {
        right = nock;
        right.at += right.turn * float3(0.0, 0.0, 0.47 * b.loose);
        right.at = mix(right.at, float3(0.2, 1.52, 0.17) + drift, b.fetch);
        right.at = mix(right.at, float3(0.3, 0.98, -0.1 - 0.12 * sin(m.legs.x * 6.2831853) * s.move) + drift, (1.0 - s.fight) * 0.85);
        right.at = mix(right.at, loose + drift, rested);
        right.at = mix(right.at, float3(0.4, 1.2, -0.1) + drift, armyEase(0.0, 0.4, s.fall));
    } else if (s.fall < 0.1) { right = tool; }
    if (m.more.y > 0.001) {
        float l = fract(m.legs.x), r = fract(m.legs.x + 0.5);
        left.at = mix(left.at, float3(-0.17, 1.35 + 0.34 * abs(l * 2.0 - 1.0), -0.33), m.more.y);
        right.at = mix(right.at, float3(0.17, 1.35 + 0.34 * abs(r * 2.0 - 1.0), -0.33), m.more.y);
        tool.at = mix(tool.at, float3(0.12, 1.1, 0.2) + drift, m.more.y);
    }
    if (m.pose.x > 0.001) { left.at = mix(left.at, float3(-0.2, 0.62, -0.5), m.pose.x); if (!archer) { right.at = mix(right.at, float3(0.2, 0.6, -0.5), m.pose.x); } }
    float3 leftArm = o.rib + o.ribTurn * float3(-0.185 * s.frame.z, 0.345, 0.0), rightArm = o.rib + o.ribTurn * float3(0.185 * s.frame.z, 0.345, 0.0);
    if (bound > 0.001) {
        float3x3 home = transpose(w.turn);
        float3 l = home * (hold.left.xyz - w.at) / w.build, r = home * (hold.right.xyz - w.at) / w.build;
        left.turn = crowdGrip(left.turn, l, home * hold.leftAlong.xyz, leftArm, bound);
        right.turn = crowdGrip(right.turn, r, home * hold.rightAlong.xyz, rightArm, bound);
        left.at = mix(left.at, l, bound);
        right.at = mix(right.at, r, bound);
    }
    float full = 1.0 - bare;
    crowdPut(sheet, w, id, 15, tool.at, tool.turn * full);
    crowdPut(sheet, w, id, 5, left.at, left.turn);
    crowdPut(sheet, w, id, 16, left.at, left.turn * full);
    crowdPut(sheet, w, id, 18, nock.at, b.shown < 0.5 || s.fight < 0.2 ? float3x3(0.0) : nock.turn * full);
    crowdPut(sheet, w, id, 19, nock.at, nock.turn * full);
    crowdPut(sheet, w, id, 8, right.at, right.turn);
    for (int i = 0; i < 2; i++) {
        float side = i == 0 ? -1.0 : 1.0;
        ArmyGrip g = i == 0 ? left : right;
        float3 shoulder = i == 0 ? leftArm : rightArm;
        float3 wrist = g.at + g.turn * float3(side * 0.022, -0.022, 0.082);
        float3 pole = float3(side * 0.55, -0.75, 0.6);
        if (i == 1) {
            if (archer) { pole = mix(pole, float3(0.5, 0.45, 0.7), max(b.aim, b.fetch)); }
            pole = mix(pole, float3(0.9, -0.2, 0.5), b.wind);
        }
        float3 elbow; float3x3 r1, r2;
        armyReach(shoulder, wrist, pole, 0.285 * s.frame.y, 0.255 * s.frame.y, 1.0, elbow, r1, r2);
        crowdPut(sheet, w, id, i == 0 ? 3 : 6, shoulder, r1);
        crowdPut(sheet, w, id, i == 0 ? 4 : 7, elbow, r2);
    }
    sheet.write(float4(b.draw, b.loose, s.move, s.style), uint2(60, id));
    sheet.write(s.frame, uint2(61, id));
    sheet.write(s.bulk, uint2(62, id));
    sheet.write(float4(s.h1, s.h2, s.h3, float(c.code.z >> 4)), uint2(63, id));
    float3 breeze = transpose(yaw) * float3(c.air.x, 0.0, c.air.y);
    sheet.write(float4(breeze.x, breeze.z, s.time, s.id), uint2(64, id));
    sheet.write(float4(mix(0.68, 1.22, armyHash(s.id + 31.0)), mix(0.02, 0.28, armyHash(s.id + 47.0)), mix(0.7, 1.12, armyHash(s.id + 59.0)), mix(0.65, 1.45, armyHash(s.id + 71.0))), uint2(65, id));
}
"""

private func crowdMotion(_ stride: Int, _ level: Int) -> String { """
#pragma declaration
struct ArmyActor { float id; float style; float move; float fight; float gait; float time; float fall; float front; float h1; float h2; float h3; float beat; float swing; float4 frame; float4 bulk; };
static float armyHash(float n) { return fract(sin(n * 127.1 + 11.7) * 43758.5453); }
static float armyEase(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
static float armyStature(float4 lens, float3 at, float size) { return 1.9 * size * lens.w / max(length(at - lens.xyz), 0.05); }
static float2 armyBand(float tall, float low, float high) {
    return float2(low <= 0.0 ? 1.0 : smoothstep(low, low * 1.22, tall), high > 9000.0 ? 0.0 : smoothstep(high, high * 1.22, tall));
}
static float3x3 armyRX(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1, 0, 0), float3(0, c, s), float3(0, -s, c)); }
static float3x3 armyRY(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
static float3x3 armyRZ(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, s, 0), float3(-s, c, 0), float3(0, 0, 1)); }
static float2 armyLee(float2 wind) {
    float speed = length(wind);
    float2 way = mix(float2(1.0, 0.05), wind / max(speed, 0.01), saturate(speed * 1.2));
    return way / max(length(way), 0.001);
}
static float3 armyFlow(ArmyActor s, float3 p, float w, bool flag, float2 wind, thread float3 &n) {
    float force = saturate(length(wind) / 5.0);
    float wave = s.time * (flag ? 6.4 : 2.6 + 1.6 * s.move) + s.h1 * 6.28 - w * (flag ? 7.0 : 4.6) + p.x * (flag ? 0.0 : 9.0);
    if (flag) {
        float2 way = armyLee(wind);
        p.z += w * (0.13 * sin(wave) + 0.05 * sin(wave * 1.9 + p.y * 5.0)) * (0.35 + 0.75 * force);
        p.y += w * w * (0.03 * sin(wave * 0.6) - 0.05 - 0.75 * (1.0 - force) * (1.0 - force));
        n = normalize(n + float3(cos(wave) * 0.75 * w * sign(n.z), 0.0, 0.0));
        p.x *= 1.0 - 0.35 * w * (1.0 - force) * (1.0 - force);
        p.xz = way * p.x + float2(-way.y, way.x) * p.z;
        n.xz = way * n.x + float2(-way.y, way.x) * n.z;
    } else {
        float lift = w * w * (0.09 * s.move + 0.03);
        p.z += lift + w * 0.03 * sin(wave) * (0.3 + s.move + force);
        p.x += w * w * clamp(wind.x * 0.028, -0.2, 0.2);
        p.z += w * w * clamp(wind.y * 0.028, -0.05, 0.25);
        p.y += lift * 0.25;
        n = normalize(n + float3(0.0, cos(wave) * 0.2 * w * sign(n.z), 0.0));
    }
    return p;
}
static void armyFall(float fall, float h, float size, thread float3 &p, thread float3 &n) {
    float f = saturate((fall - 0.12) / 0.62);
    float e = f * f;
    float after = saturate((fall - 0.74) / 0.26);
    e -= 0.045 * sin(after * 3.14159) * (1.0 - after);
    float angle = 1.5 * e;
    float way = h < 0.55 ? 3.1416 + (h - 0.27) * 2.6 : (h - 0.77) * 5.0;
    float3 axis = float3(cos(way), 0.0, sin(way));
    float c = cos(angle), t = sin(angle);
    p = p * c + cross(axis, p) * -t + axis * dot(axis, p) * (1.0 - c);
    n = n * c + cross(axis, n) * -t + axis * dot(axis, n) * (1.0 - c);
    p.y += 0.1 * size * e;
    p.y = mix(p.y, max(p.y, 0.012 + 0.12 * max(0.0, p.y)), e);
    p.y -= max(0.0, fall - 1.0) * 0.36;
}

static float3 armyLocal(int bone, float3 p, float4 frame, float4 bulk, float h1, float h2, float h3) {
    if (bone == 0) { p.y -= 0.96; p.xz *= mix(bulk.x, max(bulk.x, 1.02), smoothstep(0.0, -0.12, p.y)); if (p.y < 0.0) { p.y *= frame.x; } return p; }
    if (bone == 1) { p -= float3(0.0, 1.08, 0.01); p.xz *= float2(mix(bulk.x, frame.z, smoothstep(0.1, 0.3, p.y)), bulk.x); return p; }
    if (bone == 2) { return (p - float3(0.0, 1.49, 0.015)) * bulk.z * float3(0.96 + 0.08 * h1, 0.97 + 0.06 * h2, 0.97 + 0.06 * h3); }
    if (bone >= 9 && bone <= 14) {
        float side = bone < 12 ? -1.0 : 1.0;
        int link = bone < 12 ? bone - 9 : bone - 12;
        if (link == 0) { return (p - float3(side * 0.092, 0.93, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        if (link == 1) { return (p - float3(side * 0.092, 0.505, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        return (p - float3(side * 0.092, 0.085, 0.02)) * float3(mix(1.0, bulk.y, 0.7), 1.0, mix(1.0, bulk.y, 0.4));
    }
    if (bone == 3 || bone == 6) { return (p - float3(bone == 3 ? -0.185 : 0.185, 1.425, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 4 || bone == 7) { return (p - float3(bone == 4 ? -0.185 : 0.185, 1.14, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 15 && p.y < 0.0) { p.y *= 1.0 - 0.95 * (1.0 - min(1.0, frame.x)) - 0.3 * max(0.0, frame.y - 1.0); }
    return p;
}
\(CampGlow.shader)
#pragma arguments
texture2d<uint> crowdMesh;
texture2d<float> crowdSlots;
texture2d<float> armyBones;
texture2d<float> campLight;
#pragma varyings
float3 armyRest;
float4 armyKind;
float4 armyTone;
float4 armyWorn;
float2 armyUV;
float2 armyFade;
float4 armyWarm;
#pragma body
uint crowdV = uint(_geometry.position.x + 0.5);
uint crowdSlot = crowdV / \(stride)u;
crowdV -= crowdSlot * \(stride)u;
float4 crowdWho = crowdSlots.read(uint2(crowdSlot, \(level)u));
uint crowdId = uint(crowdWho.x + 0.5);
crowdV += uint(crowdWho.y + 0.5);
uint4 crowdA = crowdMesh.read(uint2((crowdV % 4096u) * 2u, crowdV / 4096u)), crowdB = crowdMesh.read(uint2((crowdV % 4096u) * 2u + 1u, crowdV / 4096u));
float3 armyP = float3(as_type<float>(crowdA.x), as_type<float>(crowdA.y), as_type<float>(crowdA.z));
float4 crowdN = unpack_snorm4x8_to_float(crowdA.w);
float3 armyN = normalize(crowdN.xyz + float3(0.0, 1e-5, 0.0));
int armyCode = int(crowdB.z & 0xFFFFu);
float armyBlendWeight = float(crowdB.z >> 16u) / 65535.0;
int armyFirst = armyCode % 24;
int armySecond = (armyCode / 24) % 24;
float4 crowdH = armyBones.read(uint2(63, crowdId)), crowdS = armyBones.read(uint2(64, crowdId));
out.armyRest = armyP;
out.armyUV = unpack_snorm2x16_to_float(crowdB.y) * 4.0;
out.armyTone = unpack_unorm4x8_to_float(crowdB.x);
out.armyKind = float4(float(armyCode / 576), crowdS.w, crowdN.w, crowdH.w);
out.armyWorn = armyBones.read(uint2(65, crowdId));
bool crowdOnly = crowdWho.w > 1.5;
float crowdBlend = crowdOnly ? 1.0 : crowdWho.z;
out.armyFade = crowdBlend >= 0.0 ? float2(crowdBlend, 0.0) : float2(1.0, 1.0 + crowdBlend);
if (crowdOnly && abs(scn_frame.projectionTransform[2][3]) > 0.5) {
    armyP = float3(0.0, -900.0, 0.0);
} else {
    float4 crowdFrame = armyBones.read(uint2(61, crowdId)), crowdBulk = armyBones.read(uint2(62, crowdId)), crowdW = armyBones.read(uint2(60, crowdId));
    if (armyFirst == 16 && abs(crowdW.w - 3.0) < 0.5) {
        float bend = armyP.y / 0.62;
        armyP.z += (0.15 * crowdW.x + 0.012 * sin(scn_frame.time * 60.0) * crowdW.y) * bend * bend;
        armyP.y *= 1.0 - 0.09 * crowdW.x * bend * bend;
    }
    if (armySecond == 17) {
        ArmyActor crowdActor;
        crowdActor.time = crowdS.z; crowdActor.move = crowdW.z; crowdActor.h1 = crowdH.x;
        armyP = armyFlow(crowdActor, armyP, armyBlendWeight, armyFirst == 15, crowdS.xy, armyN);
        armyBlendWeight = 0.0;
    }
    float4 b0 = armyBones.read(uint2(armyFirst * 3, crowdId)), b1 = armyBones.read(uint2(armyFirst * 3 + 1, crowdId)), b2 = armyBones.read(uint2(armyFirst * 3 + 2, crowdId));
    float3 l = armyLocal(armyFirst, armyP, crowdFrame, crowdBulk, crowdH.x, crowdH.y, crowdH.z);
    float3 q = float3(b0.w, b1.w, b2.w) + b0.xyz * l.x + b1.xyz * l.y + b2.xyz * l.z;
    float3 m = b0.xyz * armyN.x + b1.xyz * armyN.y + b2.xyz * armyN.z;
    if (armyBlendWeight > 0.001) {
        b0 = armyBones.read(uint2(armySecond * 3, crowdId)); b1 = armyBones.read(uint2(armySecond * 3 + 1, crowdId)); b2 = armyBones.read(uint2(armySecond * 3 + 2, crowdId));
        l = armyLocal(armySecond, armyP, crowdFrame, crowdBulk, crowdH.x, crowdH.y, crowdH.z);
        q = mix(q, float3(b0.w, b1.w, b2.w) + b0.xyz * l.x + b1.xyz * l.y + b2.xyz * l.z, armyBlendWeight);
        m = mix(m, b0.xyz * armyN.x + b1.xyz * armyN.y + b2.xyz * armyN.z, armyBlendWeight);
    }
    armyP = q;
    armyN = normalize(m + float3(0.0, 1e-6, 0.0));
}
float4 crowdSlide = crowdSlots.read(uint2(crowdSlot, \(level)u + 4u));
armyP += crowdSlide.xyz;
float3 crowdGlow = campFirelight(campLight, armyP, armyN, scn_frame.time);
out.armyWarm = float4(crowdGlow / (1.0 + 0.45 * max(crowdGlow.x, max(crowdGlow.y, crowdGlow.z))), crowdSlide.w);
_geometry.position = float4(armyP, 1.0);
_geometry.normal = armyN;
""" }

private func crowdFarMotion(_ stride: Int, _ level: Int) -> String { """
#pragma declaration
struct ArmyActor { float id; float style; float move; float fight; float gait; float time; float fall; float front; float h1; float h2; float h3; float beat; float swing; float4 frame; float4 bulk; };
static float armyHash(float n) { return fract(sin(n * 127.1 + 11.7) * 43758.5453); }
static float armyEase(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
static float armyStature(float4 lens, float3 at, float size) { return 1.9 * size * lens.w / max(length(at - lens.xyz), 0.05); }
static float2 armyBand(float tall, float low, float high) {
    return float2(low <= 0.0 ? 1.0 : smoothstep(low, low * 1.22, tall), high > 9000.0 ? 0.0 : smoothstep(high, high * 1.22, tall));
}
static float3x3 armyRX(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1, 0, 0), float3(0, c, s), float3(0, -s, c)); }
static float3x3 armyRY(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
static float3x3 armyRZ(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, s, 0), float3(-s, c, 0), float3(0, 0, 1)); }
static float2 armyLee(float2 wind) {
    float speed = length(wind);
    float2 way = mix(float2(1.0, 0.05), wind / max(speed, 0.01), saturate(speed * 1.2));
    return way / max(length(way), 0.001);
}
static float3 armyFlow(ArmyActor s, float3 p, float w, bool flag, float2 wind, thread float3 &n) {
    float force = saturate(length(wind) / 5.0);
    float wave = s.time * (flag ? 6.4 : 2.6 + 1.6 * s.move) + s.h1 * 6.28 - w * (flag ? 7.0 : 4.6) + p.x * (flag ? 0.0 : 9.0);
    if (flag) {
        float2 way = armyLee(wind);
        p.z += w * (0.13 * sin(wave) + 0.05 * sin(wave * 1.9 + p.y * 5.0)) * (0.35 + 0.75 * force);
        p.y += w * w * (0.03 * sin(wave * 0.6) - 0.05 - 0.75 * (1.0 - force) * (1.0 - force));
        n = normalize(n + float3(cos(wave) * 0.75 * w * sign(n.z), 0.0, 0.0));
        p.x *= 1.0 - 0.35 * w * (1.0 - force) * (1.0 - force);
        p.xz = way * p.x + float2(-way.y, way.x) * p.z;
        n.xz = way * n.x + float2(-way.y, way.x) * n.z;
    } else {
        float lift = w * w * (0.09 * s.move + 0.03);
        p.z += lift + w * 0.03 * sin(wave) * (0.3 + s.move + force);
        p.x += w * w * clamp(wind.x * 0.028, -0.2, 0.2);
        p.z += w * w * clamp(wind.y * 0.028, -0.05, 0.25);
        p.y += lift * 0.25;
        n = normalize(n + float3(0.0, cos(wave) * 0.2 * w * sign(n.z), 0.0));
    }
    return p;
}
static void armyFall(float fall, float h, float size, thread float3 &p, thread float3 &n) {
    float f = saturate((fall - 0.12) / 0.62);
    float e = f * f;
    float after = saturate((fall - 0.74) / 0.26);
    e -= 0.045 * sin(after * 3.14159) * (1.0 - after);
    float angle = 1.5 * e;
    float way = h < 0.55 ? 3.1416 + (h - 0.27) * 2.6 : (h - 0.77) * 5.0;
    float3 axis = float3(cos(way), 0.0, sin(way));
    float c = cos(angle), t = sin(angle);
    p = p * c + cross(axis, p) * -t + axis * dot(axis, p) * (1.0 - c);
    n = n * c + cross(axis, n) * -t + axis * dot(axis, n) * (1.0 - c);
    p.y += 0.1 * size * e;
    p.y = mix(p.y, max(p.y, 0.012 + 0.12 * max(0.0, p.y)), e);
    p.y -= max(0.0, fall - 1.0) * 0.36;
}

static float3 armyLocal(int bone, float3 p, float4 frame, float4 bulk, float h1, float h2, float h3) {
    if (bone == 0) { p.y -= 0.96; p.xz *= mix(bulk.x, max(bulk.x, 1.02), smoothstep(0.0, -0.12, p.y)); if (p.y < 0.0) { p.y *= frame.x; } return p; }
    if (bone == 1) { p -= float3(0.0, 1.08, 0.01); p.xz *= float2(mix(bulk.x, frame.z, smoothstep(0.1, 0.3, p.y)), bulk.x); return p; }
    if (bone == 2) { return (p - float3(0.0, 1.49, 0.015)) * bulk.z * float3(0.96 + 0.08 * h1, 0.97 + 0.06 * h2, 0.97 + 0.06 * h3); }
    if (bone >= 9 && bone <= 14) {
        float side = bone < 12 ? -1.0 : 1.0;
        int link = bone < 12 ? bone - 9 : bone - 12;
        if (link == 0) { return (p - float3(side * 0.092, 0.93, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        if (link == 1) { return (p - float3(side * 0.092, 0.505, 0.0)) * float3(bulk.y, frame.x, bulk.y); }
        return (p - float3(side * 0.092, 0.085, 0.02)) * float3(mix(1.0, bulk.y, 0.7), 1.0, mix(1.0, bulk.y, 0.4));
    }
    if (bone == 3 || bone == 6) { return (p - float3(bone == 3 ? -0.185 : 0.185, 1.425, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 4 || bone == 7) { return (p - float3(bone == 4 ? -0.185 : 0.185, 1.14, 0.01)) * float3(bulk.y, frame.y, bulk.y); }
    if (bone == 15 && p.y < 0.0) { p.y *= 1.0 - 0.95 * (1.0 - min(1.0, frame.x)) - 0.3 * max(0.0, frame.y - 1.0); }
    return p;
}
\(CampGlow.shader)
static float armyRand(float n) { return fract(sin(n * 91.7 + 3.1) * 43758.5453); }
static float3 armyMainTone(bool ember) { return ember ? float3(\(armyShade(0x693A32))) : float3(\(armyShade(0x36565C))); }
static float3 armyDeepTone(bool ember) { return ember ? float3(\(armyShade(0x41292A))) : float3(\(armyShade(0x26383F))); }
static float3 armyDress(float id, bool ember, int kind, float3 base) {
    if (kind == 9) { return base * 1.25; }
    if (kind == 15) {
        float t = armyRand(id * 4.3 + 17.0), g = armyRand(id * 5.9 + 23.0);
        return mix(mix(float3(0.075, 0.050, 0.032), float3(0.215, 0.180, 0.135), t), float3(0.13, 0.13, 0.12) * (0.6 + 0.9 * t), 0.35 * g);
    }
    float n = kind == 14 ? id + 43.0 : id, a = armyRand(n * 2.3 + 11.0), b = armyRand(n * 3.1 + 5.0);
    float3 c;
    if (a < 0.25) { c = ember ? (b < 0.5 ? float3(0.24, 0.08, 0.055) : float3(0.15, 0.02, 0.02)) : (b < 0.5 ? float3(0.04, 0.085, 0.17) : float3(0.20, 0.24, 0.25)); }
    else {
        c = b < 0.2 ? float3(0.42, 0.39, 0.33) : (b < 0.4 ? float3(0.32, 0.27, 0.21) : (b < 0.6 ? float3(0.20, 0.17, 0.13) : (b < 0.8 ? float3(0.10, 0.085, 0.065) : float3(0.035, 0.033, 0.030))));
        c *= ember ? float3(1.06, 0.95, 0.86) : float3(0.92, 1.0, 1.08);
    }
    return c * clamp(dot(base, float3(0.2126, 0.7152, 0.0722)) / 0.055, 0.45, 1.7);
}
static float3 armyHide(float code) {
    float folk = floor(code / 4.0 + 0.01), k = code - folk * 4.0;
    if (folk < 0.5 || folk > 4.5) { return k < 0.5 ? float3(0.50, 0.29, 0.195) : (k < 1.5 ? float3(0.32, 0.165, 0.095) : (k < 2.5 ? float3(0.135, 0.066, 0.04) : float3(0.42, 0.235, 0.15))); }
    if (folk < 1.5) { return k < 0.5 ? float3(0.52, 0.34, 0.255) : (k < 1.5 ? float3(0.40, 0.245, 0.165) : (k < 2.5 ? float3(0.21, 0.115, 0.075) : float3(0.47, 0.32, 0.255))); }
    if (folk < 2.5) { return k < 0.5 ? float3(0.48, 0.25, 0.165) : (k < 1.5 ? float3(0.35, 0.17, 0.10) : (k < 2.5 ? float3(0.17, 0.082, 0.05) : float3(0.44, 0.21, 0.14))); }
    if (folk < 3.5) { return k < 0.5 ? float3(0.135, 0.125, 0.112) : (k < 1.5 ? float3(0.155, 0.105, 0.075) : (k < 2.5 ? float3(0.075, 0.072, 0.070) : float3(0.19, 0.155, 0.115))); }
    return k < 0.5 ? float3(0.25, 0.20, 0.095) : (k < 1.5 ? float3(0.19, 0.17, 0.10) : (k < 2.5 ? float3(0.27, 0.165, 0.09) : float3(0.15, 0.145, 0.09)));
}

#pragma arguments
texture2d<uint> crowdMesh;
texture2d<float> crowdSlots;
texture2d<float> armyBones;
texture2d<float> campLight;
#pragma varyings
float4 armyPaint;
float4 armyGloss;
float2 armyFade;
float4 armyWarm;
#pragma body
uint crowdV = uint(_geometry.position.x + 0.5);
uint crowdSlot = crowdV / \(stride)u;
crowdV -= crowdSlot * \(stride)u;
float4 crowdWho = crowdSlots.read(uint2(crowdSlot, \(level)u));
uint crowdId = uint(crowdWho.x + 0.5);
crowdV += uint(crowdWho.y + 0.5);
uint4 crowdA = crowdMesh.read(uint2((crowdV % 4096u) * 2u, crowdV / 4096u)), crowdB = crowdMesh.read(uint2((crowdV % 4096u) * 2u + 1u, crowdV / 4096u));
float3 armyP = float3(as_type<float>(crowdA.x), as_type<float>(crowdA.y), as_type<float>(crowdA.z));
float4 crowdN = unpack_snorm4x8_to_float(crowdA.w);
float3 armyN = normalize(crowdN.xyz + float3(0.0, 1e-5, 0.0));
int armyCode = int(crowdB.z & 0xFFFFu);
float armyBlendWeight = float(crowdB.z >> 16u) / 65535.0;
int armyFirst = armyCode % 24;
int armySecond = (armyCode / 24) % 24;
float4 crowdH = armyBones.read(uint2(63, crowdId)), crowdS = armyBones.read(uint2(64, crowdId));
float3 farRest = armyP;
float2 farUV = unpack_snorm2x16_to_float(crowdB.y) * 4.0;
float4 farTone = unpack_unorm4x8_to_float(crowdB.x);
float4 farKind = float4(float(armyCode / 576), crowdS.w, crowdN.w, crowdH.w);
float4 farWorn = armyBones.read(uint2(65, crowdId));
bool crowdOnly = crowdWho.w > 1.5;
float crowdBlend = crowdOnly ? 1.0 : crowdWho.z;
out.armyFade = crowdBlend >= 0.0 ? float2(crowdBlend, 0.0) : float2(1.0, 1.0 + crowdBlend);
if (crowdOnly && abs(scn_frame.projectionTransform[2][3]) > 0.5) {
    armyP = float3(0.0, -900.0, 0.0);
} else {
    float4 crowdFrame = armyBones.read(uint2(61, crowdId)), crowdBulk = armyBones.read(uint2(62, crowdId)), crowdW = armyBones.read(uint2(60, crowdId));
    if (armyFirst == 16 && abs(crowdW.w - 3.0) < 0.5) {
        float bend = armyP.y / 0.62;
        armyP.z += (0.15 * crowdW.x + 0.012 * sin(scn_frame.time * 60.0) * crowdW.y) * bend * bend;
        armyP.y *= 1.0 - 0.09 * crowdW.x * bend * bend;
    }
    if (armySecond == 17) {
        ArmyActor crowdActor;
        crowdActor.time = crowdS.z; crowdActor.move = crowdW.z; crowdActor.h1 = crowdH.x;
        armyP = armyFlow(crowdActor, armyP, armyBlendWeight, armyFirst == 15, crowdS.xy, armyN);
        armyBlendWeight = 0.0;
    }
    float4 b0 = armyBones.read(uint2(armyFirst * 3, crowdId)), b1 = armyBones.read(uint2(armyFirst * 3 + 1, crowdId)), b2 = armyBones.read(uint2(armyFirst * 3 + 2, crowdId));
    float3 l = armyLocal(armyFirst, armyP, crowdFrame, crowdBulk, crowdH.x, crowdH.y, crowdH.z);
    float3 q = float3(b0.w, b1.w, b2.w) + b0.xyz * l.x + b1.xyz * l.y + b2.xyz * l.z;
    float3 m = b0.xyz * armyN.x + b1.xyz * armyN.y + b2.xyz * armyN.z;
    if (armyBlendWeight > 0.001) {
        b0 = armyBones.read(uint2(armySecond * 3, crowdId)); b1 = armyBones.read(uint2(armySecond * 3 + 1, crowdId)); b2 = armyBones.read(uint2(armySecond * 3 + 2, crowdId));
        l = armyLocal(armySecond, armyP, crowdFrame, crowdBulk, crowdH.x, crowdH.y, crowdH.z);
        q = mix(q, float3(b0.w, b1.w, b2.w) + b0.xyz * l.x + b1.xyz * l.y + b2.xyz * l.z, armyBlendWeight);
        m = mix(m, b0.xyz * armyN.x + b1.xyz * armyN.y + b2.xyz * armyN.z, armyBlendWeight);
    }
    armyP = q;
    armyN = normalize(m + float3(0.0, 1e-6, 0.0));
}
float4 crowdSlide = crowdSlots.read(uint2(crowdSlot, \(level)u + 4u));
armyP += crowdSlide.xyz;
float3 crowdGlow = campFirelight(campLight, armyP, armyN, scn_frame.time);
out.armyWarm = float4(crowdGlow / (1.0 + 0.45 * max(crowdGlow.x, max(crowdGlow.y, crowdGlow.z))), crowdSlide.w);
int armyK = int(farKind.x + 0.5);
float armyI = floor(farKind.y + 0.5), armyFolk = floor(farKind.w / 4.0 + 0.01);
bool ember = armyFolk > 2.5;
float3 armyC = farTone.rgb * farTone.rgb;
float armyAO = farTone.a, armyRough = 0.8, armyMetal = 0.0;
if (armyK == 0 || armyK == 13) {
    armyC = armyHide(farKind.w) * (0.3 + 0.6 * farTone.r);
    if (armyK == 0) { armyC *= 1.0 - 0.45 * smoothstep(0.012, 0.004, abs(farUV.y - 0.0075)) * smoothstep(0.055, 0.04, abs(farUV.x)); }
    armyRough = 0.5;
} else if (armyK == 8) {
    float2 p = farUV;
    float part = ember ? (p.x * p.y > 0.0 ? 1.0 : 0.0) : (abs(p.x) < 0.42 ? 1.0 : 0.0);
    armyC = mix(mix(armyDeepTone(ember), armyMainTone(ember), part) * farWorn.x, float3(0.17, 0.13, 0.09), 0.25 + 0.5 * farWorn.y);
    armyRough = 0.62;
} else if (armyK == 10) {
    armyC = 0.4 * (abs(farUV.y) > 0.64 ? armyDeepTone(ember) : armyMainTone(ember));
} else if (armyK == 3 || armyK == 6 || armyK == 11 || armyK == 4) {
    armyC *= farWorn.z * (armyK == 4 ? 0.7 : 0.95);
    float iron = armyRand(armyI * 2.7 + 19.0);
    armyC *= mix(0.42, 1.05, iron) * 0.95;
    armyMetal = 0.75; armyRough = 0.7 - 0.25 * iron;
} else if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) {
    armyC = mix(armyDress(armyI, ember, armyK, armyC) * farWorn.x, float3(0.17, 0.13, 0.09), farWorn.y) * (1.0 + 0.14 * (float3(armyRand(armyI + 1.0), armyRand(armyI * 1.3 + 7.0), armyRand(armyI * 1.9 + 3.0)) - 0.5)) * 0.85;
} else { armyC *= farWorn.w * 0.85; armyRough = 0.65; }
armyC = mix(armyC, float3(0.05, 0.036, 0.024), 0.55 * smoothstep(0.55, 0.05, farRest.y) * (armyK == 5 || armyK == 8 || armyK == 10 ? 0.0 : 1.0));
if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) { armyC = mix(armyC, float3(0.045, 0.034, 0.023), smoothstep(0.62, 0.04, farRest.y) * clamp(0.15 + 0.9 * 0.5, 0.0, 0.8)); }
float armyPale = dot(armyC, float3(0.2126, 0.7152, 0.0722));
if (armyMetal < 0.1 && armyK != 0 && armyK != 13 && armyPale > 0.07) { armyC *= (0.07 + 0.075 * (1.0 - exp((0.07 - armyPale) / 0.22))) / armyPale; }
out.armyPaint = float4(armyC * mix(0.55, 1.0, armyAO), armyAO);
if (armyK == 4) { armyRough = 0.8; }
out.armyGloss = float4(armyMetal, armyRough, 9.0, 9.0);
if (armyK == 8) {
    float dull = 0.15 + 0.5 * farWorn.y;
    out.armyPaint = float4(float3(0.17, 0.13, 0.09) * dull * mix(0.55, 1.0, armyAO), armyAO);
    out.armyGloss = float4(-farWorn.x * (1.0 - dull) * mix(0.55, 1.0, armyAO), ember ? -armyRough : armyRough, farUV);
}
_geometry.position = float4(armyP, 1.0);
_geometry.normal = armyN;
""" }

private let crowdSurface = """
#pragma arguments
texture2d<float> armyFine;
texture2d<float> armyCoarse;
#pragma declaration
static float armyRand(float n) { return fract(sin(n * 91.7 + 3.1) * 43758.5453); }
static float3 armyMainTone(bool ember) { return ember ? float3(\(armyShade(0x693A32))) : float3(\(armyShade(0x36565C))); }
static float3 armyDeepTone(bool ember) { return ember ? float3(\(armyShade(0x41292A))) : float3(\(armyShade(0x26383F))); }
static float3 armyDress(float id, bool ember, int kind, float3 base) {
    if (kind == 9) { return base * 1.25; }
    if (kind == 15) {
        float t = armyRand(id * 4.3 + 17.0), g = armyRand(id * 5.9 + 23.0);
        return mix(mix(float3(0.075, 0.050, 0.032), float3(0.215, 0.180, 0.135), t), float3(0.13, 0.13, 0.12) * (0.6 + 0.9 * t), 0.35 * g);
    }
    float n = kind == 14 ? id + 43.0 : id, a = armyRand(n * 2.3 + 11.0), b = armyRand(n * 3.1 + 5.0);
    float3 c;
    if (a < 0.25) { c = ember ? (b < 0.5 ? float3(0.24, 0.08, 0.055) : float3(0.15, 0.02, 0.02)) : (b < 0.5 ? float3(0.04, 0.085, 0.17) : float3(0.20, 0.24, 0.25)); }
    else {
        c = b < 0.2 ? float3(0.42, 0.39, 0.33) : (b < 0.4 ? float3(0.32, 0.27, 0.21) : (b < 0.6 ? float3(0.20, 0.17, 0.13) : (b < 0.8 ? float3(0.10, 0.085, 0.065) : float3(0.035, 0.033, 0.030))));
        c *= ember ? float3(1.06, 0.95, 0.86) : float3(0.92, 1.0, 1.08);
    }
    return c * clamp(dot(base, float3(0.2126, 0.7152, 0.0722)) / 0.055, 0.45, 1.7);
}
static float3 armyHide(float code) {
    float folk = floor(code / 4.0 + 0.01), k = code - folk * 4.0;
    if (folk < 0.5 || folk > 4.5) { return k < 0.5 ? float3(0.50, 0.29, 0.195) : (k < 1.5 ? float3(0.32, 0.165, 0.095) : (k < 2.5 ? float3(0.135, 0.066, 0.04) : float3(0.42, 0.235, 0.15))); }
    if (folk < 1.5) { return k < 0.5 ? float3(0.52, 0.34, 0.255) : (k < 1.5 ? float3(0.40, 0.245, 0.165) : (k < 2.5 ? float3(0.21, 0.115, 0.075) : float3(0.47, 0.32, 0.255))); }
    if (folk < 2.5) { return k < 0.5 ? float3(0.48, 0.25, 0.165) : (k < 1.5 ? float3(0.35, 0.17, 0.10) : (k < 2.5 ? float3(0.17, 0.082, 0.05) : float3(0.44, 0.21, 0.14))); }
    if (folk < 3.5) { return k < 0.5 ? float3(0.135, 0.125, 0.112) : (k < 1.5 ? float3(0.155, 0.105, 0.075) : (k < 2.5 ? float3(0.075, 0.072, 0.070) : float3(0.19, 0.155, 0.115))); }
    return k < 0.5 ? float3(0.25, 0.20, 0.095) : (k < 1.5 ? float3(0.19, 0.17, 0.10) : (k < 2.5 ? float3(0.27, 0.165, 0.09) : float3(0.15, 0.145, 0.09)));
}

static float armyLine(float d, float w) { float a = max(fwidth(d), 1e-5); return 1.0 - smoothstep(w - a * 0.7, w + a * 0.7, abs(d)); }
static float armyInside(float d) { float a = max(fwidth(d), 1e-5); return smoothstep(-a * 0.7, a * 0.7, d); }
static float armyMark(float2 p, bool ember) {
    if (ember) {
        float a = min(min(0.62 - abs(p.x) - p.y, p.y - 0.35 + abs(p.x)), 0.66 - abs(p.x));
        float b = min(min(0.12 - abs(p.x) - p.y, p.y + 0.08 + abs(p.x)), 0.66 - abs(p.x));
        return max(armyInside(a), armyInside(b));
    }
    float r = length(p), t = atan2(p.x, p.y) / 0.7853982;
    float k = round(t), da = abs(t - k) * 0.7853982;
    float tip = fmod(abs(k), 2.0) < 0.5 ? 0.78 : 0.62;
    float wide = r < 0.44 ? 0.24 * (r - 0.27) / 0.17 : 0.24 * (tip - r) / (tip - 0.44);
    float ray = armyInside((wide - da) * r);
    float hub = armyInside(0.2 - r) * (1.0 - 0.8 * armyLine(da * r, 0.008) * armyInside(r - 0.05));
    float hoop = armyLine(r - 0.245, 0.014);
    return max(ray, max(hub, hoop));
}
#pragma body
CROWDFADE
constexpr sampler armyTile(filter::linear, mip_filter::linear, address::repeat);
int armyK = int(in.armyKind.x + 0.5);
float armyI = floor(in.armyKind.y + 0.5), armyFolk = floor(in.armyKind.w / 4.0 + 0.01);
bool ember = armyFolk > 2.5;
float3 armyC = in.armyTone.rgb * in.armyTone.rgb;
float armyAO = in.armyTone.a, armyRough = 0.8, armyMetal = 0.0, armyBlur = 0.0;
if (armyK == 0) {
    float armyH1 = armyRand(armyI + 1.0), armyH2 = armyRand(armyI * 1.3 + 7.0), armyH3 = armyRand(armyI * 1.9 + 3.0);
    float armyFleck = 0.5, armyBroad = 0.5;
    float2 f = in.armyUV;
    float folk = floor(in.armyKind.w / 4.0 + 0.01), shade = in.armyKind.w - folk * 4.0;
    float3 tone = armyHide(in.armyKind.w);
    float3 hairTone = mix(float3(0.018, 0.013, 0.01), mix(float3(0.11, 0.055, 0.025), float3(0.16, 0.15, 0.14), step(0.8, armyH3)), step(0.45, armyH2) * step(shade, 0.9 + 3.0 * step(2.5, shade)));
    float3 c = tone * (0.86 + 0.28 * armyFleck);
    float ax = abs(f.x);
    c = mix(c, c * float3(1.18, 0.8, 0.74), 0.6 * exp(-dot(float2(ax - 0.042, f.y + 0.022) / 0.02, float2(ax - 0.042, f.y + 0.022) / 0.02)) + 0.5 * exp(-dot(float2(f.x, f.y + 0.028) / 0.012, float2(f.x, f.y + 0.028) / 0.012)));
    float gob = folk > 0.5 && folk < 1.5 ? 1.0 : 0.0, mouth = 0.0245 + gob * (0.0085 + 0.004 * armyH1), bent = gob * (armyH2 - 0.5) * 0.16 * f.x;
    float lipShape = (0.0075 - 0.0025 * gob) * (1.0 - pow(ax / mouth, 2.0));
    float lips = armyInside(lipShape - abs(f.y + bent + 0.0605)) * armyInside(mouth - ax);
    c = mix(c, c * float3(0.86, 0.5, 0.47), lips * 0.75);
    c *= 1.0 - 0.75 * armyLine(f.y + bent + 0.0605 - 0.0015 * cos(ax * 150.0) * (1.0 - gob) + gob * 0.10 * ax, 0.0013 + 0.0006 * gob) * armyInside(mouth + 0.0015 - ax);
    c *= 1.0 - 0.85 * smoothstep(0.0042, 0.0022, length((float2(ax - 0.0078, f.y + 0.0365)) * float2(1.0, 1.4)));
    float2 e = float2(ax - 0.0305, f.y - 0.0075);
    float lid = (0.0056 - 0.0014 * gob) * (1.0 - pow(e.x / (0.0145 - 0.0022 * gob), 2.0));
    if (gob > 0.5) { c *= 1.0 - 0.45 * exp(-dot(e / float2(0.019, 0.013), e / float2(0.019, 0.013))); }
    float blink = step(0.975, fract(scn_frame.time * (0.19 + 0.1 * armyH1) + armyH2));
    float open = armyInside(min(lid * (0.9 - 0.25 * armyH1) - e.y, e.y + lid * 0.72)) * (1.0 - saturate(blink));
    c *= 1.0 - 0.42 * exp(-dot(e / float2(0.02, 0.0115), e / float2(0.02, 0.0115)));
    float gaze = 0.0025 * sin(floor(scn_frame.time * 0.6 + armyH3 * 9.0) * 2.4 + armyI);
    float2 g = float2(f.x - sign(f.x) * 0.0305 - gaze, e.y - 0.0003);
    float iris = armyInside(0.0056 - length(g)), pupil = armyInside(0.0024 - length(g));
    float3 irisTone = armyH1 < 0.55 ? float3(0.05, 0.024, 0.011) : (armyH1 < 0.8 ? float3(0.07, 0.11, 0.13) : float3(0.055, 0.07, 0.035));
    if (folk > 2.5 && folk < 4.5) { irisTone = folk < 3.5 ? float3(0.22, 0.09, 0.02) : float3(0.30, 0.21, 0.03); }
    else if (folk > 0.5 && folk < 1.5) { irisTone = armyH1 < 0.5 ? float3(0.09, 0.14, 0.13) : float3(0.12, 0.10, 0.045); }
    float3 eye = mix(float3(0.42, 0.37, 0.34) * smoothstep(0.017, 0.008, abs(e.x)), irisTone, iris) * (1.0 - 0.9 * pupil);
    c = mix(c, eye, open);
    c *= 1.0 - 0.8 * armyLine(e.y - lid * (0.9 - 0.25 * armyH1), 0.0011) * armyInside(0.0155 - abs(e.x));
    float arch = 0.0265 - gob * (0.0095 - 0.20 * (ax - 0.012) - 0.0035 * (f.x > 0.0 ? armyH1 : armyH2)) + 0.0045 * sin((ax - 0.012) * 62.0) - 0.0025 * armyH3;
    float brow = smoothstep(0.0046, 0.002, abs(f.y - arch)) * smoothstep(0.010, 0.017, ax) * smoothstep(0.054, 0.042, ax);
    c = mix(c, hairTone, brow * (0.6 + 0.35 * armyFleck));
    float jaw = smoothstep(-0.028, -0.05, f.y - 0.5 * max(0.0, ax - 0.03)) * (1.0 - lips);
    c = mix(c, hairTone * 1.4 + c * 0.25, jaw * (folk > 0.5 && (folk < 1.5 || (folk > 2.5 && folk < 4.5)) ? 0.0 : 0.12 + 0.42 * armyH2) * (0.6 + 0.6 * armyFleck));
    if (folk > 2.5 && folk < 4.5) {
        float blotch = smoothstep(0.45, 0.7, armyBroad);
        c *= 1.0 - 0.38 * blotch;
        float scar = armyLine(f.x * (armyH1 > 0.5 ? 1.0 : -1.0) * 0.8 + f.y * 0.6 - 0.02 - 0.03 * armyH2, 0.0016) * step(0.55, armyH3) * step(-0.05, f.y);
        c = mix(c, c * 1.5 + float3(0.05, 0.02, 0.015), scar * 0.7);
    }
    if (folk > 4.5 && armyH1 > 0.35) {
        float band = armyH2 < 0.4 ? armyInside(0.013 - abs(f.y - 0.006)) : (armyH2 < 0.7 ? armyInside(0.006 - abs(ax - 0.034)) * step(f.y, -0.004) : armyInside(-f.y - 0.045 + 0.4 * ax));
        c = mix(c, armyH3 < 0.6 ? float3(0.022, 0.021, 0.024) : float3(0.17, 0.045, 0.025), band * smoothstep(0.25, 0.5, armyFleck) * 0.85 * (1.0 - open));
    }
    c = mix(c, c * 0.45 + float3(0.012, 0.009, 0.006), smoothstep(0.52, 0.78, armyBroad) * 0.6 * armyH1);
    armyC = c * (0.3 + 0.7 * in.armyTone.r);
    armyRough = open > 0.5 ? 0.2 : 0.5;
} else if (armyK == 13) {
    armyC = armyHide(in.armyKind.w) * (0.3 + 0.6 * in.armyTone.r);
    armyRough = 0.5;
} else if (armyK == 8) {
    float2 p = in.armyUV;
    float part = ember ? (p.x * p.y > 0.0 ? 1.0 : 0.0) : (abs(p.x) < 0.42 ? 1.0 : 0.0);
    armyC = mix(mix(armyDeepTone(ember), armyMainTone(ember), part) * in.armyWorn.x, float3(0.17, 0.13, 0.09), 0.15 + 0.5 * in.armyWorn.y);
    armyC = mix(armyC, float3(0.27, 0.185, 0.085) * in.armyWorn.x, armyMark(p / 0.93, ember) * 0.85);
    armyRough = 0.62;
} else if (armyK == 10) {
    armyC = 0.45 * mix(abs(in.armyUV.y) > 0.64 ? armyDeepTone(ember) : armyMainTone(ember), float3(0.21, 0.135, 0.055), 0.8 * armyMark(float2((in.armyUV.x - 0.42) / 0.33, in.armyUV.y / 0.62), ember));
    armyC *= 1.0 - 0.45 * smoothstep(0.35, 0.95, in.armyUV.x + 0.2 * sin(in.armyUV.y * 9.0));
} else if (armyK == 3 || armyK == 6 || armyK == 11 || armyK == 4) {
    armyC *= in.armyWorn.z * (armyK == 4 ? 0.7 : 0.95);
    armyMetal = 0.75; armyRough = 0.45;
} else if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) {
    armyC = mix(armyDress(armyI, ember, armyK, armyC) * in.armyWorn.x, float3(0.17, 0.13, 0.09), in.armyWorn.y) * (1.0 + 0.14 * (float3(armyRand(armyI + 1.0), armyRand(armyI * 1.3 + 7.0), armyRand(armyI * 1.9 + 3.0)) - 0.5)) * 0.85;
} else { armyC *= in.armyWorn.w * 0.85; armyRough = armyK == 7 ? 0.72 : 0.65; }
armyC = mix(armyC, float3(0.05, 0.036, 0.024), 0.55 * smoothstep(0.55, 0.05, in.armyRest.y) * (armyK == 5 || armyK == 8 || armyK == 10 ? 0.0 : 1.0));
float4 armyWear = armyCoarse.sample(armyTile, float2(in.armyRest.x + in.armyRest.z * 0.71, in.armyRest.y + in.armyRest.z * 0.37) * 2.3 + fract(armyI * 0.37));
if (armyK == 4) {
    float2 armyR = in.armyUV * 17.0;
    armyBlur = smoothstep(0.05, 0.13, max(length(dfdx(armyR)), length(dfdy(armyR))));
    float ring = mix(armyFine.sample(armyTile, armyR).r, armyFine.sample(armyTile, armyR, level(9.0)).r, 0.85 * armyBlur);
    armyC *= 0.25 + 2.1 * ring;
    armyAO *= 0.6 + 0.4 * ring;
} else if (armyK == 9 || armyK == 7) {
    float fold = armyCoarse.sample(armyTile, in.armyUV * 5.5).g;
    armyC *= 0.55 + 0.7 * fold;
}
if (armyMetal > 0.5) {
    float rust = smoothstep(0.55, 0.8, armyWear.a);
    armyC = mix(armyC * (0.85 + 0.3 * in.armyKind.z), float3(0.1, 0.045, 0.02), rust * 0.6);
    armyMetal *= 1.0 - 0.7 * rust;
    float iron = armyRand(armyI * 2.7 + 19.0);
    armyC *= mix(0.42, 1.05, iron) * (0.7 + 0.5 * armyWear.a);
    armyRough = max(mix(0.4 + 0.2 * armyWear.a, 0.7, rust), 0.7 - 0.25 * iron);
} else if (armyK != 0) {
    armyC *= 0.62 + 0.76 * armyWear.a;
    armyC *= 1.0 + 0.45 * in.armyKind.z;
}
if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) { armyC = mix(armyC, float3(0.045, 0.034, 0.023), smoothstep(0.62, 0.04, in.armyRest.y) * clamp(0.15 + 0.9 * armyWear.a, 0.0, 0.8)); }
float armyPale = dot(armyC, float3(0.2126, 0.7152, 0.0722));
if (armyMetal < 0.1 && armyK != 0 && armyK != 13 && armyPale > 0.07) { armyC *= (0.07 + 0.075 * (1.0 - exp((0.07 - armyPale) / 0.22))) / armyPale; }
armyC = mix(armyC, float3(0.034, 0.031, 0.028), in.armyWarm.w);
armyMetal *= 1.0 - in.armyWarm.w;
armyRough = mix(armyRough, 0.85, in.armyWarm.w);
float armyFleck = armyCoarse.sample(armyTile, float2(in.armyRest.x + in.armyRest.z * 0.71, in.armyRest.y + in.armyRest.z * 0.37) * 3.7 + 0.3).a;
if (armyK != 0) { armyC *= 0.76 + 0.48 * armyFleck; }
if (armyK == 8) {
    float armyBoard = in.armyRest.x * 6.8 + 0.3 * armyRand(armyI + 2.0);
    float armyChip = armyFleck * 0.65 + armyWear.a * 0.35 + 0.22 * smoothstep(0.72, 1.02, length(in.armyUV));
    armyC = mix(armyC, float3(0.17, 0.105, 0.055) * (0.5 + 0.6 * armyFleck), armyInside(armyChip - 0.76));
    armyC *= (0.90 + 0.2 * armyRand(floor(armyBoard + 0.5) + armyI)) * (1.0 - 0.35 * armyLine(fract(armyBoard + 0.5) - 0.5, 0.012));
    for (int k = 0; k < 3; k++) {
        float j = armyI * 4.0 + float(k), a = armyRand(j) * 3.14159;
        float2 along = float2(cos(a), sin(a)), r = in.armyUV - (float2(armyRand(j + 0.31), armyRand(j + 0.77)) * 1.3 - 0.65);
        float run = abs(dot(r, along)) / (0.12 + 0.3 * armyRand(j + 0.5));
        float cut = 0.0085 * (1.0 - run * run) - abs(dot(r, float2(-along.y, along.x)));
        armyC = mix(armyC, float3(0.13, 0.08, 0.042), armyInside(cut + 0.008) * step(run, 1.0));
        armyC *= 1.0 - 0.8 * armyInside(cut) * step(run, 1.0);
    }
}
float armyDepth = 0.0014, armyScale = 24.0;
float4 armyPick = float4(0.0, 0.0, 1.0, 0.0);
bool armyWide = false;
if (armyK == 0) { armyWide = true; armyPick = float4(0.0, 0.0, 0.0, 1.0); armyScale = 9.0; armyDepth = 0.0016; }
else if (armyK == 13) { armyPick = float4(0.0, 1.0, 0.0, 0.0); armyScale = 26.0; armyDepth = 0.0005; }
else if (armyK == 2) { armyPick = float4(0.0, 1.0, 0.0, 0.0); armyScale = 13.0; armyDepth = 0.0022; }
else if (armyK == 3 || armyK == 6) { armyPick = float4(0.0, 0.0, 0.0, 1.0); armyScale = 2.6; armyDepth = 0.0035; }
else if (armyK == 4) { armyPick = float4(1.0, 0.0, 0.0, 0.0); armyScale = 17.0; armyDepth = 0.010; }
else if (armyK == 5) { armyWide = true; armyScale = 5.0; armyDepth = 0.002; }
else if (armyK == 8) { armyDepth = 0.0009; }
else if (armyK == 7) { armyWide = true; armyScale = 22.0; armyDepth = 0.005; }
else if (armyK == 9) { armyWide = true; armyPick = float4(0.0, 1.0, 0.0, 0.0); armyScale = 5.5; armyDepth = 0.02; }
else if (armyK == 11) { armyWide = true; armyPick = float4(1.0, 0.0, 0.0, 0.0); armyScale = 5.0; armyDepth = 0.03; }
else if (armyK == 10) { armyDepth *= 1.0 - smoothstep(1.2, 2.0, length(_surface.position)); }
float2 armyT = (armyK == 0 || armyK == 8 || armyK == 10 ? in.armyRest.xy : in.armyUV) * armyScale;
if (armyK == 5) { armyT.y *= 0.18; }
float2 armyTX = dfdx(armyT), armyTY = dfdy(armyT);
float armyE = max(1.0 / 256.0, 0.5 * max(length(armyTX), length(armyTY)));
float2 armyGX = armyTX, armyGY = armyTY;
bool armyPlate = armyK == 3 || armyK == 6;
if (armyPlate) {
    float g = max(1.0 / 28.0, max(length(armyTX), length(armyTY)));
    armyGX = float2(g, 0.0); armyGY = float2(0.0, g); armyE = max(armyE, 1.0 / 56.0);
}
float3 armyLift;
if (armyK == 4) { armyDepth *= 1.0 - 0.8 * smoothstep(0.05, 0.13, 2.0 * armyE); }
if (armyWide) {
    armyLift = float3(dot(armyCoarse.sample(armyTile, armyT, gradient2d(armyGX, armyGY)), armyPick), dot(armyCoarse.sample(armyTile, armyT + float2(armyE, 0.0), gradient2d(armyGX, armyGY)), armyPick), dot(armyCoarse.sample(armyTile, armyT + float2(0.0, armyE), gradient2d(armyGX, armyGY)), armyPick));
} else {
    armyLift = float3(dot(armyFine.sample(armyTile, armyT, gradient2d(armyGX, armyGY)), armyPick), dot(armyFine.sample(armyTile, armyT + float2(armyE, 0.0), gradient2d(armyGX, armyGY)), armyPick), dot(armyFine.sample(armyTile, armyT + float2(0.0, armyE), gradient2d(armyGX, armyGY)), armyPick));
}
float2 armySlope = clamp((armyLift.yz - armyLift.x) / armyE * armyDepth * armyScale, -2.5, 2.5);
float3 armyBase = normalize(_surface.normal), armyDX = dfdx(_surface.position), armyDY = dfdy(_surface.position);
float3 armyR1 = cross(armyDY, armyBase), armyR2 = cross(armyBase, armyDX);
float3 armyTU = armyR1 * armyTX.x + armyR2 * armyTY.x, armyTV = armyR1 * armyTX.y + armyR2 * armyTY.y;
float armyBig = max(dot(armyTU, armyTU), dot(armyTV, armyTV));
if (armyBig > 1e-20) { _surface.normal = normalize(armyBase - (armySlope.x * armyTU + armySlope.y * armyTV) * sign(dot(armyDX, armyR1)) / sqrt(armyBig)); }
if (armyPlate) {
    float cut = saturate(5.0 * (armyLift.x - armyFine.sample(armyTile, armyT, gradient2d(armyTX, armyTY)).a) - 0.05);
    armyC = mix(armyC, armyC * 1.6 + 0.015, cut);
}
if (armyK == 7) { armyC *= 0.75 + 0.45 * armyLift.x; }
if (armyK == 5) { armyC *= 0.78 + 0.36 * armyLift.x; }
_surface.diffuse = float4(max(armyC, 0.0), 1.0);
_surface.metalness = armyMetal;
if (armyK == 4) { armyRough = mix(max(armyRough, 0.5), 0.8, armyBlur); }
_surface.roughness = armyRough;
_surface.ambientOcclusion = armyAO;
_surface.emission = float4(max(armyC, 0.0) * (1.0 - 0.7 * armyMetal) * in.armyWarm.rgb, 1.0);
_surface.multiply = float4(float3(mix(0.55, 1.0, armyAO)), 1.0);
float3 armyBendX = dfdx(_surface.geometryNormal), armyBendY = dfdy(_surface.geometryNormal);
float armyBend = dot(armyBendX, armyBendX) + dot(armyBendY, armyBendY), armyFace = abs(dot(normalize(_surface.geometryNormal), _surface.view));
_surface.shininess = max(smoothstep(0.5, 0.15, armyFace) * smoothstep(0.005, 0.06, armyBend), smoothstep(0.08, 0.5, armyBend));
if (armyK == 5 || armyK == 7) { armyBendX = dfdx(_surface.normal); armyBendY = dfdy(_surface.normal); armyBend = dot(armyBendX, armyBendX) + dot(armyBendY, armyBendY); _surface.shininess = max(_surface.shininess, smoothstep(0.03, 0.3, armyBend)); }
"""

private let crowdPlain = """
#pragma declaration
static float3 plainMainTone(bool ember) { return ember ? float3(\(armyShade(0x693A32))) : float3(\(armyShade(0x36565C))); }
static float3 plainDeepTone(bool ember) { return ember ? float3(\(armyShade(0x41292A))) : float3(\(armyShade(0x26383F))); }
static float armyLine(float d, float w) { float a = max(fwidth(d), 1e-5); return 1.0 - smoothstep(w - a * 0.7, w + a * 0.7, abs(d)); }
static float armyInside(float d) { float a = max(fwidth(d), 1e-5); return smoothstep(-a * 0.7, a * 0.7, d); }
static float armyMark(float2 p, bool ember) {
    if (ember) {
        float a = min(min(0.62 - abs(p.x) - p.y, p.y - 0.35 + abs(p.x)), 0.66 - abs(p.x));
        float b = min(min(0.12 - abs(p.x) - p.y, p.y + 0.08 + abs(p.x)), 0.66 - abs(p.x));
        return max(armyInside(a), armyInside(b));
    }
    float r = length(p), t = atan2(p.x, p.y) / 0.7853982;
    float k = round(t), da = abs(t - k) * 0.7853982;
    float tip = fmod(abs(k), 2.0) < 0.5 ? 0.78 : 0.62;
    float wide = r < 0.44 ? 0.24 * (r - 0.27) / 0.17 : 0.24 * (tip - r) / (tip - 0.44);
    float ray = armyInside((wide - da) * r);
    float hub = armyInside(0.2 - r) * (1.0 - 0.8 * armyLine(da * r, 0.008) * armyInside(r - 0.05));
    float hoop = armyLine(r - 0.245, 0.014);
    return max(ray, max(hub, hoop));
}
#pragma body
CROWDFADE
float3 armyC = in.armyPaint.rgb;
if (in.armyGloss.z < 2.0) {
    bool ember = in.armyGloss.y < 0.0;
    float2 p = in.armyGloss.zw;
    float soft = max(length(fwidth(p)), 0.02), part = ember ? smoothstep(-soft, soft, p.x) : 1.0 - smoothstep(0.42 - soft, 0.42 + soft, abs(p.x));
    if (ember) { part = mix(1.0 - part, part, smoothstep(-soft, soft, p.y)); }
    armyC = mix(armyC - in.armyGloss.x * mix(plainDeepTone(ember), plainMainTone(ember), part), float3(0.27, 0.185, 0.085) * -1.2 * in.armyGloss.x, armyMark(p / 0.93, ember) * 0.85);
}
armyC = mix(armyC, float3(0.034, 0.031, 0.028), in.armyWarm.w);
_surface.diffuse = float4(max(armyC, 0.0), 1.0);
_surface.metalness = max(in.armyGloss.x, 0.0) * (1.0 - in.armyWarm.w);
_surface.roughness = mix(abs(in.armyGloss.y), 0.85, in.armyWarm.w);
_surface.ambientOcclusion = in.armyPaint.a;
_surface.emission = float4(max(armyC, 0.0) * (1.0 - 0.7 * max(in.armyGloss.x, 0.0)) * in.armyWarm.rgb, 1.0);
"""

private let crowdMiddle = """
#pragma arguments
texture2d<float> armyFine;
texture2d<float> armyCoarse;
#pragma declaration
static float armyRand(float n) { return fract(sin(n * 91.7 + 3.1) * 43758.5453); }
static float3 armyMainTone(bool ember) { return ember ? float3(\(armyShade(0x693A32))) : float3(\(armyShade(0x36565C))); }
static float3 armyDeepTone(bool ember) { return ember ? float3(\(armyShade(0x41292A))) : float3(\(armyShade(0x26383F))); }
static float3 armyDress(float id, bool ember, int kind, float3 base) {
    if (kind == 9) { return base * 1.25; }
    if (kind == 15) {
        float t = armyRand(id * 4.3 + 17.0), g = armyRand(id * 5.9 + 23.0);
        return mix(mix(float3(0.075, 0.050, 0.032), float3(0.215, 0.180, 0.135), t), float3(0.13, 0.13, 0.12) * (0.6 + 0.9 * t), 0.35 * g);
    }
    float n = kind == 14 ? id + 43.0 : id, a = armyRand(n * 2.3 + 11.0), b = armyRand(n * 3.1 + 5.0);
    float3 c;
    if (a < 0.25) { c = ember ? (b < 0.5 ? float3(0.24, 0.08, 0.055) : float3(0.15, 0.02, 0.02)) : (b < 0.5 ? float3(0.04, 0.085, 0.17) : float3(0.20, 0.24, 0.25)); }
    else {
        c = b < 0.2 ? float3(0.42, 0.39, 0.33) : (b < 0.4 ? float3(0.32, 0.27, 0.21) : (b < 0.6 ? float3(0.20, 0.17, 0.13) : (b < 0.8 ? float3(0.10, 0.085, 0.065) : float3(0.035, 0.033, 0.030))));
        c *= ember ? float3(1.06, 0.95, 0.86) : float3(0.92, 1.0, 1.08);
    }
    return c * clamp(dot(base, float3(0.2126, 0.7152, 0.0722)) / 0.055, 0.45, 1.7);
}
static float3 armyHide(float code) {
    float folk = floor(code / 4.0 + 0.01), k = code - folk * 4.0;
    if (folk < 0.5 || folk > 4.5) { return k < 0.5 ? float3(0.50, 0.29, 0.195) : (k < 1.5 ? float3(0.32, 0.165, 0.095) : (k < 2.5 ? float3(0.135, 0.066, 0.04) : float3(0.42, 0.235, 0.15))); }
    if (folk < 1.5) { return k < 0.5 ? float3(0.52, 0.34, 0.255) : (k < 1.5 ? float3(0.40, 0.245, 0.165) : (k < 2.5 ? float3(0.21, 0.115, 0.075) : float3(0.47, 0.32, 0.255))); }
    if (folk < 2.5) { return k < 0.5 ? float3(0.48, 0.25, 0.165) : (k < 1.5 ? float3(0.35, 0.17, 0.10) : (k < 2.5 ? float3(0.17, 0.082, 0.05) : float3(0.44, 0.21, 0.14))); }
    if (folk < 3.5) { return k < 0.5 ? float3(0.135, 0.125, 0.112) : (k < 1.5 ? float3(0.155, 0.105, 0.075) : (k < 2.5 ? float3(0.075, 0.072, 0.070) : float3(0.19, 0.155, 0.115))); }
    return k < 0.5 ? float3(0.25, 0.20, 0.095) : (k < 1.5 ? float3(0.19, 0.17, 0.10) : (k < 2.5 ? float3(0.27, 0.165, 0.09) : float3(0.15, 0.145, 0.09)));
}

static float armyLine(float d, float w) { float a = max(fwidth(d), 1e-5); return 1.0 - smoothstep(w - a * 0.7, w + a * 0.7, abs(d)); }
static float armyInside(float d) { float a = max(fwidth(d), 1e-5); return smoothstep(-a * 0.7, a * 0.7, d); }
static float armyMark(float2 p, bool ember) {
    if (ember) {
        float a = min(min(0.62 - abs(p.x) - p.y, p.y - 0.35 + abs(p.x)), 0.66 - abs(p.x));
        float b = min(min(0.12 - abs(p.x) - p.y, p.y + 0.08 + abs(p.x)), 0.66 - abs(p.x));
        return max(armyInside(a), armyInside(b));
    }
    float r = length(p), t = atan2(p.x, p.y) / 0.7853982;
    float k = round(t), da = abs(t - k) * 0.7853982;
    float tip = fmod(abs(k), 2.0) < 0.5 ? 0.78 : 0.62;
    float wide = r < 0.44 ? 0.24 * (r - 0.27) / 0.17 : 0.24 * (tip - r) / (tip - 0.44);
    float ray = armyInside((wide - da) * r);
    float hub = armyInside(0.2 - r) * (1.0 - 0.8 * armyLine(da * r, 0.008) * armyInside(r - 0.05));
    float hoop = armyLine(r - 0.245, 0.014);
    return max(ray, max(hub, hoop));
}
#pragma body
CROWDFADE
constexpr sampler armyTile(filter::linear, mip_filter::linear, address::repeat);
int armyK = int(in.armyKind.x + 0.5);
float armyI = floor(in.armyKind.y + 0.5), armyFolk = floor(in.armyKind.w / 4.0 + 0.01);
bool ember = armyFolk > 2.5;
float3 armyC = in.armyTone.rgb * in.armyTone.rgb;
float armyAO = in.armyTone.a, armyRough = 0.8, armyMetal = 0.0, armyBlur = 0.0;
if (armyK == 0) {
    float armyH1 = armyRand(armyI + 1.0), armyH2 = armyRand(armyI * 1.3 + 7.0), armyH3 = armyRand(armyI * 1.9 + 3.0);
    float armyFleck = 0.5, armyBroad = 0.5;
    float2 f = in.armyUV;
    float folk = floor(in.armyKind.w / 4.0 + 0.01), shade = in.armyKind.w - folk * 4.0;
    float3 tone = armyHide(in.armyKind.w);
    float3 hairTone = mix(float3(0.018, 0.013, 0.01), mix(float3(0.11, 0.055, 0.025), float3(0.16, 0.15, 0.14), step(0.8, armyH3)), step(0.45, armyH2) * step(shade, 0.9 + 3.0 * step(2.5, shade)));
    float3 c = tone * (0.86 + 0.28 * armyFleck);
    float ax = abs(f.x);
    c = mix(c, c * float3(1.18, 0.8, 0.74), 0.6 * exp(-dot(float2(ax - 0.042, f.y + 0.022) / 0.02, float2(ax - 0.042, f.y + 0.022) / 0.02)) + 0.5 * exp(-dot(float2(f.x, f.y + 0.028) / 0.012, float2(f.x, f.y + 0.028) / 0.012)));
    float gob = folk > 0.5 && folk < 1.5 ? 1.0 : 0.0, mouth = 0.0245 + gob * (0.0085 + 0.004 * armyH1), bent = gob * (armyH2 - 0.5) * 0.16 * f.x;
    float lipShape = (0.0075 - 0.0025 * gob) * (1.0 - pow(ax / mouth, 2.0));
    float lips = armyInside(lipShape - abs(f.y + bent + 0.0605)) * armyInside(mouth - ax);
    c = mix(c, c * float3(0.86, 0.5, 0.47), lips * 0.75);
    c *= 1.0 - 0.75 * armyLine(f.y + bent + 0.0605 - 0.0015 * cos(ax * 150.0) * (1.0 - gob) + gob * 0.10 * ax, 0.0013 + 0.0006 * gob) * armyInside(mouth + 0.0015 - ax);
    c *= 1.0 - 0.85 * smoothstep(0.0042, 0.0022, length((float2(ax - 0.0078, f.y + 0.0365)) * float2(1.0, 1.4)));
    float2 e = float2(ax - 0.0305, f.y - 0.0075);
    float lid = (0.0056 - 0.0014 * gob) * (1.0 - pow(e.x / (0.0145 - 0.0022 * gob), 2.0));
    if (gob > 0.5) { c *= 1.0 - 0.45 * exp(-dot(e / float2(0.019, 0.013), e / float2(0.019, 0.013))); }
    float blink = step(0.975, fract(scn_frame.time * (0.19 + 0.1 * armyH1) + armyH2));
    float open = armyInside(min(lid * (0.9 - 0.25 * armyH1) - e.y, e.y + lid * 0.72)) * (1.0 - saturate(blink));
    c *= 1.0 - 0.42 * exp(-dot(e / float2(0.02, 0.0115), e / float2(0.02, 0.0115)));
    float gaze = 0.0025 * sin(floor(scn_frame.time * 0.6 + armyH3 * 9.0) * 2.4 + armyI);
    float2 g = float2(f.x - sign(f.x) * 0.0305 - gaze, e.y - 0.0003);
    float iris = armyInside(0.0056 - length(g)), pupil = armyInside(0.0024 - length(g));
    float3 irisTone = armyH1 < 0.55 ? float3(0.05, 0.024, 0.011) : (armyH1 < 0.8 ? float3(0.07, 0.11, 0.13) : float3(0.055, 0.07, 0.035));
    if (folk > 2.5 && folk < 4.5) { irisTone = folk < 3.5 ? float3(0.22, 0.09, 0.02) : float3(0.30, 0.21, 0.03); }
    else if (folk > 0.5 && folk < 1.5) { irisTone = armyH1 < 0.5 ? float3(0.09, 0.14, 0.13) : float3(0.12, 0.10, 0.045); }
    float3 eye = mix(float3(0.42, 0.37, 0.34) * smoothstep(0.017, 0.008, abs(e.x)), irisTone, iris) * (1.0 - 0.9 * pupil);
    c = mix(c, eye, open);
    c *= 1.0 - 0.8 * armyLine(e.y - lid * (0.9 - 0.25 * armyH1), 0.0011) * armyInside(0.0155 - abs(e.x));
    float arch = 0.0265 - gob * (0.0095 - 0.20 * (ax - 0.012) - 0.0035 * (f.x > 0.0 ? armyH1 : armyH2)) + 0.0045 * sin((ax - 0.012) * 62.0) - 0.0025 * armyH3;
    float brow = smoothstep(0.0046, 0.002, abs(f.y - arch)) * smoothstep(0.010, 0.017, ax) * smoothstep(0.054, 0.042, ax);
    c = mix(c, hairTone, brow * (0.6 + 0.35 * armyFleck));
    float jaw = smoothstep(-0.028, -0.05, f.y - 0.5 * max(0.0, ax - 0.03)) * (1.0 - lips);
    c = mix(c, hairTone * 1.4 + c * 0.25, jaw * (folk > 0.5 && (folk < 1.5 || (folk > 2.5 && folk < 4.5)) ? 0.0 : 0.12 + 0.42 * armyH2) * (0.6 + 0.6 * armyFleck));
    if (folk > 2.5 && folk < 4.5) {
        float blotch = smoothstep(0.45, 0.7, armyBroad);
        c *= 1.0 - 0.38 * blotch;
        float scar = armyLine(f.x * (armyH1 > 0.5 ? 1.0 : -1.0) * 0.8 + f.y * 0.6 - 0.02 - 0.03 * armyH2, 0.0016) * step(0.55, armyH3) * step(-0.05, f.y);
        c = mix(c, c * 1.5 + float3(0.05, 0.02, 0.015), scar * 0.7);
    }
    if (folk > 4.5 && armyH1 > 0.35) {
        float band = armyH2 < 0.4 ? armyInside(0.013 - abs(f.y - 0.006)) : (armyH2 < 0.7 ? armyInside(0.006 - abs(ax - 0.034)) * step(f.y, -0.004) : armyInside(-f.y - 0.045 + 0.4 * ax));
        c = mix(c, armyH3 < 0.6 ? float3(0.022, 0.021, 0.024) : float3(0.17, 0.045, 0.025), band * smoothstep(0.25, 0.5, armyFleck) * 0.85 * (1.0 - open));
    }
    c = mix(c, c * 0.45 + float3(0.012, 0.009, 0.006), smoothstep(0.52, 0.78, armyBroad) * 0.6 * armyH1);
    armyC = c * (0.3 + 0.7 * in.armyTone.r);
    armyRough = open > 0.5 ? 0.2 : 0.5;
} else if (armyK == 13) {
    armyC = armyHide(in.armyKind.w) * (0.3 + 0.6 * in.armyTone.r);
    armyRough = 0.5;
} else if (armyK == 8) {
    float2 p = in.armyUV;
    float part = ember ? (p.x * p.y > 0.0 ? 1.0 : 0.0) : (abs(p.x) < 0.42 ? 1.0 : 0.0);
    armyC = mix(mix(armyDeepTone(ember), armyMainTone(ember), part) * in.armyWorn.x, float3(0.17, 0.13, 0.09), 0.15 + 0.5 * in.armyWorn.y);
    armyC = mix(armyC, float3(0.27, 0.185, 0.085) * in.armyWorn.x, armyMark(p / 0.93, ember) * 0.85);
    armyRough = 0.62;
} else if (armyK == 10) {
    armyC = 0.45 * mix(abs(in.armyUV.y) > 0.64 ? armyDeepTone(ember) : armyMainTone(ember), float3(0.21, 0.135, 0.055), 0.8 * armyMark(float2((in.armyUV.x - 0.42) / 0.33, in.armyUV.y / 0.62), ember));
    armyC *= 1.0 - 0.45 * smoothstep(0.35, 0.95, in.armyUV.x + 0.2 * sin(in.armyUV.y * 9.0));
} else if (armyK == 3 || armyK == 6 || armyK == 11 || armyK == 4) {
    armyC *= in.armyWorn.z * (armyK == 4 ? 0.7 : 0.95);
    armyMetal = 0.75; armyRough = 0.45;
} else if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) {
    armyC = mix(armyDress(armyI, ember, armyK, armyC) * in.armyWorn.x, float3(0.17, 0.13, 0.09), in.armyWorn.y) * (1.0 + 0.14 * (float3(armyRand(armyI + 1.0), armyRand(armyI * 1.3 + 7.0), armyRand(armyI * 1.9 + 3.0)) - 0.5)) * 0.85;
} else { armyC *= in.armyWorn.w * 0.85; armyRough = armyK == 7 ? 0.72 : 0.65; }
armyC = mix(armyC, float3(0.05, 0.036, 0.024), 0.55 * smoothstep(0.55, 0.05, in.armyRest.y) * (armyK == 5 || armyK == 8 || armyK == 10 ? 0.0 : 1.0));
float4 armyWear = armyCoarse.sample(armyTile, float2(in.armyRest.x + in.armyRest.z * 0.71, in.armyRest.y + in.armyRest.z * 0.37) * 2.3 + fract(armyI * 0.37));
if (armyK == 4) {
    float2 armyR = in.armyUV * 17.0;
    armyBlur = smoothstep(0.05, 0.13, max(length(dfdx(armyR)), length(dfdy(armyR))));
    float ring = mix(armyFine.sample(armyTile, armyR).r, armyFine.sample(armyTile, armyR, level(9.0)).r, 0.85 * armyBlur);
    armyC *= 0.25 + 2.1 * ring;
    armyAO *= 0.6 + 0.4 * ring;
} else if (armyK == 9 || armyK == 7) {
    float fold = armyCoarse.sample(armyTile, in.armyUV * 5.5).g;
    armyC *= 0.55 + 0.7 * fold;
}
if (armyMetal > 0.5) {
    float rust = smoothstep(0.55, 0.8, armyWear.a);
    armyC = mix(armyC * (0.85 + 0.3 * in.armyKind.z), float3(0.1, 0.045, 0.02), rust * 0.6);
    armyMetal *= 1.0 - 0.7 * rust;
    float iron = armyRand(armyI * 2.7 + 19.0);
    armyC *= mix(0.42, 1.05, iron) * (0.7 + 0.5 * armyWear.a);
    armyRough = max(mix(0.4 + 0.2 * armyWear.a, 0.7, rust), 0.7 - 0.25 * iron);
} else if (armyK != 0) {
    armyC *= 0.62 + 0.76 * armyWear.a;
    armyC *= 1.0 + 0.45 * in.armyKind.z;
}
if (armyK == 1 || armyK == 9 || armyK == 14 || armyK == 15) { armyC = mix(armyC, float3(0.045, 0.034, 0.023), smoothstep(0.62, 0.04, in.armyRest.y) * clamp(0.15 + 0.9 * armyWear.a, 0.0, 0.8)); }
float armyPale = dot(armyC, float3(0.2126, 0.7152, 0.0722));
if (armyMetal < 0.1 && armyK != 0 && armyK != 13 && armyPale > 0.07) { armyC *= (0.07 + 0.075 * (1.0 - exp((0.07 - armyPale) / 0.22))) / armyPale; }
armyC = mix(armyC, float3(0.034, 0.031, 0.028), in.armyWarm.w);
armyMetal *= 1.0 - in.armyWarm.w;
armyRough = mix(armyRough, 0.85, in.armyWarm.w);
_surface.diffuse = float4(max(armyC, 0.0), 1.0);
_surface.metalness = armyMetal;
if (armyK == 4) { armyRough = mix(max(armyRough, 0.5), 0.8, armyBlur); }
_surface.roughness = armyRough;
_surface.ambientOcclusion = armyAO;
_surface.emission = float4(max(armyC, 0.0) * (1.0 - 0.7 * armyMetal) * in.armyWarm.rgb, 1.0);
_surface.multiply = float4(float3(mix(0.55, 1.0, armyAO)), 1.0);
float3 armyBendX = dfdx(_surface.geometryNormal), armyBendY = dfdy(_surface.geometryNormal);
float armyBend = dot(armyBendX, armyBendX) + dot(armyBendY, armyBendY), armyFace = abs(dot(normalize(_surface.geometryNormal), _surface.view));
_surface.shininess = max(smoothstep(0.5, 0.15, armyFace) * smoothstep(0.005, 0.06, armyBend), smoothstep(0.08, 0.5, armyBend));
if (armyK == 5 || armyK == 7) { armyBendX = dfdx(_surface.normal); armyBendY = dfdy(_surface.normal); armyBend = dot(armyBendX, armyBendX) + dot(armyBendY, armyBendY); _surface.shininess = max(_surface.shininess, smoothstep(0.03, 0.3, armyBend)); }
"""

private let crowdShine = """
float shNL = saturate(dot(_surface.normal, _light.direction));
float shNV = max(abs(dot(_surface.normal, _surface.view)), 0.02);
float3 shHalf = normalize(_light.direction + _surface.view);
float shNH = saturate(dot(_surface.normal, shHalf));
float shA = max(_surface.roughness * _surface.roughness, 0.012), shA2 = shA * shA;
float shD = shA2 / pow(max(shNH * shNH * (shA2 - 1.0) + 1.0, 0.0001), 2.0);
float shV = 0.5 / max(shNL * sqrt(shNV * shNV * (1.0 - shA2) + shA2) + shNV * sqrt(shNL * shNL * (1.0 - shA2) + shA2), 0.0001);
float3 shBase = mix(float3(0.04), _surface.diffuse.rgb, _surface.metalness);
float3 shF = shBase + (1.0 - shBase) * pow(1.0 - saturate(dot(_light.direction, shHalf)), 5.0);
float shEdge = _surface.shininess;
float shSide = smoothstep(0.0, 0.25, dot(_surface.geometryNormal, _light.direction));
float3 shShine = min(shD * shV * shF * shNL, float3(mix(12.0, 0.10, shEdge)));
float3 shLight = _light.intensity.rgb * (_light._att * 0.31831 * shSide * mix(1.0, smoothstep(0.05, 0.65, shNL), shEdge));
_lightingContribution.diffuse += shLight * shNL * (1.0 - _surface.metalness);
_lightingContribution.specular += shLight * shShine;
"""

private let crowdFade = """
float armyGrain = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715))));
if (armyGrain >= in.armyFade.x || armyGrain < in.armyFade.y) { discard_fragment(); }
"""

struct ArmyFigure {
    var x: Float = 0, y: Float = 0, z: Float = 0
    var heading: Float = 0
    var vx: Float = 0, vy: Float = 0, vz: Float = 0
    var look: Float = 0
    var stride: Float = 0, phase: Float = 0, fatigue: Float = 0, scale: Float = 1
    var id: UInt32 = 1, opponent: UInt32 = 0, seed: UInt32 = 0
    var opponentIndex: Int32 = -1
    var speed: Float = 0, girth: Float = 1
    var company: UInt8 = 0, kind: UInt8 = 0, people: UInt8 = 0, role: UInt8 = 0, action: UInt8 = 0, form: UInt8 = 0
    var flags: UInt16 = 2
}

private struct CrowdBody {
    var place = SIMD4<Float>.zero
    var drive = SIMD4<Float>.zero
    var build = SIMD4<Float>(0.5, 0, 0, 0)
    var air = SIMD4<Float>.zero
    var extra = SIMD4<Float>.zero
    var code = SIMD4<Int32>(0, -1, 0, 0)
}

struct RankView {
    var eye = SIMD3<Float>.zero
    var focal: Float = 1000
    var bias: Float = 1
    var sides = (SIMD3<Float>(0, 0, -1), SIMD3<Float>(0, 0, -1), SIMD3<Float>(0, 0, -1), SIMD3<Float>(0, 0, -1))
    var ahead = SIMD3<Float>(0, 0, -1)

    init() {}

    init(_ node: SCNNode, _ size: CGSize, bias: Float) {
        let pose = node.presentation, turn = pose.simdWorldOrientation
        eye = pose.simdWorldPosition
        self.bias = bias
        let field = Float((pose.camera ?? node.camera)?.fieldOfView ?? 60) * .pi / 360
        let level = (pose.camera ?? node.camera)?.projectionDirection == .horizontal
        let wide = Float(max(1, size.width)), high = Float(max(1, size.height))
        focal = (level ? wide : high) / 2 / tanf(field)
        let x = wide / 2 / focal, y = high / 2 / focal
        ahead = turn.act([0, 0, -1])
        sides = (simd_normalize(turn.act([1, 0, -x])), simd_normalize(turn.act([-1, 0, -x])), simd_normalize(turn.act([0, 1, -y])), simd_normalize(turn.act([0, -1, -y])))
    }

    func holds(_ p: SIMD3<Float>, _ r: Float) -> Bool {
        let d = p - eye
        return simd_dot(d, ahead) > -r && simd_dot(d, sides.0) > -r && simd_dot(d, sides.1) > -r && simd_dot(d, sides.2) > -r && simd_dot(d, sides.3) > -r
    }
}

private struct CrowdJob { var from: UInt32, to: UInt32, count: UInt32, base: UInt32 }
private struct CrowdVertex { var a: SIMD4<UInt32>, b: SIMD4<UInt32> }
private struct CrowdLook { var style: Int32, skin: Int32, vertex: (UInt32, UInt32, UInt32, UInt32), index: (UInt32, UInt32, UInt32, UInt32), count: (UInt32, UInt32, UInt32, UInt32), solid: UInt32 }
struct ArmyHold {
    var id: UInt32 = 0
    var left = SIMD3<Float>.zero, right = SIMD3<Float>.zero
    var leftAlong = SIMD3<Float>.zero, rightAlong = SIMD3<Float>.zero
    var bend: Float = 0, sink: Float = 0, twist: Float = 0, amount: Float = 0
    var empty = false
}

private struct CrowdFall { var body: CrowdBody, look: Int32, age: Float, slot: Int32, sink: Float = -1 }
private struct CrowdSight { var level: Int8 = -1, last: Int8 = -1, fade: Float = 1, hidden = false, solved: Float = -9 }

private enum CrowdStock {
    static let variants = 12
    static let device = MTLCreateSystemDefaultDevice()
    static let folk: [ArmyPeople] = [.orcs, .goblins, .clans, .men, .elves, .dwarves]

    static func materials() -> [[SCNMaterial]] {
        var fine: SCNMaterialProperty?, coarse: SCNMaterialProperty?
        if let device, let a = ArmyFabric.make(device, ArmyFabric.fine, true), let b = ArmyFabric.make(device, ArmyFabric.coarse, false) {
            fine = SCNMaterialProperty(contents: a)
            coarse = SCNMaterialProperty(contents: b)
        }
        return (0..<4).map { level in
            [false, true].map { fading in
                let material = SCNMaterial()
                material.lightingModel = .physicallyBased
                material.isDoubleSided = false
                let text = (level == 0 ? crowdSurface : (level == 1 ? crowdMiddle : crowdPlain)).replacingOccurrences(of: "CROWDFADE\n", with: fading ? crowdFade : "")
                material.shaderModifiers = level < 2 ? [.surface: text, .lightingModel: crowdShine] : [.surface: text]
                if level < 2, let fine, let coarse {
                    material.setValue(fine, forKey: "armyFine")
                    material.setValue(coarse, forKey: "armyCoarse")
                }
                return material
            }
        }
    }

    static func slot(_ side: Bool, _ kind: Int, _ people: ArmyPeople, _ n: Int) -> ArmySlot {
        var random = ArmyRandom(state: UInt64(people.rawValue * 1031 + kind * 97 + (side ? 13 : 41) + n * 7919))
        for _ in 0..<5 { _ = random.next(0, 1) }
        let heavy = kind == 2, archer = kind == 1, bearer = n == 0
        let helmets = people.helmets(kind), dress = Float((n * 5) % variants) / Float(variants)
        let look = ArmyLook(stride: 0, spread: 0.14, hem: heavy ? random.next(0.5, 0.6) : random.next(0.54, 0.72), helmet: helmets[n % helmets.count], skin: 0,
                            crest: bearer || (!archer && n == 5), cape: bearer || (!archer && dress > (heavy ? 0.7 : 0.8)), plate: heavy || dress < 0.36, tabard: n % 5 < 3, beard: n % 2 == 1, pouch: n % 3 == 0 ? -1 : 1)
        let style = bearer ? 4 : (archer ? 3 : (heavy ? (n % 4 == 3 ? 2 : 6) : [0, 1, 0, 2, 0, 1][n % 6]))
        return ArmySlot(x: 0, z: 0, yaw: 0, size: 0.5, lean: 0, roll: 0, style: style, skin: 0, worn: .one, look: look, bearer: bearer, seed: random.next(0, 6), rank: 0)
    }
}

final class ArmyCrowd {
    static let caps = [72, 320, 1100, 2816]
    static let tall: [Float] = [420, 110, 34]
    let node = SCNNode()
    let limit: Int
    private(set) var triangles = [Int](repeating: 0, count: 4)
    private(set) var drawn = [Int](repeating: 0, count: 4)
    private(set) var solved = 0
    private(set) var missed = 0
    private(set) var gpuTime = 0.0
    private(set) var report = ""
    private let device: MTLDevice
    private let solver: MTLComputePipelineState, copier: MTLComputePipelineState
    private let looks: [CrowdLook]
    private let kinds: [Int]
    private let kits: [SIMD4<Float>]
    private let indices: MTLBuffer
    private let minds: MTLBuffer
    private let bones: MTLTexture, slots: MTLTexture
    private let bodies: [MTLBuffer], lists: [MTLBuffer], jobs: [MTLBuffer], marks: [MTLBuffer], grips: [MTLBuffer]
    private var sinks: [MTLBuffer] = [], veils: [MTLBuffer] = [], sheers: [SCNGeometryElement] = [], elements: [SCNGeometryElement] = [], shapes: [SCNGeometry] = [], nodes: [SCNNode] = []
    private var strides: [Int] = [], room: [Int] = []
    private let sights: UnsafeMutablePointer<CrowdSight>
    private var nods: [Float]
    private let lands: UnsafeMutablePointer<SIMD4<Float>>
    private let past: UnsafeMutablePointer<CrowdBody>, styles: UnsafeMutablePointer<Int32>, bare: UnsafeMutablePointer<Float>, kin: UnsafeMutablePointer<UInt8>
    private var haze = [Float](repeating: -1, count: 257), learnt = [Bool](repeating: true, count: 257)
    private var clasps: [ArmyHold] = []
    private let place: UnsafeMutablePointer<SIMD3<Float>>, fixed: UnsafeMutablePointer<SIMD3<Float>>
    private var lastEye = SIMD3<Float>.zero, lastAhead = SIMD3<Float>(0, 0, -1)
    private let tally = UnsafeMutablePointer<Int>.allocate(capacity: 20)
    private var squeeze: [Float] = [1, 1, 1]
    private let gate = DispatchSemaphore(value: 3)
    private(set) var late = 0
    private var turn = 0, frame = 0, cursor = 0, last = -1.0, lastWall = -1.0, start = -1e18, fresh = true
    private var low = SIMD3<Float>.zero, high = SIMD3<Float>.zero
    private let ids: UnsafeMutablePointer<UInt32>, rows: UnsafeMutablePointer<Int32>, nextRows: UnsafeMutablePointer<Int32>, spare: UnsafeMutablePointer<Int32>
    private let falls: UnsafeMutablePointer<CrowdFall>
    private var living = 0, spares = 0, fallen = 0, warned = false
    var linger: ClosedRange<Float> = 60...100
    var ceiling = 480
    var lying: Int { fallen }
    var sinking: Int { (0..<fallen).reduce(0) { $0 + (falls[$1].sink >= 0 ? 1 : 0) } }
    private let warm: SCNMaterialProperty
    var warmth: MTLTexture? { didSet { if let warmth, warmth !== oldValue { warm.contents = warmth; for shape in shapes { shape.setValue(SCNMaterialProperty(contents: warmth), forKey: "campLight") } } } }
    var blind: ((SIMD3<Float>, SIMD3<Float>) -> Bool)?

    init?(limit: Int = 2600, combos: [(attacker: Bool, kind: Int, people: ArmyPeople)] = (0..<18).map { (attacker: $0 < 9, kind: $0 % 3, people: [ArmyPeople.orcs, .goblins, .clans, .men, .elves, .dwarves][$0 / 3]) }, device given: MTLDevice? = nil) {
        guard let device = given ?? CrowdStock.device else { return nil }
        self.device = device
        self.limit = limit
        do {
            let library = try device.makeLibrary(source: crowdSolver, options: nil)
            guard let a = library.makeFunction(name: "crowdSolve"), let b = library.makeFunction(name: "crowdCopy") else { return nil }
            solver = try device.makeComputePipelineState(function: a)
            copier = try device.makeComputePipelineState(function: b)
        } catch {
            NSLog("army crowd: %@", String(describing: error))
            return nil
        }
        var looks: [CrowdLook] = [], vertices: [CrowdVertex] = [], index: [UInt16] = [], kinds = [Int](repeating: -1, count: 36), kits: [SIMD4<Float>] = []
        var widest = [0, 0, 0, 0], longest = [0, 0, 0, 0]
        for combo in combos {
            kinds[combo.people.rawValue * 6 + combo.kind * 2 + (combo.attacker ? 1 : 0)] = looks.count
            let stocks = (0..<4).map { NearStock(attacker: combo.attacker, kind: combo.kind, people: combo.people, level: $0) }
            for n in 0..<CrowdStock.variants {
                let slot = CrowdStock.slot(combo.attacker, combo.kind, combo.people, n)
                var starts: [UInt32] = [], froms: [UInt32] = [], counts: [UInt32] = [], solid: UInt32 = 0
                for level in 0..<4 {
                    starts.append(UInt32(vertices.count))
                    froms.append(UInt32(index.count))
                    var base = 0
                    let picked = stocks[level].pick(slot, n)
                    solid = UInt32(picked.reduce(0) { $0 + ($1.slim ? 0 : $1.indices.count) })
                    for part in picked.filter({ !$0.slim }) + picked.filter({ $0.slim }) {
                        for v in part.vertices {
                            let code = UInt32(v.code), weight = UInt32(max(0, min(1, v.weight)) * 65535), wear = UInt32(max(0, min(1, Float(v.wear))) * 127) << 24
                            vertices.append(CrowdVertex(a: [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern, (v.normal & 0xFFFFFF) | wear], b: [v.color, UInt32(UInt16(bitPattern: v.u)) | UInt32(UInt16(bitPattern: v.v)) << 16, code | weight << 16, 0]))
                        }
                        for i in part.indices { index.append(UInt16(truncatingIfNeeded: Int(i) + base)) }
                        base += part.vertices.count
                    }
                    counts.append(UInt32(index.count) - froms[level])
                    widest[level] = max(widest[level], base)
                    longest[level] = max(longest[level], Int(counts[level]))
                }
                looks.append(CrowdLook(style: Int32(slot.style), skin: Int32(combo.people.rawValue * 4), vertex: (starts[0], starts[1], starts[2], starts[3]), index: (froms[0], froms[1], froms[2], froms[3]), count: (counts[0], counts[1], counts[2], counts[3]), solid: solid))
            }
        }
        for people in ArmyPeople.allCases { kits += [people.frame, people.bulk] }
        self.looks = looks
        self.kinds = kinds
        self.kits = kits
        let deep = vertices.count / 4096 + 1
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Uint, width: 8192, height: deep, mipmapped: false)
        shape.usage = .shaderRead
        let rack = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 66, height: limit, mipmapped: false)
        rack.usage = [.shaderRead, .shaderWrite]
        rack.storageMode = .private
        let queueing = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 4096, height: 8, mipmapped: false)
        queueing.usage = .shaderRead
        queueing.storageMode = .private
        vertices.append(contentsOf: repeatElement(CrowdVertex(a: .zero, b: .zero), count: deep * 4096 - vertices.count))
        guard let mesh = device.makeTexture(descriptor: shape), let bones = device.makeTexture(descriptor: rack), let slots = device.makeTexture(descriptor: queueing),
              let indices = device.makeBuffer(bytes: index, length: index.count * 2, options: .storageModeShared),
              let minds = device.makeBuffer(length: limit * 128, options: .storageModeShared) else { return nil }
        vertices.withUnsafeBytes { mesh.replace(region: MTLRegionMake2D(0, 0, 8192, deep), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 8192 * 16) }
        self.bones = bones
        let ember = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 1, height: 1, mipmapped: false)
        ember.usage = .shaderRead
        ember.storageMode = .shared
        guard let dark = device.makeTexture(descriptor: ember) else { return nil }
        [UInt16](repeating: 0, count: 4).withUnsafeBytes { dark.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 8) }
        warm = SCNMaterialProperty(contents: dark)
        self.slots = slots
        self.indices = indices
        self.minds = minds
        func ring(_ length: Int) -> [MTLBuffer] { (0..<3).compactMap { _ in device.makeBuffer(length: length, options: .storageModeShared) } }
        bodies = ring(limit * MemoryLayout<CrowdBody>.stride)
        lists = ring(limit * 4)
        grips = ring(256 * 80)
        jobs = ring(32000 * MemoryLayout<CrowdJob>.stride)
        marks = ring(4096 * 8 * 16)
        sights = .allocate(capacity: limit)
        nods = [Float](repeating: 0, count: limit)
        place = .allocate(capacity: limit)
        fixed = .allocate(capacity: limit)
        place.initialize(repeating: .zero, count: limit)
        fixed.initialize(repeating: .zero, count: limit)
        sights.initialize(repeating: CrowdSight(), count: limit)
        lands = .allocate(capacity: limit)
        lands.initialize(repeating: .zero, count: limit)
        past = .allocate(capacity: limit)
        past.initialize(repeating: CrowdBody(), count: limit)
        bare = .allocate(capacity: limit)
        bare.initialize(repeating: 0, count: limit)
        kin = .allocate(capacity: limit)
        kin.initialize(repeating: 0, count: limit)
        styles = .allocate(capacity: limit)
        styles.initialize(repeating: 0, count: limit)
        ids = .allocate(capacity: limit)
        ids.initialize(repeating: 0, count: limit)
        rows = .allocate(capacity: limit)
        rows.initialize(repeating: 0, count: limit)
        nextRows = .allocate(capacity: limit)
        nextRows.initialize(repeating: 0, count: limit)
        spare = .allocate(capacity: limit)
        for i in 0..<limit { spare[i] = Int32(limit - 1 - i) }
        spares = limit
        falls = .allocate(capacity: limit)
        guard bodies.count == 3, lists.count == 3, jobs.count == 3, marks.count == 3 else { return nil }
        let materials = CrowdStock.materials()
        let share = [mesh, slots, bones].map { SCNMaterialProperty(contents: $0) } + [warm]
        for level in 0..<4 {
            let stride = widest[level], count = Self.caps[level] * stride, most = [900_000, 1_250_000, 1_000_000, 900_000][level] * 3
            guard let numbers = device.makeBuffer(length: count * 4 + 64, options: .storageModeShared), let sink = device.makeBuffer(length: most * 4, options: .storageModePrivate), let veil = device.makeBuffer(length: most / 4 * 4, options: .storageModePrivate) else { return nil }
            let fill = numbers.contents().bindMemory(to: Float.self, capacity: count)
            for i in 0..<count { fill[i] = Float(i) }
            strides.append(stride)
            room.append(most)
            sinks.append(sink)
            veils.append(veil)
            let element = SCNGeometryElement(buffer: sink, primitiveType: .triangles, primitiveCount: most / 3, bytesPerIndex: 4)
            element.primitiveRange = NSRange(location: 0, length: 0)
            let sheer = SCNGeometryElement(buffer: veil, primitiveType: .triangles, primitiveCount: most / 12, bytesPerIndex: 4)
            sheer.primitiveRange = NSRange(location: 0, length: 0)
            sheers.append(sheer)
            let geometry = SCNGeometry(sources: [SCNGeometrySource(buffer: numbers, vertexFormat: .float, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: 4), SCNGeometrySource(buffer: numbers, vertexFormat: .char4Normalized, semantic: .normal, vertexCount: count, dataOffset: 0, dataStride: 4), SCNGeometrySource(buffer: numbers, vertexFormat: .short2Normalized, semantic: .texcoord, vertexCount: count, dataOffset: 0, dataStride: 4)], elements: [element, sheer])
            geometry.boundingBox = (min: SCNVector3(-200, -20, -200), max: SCNVector3(200, 60, 200))
            geometry.materials = materials[level]
            geometry.shaderModifiers = [.geometry: level < 2 ? crowdMotion(stride, level) : crowdFarMotion(stride, level)]
            for (name, value) in zip(["crowdMesh", "crowdSlots", "armyBones", "campLight"], share) { geometry.setValue(value, forKey: name) }
            let part = SCNNode(geometry: geometry)
            part.name = "crowd-\(level)"
            part.castsShadow = level >= caster
            part.isHidden = true
            elements.append(element)
            shapes.append(geometry)
            nodes.append(part)
            node.addChildNode(part)
        }
        node.name = "crowd"
        report = "vertices \(vertices.count) indices \(index.count) widest \(widest) longest \(longest.map { $0 / 3 })"
    }

    deinit {
        sights.deallocate()
        place.deallocate()
        fixed.deallocate()
        lands.deallocate()
        past.deallocate()
        styles.deallocate()
        bare.deallocate()
        kin.deallocate()
        tally.deallocate()
        ids.deallocate()
        rows.deallocate()
        nextRows.deallocate()
        spare.deallocate()
        falls.deallocate()
    }

    private func pick(_ people: UInt8, _ kind: UInt8, _ role: UInt8, _ seed: UInt32, _ attacker: Bool) -> Int {
        let folk = CrowdStock.folk[min(5, Int(people))].rawValue, style = min(2, Int(kind))
        var base = kinds[folk * 6 + style * 2 + (attacker ? 1 : 0)]
        if base < 0 {
            if !warned { warned = true; NSLog("army crowd: no body for people %d kind %d, another is used", Int(people), style) }
            base = 0
            for k in 0..<3 { for side in 0..<2 where kinds[folk * 6 + k * 2 + side] >= 0 { base = kinds[folk * 6 + k * 2 + side] } }
        }
        return base + (role == 2 ? 0 : 1 + Int((seed &* 2654435761) >> 16) % (CrowdStock.variants - 1))
    }

    private func settle(_ figures: UnsafeBufferPointer<ArmyFigure>, _ count: Int, _ body: UnsafeMutablePointer<CrowdBody>) {
        var old = 0
        for i in 0..<count {
            let id = figures[i].id
            while old < living && ids[old] < id { leave(old); old += 1 }
            if old < living && ids[old] == id {
                nextRows[i] = rows[old]
                old += 1
            } else {
                if spares == 0, fallen > 0 { drop(0) }
                spares -= 1
                nextRows[i] = spare[spares]
                sights[Int(nextRows[i])] = CrowdSight()
                lands[Int(nextRows[i])] = .zero
                styles[Int(nextRows[i])] = -1
            }
        }
        while old < living { leave(old); old += 1 }
        for i in 0..<count {
            ids[i] = figures[i].id
            rows[i] = nextRows[i]
        }
        living = count
    }

    private func leave(_ index: Int) {
        let row = rows[index]
        for k in 0..<fallen where falls[k].slot == row { return }
        spare[spares] = row
        spares += 1
    }

    private func drop(_ k: Int) {
        spare[spares] = falls[k].slot
        spares += 1
        fallen -= 1
        falls[k] = falls[fallen]
    }

    var caster = 3 { didSet { for (level, part) in nodes.enumerated() { part.castsShadow = level >= caster } } }
    static let kept = 40
    var kept = ArmyCrowd.kept, uniform = false
    private(set) var crest: Float = 0
    private var heights = [Int](repeating: 0, count: 112)

    private static func bin(_ pixels: Float) -> Int { min(111, max(0, Int(log2f(max(1, pixels)) * 10))) }

    private func top() -> Float {
        var sum = 0
        for k in stride(from: heights.count - 1, through: 0, by: -1) {
            sum += heights[k]
            if sum >= kept && kept > 0 { return exp2f(Float(k) / 10) }
        }
        return kept > 0 ? 0 : 1e9
    }

    private func thrift(_ pixels: Float, _ saver: Float) -> Float {
        if uniform { return saver }
        let floor = Self.tall[2], high = max(floor, min(crest, 1200)), line = floor * powf(high / floor, min(1, max(0, (1 - saver) / 0.75)))
        guard line > floor * 1.001, pixels < line else { return 1 }
        let x = min(1, max(0, (pixels / line - 0.6) / 0.4))
        return 0.5 + 0.5 * x * x * (3 - 2 * x)
    }

    var dressings: [(shape: SCNGeometry, look: SCNMaterial)] { shapes.flatMap { shape in shape.materials.map { (shape, $0) } } }

    func empty() {
        for c in haze.indices { haze[c] = -1 }
        while fallen > 0 { drop(fallen - 1) }
        for k in 0..<living {
            spare[spares] = rows[k]
            spares += 1
        }
        living = 0
        last = -1
        fresh = true
    }

    func know(_ company: Int, _ value: Bool) { if company >= 0 && company < 256 { learnt[company] = value } }

    func hold(_ list: [ArmyHold]) { clasps = Array(list.sorted { $0.id < $1.id }.prefix(256)) }

    func fall(id: UInt32) {
        var a = 0, b = living - 1
        while a <= b {
            let m = (a + b) / 2
            if ids[m] == id {
                let row = Int(rows[m])
                guard fallen < limit, styles[row] >= 0 else { return }
                for k in 0..<fallen where falls[k].slot == Int32(row) { return }
                falls[fallen] = CrowdFall(body: past[row], look: styles[row], age: 0, slot: Int32(row))
                fallen += 1
                return
            }
            if ids[m] < id { a = m + 1 } else { b = m - 1 }
        }
    }

    func update(_ figures: UnsafeBufferPointer<ArmyFigure>, view: RankView, time: Double, wall: Double, queue: MTLCommandQueue) {
        gate.wait()
        turn = (turn + 1) % 3
        frame += 1
        if start < -1e17 { start = time - 1 }
        if time < last { start = time - 1 }
        let held = time == last
        let dt = Float(last < 0 || time < last ? 1 : time - last), blink = Float(lastWall < 0 ? 1 : min(0.1, max(0, wall - lastWall))), clock = Float(time - start)
        last = time
        lastWall = wall
        let count = min(limit, figures.count)
        let body = bodies[turn].contents().bindMemory(to: CrowdBody.self, capacity: limit)
        let list = lists[turn].contents().bindMemory(to: UInt32.self, capacity: limit)
        let job = jobs[turn].contents().bindMemory(to: CrowdJob.self, capacity: 32000)
        let mark = marks[turn].contents().bindMemory(to: SIMD4<Float>.self, capacity: 4096 * 8)
        missed = 0
        var wants = (0, 0, 0), solves = 0
        for k in 0..<20 { tally[k] = 0 }
        let focal = view.focal, step = blink / 0.8, jump = simd_distance(view.eye, lastEye) > 4 || simd_dot(view.ahead, lastAhead) < 0.9
        lastEye = view.eye
        lastAhead = view.ahead
        var changing = 0
        let air = Air.shared
        settle(figures, count, body)
        for _ in 0..<min(count, 96) {
            cursor = (cursor + 1) % max(1, count)
            let f = figures[cursor], h = air.ground(f.x, f.z), reach: Float = 0.25
            let wind = air.wind(x: f.x, y: f.y + 1.6, z: f.z)
            let flat = abs(h - f.y) > 0.6
            lands[Int(rows[cursor])] = [flat ? 0 : simd_clamp((air.ground(f.x + reach, f.z) - h) / reach, -1.1, 1.1), flat ? 0 : simd_clamp((air.ground(f.x, f.z + reach) - h) / reach, -1.1, 1.1), wind.x, wind.y]
        }
        var least = SIMD3<Float>(repeating: 1e9), most = -least
        if jump || frame == 1 {
            var crowdy = (0, 0, 0)
            for k in 0..<heights.count { heights[k] = 0 }
            for k in 0..<count where figures[k].flags & 2 != 0 {
                let f = figures[k], size = f.scale * ArmyPeople.height[CrowdStock.folk[min(5, Int(f.people))].rawValue], middle = SIMD3<Float>(f.x, f.y + size, f.z)
                guard view.holds(middle, size * 1.6) else { continue }
                let pixels = 1.9 * size * focal / max(0.1, simd_distance(middle, view.eye))
                heights[Self.bin(pixels)] += 1
                if pixels > Self.tall[0] { crowdy.0 += 1 } else if pixels > Self.tall[1] { crowdy.1 += 1 } else if pixels > Self.tall[2] { crowdy.2 += 1 }
            }
            for (k, want) in [crowdy.0, crowdy.1, crowdy.2].enumerated() { squeeze[k] = min(4, max(1, Float(want) / (Float(Self.caps[k]) * 0.8))) }
            crest = top()
        }
        for k in 0..<heights.count { heights[k] = 0 }
        let plain = SIMD3<Float>(Self.tall[0], Self.tall[1], Self.tall[2]), tight = plain * SIMD3<Float>(squeeze[0], squeeze[1], squeeze[2])

        func emit(_ level: Int, _ id: Int, _ look: Int, _ fade: Float, _ only: Bool) -> Bool {
            let l = looks[look]
            let source: (UInt32, UInt32, UInt32)
            switch level {
            case 0: source = (l.vertex.0, l.index.0, l.count.0)
            case 1: source = (l.vertex.1, l.index.1, l.count.1)
            case 2: source = (l.vertex.2, l.index.2, l.count.2)
            default: source = (l.vertex.3, l.index.3, only ? l.solid : l.count.3)
            }
            let veil = fade < 1, lane = level * 2 + (veil ? 1 : 0), slot = tally[level]
            var at = tally[4 + lane], jobCount = tally[12 + lane]
            guard slot < Self.caps[level], at + Int(source.2) <= (veil ? room[level] / 4 : room[level]), jobCount + Int(source.2) / 768 + 1 <= (veil ? 1600 : 6400) else { return false }
            mark[level * 4096 + slot] = [Float(id), Float(source.0), fade, only ? 2 : 1]
            let slide = place[id] - fixed[id], known = haze[Int(kin[id])], dusk = 1 - known * known * (3 - 2 * known)
            mark[(level + 4) * 4096 + slot] = simd_length_squared(slide) < 2 ? SIMD4(slide, dusk) : SIMD4(0, 0, 0, dusk)
            let first = level * 8000 + (veil ? 6400 : 0)
            var from = source.1, left = source.2
            while left > 0 {
                let n = min(768, left)
                job[first + jobCount] = CrowdJob(from: from, to: UInt32(at), count: n, base: UInt32(slot * strides[level]))
                jobCount += 1
                from += n
                at += Int(n)
                left -= n
            }
            tally[level] += 1
            tally[4 + lane] = at
            tally[12 + lane] = jobCount
            return true
        }

        for k in stride(from: fallen - 1, through: 0, by: -1) where !held {
            falls[k].age += dt
            let f = falls[k], body = f.body, middle = SIMD3<Float>(body.place.x, body.place.y + 0.3, body.place.z)
            if f.sink >= 0 {
                falls[k].sink += min(dt, blink) / 4
                if falls[k].sink >= 1 { drop(k) }
                continue
            }
            let life = linger.lowerBound + (linger.upperBound - linger.lowerBound) * (body.build.y / 65521)
            let crowded = fallen > ceiling && f.age > 6
            guard f.age > life || crowded else { continue }
            let small = 1.9 * body.build.x * view.focal / max(0.1, simd_distance(middle, view.eye)) < 5
            if sights[Int(f.slot)].level < 0 || small || blind?(view.eye, middle) == true { drop(k) }
            else if f.age > life + 30 { falls[k].sink = 0 }
        }
        if !held && fallen > ceiling + 40 {
            var oldest = 0
            for k in 0..<fallen where falls[k].sink < 0 && (falls[oldest].sink >= 0 || falls[k].age > falls[oldest].age) { oldest = k }
            if falls[oldest].sink < 0 && falls[oldest].age > 6 { falls[oldest].sink = 0 }
        }
        for c in 0..<256 {
            let goal: Float = learnt[c] ? 1 : 0
            haze[c] = haze[c] < 0 || goal == 0 ? goal : min(1, haze[c] + blink)
        }
        var hook = 0
        for n in 0..<(count + fallen) {
            let i: Int, look: Int, p: SIMD3<Float>, size: Float
            var still: Float = 1e9
            if n < count {
                let f = figures[n], land = lands[Int(rows[n])]
                i = Int(rows[n])
                if f.flags & 2 == 0 { sights[i].level = -1; styles[i] = -1; continue }
                kin[i] = f.id >= 0x7F000000 ? 255 : min(254, f.company)
                look = pick(f.people, f.kind, f.role, f.seed, f.flags & 1 != 0)
                let folk = CrowdStock.folk[min(5, Int(f.people))].rawValue
                size = (f.people == 3 ? min(1.075, max(0.95, f.scale)) : f.scale) * ArmyPeople.height[folk]
                p = [f.x, f.y, f.z]
                var nod: Float = 0
                if f.opponentIndex >= 0 && Int(f.opponentIndex) < count && f.action >= 4 && f.action <= 9 {
                    let o = figures[Int(f.opponentIndex)], tall = o.scale * ArmyPeople.height[CrowdStock.folk[min(5, Int(o.people))].rawValue], gap = hypotf(o.x - f.x, o.z - f.z)
                    if gap < 8 { nod = min(0.45, max(-0.45, 0.8 * atan2f(o.y + 1.76 * tall - f.y - 1.76 * size, max(0.6, gap)))) }
                }
                nods[i] += (nod - nods[i]) * min(1, dt * 5)
                body[i] = CrowdBody(place: [f.x, f.y, f.z, f.heading + .pi], drive: [f.vx, f.vz, f.phase, f.fatigue], build: [size, Float(f.seed % 65521), f.girth, f.look], air: [land.z, land.w, 0, f.stride], extra: [land.x, land.y, nods[i], 0],
                                    code: [Int32(f.action < 40 ? f.action : 0) | Int32(f.flags) << 8, f.opponentIndex, looks[look].style | (looks[look].skin + Int32((f.seed >> 7) & 3)) << 4, Int32(folk)])
                while hook < clasps.count && clasps[hook].id < f.id { hook += 1 }
                let clasp = hook < clasps.count && clasps[hook].id == f.id ? clasps[hook] : nil, wish: Float = clasp?.empty == true ? 1 : 0
                bare[i] = sights[i].solved < 0 ? wish : bare[i] + min(blink * 2.5, max(-blink * 2.5, wish - bare[i]))
                body[i].air.z = -bare[i]
                past[i] = body[i]
                if let clasp, clasp.amount > 0 {
                    let to = grips[turn].contents().advanced(by: hook * 80).assumingMemoryBound(to: SIMD4<Float>.self)
                    to[0] = SIMD4(clasp.left, clasp.amount)
                    to[1] = SIMD4(clasp.right, clasp.bend)
                    to[2] = SIMD4(clasp.leftAlong, clasp.sink)
                    to[3] = SIMD4(clasp.rightAlong, clasp.twist)
                    to[4] = [bare[i], 0, 0, 0]
                    body[i].air.z = Float(hook + 1)
                }
                styles[i] = Int32(look)
            } else {
                let fall = falls[n - count]
                i = Int(fall.slot)
                look = Int(fall.look)
                var b = fall.body
                if fall.sink > 0 { let t = fall.sink * fall.sink * (3 - 2 * fall.sink); b.place.y -= 0.6 * t * b.build.x }
                p = [b.place.x, b.place.y, b.place.z]
                size = b.build.x
                b.drive = [0, 0, min(1, fall.age / 1.1), 0]
                b.code.x = fall.age < 1.1 ? 40 : 41
                body[i] = b
                if fall.sink < 0 && fall.age > 3 { still = clock - fall.age + 3 }
            }
            let middle = p + [0, size, 0]
            let away = simd_distance(middle, view.eye)
            var s = sights[i]
            let seen = view.holds(middle, size * (looks[look].style == 4 ? 4.5 : 1.6))
            let shade = !seen && away < 70 && view.holds(middle, 9)
            guard seen || shade else { s.level = -1; sights[i] = s; continue }
            let pixels = 1.9 * size * focal / max(0.1, away)
            if seen { heights[Self.bin(pixels)] += 1 }
            let share = uniform ? 1 : min(1, max(0, (crest / max(1, pixels) - 1) / 0.18)), limits = (plain + (tight - plain) * share) / thrift(pixels, view.bias)
            var goal = pixels > limits.x ? 0 : (pixels > limits.y ? 1 : (pixels > limits.z ? 2 : 3))
            if pixels > Self.tall[0] { wants.0 += 1 } else if pixels > Self.tall[1] { wants.1 += 1 } else if pixels > Self.tall[2] { wants.2 += 1 }
            if s.level >= 0 && goal != Int(s.level) {
                let edge = goal > Int(s.level) ? limits[goal - 1] * 0.9 : limits[Int(s.level) - 1] * 1.1
                if goal > Int(s.level) ? pixels > edge : pixels < edge { goal = Int(s.level) }
            }
            if haze[Int(kin[i])] < 0.4 { goal = max(goal, 2) }
            if s.level < 0 || !seen || jump { s = CrowdSight(level: Int8(goal), last: Int8(goal), fade: 1, hidden: s.hidden, solved: s.solved) }
            else {
                s.fade = min(1, s.fade + step)
                if s.fade < 1 { changing += 1 }
                if s.fade >= 1 && goal != Int(s.level) && changing < 60 { changing += 1; s.last = s.level; s.level = Int8(goal); s.fade = 0 }
            }
            let rate: Float = s.level < 2 || body[i].air.z > 0.5 ? 0 : (s.level == 2 ? 0.03 : (pixels > 16 ? 0.045 : 0.09))
            let due = still < 1e8 ? s.solved < still || s.solved > clock : held ? s.solved < 0 || clock - s.solved > 0.15 : clock - s.solved >= rate || s.solved > clock
            if s.solved < 0 { body[i].code.x |= 1 << 30 }
            place[i] = p
            if due && held { late += 1 }
            if due { fixed[i] = p; s.solved = clock - (rate > 0 && clock - s.solved < rate * 2 ? (clock - s.solved - rate) : 0); list[solves] = UInt32(i); solves += 1 }
            least = simd_min(least, p)
            most = simd_max(most, p)
            var level = Int(s.level), cast = false
            if seen {
                if s.fade < 1 {
                    if s.last == s.level || !emit(Int(s.last), i, look, -(1 - s.fade), false) { s.fade = 1 }
                    else {
                        if Int(s.last) >= caster { cast = true }
                        if emit(level, i, look, max(0.001, s.fade), false) { level += 10 }
                    }
                }
                while level < 4 && !emit(level, i, look, 1, false) { level += 1 }
                if level == 4 { missed += 1 }
                level %= 10
                cast = cast || level >= caster
            }
            if !cast { _ = emit(caster == 2 && level == 0 ? 2 : 3, i, look, 1, true) }
            sights[i] = s
        }
        for (k, want) in [wants.0, wants.1, wants.2].enumerated() {
            let goal = max(1, Float(want) / (Float(Self.caps[k]) * 0.8))
            squeeze[k] += (min(4, goal) - squeeze[k]) * min(1, blink * 3)
        }
        crest += (top() - crest) * min(1, blink * 3)
        solved = solves
        for level in 0..<4 {
            drawn[level] = tally[level]
            triangles[level] = (tally[4 + level * 2] + tally[5 + level * 2]) / 3
        }
        if let buffer = queue.makeCommandBuffer() {
            if let blit = buffer.makeBlitCommandEncoder() {
                for row in 0..<8 where drawn[row % 4] > 0 {
                    let level = row
                    blit.copy(from: marks[turn], sourceOffset: level * 4096 * 16, sourceBytesPerRow: 4096 * 16, sourceBytesPerImage: 4096 * 16, sourceSize: MTLSize(width: drawn[level % 4], height: 1, depth: 1), to: slots, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: level, z: 0))
                }
                blit.endEncoding()
            }
            if let encoder = buffer.makeComputeCommandEncoder() {
                var pulse = SIMD2<UInt32>(clock.bitPattern, fresh ? 1 : 0)
                fresh = false
                encoder.setComputePipelineState(solver)
                encoder.setBuffer(bodies[turn], offset: 0, index: 0)
                encoder.setBuffer(minds, offset: 0, index: 1)
                encoder.setBuffer(lists[turn], offset: 0, index: 2)
                encoder.setBytes(&pulse, length: 8, index: 3)
                encoder.setBuffer(grips[turn], offset: 0, index: 5)
                kits.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 4) }
                encoder.setTexture(bones, index: 0)
                if solves > 0 { encoder.dispatchThreads(MTLSize(width: solves, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)) }
                encoder.setComputePipelineState(copier)
                encoder.setBuffer(indices, offset: 0, index: 0)
                encoder.setBuffer(jobs[turn], offset: 0, index: 2)
                for lane in 0..<8 where tally[12 + lane] > 0 {
                    encoder.setBuffer(lane % 2 == 0 ? sinks[lane / 2] : veils[lane / 2], offset: 0, index: 1)
                    encoder.setBufferOffset((lane / 2 * 8000 + lane % 2 * 6400) * MemoryLayout<CrowdJob>.stride, index: 2)
                    encoder.dispatchThreadgroups(MTLSize(width: tally[12 + lane], height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
                }
                encoder.endEncoding()
            }
            let gate = gate
            buffer.addCompletedHandler { [weak self] done in
                self?.gpuTime = done.gpuEndTime - done.gpuStartTime
                gate.signal()
            }
            buffer.commit()
        } else { gate.signal() }
        for level in 0..<4 {
            let amount = triangles[level]
            let solid = tally[4 + level * 2] / 3, sheer = tally[5 + level * 2] / 3
            if elements[level].primitiveRange.length != solid { elements[level].primitiveRange = NSRange(location: 0, length: solid) }
            if sheers[level].primitiveRange.length != sheer { sheers[level].primitiveRange = NSRange(location: 0, length: sheer) }
            if nodes[level].isHidden != (amount == 0) { nodes[level].isHidden = amount == 0 }
        }
        let a = simd_float3(floorf(least.x / 12) * 12 - 3, floorf(least.y / 6) * 6 - 2, floorf(least.z / 12) * 12 - 3), b = simd_float3(ceilf(most.x / 12) * 12 + 3, ceilf(most.y / 6) * 6 + 4, ceilf(most.z / 12) * 12 + 3)
        if least.x < 1e8, a != low || b != high {
            low = a
            high = b
            for shape in shapes { shape.boundingBox = (min: SCNVector3(a), max: SCNVector3(b)) }
        }
    }
}
