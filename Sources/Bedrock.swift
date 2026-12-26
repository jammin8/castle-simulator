import Foundation
import simd

struct BedrockSample {
    var height: Float
    var weight: Float
    var cut: Float
    var scree: Float
    var drain: Float
}

enum Bedrock {
    static let reach: Float = 108
    static let back: Float = -138
    static let front: Float = 18
    static let bedding = simd_normalize(SIMD3<Float>(0.133, 0.987, -0.084))

    static func step(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    static func noise(_ x: Float, _ z: Float) -> Float {
        let fx = floor(x), fz = floor(z)
        let i = Int32(fx), j = Int32(fz)
        func hash(_ a: Int32, _ b: Int32) -> Float {
            var v = UInt32(bitPattern: a &* 73856093 ^ b &* 19349663)
            v = (v ^ (v >> 15)) &* 0x2c1b3c6d
            v = (v ^ (v >> 12)) &* 0x297a2d39
            return Float((v ^ (v >> 15)) >> 8) / 16777216
        }
        let u = x - fx, v = z - fz
        let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
        let a = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * s
        let b = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * s
        return a + (b - a) * t
    }

    static func weight(_ x: Float, _ z: Float) -> Float {
        let ax = abs(x)
        if ax < 46.2 && z > -44.2 { return 0 }
        return (1 - step(84, reach, ax)) * (1 - step(4, front, z)) * (1 - step(112, -back, -z))
    }

    static func sample(_ x: Float, _ z: Float) -> BedrockSample? {
        let w = weight(x, z)
        if w <= 0 { return nil }
        let wander = (noise(x * 0.09 + 3, z * 0.09) - 0.5) * 7 + (noise(x * 0.31, z * 0.31 + 9) - 0.5) * 2.2
        let bed = x * 0.135 - z * 0.085
        var height: Float = 0, cut: Float = 0, scree: Float = 0
        func rise(_ d: Float, _ at: Float, _ wide: Float, _ amount: Float, _ carved: Float) -> Float {
            let t = (d - at) / wide
            if t > -2.2 && t < 1.6 {
                let face = step(-0.15, 0.1, t) * (1 - step(1, 1.5, t))
                cut = max(cut, face * carved)
                scree = max(scree, step(-2.2, -0.1, t) * (1 - step(-0.1, 0.3, t)) * (1 - carved * 0.8))
            }
            let s = max(0, min(1, t))
            let split = s < 0.45 ? step(0, 0.36, s) * 0.52 : 0.52 + 0.48 * step(0.52, 1, s)
            return amount * split
        }
        let behind = -44.4 - z
        if behind > 0 {
            let loose = wander * step(0, 7, behind)
            height = rise(behind, 0.2, 4.2, 13, 0.85)
            height += rise(behind + loose, 17.5, 5.5, 9, 0.6)
            height += rise(behind + loose, 37, 7, 6, 0.3)
            height += rise(min(x - 39, behind - 19) + loose * 0.5, 0, 6.5, 21, 0.45)
            height += rise(min(-43 - x, behind - 13) + loose * 0.5, 0, 6, 13, 0.4)
            height += step(0, 9, behind) * min(behind, 70) * 0.03
            height -= step(66, 94, behind) * 8
        }
        let ax = abs(x)
        if ax > 46.4 {
            let out = ax - 46.4
            let loose = wander * step(0, 7, out)
            let left = x < 0
            let deep = step(14, 30, -z + wander)
            var flank = rise(out, 0.3, 3.8, (left ? 9 : 12) + 4 * deep, 0.7)
            flank += rise(out + loose, left ? 19 : 14, 6, left ? 9 : 12, 0.2)
            flank += rise(out + loose, left ? 36 : 33, 9, left ? 12 : 9, 0)
            flank *= 1 - 0.72 * step(left ? 1 : 3, 15, z + wander * 0.5)
            let k: Float = 3
            let h = max(k - abs(height - flank), 0) / k
            height = max(height, flank) + h * h * k * 0.25 * min(1, min(height, flank) * 0.3)
        }
        let edge = max(ax - 46.4, behind)
        let open = step(0.4, 6, edge)
        let gullies: [(Float, Float)] = [(-29, 0.10), (41.5, -0.13)]
        var drain: Float = 0
        for (at, lean) in gullies {
            let line = at + lean * behind + (noise(z * 0.12, at) - 0.5) * 6
            let near = 1 - min(1, abs(x - line) / 4.5)
            drain = max(drain, near * step(-1, 5, behind))
        }
        height -= drain * drain * 3.4 * open
        let phase = (height + bed) / 1.9
        let part = phase - floor(phase)
        let ledge = step(0.62, 1, part) - part
        height += ledge * 1.1 * open
        height += (noise(x * 0.19 + 50, z * 0.19) - 0.5) * 1.7 * open + (noise(x * 0.6, z * 0.6 + 70) - 0.5) * 0.5 * open
        return BedrockSample(height: max(0, height), weight: w, cut: min(1, cut) * open, scree: min(1, scree) * (1 - drain), drain: drain)
    }
}

func bedrockHeight(x: Double, z: Double) -> Double? {
    Bedrock.sample(Float(x), Float(z)).map { Double($0.height) }
}

func bedrockWeight(x: Double, z: Double) -> Double {
    Double(Bedrock.weight(Float(x), Float(z)))
}

private let fortressMasses: [(x: Float, z: Float, wide: Float, deep: Float, top: Float)] = [
    (0, 0, 48, 3, 9), (-46, 0, 5, 5, 15.5), (46, 0, 5, 5, 15.5), (-6.65, 0, 3.6, 3.6, 17), (6.65, 0, 3.6, 3.6, 17),
    (0, -39.5, 17.5, 7.6, 12), (0, -33.4, 8.4, 3.4, 16.5), (-18.6, -37, 5, 5, 20.5), (19.6, -38.4, 5.4, 6, 20.5),
    (-34, -41.4, 14, 3, 14.5), (35, -41.2, 13, 3, 16.5), (-47, -22, 2.5, 20, 14.5), (47.4, -22, 2.5, 20, 16.5),
    (-56.2, -5, 8, 8, 24), (56.5, -3.5, 8.8, 8.8, 26), (-67, -30.5, 5, 5, 43.5), (66.8, -36.5, 8.4, 8.4, 45), (-62, -30, 7, 22, 35), (63, -30, 6, 30, 37),
    (0, -49, 50, 3.6, 24), (-31, -49, 5.6, 5.6, 28), (49.6, -48.6, 6.4, 6.4, 34), (-8, -57, 9.5, 5.4, 25), (28, -58, 8, 5, 26),
    (0, -69, 48, 4, 32), (-24, -76, 11, 6, 36), (-58, -66, 12, 12, 55), (46, -66, 10, 6, 46), (58, -80, 15, 12, 82), (43, -76, 8, 9, 63), (73, -75, 8, 8, 61)
]

func fortressClearance(x: Double, z: Double, margin: Double = 2.5) -> Double {
    let px = Float(x), pz = Float(z), m = Float(margin)
    var top = (Bedrock.sample(px, pz)?.height ?? 0) + m
    for mass in fortressMasses {
        let gap = simd_length(simd_max(SIMD2(abs(px - mass.x) - mass.wide, abs(pz - mass.z) - mass.deep), .zero))
        top = max(top, (mass.top + m) * (1 - Bedrock.step(m, m + 7, gap)))
    }
    return Double(top)
}
