import AppKit
import SceneKit
import simd

private typealias ArmyVec = SIMD3<Float>

private func armyHex(_ hex: Int) -> ArmyVec {
    func channel(_ shift: Int) -> Float {
        powf(Float((hex >> shift) & 255) / 255, 2.2)
    }
    return ArmyVec(channel(16), channel(8), channel(0))
}

private enum ArmySurface: Int, CaseIterable {
    case matte, metal, cloth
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
    let skins = [armyHex(0xC29878), armyHex(0x9C6E50), armyHex(0x6B4735), armyHex(0xB08263)]

    init(attacker: Bool) {
        primary = armyHex(attacker ? 0x693A32 : 0x36565C)
        bright = armyHex(attacker ? 0x7E5345 : 0x5D7779)
        deep = armyHex(attacker ? 0x41292A : 0x26383F)
        steel = armyHex(attacker ? 0x64625F : 0x7D8385)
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

private enum ArmyLimb: Int {
    case body, left, right, weapon, guardArm, cloth, fixed, beam
}

private struct ArmyRandom {
    var state: UInt64
    mutating func next(_ low: Float, _ high: Float) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Float((state >> 40) & 0xFFFF) / 65535
    }
}

private final class ArmyMesh {
    let detailed: Bool
    var frame = matrix_identity_float4x4
    var rank = 0
    var part = ArmyLimb.body
    var weigh: (ArmyVec) -> Float = { _ in 1 }
    private var positions: [ArmyVec] = []
    private var normals: [ArmyVec] = []
    private var colors: [ArmyVec] = []
    private var flows: [SIMD2<Float>] = []
    private var indices: [[UInt32]] = [[], [], []]

    init(detailed: Bool) { self.detailed = detailed }

    func tagged(_ next: ArmyLimb, _ weight: @escaping (ArmyVec) -> Float = { _ in 1 }, _ work: () -> Void) {
        let old = (part, weigh)
        part = next
        weigh = weight
        work()
        (part, weigh) = old
    }

    private func add(_ p: ArmyVec, _ n: ArmyVec, _ c: ArmyVec, _ s: ArmySurface, _ flow: Float? = nil) -> UInt32 {
        let q = frame * SIMD4<Float>(p, 1)
        let m = simd_normalize(frame * SIMD4<Float>(n, 0))
        let salt = Float(rank) * 1.7
        let blotch = sinf(p.x * 23 + salt) * sinf(p.y * 19 - salt) * sinf(p.z * 21 + salt * 0.6)
        var tone = c * (1 + blotch * (s == .metal ? 0.42 : 0.26))
        if s == .metal && blotch > 0.12 {
            tone = simd_mix(tone, armyHex(0x6B4630), ArmyVec(repeating: min(0.55, (blotch - 0.12) * 1.8)))
        }
        if part != .fixed && part != .beam {
            let mud = max(0, min(1, (0.55 - p.y) / 0.55)) * 0.6
            tone = simd_mix(tone, armyHex(0x51432F), ArmyVec(repeating: mud))
            tone *= 0.72 + 0.28 * min(1, max(0, p.y / 1.3))
        }
        positions.append(ArmyVec(q.x, q.y, q.z))
        normals.append(ArmyVec(m.x, m.y, m.z))
        colors.append(tone)
        flows.append([Float(rank * 8 + (s == .cloth ? ArmyLimb.cloth : part).rawValue), flow ?? weigh(p)])
        return UInt32(positions.count - 1)
    }

    func quad(_ p: [ArmyVec], _ c: ArmyVec, _ s: ArmySurface, flow: [Float]? = nil) {
        let cross = simd_cross(p[2] - p[0], p[3] - p[1])
        guard simd_length(cross) > 1e-7 else { return }
        let n = simd_normalize(cross)
        let i = (0..<4).map { add(p[$0], n, c, s, flow?[$0]) }
        indices[s.rawValue] += [i[0], i[1], i[2], i[0], i[2], i[3]]
    }

    func box(_ center: ArmyVec, _ size: ArmyVec, _ c: ArmyVec, _ s: ArmySurface = .matte, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        let h = size / 2
        func at(_ x: Float, _ y: Float, _ z: Float) -> ArmyVec {
            center + turn.act(ArmyVec(x, y, z) * h)
        }
        quad([at(-1, -1, 1), at(1, -1, 1), at(1, 1, 1), at(-1, 1, 1)], c, s)
        quad([at(1, -1, -1), at(-1, -1, -1), at(-1, 1, -1), at(1, 1, -1)], c, s)
        quad([at(1, -1, 1), at(1, -1, -1), at(1, 1, -1), at(1, 1, 1)], c, s)
        quad([at(-1, -1, -1), at(-1, -1, 1), at(-1, 1, 1), at(-1, 1, -1)], c, s)
        quad([at(-1, 1, 1), at(1, 1, 1), at(1, 1, -1), at(-1, 1, -1)], c, s)
        quad([at(-1, -1, -1), at(1, -1, -1), at(1, -1, 1), at(-1, -1, 1)], c, s)
    }

    func lathe(_ profile: [SIMD2<Float>], at origin: ArmyVec = .zero, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), depth: Float = 1, segments: Int = 8, surface: ArmySurface = .matte, color: (Int, Int) -> ArmyVec) {
        let segments = detailed ? segments : min(4, segments)
        for k in 0..<(profile.count - 1) {
            let a = profile[k], b = profile[k + 1]
            let d = b - a
            guard simd_length(d) > 1e-6 else { continue }
            for j in 0..<segments {
                let c = color(k, j)
                var ids: [UInt32] = []
                for (ring, step) in [(a, j), (a, j + 1), (b, j + 1), (b, j)] {
                    let angle = Float(step) / Float(segments) * 2 * .pi
                    let x = cosf(angle), z = sinf(angle)
                    let n = simd_normalize(ArmyVec(d.y * x, -d.x, d.y * z / depth))
                    ids.append(add(origin + turn.act(ArmyVec(ring.x * x, ring.y, ring.x * z * depth)), turn.act(n), c, surface))
                }
                if a.x > 1e-5 { indices[surface.rawValue] += [ids[0], ids[2], ids[1]] }
                if b.x > 1e-5 { indices[surface.rawValue] += [ids[0], ids[3], ids[2]] }
            }
        }
    }

    func limb(_ a: ArmyVec, _ b: ArmyVec, _ r0: Float, _ r1: Float, _ c: ArmyVec, _ s: ArmySurface = .matte, segments: Int = 5) {
        let d = b - a
        let length = simd_length(d)
        let turn = simd_quatf(from: ArmyVec(0, 1, 0), to: d / length)
        lathe([[r0, 0], [r1, length]], at: a, turn: turn, segments: detailed ? segments : 3, surface: s) { _, _ in c }
    }

    func ball(_ center: ArmyVec, _ radius: Float, _ c: ArmyVec, _ s: ArmySurface = .matte, squash: Float = 1) {
        let rings = detailed ? 4 : 2
        let profile = (0...rings).map { i -> SIMD2<Float> in
            let t = Float(i) / Float(rings) * .pi
            return [radius * sinf(t), -radius * squash * cosf(t)]
        }
        lathe(profile, at: center, segments: 6, surface: s) { _, _ in c }
    }

    func blade(_ base: ArmyVec, _ direction: ArmyVec, _ length: Float, _ width: Float, _ c: ArmyVec) {
        let turn = simd_quatf(from: ArmyVec(0, 1, 0), to: simd_normalize(direction))
        lathe([[width * 0.35, 0], [width, length * 0.3], [0, length]], at: base, turn: turn, depth: 0.25, segments: 4, surface: .metal) { _, j in
            j % 2 == 0 ? c * 1.25 : c * 0.95
        }
    }

    func geometry(_ materials: [SCNMaterial]) -> SCNGeometry {
        func source<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, _ count: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: values.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: values.count, usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let result = SCNGeometry(
            sources: [source(positions, .vertex, 3), source(normals, .normal, 3), source(flows, .texcoord, 2), source(colors, .color, 3)],
            elements: indices.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) })
        result.materials = materials
        return result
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

private struct ArmySculptor {
    let attacker: Bool
    let kind: Int
    let base: ArmyPalette
    var palette: ArmyPalette
    let mesh: ArmyMesh
    var random: ArmyRandom

    init(attacker: Bool, kind: Int, detailed: Bool) {
        self.attacker = attacker
        self.kind = kind
        base = ArmyPalette(attacker: attacker)
        palette = base
        mesh = ArmyMesh(detailed: detailed)
        random = ArmyRandom(state: UInt64(kind * 97 + (attacker ? 13 : 41)))
    }

    func emblem() -> [[SIMD2<Float>]] {
        var quads: [[SIMD2<Float>]] = []
        if attacker {
            for (peak, thickness) in [(Float(0.62), Float(0.27)), (0.12, 0.2)] {
                for side in [Float(-1), 1] {
                    for i in 0..<5 {
                        let a = Float(i) / 5 * 0.66, b = Float(i + 1) / 5 * 0.66
                        quads.append([[side * a, peak - a], [side * b, peak - b], [side * b, peak - b - thickness], [side * a, peak - a - thickness]])
                    }
                }
            }
        } else {
            for i in 0..<8 {
                let angle = Float(i) * .pi / 4
                func polar(_ radius: Float, _ offset: Float) -> SIMD2<Float> {
                    [sinf(angle + offset) * radius, cosf(angle + offset) * radius]
                }
                quads.append([polar(0.3, 0), polar(0.44, 0.2), polar(i % 2 == 0 ? 0.74 : 0.6, 0), polar(0.44, -0.2)])
                quads.append([.zero, polar(0.24, -.pi / 8), polar(0.26, 0), polar(0.24, .pi / 8)])
            }
        }
        return quads
    }

    func shield(_ center: ArmyVec, _ half: SIMD2<Float>, style: Int, yaw: Float) {
        let rows = mesh.detailed ? 7 : 3, columns = mesh.detailed ? 6 : 3
        let turn = simd_quatf(angle: yaw, axis: ArmyVec(0, 1, 0))
        func width(_ v: Float) -> Float {
            switch style {
            case 0: return sqrtf(max(0.0, 1 - v * v))
            case 1: return v > 0.2 ? 1 - 0.18 * (v - 0.2) : sqrtf(max(0, 1 - powf((0.2 - v) / 1.2, 2)))
            default: return v > 0.8 ? 1 - (v - 0.8) * 1.2 : 1
            }
        }
        func point(_ u: Float, _ v: Float) -> ArmyVec {
            let x = u * width(v)
            let bulge = style == 0 ? 0.09 * (1 - x * x - v * v) : 0.13 * (1 - x * x)
            return center + turn.act(ArmyVec(x * half.x, v * half.y, -bulge))
        }
        for r in 0..<rows {
            for c in 0..<columns {
                let u0 = Float(c) / Float(columns) * 2 - 1, u1 = Float(c + 1) / Float(columns) * 2 - 1
                let v0 = Float(r) / Float(rows) * 2 - 1, v1 = Float(r + 1) / Float(rows) * 2 - 1
                let u = (u0 + u1) / 2, v = (v0 + v1) / 2
                let gold = mesh.detailed && (c == 0 || c == columns - 1 || r == 0 || r == rows - 1)
                let tone = gold ? palette.gold : (u * v > 0 || !mesh.detailed ? palette.primary : palette.deep)
                mesh.quad([point(u1, v0), point(u0, v0), point(u0, v1), point(u1, v1)], tone, gold ? .metal : .matte)
            }
        }
        guard mesh.detailed else { return }
        for shape in emblem() {
            mesh.quad(shape.map { point($0.x * 0.95, $0.y * 0.95) + turn.act([0, 0, -0.016]) }, palette.gold, .metal)
        }
        let boss = center + turn.act(ArmyVec(0, 0, -0.1))
        mesh.ball(boss, 0.07, palette.steel, .metal)
        if attacker {
            mesh.blade(boss, turn.act(ArmyVec(0, 0, -1)), 0.17, 0.04, palette.steel)
        }
        mesh.box(center + turn.act(ArmyVec(0, 0, 0.03)), [half.x * 1.2, 0.06, 0.03], palette.leather)
    }

    func helmet(_ style: Int, crest: Bool) {
        let steel = palette.steel
        if style == 0 {
            mesh.lathe([[0.2, 1.4], [0.15, 1.5], [0.138, 1.64], [0.09, 1.72], [0, 1.74]], at: [0, 0, 0.055], depth: 0.95) { _, j in j % 2 == 0 ? palette.primary : palette.deep }
            return
        }
        if style == 1 {
            mesh.lathe([[0.25, 1.585], [0.145, 1.63], [0.125, 1.7], [0.06, 1.755], [0, 1.77]], surface: .metal) { k, _ in k == 0 ? steel * 0.8 : steel }
            mesh.lathe([[0.18, 1.42], [0.125, 1.58]], at: [0, 0, 0.03], surface: .metal) { _, _ in palette.iron }
            return
        }
        if style == 2 {
            mesh.lathe([[0.142, 1.56], [0.14, 1.63], [0.095, 1.73], [0, 1.83]], surface: .metal) { k, j in k == 0 ? palette.gold : steel * (j % 2 == 0 ? 1 : 0.86) }
            mesh.box([0, 1.54, -0.137], [0.028, 0.13, 0.025], steel, .metal)
            mesh.lathe([[0.2, 1.4], [0.128, 1.57]], at: [0, 0, 0.035], surface: .metal) { _, _ in palette.iron }
        } else if style == 3 {
            mesh.lathe([[0.17, 1.44], [0.142, 1.52], [0.148, 1.63], [0.11, 1.72], [0, 1.77]], at: [0, 0, 0.012], surface: .metal) { _, _ in steel }
            mesh.box([0, 1.575, -0.142], [0.19, 0.022, 0.02], armyHex(0x100C0C))
            if mesh.detailed { mesh.box([0, 1.5, -0.145], [0.02, 0.13, 0.03], steel * 0.7, .metal) }
        } else {
            mesh.lathe([[0.136, 1.56], [0.142, 1.63], [0.11, 1.71], [0, 1.76]], surface: .metal) { _, _ in steel }
            mesh.lathe([[0.19, 1.46], [0.14, 1.58]], at: [0, 0, 0.045], surface: .metal) { _, _ in steel * 0.85 }
            for side in [Float(-1), 1] {
                mesh.box([side * 0.112, 1.52, -0.05], [0.022, 0.14, 0.11], steel * 0.9, .metal)
            }
        }
        if crest {
            for i in 0..<5 {
                let turn = simd_quatf(angle: -0.5 + Float(i) * 0.42, axis: ArmyVec(1, 0, 0))
                mesh.box(ArmyVec(0, 1.6, 0) + turn.act(ArmyVec(0, 0.185, 0)), [0.035, 0.09, 0.085], i % 2 == 0 ? palette.bright : palette.primary, turn: turn)
            }
        }
    }

    func cape(_ seed: Float) {
        let rows = mesh.detailed ? 4 : 2, columns = mesh.detailed ? 4 : 2
        func point(_ c: Int, _ r: Int) -> ArmyVec {
            let u = Float(c) / Float(columns) * 2 - 1, v = Float(r) / Float(rows)
            let fold = sinf(u * 6.3 + seed) * 0.035 * v
            return [u * (0.2 + v * 0.12), 1.42 - v * 1.0, 0.15 + v * 0.17 - u * u * 0.05 + fold]
        }
        func flow(_ r: Int) -> Float { Float(r) / Float(rows) * 0.35 }
        for r in 0..<rows {
            for c in 0..<columns {
                let tone = c % 2 == 0 ? palette.primary : palette.deep
                mesh.quad([point(c, r + 1), point(c + 1, r + 1), point(c + 1, r), point(c, r)], tone, .cloth, flow: [flow(r + 1), flow(r + 1), flow(r), flow(r)])
            }
        }
    }

    func arm(_ side: Float, _ elbow: ArmyVec, _ hand: ArmyVec, heavy: Bool) {
        let shoulder = ArmyVec(side * 0.22, 1.37, 0)
        mesh.tagged(mesh.part, { min(1, simd_distance($0, shoulder) / 0.42) }) {
        mesh.limb([side * 0.22, 1.37, 0], elbow, 0.065, 0.055, heavy ? palette.steel : palette.deep, heavy ? .metal : .matte)
        mesh.limb(elbow, hand, 0.057, 0.04, kind == 1 ? palette.leather : palette.steel, kind == 1 ? .matte : .metal)
        if mesh.detailed { mesh.ball(hand, 0.05, palette.leather) }
        }
        guard heavy || mesh.detailed else { return }
        mesh.tagged(.body) {
        let r: Float = heavy ? 0.14 : 0.1
        mesh.lathe([[r, -0.06], [r * 0.95, 0.02], [r * 0.6, 0.075], [0, 0.09]], at: [side * 0.235, 1.38, 0], surface: .metal) { k, _ in k == 0 ? palette.steel * 0.7 : palette.steel }
        }
    }

    func body(_ seed: Float, look: ArmyLook, heavy: Bool, archer: Bool) {
        for side in [Float(-1), 1] {
            mesh.tagged(side < 0 ? .left : .right, { max(0, min(1, (0.9 - $0.y) / 0.9)) }) {
                let z = side * look.stride, spread = side * look.spread
                let knee = ArmyVec(spread * 0.92, 0.47, z * 0.6 - 0.05), ankle = ArmyVec(spread, 0.1, z)
                let plated = !archer && look.plate
                mesh.limb([side * 0.1, 0.9, 0], knee, 0.098, 0.07, palette.leather)
                mesh.limb(ankle, knee, 0.052, 0.075, plated ? palette.steel : palette.leather * 0.7, plated ? .metal : .matte)
                if mesh.detailed && plated { mesh.ball(knee, 0.072, palette.steel, .metal) }
                mesh.box([spread, 0.055, z - 0.045], [0.11, 0.11, 0.26], palette.leather * 0.5)
            }
        }
        mesh.lathe([[0.25, look.hem], [0.235, look.hem + 0.07], [0.17, 0.95]], depth: 0.8, segments: 8) { k, j in
            k == 0 ? palette.deep * 0.8 : (j % 2 == 0 ? palette.primary : palette.primary * 0.72)
        }
        let armor = !archer && (heavy || look.plate)
        let mail = !archer && !armor
        let plate = archer ? palette.leather * 1.15 : (mail ? palette.iron : palette.steel)
        mesh.lathe([[0.17, 0.92], [0.185, 1.08], [0.225, 1.28], [0.2, 1.41], [0.08, 1.47]], depth: 0.72, segments: 8, surface: archer ? .matte : .metal) { k, j in mail && (k + j) % 2 == 0 ? plate * 0.75 : plate }
        mesh.lathe([[0.19, 0.93], [0.2, 0.96], [0.19, 1.0]], depth: 0.78, segments: 8) { _, _ in palette.leather }
        if look.tabard {
            mesh.box([0, 1.13, -0.166], [0.21, 0.5, 0.02], palette.primary)
            mesh.box([0, 1.13, 0.163], [0.21, 0.5, 0.02], palette.deep)
        }
        if mesh.detailed {
            mesh.limb([-0.17, 1.4, -0.1], [0.17, 0.98, -0.155], 0.018, 0.018, palette.leather * 0.7, segments: 3)
            mesh.box([look.pouch * 0.17, 0.88, -0.09], [0.09, 0.11, 0.07], palette.leather)
            mesh.box([0, 0.965, -0.158], [0.05, 0.05, 0.02], palette.gold, .metal)
        }
        let skin = palette.skins[look.skin]
        if mesh.detailed { mesh.limb([0, 1.4, 0], [0, 1.5, 0], 0.06, 0.055, skin) }
        mesh.ball([0, 1.565, look.helmet == 0 ? -0.034 : -0.01], 0.108, skin * 0.75, squash: 1.15)
        if mesh.detailed {
            mesh.box([0, 1.55, -0.12], [0.025, 0.04, look.helmet == 0 ? 0.075 : 0.03], skin * 0.65)
            if look.beard { mesh.box([0, 1.485, -0.085], [0.11, 0.08, 0.07], palette.leather * 0.8) }
        }
        helmet(look.helmet, crest: look.crest)
        if look.cape { cape(seed) }
    }

    func bow() {
        mesh.tagged(.guardArm) {
        let grip = ArmyVec(-0.1, 1.5, -0.6), aim = simd_normalize(ArmyVec(0, 0.42, -1))
        let up = simd_normalize(ArmyVec(0, 1, 0.42))
        let nock = grip - aim * 0.52
        func point(_ t: Float) -> ArmyVec {
            grip + up * (t * 0.62) - aim * (0.24 * t * t - (abs(t) > 0.85 ? 0.05 : 0))
        }
        let steps = mesh.detailed ? 8 : 4
        for i in 0..<steps {
            let a = Float(i) / Float(steps) * 2 - 1, b = a + 2 / Float(steps)
            mesh.limb(point(a), point(b), 0.026 - 0.013 * abs(a), 0.026 - 0.013 * abs(b), mesh.detailed && (i == 3 || i == 4) ? palette.leather : palette.wood)
        }
        mesh.limb(point(-1), nock, 0.005, 0.005, palette.cream, segments: 3)
        mesh.limb(point(1), nock, 0.005, 0.005, palette.cream, segments: 3)
        mesh.limb(nock, grip + aim * 0.17, 0.009, 0.009, palette.wood, segments: 4)
        mesh.blade(grip + aim * 0.16, aim, 0.1, 0.025, palette.steel)
        mesh.box(nock + aim * 0.06, [0.05, 0.05, 0.1], palette.bright, turn: simd_quatf(from: [0, 0, -1], to: aim))
        arm(-1, [-0.19, 1.42, -0.29], grip, heavy: false)
        arm(1, [0.38, 1.36, 0.04], nock, heavy: false)
        }
        let low = ArmyVec(0.07, 0.98, 0.21), high = ArmyVec(0.2, 1.45, 0.25)
        mesh.limb(low, high, 0.065, 0.085, palette.leather)
        mesh.limb(high - (high - low) * 0.12, high, 0.092, 0.094, palette.leather * 0.7)
        guard mesh.detailed else { return }
        for i in 0..<5 {
            let base = high + ArmyVec(cosf(Float(i) * 1.26) * 0.045, 0, sinf(Float(i) * 1.26) * 0.045)
            mesh.limb(base, base + [0.03, 0.13, 0.01], 0.007, 0.007, palette.wood, segments: 3)
            mesh.box(base + [0.035, 0.15, 0.01], [0.035, 0.08, 0.035], i % 2 == 0 ? palette.bright : palette.cream)
        }
        mesh.limb([0.24, 0.97, 0.02], [0.27, 0.62, 0.12], 0.03, 0.02, palette.leather)
    }

    func weapon(_ style: Int, heavy: Bool, tilt: SIMD2<Float>) {
        mesh.tagged(.weapon) {
        let hand = ArmyVec(0.36, 1.08, -0.22)
        arm(1, [0.36, 1.12, 0.05], hand, heavy: heavy)
        if style == 0 {
            let d = simd_normalize(ArmyVec(0.05 + tilt.x, 1, -0.16 + tilt.y))
            mesh.limb(hand - d * 0.98, hand + d * 1.25, 0.02, 0.018, palette.wood)
            mesh.limb(hand + d * 1.2, hand + d * 1.29, 0.034, 0.028, palette.gold, .metal)
            mesh.blade(hand + d * 1.27, d, 0.3, 0.05, palette.steel)
        } else if style == 1 {
            let d = simd_normalize(ArmyVec(0.12 + tilt.x * 2, 1, -0.5 + tilt.y * 2))
            mesh.limb(hand - d * 0.13, hand + d * 0.07, 0.022, 0.022, palette.leather)
            mesh.ball(hand - d * 0.15, 0.035, palette.gold, .metal)
            mesh.box(hand + d * 0.08, [0.2, 0.035, 0.05], palette.gold, .metal)
            mesh.blade(hand + d * 0.08, d, 0.8, 0.05, palette.steel * 1.1)
        } else {
            let d = simd_normalize(ArmyVec(0.04 + tilt.x, 1, -0.1 + tilt.y))
            let length: Float = heavy ? 1.12 : 0.65
            mesh.limb(hand - d * (heavy ? 0.95 : 0.35), hand + d * length, 0.024, 0.022, palette.wood)
            let head = hand + d * (length - 0.1)
            for z in heavy ? [Float(-1)] : [Float(-1), 1] {
                mesh.quad([head + [0.015, -0.06, 0], head + [0.015, -0.2, z * 0.24], head + [0.015, 0.17, z * 0.24], head + [0.015, 0.06, 0]], palette.steel * 1.35, .metal)
                mesh.quad([head + [-0.015, 0.06, 0], head + [-0.015, 0.17, z * 0.24], head + [-0.015, -0.2, z * 0.24], head + [-0.015, -0.06, 0]], palette.steel * 1.35, .metal)
            }
            if heavy { mesh.blade(head, [0, 0.1, 1], 0.2, 0.05, palette.steel) }
            mesh.limb(head - d * 0.08, head + d * 0.1, 0.036, 0.036, palette.gold, .metal)
            mesh.blade(head + d * 0.08, d, 0.25, 0.04, palette.steel)
        }
        }
    }

    func standard(_ seed: Float) {
        let foot = ArmyVec(0.36, 0.15, -0.22), top = ArmyVec(0.36, 3.85, -0.12)
        arm(1, [0.36, 1.12, 0.05], [0.36, 1.12, -0.2], heavy: kind == 2)
        mesh.limb(foot, top, 0.028, 0.024, palette.wood)
        for y in [Float(1.5), 2.35, 3.7] {
            mesh.limb([0.36, y, -0.17], [0.36, y + 0.07, -0.17], 0.045, 0.045, palette.gold, .metal)
        }
        mesh.ball(top, 0.075, palette.gold, .metal)
        mesh.blade(top, [0, 1, 0], 0.34, 0.075, palette.gold)
        for side in [Float(-1), 1] {
            mesh.blade(top, [side, 0.5, 0], 0.24, 0.04, palette.gold)
        }
        let columns = mesh.detailed ? 18 : 8, rows = mesh.detailed ? 8 : 4
        func surface(_ u: Float, _ v: Float) -> ArmyVec {
            let length = 1.65 - 0.42 * (1 - abs(v))
            return [0.38 + u * length, 3.08 + v * (0.6 - 0.1 * u) - 0.12 * u * u, -0.13 + sinf(u * 7) * 0.09 * u + u * 0.15]
        }
        func point(_ c: Int, _ r: Int) -> ArmyVec {
            surface(Float(c) / Float(columns), Float(r) / Float(rows) * 2 - 1)
        }
        func flow(_ u: Float) -> Float { u }
        func flow(_ c: Int) -> Float { flow(Float(c) / Float(columns)) }
        for shape in emblem() {
            let mapped = shape.map { SIMD2<Float>(0.45 + $0.x * 0.36, $0.y * 0.82) }
            for side in [Float(-1), 1] {
                mesh.quad(mapped.map { surface($0.x, $0.y) + [0, 0, side * 0.018] }, palette.gold, .cloth, flow: mapped.map { flow($0.x) })
            }
        }
        for r in 0..<rows {
            for c in 0..<columns {
                let v = (Float(r) + 0.5) / Float(rows) * 2 - 1
                let border = r == 0 || r == rows - 1 || c >= columns - 2 || c == 0
                let tone = border ? palette.gold : (abs(v) > 0.62 ? palette.deep : palette.primary)
                mesh.quad([point(c, r), point(c + 1, r), point(c + 1, r + 1), point(c, r + 1)], tone, .cloth, flow: [flow(c), flow(c + 1), flow(c + 1), flow(c)])
            }
        }
    }

    mutating func soldier(_ x: Float, _ z: Float, index: Int, rank: Int, bearer: Bool, pushing: Float = 0) {
        let heavy = kind == 2, archer = kind == 1
        let seed = random.next(0, 6)
        let size = random.next(0.47, 0.525)
        let yaw = random.next(-0.16, 0.16), lean = random.next(-0.045, 0.02), roll = random.next(-0.025, 0.025)
        let cast = random.next(0, 1), dress = random.next(0, 1)
        let helmets = archer ? [0, 0, 1, 0, 2] : (heavy ? (attacker ? [3, 2, 3, 1] : [3, 4, 3, 4]) : (attacker ? [2, 1, 2, 0, 3, 4] : [4, 1, 2, 4, 3, 1]))
        let look = ArmyLook(
            stride: random.next(0.06, 0.17) * (random.next(0, 1) < 0.78 ? -1 : 1), spread: random.next(0.115, 0.17), hem: heavy ? random.next(0.5, 0.6) : random.next(0.54, 0.72),
            helmet: helmets[min(helmets.count - 1, Int(cast * Float(helmets.count)))], skin: min(3, Int(random.next(0, 4))),
            crest: bearer || (!archer && dress > 0.93), cape: bearer || (!archer && dress > (heavy ? 0.72 : 0.84)), plate: heavy || dress < 0.36,
            tabard: random.next(0, 1) < 0.6, beard: random.next(0, 1) < 0.45, pouch: random.next(-1, 1) < 0 ? -1 : 1)
        palette = base.worn(random.next(0.72, 1.18), random.next(0.02, 0.26), random.next(0.7, 1.12), random.next(0.7, 1.4))
        var frame = simd_float4x4(simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: lean, axis: [1, 0, 0]) * simd_quatf(angle: roll, axis: [0, 0, 1]))
        for i in 0..<3 { frame[i] *= size }
        frame[3] = [x + random.next(-0.05, 0.05), 0, z + random.next(-0.06, 0.06), 1]
        let tilt = SIMD2<Float>(random.next(-0.06, 0.06), random.next(-0.12, 0.08))
        let raise = random.next(-0.07, 0.06), turn = random.next(-0.1, 0.25)
        mesh.frame = frame
        mesh.rank = rank
        mesh.part = .body
        body(seed, look: look, heavy: heavy, archer: archer)
        if bearer {
            standard(seed)
            arm(-1, [-0.36, 1.12, 0.02], [-0.3, 1.0, -0.22], heavy: heavy)
        } else if archer {
            bow()
        } else if pushing != 0 {
            let inner = pushing
            arm(inner, [inner * 0.36, 1.12, -0.05], [inner * 0.46, 1.0, -0.26], heavy: true)
            arm(-inner, [-inner * 0.32, 1.12, -0.12], [inner * 0.12, 1.02, -0.34], heavy: true)
        } else {
            weapon(heavy ? 2 : (index % 5 == 1 ? 1 : (attacker && index % 5 == 3 ? 2 : 0)), heavy: heavy, tilt: tilt)
            mesh.tagged(.guardArm) {
                let center = ArmyVec(-0.19, (heavy ? 0.88 : 1.02) + raise, -0.4)
                arm(-1, [-0.36, 1.1, -0.06], [-0.22, 1.05 + raise, -0.33], heavy: heavy)
                if heavy {
                    shield(center, [0.33, 0.6], style: attacker ? 0 : 2, yaw: turn)
                } else {
                    shield(center, attacker ? [0.34, 0.34] : [0.28, 0.48], style: attacker ? 0 : 1, yaw: turn)
                }
            }
        }
    }

    mutating func ram() {
        palette = base
        mesh.frame = simd_float4x4(diagonal: [0.86, 0.8, 0.86, 1])
        mesh.rank = 0
        mesh.part = .fixed
        let wood = palette.wood * 0.8, iron = palette.iron, gold = palette.gold
        let forward = simd_quatf(from: [0, 1, 0], to: [0, 0, -1])
        mesh.part = .beam
        mesh.lathe([[0, -2.1], [0.23, -2.1], [0.26, 0], [0.27, 1.65]], at: [0, 1.05, 0], turn: forward, segments: 12) { _, j in wood * (j % 2 == 0 ? 0.72 : 0.6) }
        mesh.lathe([[0.27, 1.5], [0.34, 1.55], [0.34, 1.95], [0.2, 2.2], [0.06, 2.4], [0, 2.42]], at: [0, 1.05, 0], turn: forward, segments: 12, surface: .metal) { k, _ in k == 1 ? gold : iron }
        mesh.part = .fixed
        for side in [Float(-1), 1] {
            mesh.box([side * 0.52, 0.48, 0], [0.13, 0.16, 3.4], wood * 0.8)
            mesh.box([side * 0.62, 1.0, 0], [0.07, 0.07, 3.5], wood)
            for z in [Float(-1.45), 0, 1.45] {
                mesh.limb([side * 0.52, 0.48, z], [side * 0.5, 1.85, z], 0.065, 0.055, wood * 0.75)
                mesh.limb([side * 0.5, 1.85, z], [0, 2.4, z], 0.055, 0.055, wood * 0.75)
                mesh.limb([side * 0.5, 1.8, z], [side * 0.2, 1.2, z], 0.018, 0.018, iron, .metal)
            }
            for z in [Float(-1.1), 1.1] {
                let axle = simd_quatf(from: [0, 1, 0], to: [side, 0, 0])
                mesh.lathe([[0.3, -0.05], [0.38, -0.05], [0.38, 0.05], [0.3, 0.05], [0.3, -0.05]], at: [side * 0.68, 0.38, z], turn: axle, segments: 14, surface: .metal) { _, _ in iron }
                mesh.lathe([[0, -0.07], [0.08, -0.07], [0.08, 0.08], [0, 0.1]], at: [side * 0.68, 0.38, z], turn: axle, surface: .metal) { _, _ in gold }
                for i in 0..<4 {
                    let a = Float(i) * .pi / 4
                    let d = ArmyVec(0, cosf(a), sinf(a)) * 0.33
                    mesh.limb(ArmyVec(side * 0.68, 0.38, z) - d, ArmyVec(side * 0.68, 0.38, z) + d, 0.028, 0.028, wood, segments: 4)
                }
            }
            for row in 0..<4 {
                for plank in 0..<9 {
                    let t = (Float(row) + 0.5) / 4
                    let tone = (row + plank) % 2 == 0 ? palette.leather : simd_mix(palette.leather, palette.wood, ArmyVec(repeating: 0.45 + 0.2 * sinf(Float(plank * 5 + row))))
                    mesh.box([side * (0.66 - t * 0.64), 1.77 + t * 0.7, (Float(plank) - 4) * 0.4], [0.27, 0.035, 0.385], tone, .matte, turn: simd_quatf(angle: -side * 0.88, axis: [0, 0, 1]))
                }
            }
        }
        for z in [Float(-1.1), 1.1] {
            mesh.limb([-0.68, 0.38, z], [0.68, 0.38, z], 0.045, 0.045, iron, .metal)
        }
        mesh.limb([0, 2.47, -1.85], [0, 2.47, 1.85], 0.05, 0.05, gold, .metal)
    }

    mutating func build() -> ArmyMesh {
        let engine = kind == 2 && attacker
        let columns = 10, rows = 8
        let standardSlot = engine ? 70 : 25
        let order = (0..<80).map { slot in
            (slot, slot == standardSlot ? -1 : random.next(0, 1) - Float(slot / columns) * 0.07 + 0.5)
        }.sorted { $0.1 < $1.1 }
        var ranks = [Int](repeating: 0, count: 80)
        for (rank, entry) in order.enumerated() { ranks[entry.0] = rank }
        for row in 0..<rows {
            for column in 0..<columns {
                let slot = row * columns + column
                var x = (Float(column) - 4.5) * 0.55 + (row % 2 == 0 ? -0.07 : 0.07)
                var push: Float = 0
                if engine {
                    let side: Float = column < 5 ? -1 : 1
                    let lane = column < 5 ? 4 - column : column - 5
                    x = side * (0.87 + Float(lane) * 0.45)
                    push = lane == 0 ? -side : 0
                }
                soldier(x, Float(row) * 0.58 - 1.95, index: slot + row * 3, rank: ranks[slot], bearer: slot == standardSlot, pushing: push)
            }
        }
        if engine { ram() }
        return mesh
    }
}

private final class ArmyRig {
    let materials: [SCNMaterial]
    var move: Float
    var fight: Float
    var time: CFTimeInterval
    var pose = SIMD3<Float>(repeating: -1)

    init(_ formation: SCNNode, move: Float, fight: Float, time: CFTimeInterval) {
        materials = ArmyLibrary.materials.map { $0.copy() as! SCNMaterial }
        self.move = move
        self.fight = fight
        self.time = time
        guard let near = formation.geometry?.copy() as? SCNGeometry else { return }
        near.materials = materials
        near.levelsOfDetail = formation.geometry?.levelsOfDetail?.compactMap {
            guard let far = $0.geometry?.copy() as? SCNGeometry else { return nil }
            far.materials = materials
            return SCNLevelOfDetail(geometry: far, worldSpaceDistance: $0.worldSpaceDistance)
        }
        formation.geometry = near
    }

    func apply(_ next: SIMD3<Float>) {
        guard next != pose else { return }
        pose = next
        for material in materials { ArmyLibrary.set(material, next) }
    }
}

private enum ArmyLibrary {
    static let lock = NSLock()
    static var cache: [Int: SCNGeometry] = [:]
    static let rigs = NSMapTable<SCNNode, ArmyRig>.weakToStrongObjects()

    static func set(_ material: SCNMaterial, _ pose: SIMD3<Float>) {
        material.setValue(NSValue(scnVector4: SCNVector4(pose.x, pose.y, pose.z, 0)), forKey: "armyPose")
    }

    static let motion = """
    #pragma arguments
    float4 armyPose;
    #pragma body
    float armyCode = floor(_geometry.texcoords[0].x + 0.5);
    float armyWeight = _geometry.texcoords[0].y;
    float armyRank = floor(armyCode / 8.0);
    float armyPart = armyCode - armyRank * 8.0;
    float armyTime = scn_frame.time;
    float3 armyPoint = _geometry.position.xyz;
    if (armyPart > 6.5) {
        armyPoint.z += armyPose.y * (0.18 - 0.55 * pow(0.5 + 0.5 * sin(armyTime * 3.2), 3.0));
    } else if (armyPart < 5.5) {
        float armyOffset = fract(armyRank * 0.618034);
        float armyStep = armyTime * 7.4 + armyOffset * 1.5;
        float armyBeat = pow(max(0.0, sin(armyTime * (2.7 + armyOffset) + armyOffset * 25.0)), 4.0);
        float armyFront = 1.0 - 0.7 * smoothstep(-1.5, 0.1, armyPoint.z);
        float armyStrike = armyPose.y * armyBeat * armyFront;
        float armyHeight = clamp((armyPoint.y - 0.4) / 0.4, 0.0, 1.4);
        bool armyLeg = armyPart > 0.5 && armyPart < 2.5;
        float armyLift = abs(cos(armyStep)) * 0.022 * armyPose.x;
        if (armyLeg) {
            float armySide = armyPart < 1.5 ? 1.0 : -1.0;
            armyPoint.z += sin(armyStep) * armySide * armyWeight * 0.15 * armyPose.x;
            armyPoint.y += max(0.0, -cos(armyStep) * armySide) * armyWeight * 0.085 * armyPose.x + armyLift * (1.0 - armyWeight);
        } else {
            armyPoint.y += armyLift;
            armyPoint.z -= armyHeight * (armyStrike * 0.07 + armyPose.x * 0.022);
            armyPoint.x += armyHeight * sin(armyTime * 1.3 + armyOffset * 19.0) * (0.006 + 0.018 * armyPose.y);
        }
        if (armyPart > 2.5 && armyPart < 3.5) {
            armyPoint.z -= armyStrike * armyWeight * 0.26;
            armyPoint.y -= armyStrike * armyWeight * 0.05;
            armyPoint.z += sin(armyStep) * armyWeight * 0.025 * armyPose.x;
        } else if (armyPart > 3.5 && armyPart < 4.5) {
            armyPoint.z += armyWeight * (armyPose.y * 0.035 * sin(armyTime * 4.1 + armyOffset * 31.0) - armyStrike * 0.04);
            armyPoint.y += armyWeight * armyPose.y * 0.03;
        } else if (armyPart > 4.5) {
            float armyWave = armyTime * 3.6 + armyOffset * 6.28 - armyWeight * 6.5;
            armyPoint.z += armyWeight * sin(armyWave) * 0.1;
            armyPoint.y += armyWeight * sin(armyWave * 0.7) * 0.025;
            _geometry.normal = normalize(_geometry.normal + float3(armyWeight * cos(armyWave) * 0.45, 0.0, 0.0));
        }
        if (armyRank >= ceil(armyPose.z * 80.0 - 0.001)) {
            armyPoint = float3(0.0);
        }
    }
    _geometry.position.xyz = armyPoint;
    """

    static let materials: [SCNMaterial] = ArmySurface.allCases.map { surface in
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor.white
        material.metalness.contents = surface == .metal ? 0.85 : 0.0
        material.roughness.contents = surface == .metal ? 0.36 : 0.66
        material.isDoubleSided = true
        material.shaderModifiers = [.geometry: motion]
        set(material, [0, 0, 1])
        return material
    }

    static func geometry(attacker: Bool, kind: Int) -> SCNGeometry {
        lock.lock()
        defer { lock.unlock() }
        let key = kind * 2 + (attacker ? 1 : 0)
        if let found = cache[key] { return found }
        var near = ArmySculptor(attacker: attacker, kind: kind, detailed: true)
        var far = ArmySculptor(attacker: attacker, kind: kind, detailed: false)
        let result = near.build().geometry(materials)
        result.levelsOfDetail = [SCNLevelOfDetail(geometry: far.build().geometry(materials), worldSpaceDistance: 55)]
        cache[key] = result
        return result
    }

    static func rig(_ root: SCNNode, move: Float, fight: Float, time: CFTimeInterval) -> ArmyRig? {
        if let found = rigs.object(forKey: root) { return found }
        guard let formation = root.childNode(withName: "formation", recursively: false) else { return nil }
        let made = ArmyRig(formation, move: move, fight: fight, time: time)
        rigs.setObject(made, forKey: root)
        return made
    }
}

func poseArmy(_ node: SCNNode, moving: Bool, fighting: Bool, strength: Double) {
    ArmyLibrary.lock.lock()
    defer { ArmyLibrary.lock.unlock() }
    let now = CACurrentMediaTime()
    let move: Float = moving ? 1 : 0, fight: Float = fighting ? 1 : 0
    guard let rig = ArmyLibrary.rig(node, move: move, fight: fight, time: now) else { return }
    let blend = Float(1 - exp(-max(0, now - rig.time) * 7))
    rig.time = now
    rig.move += (move - rig.move) * blend
    rig.fight += (fight - rig.fight) * blend
    if abs(rig.move - move) < 0.004 { rig.move = move }
    if abs(rig.fight - fight) < 0.004 { rig.fight = fight }
    rig.apply([rig.move, rig.fight, Float(min(1, max(0, strength)))])
}

func makeArmy(attacker: Bool, kind: Int) -> SCNNode {
    let style = min(2, max(0, kind))
    let root = SCNNode()
    root.name = "\(attacker ? "attacker" : "defender")-army-\(style)"
    let formation = SCNNode(geometry: ArmyLibrary.geometry(attacker: attacker, kind: style))
    formation.name = "formation"
    formation.castsShadow = true
    root.addChildNode(formation)
    root.addChildNode(rankTorch(lit: style == 0))
    return root
}
