import Foundation

enum Motion {
    typealias V3 = SIMD3<Float>
    typealias Q = SIMD4<Float>

    static let joints = 24
    static let columns = 32
    static let hipsColumn = 24
    static let travelColumn = 25
    static let contactColumn = 26
    static let handColumn = 27
    static let hipsRange: Float = 4
    static let travelRange: Float = 8
    static let version: UInt32 = 1

    enum Joint: Int, CaseIterable, Sendable {
        case hips, spine, chest, upperChest, neck, head
        case clavicleL, upperArmL, foreArmL, handL
        case clavicleR, upperArmR, foreArmR, handR
        case thighL, shinL, footL, toeL
        case thighR, shinR, footR, toeR
        case propR, propL
    }

    static let parents: [Int] = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 0, 14, 15, 16, 0, 18, 19, 20, 13, 9]

    enum People: Int, CaseIterable, Sendable {
        case orcs, goblins, clans, men, elves, dwarves
    }

    struct Build: Sendable {
        var leg: Float
        var torso: Float
        var arm: Float
        var shoulders: Float
        var hips: Float
        var neck: Float
        var head: Float
    }

    static let builds: [Build] = [
        Build(leg: 0.985, torso: 1.10, arm: 1.12, shoulders: 1.24, hips: 1.14, neck: 0.80, head: 1.10),
        Build(leg: 0.730, torso: 0.76, arm: 0.90, shoulders: 0.82, hips: 0.84, neck: 0.80, head: 0.98),
        Build(leg: 1.020, torso: 1.04, arm: 1.03, shoulders: 1.09, hips: 1.04, neck: 0.98, head: 1.02),
        Build(leg: 1.000, torso: 1.00, arm: 1.00, shoulders: 1.00, hips: 1.00, neck: 1.00, head: 1.00),
        Build(leg: 1.085, torso: 1.02, arm: 1.05, shoulders: 0.95, hips: 0.95, neck: 1.10, head: 0.98),
        Build(leg: 0.690, torso: 0.86, arm: 0.84, shoulders: 1.12, hips: 1.06, neck: 0.75, head: 1.05),
    ]

    static let rest: [[V3]] = builds.map { restPose($0) }
    static let offsets: [[V3]] = rest.map { r in (0 ..< joints).map { parents[$0] < 0 ? r[$0] : r[$0] - r[parents[$0]] } }
    static let heights: [Float] = zip(rest, builds).map { $0[5].y + 0.175 * $1.head }

    static func restPose(_ b: Build) -> [V3] {
        var p = [V3](repeating: .zero, count: joints)
        let l = b.leg, t = b.torso
        p[0] = V3(0, 0.955 * l, 0)
        p[1] = p[0] + V3(0, 0.105, -0.010) * t
        p[2] = p[1] + V3(0, 0.140, -0.010) * t
        p[3] = p[2] + V3(0, 0.140, -0.005) * t
        p[4] = p[3] + V3(0, 0.150, -0.005) * t
        p[5] = p[4] + V3(0, 0.095, 0.025) * b.neck
        let d: Float = 0.70710678
        for (s, c) in [(Float(1), 6), (Float(-1), 10)] {
            p[c] = p[3] + V3(s * 0.020 * b.shoulders, 0.105 * t, 0.015 * t)
            p[c + 1] = p[3] + V3(s * 0.185 * b.shoulders, 0.095 * t, -0.005 * t)
            p[c + 2] = p[c + 1] + V3(s * d, -d, 0) * (0.290 * b.arm)
            p[c + 3] = p[c + 2] + V3(s * d, -d, 0) * (0.255 * b.arm)
        }
        for (s, c) in [(Float(1), 14), (Float(-1), 18)] {
            p[c] = V3(s * 0.092 * b.hips, 0.915 * l, 0)
            p[c + 1] = p[c] + V3(0, -0.420 * l, 0)
            p[c + 2] = p[c + 1] + V3(0, -0.410 * l, 0)
            p[c + 3] = p[c + 2] + V3(0, -0.060 * l, 0.135 * l)
        }
        p[22] = p[13] + V3(-d, -d, 0) * (0.080 * b.arm)
        p[23] = p[9] + V3(d, -d, 0) * (0.080 * b.arm)
        return p
    }

    enum Clip: Int, CaseIterable, Sendable {
        case walkSlow, walk, walkFast, jog, run, sprint
        case march, walkTired, limp, uphill, downhill, stairs
        case walkBack, stepLeft, stepRight, guardWalk, guardRun, flee, carryWalk, sneak, pushRam
        case idleA, idleB, idleC, idleD, idleE, idleF, idleTired, idleCold, sit
        case guardSword, guardSpear, guardAxe, guardBow
        case breathe, cower, cheer, drum, standard, dig, hammerWork, help, climb
        case armsSword, armsSpear, armsAxe, armsShield, armsBow, armsStandard
        case start, stop, turnLeft, turnRight, turnAround, stumble, rise
        case swordCut, swordBackhand, swordThrust, spearThrust, spearHigh, axeChop, axeSweep, hammerSmash, shieldBash
        case blockHigh, blockShield, parry, shove, recoil, stagger
        case bowDraw, bowAim, bowLoose, bowReload, throwStone, shout, wave
        case hitFront, hitBack, hitLeft, hitRight, hitHead, hitLeg
        case deathBack, deathFront, deathLeft, deathRight, deathCrumple, deathKnees, deathSpin, deathArrow, deathBlast, deathSlow, deathStairs, deathHead
        case waitWeight, waitOther, waitLook, waitTalk, waitFire, waitStretch, waitYawn, waitSquat, waitHeels, waitStamp, waitHip, waitStrap, waitHands, waitShoulder, waitShield
        case restWeight, restOther, restLook, restTalk, restFire, restStretch, restYawn, restSquat, restHeels, restStamp, restHip, restStrap, restHands, restShoulder, restShield, restLean
        case pick, tamp, weave
        case waitListen, restListen
        case readyFront, readyBack, readyWide, readySide, lanceFront, lanceBack, lanceWide, lanceSide, heftFront, heftBack, heftWide, heftSide
        case restTalkFar, restListenFar
        case stoopWalk, duckWalk, squatWalk, crawl, slide
        case mount, drop, crash, riseSeat, stairsDown
    }

    struct Entry: Sendable {
        var row: UInt32 = 0
        var count: UInt32 = 0
        var fps: Float = 30
        var duration: Float = 1
        var stride: Float = 0
        var speed: Float = 0
        var contact: Float = -1
        var flags: UInt32 = 0
    }

    static let loops: UInt32 = 1
    static let locomotion: UInt32 = 2
    static let twoHands: UInt32 = 4
    static let armsOnly: UInt32 = 8
    static let travels: UInt32 = 16
    static let endsDown: UInt32 = 32
    static let shieldDown: UInt32 = 64
    static let planted: UInt32 = 128
    static let page = 16384
    static let sill: Float = 0.75
    static func rungs(_ people: Int) -> Float { builds[people].leg < 0.8 ? 0.30 : 0.60 }
    static func mounting(_ phase: Float) -> (ahead: Float, up: Float) {
        let a = smooth(phase, 0.02, 0.92), b = smooth(phase, 0.26, 0.74)
        return (1.35 * a, -sill * b)
    }
    static let listening = 20
    static let bladeWaits: [Clip] = [.waitWeight, .waitOther, .waitLook, .waitTalk, .waitFire, .waitStretch, .waitYawn, .waitSquat, .waitHeels, .waitStamp, .waitHip, .waitStrap, .waitHands, .waitShoulder, .waitShield]
    static let shaftWaits: [Clip] = [.restWeight, .restOther, .restLook, .restTalk, .restFire, .restStretch, .restYawn, .restSquat, .restHeels, .restStamp, .restHip, .restStrap, .restHands, .restShoulder, .restShield, .restLean]
    static func waitClip(_ gear: Gear, _ pose: Int, far: Bool = false) -> Clip {
        let shaft = gear == .spear || gear == .spearShield
        if shaft, far, pose == 3 || pose == listening { return pose == 3 ? .restTalkFar : .restListenFar }
        if pose == listening { return shaft ? .restListen : .waitListen }
        if pose > 15 { return [.idleB, .idleC, .idleE, .idleF][min(pose, 19) - 16] }
        return shaft ? shaftWaits[pose] : bladeWaits[min(pose, bladeWaits.count - 1)]
    }
    static func ready(_ gear: Gear) -> [Clip] {
        switch gear {
        case .sword, .swordShield, .bow: [.readyFront, .readyBack, .readyWide, .readySide]
        case .spear, .spearShield: [.lanceFront, .lanceBack, .lanceWide, .lanceSide]
        case .axe, .hammer: [.heftFront, .heftBack, .heftWide, .heftSide]
        case .none, .standard, .drum: [.idleA, .idleB, .idleC, .idleD, .idleE, .idleF]
        }
    }
}

extension Motion {
    static func dot(_ a: V3, _ b: V3) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
    static func dot(_ a: Q, _ b: Q) -> Float { a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w }
    static func cross(_ a: V3, _ b: V3) -> V3 { V3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
    static func length(_ a: V3) -> Float { dot(a, a).squareRoot() }
    static func unit(_ a: V3) -> V3 { let l = length(a); return l > 1e-9 ? a / l : V3(0, 1, 0) }
    static func unit(_ q: Q) -> Q { q / max(dot(q, q).squareRoot(), 1e-9) }
    static func inverse(_ q: Q) -> Q { Q(-q.x, -q.y, -q.z, q.w) }
    static func mul(_ a: Q, _ b: Q) -> Q {
        Q(a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
          a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }
    static func turn(_ q: Q, _ v: V3) -> V3 { let u = V3(q.x, q.y, q.z), t = 2 * cross(u, v); return v + q.w * t + cross(u, t) }
    static func mix(_ a: Q, _ b: Q, _ t: Float) -> Q { t <= 0 ? a : unit(a + ((dot(a, b) < 0 ? -b : b) - a) * t) }
    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    static func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
    static func smooth(_ x: Float, _ a: Float, _ b: Float) -> Float { let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
    static func wrap(_ a: Float) -> Float { a - (a / (2 * .pi)).rounded() * 2 * .pi }
    static func about(_ axis: Int, _ a: Float) -> Q { var q = Q(0, 0, 0, cos(a / 2)); q[axis] = sin(a / 2); return q }
    static func log(_ q0: Q) -> V3 {
        let q = q0.w < 0 ? -q0 : q0, v = V3(q.x, q.y, q.z), s = length(v)
        return s < 1e-6 ? 2 * v : v / s * (2 * atan2(s, q.w))
    }
    static func exp(_ v: V3) -> Q {
        let a = length(v)
        if a < 1e-6 { return unit(Q(v.x / 2, v.y / 2, v.z / 2, 1)) }
        let u = v / a * sin(a / 2)
        return Q(u.x, u.y, u.z, cos(a / 2))
    }
    static func between(_ a: V3, _ b: V3) -> Q {
        let u = unit(a), v = unit(b), d = dot(u, v)
        if d < -0.9999 { let c = unit(cross(u, abs(u.x) < 0.8 ? V3(1, 0, 0) : V3(0, 1, 0))); return Q(c.x, c.y, c.z, 0) }
        let c = cross(u, v)
        return unit(Q(c.x, c.y, c.z, 1 + d))
    }

    struct Pose {
        var q = ContiguousArray<Q>(repeating: Q(0, 0, 0, 1), count: Motion.joints)
        var hips = V3(0, 0.955, 0)
        var effort: Float = 0
        var contact = SIMD2<Float>(0, 0)
        var shaft: Float = 0
        var hand = Q(0.5, 0.5, 0, 0)

        func points(_ people: Int) -> [V3] {
            var p = [V3](repeating: hips, count: Motion.joints)
            for j in 1 ..< Motion.joints { p[j] = p[Motion.parents[j]] + Motion.turn(q[Motion.parents[j]], Motion.offsets[people][j]) }
            return p
        }
    }

    final class Library: @unchecked Sendable {
        let rows: Int
        let entries: [Entry]
        let texels: [Int16]
        private let clips = Clip.allCases.count

        init?(_ data: Data) {
            let bytes = [UInt8](data)
            func word(_ i: Int) -> UInt32 { UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24 }
            func real(_ i: Int) -> Float { Float(bitPattern: word(i)) }
            guard bytes.count > 24, Array(bytes[0 ..< 4]) == Array("VMOT".utf8), word(4) == Motion.version, word(8) == 32, word(16) == 6, word(20) == UInt32(clips) else { return nil }
            let n = Int(word(12)), table = 24, body = table + 6 * clips * 32
            guard n > 1, n <= 4 * Motion.page, bytes.count == body + n * 6 * 32 * 8 else { return nil }
            var list = [Entry]()
            for k in 0 ..< 6 * clips {
                let i = table + k * 32
                let e = Entry(row: word(i), count: word(i + 4), fps: real(i + 8), duration: real(i + 12), stride: real(i + 16), speed: real(i + 20), contact: real(i + 24), flags: word(i + 28))
                guard e.count > 1, Int(e.row) + Int(e.count) <= n, Int(e.row) / Motion.page == (Int(e.row) + Int(e.count) - 1) / Motion.page, e.duration > 0, e.duration.isFinite else { return nil }
                list.append(e)
            }
            rows = n
            entries = list
            var t = [Int16](repeating: 0, count: n * 6 * 128)
            for i in t.indices { t[i] = Int16(bitPattern: UInt16(bytes[body + i * 2]) | UInt16(bytes[body + i * 2 + 1]) << 8) }
            texels = t
        }

        func entry(_ people: Int, _ clip: Clip) -> Entry { entries[people * clips + clip.rawValue] }

        func row(_ people: Int, _ clip: Clip, _ phase: Float) -> Float {
            let e = entries[people * clips + clip.rawValue]
            return Float(e.row) + min(Motion.clamp(phase, 0, 1) * Float(e.count - 1), Float(e.count - 1) - 0.002)
        }

        func texel(_ people: Int, _ row: Float, _ column: Int) -> Q {
            let i = Int(row), f = row - Float(i)
            let a = ((people * rows + i) * 32 + column) * 4
            return texels.withUnsafeBufferPointer { t in
                let u = Q(Float(t[a]), Float(t[a + 1]), Float(t[a + 2]), Float(t[a + 3])), v = Q(Float(t[a + 128]), Float(t[a + 129]), Float(t[a + 130]), Float(t[a + 131]))
                return (u + (v - u) * f) * (1 / 32767)
            }
        }

        func sample(_ people: Int, _ row: Float, into p: inout Pose) {
            for j in 0 ..< Motion.joints { p.q[j] = Motion.unit(texel(people, row, j)) }
            let h = texel(people, row, Motion.hipsColumn), c = texel(people, row, Motion.contactColumn)
            p.hips = V3(h.x, h.y, h.z) * Motion.hipsRange
            p.effort = h.w
            p.contact = SIMD2(c.x, c.y)
            p.shaft = c.z
            p.hand = texel(people, row, Motion.handColumn)
        }

        func travel(_ people: Int, _ clip: Clip, _ phase: Float) -> (x: Float, z: Float, turn: Float) {
            let t = texel(people, row(people, clip, phase), Motion.travelColumn)
            return (t.x * Motion.travelRange, t.y * Motion.travelRange, t.z * 2 * .pi)
        }

        func phase(_ people: Int, _ clip: Clip, turned angle: Float) -> Float {
            var lo: Float = 0, hi: Float = 1
            for _ in 0 ..< 12 { let m = (lo + hi) / 2; if abs(travel(people, clip, m).turn) < abs(angle) { lo = m } else { hi = m } }
            return (lo + hi) / 2
        }
    }

    enum Gear: UInt8, CaseIterable, Sendable { case none, sword, swordShield, spear, spearShield, axe, hammer, bow, standard, drum }

    static func unitValue(_ seed: UInt32, _ k: UInt32) -> Float {
        var x = seed &+ k &* 0x9E37_79B9
        x = (x ^ (x >> 16)) &* 0x85EB_CA6B
        x = (x ^ (x >> 13)) &* 0xC2B2_AE35
        x ^= x >> 16
        return Float(x >> 8) / 16_777_216
    }

    static let paces: [(clip: Clip, speed: Float, stride: Float)] = [
        (.walkSlow, 0.6016, 1.0648), (.walk, 1.1862, 1.3049), (.walkFast, 1.6754, 1.6922), (.jog, 2.6580, 2.0467), (.run, 3.4053, 2.5199), (.sprint, 4.4378, 2.9854),
    ]

    static func fit(people: Int, scale: Float) -> Float { scale * 1.76 / heights[people] }

    static func stride(people: Int, speed: Float, scale: Float) -> Float {
        let leg = builds[people].leg, f = fit(people: people, scale: scale), v = speed / (f * leg.squareRoot())
        if v <= paces[0].speed { return max(0.05, paces[0].stride * v / paces[0].speed) * leg * f }
        for i in 1 ..< paces.count where v <= paces[i].speed {
            let a = paces[i - 1], b = paces[i]
            return mix(a.stride, b.stride, clamp((v - a.speed) / (b.speed - a.speed), 0, 1)) * leg * f
        }
        return paces.last!.stride * leg * f
    }

    static func strike(_ gear: Gear, _ pick: Float) -> Clip {
        switch gear {
        case .none, .bow, .standard, .drum: .shove
        case .sword: pick < 0.45 ? .swordCut : pick < 0.8 ? .swordBackhand : .swordThrust
        case .swordShield: pick < 0.38 ? .swordCut : pick < 0.62 ? .swordThrust : pick < 0.86 ? .swordBackhand : .shieldBash
        case .spear: .spearThrust
        case .spearShield: pick < 0.85 ? .spearHigh : .shieldBash
        case .axe: pick < 0.6 ? .axeChop : .axeSweep
        case .hammer: pick < 0.75 ? .hammerSmash : .axeSweep
        }
    }

    static func block(_ gear: Gear, _ pick: Float) -> Clip {
        switch gear {
        case .swordShield, .spearShield: pick < 0.4 ? .blockHigh : .blockShield
        default: .parry
        }
    }

    static func guarding(_ gear: Gear) -> Clip {
        switch gear {
        case .spear: .guardSpear
        case .axe, .hammer: .guardAxe
        case .bow: .guardBow
        default: .guardSword
        }
    }

    static func waits(_ gear: Gear) -> [Int] {
        switch gear {
        case .none, .drum: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]
        case .sword, .axe, .hammer: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]
        case .swordShield: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14]
        case .spear: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15]
        case .spearShield: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14]
        case .bow: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 17, 18, 19]
        case .standard: []
        }
    }

    struct Company {
        private var counts = ContiguousArray<Int>(repeating: 0, count: 21), total = 0
        init() {}
        mutating func add(_ pose: Int) { total += 1; if pose >= 0 { counts[pose] += 1 } }
        mutating func change(_ old: Int, _ new: Int) { if old >= 0 { counts[old] -= 1 }; if new >= 0 { counts[new] += 1 } }
        mutating func remove(_ pose: Int) { total -= 1; if pose >= 0 { counts[pose] -= 1 } }
        var taken: UInt32 {
            let most = max(1, total / 10)
            var m: UInt32 = 0
            for k in 0 ..< 21 where counts[k] >= most { m |= 1 << UInt32(k) }
            return m
        }
    }

    static func carrying(_ gear: Gear) -> Clip? {
        switch gear {
        case .sword: .armsSword
        case .swordShield: .armsShield
        case .spear, .spearShield: .armsSpear
        case .axe, .hammer: .armsAxe
        case .bow: .armsBow
        case .standard: .armsStandard
        case .none, .drum: nil
        }
    }

    static func seconds(_ clip: Clip) -> Float {
        switch clip {
        case .swordCut: 1.35
        case .swordBackhand: 1.40
        case .swordThrust: 1.15
        case .spearThrust: 1.25
        case .spearHigh: 1.45
        case .axeChop: 1.85
        case .axeSweep: 1.95
        case .hammerSmash: 2.15
        case .shieldBash: 1.20
        case .blockHigh: 1.15
        case .blockShield, .parry, .recoil: 1.10
        case .shove: 1.25
        case .stagger, .shout, .mount: 1.90
        case .stumble, .bowLoose: 1.50
        case .bowDraw: 2.0
        case .bowReload: 2.2
        default: 1
        }
    }

    static func hit(from angle: Float, force: Float, pick: Float) -> Clip {
        if force > 0.75 { return .stagger }
        let a = abs(wrap(angle))
        if a > 2.2 { return .hitBack }
        if a > 0.8 { return wrap(angle) > 0 ? .hitLeft : .hitRight }
        return pick < 0.3 ? .recoil : pick < 0.6 ? .hitFront : pick < 0.8 ? .hitHead : .hitLeg
    }

    static func fall(cause: UInt8, from angle: Float, force: Float, onStairs: Bool, pick: Float) -> Clip {
        if onStairs { return .deathStairs }
        if cause == 2 { return force > 0.7 ? .deathBlast : .deathCrumple }
        let a = abs(wrap(angle))
        if cause == 1 { return pick < 0.45 ? .deathArrow : pick < 0.65 ? .deathKnees : pick < 0.85 ? .deathSlow : .deathCrumple }
        if a > 2.2 { return pick < 0.7 ? .deathFront : .deathKnees }
        if a > 0.8 { return wrap(angle) > 0 ? (pick < 0.75 ? .deathRight : .deathSpin) : (pick < 0.75 ? .deathLeft : .deathSpin) }
        return pick < 0.35 ? .deathBack : pick < 0.5 ? .deathHead : pick < 0.62 ? .deathSpin : pick < 0.75 ? .deathCrumple : pick < 0.88 ? .deathKnees : .deathSlow
    }

    struct Input {
        var x: Float = 0, z: Float = 0, heading: Float = 0
        var vx: Float = 0, vz: Float = 0
        var look: Float = 0, stride: Float = -1, phase: Float = 0
        var fatigue: Float = 0, scale: Float = 1, slope: Float = 0
        var seed: UInt32 = 0
        var people = 3, action = 0
        var gear = Gear.swordShield
        var steady: Float = 0
        var foeStrike: Float = -1
        var blowFrom: Float = 0, force: Float = 0.4
        var load: Float = 0.4
        var work = 0
        var routed = false, limping = false, stairs = false, descending = false, cold = false
        var roof: Float = 9
        var atEase = false, fire = false
        var mate: UInt32 = 0, mateAt: Float = 0, mateFar: Float = -1, matePose = -1
        var strike = -1
        var taken: UInt32 = 0
    }

    struct Cue {
        var a: Float = 0, b: Float = 0, mix: Float = 0
        var act: Float = 0, actMix: Float = 0, split: Float = 0
        var over: Float = 0, overMix: Float = 0
        var course: Float = 0
        var look: Float = 0, nod: Float = 0
        var lean: Float = 0, roll: Float = 0, twist: Float = 0
        var breath: Float = 0, dip: Float = 0, elbow: Float = 0
        var settle: Float = 9
        var cut: UInt32 = 0
        var people: UInt32 = 3
        var who: Int { Int(people & 255) }
    }

    enum Course: UInt8 { case ahead, tired, limp, march, shield, back, left, right, up, down, stairs, ram, flee, sneak, stairsDown, stoop, duck, squat, crawl }

    struct Player {
        private(set) var cue = Cue()
        private(set) var stride: Float = 0
        private(set) var clip: Clip? = nil
        private(set) var gait = Course.ahead
        var lying: Bool { down }
        private(set) var waiting = -1
        private var gearV: Float = 0, turnAt: Float = 0, turnRate: Float = 0, easeLeft: Float = -1, facing: Float = 0, hear: Float = -1
        private static func armed(_ c: Clip) -> Bool { c.rawValue >= Clip.readyFront.rawValue && c.rawValue <= Clip.heftSide.rawValue }
        private var idle = Clip.idleA
        private var idlePhase: Float = 0, idleLeft: Float = 0
        private var own: Float = 0, ownRate: Float = 0
        private var action = -1, last: Float = 0, count: UInt32 = 0
        private var pvx: Float = 0, pvz: Float = 0, ax: Float = 0, az: Float = 0
        private var heading: Float = 0, turned: Float = 0, turning = 0, still: Float = 0
        private var breath: Float = 0, moving = false, begun = false, down = false, reload = false, braced = false
        private var pathTurn: Float = 0, scan: Float = 0, rising: Float = 0, shown: Float = 0, played: Float = 0, gear: Float = 0, led = Course.ahead, arming = Clip.idleA

        private var low = 0, thrown = false, seated = false, spent: Float = 0
        private static let rooms: [Float] = [1.85, 1.5, 1.2, 0.9]

        init() {}

        private static func clips(_ c: Course) -> [Clip] { table[Int(c.rawValue)] }
        private static let table: [[Clip]] = [
            [.walkSlow, .walk, .walkFast, .jog, .run, .sprint], [.walkTired, .walkFast, .jog, .run], [.limp, .walkTired, .jog, .run], [.walkSlow, .march, .walkFast, .jog, .run, .sprint],
            [.guardWalk, .guardRun], [.walkBack], [.stepLeft], [.stepRight], [.uphill, .walkFast, .jog, .run], [.downhill, .walkFast, .jog, .run], [.stairs], [.pushRam], [.walkFast, .jog, .flee], [.sneak], [.stairsDown], [.stoopWalk], [.duckWalk], [.squatWalk], [.crawl],
        ]
        private static func angle(_ c: Course) -> Float { c == .back ? .pi : c == .left ? .pi / 2 : c == .right ? -.pi / 2 : 0 }

        mutating func fall(_ fall: Clip, _ library: Library) {
            down = true
            clip = fall
            own = 0
            ownRate = 1 / library.entry(cue.who, fall).duration
            cue.cut &+= 1
            cue.settle = 13
        }

        mutating func step(_ i: Input, _ dt: Float, _ library: Library) {
            let p = i.people, s = i.seed, f = Motion.fit(people: p, scale: i.scale)
            cue.people = UInt32(p)
            func u(_ k: UInt32) -> Float { Motion.unitValue(s, k) }
            if !begun {
                begun = true
                stride = u(1); idlePhase = u(2); breath = u(3) * 2 * .pi; heading = i.heading
                let all = Motion.ready(i.gear); idle = all[Int(u(4) * (Float(all.count) - 0.01))]
                idleLeft = 5 + 20 * u(5)
                pvx = i.vx; pvz = i.vz
            }
            if dt <= 0 { return }
            func ease(_ x: inout Float, _ to: Float, _ rate: Float) { x += (to - x) * (1 - Foundation.exp(-rate * dt)) }
            let v = (i.vx * i.vx + i.vz * i.vz).squareRoot()
            ease(&ax, Motion.clamp((i.vx - pvx) / dt, -4, 4), 6); ease(&az, Motion.clamp((i.vz - pvz) / dt, -4, 4), 6)
            pvx = i.vx; pvz = i.vz
            let dh = Motion.wrap(i.heading - heading), rate = dh / dt
            heading = i.heading
            ease(&pathTurn, Motion.clamp(rate, -4, 4), 6)
            let was = moving
            if v > 0.12 { moving = true } else if v < 0.05 { moving = false }
            if down {
                own = min(1, own + ownRate * dt)
                cue.act = library.row(p, clip!, own); cue.actMix = 1; cue.split = 0
                for k in [\Cue.look, \Cue.nod, \Cue.lean, \Cue.roll, \Cue.twist, \Cue.dip, \Cue.elbow, \Cue.course] { ease(&cue[keyPath: k], 0, 5) }
                cue.breath = 0; cue.overMix = 0
                return
            }

            let steps = i.action == 17 && i.stairs, room = i.roof * 1.75 / (i.scale * 1.76), lowWas = low
            if i.action == 17 || i.action > 24 { low = 0 } else {
                while low < 4, room < Player.rooms[low] { low += 1 }
                while low > 0, room > Player.rooms[low - 1] + 0.08 { low -= 1 }
            }
            let rel = moving ? Motion.wrap(atan2(i.vx, i.vz) - i.heading) : 0
            var want = Course.ahead
            if low > 0 { want = [.stoop, .duck, .squat, .crawl][low - 1] } else if i.action == 16, i.work == 1 { want = .ram } else if moving {
                let slack: Float = gait == .back ? 1.95 : 2.25, side: Float = gait == .left || gait == .right ? 0.75 : 1.0
                if abs(rel) > slack { want = .back } else if abs(rel) > side { want = rel > 0 ? .left : .right }
                else if i.stairs { want = i.descending ? .stairsDown : .stairs }
                else if i.limping { want = .limp }
                else if i.action == 22 { want = .sneak }
                else if i.routed, v > 1.4 * f { want = .flee }
                else if i.action == 4 { want = .shield }
                else if i.slope > (gait == .up ? 0.13 : 0.18), v < 2 { want = .up } else if i.slope < (gait == .down ? -0.13 : -0.18), v < 2 { want = .down }
                else if i.fatigue > (gait == .tired ? 0.6 : 0.72) { want = .tired }
                else if i.steady > (gait == .march ? 0.6 : 0.75) { want = .march }
            } else { want = lowWas > 0 ? .ahead : gait }
            if want != gait { if low != lowWas { cue.cut &+= 1; cue.settle = 3.6 } else if moving || want == .ram || gait == .ram { cue.cut &+= 1; cue.settle = 7 }; gait = want }
            if moving, !was, gear <= 0 { stride = (u(count &+ 40) < 0.5 ? 0.60 : 0.10); if cue.overMix > 0 { cue.cut &+= 1; cue.settle = 7 } }

            let list = Player.clips(gait)
            let vn = v / f, first = library.entry(p, list[0])
            var aim: Float = 0
            if moving || gait == .ram {
                aim = min(1, vn / first.speed)
                var k = 1
                while k < list.count, vn > library.entry(p, list[k - 1]).speed {
                    let ea = library.entry(p, list[k - 1]), eb = library.entry(p, list[k])
                    aim = Float(k) + Motion.clamp((vn - ea.speed) / max(eb.speed - ea.speed, 1e-4), 0, 1)
                    k += 1
                }
            }
            if low > 0 { aim = 1 }
            if gait != led, was || low > 0 || lowWas > 0 { gear = aim } else {
                gearV = Motion.clamp((aim - gear) / dt, -7, 7)
                gear = min(Float(list.count), max(0, gear + gearV * dt))
            }
            led = gait
            let tier = max(0, min(Int(gear), list.count - 1)), u0 = min(1, gear - Float(tier)), t = u0 - 0.35 * sin(2 * .pi * u0) / (2 * .pi), standing = tier == 0
            let b = list[tier], a = list[max(0, tier - 1)], eb = library.entry(p, b), ea = library.entry(p, a)
            if moving {
                let pace = standing ? 1 / first.duration : 1 / Motion.mix(ea.duration, eb.duration, t)
                let step = standing ? first.stride * max(aim < 1 ? min(1, aim) : 1, 0.05) : Motion.mix(ea.stride, eb.stride, t)
                var gone = Motion.clamp(vn / step, pace * (low > 0 ? 0.12 : 0.6), pace * 1.35) * dt
                if i.stride >= 0 { var d = i.stride - stride; d -= d.rounded(); gone *= 1 + Motion.clamp(d * 0.4, -0.03, 0.03) }
                stride += low > 0 && abs(rel) > 1.8 ? -gone : gone
                stride -= stride.rounded(.down)
            } else if low > 0, low < 4 {
                var d = (stride < 0.28 || stride > 0.78 ? 0.03 : 0.53) - stride; d -= d.rounded()
                stride += Motion.clamp(d * 2.5, -0.5, 0.5) * dt
                stride -= stride.rounded(.down)
            }

            let mayRest = i.atEase && low == 0 && !moving && !i.routed && i.action == 0 && gear <= 0 && i.gear != .standard
            let first0 = action < 0
            if mayRest != (waiting >= 0) {
                if easeLeft < 0 { easeLeft = first0 ? 0 : mayRest ? 1 + 9 * u(count &+ 130) : i.atEase || moving || i.action != 0 ? 0 : 0.2 + 1.1 * u(count &+ 140) }
                easeLeft -= dt
            } else { easeLeft = -1 }
            idleLeft -= dt
            var next0 = idle, soft: Float = 4, chosen = waiting
            let set = Motion.ready(i.gear), nextReady = set[Int(u(count &+ 60) * (Float(set.count) - 0.01))]
            let near = mayRest && i.matePose >= 0 && i.mateFar >= 0 && i.mateFar <= 1.5 && abs(i.mateAt) < 2.2, told = near && (i.matePose == 3 || i.matePose == 13)
            let mine = waiting == 3 || waiting == 13, low0 = waiting == 7 || waiting == 8
            var answer = false
            if mayRest, waiting >= 0 {
                if mine, !near { idleLeft = -1 }
                if waiting == Motion.listening { idleLeft = told ? max(idleLeft, 1) : min(idleLeft, 1.2 + 2.5 * u(count &+ 170)) }
                if told, waiting != Motion.listening, !low0, !(mine && s > i.mate) {
                    if hear < 0 { hear = 0.4 + 1.2 * u(count &+ 160) }
                    hear -= dt
                    if hear <= 0 { hear = -1; if i.taken & (1 << UInt32(Motion.listening)) == 0 { answer = true } else if mine { idleLeft = -1 } }
                } else { hear = -1 }
            } else { hear = -1 }
            if waiting >= 0, !mayRest, easeLeft < 0 {
                chosen = -1; next0 = nextReady; soft = waiting == 7 || waiting == 8 ? 4 : 4.8
            } else if answer {
                count &+= 1
                chosen = Motion.listening; next0 = Motion.waitClip(i.gear, chosen, far: i.mateAt < 0); soft = 2.8
            } else if mayRest, waiting < 0 ? easeLeft < 0 : idleLeft < 0 {
                count &+= 1
                let all = Motion.waits(i.gear)
                var best: Float = -1
                for (n, k) in all.enumerated() where k != waiting {
                    if k == 3 || k == 13, !near || told || i.matePose == 7 || i.matePose == 8 || i.taken & (1 << UInt32(Motion.listening)) != 0 { continue }
                    if k == 13, i.mateAt < 0.9 || i.mateAt > 1.9 || i.mateFar < 0.62 * f || i.mateFar > 0.98 * f { continue }
                    var weight: Float = i.taken & (1 << UInt32(k)) != 0 ? 0.001 : 1
                    if k == 3 { weight *= waiting == Motion.listening ? 8 : 2.5 }
                    if k == 13 { weight *= 1.8 }
                    if k == 4, i.fire { weight *= 2.5 }
                    if i.cold, k == 9 || k == 12 { weight *= 2 }
                    if i.fatigue > 0.5, k == 7 || k == 8 || k == 15 || k == 14 { weight *= 2 }
                    let score = Foundation.pow(max(u(count &* 31 &+ 200 &+ UInt32(n)), 1e-5), 1 / weight)
                    let rank = weight < 0.01 ? score * 1e-3 : 1 + score
                    if rank > best { best = rank; chosen = k }
                }
                next0 = Motion.waitClip(i.gear, chosen, far: i.mateAt < 0)
                soft = chosen == 7 || chosen == 8 || waiting == 7 || waiting == 8 ? 2.2 : 2.8
            } else if waiting < 0 {
                let resting: Clip = i.fatigue > 0.62 ? .idleTired : i.cold && u(6) < 0.6 ? .idleCold : idle == .idleTired || idle == .idleCold || !set.contains(idle) ? nextReady : idle
                if resting != idle || idleLeft < 0 {
                    count &+= 1
                    next0 = resting != idle ? resting : resting != .idleTired && resting != .idleCold ? set[Int(u(count &+ 60) * (Float(set.count) - 0.01))] : idle
                    idleLeft = 9 + 22 * u(count &+ 70)
                }
            }
            if next0 != idle || chosen != waiting {
                if waiting == 7 || waiting == 8 { rising = 1.1 }
                if chosen == 3 || chosen == 13 { idleLeft = 9 + 11 * u(count &+ 70) } else if chosen >= 0 { idleLeft = (waiting < 0 ? 6 : 20) + 32 * u(count &+ 70) } else if waiting >= 0 { idleLeft = 9 + 22 * u(count &+ 70) }
                idle = next0; waiting = chosen; easeLeft = -1; idlePhase = u(count &+ 90)
                if standing { cue.cut &+= 1; cue.settle = soft }
            }
            let pace = 0.92 + 0.16 * u(7)
            idlePhase += dt * pace / library.entry(p, idle).duration
            idlePhase -= idlePhase.rounded(.down)
            cue.a = standing ? library.row(p, idle, idlePhase) : library.row(p, a, stride)
            cue.b = library.row(p, b, stride)
            cue.mix = t

            still = v < 0.12 ? still + dt : 0
            if low > 0 { turning = 0 } else if turning == 0 {
                if still > 0.1, abs(pathTurn) > 0.45 { turning = pathTurn > 0 ? 1 : -1; turned = 0 }
            } else {
                turned += dh * Float(turning)
                let whole = abs(library.travel(p, turning > 0 ? .turnLeft : .turnRight, 1).turn)
                if turned > whole { turned -= whole; cue.cut &+= 1; cue.settle = 9 }
                if v > 0.2 || abs(pathTurn) < 0.12 || turned < -0.2 { turning = 0 }
            }

            let fresh = i.action != action || i.phase < last - 0.02 && i.action != 17 && i.action != 19
            let before = clip
            var next: Clip? = nil, phase: Float = 0, looping = false, settle: Float = 9
            if fresh { count &+= 1; if action == 15, i.gear == .bow { reload = true; own = 0 } }
            let pick = u(count &+ 20)
            func held() -> Clip? { fresh ? nil : before }
            let settled = v < 0.7 || before == .sit || before == .help || before == .cower
            if ![20, 25, 27].contains(i.action) { thrown = false; seated = false }
            switch low > 1 || steps ? 0 : settled || ![1, 11, 12, 21, 23].contains(i.action) ? i.action : 0 {
            case 1: next = .sit; looping = true; settle = 4
            case 5: next = Motion.guarding(i.gear); looping = true
            case 6: next = held() ?? (i.strike >= Clip.swordCut.rawValue && i.strike <= Clip.shove.rawValue ? Clip(rawValue: i.strike) : nil) ?? Motion.strike(i.gear, pick); phase = i.phase
                if next == .shove { phase = i.phase < 0.45 ? i.phase * 0.4 / 0.45 : 0.4 + (i.phase - 0.45) / 0.55 * 0.6 }
            case 7: next = held() ?? (braced ? before : nil) ?? Motion.block(i.gear, pick); phase = 0.45 + 0.55 * i.phase; settle = 13
            case 8: next = held() ?? Motion.hit(from: i.blowFrom, force: i.force, pick: pick); phase = 0.04 + 0.96 * i.phase; settle = 13
            case 9: next = .shove; phase = i.phase
            case 10: next = .breathe; looping = true; settle = 5
            case 11: next = .help; looping = true; settle = 4
            case 12, 21, 23: next = .cower; looping = true; settle = 6
            case 13: next = .stumble; phase = i.phase; settle = 11
            case 14: if i.phase < 0.999 { next = .bowDraw; phase = i.phase } else { next = .bowAim; looping = true }
            case 15: next = .bowLoose; phase = i.phase; settle = 14
            case 16: if i.work != 1 { next = i.work == 2 ? .hammerWork : i.work == 3 ? .pick : i.work == 4 ? .tamp : i.work == 5 ? .weave : .dig; looping = true; settle = 5 }
            case 17: next = .climb; phase = i.stride - i.stride.rounded(.down); settle = 6
            case 18: next = .shout; phase = i.phase
            case 19: next = .drum; phase = i.phase; settle = 6
            case 20: next = seated ? .riseSeat : .rise; phase = i.phase; settle = seated ? 5 : 6
            case 25:
                next = thrown ? .crash : .slide; settle = thrown ? 14 : 6; seated = true
                if fresh { spent = 0 }
                let first: Float = thrown ? 0.20 : 0.24, rest: Float = thrown ? 0.70 : 0.80, natural = dt / library.entry(p, next!).duration
                let goal = i.phase < 0.9 ? first + (rest - first) * i.phase / 0.9 : 1
                spent = spent < first ? spent + natural : max(spent, min(goal, spent + natural * 1.6))
                phase = min(1, spent)
            case 26: next = .mount; phase = i.descending ? 1 - i.phase : i.phase; settle = i.descending ? 5 : 8
            case 27: next = .drop; looping = true; settle = 6; thrown = true
            default:
                if reload, i.gear == .bow { next = .bowReload; phase = own; own += dt / library.entry(p, .bowReload).duration; if own >= 1 { reload = false; next = nil } }
                else if i.gear == .standard, !moving { next = .standard; looping = true; settle = 4 }
            }
            if i.action != 0, i.action != 2 { reload = false }
            var brace = false
            if i.foeStrike >= 0.10, i.foeStrike < 0.47, i.action == 5 {
                brace = true
                next = braced ? before : Motion.block(i.gear, pick)
                phase = 0.42 * Motion.smooth(i.foeStrike, 0.06, 0.45)
                looping = false
                settle = 8
            }
            if braced, !brace, i.action == 5, let c = before, i.foeStrike >= 0.47 || own > 0 {
                own = max(own, 0.42) + dt / library.entry(p, c).duration
                if own < 1 { next = c; phase = own; looping = false } else { own = 0 }
                brace = own > 0
            } else if !reload { own = brace ? 0 : own }
            braced = brace
            if next == nil, turning != 0 { next = turning > 0 ? .turnLeft : .turnRight; 
                let goal = library.phase(p, next!, turned: max(0, turned)), length = library.entry(p, next!).duration
                if next != before || goal < turnAt - 0.3 { turnAt = goal; turnRate = 0 } else {
                    let want = Motion.clamp((goal - turnAt) * 9, 0, 1.25 / length)
                    turnRate += Motion.clamp(want - turnRate, -5 / length * dt, 5 / length * dt)
                    turnAt = min(1, turnAt + turnRate * dt)
                }
                phase = turnAt
            }
            if looping {
                if next != before { ownRate = u(count &+ 110) } else { ownRate += dt * pace / library.entry(p, next!).duration; ownRate -= ownRate.rounded(.down) }
                phase = ownRate
            }
            if let c = next, i.action == 8 || i.action == 13 {
                played = fresh || c != before ? 0 : played + dt * 1.15 / library.entry(p, c).duration
                phase = min(phase, 0.04 + played)
            }
            var leapt = false
            if let c = next, c == before, !looping, library.entry(p, c).flags & Motion.loops == 0 { leapt = abs(phase - shown) > 0.05 + 3 * dt }
            shown = phase
            let began = next != before || leapt || fresh && next != nil && !looping && i.action != 7
            if began {
                cue.cut &+= 1; cue.settle = settle
                if before == .sit || before == .help || before == .cower { rising = 1.1 }
            }
            if rising > 0 { rising -= dt; cue.settle = min(cue.settle, 3.6) }
            clip = next
            cue.people = UInt32(p) | (next == .climb || next == .mount || next == .drop || next == nil && [.up, .down, .stairs, .stairsDown].contains(gait) && gear > 0 ? 256 : 0)
            if waiting >= 0, next == nil, standing, !moving, waiting == 2 || waiting == 5 || waiting == 6 || u(UInt32(waiting) &+ 170) < 0.78 { cue.people |= 512 }
            action = i.action; last = i.phase
            if let c = next { cue.act = library.row(p, c, phase); cue.actMix = 1 } else { cue.actMix = 0 }
            let whole = next == .turnLeft || next == .turnRight || next == .climb || i.action > 24 && next != nil || i.action == 1 || i.action == 11 || i.action == 20 || next == .cower
            let legs = whole ? 0 : Motion.smooth(v, 0.10, 0.45)
            if began { cue.split = legs } else { ease(&cue.split, legs, 8) }

            let arms = i.action == 4 ? .armsShield : Motion.carrying(i.gear)
            if let o = arms, moving || !standing || next != nil || (waiting < 0 ? !Player.armed(idle) || i.gear == .bow || i.action == 4 : waiting > 15 && waiting < 20 || waiting == 20 && i.gear == .bow), next == nil || next == .turnLeft || next == .turnRight, gait != .ram, gait != .flee, low == 0 {
                cue.over = library.row(p, o, stride)
                if cue.overMix == 0 || o != arming { cue.cut &+= 1; cue.settle = min(cue.settle, 7) }
                arming = o
                cue.overMix = 1
            } else {
                if cue.overMix == 1, next == nil { cue.cut &+= 1; cue.settle = min(cue.settle, waiting >= 0 ? 2.8 : 4.8) }
                cue.overMix = 0
            }

            let loose: Float = waiting >= 0 && next == nil ? 1 : 0
            let chat = loose > 0 && near && (told || waiting == 3 || waiting == 13 || waiting == Motion.listening)
            let toward = waiting == 13 ? Motion.clamp(i.mateAt - 1.05, 0.35, 0.70) : (i.mateAt < 0 ? -1 : 1) * min(abs(i.mateAt), 0.38 + 0.28 * u(14))
            ease(&facing, chat ? toward : loose * 1.1 * (u(13) - 0.5) + loose * 0.5 * (u(count &+ 150) - 0.5), loose > 0 ? chat ? 1.3 : 0.9 : 3)
            ease(&cue.course, loose > 0 ? facing : moving && next.map { $0 != .climb && $0 != .mount && $0 != .drop && $0 != .slide && $0 != .crash } ?? true ? Motion.clamp(Motion.wrap(rel - (low > 0 && abs(rel) > 1.8 ? .pi : Player.angle(gait))), -0.9, 0.9) * Motion.smooth(v, 0.1, 0.5) : 0, 7)
            let sh = sin(i.heading), ch = cos(i.heading), forward = ax * sh + az * ch, across = ax * ch - az * sh
            let tired = i.fatigue, puff = 0.35 + 0.9 * tired
            breath += dt * 2 * .pi * (0.25 + 0.35 * tired + 0.08 * min(v, 3)) * pace
            if breath > 2 * .pi { breath -= 2 * .pi }
            let free: Float = next == nil ? 1 : 0.35
            scan += dt * pace
            cue.breath = sin(breath) * 0.018 * puff
            ease(&cue.look, chat ? Motion.clamp(i.mateAt - facing, -1.2, 1.2) : (loose > 0 ? 0.35 : 1) * Motion.clamp(i.look + (i.action == 24 ? 0.7 * sin(scan * 0.55) + 0.3 * sin(scan * 1.43) : 0), -1.2, 1.2) * (next == nil || next == Motion.guarding(i.gear) ? 1 : 0.3), loose > 0 ? 2.5 : 5)
            ease(&cue.nod, (0.10 * tired + 0.05 * (u(8) - 0.5)) * free, 3)
            ease(&cue.lean, Motion.clamp(forward * 0.085, -0.16, 0.22) + (0.05 * tired + 0.03 * i.load + 0.06 * (u(9) - 0.5)) * free, 5)
            ease(&cue.roll, Motion.clamp(-across * 0.03 - pathTurn * v * 0.035, -0.18, 0.18) + 0.03 * (u(10) - 0.5) * free * (1 + 2 * loose), 5)
            ease(&cue.twist, 0.10 * (u(11) - 0.5) * free * (1 + loose) + facing, 3)
            ease(&cue.elbow, (chat ? 0.02 : 0.10 + 0.16 * loose) * u(12) + 0.06 * i.load, 3)
            let hurt: Float = i.limping && gait != .limp ? 0.028 * max(0, cos(2 * .pi * (stride - 0.72))) * min(1, gear) : 0
            cue.dip = loose > 0 ? cue.dip * Foundation.exp(-3 * dt) : (0.008 * i.load + 0.012 * tired) * free + hurt
        }
    }

    static func compose(_ library: Library, _ c: Cue, _ scratch: inout Pose, into p: inout Pose) {
        let who = c.who
        library.sample(who, c.a, into: &p)
        if c.mix > 0 {
            library.sample(who, c.b, into: &scratch)
            merge(&p, scratch, c.mix, 0)
        }
        if c.course != 0 {
            let r = about(1, c.course), soft = about(1, c.course * 0.55), softer = about(1, c.course * 0.22)
            for j in [0, 14, 15, 16, 17, 18, 19, 20, 21] { p.q[j] = mul(r, p.q[j]) }
            p.q[1] = mul(soft, p.q[1]); p.q[2] = mul(softer, p.q[2])
            let h = turn(r, V3(p.hips.x, 0, p.hips.z))
            p.hips.x = h.x; p.hips.z = h.z
        }
        if c.overMix > 0 {
            library.sample(who, c.over, into: &scratch)
            let d = mul(p.q[3], inverse(scratch.q[3]))
            for j in [6, 7, 8, 9, 10, 11, 12, 13, 22, 23] { p.q[j] = mix(p.q[j], mul(d, scratch.q[j]), c.overMix) }
            p.hand.x = mix(p.hand.x, scratch.hand.x, c.overMix); p.hand.y = mix(p.hand.y, scratch.hand.y, c.overMix)
        }
        if c.actMix > 0 {
            library.sample(who, c.act, into: &scratch)
            merge(&p, scratch, c.actMix, c.split)
        }
        let bow = c.lean + c.breath
        let all = mul(about(1, c.twist), mul(about(2, -c.roll), about(0, bow)))
        let low = exp(log(all) * 0.33), middle = exp(log(all) * 0.66)
        p.q[1] = mul(low, p.q[1]); p.q[2] = mul(middle, p.q[2])
        for j in 3 ... 13 { p.q[j] = mul(all, p.q[j]) }
        p.q[22] = mul(all, p.q[22]); p.q[23] = mul(all, p.q[23])
        let gaze = mul(about(1, c.look), about(0, c.nod - bow * 0.8))
        p.q[4] = mul(exp(log(gaze) * 0.45), p.q[4]); p.q[5] = mul(gaze, p.q[5])
        let puff = c.breath * 1.4
        for (side, list) in [(Float(1), [7, 8, 9, 23]), (Float(-1), [11, 12, 13, 22])] {
            let r = about(2, side * (c.elbow * (1 - p.shaft) * (1 - 0.7 * c.actMix) + puff))
            for j in list { p.q[j] = mul(r, p.q[j]) }
        }
    }

    private static let share: [Float] = [1, 0.7, 0.35, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0]
    private static func merge(_ p: inout Pose, _ o: Pose, _ t: Float, _ split: Float) {
        for j in 0 ..< joints { p.q[j] = mix(p.q[j], o.q[j], t * (1 - split * share[j])) }
        let k = t * (1 - split)
        p.hips += (o.hips - p.hips) * k
        p.contact += (o.contact - p.contact) * k
        p.effort = mix(p.effort, o.effort, t)
        p.shaft = mix(p.shaft, o.shaft, t)
        p.hand = p.hand + (o.hand - p.hand) * t
    }

    struct Body {
        private(set) var pose = Pose()
        private var target = Pose(), scratch = Pose()
        private var before = ContiguousArray<Q>(repeating: Q(0, 0, 0, 1), count: joints)
        private var spin = ContiguousArray<V3>(repeating: .zero, count: joints)
        private var off = ContiguousArray<V3>(repeating: .zero, count: joints)
        private var offV = ContiguousArray<V3>(repeating: .zero, count: joints)
        private var hipsBefore = V3.zero, hipsV = V3.zero, hipsOff = V3.zero, hipsOffV = V3.zero
        private var cut: UInt32 = 0, state = 0
        private var slip = [V3.zero, V3.zero], slipV = [V3.zero, V3.zero], roll: [Float] = [0, 0], held = [false, false]
        private var sink: Float = 0, sinkV: Float = 0, sinkW: Float = 0, rate = ContiguousArray<Float>(repeating: 9, count: joints), hipsRate: Float = 9, needs: [Float] = [0, 0]
        private var lift: [Float] = [1, 1], rise: [Float] = [0, 0]

        init() {}
        var slides: [V3] { slip }

        mutating func step(_ library: Library, _ cue: Cue, x: Float, z: Float, heading: Float, scale: Float, dt: Float, ground: SIMD2<Float> = .zero) {
            if dt <= 0, state != 0 { return }
            let who = cue.who, w = cue.settle
            Motion.compose(library, cue, &scratch, into: &target)
            var hips = target.hips
            hips.y -= cue.dip * Motion.builds[who].leg
            if state == 0 {
                state = 1; cut = cue.cut
                for j in 0 ..< joints { before[j] = target.q[j] }
                hipsBefore = hips
                pose = target; pose.hips = hips
            } else {
                if state == 2 || cue.cut != cut {
                    let starting = cue.cut != cut
                    cut = cue.cut
                    for j in 0 ..< joints {
                        let ahead = mul(exp(spin[j] * dt), pose.q[j])
                        var o = log(mul(ahead, inverse(target.q[j])))
                        let l = length(o)
                        if j > 6, j < 14 || j > 21, l > 2.5 { let other = o * (1 - 2 * .pi / l), up = off[parents[j]]; if length(other - up) < length(o - up) { o = other } }
                        off[j] = o
                        var o0 = log(mul(pose.q[j], inverse(starting ? target.q[j] : before[j])))
                        let l0 = length(o0)
                        if l0 > 1.8 { let other = o0 * (1 - 2 * .pi / l0); if length(other - o) < length(o0 - o) { o0 = other } }
                        offV[j] = (o - o0) / dt
                        rate[j] = min(max(w * clamp(1.2 / max(l, 0.01), 0.55, 1), length(offV[j]) * 1.7), max(w, 19), (300 / max(l, 0.01)).squareRoot(), max(0.5 * w, 190 / max(length(offV[j]), 1)))
                    }
                    let ahead = pose.hips + hipsV * dt, v = starting ? .zero : (hips - hipsBefore) / dt
                    hipsOff = ahead - hips; hipsOffV = hipsV - v
                    hipsRate = min(max(w, length(hipsOffV) * 6), max(w, 16), max(0.5 * w, (22 / max(length(hipsOff), 0.01)).squareRoot()))
                    state = starting ? 2 : 1
                } else {
                    for j in 0 ..< joints {
                        let w = rate[j], fade = Foundation.exp(-w * dt), k = offV[j] + off[j] * w
                        off[j] = (off[j] + k * dt) * fade; offV[j] = (offV[j] - k * (w * dt)) * fade
                    }
                    let w = hipsRate, fade = Foundation.exp(-w * dt), k = hipsOffV + hipsOff * w
                    hipsOff = (hipsOff + k * dt) * fade; hipsOffV = (hipsOffV - k * (w * dt)) * fade
                }
                for j in 0 ..< joints {
                    before[j] = target.q[j]
                    let q = unit(mul(exp(off[j]), target.q[j]))
                    spin[j] = log(mul(q, inverse(pose.q[j]))) / dt
                    pose.q[j] = q
                }
                hipsBefore = hips
                let h = hips + hipsOff
                hipsV = (h - pose.hips) / dt
                pose.hips = h
                let near = 1 - Foundation.exp(-w * 1.5 * dt)
                pose.contact += (target.contact - pose.contact) * (cue.settle > 0 && length(hipsOff) + length(off[16]) + length(off[20]) > 0.02 ? near : 1)
                pose.hand = pose.hand + (target.hand - pose.hand) * near
                pose.effort = target.effort; pose.shaft = target.shaft
            }
            floor += ((cue.people & 256 != 0 ? -0.8 : 0) - floor) * (dt > 0 ? 1 - Foundation.exp(-10 * dt) : 1)
            stiff += ((cue.people & 512 != 0 ? 1 : 0) - stiff) * (dt > 0 ? 1 - Foundation.exp(-(cue.people & 512 != 0 ? 3 : 10) * dt) : 1)
            plant(who, x, z, heading, scale, dt, ground)
        }

        private(set) var solved = Pose()
        private var floor: Float = 0, stiff: Float = 0

        private mutating func plant(_ who: Int, _ x: Float, _ z: Float, _ heading: Float, _ scale: Float, _ dt: Float, _ ground: SIMD2<Float>) {
            solved = pose
            for t in [14, 18] {
                let q = mul(inverse(pose.q[t]), pose.q[t + 1]), a = 2 * atan2(q.w < 0 ? -q.x : q.x, abs(q.w))
                if a > 2.4 { solved.q[t + 1] = mul(pose.q[t + 1], about(0, 2.4 + 0.2 * (1 - Foundation.exp((2.4 - a) / 0.2)) - a)) }
                if a < 0.3 { solved.q[t + 1] = mul(pose.q[t + 1], about(0, 0.05 * Foundation.log(1 + Foundation.exp(a / 0.05)) - a)) }
            }
            let fit = Motion.fit(people: who, scale: scale), leg = Motion.builds[who].leg, off = Motion.offsets[who]
            let face = about(1, heading), back = inverse(face), at = V3(x, 0, z)
            var goals = [V3.zero, V3.zero]
            for (s, top) in [14, 18].enumerated() {
                let hip = pose.hips + turn(pose.q[0], off[top]), knee = hip + turn(pose.q[top], off[top + 1]), ankle = knee + turn(solved.q[top + 1], off[top + 2]), q = pose.q[top + 2]
                let heel = ankle + turn(q, V3(0, -0.085, -0.05) * leg), ball = ankle + turn(q, V3(0, -0.085, 0.135) * leg)
                let under = floor - 0.012 - min(heel.y, ball.y), deep = under > 0.1 ? under : 0.005 * Foundation.log(1 + Foundation.exp(under / 0.005))
                let k = 1 - smooth(heel.y - ball.y, -0.006, 0.006)
                let hw = at + turn(face, heel) * fit, bw = at + turn(face, ball) * fit
                let c = pose.contact[s]
                if lift[s] < 1 { lift[s] = min(1, lift[s] + dt / 0.34) }
                let touch = lift[s] < 0.96 ? false : held[s] ? c > 0.85 : c > 0.93
                let now = [hw, bw]
                if touch, held[s], dt > 0 {
                    let m = (k + roll[s]) / 2
                    var d = (hw - markHeel[s]) * m + (bw - markBall[s]) * (1 - m)
                    d.y = 0
                    if length(d) < 0.25 { slip[s] -= d; slipV[s] = -d / dt } else { slip[s] = .zero; slipV[s] = .zero }
                    let most: Float = (lift[1 - s] < 1 || !held[1 - s] ? 0.19 : 0.10) * leg * fit, far = length(slip[s])
                    if far > most || far > 0.03 && needs[s] > 0.035 * leg && needs[s] >= needs[1 - s] { held[s] = false; lift[s] = 0;  rise[s] = min(0.075, 0.02 + far * 0.28) }
                } else {
                    if held[s], !touch { let q = length(slipV[s]); if q > 1.6 { slipV[s] *= 1.6 / q } }
                    held[s] = touch
                    if !touch, dt > 0 {
                        let w: Float = 11, f = Foundation.exp(-w * dt), g = slipV[s] + slip[s] * w
                        slip[s] = (slip[s] + g * dt) * f; slipV[s] = (slipV[s] - g * (w * dt)) * f
                    }
                }
                markHeel[s] = now[0]; markBall[s] = now[1]; roll[s] = k
                let up = lift[s] < 1 ? rise[s] * pow(sin(.pi * lift[s]), 2) : 0
                if !held[s] { solved.contact[s] = min(solved.contact[s], 0.9) }
                goals[s] = ankle + turn(back, slip[s] / fit) + V3(0, ground[s] / fit + up + deep, 0)
            }
            var need: Float = 0
            let reach = (length(off[15]) + length(off[16])) * mix(0.992, 0.9985, stiff), give = mix(0.012, 0.002, stiff)
            for (s, top) in [14, 18].enumerated() {
                let hip = pose.hips + turn(pose.q[0], off[top]), g = goals[s]
                let flat = (hip.x - g.x) * (hip.x - g.x) + (hip.z - g.z) * (hip.z - g.z)
                needs[s] = hip.y - g.y - max(0, reach * reach - flat).squareRoot()
                let x = needs[s] / give
                need = max(need, x > 20 ? needs[s] : give * Foundation.log(1 + Foundation.exp(x)))
            }
            let slack = -max(needs[0], needs[1])
            if slack > 0, stiff > 0 { need -= slack * stiff * (1 - smooth(slack, 0.02 * leg, 0.035 * leg)) }
            need = min(need, 0.15)
            let was = sink, f = Foundation.exp(-9 * dt), k = sinkV + (sink - need) * 9
            sink = max(need, need + (sink - need + k * dt) * f)
            if dt > 0 {
                let v = Motion.clamp((sink - was) / dt, sinkW - 45 * dt, sinkW + 45 * dt)
                sink = max(-0.03, was + v * dt)
                sinkW = (sink - was) / dt
                sinkV = Motion.clamp(sinkW, -1, 0)
            }
            solved.hips.y -= sink
            for (s, top) in [14, 18].enumerated() { reachFor(goals[s], top, off) }
        }

        private var markHeel = [V3.zero, V3.zero], markBall = [V3.zero, V3.zero]

        private func soft(_ d: Float, _ most: Float, _ s: Float) -> Float { d < most - s ? d : most - s * Foundation.exp((most - s - d) / s) }

        private mutating func reachFor(_ goal: V3, _ top: Int, _ off: [V3]) {
            let hip = solved.hips + turn(solved.q[0], off[top]), knee = hip + turn(solved.q[top], off[top + 1]), foot = knee + turn(solved.q[top + 1], off[top + 2])
            let l1 = length(off[top + 1]), l2 = length(off[top + 2]), far = max(abs(l1 - l2) + 0.02, soft(length(goal - hip), (l1 + l2) * 0.9995, (l1 + l2) * mix(0.03, 0.003, stiff)))
            let d = unit(goal - hip), old = unit(foot - hip)
            var out = turn(between(old, d), knee - (hip + foot) / 2)
            let front = turn(solved.q[top], V3(0, 0, 1)), ahead = dot(out, front)
            if ahead < 0 { out -= front * ahead }
            out += front * 0.03
            out = unit(out - d * dot(out, d))
            let c = clamp((l1 * l1 + far * far - l2 * l2) / (2 * l1 * far), -1, 1)
            let bent = hip + d * (l1 * c) + out * (l1 * (1 - c * c).squareRoot()), tip = hip + d * far
            solved.q[top] = unit(mul(between(knee - hip, bent - hip), solved.q[top]))
            solved.q[top + 1] = unit(mul(between(foot - knee, tip - bent), solved.q[top + 1]))
        }
    }
}
