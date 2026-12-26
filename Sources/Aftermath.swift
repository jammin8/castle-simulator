import AppKit
import Metal
import SceneKit
import simd

private typealias F2 = SIMD2<Float>
private typealias F3 = SIMD3<Float>
private typealias F4 = SIMD4<Float>

private let tau = 2 * Float.pi
private let bodyRings = [208, 112, 160]
private let bodyCount = 960
private let gearRings = [64, 60, 70, 38, 8]
private let gearCount = 480
private let arrowCount = 1600
private let craterCount = 24
private let puffCount = 9
private let mapOrigin = F2(-46, -38)
private let mapScale: Float = 6
private let mapWide = 552, mapDeep = 600
private let cellWide = 92, cellDeep = 100

private func shade(_ hex: Int) -> F3 {
    func channel(_ shift: Int) -> Float { powf(Float((hex >> shift) & 255) / 255, 2.2) }
    return F3(channel(16), channel(8), channel(0))
}

private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private struct Chance {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var v = state
        v = (v ^ (v >> 30)) &* 0xBF58476D1CE4E5B9
        v = (v ^ (v >> 27)) &* 0x94D049BB133111EB
        return Float((v ^ (v >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

private struct Livery {
    let primary, bright, deep, steel: F3
    let gold = shade(0x74603F), leather = shade(0x4B3728), wood = shade(0x6E553C), iron = shade(0x4C4E51)
    let skins = [shade(0xB08C70), shade(0x93694E), shade(0x674636), shade(0xA0785C)]
    init(_ attacker: Bool) {
        primary = shade(attacker ? 0x7A4035 : 0x3C626A)
        bright = shade(attacker ? 0x8A5A4A : 0x658285)
        deep = shade(attacker ? 0x41292A : 0x26383F)
        steel = shade(attacker ? 0x64625F : 0x7D8385)
    }
}

private struct Shape {
    var points: [F3] = [], normals: [F3] = [], colors: [F3] = []
    var keys: [F2] = [], extras: [F2] = []
    var indices: [UInt32] = []
    var slot: Float = 0
    var muddy = true

    mutating func add(_ p: F3, _ n: F3, _ c: F3, _ metal: Float = 0, _ extra: F2 = .zero) -> UInt32 {
        var tone = c
        if muddy {
            let salt = slot * 1.7
            let blotch = sinf(p.x * 17 + salt) * sinf(p.z * 13 - salt)
            tone = c * (0.92 + 0.2 * blotch)
            tone = simd_mix(tone, shade(0x382D20), F3(repeating: max(0.05, min(0.6, 0.46 - p.y * 2.4 + blotch * 0.25))))
        }
        points.append(p)
        normals.append(n)
        colors.append(tone)
        keys.append([slot, metal])
        extras.append(extra)
        return UInt32(points.count - 1)
    }

    mutating func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let i = Int(a), j = Int(b), k = Int(c)
        let facing = simd_cross(points[j] - points[i], points[k] - points[i])
        if simd_length_squared(facing) < 1e-14 { return }
        indices += simd_dot(facing, normals[i] + normals[j] + normals[k]) >= 0 ? [a, b, c] : [a, c, b]
    }

    mutating func quad(_ p: [F3], _ n: F3, _ c: F3, _ metal: Float = 0) {
        let i = p.map { add($0, n, c, metal) }
        tri(i[0], i[1], i[2])
        tri(i[0], i[2], i[3])
    }

    mutating func tube(_ path: [F3], _ radii: [Float], _ wide: F3, _ flat: Float, _ sides: Int, _ tones: [F3], _ metal: Float = 0) {
        var rows: [[UInt32]] = []
        for i in path.indices {
            let along = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
            var w = wide - along * simd_dot(wide, along)
            w = simd_length(w) > 0.05 ? simd_normalize(w) : simd_normalize(simd_cross(along, abs(along.y) < 0.8 ? F3(0, 1, 0) : F3(1, 0, 0)))
            let h = simd_cross(along, w)
            rows.append((0..<sides).map { k in
                let a = (Float(k) + 0.5) / Float(sides) * tau
                return add(path[i] + (w * cosf(a) + h * sinf(a) * flat) * radii[i], simd_normalize(w * cosf(a) + h * sinf(a) / flat), tones[min(i, tones.count - 1)], metal)
            })
        }
        for i in 0..<(rows.count - 1) {
            for k in 0..<sides {
                let n = (k + 1) % sides
                tri(rows[i][k], rows[i + 1][k], rows[i + 1][n])
                tri(rows[i][k], rows[i + 1][n], rows[i][n])
            }
        }
    }

    mutating func blob(_ center: F3, _ size: F3, _ axis: F3, _ rings: Int, _ sides: Int, _ from: Float, _ to: Float, _ tone: F3, _ metal: Float = 0) {
        let turn = simd_quatf(from: F3(0, 1, 0), to: simd_normalize(axis))
        var rows: [[UInt32]] = []
        for i in 0...rings {
            let b = from + (to - from) * Float(i) / Float(rings)
            rows.append((0..<sides).map { k in
                let a = Float(k) / Float(sides) * tau
                let n = F3(cosf(a) * sinf(b), cosf(b), sinf(a) * sinf(b))
                return add(center + turn.act(n * size), turn.act(simd_normalize(n / size)), tone, metal)
            })
        }
        for i in 0..<rings {
            for k in 0..<sides {
                let n = (k + 1) % sides
                tri(rows[i][k], rows[i + 1][k], rows[i + 1][n])
                tri(rows[i][k], rows[i + 1][n], rows[i][n])
            }
        }
    }

    mutating func sheet(_ rows: Int, _ columns: Int, _ point: (Float, Float) -> F3, _ tone: (Int, Int) -> F3, _ metal: (Int, Int) -> Float = { _, _ in 0 }) {
        for r in 0..<rows {
            for c in 0..<columns {
                let u0 = Float(c) / Float(columns), u1 = Float(c + 1) / Float(columns)
                let v0 = Float(r) / Float(rows), v1 = Float(r + 1) / Float(rows)
                let p = [point(u0, v0), point(u1, v0), point(u1, v1), point(u0, v1)]
                var n = simd_cross(p[2] - p[0], p[3] - p[1])
                guard simd_length(n) > 1e-7 else { continue }
                n = simd_normalize(n) * (n.y < 0 ? -1 : 1)
                quad(p, n, tone(r, c), metal(r, c))
            }
        }
    }

    func node(_ label: String, _ material: SCNMaterial, _ order: Int) -> SCNNode {
        func source<T>(_ values: [T], _ kind: SCNGeometrySource.Semantic, _ width: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: values.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: kind, vectorCount: values.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let mesh = SCNGeometry(
            sources: [source(points, .vertex, 3), source(normals, .normal, 3), source(colors, .color, 3), source(keys, .texcoord, 2), source(extras, .texcoord, 2)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        mesh.materials = [material]
        let bounds = (SCNVector3(-52, -60, -46), SCNVector3(52, 140, 78))
        mesh.boundingBox = bounds
        let node = SCNNode(geometry: mesh)
        node.boundingBox = bounds
        node.name = label
        node.castsShadow = false
        node.renderingOrder = order
        node.isHidden = true
        return node
    }
}

private func sculptBody(_ s: inout Shape, slot: Int, attacker: Bool, kind: Int, fine: Bool) {
    var dice = Chance(state: UInt64(slot) &* 7919 &+ 17)
    let look = Livery(attacker)
    s.slot = Float(slot)
    let pose = slot % 6
    let mirror: Float = dice.unit() < 0.5 ? -1 : 1
    func j(_ x: Float, _ y: Float, _ z: Float) -> F3 {
        F3((x + dice.span(-0.05, 0.05)) * mirror, max(0.055, y + dice.span(-0.012, 0.012)), z + dice.span(-0.05, 0.05))
    }
    let tilt: Float = [0, 0.1, 1.25, 0.12, -0.08, 0.72][pose]
    let wide = simd_normalize(F3(cosf(tilt) * mirror, sinf(tilt), 0))
    let lift: Float = 0.15 + 0.07 * abs(sinf(tilt))
    let bend = dice.span(-0.09, 0.09)
    let hips = F3(0, lift, 0.02), waist = F3(bend * 0.4, lift, -0.16)
    let chest = F3(bend, lift + 0.015, -0.36), neck = F3(bend * 1.4, lift - 0.02, -0.54)
    let head = F3(bend * 1.5 + dice.span(-0.06, 0.06), pose == 2 ? 0.13 : 0.12, -0.70)
    var knees: [F3], ankles: [F3], elbows: [F3], hands: [F3]
    switch pose {
    case 0:
        knees = [j(-0.2, 0.09, 0.44), j(0.24, 0.12, 0.42)]
        ankles = [j(-0.25, 0.06, 0.85), j(0.34, 0.06, 0.8)]
        elbows = [j(-0.45, 0.07, -0.5), j(0.46, 0.07, -0.3)]
        hands = [j(-0.66, 0.06, -0.7), j(0.68, 0.06, -0.2)]
    case 1:
        knees = [j(-0.1, 0.08, 0.45), j(0.38, 0.09, 0.22)]
        ankles = [j(-0.12, 0.06, 0.88), j(0.3, 0.06, 0.6)]
        elbows = [j(-0.3, 0.07, -0.74), j(0.42, 0.07, -0.3)]
        hands = [j(-0.2, 0.06, -1.0), j(0.4, 0.06, -0.05)]
    case 2:
        knees = [j(0.36, 0.09, 0.24), j(0.3, 0.2, 0.3)]
        ankles = [j(0.16, 0.06, 0.62), j(0.06, 0.1, 0.66)]
        elbows = [j(0.3, 0.07, -0.42), j(0.28, 0.24, -0.26)]
        hands = [j(0.46, 0.06, -0.64), j(0.42, 0.08, -0.1)]
    case 3:
        knees = [j(-0.16, 0.44, 0.32), j(0.2, 0.09, 0.44)]
        ankles = [j(-0.18, 0.07, 0.52), j(0.26, 0.06, 0.86)]
        elbows = [j(-0.38, 0.09, -0.24), j(0.48, 0.07, -0.52)]
        hands = [F3(-0.02, lift + 0.18, -0.24), j(0.6, 0.06, -0.8)]
    case 4:
        knees = [j(-0.13, 0.08, 0.46), j(0.14, 0.08, 0.46)]
        ankles = [j(-0.2, 0.06, 0.88), j(0.1, 0.06, 0.9)]
        elbows = [j(-0.34, 0.07, -0.18), j(0.36, 0.07, -0.56)]
        hands = [j(-0.3, 0.06, 0.12), j(0.22, 0.06, -0.86)]
    default:
        knees = [j(0.05, 0.09, 0.44), j(0.34, 0.12, 0.34)]
        ankles = [j(-0.04, 0.06, 0.86), j(0.46, 0.06, 0.72)]
        elbows = [j(-0.34, 0.07, -0.6), j(0.46, 0.13, -0.5)]
        hands = [j(-0.52, 0.06, -0.86), j(0.66, 0.06, -0.38)]
    }
    let plated = kind == 2 || (kind == 0 && dice.unit() < 0.45)
    let trunk = kind == 1 ? look.leather * 1.2 : (plated ? look.steel : look.iron)
    let shine: Float = kind == 1 ? 0 : 0.5
    let sides = fine ? 6 : 4
    if fine {
        s.tube([hips, waist, chest, neck, neck + (neck - chest) * 0.2], [0.17, 0.185, 0.225, 0.17, 0.05], wide, 0.68, sides, [trunk, look.leather, trunk, trunk], shine)
        s.tube([waist, hips + F3(0, -0.005, 0.08), hips + F3(0, -0.03, 0.34)], [0.2, 0.225, 0.27], wide, 0.58, sides, [look.leather, look.primary, look.primary, look.deep])
        if dice.unit() < 0.6 {
            let front = simd_normalize(simd_cross(wide, F3(0, 0, 1))) * (pose == 1 || pose == 4 ? -1 : 1)
            let up = front.y < 0 ? -front : front
            s.sheet(3, 1, { u, v in
                let base = simd_mix(neck, hips, F3(repeating: v)) + wide * (u - 0.5) * 0.24
                return base + up * (0.162 - 0.05 * abs(v - 0.4) + 0.012 * sinf(v * 9))
            }, { r, _ in r == 1 ? look.bright : look.primary })
        }
    } else {
        s.tube([hips + F3(0, 0, 0.3), waist, chest, neck], [0.25, 0.2, 0.225, 0.1], wide, 0.62, sides, [look.primary, look.primary, trunk, trunk], shine * 0.5)
    }
    for i in 0..<2 {
        let side: Float = i == 0 ? -1 : 1
        let hip = hips + wide * side * 0.1 * mirror + F3(0, -0.02, 0.06)
        let shoulder = simd_mix(chest, neck, F3(repeating: 0.45)) + wide * side * 0.2 * mirror
        let greave = plated ? look.steel * 0.9 : look.leather * 0.8
        if fine {
            s.tube([hip, knees[i], knees[i] + (ankles[i] - knees[i]) * 0.12, ankles[i]], [0.098, 0.075, 0.074, 0.05], wide, 1, 4, [look.leather, greave, greave, greave], plated ? 0.3 : 0)
            let toe = pose == 1 || pose == 4 ? F3(side * 0.05, -0.01, 0.2) : F3(side * 0.09, 0.12, 0.07)
            s.tube([ankles[i] - F3(0, 0, 0.02), ankles[i] + toe], [0.062, 0.04], wide, 0.9, 4, [look.leather * 0.5])
            s.tube([shoulder, elbows[i], hands[i], hands[i] + simd_normalize(hands[i] - elbows[i]) * 0.09], [0.075, 0.056, 0.042, 0.03], wide, 1, 4, [look.deep, kind == 1 ? look.leather : look.steel * 0.85, look.leather, look.leather], kind == 1 ? 0 : 0.25)
            if kind != 1 {
                s.blob(shoulder, F3(repeating: 0.105), wide * side * mirror + F3(0, 0.4, 0), 1, 5, 0.1, 1.5, look.steel, 0.5)
            }
        } else {
            s.tube([hip, knees[i], ankles[i]], [0.1, 0.075, 0.06], wide, 1, 3, [look.leather, greave])
            s.tube([shoulder, elbows[i], hands[i]], [0.08, 0.058, 0.045], wide, 1, 3, [look.deep, look.leather])
        }
    }
    let crown = simd_normalize(head - neck + F3(0, 0, -0.05))
    let bare = dice.unit() < 0.35
    let skin = look.skins[min(3, Int(dice.unit() * 4))]
    if fine {
        s.blob(head, F3(0.092, 0.12, 0.105), crown, 3, 6, 0.05, 3.1, skin * 0.8)
        if bare {
            s.blob(head + crown * 0.012, F3(0.104, 0.125, 0.115), crown, 2, 6, 0.05, 1.35, look.leather * dice.span(0.3, 0.9))
        } else if kind == 1 {
            s.blob(head, F3(0.125, 0.15, 0.13), crown, 2, 6, 0.05, 1.9, dice.unit() < 0.5 ? look.primary : look.deep)
        } else {
            s.blob(head + crown * 0.01, F3(0.128, 0.165, 0.135), crown, 2, 7, 0.05, 1.75, look.steel, 0.55)
        }
        if dice.unit() < (kind == 2 ? 0.3 : 0.17) {
            let seed = dice.unit() * 9, lean = dice.span(-0.25, 0.25)
            s.sheet(3, 3, { u, v in
                let x = (u - 0.5) * (0.5 + v * 0.45) + lean * v
                let ruffle = 0.026 + 0.02 * (1 + sinf(u * 11 + seed + v * 2)) * (0.4 + v)
                return F3(x + bend, ruffle, -0.52 + v * 1.0 + 0.03 * sinf(u * 7 + seed))
            }, { _, c in c % 2 == 0 ? look.primary : look.deep })
        }
    } else {
        s.blob(head, F3(0.12, 0.15, 0.125), crown, 2, 4, 0.05, 3.1, bare ? skin * 0.6 : (kind == 1 ? look.deep : look.steel), bare || kind == 1 ? 0 : 0.4)
    }
}

private func sculptGear(_ s: inout Shape, slot: Int, attacker: Bool, style: Int) {
    var dice = Chance(state: UInt64(slot) &* 104729 &+ 5)
    let look = Livery(attacker)
    s.slot = Float(slot)
    let up = F3(0, 1, 0), side = F3(1, 0, 0)
    switch style {
    case 0:
        let half: F2 = attacker ? [0.35, 0.35] : (slot % 3 == 0 ? [0.34, 0.6] : [0.29, 0.49])
        let round = attacker, tower = !attacker && slot % 3 == 0
        func width(_ v: Float) -> Float {
            if round { return sqrtf(max(0, 1 - v * v)) }
            if tower { return v > 0.8 ? 1 - (v - 0.8) * 1.2 : 1 }
            return v > 0.2 ? 1 - 0.18 * (v - 0.2) : sqrtf(max(0, 1 - powf((0.2 - v) / 1.2, 2)))
        }
        func at(_ u: Float, _ v: Float, _ h: Float = 0) -> F3 {
            let y = v * 2 - 1, x = (u * 2 - 1) * width(v * 2 - 1)
            return F3(x * half.x, 0.045 + h + (round ? 0.09 * (1 - x * x - y * y) : 0.12 * (1 - x * x)), -y * half.y)
        }
        s.sheet(7, 6, { at($0, $1) }, { r, c in
            if r == 0 || r == 6 || c == 0 || c == 5 { return look.gold }
            return (r < 3) == (c < 3) ? look.primary : look.deep
        }, { r, c in r == 0 || r == 6 || c == 0 || c == 5 ? 0.45 : 0 })
        for k in 0..<(attacker ? 2 : 6) {
            if attacker {
                for sign: Float in [-1, 1] {
                    let low = 0.52 - Float(k) * 0.2
                    s.quad([at(0.5, low + 0.2, 0.012), at(0.5 + sign * 0.24, low, 0.012), at(0.5 + sign * 0.24, low - 0.1, 0.012), at(0.5, low + 0.08, 0.012)], up, look.gold * 0.8, 0.12)
                }
            } else {
                let a = Float(k) * tau / 6
                func ray(_ r: Float, _ o: Float) -> F3 { at(0.5 + sinf(a + o) * r, 0.52 + cosf(a + o) * r * 0.72, 0.012) }
                s.quad([ray(0.05, 0), ray(0.15, 0.35), ray(0.31, 0), ray(0.15, -0.35)], up, look.gold * 0.8, 0.12)
            }
        }
        s.blob(at(0.5, 0.5), F3(0.075, 0.06, 0.075), up, 2, 7, 0.05, 1.55, look.steel, 0.55)
    case 1:
        let axis = simd_normalize(F3(1, dice.span(-0.1, 0.35), 0))
        s.blob(F3(0, 0.12, 0), F3(0.128, 0.17, 0.135), axis, 4, 9, 0.03, 1.62, look.steel, 0.55)
        s.blob(F3(0, 0.12, 0), F3(0.116, 0.15, 0.122), axis, 2, 9, 0.3, 1.62, look.iron * 0.25)
        if slot % 4 == 0 {
            s.sheet(1, 5, { u, v in
                let a = -0.2 + u * 1.9
                return F3(0, 0.12, 0) + simd_quatf(from: up, to: axis).act(F3(0, cosf(a) * (0.17 + v * 0.07), sinf(a) * (0.135 + v * 0.07)))
            }, { _, c in c % 2 == 0 ? look.bright : look.primary })
        }
    case 2:
        let snap = dice.span(0.35, 1.0), skew = dice.span(0.25, 0.9), gap = dice.span(0.02, 0.18)
        let first = F3(0, 0.024, 0.95), split = F3(0, 0.03, 0.95 - snap)
        s.tube([first, split, split + F3(0.01, 0.012, -0.07)], [0.021, 0.02, 0.004], side, 1, 4, [look.wood])
        let heading = F3(sinf(skew), 0, -cosf(skew))
        let start = split + F3(gap, 0, -gap)
        let tip = start + heading * (2.05 - snap)
        s.tube([start - heading * 0.06 + F3(0, 0.014, 0), start, tip], [0.003, 0.02, 0.018], side, 1, 4, [look.wood])
        s.tube([tip - heading * 0.05, tip + heading * 0.03], [0.034, 0.028], side, 1, 5, [look.gold], 0.45)
        s.tube([tip, tip + heading * 0.1, tip + heading * 0.32], [0.02, 0.052, 0.002], simd_cross(up, heading), 0.28, 4, [look.steel * 1.2], 0.55)
        for i in 0..<2 {
            let p = split + F3(dice.span(-0.12, 0.16), -0.012, dice.span(-0.16, 0.1))
            s.tube([p, p + F3(dice.span(-0.1, 0.1), 0.01, 0.09)], [0.012, 0.002], side, 1, 3, [look.wood * (1.2 + Float(i) * 0.2)])
        }
    case 3:
        if slot % 3 == 0 {
            s.tube((0...6).map { i in
                let t = Float(i) / 3 - 1
                return F3(0.24 * t * t, 0.025, t * 0.62)
            }, [0.012, 0.018, 0.024, 0.027, 0.024, 0.018, 0.012], up, 1, 4, [look.wood, look.wood, look.wood, look.leather, look.wood])
            s.tube([F3(0.24, 0.02, -0.62), F3(0.21, 0.015, 0), F3(0.24, 0.02, 0.62)], [0.005, 0.005, 0.005], up, 1, 3, [shade(0xB3A68A)])
        } else if slot % 3 == 1 {
            s.tube([F3(0, 0.03, 0.16), F3(0, 0.03, 0)], [0.022, 0.022], side, 1, 4, [look.leather])
            s.tube([F3(-0.11, 0.03, -0.01), F3(0.11, 0.03, -0.01)], [0.024, 0.024], up, 1, 4, [look.gold], 0.45)
            s.tube([F3(0, 0.03, 0), F3(0, 0.026, -0.62), F3(0, 0.022, -0.82)], [0.045, 0.038, 0.002], side, 0.25, 4, [look.steel * 1.3], 0.6)
        } else {
            s.tube([F3(0, 0.03, 0.55), F3(0, 0.03, -0.55)], [0.023, 0.021], side, 1, 4, [look.wood])
            for sign: Float in [-1, 1] {
                s.quad([F3(0, 0.045, -0.36), F3(sign * 0.23, 0.035, -0.26), F3(sign * 0.23, 0.035, -0.6), F3(0, 0.045, -0.5)], up, look.steel * 0.8, 0.3)
            }
        }
    default:
        s.tube([F3(0, 0.035, 1.9), F3(0, 0.05, 0), F3(0, 0.04, -1.7)], [0.03, 0.028, 0.025], side, 1, 5, [look.wood])
        s.tube([F3(0, 0.05, -1.68), F3(0, 0.05, -1.78), F3(0, 0.05, -2.05)], [0.05, 0.075, 0.003], side, 0.4, 5, [look.gold], 0.5)
        let seed = dice.unit() * 7
        s.sheet(6, 10, { u, v in
            let edge = 1.55 - 0.4 * (1 - abs(v * 2 - 1))
            let fold = 0.03 + 0.035 * (1 + sinf(u * 9 + seed + v * 2.4)) * (0.35 + 0.65 * u)
            return F3(0.02 + u * edge * 0.92, fold, -1.6 + v * 1.15 + u * 0.28 + 0.06 * sinf(u * 5 + seed))
        }, { r, c in
            if r == 0 || r == 5 || c == 9 || c == 0 { return look.gold }
            let du = Float(c) - 4.0, dv = Float(r) - 2.5
            return (attacker ? abs(dv * 1.6 - abs(du) + 1) < 0.9 : abs(du) * abs(dv) < 0.8 && abs(du) + abs(dv) < 3.2) ? look.gold : look.primary
        })
    }
}

private func sculptArrow(_ s: inout Shape, slot: Int) {
    s.slot = Float(slot)
    s.muddy = false
    let wood = shade(0x9A835F)
    let plume = Livery(slot % 2 == 0).bright * 1.5
    let bottom = (0..<3).map { k -> UInt32 in
        let a = Float(k) * tau / 3
        return s.add(F3(cosf(a) * 0.011, -0.08, sinf(a) * 0.011), F3(cosf(a), 0, sinf(a)), wood * 0.55, 0, [1, 0])
    }
    let top = (0..<3).map { k -> UInt32 in
        let a = Float(k) * tau / 3
        return s.add(F3(cosf(a) * 0.011, 0.52, sinf(a) * 0.011), F3(cosf(a), 0, sinf(a)), wood, 0, [1, 0])
    }
    for k in 0..<3 {
        let n = (k + 1) % 3
        s.tri(bottom[k], top[k], top[n])
        s.tri(bottom[k], top[n], bottom[n])
    }
    for k in 0..<2 {
        let d = k == 0 ? F3(1, 0, 0) : F3(0, 0, 1), n = k == 0 ? F3(0, 0, 1) : F3(1, 0, 0)
        s.quad([d * -0.036 + F3(0, 0.38, 0), d * 0.036 + F3(0, 0.38, 0), d * 0.03 + F3(0, 0.51, 0), d * -0.03 + F3(0, 0.51, 0)], n, k == 0 ? plume : shade(0xB3A68A))
    }
}

private func sculptCrater(_ s: inout Shape, slot: Int) {
    var dice = Chance(state: UInt64(slot) &* 31337 &+ 3)
    s.slot = Float(slot)
    s.muddy = false
    let sides = 36
    let radii: [Float] = [0.001, 0.2, 0.38, 0.54, 0.68, 0.79, 0.88, 0.98, 1.12, 1.32, 1.62]
    let heights: [Float] = [0.02, 0.03, 0.07, 0.2, 0.55, 0.9, 1, 0.72, 0.34, 0.1, 0]
    let phases = (0..<5).map { _ in dice.unit() * tau }
    func wave(_ a: Float) -> Float {
        0.5 + 0.2 * sinf(a * 3 + phases[0]) + 0.15 * sinf(a * 5 + phases[1]) + 0.15 * sinf(a * 9 + phases[2])
    }
    func spot(_ i: Int, _ k: Int) -> F3 {
        let a = Float(k % sides) / Float(sides) * tau
        let r = radii[i] * (1 + (wave(a) - 0.5) * 0.24 * ramp(0.1, 0.8, radii[i]))
        let rough = 0.7 + 0.6 * wave(a * 2 + 1) + 0.13 * sinf(a * 13 + Float(i) * 2 + phases[3])
        return F3(cosf(a) * r, heights[i] * (i > 3 ? rough : 1), sinf(a) * r)
    }
    var rows: [[UInt32]] = []
    for i in radii.indices {
        rows.append((0..<sides).map { k in
            let p = spot(i, k)
            let a = spot(min(i + 1, radii.count - 1), k) - spot(max(i - 1, 0), k)
            let b = spot(i, k + 1) - spot(i, k + sides - 1)
            var n = i == 0 ? F3(0, 1, 0) : simd_cross(b, a)
            n = simd_length(n) > 1e-6 ? simd_normalize(n) : F3(0, 1, 0)
            if n.y < 0 { n = -n }
            return s.add(p, n, F3(repeating: 1), 0, [radii[i], heights[i]])
        })
    }
    for i in 0..<(rows.count - 1) {
        for k in 0..<sides {
            let n = (k + 1) % sides
            s.tri(rows[i][k], rows[i + 1][k], rows[i + 1][n])
            s.tri(rows[i][k], rows[i + 1][n], rows[i][n])
        }
    }
    for _ in 0..<54 {
        let a = dice.unit() * tau, r = 0.8 + 2.1 * powf(dice.unit(), 1.7)
        let land = F2(cosf(a), sinf(a)) * r
        let size = (0.022 + 0.075 * powf(dice.unit(), 2.5)) * (r > 1.8 ? 0.7 : 1)
        let spin = simd_quatf(angle: dice.unit() * tau, axis: simd_normalize(F3(dice.span(-1, 1), 1, dice.span(-1, 1))))
        let tone = simd_mix(F3(0.05, 0.034, 0.022), F3(0.115, 0.078, 0.047), F3(repeating: dice.unit()))
        let corners = [F3(1, 0, 0), F3(0, 0, 1), F3(-1, 0, 0), F3(0, 0, -1), F3(0, 1, 0), F3(0, -1, 0)].map { d -> UInt32 in
            var p = spin.act(d * dice.span(0.7, 1.25)) * size
            p.y = p.y * 0.75 + size * 0.3
            return s.add(p, simd_normalize(spin.act(d)), tone, 1, land)
        }
        for k in 0..<4 {
            s.tri(corners[k], corners[(k + 1) % 4], corners[4])
            s.tri(corners[k], corners[(k + 1) % 4], corners[5])
        }
    }
}

private let slotReader = """
uint afterSlot = uint(_geometry.texcoords[0].x + 0.5);
uint2 afterCell = uint2((afterSlot & 63u) * 4u, afterSlot >> 6);
float4 afterA = afterSlots.read(afterCell);
float4 afterB = afterSlots.read(afterCell + uint2(1, 0));
float4 afterC = float4(0.0);
float4 afterD = float4(0.0);
if (afterB.z > 0.0) {
    afterC = afterSlots.read(afterCell + uint2(2, 0));
    afterD = afterSlots.read(afterCell + uint2(3, 0));
}
float2 afterSlope = float2(floor(afterD.w / 4096.0), fmod(afterD.w, 4096.0)) / 512.0 - 2.0;
if (afterD.w < 1.0) { afterSlope = float2(0.0); }
float afterAge = afterClock.x - afterB.w;
float afterGone = saturate((afterClock.x - afterC.w) / 6.0);
bool afterLive = afterB.z > 0.0 && afterAge >= 0.0 && afterGone < 1.0;
"""

private let relicGeometry = """
#pragma arguments
texture2d<float> afterSlots;
float4 afterClock;
float4 afterLens;
#pragma varyings
float3 afterTone;
float2 afterFinish;
#pragma body
\(slotReader)
float afterSpan = length(scn_frame.inverseViewTransform[3].xyz - afterA.xyz);
afterLive = afterLive && afterSpan >= afterLens.x && afterSpan < afterLens.y;
if (!afterLive) {
    _geometry.position.xyz = float3(0.0, -4000.0, 0.0);
} else {
    float3 p = _geometry.position.xyz;
    float3 n = _geometry.normal;
    p += n * _geometry.texcoords[1].x * clamp(afterSpan * 0.0011 - 0.009, 0.0, 0.034);
    p *= afterB.z;
    float fall = 1.0 - smoothstep(0.0, 1.0, afterAge * afterAge / 0.3);
    float lean = afterD.x * fall;
    float pivot = 0.42 * step(0.001, afterD.x);
    float cl = cos(lean), sl = sin(lean);
    p.z -= pivot;
    p = float3(p.x, p.y * cl - p.z * sl, p.y * sl + p.z * cl);
    n = float3(n.x, n.y * cl - n.z * sl, n.y * sl + n.z * cl);
    p.z += pivot;
    float pitch = afterB.x + afterD.y * exp(-afterAge * 9.0) * sin(afterAge * 70.0) * 0.12;
    float cp = cos(pitch), sp = sin(pitch), cr = cos(afterB.y), sr = sin(afterB.y);
    p = float3(p.x * cr - p.y * sr, p.x * sr + p.y * cr, p.z);
    n = float3(n.x * cr - n.y * sr, n.x * sr + n.y * cr, n.z);
    p = float3(p.x, p.y * cp - p.z * sp, p.y * sp + p.z * cp);
    n = float3(n.x, n.y * cp - n.z * sp, n.y * sp + n.z * cp);
    float cy = cos(afterA.w), sy = sin(afterA.w);
    p = float3(p.x * cy + p.z * sy, p.y, p.z * cy - p.x * sy);
    n = float3(n.x * cy + n.z * sy, n.y, n.z * cy - n.x * sy);
    p.y += dot(p.xz, afterSlope);
    n = normalize(float3(n.x - afterSlope.x * n.y, n.y, n.z - afterSlope.y * n.y));
    p += afterA.xyz;
    p.y -= afterGone * afterD.z;
    _geometry.position.xyz = p;
    _geometry.normal = n;
}
out.afterTone = _geometry.color.rgb * afterC.rgb;
out.afterFinish = float2(_geometry.texcoords[0].y, 0.0);
"""

private let relicSurface = """
#pragma varyings
float3 afterTone;
float2 afterFinish;
#pragma body
_surface.diffuse = float4(in.afterTone, 1.0);
_surface.transparent = float4(1.0);
_surface.metalness = in.afterFinish.x;
_surface.roughness = mix(0.76, 0.50, saturate(in.afterFinish.x * 2.0));
"""

private let stainGeometry = """
#pragma arguments
texture2d<float> afterSlots;
float4 afterClock;
#pragma varyings
float4 afterMark;
#pragma body
\(slotReader)
float2 afterUV = _geometry.texcoords[1];
if (!afterLive) {
    _geometry.position.xyz = float3(0.0, -4000.0, 0.0);
} else {
    float2 p = _geometry.position.xz * afterB.z;
    float cy = cos(afterA.w), sy = sin(afterA.w);
    p = float2(p.x * cy + p.y * sy, p.y * cy - p.x * sy);
    _geometry.position.xyz = float3(p.x + afterA.x, afterA.y + 0.04 + dot(p, afterSlope), p.y + afterA.z);
}
float afterHeavy = afterSlot < 960u ? 1.0 : 0.0;
out.afterMark = float4(afterUV, float(afterSlot) + 1.0, smoothstep(0.1, 0.5, afterAge) * (1.0 - afterGone) * (afterHeavy > 0.5 ? 1.0 + smoothstep(1.0, 9.0, afterAge) * 0.98 : 0.8));
"""

private let stainSurface = """
#pragma varyings
float4 afterMark;
#pragma body
float2 q = in.afterMark.xy;
float seed = in.afterMark.z;
float strength = in.afterMark.w;
float contact = 1.0 - smoothstep(0.2, 1.0, length(q * float2(1.35, 1.0)));
float grown = saturate(strength - 1.0);
float2 centre = 0.32 * float2(sin(seed * 5.1), cos(seed * 3.7) - 0.4);
float2 away = q - centre;
float turn = atan2(away.y, away.x);
float edge = 0.30 + 0.07 * sin(turn * 3.0 + seed) + 0.05 * sin(turn * 7.0 - seed * 2.0);
float pool = (1.0 - smoothstep(edge * 0.45, edge * (0.6 + 0.6 * grown), length(away))) * grown * step(0.35, fract(seed * 0.377));
float alpha = saturate(contact * 0.72 * saturate(strength) + pool * 0.34);
_surface.diffuse = float4(mix(float3(0.006, 0.006, 0.008), float3(0.011, 0.007, 0.006), pool), alpha);
"""

private let groundGeometry = """
#pragma arguments
texture2d<float> afterCells;
#pragma body
uint2 afterCell = uint2(_geometry.texcoords[0]);
if (afterCells.read(afterCell).r < 0.5) { _geometry.position.xyz = float3(0.0, -4000.0, 0.0); }
"""

private let bumpCode = """
float3 dpx = dfdx(_surface.position);
float3 dpy = dfdy(_surface.position);
float3 r1 = cross(dpy, _surface.normal);
float3 r2 = cross(_surface.normal, dpx);
float area = dot(dpx, r1);
float3 slope = sign(area) * (dfdx(relief) * r1 + dfdy(relief) * r2) * depth;
float bend = length(slope) / max(abs(area), 1e-7);
_surface.normal = normalize(mix(_surface.normal, normalize(abs(area) * _surface.normal - slope), 1.0 / (1.0 + bend * 0.4)));
"""

private let groundSurface = """
#pragma arguments
texture2d<float> afterMap;
texture2d<float> afterNoise;
float4 afterClock;
#pragma declaration
constexpr sampler afterClamp(filter::linear, address::clamp_to_edge);
constexpr sampler afterRepeat(filter::linear, mip_filter::linear, address::repeat);
#pragma body
float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
float span = length(_surface.position);
float2 spot = (wp.xz - float2(-46.0, -38.0)) * 6.0;
float4 mark = afterMap.sample(afterClamp, spot / float2(552.0, 600.0));
if (mark.r + mark.g + mark.a < 0.02) { discard_fragment(); }
float3 broad = afterNoise.sample(afterRepeat, wp.xz * 0.083).rgb;
float3 fine = afterNoise.sample(afterRepeat, wp.zx * 0.47 + 0.3).rgb;
float churn = mark.r;
float mud = smoothstep(0.12, 0.62, churn + (broad.r - 0.5) * 0.62 + (fine.g - 0.5) * 0.34) * smoothstep(0.02, 0.16, churn);
float rut = smoothstep(0.12, 0.6, mark.a + (fine.r - 0.5) * 0.22);
float burn = smoothstep(0.08, 0.75, mark.g + (fine.g - 0.5) * 0.45 + (broad.g - 0.5) * 0.2);
float prints = 0.0;
float kerb = 0.0;
float sharp = 1.0 - smoothstep(14.0, 30.0, span);
if (sharp > 0.0 && churn > 0.12) {
    float2x2 skew = float2x2(float2(0.82, 0.572), float2(-0.572, 0.82));
    float2 g = skew * wp.xz * 5.4;
    float2 cell = floor(g);
    float h = fract(sin(dot(cell, float2(12.99, 78.23))) * 43758.5);
    float k = fract(h * 91.7);
    float2 middle = (transpose(skew) * (cell + 0.5) / 5.4 - float2(-46.0, -38.0)) * 6.0;
    float4 here = afterMap.read(uint2(clamp(middle, float2(0.0), float2(551.0, 599.0))));
    float turn = here.b * 6.2832 + (k - 0.5) * 0.8;
    float ct = cos(turn), st = sin(turn);
    float2 d = transpose(skew) * (fract(g) - 0.5 - (float2(h, k) - 0.5) * 0.36) / 5.4;
    float2 q = float2(d.x * ct - d.y * st, d.x * st + d.y * ct) + (fine.rg - 0.5) * 0.02;
    float press = min(length((q - float2(0.0, -0.016)) / float2(0.022, 0.039)), length((q - float2(0.0, 0.041)) / float2(0.017, 0.020)));
    float shown = step(0.16 + k * 0.7, here.r * 1.15) * (0.35 + 0.65 * h) * (1.0 - 0.6 * smoothstep(0.62, 0.95, here.r));
    prints = (1.0 - smoothstep(0.45, 1.1, press)) * shown;
    kerb = (1.0 - smoothstep(0.0, 0.4, abs(press - 1.3))) * shown;
    prints *= sharp;
    kerb *= sharp;
}
float soaked = afterClock.y;
float hollow = (1.0 - broad.b) * 0.62 + (1.0 - fine.r) * 0.16 + rut * 0.15 + prints * 0.10 + churn * 0.20;
float water = smoothstep(0.80 - 0.15 * soaked, 0.86 - 0.15 * soaked, hollow) * smoothstep(0.30, 0.62, max(churn, mark.a)) * smoothstep(0.02, 0.25, soaked);
float3 earth = mix(float3(0.030, 0.021, 0.014), float3(0.080, 0.054, 0.033), fine.r * 0.55 + broad.g * 0.45);
earth *= 0.80 + 0.40 * fine.b;
earth *= (1.0 - 0.5 * prints + 0.06 * kerb) * (0.72 + 0.28 * broad.g);
earth = mix(earth, float3(0.036, 0.026, 0.018), rut * 0.5);
float3 color = mix(earth, float3(0.013, 0.012, 0.012) * (0.7 + 0.8 * fine.b), burn * 0.88);
water *= (1.0 - burn * 0.6) * smoothstep(0.965, 0.993, dot(_surface.normal, scn_frame.viewTransform[1].xyz));
color = mix(color * 2.1, float3(0.022, 0.026, 0.032), water);
float alpha = max(max(mud * 0.93, max(prints * 0.75, rut * 0.9) * smoothstep(0.03, 0.12, churn + mark.a)), burn * 0.9);
alpha = max(alpha, water);
if (alpha < 0.01) { discard_fragment(); }
float relief = (fine.r * 0.7 + fine.b * 0.5) - prints * 1.0 + kerb * 0.16 - rut * 0.6;
relief = mix(relief, 0.0, water);
float depth = 0.032 * (1.0 - smoothstep(30.0, 110.0, span) * 0.7);
_surface.diffuse = float4(color, alpha);
\(bumpCode)
float3 toward = normalize(-_surface.position);
float glance = pow(1.0 - saturate(dot(toward, _surface.normal)), 3.0);
float tilt = dot(_surface.normal - scn_frame.viewTransform[1].xyz, float3(0.6, 1.0, 0.4));
_surface.emission = float4(float3(0.050, 0.074, 0.115) * water * (0.40 + 1.5 * glance + tilt * 0.8) * alpha, 0.0);
_surface.specular = float4(mix(float3(0.036, 0.038, 0.042) * (0.35 + 0.65 * soaked) * (1.0 - burn * 0.6), float3(0.75), water), 1.0);
_surface.shininess = mix(10.0, 120.0, water);
"""

private let craterGeometry = """
#pragma arguments
texture2d<float> afterSlots;
texture2d<float> afterLand;
float4 afterClock;
#pragma varyings
float4 craterInfo;
float3 craterTone;
#pragma body
\(slotReader)
float2 afterExtra = _geometry.texcoords[1];
float clod = _geometry.texcoords[0].y;
if (!afterLive) {
    _geometry.position.xyz = float3(0.0, -4000.0, 0.0);
} else {
    float3 p = _geometry.position.xyz;
    float3 n = _geometry.normal;
    float cy = cos(afterA.w), sy = sin(afterA.w);
    if (clod > 0.5) {
        float2 land = float2(afterExtra.x * cy + afterExtra.y * sy, afterExtra.y * cy - afterExtra.x * sy) * afterB.z;
        float reach = length(afterExtra);
        float t = saturate(afterAge / (0.55 + 0.22 * reach));
        p.y += 4.0 * (0.5 + 0.55 * reach) * t * (1.0 - t) - afterGone * 0.2;
        p.xz += land * t;
        if (reach < 1.35) { p.y += afterD.x * 0.5 * (1.0 - smoothstep(0.95, 1.35, reach)) * t; }
    } else {
        float rise = smoothstep(0.0, 0.25, afterAge) * (1.0 - afterGone);
        n = normalize(float3(n.x * afterD.x * 2.4, n.y * afterB.z, n.z * afterD.x * 2.4));
        p = float3(p.x * cy + p.z * sy, p.y, p.z * cy - p.x * sy);
        n = float3(n.x * cy + n.z * sy, n.y, n.z * cy - n.x * sy);
        p = float3(p.x * afterB.z, 0.017 + p.y * afterD.x * rise, p.z * afterB.z);
    }
    float2 lot = clamp((p.xz + afterA.xz - float2(-46.0, -38.0)) * 2.0, float2(0.0), float2(183.99, 199.99));
    uint2 low = uint2(lot);
    float2 part = lot - float2(low);
    float nw = afterLand.read(low).r, ne = afterLand.read(low + uint2(1, 0)).r, sw = afterLand.read(low + uint2(0, 1)).r, se = afterLand.read(low + uint2(1, 1)).r;
    float land = part.x > part.y ? nw + (ne - nw) * part.x + (se - ne) * part.y : nw + (sw - nw) * part.y + (se - sw) * part.x;
    p.y += land + 0.03;
    if (clod < 0.5) { n = normalize(float3(n.x - afterSlope.x * n.y, n.y, n.z - afterSlope.y * n.y)); }
    p.xz += afterA.xz;
    _geometry.position.xyz = p;
    _geometry.normal = n;
}
out.craterInfo = float4(clod > 0.5 ? -1.0 : afterExtra.x, afterExtra.y, exp(-afterAge / 9.0) * smoothstep(0.0, 0.3, afterAge), (1.0 - afterGone) * (0.5 + 0.49 * smoothstep(8.0, 45.0, afterAge) * (1.0 - smoothstep(0.06, 0.24, length(afterSlope)))));
out.craterTone = _geometry.color.rgb;
"""

private let craterSurface = """
#pragma arguments
texture2d<float> afterNoise;
#pragma varyings
float4 craterInfo;
float3 craterTone;
#pragma declaration
constexpr sampler afterRepeat(filter::linear, mip_filter::linear, address::repeat);
#pragma body
float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
float span = length(_surface.position);
float3 broad = afterNoise.sample(afterRepeat, wp.xz * 0.11 + 0.6).rgb;
float3 fine = afterNoise.sample(afterRepeat, wp.zx * 0.61).rgb;
float r = in.craterInfo.x;
float heat = in.craterInfo.z;
float filled = saturate((in.craterInfo.w - 0.5) * 2.04);
float water = 0.0;
float relief = 0.0;
float depth = 0.045;
if (r < 0.0) {
    _surface.diffuse = float4(in.craterTone * (0.7 + 0.6 * fine.r), smoothstep(0.0, 0.3, in.craterInfo.w));
    _surface.roughness = 0.7;
    _surface.metalness = 0.0;
} else {
    float ragged = r + (broad.r - 0.5) * 0.30 + (fine.g - 0.5) * 0.26;
    float alpha = (1.0 - smoothstep(1.02, 1.42, ragged)) * smoothstep(0.0, 0.4, in.craterInfo.w);
    float3 fresh = mix(float3(0.042, 0.029, 0.019), float3(0.100, 0.068, 0.042), fine.r * 0.6 + broad.g * 0.4);
    float3 deepEarth = float3(0.022, 0.017, 0.013) * (0.6 + 0.8 * fine.b);
    float3 color = mix(deepEarth, fresh, smoothstep(0.42, 0.92, r + (fine.r - 0.5) * 0.3));
    water = (1.0 - smoothstep(0.80, 1.0, (r + (fine.g - 0.5) * 0.10 + (broad.b - 0.5) * 0.16) / (0.06 + 0.42 * filled))) * smoothstep(0.02, 0.2, filled);
    float3 ash = afterNoise.sample(afterRepeat, wp.xz * 1.7 + 0.2).rgb;
    float coal = smoothstep(0.56, 0.86, fine.g * 0.45 + ash.r * 0.55 + 0.10 * sin(scn_frame.time * 2.1 + wp.x * 9.0 + wp.z * 7.0)) * (1.0 - smoothstep(0.35, 0.78, r)) * heat * (1.0 - water);
    color = mix(color, float3(0.19, 0.22, 0.25), water);
    relief = (fine.r + fine.b * 0.6 + broad.r * 0.5);
    depth *= 1.0 - saturate(water * 5.0);
    _surface.diffuse = float4(color, alpha);
    _surface.metalness = water * 0.86;
    _surface.roughness = mix(0.74 + 0.14 * fine.g, 0.07, water);
    _surface.emission = float4(mix(float3(0.7, 0.09, 0.012), float3(1.0, 0.34, 0.06), coal) * coal * 1.5, 0.0);
    _surface.normal = normalize(mix(_surface.normal, scn_frame.viewTransform[1].xyz, water * 0.95));
}
\(bumpCode)
"""

private let smokeGeometry = """
#pragma arguments
texture2d<float> afterSlots;
float4 afterClock;
#pragma varyings
float4 smokeInfo;
#pragma body
\(slotReader)
float2 corner = _geometry.texcoords[1];
float puffId = _geometry.texcoords[0].y;
float heat = exp(-afterAge / 13.0) * (1.0 - smoothstep(24.0, 36.0, afterAge));
float beat = afterAge * (0.17 + 0.05 * fract(puffId * 0.618)) + puffId * 0.111;
float phase = fract(beat);
float serial = floor(beat) + puffId * 7.0;
float h1 = fract(sin(serial * 12.99 + float(afterSlot)) * 4375.5);
float h2 = fract(h1 * 57.3);
bool shown = afterLive && heat > 0.02 && phase < afterAge * 0.3 && h2 < heat + 0.35;
if (!shown) {
    _geometry.position.xyz = float3(0.0, -4000.0, 0.0);
} else {
    float size = (0.16 + 0.62 * phase) * (0.6 + 0.35 * afterB.z);
    float spin = h1 * 6.28 + phase * (h2 - 0.5) * 2.0;
    float2 c = float2(corner.x * cos(spin) - corner.y * sin(spin), corner.x * sin(spin) + corner.y * cos(spin)) * size;
    float3 right = scn_frame.inverseViewTransform[0].xyz;
    float3 above = scn_frame.inverseViewTransform[1].xyz;
    float3 middle = float3(afterA.x + (h1 - 0.5) * afterB.z * 0.8, afterA.y + 0.12 + size * 0.55 + phase * (1.2 + 1.1 * heat), afterA.z + (h2 - 0.5) * afterB.z * 0.8);
    middle.xz += float2(0.75, 0.40) * phase * phase * 1.5;
    _geometry.position.xyz = middle + right * c.x + above * c.y;
}
out.smokeInfo = float4(corner, h1, smoothstep(0.0, 0.14, phase) * (1.0 - phase) * (1.0 - phase) * heat);
"""

private let smokeSurface = """
#pragma arguments
texture2d<float> afterNoise;
#pragma varyings
float4 smokeInfo;
#pragma declaration
constexpr sampler afterRepeat(filter::linear, mip_filter::linear, address::repeat);
#pragma body
float2 q = in.smokeInfo.xy;
float3 n = afterNoise.sample(afterRepeat, q * 0.16 + in.smokeInfo.z * 7.0).rgb;
float body = saturate(1.0 - length(q) - (n.r - 0.42) * 0.9);
float alpha = smoothstep(0.0, 0.6, body) * in.smokeInfo.w * 1.7;
_surface.diffuse = float4(mix(float3(0.075, 0.080, 0.092), float3(0.21, 0.235, 0.27), n.g * 0.6 + q.y * 0.25 + 0.2), alpha);
"""

private func grainImage() -> CGImage {
    let size = 256
    var dice = Chance(state: 90210)
    let sets = (0..<3).map { _ in [8, 16, 32, 64, 128].map { n in (n, (0..<(n * n)).map { _ in dice.unit() }) } }
    var pixels = [UInt8](repeating: 255, count: size * size * 4)
    for channel in 0..<3 {
        var values = [Float](repeating: 0, count: size * size)
        var gain: Float = 0.5
        for (n, grid) in sets[channel] {
            for y in 0..<size {
                let fy = Float(y) / Float(size) * Float(n), j = Int(fy), v = fy - Float(j), t = v * v * (3 - 2 * v)
                for x in 0..<size {
                    let fx = Float(x) / Float(size) * Float(n), i = Int(fx), u = fx - Float(i), s = u * u * (3 - 2 * u)
                    let a = grid[j * n + i] * (1 - s) + grid[j * n + (i + 1) % n] * s
                    let b = grid[(j + 1) % n * n + i] * (1 - s) + grid[(j + 1) % n * n + (i + 1) % n] * s
                    values[y * size + x] += (a + (b - a) * t) * gain
                }
            }
            gain *= channel == 2 ? 0.42 : 0.6
        }
        let low = values.min()!, high = values.max()!
        for i in values.indices { pixels[i * 4 + channel] = UInt8((values[i] - low) / (high - low) * 255) }
    }
    return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.linearSRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

private final class SlotTable {
    let texture: MTLTexture
    let rows: Int
    private var values: [F4]
    private var spans: [(low: Int, high: Int)]
    private var touched = false

    init(_ device: MTLDevice, _ count: Int) {
        rows = (count + 63) / 64
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 256, height: rows, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        texture = device.makeTexture(descriptor: plan)!
        values = [F4](repeating: .zero, count: rows * 256)
        spans = [(Int, Int)](repeating: (64, -1), count: rows)
        clear()
    }

    func set(_ slot: Int, _ a: F4, _ b: F4, _ c: F4, _ d: F4) {
        let i = slot * 4
        values[i] = a
        values[i + 1] = b
        values[i + 2] = c
        values[i + 3] = d
        mark(slot)
    }

    func fade(_ slot: Int, _ time: Float) {
        guard values[slot * 4 + 1].z > 0, values[slot * 4 + 2].w > time else { return }
        values[slot * 4 + 2].w = time
        mark(slot)
    }

    private func mark(_ slot: Int) {
        let row = slot / 64, column = slot % 64
        spans[row] = (min(spans[row].low, column), max(spans[row].high, column))
        touched = true
    }

    func flush() {
        guard touched else { return }
        touched = false
        values.withUnsafeBytes { raw in
            for row in 0..<rows where spans[row].high >= 0 {
                let (low, high) = spans[row]
                let region = MTLRegionMake2D(low * 4, row, (high - low + 1) * 4, 1)
                texture.replace(region: region, mipmapLevel: 0, withBytes: raw.baseAddress! + (row * 256 + low * 4) * 16, bytesPerRow: 4096)
                spans[row] = (64, -1)
            }
        }
    }

    func clear() {
        values.withUnsafeMutableBufferPointer { $0.update(repeating: .zero) }
        for row in 0..<rows { spans[row] = (0, 63) }
        touched = true
        flush()
    }
}

private struct Ring {
    let base, size: Int
    var head = 0
    mutating func take() -> (slot: Int, doomed: Int) {
        let slot = base + head
        let doomed = base + (head + max(2, size / 9)) % size
        head = (head + 1) % size
        return (slot, doomed)
    }
}

private final class GroundMap {
    let marks: MTLTexture
    let cells: MTLTexture
    private var bytes = [UInt8](repeating: 0, count: mapWide * mapDeep * 4)
    private var used = [UInt8](repeating: 0, count: cellWide * cellDeep)

    init(_ device: MTLDevice) {
        func make(_ format: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTexture {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            plan.usage = .shaderRead
            plan.storageMode = .shared
            return device.makeTexture(descriptor: plan)!
        }
        marks = make(.rgba8Unorm, mapWide, mapDeep)
        cells = make(.r8Unorm, cellWide, cellDeep)
        upload()
    }

    private func upload() {
        marks.replace(region: MTLRegionMake2D(0, 0, mapWide, mapDeep), mipmapLevel: 0, withBytes: bytes, bytesPerRow: mapWide * 4)
        cells.replace(region: MTLRegionMake2D(0, 0, cellWide, cellDeep), mipmapLevel: 0, withBytes: used, bytesPerRow: cellWide)
    }

    func clear() {
        bytes.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        used.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        upload()
    }

    private func edit(_ center: F2, _ reach: Float, _ body: (UnsafeMutablePointer<UInt8>, F2, Float) -> Void) {
        let middle = (center - mapOrigin) * mapScale, r = reach * mapScale
        let x0 = max(0, Int(middle.x - r)), x1 = min(mapWide - 1, Int(middle.x + r) + 1)
        let z0 = max(0, Int(middle.y - r)), z1 = min(mapDeep - 1, Int(middle.y + r) + 1)
        guard x0 <= x1, z0 <= z1 else { return }
        bytes.withUnsafeMutableBufferPointer { buffer in
            let base = buffer.baseAddress!
            for z in z0...z1 {
                for x in x0...x1 {
                    let p = (F2(Float(x), Float(z)) + 0.5 - middle) / mapScale
                    var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ z &* 668265263)
                    h = (h ^ (h >> 13)) &* 1274126177
                    body(base + (z * mapWide + x) * 4, p, Float((h ^ (h >> 16)) & 1023) / 1023)
                }
            }
            marks.replace(region: MTLRegionMake2D(x0, z0, x1 - x0 + 1, z1 - z0 + 1), mipmapLevel: 0, withBytes: base + (z0 * mapWide + x0) * 4, bytesPerRow: mapWide * 4)
        }
        let step = Int(mapScale)
        let cx0 = x0 / step, cx1 = min(cellWide - 1, x1 / step), cz0 = z0 / step, cz1 = min(cellDeep - 1, z1 / step)
        var fresh = false
        for z in cz0...cz1 {
            for x in cx0...cx1 where used[z * cellWide + x] == 0 {
                used[z * cellWide + x] = 255
                fresh = true
            }
        }
        if fresh {
            used.withUnsafeBufferPointer {
                cells.replace(region: MTLRegionMake2D(cx0, cz0, cx1 - cx0 + 1, cz1 - cz0 + 1), mipmapLevel: 0, withBytes: $0.baseAddress! + cz0 * cellWide + cx0, bytesPerRow: cellWide)
            }
        }
    }

    func tread(_ t: Tread) {
        let c = cosf(t.yaw), s = sinf(t.yaw)
        var heading = t.yaw / tau
        heading -= floorf(heading)
        let stamp = UInt8(min(255, heading * 255))
        edit(t.place, 3.6) { p, d, noise in
            let u = d.x * c - d.y * s, v = d.x * s + d.y * c
            let edge = (1 - ramp(1.2, 3.3, abs(u) + noise * 0.3)) * (1 - ramp(1.0, 2.8, abs(v) + noise * 0.3))
            if edge <= 0 { return }
            var phase = abs(u) / 0.55
            phase -= floorf(phase)
            let file = 0.45 + 1.1 * abs(phase - 0.5) * 2
            let push = min(1, t.weight * edge * file * (0.45 + 1.1 * noise))
            let old = Float(p[0])
            p[0] = UInt8(min(255, old + (255 - old) * push + noise))
            if edge > 0.4 && noise > 0.25 { p[2] = stamp }
            if t.wheels {
                let track = max(0, 1 - abs(abs(u) - 0.6) / 0.17)
                let rut = Float(p[3])
                p[3] = UInt8(min(255, rut + (255 - rut) * track * edge * 0.3))
            }
        }
    }

    func scorch(_ center: F2, _ radius: Float) {
        edit(center, radius * 1.9) { p, d, noise in
            let near = 1 - ramp(0.55, 1.75 + noise * 0.15, simd_length(d) / radius)
            p[1] = max(p[1], UInt8(255 * near * (0.72 + 0.28 * noise)))
        }
    }
}

private struct Tread {
    var place: F2
    var yaw: Float
    var weight: Float
    var wheels: Bool
}

private struct Loss {
    var place: F2
    var front: F2
    var attacker: Bool
    var kind: Int
    var birth: Float
    var banner = false
}

private struct Volley {
    var origin, target: F2
    var attacker: Bool
    var count: Int
    var birth: Float
}

private struct Memory {
    var hp = 1.0
    var fallen = 0
    var wave = 0
    var x = 0.0, z = 0.0
    var treadX = 0.0, treadZ = 0.0, treadTime = 0.0
    var ammo = 24
    var shot = -100.0
    var front = F2(0, 1)
}

final class Aftermath {
    private let anchor = SCNNode()
    private let slots: SlotTable
    private let pits: SlotTable
    private let trodden: GroundMap
    private let ground: (Float, Float) -> Float
    private var clocked: [SCNMaterial] = []
    private var relics: [SCNNode] = []
    private var arrows = SCNNode()
    private var floor = SCNNode()
    private var pitNodes: [SCNNode] = []
    private var smoke = SCNNode()
    private var bodies: [Ring] = []
    private var gear: [Ring] = []
    private var shafts: [Ring] = []
    private var pitRing = Ring(base: 0, size: craterCount)
    private var crowd = [UInt8](repeating: 0, count: 184 * 200)
    private var bodyCell = [Int](repeating: -1, count: bodyCount)
    private var memory: [Memory] = []
    private var losses: [Loss] = []
    private var treads: [Tread] = []
    private var volleys: [Volley] = []
    private var lossHead = 0, treadHead = 0
    private var breaches = [false, false], gates = [1.0, 1.0, 1.0]
    private var clock: Double?
    private var lastPit = -1000.0
    private var dice = Chance(state: 71)

    init(root: SCNNode, ground: @escaping (Float, Float) -> Float = groundHeight) {
        let device = MTLCreateSystemDefaultDevice()!
        slots = SlotTable(device, bodyCount + gearCount + arrowCount)
        pits = SlotTable(device, craterCount)
        self.ground = ground
        trodden = GroundMap(device)
        let grain = SCNMaterialProperty(contents: grainImage())
        grain.wrapS = .repeat
        grain.wrapT = .repeat
        grain.mipFilter = .linear
        func bind(_ m: SCNMaterial, _ key: String, _ texture: MTLTexture) { m.setValue(SCNMaterialProperty(contents: texture), forKey: key) }
        func material(_ geometry: String, _ surface: String, _ lighting: SCNMaterial.LightingModel, clear: Bool) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = lighting
            m.diffuse.contents = NSColor.white
            m.isDoubleSided = true
            m.blendMode = clear ? .alpha : .replace
            if clear { m.transparency = 0.999 }
            m.shaderModifiers = clear ? [.geometry: geometry, .surface: surface, .fragment: "_output.color.rgb *= saturate(_surface.diffuse.a);"] : [.geometry: geometry, .surface: surface]
            return m
        }
        func relic(_ low: Float, _ high: Float) -> SCNMaterial {
            let m = material(relicGeometry, relicSurface, .physicallyBased, clear: false)
            bind(m, "afterSlots", slots.texture)
            m.setValue(NSValue(scnVector4: SCNVector4(low, high, 0, 0)), forKey: "afterLens")
            clocked.append(m)
            return m
        }

        var near = Shape(), far = Shape(), stains = Shape(), tools = Shape(), shaftMesh = Shape()
        stains.muddy = false
        func mark(_ slot: Int, _ half: F2) {
            stains.slot = Float(slot)
            let i = [F2(-1, -1), F2(1, -1), F2(1, 1), F2(-1, 1)].map { stains.add(F3($0.x * half.x, 0, $0.y * half.y), F3(0, 1, 0), .one, 0, $0) }
            stains.tri(i[0], i[1], i[2])
            stains.tri(i[0], i[2], i[3])
        }
        var next = 0
        for attacker in [true, false] {
            for kind in 0..<3 {
                bodies.append(Ring(base: next, size: bodyRings[kind]))
                for slot in next..<(next + bodyRings[kind]) {
                    sculptBody(&near, slot: slot, attacker: attacker, kind: kind, fine: true)
                    sculptBody(&far, slot: slot, attacker: attacker, kind: kind, fine: false)
                    mark(slot, [0.85, 1.25])
                }
                next += bodyRings[kind]
            }
        }
        for attacker in [true, false] {
            for style in gearRings.indices {
                gear.append(Ring(base: next, size: gearRings[style]))
                for slot in next..<(next + gearRings[style]) {
                    sculptGear(&tools, slot: slot, attacker: attacker, style: style)
                    if style != 4 { mark(slot, [F2(0.45, 0.6), F2(0.26, 0.26), F2(0.14, 1), F2(0.2, 0.6)][style]) }
                }
                next += gearRings[style]
            }
        }
        for side in 0..<2 { shafts.append(Ring(base: next + side, size: arrowCount / 2)) }
        for slot in next..<(next + arrowCount) { sculptArrow(&shaftMesh, slot: slot) }

        relics = [near.node("Fallen", relic(0, 28), 0), far.node("Fallen distant", relic(28, 900), 0), tools.node("Dropped arms", relic(0, 170), 0)]
        arrows = shaftMesh.node("Spent arrows", relic(0, 170), 0)

        let stain = material(stainGeometry, stainSurface, .constant, clear: true)
        stain.writesToDepthBuffer = false
        bind(stain, "afterSlots", slots.texture)
        clocked.append(stain)
        relics.append(stains.node("Contact marks", stain, 3))

        var tiles = Shape()
        tiles.muddy = false
        let wide = cellWide * 2 + 1, deep = cellDeep * 2 + 1
        let lattice = (0..<(wide * deep)).map { ground(mapOrigin.x + Float($0 % wide) * 0.5, mapOrigin.y + Float($0 / wide) * 0.5) }
        for z in 0..<cellDeep {
            for x in 0..<cellWide {
                let corner = mapOrigin + F2(Float(x), Float(z))
                let first = UInt32(tiles.points.count)
                for k in 0..<9 {
                    let i = x * 2 + k % 3, j = z * 2 + k / 3
                    let west = lattice[j * wide + max(0, i - 1)], east = lattice[j * wide + min(wide - 1, i + 1)]
                    let north = lattice[max(0, j - 1) * wide + i], south = lattice[min(deep - 1, j + 1) * wide + i]
                    tiles.points.append(F3(corner.x + Float(k % 3) * 0.5, lattice[j * wide + i] + 0.03, corner.y + Float(k / 3) * 0.5))
                    tiles.normals.append(simd_normalize(F3(west - east, 1, north - south)))
                    tiles.colors.append(.one)
                    tiles.keys.append(F2(Float(x) + 0.5, Float(z) + 0.5))
                    tiles.extras.append(.zero)
                }
                for k in [UInt32(0), 1, 3, 4] {
                    let a = first + k
                    tiles.indices += [a, a + 3, a + 4, a, a + 4, a + 1]
                }
            }
        }
        let soil = material(groundGeometry, groundSurface, .blinn, clear: true)
        soil.writesToDepthBuffer = false
        soil.isDoubleSided = false
        bind(soil, "afterCells", trodden.cells)
        bind(soil, "afterMap", trodden.marks)
        soil.setValue(grain, forKey: "afterNoise")
        clocked.append(soil)
        floor = tiles.node("Trampled ground", soil, 1)

        var bowls = Shape(), puffs = Shape()
        puffs.muddy = false
        for slot in 0..<craterCount {
            sculptCrater(&bowls, slot: slot)
            puffs.slot = Float(slot)
            for k in 0..<puffCount {
                let i = [F2(-1, -1), F2(1, -1), F2(1, 1), F2(-1, 1)].map { puffs.add(F3($0, 0), F3(0, 0, 1), .one, Float(k), $0) }
                puffs.indices += [i[0], i[1], i[2], i[0], i[2], i[3]]
            }
        }
        let earth = material(craterGeometry, craterSurface, .physicallyBased, clear: true)
        earth.isDoubleSided = false
        bind(earth, "afterSlots", pits.texture)
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: wide, height: deep, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        let land = device.makeTexture(descriptor: plan)!
        land.replace(region: MTLRegionMake2D(0, 0, wide, deep), mipmapLevel: 0, withBytes: lattice, bytesPerRow: wide * 4)
        bind(earth, "afterLand", land)
        earth.setValue(grain, forKey: "afterNoise")
        let haze = material(smokeGeometry, smokeSurface, .constant, clear: true)
        haze.writesToDepthBuffer = false
        bind(haze, "afterSlots", pits.texture)
        haze.setValue(grain, forKey: "afterNoise")
        clocked += [earth, haze]
        pitNodes = [bowls.node("Craters", earth, 2)]
        smoke = puffs.node("Smoulder", haze, 60)

        anchor.name = "Aftermath"
        for node in relics + pitNodes + [arrows, floor, smoke] { anchor.addChildNode(node) }
        tick(0)
        root.addChildNode(anchor)
    }

    func reset() {
        slots.clear()
        pits.clear()
        trodden.clear()
        for i in bodies.indices { bodies[i].head = 0 }
        for i in gear.indices { gear[i].head = 0 }
        for i in shafts.indices { shafts[i].head = 0 }
        pitRing.head = 0
        crowd = [UInt8](repeating: 0, count: crowd.count)
        bodyCell = [Int](repeating: -1, count: bodyCount)
        memory = []
        losses = []
        treads = []
        volleys = []
        lossHead = 0
        treadHead = 0
        breaches = [false, false]
        gates = [1, 1, 1]
        clock = nil
        lastPit = -1000
        dice = Chance(state: 71)
        for node in relics + pitNodes + [arrows, floor, smoke] { node.isHidden = true }
        tick(0)
    }

    func update(_ battle: Battle, time: Double) {
        guard time.isFinite else { return }
        if let clock, time < clock - 0.001 { reset() }
        let dt = max(0, time - (clock ?? 0))
        clock = time
        breaches = battle.breaches
        gates = battle.gates
        if memory.count != battle.units.count {
            memory = battle.units.map { u in
                var m = Memory()
                m.wave = u.wave
                m.x = u.x
                m.z = u.z
                m.treadX = u.x
                m.treadZ = u.z
                m.treadTime = time
                m.front = F2(0, u.attacker ? -1 : 1)
                return m
            }
        }
        for i in battle.units.indices { watch(battle, i, time, dt) }
        work(Float(time))
        slots.flush()
        pits.flush()
        smoke.isHidden = time - lastPit > 36
        tick(time)
    }

    func impact(x: Double, z: Double, radius: Double, time: Double) {
        guard x.isFinite, z.isFinite, radius.isFinite, time.isFinite, radius > 0 else { return }
        let size = Float(min(2.4, max(0.5, radius * 0.62)))
        var place = F2(Float(x), Float(z))
        guard abs(place.x) < 45, place.y > -29, place.y < 60 else { return }
        if abs(place.y) < 3.9 + size {
            place.y = (place.y < 0 ? -1 : 1) * (3.9 + size)
        }
        let (slot, doomed) = pitRing.take()
        pits.fade(doomed, Float(time))
        let rim = min(0.17, 0.06 + 0.05 * size)
        let seat = rest(place, size)
        pits.set(slot, F4(place.x, seat.height, place.y, dice.unit() * tau), F4(0, 0, size, Float(time)), F4(1, 1, 1, 1e9), F4(rim, 0, 0, seat.slope))
        pits.flush()
        trodden.scorch(place, size)
        lastPit = max(lastPit, time)
        for node in pitNodes + [floor, smoke] { node.isHidden = false }
    }

    private func rest(_ p: F2, _ reach: Float) -> (height: Float, slope: Float) {
        let east = ground(p.x + reach, p.y), west = ground(p.x - reach, p.y)
        let south = ground(p.x, p.y + reach), north = ground(p.x, p.y - reach)
        func pack(_ v: Float) -> Float { ((min(1.9, max(-1.9, v)) + 2) * 512).rounded() }
        return ((east + west + south + north) / 4, pack((east - west) / (2 * reach)) * 4096 + pack((south - north) / (2 * reach)))
    }

    private func tick(_ time: Double) {
        let value = NSValue(scnVector4: SCNVector4(time, min(1, max(0, time / 70)), 0, 0))
        for m in clocked { m.setValue(value, forKey: "afterClock") }
    }

    private func watch(_ battle: Battle, _ i: Int, _ time: Double, _ dt: Double) {
        let u = battle.units[i]
        var m = memory[i]
        let leap = dt > 0.5
        func fell(_ count: Int, _ x: Double, _ z: Double, last: Bool) {
            guard count > 0 else { return }
            for k in 0..<min(count, Battle.companySize) {
                let t = leap ? Double(dice.unit()) : 1
                losses.append(Loss(place: F2(Float(m.x + (x - m.x) * t), Float(m.z + (z - m.z) * t)), front: m.front, attacker: u.attacker, kind: u.kind,
                                   birth: Float(leap ? time - dt * Double(dice.unit()) : time + Double(dice.unit()) * min(0.5, Double(count) * 0.05)), banner: last && k == 0))
            }
        }
        if u.wave != m.wave {
            if m.hp > 0 { fell(Battle.companySize - m.fallen, m.x, m.z, last: true) }
            let old = m
            m = Memory()
            m.wave = u.wave
            m.x = u.x
            m.z = u.z
            m.treadX = u.x
            m.treadZ = u.z
            m.treadTime = time
            m.shot = old.shot
            m.front = F2(0, u.attacker ? -1 : 1)
        }
        if let t = u.target {
            let away = F2(Float(battle.units[t].x - u.x), Float(battle.units[t].z - u.z))
            if simd_length(away) > 0.1 { m.front = simd_normalize(away) }
        }
        let fallen = Battle.companySize - Int((min(1, max(0, u.hp)) * Double(Battle.companySize) - 1e-9).rounded(.up))
        if fallen > m.fallen { fell(fallen - m.fallen, u.x, u.z, last: u.hp <= 0 && m.hp > 0) }
        m.fallen = max(m.fallen, fallen)
        m.hp = u.hp
        if u.kind == 1, u.lastShot >= 0, u.lastShot > m.shot {
            let shots = leap ? min(8, max(1, m.ammo - u.ammo)) : 1
            let goal: F2
            if let t = u.target {
                goal = F2(Float(battle.units[t].x), Float(battle.units[t].z))
            } else {
                goal = F2(Float(u.x), Float(u.z)) + m.front * 15
            }
            for k in 0..<shots {
                volleys.append(Volley(origin: F2(Float(u.x), Float(u.z)), target: goal, attacker: u.attacker, count: max(3, Int(14 * max(0.2, u.hp))),
                                      birth: Float(leap ? time - 1.8 - Double(k) * 3 : time)))
            }
            m.shot = u.lastShot
        }
        m.ammo = u.ammo
        if u.hp > 0 {
            let dx = u.x - m.treadX, dz = u.z - m.treadZ, far = hypot(dx, dz)
            let wheels = u.attacker && u.kind == 2
            if far > 0.75 {
                let steps = min(48, max(1, Int(far / 0.8)))
                for k in 1...steps {
                    let t = Float(k) / Float(steps)
                    treads.append(Tread(place: F2(Float(m.treadX), Float(m.treadZ)) + F2(Float(dx), Float(dz)) * t, yaw: Float(atan2(-dx, -dz)), weight: 0.11, wheels: wheels))
                }
                m.treadX = u.x
                m.treadZ = u.z
                m.treadTime = time
            } else if u.target != nil, time - m.treadTime > 1.6 {
                treads.append(Tread(place: F2(Float(u.x), Float(u.z)), yaw: atan2f(-m.front.x, -m.front.y) + dice.span(-0.9, 0.9), weight: 0.06, wheels: false))
                m.treadTime = time
            }
        }
        m.x = u.x
        m.z = u.z
        memory[i] = m
    }

    private func work(_ now: Float) {
        var budget = 14
        while budget > 0, lossHead < losses.count {
            bury(losses[lossHead], now)
            lossHead += 1
            budget -= 1
        }
        if lossHead == losses.count { losses.removeAll(keepingCapacity: true); lossHead = 0 }
        budget = 3
        while budget > 0, treadHead < treads.count {
            let t = treads[treadHead]
            treadHead += 1
            if solid(t.place, 0) { continue }
            trodden.tread(t)
            floor.isHidden = false
            budget -= 1
        }
        if treadHead == treads.count { treads.removeAll(keepingCapacity: true); treadHead = 0 }
        for v in volleys.prefix(2) { land(v, now) }
        volleys.removeFirst(min(2, volleys.count))
    }

    private func solid(_ p: F2, _ margin: Float) -> Bool {
        let x = abs(p.x), z = p.y
        if x > 45.4 || z > 60 || z < -29.4 + margin { return true }
        if simd_length(F2(x - 46, z)) < 4.5 + margin { return true }
        if z < 0 && x > 43.2 - margin { return true }
        guard abs(z) < 4.05 + margin else { return false }
        for lane in 0..<3 where gates[lane] <= 0 && abs(p.x - Float(Battle.laneX[lane])) < 3.0 - margin { return false }
        for side in 0..<2 where breaches[side] && abs(p.x - Float(Battle.breachX[side])) < 3.1 - margin { return false }
        return true
    }

    private func corridor(_ p: F2) -> Bool {
        guard abs(p.y) < 11 else { return false }
        let wide: Float = abs(p.y) < 5 ? 1.35 : 0.85
        for lane in Battle.laneX where abs(p.x - Float(lane)) < wide { return true }
        for side in 0..<2 where breaches[side] && abs(p.x - Float(Battle.breachX[side])) < wide { return true }
        return false
    }

    private func bury(_ loss: Loss, _ now: Float) {
        let army = loss.attacker ? 0 : 1
        let across = F2(-loss.front.y, loss.front.x)
        var best: F2?
        var bestCell = -1
        var least = 3
        for attempt in 0..<8 {
            let spread: Float = 1 + Float(attempt) * 0.05
            let ahead = max(dice.unit(), dice.unit()) * 5.0 - 2.7
            let p = loss.place + across * dice.span(-2.8, 2.8) * spread + loss.front * ahead * spread
            if solid(p, 0.45) || corridor(p) { continue }
            let cx = Int((p.x + 46) * 2), cz = Int((p.y + 38) * 2)
            guard cx > 0, cx < 183, cz > 0, cz < 199 else { continue }
            var near = 0
            for z in (cz - 1)...(cz + 1) { for x in (cx - 1)...(cx + 1) { near += Int(crowd[z * 184 + x]) } }
            if near < least {
                least = near
                best = p
                bestCell = cz * 184 + cx
                if near == 0 { break }
            }
        }
        if let p = best {
            let (slot, doomed) = bodies[army * 3 + min(2, max(0, loss.kind))].take()
            slots.fade(doomed, now)
            if bodyCell[slot] >= 0 { crowd[bodyCell[slot]] -= 1 }
            bodyCell[slot] = bestCell
            crowd[bestCell] += 1
            let away = atan2f(loss.front.x, loss.front.y)
            let yaw = dice.unit() < 0.6 ? away + dice.span(-1.0, 1.0) : dice.unit() * tau
            let worn = dice.span(0.72, 1.15), dust = dice.span(0.92, 1.08)
            let seat = rest(p, 0.35)
            slots.set(slot, F4(p.x, seat.height, p.y, yaw), F4(0, 0, dice.span(0.47, 0.525), loss.birth), F4(worn * dust, worn, worn / dust, loss.birth + dice.span(60, 100)), F4(1.35, 0, 0.32, seat.slope))
            for node in relics { node.isHidden = false }
        }
        if loss.banner { drop(4, army, loss, now) }
        let roll = dice.unit()
        if loss.kind == 1 {
            if roll < 0.3 { drop(3, army, loss, now) } else if roll < 0.36 { drop(1, army, loss, now) }
        } else if roll < 0.24 {
            drop(0, army, loss, now)
        } else if roll < 0.44 {
            drop(1, army, loss, now)
        } else if roll < 0.68 {
            drop(2, army, loss, now)
        } else if roll < 0.8 {
            drop(3, army, loss, now)
        }
    }

    private func drop(_ style: Int, _ army: Int, _ loss: Loss, _ now: Float) {
        let room: Float = style == 4 ? 1.0 : 0.4
        for _ in 0..<5 {
            let p = loss.place + F2(dice.span(-3.2, 3.2), dice.span(-2.9, 2.9))
            if solid(p, room) || (style == 0 || style == 4) && corridor(p) { continue }
            var ring = gear[army * 5 + style]
            let (slot, doomed) = ring.take()
            gear[army * 5 + style] = ring
            slots.fade(doomed, now)
            let worn = dice.span(0.75, 1.15)
            let tilt: Float = style == 0 ? dice.span(-0.16, 0.16) : 0
            let seat = rest(p, style == 4 ? 0.8 : 0.25)
            slots.set(slot, F4(p.x, seat.height - abs(tilt) * 0.09, p.y, dice.unit() * tau), F4(tilt, style == 0 ? dice.span(-0.12, 0.12) : 0, 0.5, loss.birth + dice.unit() * 0.4), F4(worn, worn, worn, 1e9), F4(0, 0, style == 1 ? 0.2 : 0.14, seat.slope))
            for node in relics { node.isHidden = false }
            return
        }
    }

    private func land(_ v: Volley, _ now: Float) {
        let away = v.target - v.origin
        let far = max(0.5, simd_length(away))
        let along = away / far, across = F2(-along.y, along.x)
        let high = v.origin.y * v.target.y < 0
        let height: Float = high ? 16 : far * 0.25
        let duration = sqrtf(height / 6.5)
        let fall = min(1.25, atan2f(4 * height, far))
        for k in 0..<v.count {
            for _ in 0..<4 {
                let p = v.target + along * (dice.unit() + dice.unit() - 1) * 4.2 + across * (dice.unit() + dice.unit() - 1) * 4.0
                if solid(p, 0.1) { continue }
                var ring = shafts[v.attacker ? 0 : 1]
                let raw = ring.head
                ring.head = (ring.head + 1) % ring.size
                let base = ring.base
                let slot = base + raw * 2, doomed = base + ((raw + 90) % ring.size) * 2
                shafts[v.attacker ? 0 : 1] = ring
                slots.fade(doomed, now)
                let lean = .pi / 2 - fall + dice.span(-0.3, 0.26)
                let yaw = atan2f(-along.x, -along.y) + dice.span(-0.22, 0.22)
                let worn = dice.span(0.7, 1.1)
                slots.set(slot, F4(p.x, ground(p.x, p.y) + dice.span(-0.06, 0.01), p.y, yaw), F4(lean, 0, dice.span(0.82, 1.0), v.birth + duration + Float(k) * 0.02), F4(worn, worn, worn, 1e9), F4(0, 1, 0.5, 0))
                arrows.isHidden = false
                break
            }
        }
    }
}
