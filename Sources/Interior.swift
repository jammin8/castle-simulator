import AppKit
import SceneKit
import simd

private typealias V = SIMD3<Float>
private typealias P = SIMD2<Float>
private let up = V(0, 1, 0)

private func keepHash(_ x: Int, _ y: Int, _ s: Int = 0) -> Float {
    var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ s &* 1442695041)
    n = (n ^ (n >> 13)) &* 1274126177
    n = (n ^ (n >> 16)) &* 2246822519
    return Float((n ^ (n >> 15)) >> 8) / 16777216
}

private func keepNoise(_ u: Float, _ v: Float, _ fx: Int, _ fy: Int, _ octaves: Int, _ seed: Int) -> Float {
    var sum: Float = 0, gain: Float = 0.5, total: Float = 0
    var px = fx, py = fy
    for o in 0..<octaves {
        let x = u * Float(px), y = v * Float(py)
        let i = Int(floor(x)), j = Int(floor(y))
        var s = x - Float(i), t = y - Float(j)
        s = s * s * (3 - 2 * s)
        t = t * t * (3 - 2 * t)
        let l = ((i % px) + px) % px, r = (l + 1) % px
        let b = ((j % py) + py) % py, c = (b + 1) % py
        let k = seed + o * 17
        let low = keepHash(l, b, k) * (1 - s) + keepHash(r, b, k) * s
        let high = keepHash(l, c, k) * (1 - s) + keepHash(r, c, k) * s
        sum += (low + (high - low) * t) * gain
        total += gain
        gain *= 0.5
        px *= 2
        py *= 2
    }
    return sum / total
}

private func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func keepSwell(_ p: V) -> Float {
    let i = floor(p)
    var f = p - i
    f = f * f * (3 - 2 * f)
    let x = Int(i.x), y = Int(i.y), z = Int(i.z)
    func row(_ b: Int, _ c: Int) -> Float { keepHash(x, b, c) * (1 - f.x) + keepHash(x + 1, b, c) * f.x }
    let low = row(y, z) * (1 - f.y) + row(y + 1, z) * f.y
    return low * (1 - f.z) + (row(y, z + 1) * (1 - f.y) + row(y + 1, z + 1) * f.y) * f.z
}

private struct Texel {
    var height: Float
    var color: V
    var rough: Float
}

private func keepImage(_ pixels: [UInt8], _ size: Int, linear: Bool) -> CGImage {
    CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: CGColorSpace(name: linear ? CGColorSpace.linearSRGB : CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

private func keepSurface(_ size: Int, _ relief: Float, _ body: @escaping (Float, Float) -> Texel) -> SCNMaterial {
    var texels = [Texel](repeating: Texel(height: 0, color: .zero, rough: 1), count: size * size)
    texels.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let out = buffer
        DispatchQueue.concurrentPerform(iterations: size) { y in
            for x in 0..<size { out[y * size + x] = body((Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size)) }
        }
    }
    var color = [UInt8](repeating: 255, count: size * size * 4)
    var normal = color
    var rough = color
    texels.withUnsafeBufferPointer { source in
        color.withUnsafeMutableBufferPointer { a in
            normal.withUnsafeMutableBufferPointer { b in
                rough.withUnsafeMutableBufferPointer { d in
                    nonisolated(unsafe) let (src, ca, na, ra) = (source, a, b, d)
                    DispatchQueue.concurrentPerform(iterations: size) { y in
                        for x in 0..<size {
                            let i = y * size + x, p = i * 4
                            let t = src[i]
                            let dx = src[y * size + (x + 1) % size].height - src[y * size + (x + size - 1) % size].height
                            let dy = src[((y + 1) % size) * size + x].height - src[((y + size - 1) % size) * size + x].height
                            let n = simd_normalize(V(-dx * relief, dy * relief, 1))
                            for c in 0..<3 {
                                ca[p + c] = UInt8(max(0, min(255, t.color[c] * 255)))
                                na[p + c] = UInt8(max(0, min(255, (n[c] * 0.5 + 0.5) * 255)))
                                ra[p + c] = UInt8(max(0, min(255, t.rough * 255)))
                            }
                        }
                    }
                }
            }
        }
    }
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = keepImage(color, size, linear: false)
    m.normal.contents = keepImage(normal, size, linear: true)
    m.roughness.contents = keepImage(rough, size, linear: true)
    m.metalness.contents = 0.0
    for q in [m.diffuse, m.normal, m.roughness] {
        q.wrapS = .repeat
        q.wrapT = .repeat
        q.mipFilter = .linear
        q.maxAnisotropy = 8
    }
    return m
}

private func brickwork(_ u: Float, _ v: Float, rows: Int, cols: Int, seed: Int, joint: Float) -> (Int, Int, Float) {
    let y = v * Float(rows)
    let row = min(rows - 1, Int(y))
    let shift = (row % 2 == 0 ? 0 : 0.5) + (keepHash(row, 5, seed) - 0.5) * 0.3
    var x = u * Float(cols) + shift
    if x < 0 { x += Float(cols) }
    if x >= Float(cols) { x -= Float(cols) }
    func edge(_ c: Int) -> Float { Float(c) + keepHash(((c % cols) + cols) % cols, row, seed + 1) * 0.3 - 0.15 }
    var col = Int(x)
    if x < edge(col) { col -= 1 } else if x >= edge(col + 1) { col += 1 }
    let edgeX = min(x - edge(col), edge(col + 1) - x) / Float(cols)
    col = ((col % cols) + cols) % cols
    let fy = y - Float(row)
    let edgeY = min(fy, 1 - fy) / Float(rows)
    let a = max(0, joint - edgeX), b = max(0, joint - edgeY)
    return (row, col, max(0, joint - sqrt(a * a + b * b)) / joint)
}

private struct KeepFields {
    static let size = 1024
    let coarse: [Float]
    let grit: [Float]

    init() {
        func field(_ f: Int, _ octaves: Int, _ seed: Int) -> [Float] {
            let n = KeepFields.size
            var out = [Float](repeating: 0, count: n * n)
            out.withUnsafeMutableBufferPointer { buffer in
                nonisolated(unsafe) let p = buffer
                DispatchQueue.concurrentPerform(iterations: n / 16) { block in
                    for y in block * 16..<block * 16 + 16 { for x in 0..<n { p[y * n + x] = keepNoise(Float(x) / Float(n), Float(y) / Float(n), f, f, octaves, seed) } }
                }
            }
            return out
        }
        coarse = field(8, 4, 60)
        grit = field(90, 2, 80)
    }

    func low(_ u: Float, _ v: Float, _ shift: Int = 0) -> Float { coarse[((Int(v * 1024) &+ shift &* 5) & 1023) * 1024 + ((Int(u * 1024) &+ shift) & 1023)] }
    func fine(_ u: Float, _ v: Float, _ shift: Int = 0) -> Float { grit[((Int(v * 1024) &+ shift &* 5) & 1023) * 1024 + ((Int(u * 1024) &+ shift) & 1023)] }
}

private func dressing(_ f: KeepFields, _ u: Float, _ v: Float, face: Float, tone: Float, warm: Float, wear: Float) -> Texel {
    let coarse = f.low(u, v), grit = f.fine(u, v)
    let chips = smooth(0.60 - wear * 0.08, 0.74, f.low(u * 3, v * 3, 311)) * wear
    let stain = smooth(0.52, 0.72, f.low(u, v * 0.5, 640))
    var c = V(0.78, 0.755, 0.71) * (0.80 + 0.26 * tone) * (0.80 + 0.40 * coarse) * (0.86 + 0.28 * grit)
    c *= simd_mix(V(0.95, 0.99, 1.05), V(1.06, 0.99, 0.89), V(repeating: warm))
    c *= 1 - stain * 0.16
    c += V(0.09, 0.085, 0.07) * chips
    c = simd_mix(V(0.50, 0.475, 0.43) * (0.75 + 0.5 * grit), c, V(repeating: face))
    let h = face * (0.62 + 0.2 * tone) * (1 - chips * 0.35) + coarse * 0.22 + grit * 0.13
    return Texel(height: h, color: c, rough: min(1, 0.70 + (1 - face) * 0.22 + grit * 0.2 - tone * 0.08))
}

private func coursed(_ f: KeepFields, rows: Int, cols: Int, seed: Int, joint: Float, wear: Float, relief: Float, polish: Float = 0) -> SCNMaterial {
    keepSurface(1024, relief) { u, v in
        let wobble = (f.low(u * 2, v * 2, 90) - 0.5) * 0.012 * wear
        let warp = v + 0.022 * sin(v * 4 * .pi) + wobble
        let b = brickwork(min(0.99999, max(0, u + wobble)), min(0.99999, max(0, warp)), rows: rows, cols: cols, seed: seed, joint: joint)
        var t = dressing(f, u, v, face: smooth(0.1, 0.95, b.2), tone: keepHash(b.1, b.0, seed + 9), warm: keepHash(b.1, b.0, seed + 11), wear: wear)
        t.rough -= polish
        return t
    }
}

private func cobble(_ f: KeepFields, _ u: Float, _ v: Float, _ nx: Int, _ ny: Int, _ seed: Int) -> (Float, Float, Float) {
    let x = (u + (f.low(u * 2, v * 2, 44) - 0.5) * 0.02) * Float(nx), y = (v + (f.low(u * 2, v * 2, 444) - 0.5) * 0.02) * Float(ny)
    let i = Int(floor(x)), j = Int(floor(y))
    var one: Float = 9, two: Float = 9, tone: Float = 0, warm: Float = 0
    for b in j - 1...j + 1 {
        for a in i - 1...i + 1 {
            let p = ((a % nx) + nx) % nx, q = ((b % ny) + ny) % ny
            let h = keepHash(p, q, seed), k = keepHash(p, q, seed + 1)
            let dx = Float(a) + 0.18 + h * 0.64 - x, dy = Float(b) + 0.2 + k * 0.6 - y
            let d = (dx * dx + dy * dy).squareRoot()
            if d < one { two = one; one = d; tone = h; warm = k } else if d < two { two = d }
        }
    }
    return (smooth(0.03, 0.24, two - one), tone, warm)
}

private func rubble(_ f: KeepFields, _ nx: Int, _ ny: Int, _ seed: Int) -> SCNMaterial {
    keepSurface(1024, 7) { u, v in
        let c = cobble(f, u, v, nx, ny, seed)
        return dressing(f, u, v, face: c.0, tone: c.1, warm: c.2, wear: 0.8)
    }
}

private func limewash(_ f: KeepFields) -> SCNMaterial {
    keepSurface(1024, 6) { u, v in
        let c = cobble(f, u, v, 11, 15, 501)
        let stone = dressing(f, u, v, face: c.0, tone: c.1, warm: c.2, wear: 0.6)
        let low = f.low(u, v, 200), grit = f.fine(u, v, 77)
        let cover = smooth(0.70, 0.675, keepNoise(u, v, 3, 3, 4, 733) + (grit - 0.5) * 0.06 + (f.low(u * 4, v * 4, 90) - 0.5) * 0.05)
        let crack = smooth(0.012, 0.0, abs(f.low(u * 2, v * 2, 512) - 0.5)) * smooth(0.5, 0.62, low)
        var wash = V(0.86, 0.835, 0.77) * (0.84 + 0.24 * low) * (0.95 + 0.1 * grit)
        wash *= 1 - crack * 0.35
        let color = simd_mix(stone.color * 0.82, wash, V(repeating: cover))
        let h = stone.height * (0.55 - cover * 0.4) + cover * (0.55 + low * 0.35 + grit * 0.05) - crack * 0.12
        return Texel(height: h, color: color, rough: 0.9 - (1 - cover) * 0.08)
    }
}

private func timberMaterial() -> SCNMaterial {
    keepSurface(1024, 5) { u, v in
        let boards: Float = 12
        let x = u * boards
        let i = Int(x), f = x - floor(x)
        let gap = smooth(0, 0.05, min(f, 1 - f))
        let warp = keepNoise(u, v, 12, 3, 3, 311) * 0.12
        let grain = keepNoise(u + warp * 0.08, v, 160, 5, 3, 340 + i)
        let ring = 0.5 + 0.5 * sin((f + warp * 5 + keepHash(i, 2, 7)) * 26 + keepNoise(u, v, 12, 4, 2, 350) * 9)
        let tone = 0.7 + 0.5 * keepHash(i, 4, 3)
        let c = V(0.42, 0.275, 0.165) * tone * (0.55 + 0.6 * grain) * (0.84 + 0.2 * ring) * (0.25 + 0.75 * gap)
        return Texel(height: gap * 0.7 + grain * 0.35 + ring * 0.08, color: c, rough: 0.6 + 0.3 * grain)
    }
}

private func plain(_ color: V, rough: Float, metal: Float) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = NSColor(srgbRed: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1)
    m.roughness.contents = CGFloat(rough)
    m.metalness.contents = CGFloat(metal)
    return m
}

private func drawn(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    body(c)
    return c.makeImage()!
}

private func glassImage(stained: Bool) -> CGImage {
    drawn(512, 1024) { c in
        c.setFillColor(CGColor(srgbRed: 0.02, green: 0.03, blue: 0.05, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 512, height: 1024))
        let w = stained ? 42.0 : 64.0, h = stained ? 58.0 : 92.0
        let hues: [(Double, Double, Double)] = [(0.75, 0.12, 0.1), (0.1, 0.24, 0.78), (0.9, 0.6, 0.14), (0.1, 0.5, 0.34), (0.42, 0.16, 0.6)]
        for j in -1...Int(1024 / h * 2) + 1 {
            for i in -1...Int(512 / w) + 1 {
                let x = Double(i) * w + (j % 2 == 0 ? 0 : w / 2), y = Double(j) * h / 2
                let r = Double(keepHash(i + 9, j + 9, 77))
                var k = (0.36 + r * 0.24, 0.5 + r * 0.26, 0.7 + r * 0.26)
                if stained {
                    let dx = (x - 256) / 256, dy = (y - 660) / 256
                    let ring = Int(sqrt(dx * dx + dy * dy) * 6)
                    let sector = Int((atan2(dy, dx) + .pi) / .pi * 6)
                    let q = hues[y > 380 ? (ring % 2 == 0 ? ring / 2 % 5 : (sector % 2) + 3 - ring / 2 % 3) % 5 : abs(dx) > 0.72 ? 0 : abs(dx) < 0.2 ? 2 : 1]
                    let g = 0.4 + r * 0.42
                    k = (q.0 * g, q.1 * g, q.2 * g)
                }
                c.setFillColor(CGColor(srgbRed: min(1, k.0), green: min(1, k.1), blue: min(1, k.2), alpha: 1))
                c.beginPath()
                c.move(to: CGPoint(x: x, y: y - h / 2 + 4))
                c.addLine(to: CGPoint(x: x + w / 2 - 3, y: y))
                c.addLine(to: CGPoint(x: x, y: y + h / 2 - 4))
                c.addLine(to: CGPoint(x: x - w / 2 + 3, y: y))
                c.fillPath()
            }
        }
    }
}

private func bannerImage() -> CGImage {
    drawn(512, 1024) { c in
        c.setFillColor(CGColor(srgbRed: 0.33, green: 0.035, blue: 0.03, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 512, height: 1024))
        c.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.5, blue: 0.2, alpha: 1))
        c.setLineWidth(14)
        c.stroke(CGRect(x: 28, y: 28, width: 456, height: 968))
        c.setLineWidth(4)
        c.stroke(CGRect(x: 50, y: 50, width: 412, height: 924))
        c.setFillColor(CGColor(srgbRed: 0.72, green: 0.5, blue: 0.2, alpha: 1))
        for k in 0..<16 {
            let a = Double(k) * .pi / 8, r = k % 2 == 0 ? 165.0 : 92.0
            c.beginPath()
            c.move(to: CGPoint(x: 256 + cos(a - 0.12) * 54, y: 560 + sin(a - 0.12) * 54))
            c.addLine(to: CGPoint(x: 256 + cos(a) * r, y: 560 + sin(a) * r))
            c.addLine(to: CGPoint(x: 256 + cos(a + 0.12) * 54, y: 560 + sin(a + 0.12) * 54))
            c.fillPath()
        }
        c.fillEllipse(in: CGRect(x: 206, y: 510, width: 100, height: 100))
        for y in stride(from: 100, to: 960, by: 90) {
            for x in [96, 416] { c.fillEllipse(in: CGRect(x: x - 9, y: y - 9, width: 18, height: 18)) }
        }
        for y in stride(from: 0, to: 1024, by: 4) {
            c.setFillColor(CGColor(gray: 0, alpha: 0.13))
            c.fill(CGRect(x: 0, y: y, width: 512, height: 2))
        }
    }
}

private final class KeepMesh {
    var points: [V] = []
    var normals: [V] = []
    var coords: [P] = []
    var colors: [V] = []
    var faces: [UInt32] = []
    var tint = V(1, 1, 1)
    var scale: Float = 4

    func vertex(_ p: V, _ n: V, _ uv: P, _ c: Float = 1) -> UInt32 {
        points.append(p)
        normals.append(n)
        coords.append(uv)
        colors.append(tint * c)
        return UInt32(points.count - 1)
    }

    func project(_ p: V, _ n: V) -> P {
        let a = abs(n)
        if a.y >= a.x && a.y >= a.z { return P(p.x, p.z) / scale }
        return a.x > a.z ? P(p.z, -p.y) / scale : P(p.x, -p.y) / scale
    }

    func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let p = points[Int(a)]
        let n = simd_cross(points[Int(b)] - p, points[Int(c)] - p)
        faces += simd_dot(n, normals[Int(a)] + normals[Int(b)] + normals[Int(c)]) >= 0 ? [a, b, c] : [a, c, b]
    }

    func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ n: V, uv: [P]? = nil, shade: [Float] = [1, 1, 1, 1]) {
        let q = [a, b, c, d]
        let i = (0..<4).map { vertex(q[$0], n, uv?[$0] ?? project(q[$0], n), shade[$0]) }
        triangle(i[0], i[1], i[2])
        triangle(i[0], i[2], i[3])
    }

    func box(_ center: V, _ size: V, axes: simd_float3x3 = matrix_identity_float3x3, bevel: Float = 0.02, grain: Bool = false, taper: Float = 0) {
        let h = size / 2
        let e = min(bevel, min(h.x, min(h.y, h.z)) * 0.6)
        func place(_ p: V, _ n: V) -> UInt32 {
            let w = center + axes * V(p.x * (1 + taper * p.y), p.y, p.z), m = simd_normalize(axes * n)
            if grain {
                let long = size.x > size.y ? (size.x > size.z ? 0 : 2) : (size.y > size.z ? 1 : 2)
                let s = (long + 1) % 3, t = (long + 2) % 3
                let across = abs(n[s]) > abs(n[t]) ? p[t] : p[s]
                return vertex(w, m, P(across / 3 + center.x * 0.37 + center.z * 0.21, p[long] / 3 + center.z * 0.3))
            }
            return vertex(w, m, project(w, m))
        }
        func face(_ q: [V], _ n: V) {
            let i = q.map { place($0, n) }
            triangle(i[0], i[1], i[2])
            if i.count == 4 { triangle(i[0], i[2], i[3]) }
        }
        for k in 0..<3 {
            let s = (k + 1) % 3, t = (k + 2) % 3
            for g in [Float(-1), 1] {
                var n = V.zero
                n[k] = g
                func c(_ a: Float, _ b: Float) -> V {
                    var p = V.zero
                    p[k] = g * h[k]
                    p[s] = a * (h[s] - e)
                    p[t] = b * (h[t] - e)
                    return p
                }
                face([c(-1, -1), c(1, -1), c(1, 1), c(-1, 1)], n)
                for f in [Float(-1), 1] {
                    var m = V.zero
                    m[s] = g
                    m[t] = f
                    func d(_ along: Float, _ first: Bool) -> V {
                        var p = V.zero
                        p[k] = along * (h[k] - e)
                        p[s] = g * (first ? h[s] : h[s] - e)
                        p[t] = f * (first ? h[t] - e : h[t])
                        return p
                    }
                    face([d(-1, true), d(1, true), d(1, false), d(-1, false)], m)
                }
            }
        }
        for x in [Float(-1), 1] {
            for y in [Float(-1), 1] {
                for z in [Float(-1), 1] {
                    let g = V(x, y, z)
                    face([g * V(h.x, h.y - e, h.z - e), g * V(h.x - e, h.y, h.z - e), g * V(h.x - e, h.y - e, h.z)], g)
                }
            }
        }
    }

    func beam(_ a: V, _ b: V, _ width: Float, _ height: Float, grain: Bool = true, bevel: Float = 0.025) {
        let z = simd_normalize(b - a)
        let x = simd_normalize(simd_cross(abs(z.y) > 0.98 ? V(1, 0, 0) : up, z))
        box((a + b) / 2, V(width, height, simd_length(b - a)), axes: simd_float3x3(x, simd_cross(z, x), z), bevel: bevel, grain: grain)
    }

    func tube(_ path: [V], _ radius: Float, sides: Int = 10, closed: Bool = false) {
        var rows: [[UInt32]] = []
        var length: Float = 0
        for i in path.indices {
            let before = path[i == 0 ? (closed ? path.count - 2 : 0) : i - 1]
            let after = path[i == path.count - 1 ? (closed ? 1 : i) : i + 1]
            let z = simd_normalize(after - before)
            let x = simd_normalize(simd_cross(abs(z.y) > 0.95 ? V(0.7, 0, 0.7) : up, z))
            let y = simd_cross(z, x)
            if i > 0 { length += simd_length(path[i] - path[i - 1]) }
            rows.append((0...sides).map { k in
                let a = Float(k) / Float(sides) * 2 * .pi
                let n = x * cos(a) + y * sin(a)
                return vertex(path[i] + n * radius, n, P(length, Float(k) / Float(sides) * radius * 6.28) / 4)
            })
        }
        stitch(rows)
    }

    func lathe(_ at: V, _ profile: [P], sides: Int = 20) {
        var rows: [[UInt32]] = []
        for i in profile.indices {
            let d = profile[min(i + 1, profile.count - 1)] - profile[max(0, i - 1)]
            let m = simd_length(d) > 0 ? simd_normalize(P(d.y, -d.x)) : P(1, 0)
            rows.append((0...sides).map { k in
                let a = Float(k) / Float(sides) * 2 * .pi
                return vertex(at + V(cos(a) * profile[i].x, profile[i].y, sin(a) * profile[i].x), V(cos(a) * m.x, m.y, sin(a) * m.x), P(a * max(0.1, profile[0].x), -profile[i].y) / 4)
            })
        }
        stitch(rows)
    }

    func stitch(_ rows: [[UInt32]]) {
        for r in 1..<rows.count {
            for k in 1..<rows[r].count {
                triangle(rows[r - 1][k - 1], rows[r - 1][k], rows[r][k])
                triangle(rows[r - 1][k - 1], rows[r][k], rows[r][k - 1])
            }
        }
    }

    func node(_ material: SCNMaterial, tinted: Bool = true) -> SCNNode {
        guard !faces.isEmpty else { return SCNNode() }
        let uv = SCNGeometrySource(textureCoordinates: coords.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        var sources = [
            SCNGeometrySource(vertices: points.map { SCNVector3($0) }),
            SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
            uv
        ]
        if tinted {
            sources.append(SCNGeometrySource(data: colors.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: colors.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<V>.stride))
        }
        let g = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        g.materials = [material]
        return SCNNode(geometry: g)
    }
}

private let flameGeometry = """
#pragma body
float2 corner = float2(fract(_geometry.texcoords[0].x), _geometry.texcoords[0].y);
float3 side = scn_frame.inverseViewTransform[0].xyz;
_geometry.position.xyz += side * (corner.x - 0.5) * _geometry.color.r + float3(0.0, 1.0, 0.0) * corner.y * _geometry.color.g;
"""

private let flameFragment = """
#pragma transparent
#pragma arguments
texture2d<float> flameNoise;
#pragma body
constexpr sampler flameTap(filter::linear, address::repeat);
float2 q = _surface.diffuseTexcoord;
float id = floor(q.x);
half2 p = half2(half(fract(q.x) * 2.0 - 1.0), half(q.y));
float t = scn_frame.time * 2.1 + id * 5.31;
half n = half(flameNoise.sample(flameTap, float2(p.x * 0.11 + id * 0.17, p.y * 0.14 - t * 0.07)).r) * 0.62h + half(flameNoise.sample(flameTap, float2(p.x * 0.27 - id * 0.13, p.y * 0.3 - t * 0.13)).r) * 0.38h;
p.x += (n - 0.5h) * p.y * 1.7h;
half width = 0.86h * sqrt(max(0.0h, p.y + 0.03h)) * pow(max(0.0h, 1.0h - p.y), 0.8h);
half body = smoothstep(0.0h, 0.8h, (width - abs(p.x)) / max(width, 0.03h)) * smoothstep(0.0h, 0.12h, p.y);
body *= smoothstep(0.05h, 0.42h, n + 0.55h - p.y * 0.8h);
half core = body * body * (1.0h - p.y * 0.7h);
half3 fire = mix(half3(1.0h, 0.24h, 0.04h), half3(1.0h, 0.72h, 0.36h), core);
half3 root = half3(0.05h, 0.10h, 0.30h) * smoothstep(0.16h, 0.02h, p.y) * body;
_output.color = float4(float3(fire * body * (0.55h + core * 2.4h) + root), 0.0);
"""

private struct KeepSpec {
    let name: String
    let x: Float
    let z: Float
    let w: Float
    let d: Float
    let height: Float
    let base: Float
    let ceiling: Int
    func holds(_ p: P, _ y: Float, _ inset: Float) -> Bool {
        abs(p.x - x) < w / 2 - inset && abs(p.y - z) < d / 2 - inset && y > base - 0.6 && y < base + height - 0.5
    }
}

private struct KeepPassage {
    let a: Int
    let b: Int
    let alongX: Bool
    let x: Float
    let z: Float
    var half: Float = 1.3
    var spring: Float = 2.1
    var base: Float = 0
    static let depth: Float = 0.5
    func contains(_ p: P, _ y: Float, _ r: Float) -> Bool {
        let q = P(p.x - x, p.y - z), along = abs(alongX ? q.x : q.y), across = abs(alongX ? q.y : q.x)
        return along < Self.depth + r + 0.05 && across < half - r && abs(y - base) < 1
    }
}

private struct KeepFloor {
    let low: P
    let high: P
    let start: Float
    let end: Float
    let axis: Int
    let bottom: Float
    func level(_ p: P) -> Float? {
        guard p.x >= low.x, p.x <= high.x, p.y >= low.y, p.y <= high.y else { return nil }
        guard axis >= 0 else { return start }
        return start + (end - start) * (p[axis] - low[axis]) / (high[axis] - low[axis])
    }
}

private struct KeepVoid {
    let low: P
    let high: P
    func holds(_ x: Float, _ z: Float) -> Bool { x > low.x && x < high.x && z > low.y && z < high.y }
}

private struct KeepBlock {
    let low: V
    let high: V
}

private struct KeepGrid {
    let wide: Int
    let deep: Int
    var cells: [Bool]
}

private func keepParallel<T>(_ jobs: [() -> T]) -> [T] {
    var out = [T?](repeating: nil, count: jobs.count)
    out.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let (p, work) = (buffer, jobs)
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in p[i] = Offstage.build { work[i]() } }
    }
    return out.map { $0! }
}

private struct KeepStyle {
    var stone = 1
    var wall = V(0.62, 0.61, 0.59)
    var trim = V(0.74, 0.71, 0.66)
    var floor = V(0.55, 0.53, 0.50)
    var paving = 0
    var course: Float = 4
    var grime: Float = 0.25
    var smoke: Float = 0
    var moss: Float = 0
    var torch: CGFloat = 26
    var ambient = V(0.62, 0.52, 0.42)
    var lift: CGFloat = 60

    static func named(_ n: String) -> KeepStyle {
        var s = KeepStyle()
        switch n {
        case "Library":
            (s.stone, s.wall, s.trim, s.paving) = (3, V(0.86, 0.80, 0.68), V(0.66, 0.60, 0.52), 1)
            (s.floor, s.ambient, s.lift, s.torch) = (V(0.95, 0.88, 0.8), V(0.80, 0.68, 0.52), 62, 20)
        case "Map Room":
            (s.stone, s.wall, s.trim, s.paving) = (3, V(0.68, 0.76, 0.74), V(0.60, 0.61, 0.60), 1)
            (s.floor, s.ambient, s.lift, s.torch, s.course) = (V(0.72, 0.70, 0.68), V(0.58, 0.66, 0.68), 62, 20, 4.6)
        case "Kitchen":
            (s.stone, s.wall, s.trim, s.floor) = (2, V(0.58, 0.52, 0.45), V(0.58, 0.52, 0.46), V(0.50, 0.46, 0.41))
            (s.paving, s.smoke, s.torch, s.ambient, s.course) = (3, 0.8, 15, V(0.66, 0.46, 0.32), 3.6)
        case "Cellar":
            (s.stone, s.wall, s.trim, s.floor) = (2, V(0.46, 0.49, 0.48), V(0.50, 0.52, 0.49), V(0.36, 0.38, 0.38))
            (s.paving, s.moss, s.grime, s.torch, s.ambient, s.lift, s.course) = (3, 1, 0.5, 11, V(0.42, 0.50, 0.50), 62, 5)
        case "Chapel":
            (s.stone, s.wall, s.trim, s.floor) = (0, V(0.70, 0.69, 0.66), V(0.74, 0.72, 0.68), V(0.62, 0.60, 0.57))
            (s.paving, s.grime, s.torch, s.ambient, s.lift, s.course) = (2, 0.3, 20, V(0.62, 0.70, 0.88), 80, 4.4)
        case "Great Hall":
            (s.stone, s.wall, s.trim) = (1, V(0.70, 0.67, 0.62), V(0.80, 0.76, 0.68))
            (s.ambient, s.lift, s.torch, s.course) = (V(0.72, 0.54, 0.38), 66, 26, 4.4)
        case "Armory":
            (s.stone, s.wall, s.trim, s.floor) = (1, V(0.50, 0.54, 0.60), V(0.60, 0.62, 0.66), V(0.46, 0.48, 0.52))
            (s.ambient, s.course) = (V(0.50, 0.56, 0.66), 3.3)
        case "Barracks":
            (s.stone, s.wall, s.trim, s.floor) = (3, V(0.84, 0.74, 0.58), V(0.60, 0.55, 0.48), V(0.62, 0.55, 0.46))
            (s.ambient, s.grime, s.course) = (V(0.74, 0.60, 0.44), 0.45, 5)
        case "Grand Stair":
            (s.stone, s.wall, s.trim, s.floor) = (0, V(0.76, 0.72, 0.66), V(0.86, 0.82, 0.75), V(0.62, 0.59, 0.55))
            (s.course, s.ambient, s.lift) = (5, V(0.62, 0.60, 0.60), 72)
        case "Stair Landing":
            (s.stone, s.wall, s.trim, s.floor) = (3, V(0.80, 0.76, 0.68), V(0.74, 0.70, 0.62), V(0.80, 0.74, 0.68))
            (s.paving, s.ambient, s.lift, s.torch) = (1, V(0.58, 0.62, 0.70), 66, 20)
        case "Upper Gallery":
            (s.stone, s.wall, s.trim, s.lift, s.torch) = (3, V(0.72, 0.70, 0.64), V(0.62, 0.60, 0.55), 48, 15)
        case "North Passage", "Guard Room", "Keep Stair":
            (s.stone, s.wall, s.lift, s.torch, s.grime) = (2, V(0.58, 0.56, 0.53), 44, 16, 0.4)
        case "Cellar Stair":
            (s.stone, s.wall, s.trim, s.floor) = (2, V(0.48, 0.49, 0.47), V(0.52, 0.52, 0.49), V(0.38, 0.39, 0.38))
            (s.paving, s.moss, s.grime, s.torch, s.lift) = (3, 0.45, 0.45, 14, 46)
        default:
            (s.stone, s.course, s.wall, s.lift) = (2, 4, V(0.60, 0.57, 0.53), 45)
        }
        return s
    }
}

private struct KeepFlicker {
    let light: SCNLight
    let base: CGFloat
    let seed: Double
}

private struct KeepSoot {
    let at: V
    let strength: Float
    let reach: Float
}

private enum KeepHoleKind { case door, gate, window, hearth, side, statue, candles, books, jars, cask }

private struct KeepHole {
    let kind: KeepHoleKind
    let u: Float
    let half: Float
    let sill: Float
    let spring: Float
    let depth: Float
    var top: Float { spring + half }
    func ceiling(_ x: Float) -> Float { spring + max(0, half * half - x * x).squareRoot() }
}

private struct KeepFrame {
    let o: V
    let r: V
    let n: V
    var axes: simd_float3x3 { simd_float3x3(r, up, simd_cross(r, up)) }
    func at(_ u: Float, _ y: Float, _ d: Float = 0) -> V { o + r * u + up * y + n * d }
}

private struct KeepFinish {
    static let shared = KeepFinish()
    let scanned: Bool
    let ashlar: SCNMaterial
    let squared: SCNMaterial
    let rough: SCNMaterial
    let lime: SCNMaterial
    let flags: SCNMaterial
    let timber: SCNMaterial
    let iron = plain(V(0.10, 0.095, 0.09), rough: 0.48, metal: 0.85)
    let wax = plain(V(0.86, 0.75, 0.55), rough: 0.5, metal: 0)
    let cloth = plain(V(1, 1, 1), rough: 0.95, metal: 0)
    let paint = plain(V(1, 1, 1), rough: 0.72, metal: 0)
    let wet = plain(V(0.10, 0.10, 0.09), rough: 0.05, metal: 0)
    let ember = plain(V(0.05, 0.02, 0.01), rough: 0.9, metal: 0)
    let glass = SCNMaterial()
    let stained = SCNMaterial()
    let shaft = SCNMaterial()
    let flame = SCNMaterial()

    init() {
        let f = KeepFields()
        let scan: (Scan, Float, CGFloat, @escaping () -> SCNMaterial) -> (SCNMaterial, Bool) = { kind, unit, gain, spare in
            let m = SCNMaterial()
            guard Scans.shared.dress(m, kind, unit: unit) else { return (spare(), false) }
            let k = CGFloat(unit / kind.metres)
            for p in [m.diffuse, m.normal, m.roughness, m.ambientOcclusion] { p.contentsTransform = SCNMatrix4MakeScale(k, k, 1) }
            m.diffuse.intensity = gain
            return (m, true)
        }
        let made = keepParallel([
            { (coursed(f, rows: 6, cols: 4, seed: 71, joint: 0.0024, wear: 0.35, relief: 4), false) },
            { scan(.ashlar, 4, 1.7) { coursed(f, rows: 12, cols: 7, seed: 21, joint: 0.005, wear: 0.9, relief: 6) } },
            { scan(.castle, 4, 1.8) { rubble(f, 9, 14, 301) } },
            { (limewash(f), false) },
            { scan(.flagstone, 4, 1.8) { coursed(f, rows: 5, cols: 4, seed: 121, joint: 0.004, wear: 0.7, relief: 5, polish: 0.24) } },
            { scan(.oak, 3, 1.5) { timberMaterial() } }
        ])
        (ashlar, squared, rough, lime, flags, timber) = (made[0].0, made[1].0, made[2].0, made[3].0, made[4].0, made[5].0)
        scanned = made[1].1 && made[2].1 && made[4].1
        wet.transparency = 0.32
        wet.blendMode = .alpha
        wet.writesToDepthBuffer = false
        ember.emission.contents = NSColor(srgbRed: 1, green: 0.22, blue: 0.03, alpha: 1)
        ember.emission.intensity = 1.6
        wax.emission.contents = NSColor(srgbRed: 0.28, green: 0.12, blue: 0.03, alpha: 1)
        cloth.diffuse.contents = bannerImage()
        cloth.isDoubleSided = true
        for (m, s, i) in [(glass, false, 0.75), (stained, true, 1.2)] {
            m.lightingModel = .constant
            m.diffuse.contents = glassImage(stained: s)
            m.diffuse.intensity = i
            m.isDoubleSided = true
        }
        shaft.lightingModel = .constant
        shaft.diffuse.contents = drawn(64, 256) { c in
            for y in 0..<256 {
                for x in 0..<64 {
                    let f = pow(1 - Double(y) / 255, 1.6) * pow(sin(Double(x) / 63 * .pi), 1.5) * 0.21
                    c.setFillColor(CGColor(srgbRed: f * 0.48, green: f * 0.72, blue: f, alpha: 1))
                    c.fill(CGRect(x: x, y: 255 - y, width: 1, height: 1))
                }
            }
        }
        shaft.blendMode = .add
        shaft.writesToDepthBuffer = false
        shaft.isDoubleSided = true
        flame.lightingModel = .constant
        flame.blendMode = .add
        flame.writesToDepthBuffer = false
        flame.isDoubleSided = true
        flame.shaderModifiers = [.geometry: flameGeometry, .fragment: flameFragment]
        var smoke = [UInt8](repeating: 255, count: 128 * 128 * 4)
        for y in 0..<128 {
            for x in 0..<128 {
                let n = UInt8(max(0, min(255, (keepNoise(Float(x) / 128, Float(y) / 128, 10, 10, 3, 901) * 1.5 - 0.25) * 255)))
                for c in 0..<3 { smoke[(y * 128 + x) * 4 + c] = n }
            }
        }
        flame.setValue(SCNMaterialProperty(contents: keepImage(smoke, 128, linear: true)), forKey: "flameNoise")
    }
}

private final class KeepRoom {
    let spec: KeepSpec
    let finish: KeepFinish
    let node = SCNNode()
    let wall = KeepMesh(), trim = KeepMesh(), floor = KeepMesh(), timber = KeepMesh(), iron = KeepMesh()
    let paint = KeepMesh(), wet = KeepMesh(), ember = KeepMesh()
    let wax = KeepMesh(), cloth = KeepMesh(), glass = KeepMesh(), shaft = KeepMesh(), flame = KeepMesh()
    let style: KeepStyle
    var soot: [KeepSoot] = []
    var solids: [KeepBlock] = []
    var shadow: [SCNLight] = []
    var flickers: [KeepFlicker] = []
    var void: KeepVoid?
    private var flames = 0

    init(_ spec: KeepSpec, _ finish: KeepFinish) {
        self.spec = spec
        self.finish = finish
        style = KeepStyle.named(spec.name)
        wall.scale = finish.scanned && (style.stone == 1 || style.stone == 2) ? 4 : style.course
        node.position = SCNVector3(spec.x, spec.base, spec.z)
    }

    func age(_ mesh: KeepMesh, _ base: V, _ amount: Float) {
        let halfW = spec.w / 2, halfD = spec.d / 2, passage = spec.name == "Passage"
        let green = V(0.17, 0.195, 0.115)
        for i in mesh.points.indices {
            let p = mesh.points[i], n = mesh.normals[i]
            let broad = keepSwell(p * 0.55), close = keepSwell(p * 2.3 + V(7, 3, 5))
            var c = base * (0.80 + 0.40 * broad)
            c *= simd_mix(V(0.93, 0.98, 1.06), V(1.07, 1.0, 0.91), V(repeating: keepSwell(p * 0.37 + V(31, 5, 17))))
            let foot = smooth(0.9 + close * 0.7, 0, p.y)
            c *= 1 - style.grime * amount * (0.55 * foot + 0.5 * smooth(0.5, 0.85, broad * 0.5 + close * 0.5))
            if !passage {
                let a = max(0, halfW - abs(p.x)), b = max(0, halfD - abs(p.z))
                c *= 0.62 + 0.38 * smooth(0, 1.5, max(a, b))
            }
            if style.smoke > 0 { c *= 1 - style.smoke * amount * smooth(1.3, 4.4, p.y + close * 0.9) * 0.78 }
            for s in soot {
                let d = p - s.at
                guard d.y > -0.25, d.y < s.reach * 3.2 else { continue }
                let wide = 0.16 + max(0, d.y) * 0.3 + (close - 0.5) * 0.12
                let side = (d.x * d.x + d.z * d.z) / (wide * wide + 0.12)
                c *= 1 - s.strength * exp(-side) * smooth(-0.25, 0.15, d.y) * exp(-max(0, d.y) / s.reach)
            }
            if style.moss > 0 {
                let mask = smooth(0.42, 0.66, close * 0.55 + broad * 0.45 + smooth(1.7, 0, p.y) * 0.28 - 0.05 - (n.y > 0.5 ? 0.22 : 0) - (n.y < -0.3 ? 0.1 : 0))
                c = simd_mix(c * (0.72 + 0.28 * smooth(0.2, 1.6, p.y)), green * (0.7 + close * 0.7), V(repeating: mask * 0.7 * style.moss * amount))
            }
            mesh.colors[i] *= c
        }
    }

    func seal(_ mask: Int, stained: Bool) {
        let stones = [finish.ashlar, finish.squared, finish.rough, finish.lime]
        age(wall, style.wall, 1)
        age(trim, style.trim, 0.8)
        age(floor, finish.scanned && style.paving == 1 ? style.floor * V(0.80, 0.68, 0.56) : style.floor, style.paving == 1 ? 0.4 : 0.8)
        age(timber, finish.scanned ? V(0.60, 0.46, 0.34) : V(1, 1, 1), 0.7)
        for i in paint.colors.indices { let c = paint.colors[i]; paint.colors[i] = c * c * 0.92 }
        let ground = [finish.flags, finish.timber, finish.ashlar, finish.scanned ? finish.flags : finish.rough][style.paving]
        for (m, f) in [(wall, stones[style.stone]), (trim, finish.ashlar), (floor, ground), (timber, finish.timber), (iron, finish.iron), (wax, finish.wax), (cloth, finish.cloth), (paint, finish.paint), (ember, finish.ember), (wet, finish.wet)] where !m.faces.isEmpty {
            let n = m.node(f, tinted: m !== wet && m !== ember)
            n.castsShadow = !(m === floor || m === wet || m === ember || m === wax || m === wall && spec.name != "Grand Stair")
            node.addChildNode(n)
        }
        for (m, f, order) in [(glass, stained ? finish.stained : finish.glass, 0), (shaft, finish.shaft, 20), (flame, finish.flame, 30)] where !m.faces.isEmpty {
            let n = m.node(f, tinted: m === flame)
            if m === glass { n.name = "glass" }
            n.castsShadow = false
            n.renderingOrder = order
            node.addChildNode(n)
        }
        let l = SCNLight()
        l.type = .ambient
        l.color = NSColor(srgbRed: CGFloat(style.ambient.x), green: CGFloat(style.ambient.y), blue: CGFloat(style.ambient.z), alpha: 1)
        l.intensity = style.lift
        let n = SCNNode()
        n.light = l
        node.addChildNode(n)
        node.enumerateHierarchy { n, _ in
            n.categoryBitMask = mask
            n.light?.categoryBitMask = mask
        }
    }

    func fire(_ p: V, _ w: Float, _ h: Float) {
        flames += 1
        let k = Float(flames % 60)
        let i = [P(0.02, 0), P(0.98, 0), P(0.98, 1), P(0.02, 1)].map { flame.vertex(p, V(0, 0, 1), P($0.x + k, $0.y)) }
        for v in i { flame.colors[Int(v)] = V(w, h, 0) }
        flame.faces += [i[0], i[1], i[2], i[0], i[2], i[3]]
    }

    func lamp(_ p: V, _ intensity: CGFloat, reach: CGFloat, color: NSColor = NSColor(srgbRed: 1, green: 0.79, blue: 0.57, alpha: 1), seed: Double) {
        let l = SCNLight()
        l.type = .omni
        l.color = color
        l.intensity = intensity
        l.attenuationStartDistance = 0.2
        l.attenuationEndDistance = reach
        l.attenuationFalloffExponent = 2
        let n = SCNNode()
        n.light = l
        n.simdPosition = p
        flickers.append(KeepFlicker(light: l, base: intensity, seed: seed))
        node.addChildNode(n)
    }

    func torch(_ at: V, _ n: V, seed: Double) {
        let s = simd_cross(up, n)
        iron.box(at + n * 0.03, V(abs(s.x) * 0.16 + abs(n.x) * 0.05, 0.42, abs(s.z) * 0.16 + abs(n.z) * 0.05), bevel: 0.012)
        iron.tube([at + V(0, -0.14, 0), at + n * 0.13 + V(0, -0.2, 0), at + n * 0.24 + V(0, -0.1, 0), at + n * 0.27 + V(0, 0.02, 0)], 0.017, sides: 8)
        let c = at + n * 0.27
        timber.lathe(c, [P(0.022, -0.36), P(0.034, 0.08)], sides: 12)
        for y in [Float(-0.02), 0.12] { iron.tube((0...16).map { let a = Float($0) / 8 * .pi; return c + V(cos(a) * (0.055 + y * 0.2), y, sin(a) * (0.055 + y * 0.2)) }, 0.011, sides: 6, closed: true) }
        for k in 0..<5 {
            let a = Float(k) / 5 * 2 * .pi
            iron.tube([c + V(cos(a) * 0.045, -0.06, sin(a) * 0.045), c + V(cos(a) * 0.09, 0.17, sin(a) * 0.09)], 0.008, sides: 6)
        }
        iron.lathe(c, [P(0.03, 0.02), P(0.055, 0.08), P(0.05, 0.13), P(0.001, 0.14)], sides: 12)
        fire(c + V(0, 0.09, 0), 0.3, 0.55)
        lamp(c + n * 0.75 + V(0, 0.3, 0), style.torch, reach: 10, seed: seed)
    }

    func chandelier(_ p: V, top: Float, radius: Float, candles: Int, intensity: CGFloat) {
        for (r, y) in [(radius, Float(0)), (radius * 0.93, Float(0.09)), (radius * 0.35, Float(0.02))] {
            iron.tube((0...36).map { let a = Float($0) / 18 * .pi; return p + V(cos(a) * r, y, sin(a) * r) }, 0.022, sides: 8, closed: true)
        }
        for k in 0..<4 {
            let a = Float(k) / 2 * .pi + 0.4
            let e = p + V(cos(a) * radius, 0, sin(a) * radius)
            iron.beam(p, e, 0.045, 0.025, grain: false, bevel: 0.005)
            iron.tube([e, p + V(0, radius * 1.25, 0)], 0.011, sides: 6)
        }
        var y = p.y + radius * 1.25
        var turn = false
        while y < top {
            let q = V(p.x, y, p.z)
            iron.tube((0...12).map { let a = Float($0) / 6 * .pi; return q + (turn ? V(cos(a) * 0.03, sin(a) * 0.055, 0) : V(0, sin(a) * 0.055, cos(a) * 0.03)) }, 0.008, sides: 5, closed: true)
            y += 0.09
            turn.toggle()
        }
        for k in 0..<candles {
            let a = (Float(k) + 0.5) / Float(candles) * 2 * .pi
            let e = p + V(cos(a) * radius, 0.02, sin(a) * radius)
            let h = 0.12 + keepHash(k, candles, 5) * 0.09
            iron.lathe(e, [P(0.02, 0), P(0.065, 0.02), P(0.07, 0.045), P(0.02, 0.04)], sides: 12)
            wax.lathe(e, [P(0.032, 0.03), P(0.027, 0.04 + h), P(0.001, 0.045 + h)], sides: 10)
            fire(e + V(0, 0.035 + h, 0), 0.085, 0.17)
        }
        let l = SCNLight()
        l.type = .spot
        l.color = NSColor(srgbRed: 1, green: 0.85, blue: 0.68, alpha: 1)
        l.intensity = intensity * 0.105
        l.spotInnerAngle = 70
        l.spotOuterAngle = 150
        l.attenuationStartDistance = 0.5
        l.attenuationEndDistance = 16
        l.attenuationFalloffExponent = 1.6
        l.castsShadow = true
        l.shadowMapSize = CGSize(width: 1024, height: 1024)
        l.shadowSampleCount = 4
        l.shadowRadius = 5
        l.shadowBias = 3
        l.shadowColor = NSColor(white: 0, alpha: 0.82)
        l.zNear = 0.2
        l.zFar = 16
        shadow.append(l)
        let n = SCNNode()
        n.light = l
        n.simdPosition = p + V(0, -0.12, 0)
        n.eulerAngles.x = -.pi / 2
        node.addChildNode(n)
    }

    func side(_ k: Int) -> (V, V, V, Float) {
        switch k {
        case 0: return (V(0, 0, -spec.d / 2), V(1, 0, 0), V(0, 0, 1), spec.w)
        case 1: return (V(spec.w / 2, 0, 0), V(0, 0, 1), V(-1, 0, 0), spec.d)
        case 2: return (V(0, 0, spec.d / 2), V(-1, 0, 0), V(0, 0, -1), spec.w)
        default: return (V(-spec.w / 2, 0, 0), V(0, 0, -1), V(1, 0, 0), spec.d)
        }
    }

    func frame(_ k: Int, _ u: Float = 0) -> KeepFrame {
        let (o, r, n, _) = side(k)
        return KeepFrame(o: o + r * u, r: r, n: n)
    }

    func block(_ f: KeepFrame, _ a: V, _ b: V) {
        let p = f.at(a.x, a.y, a.z), q = f.at(b.x, b.y, b.z)
        solids.append(KeepBlock(low: simd_min(p, q) + V(spec.x, spec.base, spec.z), high: simd_max(p, q) + V(spec.x, spec.base, spec.z)))
    }

    func surround(_ f: KeepFrame, _ h: KeepHole, _ size: Float) {
        let axes = f.axes, rise = h.spring - h.sill
        let count = max(2, Int((rise / (size * 0.85)).rounded())), step = rise / Float(count)
        for s in [Float(-1), 1] {
            for j in 0..<count {
                let w = size * (j % 2 == 0 ? 1.0 : 0.68)
                trim.box(f.at(h.u + s * (h.half - 0.03 + w / 2), h.sill + (Float(j) + 0.5) * step, 0.02), V(w, step - 0.012, size * 0.4), axes: axes, bevel: 0.018)
            }
            trim.box(f.at(h.u + s * (h.half + size * 0.4), h.spring + 0.03, 0.04), V(size * 1.2, size * 0.22, size * 0.6), axes: axes, bevel: size * 0.07)
        }
        let mid = h.half + size * 0.44
        let stones = max(5, Int(Float.pi * mid / (size * 0.84)) | 1)
        for i in 0..<stones {
            let a = Float.pi * (Float(i) + 0.5) / Float(stones)
            let y = f.r * cos(a) + up * sin(a), x = simd_cross(y, simd_cross(f.r, up))
            let key = i == stones / 2
            trim.box(f.at(h.u, h.spring + 0.02) + y * (key ? mid + size * 0.12 : mid) + f.n * (key ? 0.05 : 0.02), V(Float.pi * mid / Float(stones) * 0.985, key ? size * 1.24 : size * 0.95, size * (key ? 0.58 : 0.4)), axes: simd_float3x3(x, y, simd_cross(x, y)), bevel: 0.018, taper: 1 / mid)
        }
    }

    func erect(_ k: Int, _ holes: [KeepHole], skirt: Bool = true) {
        let (_, _, n, width) = side(k)
        let f = frame(k), top = spec.height, half = width / 2
        func shade(_ y: Float) -> Float { (0.62 + 0.38 * smooth(0, 0.7, y)) * (0.7 + 0.3 * smooth(0, 1.4, top - y)) }
        func strip(_ a: Float, _ b: Float, _ la: Float, _ lb: Float, _ ta: Float, _ tb: Float) {
            let rows = max(1, Int(((max(ta, tb) - min(la, lb)) / 0.3).rounded(.up)))
            wall.stitch((0...rows).map { i in
                let t = Float(i) / Float(rows)
                return [(a, la + (ta - la) * t), (b, lb + (tb - lb) * t)].map { u, y in
                    let p = f.at(u, y)
                    return wall.vertex(p, n, wall.project(p, n), shade(y))
                }
            })
        }
        func solid(_ a: Float, _ b: Float) {
            guard b - a > 0.001 else { return }
            let count = max(1, Int(((b - a) / 0.32).rounded(.up)))
            for i in 0..<count { strip(a + (b - a) * Float(i) / Float(count), a + (b - a) * Float(i + 1) / Float(count), 0, 0, top, top) }
        }
        var cursor = -half
        for h in holes.sorted(by: { $0.u < $1.u }) {
            solid(cursor, h.u - h.half)
            cursor = h.u + h.half
            let steps = h.half > 1 ? 24 : 14, dark: Float = h.kind == .hearth ? 0.22 : 1
            var rim = [P(-h.half, h.sill)]
            for i in 0...steps { let a = Float.pi * Float(i) / Float(steps); rim.append(P(-cos(a) * h.half, h.spring + sin(a) * h.half)) }
            rim.append(P(h.half, h.sill))
            let ratio: Float = h.kind == .window ? (h.half - 0.3) / h.half : 1
            func deep(_ p: P) -> P { P(p.x * ratio, p.y > h.spring ? h.spring + (p.y - h.spring) * ratio : p.y) }
            for i in 1...steps {
                let a = rim[i], b = rim[i + 1]
                strip(h.u + a.x, h.u + b.x, a.y, b.y, top, top)
                if h.sill > 0 { strip(h.u + a.x, h.u + b.x, 0, 0, h.sill, h.sill) }
                if h.depth > 0 && h.kind != .window {
                    wall.quad(f.at(h.u + a.x, h.sill, -h.depth), f.at(h.u + b.x, h.sill, -h.depth), f.at(h.u + b.x, b.y, -h.depth), f.at(h.u + a.x, a.y, -h.depth), n, shade: [0.5 * dark, 0.5 * dark, 0.62 * dark, 0.62 * dark])
                }
            }
            if h.depth > 0 {
                let middle = f.at(h.u, h.spring, -h.depth / 2)
                for i in 1..<rim.count {
                    let a = rim[i - 1], b = rim[i], c = deep(a), e = deep(b)
                    let q = f.at(h.u + (a.x + b.x) / 2, (a.y + b.y) / 2, -h.depth / 2)
                    let across = f.r * (b.x - a.x) + up * (b.y - a.y)
                    var m = simd_normalize(simd_cross(across, n))
                    if simd_dot(m, middle - q) < 0 { m = -m }
                    wall.quad(f.at(h.u + a.x, a.y), f.at(h.u + b.x, b.y), f.at(h.u + e.x, e.y, -h.depth), f.at(h.u + c.x, c.y, -h.depth), m, shade: [0.85 * (dark + 0.2 * (1 - dark)), 0.85 * (dark + 0.2 * (1 - dark)), 0.5 * dark, 0.5 * dark])
                }
                if h.kind == .window { wall.quad(f.at(h.u - h.half, h.sill, 0), f.at(h.u + h.half, h.sill, 0), f.at(h.u + h.half * ratio, h.sill, -h.depth), f.at(h.u - h.half * ratio, h.sill, -h.depth), up, shade: [0.9, 0.9, 0.55, 0.55]) }
                trim.box(f.at(h.u, h.sill - 0.035, 0.03 - (h.kind == .window ? 0.2 : h.depth) / 2), V(h.half * 2 + 0.16, 0.08, (h.kind == .window ? 0.2 : h.depth) + 0.16), axes: f.axes, bevel: 0.02)
            }
            surround(f, h, h.kind == .door || h.kind == .gate ? 0.42 * min(1, h.half / 1.1) : h.half > 0.7 ? 0.34 : 0.2)
            dress(f, h)
        }
        solid(cursor, half)
        guard skirt else { return }
        var u = -half
        while u < half - 0.01 {
            let e = min(half, u + 0.86), c = (u + e) / 2
            if !holes.contains(where: { $0.sill < 0.3 && abs(c - $0.u) < $0.half + 0.45 }) { trim.box(f.at(c, 0.13, 0.03), V(e - u - 0.008, 0.26, 0.1), axes: f.axes, bevel: 0.03) }
            u = e
        }
    }

    func dress(_ f: KeepFrame, _ h: KeepHole) {
        let g = KeepFrame(o: f.at(h.u, h.sill), r: f.r, n: f.n), axes = f.axes
        switch h.kind {
        case .door, .gate, .window: break
        case .hearth: hearth(g, h)
        case .side: planked(g, h.half, h.spring - h.sill, -h.depth + 0.04)
        case .statue: figure(g.at(0, 0, -h.depth * 0.48), (h.top - h.sill) * 0.78, f.n)
            candle(g.at(-h.half * 0.62, 0, -0.08), 0.1)
            candle(g.at(h.half * 0.66, 0, -0.1), 0.15)
        case .candles:
            for (u, d, y) in [(Float(-0.55), Float(0.5), Float(0.12)), (-0.15, 0.35, 0.2), (0.25, 0.55, 0.15), (0.6, 0.4, 0.09)] { candle(g.at(u * h.half, 0, -d * h.depth), y) }
            soot.append(KeepSoot(at: g.at(0, 0.3, 0), strength: 0.5, reach: 0.5))
        case .books:
            var u = -h.half + 0.05
            var i = Int(h.u * 10)
            while u < h.half - 0.1 {
                let t = 0.03 + keepHash(i, 4, 3) * 0.035, y = 0.2 + keepHash(i, 5, 3) * 0.11
                paint.tint = [V(0.24, 0.05, 0.05), V(0.06, 0.12, 0.16), V(0.10, 0.14, 0.06), V(0.28, 0.17, 0.08), V(0.4, 0.31, 0.18)][abs(i) % 5]
                if keepHash(i, 8, 1) > 0.16 { paint.box(g.at(u + t / 2, y / 2, -0.15), V(t, y, 0.18), axes: axes, bevel: 0.004) }
                u += t + 0.003
                i += 1
            }
        case .jars:
            for i in 0..<3 { jar(g.at((Float(i) - 1) * h.half * 0.56, 0, -0.16), 0.8 + keepHash(i, Int(h.u * 9), 4) * 0.5, i + Int(abs(h.u))) }
        case .cask:
            let c = g.at(0, 0.62, -h.depth * 0.45)
            for s in [Float(-1), 1] { timber.box(g.at(0, 0.11, -h.depth * 0.45 + s * 0.24), V(1.3, 0.22, 0.12), axes: axes, bevel: 0.02, grain: true) }
            var rows: [[UInt32]] = []
            for (t, q) in [(Float(-0.42), Float(0.05)), (-0.42, 0.38), (-0.44, 0.4), (-0.2, 0.47), (0, 0.49), (0.2, 0.47), (0.44, 0.4), (0.42, 0.38), (0.42, 0.05)] {
                rows.append((0...24).map { let a = Float($0) / 12 * .pi; let m = f.r * cos(a) + up * sin(a); return timber.vertex(c + m * q + f.n * t, q < 0.39 ? f.n * (t < 0 ? -1 : 1) : m, P(a * 0.32, t / 3)) })
            }
            timber.stitch(rows)
            for t in [Float(-0.36), -0.16, 0.16, 0.36] { iron.tube((0...24).map { let a = Float($0) / 12 * .pi; return c + (f.r * cos(a) + up * sin(a)) * (0.505 - abs(t) * 0.17) + f.n * t }, 0.014, sides: 6, closed: true) }
            candle(g.at(0.72, 0, -0.12), 0.16)
            block(g, V(-h.half, 0, -h.depth), V(h.half, 1.4, 0))
        }
    }

    func candle(_ p: V, _ h: Float) {
        wax.lathe(p, [P(0.05, 0), P(0.032, 0.012), P(0.027, h), P(0.001, h + 0.004)], sides: 10)
        fire(p + up * (h - 0.004), 0.085, 0.17)
    }

    func jar(_ p: V, _ s: Float, _ kind: Int) {
        paint.tint = [V(0.42, 0.19, 0.10), V(0.20, 0.26, 0.17), V(0.52, 0.45, 0.33), V(0.12, 0.18, 0.22)][abs(kind) % 4]
        paint.lathe(p, [P(0.001, 0), P(0.055, 0), P(0.09, 0.07), P(0.095, 0.13), P(0.06, 0.2), P(0.045, 0.225), P(0.06, 0.245), P(0.045, 0.24), P(0.001, 0.2)].map { $0 * s }, sides: 14)
    }

    func figure(_ p: V, _ tall: Float, _ n: V) {
        let k = tall / 1.2, r = simd_cross(up, n)
        trim.box(p + up * 0.05, V(0.36, 0.1, 0.36) * k, bevel: 0.02)
        let b = p + up * 0.09
        trim.lathe(b, [P(0.17, 0), P(0.165, 0.06), P(0.135, 0.4), P(0.13, 0.62), P(0.165, 0.8), P(0.14, 0.88), P(0.06, 0.92), P(0.055, 0.95)].map { $0 * k }, sides: 16)
        trim.lathe(b + up * 0.94 * k, [P(0.05, 0), P(0.082, 0.05), P(0.092, 0.1), P(0.075, 0.16), P(0.03, 0.2), P(0.001, 0.205)].map { $0 * k }, sides: 14)
        for i in 0..<9 {
            let a = (Float(i) / 8 - 0.5) * 2.6
            let q = n * cos(a) + r * sin(a)
            trim.tube([b + q * 0.165 * k + up * 0.01, b + q * 0.137 * k + up * 0.4 * k, b + q * 0.128 * k + up * 0.62 * k], 0.013 * k, sides: 6)
        }
        for s in [Float(-1), 1] { trim.tube([b + (r * 0.15 * s + up * 0.8) * k, b + (r * 0.17 * s + n * 0.06 + up * 0.62) * k, b + (r * 0.03 * s + n * 0.17 + up * 0.6) * k], 0.04 * k, sides: 8) }
        trim.box(b + (n * 0.19 + up * 0.62) * k, V(abs(r.x) * 0.2 + abs(n.x) * 0.05, 0.15, abs(r.z) * 0.2 + abs(n.z) * 0.05) * k, bevel: 0.008)
    }

    func planked(_ f: KeepFrame, _ half: Float, _ spring: Float, _ d: Float) {
        let axes = f.axes, count = max(7, Int(half * 2 / 0.27)), w = half * 2 / Float(count)
        for i in 0..<count {
            let x = -half + (Float(i) + 0.5) * w
            let t = spring + max(0, half * half - x * x).squareRoot()
            timber.box(f.at(x, t / 2, d), V(w - 0.006, t, 0.07), axes: axes, bevel: 0.008, grain: true)
        }
        for y in [spring * 0.22, spring * 0.92] {
            iron.box(f.at(-half * 0.1, y, d + 0.045), V(half * 1.72, 0.07, 0.018), axes: axes, bevel: 0.006)
            for i in 0..<7 { iron.lathe(f.at(-half * 0.88 + Float(i) * half * 0.26, y, d + 0.05), [P(0.02, -0.014), P(0.02, 0.012), P(0.001, 0.02)], sides: 6) }
        }
        let c = f.at(half * 0.68, spring * 0.52, d + 0.075)
        iron.box(f.at(half * 0.68, spring * 0.52 + 0.06, d + 0.045), V(0.1, 0.16, 0.02), axes: axes, bevel: 0.006)
        iron.tube((0...16).map { let a = Float($0) / 8 * .pi; return c + f.r * cos(a) * 0.065 + up * sin(a) * 0.065 }, 0.01, sides: 6, closed: true)
    }

    func hearth(_ f: KeepFrame, _ h: KeepHole) {
        let axes = f.axes, w = h.half, mantel = h.top + 0.24
        soot.append(KeepSoot(at: f.at(0, 0.3, -h.depth), strength: 0.93, reach: 2.4))
        soot.append(KeepSoot(at: f.at(0, h.top - 0.2, 0.2), strength: 0.72, reach: 1.1))
        trim.box(f.at(0, 0.035, 0.3), V(w * 2 + 0.9, 0.07, 0.62), axes: axes, bevel: 0.02)
        for s in [Float(-1), 1] {
            trim.box(f.at(s * (w + 0.24), mantel / 2, 0.17), V(0.34, mantel, 0.36), axes: axes, bevel: 0.03)
            trim.box(f.at(s * (w + 0.24), mantel - 0.16, 0.26), V(0.38, 0.3, 0.5), axes: axes, bevel: 0.06)
            block(f, V(s > 0 ? w + 0.05 : -w - 0.42, 0, 0), V(s > 0 ? w + 0.42 : -w - 0.05, 2.4, 0.45))
        }
        trim.box(f.at(0, mantel + 0.06, 0.27), V(w * 2 + 1.05, 0.15, 0.56), axes: axes, bevel: 0.035)
        let lip = mantel + 0.13, peak = min(spec.height - 0.9, lip + 1.35)
        let a = f.at(-w - 0.38, lip, 0.46), b = f.at(w + 0.38, lip, 0.46), c = f.at(w * 0.55, peak, 0.06), d = f.at(-w * 0.55, peak, 0.06)
        let e = f.at(-w - 0.38, lip, 0), g = f.at(w + 0.38, lip, 0)
        func sheet(_ p: V, _ q: V, _ s: V, _ t: V, _ m: V) {
            wall.stitch((0...6).map { j in
                (0...8).map { i in
                    let u = Float(i) / 8, v = Float(j) / 6
                    let x = simd_mix(simd_mix(p, q, V(repeating: u)), simd_mix(t, s, V(repeating: u)), V(repeating: v))
                    return wall.vertex(x, m, wall.project(x, m), 0.9)
                }
            })
        }
        sheet(a, b, c, d, simd_normalize(f.n + up * 0.3))
        sheet(e, a, d, d, simd_normalize(-f.r + up * 0.5))
        sheet(b, g, c, c, simd_normalize(f.r + up * 0.5))
        trim.tint = V(repeating: 0.16)
        trim.box(f.at(0, h.spring * 0.4, 0.03 - h.depth), V(w * 1.2, h.spring * 0.72, 0.05), axes: axes, bevel: 0.03)
        trim.tint = V(1, 1, 1)
        let z = -h.depth * 0.42
        for s in [Float(-1), 1] {
            iron.beam(f.at(s * w * 0.5, 0.15, z - 0.2), f.at(s * w * 0.5, 0.15, 0.1), 0.03, 0.03, grain: false, bevel: 0.004)
            iron.tube([f.at(s * w * 0.5, 0, 0.1), f.at(s * w * 0.5, 0.36, 0.1), f.at(s * w * 0.42, 0.44, 0.1)], 0.016, sides: 6)
        }
        timber.tint = V(0.28, 0.24, 0.22)
        for (x, y, q, t) in [(Float(0), Float(0.21), Float(-0.1), Float(0.05)), (0.05, 0.21, 0.08, -0.08), (-0.04, 0.33, 0, 0.16), (0.08, 0.3, -0.13, -0.3)] {
            timber.tube([f.at(x - w * 0.62, y, z + q - t * 0.3), f.at(x + w * 0.62, y + t * 0.3, z + q + t * 0.3)], 0.062, sides: 9)
        }
        timber.tint = V(1, 1, 1)
        for i in 0..<26 {
            let x = (keepHash(i, 1, 9) - 0.5) * w * 1.3, q = (keepHash(i, 2, 9) - 0.5) * 0.36, s = 0.03 + keepHash(i, 3, 9) * 0.035
            (i % 3 == 0 ? iron : ember).lathe(f.at(x, 0.04, z + q), [P(s, 0), P(s, s * 0.6), P(0.001, s * 1.1)], sides: 6)
        }
        for i in 0..<6 {
            let t = Float(i) / 5 - 0.5
            fire(f.at(t * w * 1.05, 0.12 + keepHash(i, 6, 2) * 0.1, z + (i % 2 == 0 ? 0.08 : -0.06)), 0.34 + keepHash(i, 7, 2) * 0.14, (0.75 - abs(t) * 0.55) * min(1.15, h.top * 0.75))
        }
        lamp(f.at(0, 0.7, 0.85), 27, reach: 9, color: NSColor(srgbRed: 1, green: 0.70, blue: 0.42, alpha: 1), seed: Double(f.o.x + f.o.z))
        block(f, V(-w - 0.4, 0, -h.depth), V(w + 0.4, 2, 0.08))
        for (i, u) in [Float(-0.75), -0.3, 0.5, 0.82].enumerated() {
            if i % 2 == 0 { candle(f.at(u * w, mantel + 0.135, 0.3), 0.14) } else { jar(f.at(u * w, mantel + 0.135, 0.3), 0.9, i + Int(abs(f.o.x))) }
        }
    }

    func shelf(_ f: KeepFrame, _ y: Float, _ w: Float, _ kind: Int) {
        timber.box(f.at(0, y, 0.15), V(w, 0.045, 0.28), axes: f.axes, bevel: 0.01, grain: true)
        for s in [Float(-1), 1] { timber.beam(f.at(s * w * 0.38, y - 0.26, 0.03), f.at(s * w * 0.38, y - 0.02, 0.22), 0.05, 0.06, bevel: 0.01) }
        let count = Int(w / 0.24)
        for i in 0..<count {
            let x = (Float(i) + 0.5) / Float(count) * w - w / 2
            if kind == 0 { jar(f.at(x, y + 0.023, 0.15), 0.75 + keepHash(i, 3, 8) * 0.45, i * 7 / 3) }
            else {
                paint.tint = V(0.66, 0.57, 0.41) * (0.8 + keepHash(i, 1, 8) * 0.3)
                for q in 0..<3 { paint.tube([f.at(x + Float(q % 2) * 0.06 - 0.03, y + 0.05 + Float(q / 2) * 0.05, 0.03), f.at(x + Float(q % 2) * 0.06 - 0.03, y + 0.05 + Float(q / 2) * 0.05, 0.29)], 0.026, sides: 8) }
            }
        }
    }

    func trophy(_ f: KeepFrame, _ y: Float) {
        for s in [Float(-1), 1] {
            timber.tube([f.at(-s * 0.85, y - 0.62, 0.07 + s * 0.012), f.at(s * 0.85, y + 0.62, 0.07 + s * 0.012)], 0.017, sides: 7)
            let t = simd_normalize(f.r * s * 0.85 + up * 0.62), tip = f.at(s * 0.85, y + 0.62, 0.07)
            iron.beam(tip, tip + t * 0.16, 0.055, 0.012, grain: false, bevel: 0.005)
            iron.beam(tip + t * 0.15, tip + t * 0.26, 0.028, 0.01, grain: false, bevel: 0.004)
            iron.tube([f.at(s * 0.4, y - 0.1, 0), f.at(s * 0.4, y - 0.1, 0.12)], 0.012, sides: 6)
        }
        var rows: [[UInt32]] = []
        for (i, q) in [Float(0.001), 0.1, 0.105, 0.24, 0.245, 0.33].enumerated() {
            paint.tint = [V(0.5, 0.36, 0.14), V(0.5, 0.36, 0.14), V(0.12, 0.2, 0.26), V(0.12, 0.2, 0.26), V(0.46, 0.43, 0.38), V(0.46, 0.43, 0.38)][i]
            rows.append((0...28).map { let a = Float($0) / 14 * .pi; let m = f.r * cos(a) + up * sin(a); return paint.vertex(f.at(0, y, 0.2 - q * q * 0.9) + m * q, simd_normalize(f.n + m * q * 1.6), P(0, 0)) })
        }
        paint.stitch(rows)
        iron.tube((0...28).map { let a = Float($0) / 14 * .pi; return f.at(0, y, 0.1) + (f.r * cos(a) + up * sin(a)) * 0.335 }, 0.014, sides: 6, closed: true)
        iron.lathe(f.at(0, y, 0.2), [P(0.06, -0.03), P(0.05, 0.02), P(0.001, 0.04)], sides: 10)
    }

    func pegs(_ f: KeepFrame, _ y: Float, _ w: Float) {
        timber.box(f.at(0, y, 0.03), V(w, 0.12, 0.05), axes: f.axes, bevel: 0.01, grain: true)
        let count = Int(w / 0.3)
        for i in 0..<count {
            let x = (Float(i) + 0.5) / Float(count) * w - w / 2
            timber.tube([f.at(x, y, 0.04), f.at(x, y + 0.03, 0.15)], 0.014, sides: 7)
            if i % 3 == 1 { continue }
            paint.tint = [V(0.19, 0.05, 0.05), V(0.10, 0.14, 0.12), V(0.22, 0.17, 0.11), V(0.08, 0.11, 0.17)][i % 4]
            let long = 0.8 + keepHash(i, 2, 6) * 0.35
            paint.stitch((0...8).map { j in
                let t = Float(j) / 8
                return (0...14).map { k in
                    let a = Float(k) / 14 * .pi, fold = 1 + sin(a * 9 + t) * 0.12 * t
                    let q = (0.03 + 0.11 * t.squareRoot()) * fold
                    let m = f.r * cos(a) + f.n * sin(a)
                    return paint.vertex(f.at(x, y + 0.03 - t * long, 0.03) + f.r * cos(a) * q + f.n * sin(a) * q * 0.8, m, P(0, 0))
                }
            })
        }
    }

    func panelling(_ k: Int, _ skip: [(Float, Float)]) {
        let f = frame(k), half = side(k).3 / 2, high: Float = 2.15
        var spans: [(Float, Float)] = []
        var cursor = -half
        for (a, b) in skip.sorted(by: { $0.0 < $1.0 }) { if a - cursor > 0.3 { spans.append((cursor, a)) }; cursor = max(cursor, b) }
        if half - cursor > 0.3 { spans.append((cursor, half)) }
        for (a, b) in spans {
            let count = max(1, Int(((b - a) / 0.62).rounded())), w = (b - a) / Float(count)
            timber.tint = V(0.72, 0.66, 0.62)
            for i in 0..<count {
                let x = a + (Float(i) + 0.5) * w
                timber.box(f.at(x, high / 2, 0.02), V(w, high, 0.04), axes: f.axes, bevel: 0.003, grain: true)
                timber.box(f.at(x, 0.62, 0.05), V(w - 0.2, 0.72, 0.035), axes: f.axes, bevel: 0.02, grain: true)
                timber.box(f.at(x, 1.55, 0.05), V(w - 0.2, 0.84, 0.035), axes: f.axes, bevel: 0.02, grain: true)
            }
            timber.tint = V(0.9, 0.82, 0.75)
            for i in 0...count { timber.box(f.at(min(b - 0.045, max(a + 0.045, a + Float(i) * w)), high / 2, 0.055), V(0.09, high, 0.05), axes: f.axes, bevel: 0.01, grain: true) }
            for (y, h, d) in [(Float(0.14), Float(0.26), Float(0.09)), (1.05, 0.1, 0.075), (high - 0.05, 0.12, 0.08), (high + 0.04, 0.07, 0.16)] { timber.box(f.at((a + b) / 2, y, d / 2), V(b - a, h, d), axes: f.axes, bevel: 0.015, grain: true) }
        }
        timber.tint = V(1, 1, 1)
    }

    func studs(_ k: Int, _ holes: [(Float, Float)]) {
        let f = frame(k), width = side(k).3, count = Int(width / 1.7)
        func free(_ u: Float, _ q: Float) -> Bool { !holes.contains { u + q > $0.0 && u - q < $0.1 } }
        timber.tint = V(0.62, 0.55, 0.5)
        for i in 0...count {
            let u = (Float(i) / Float(count) - 0.5) * (width - 0.24)
            if free(u, 0.12) { timber.beam(f.at(u, 0, 0.03), f.at(u, spec.height - 0.2, 0.03), abs(f.r.z) * 0.2 + abs(f.r.x) * 0.12, abs(f.r.x) * 0.2 + abs(f.r.z) * 0.12, bevel: 0.015) }
            let v = u + (width - 0.24) / Float(count)
            if i < count && free((u + v) / 2, (v - u) / 2) {
                for y in [Float(2.55), 4.1] { timber.beam(f.at(u, y, 0.025), f.at(v, y, 0.025), 0.1, 0.17, bevel: 0.015) }
                if i % 2 == 0 { timber.beam(f.at(u, 2.6, 0.02), f.at(v, 4.05, 0.02), 0.09, 0.14, bevel: 0.015) } else { timber.beam(f.at(v, 2.6, 0.02), f.at(u, 4.05, 0.02), 0.09, 0.14, bevel: 0.015) }
            }
        }
        timber.tint = V(1, 1, 1)
    }

    func grate(_ p: V, _ size: Float) {
        paint.tint = V(repeating: 0.008)
        paint.quad(p + V(-size, 0.006, -size), p + V(size, 0.006, -size), p + V(size, 0.006, size), p + V(-size, 0.006, size), up)
        for i in 0...8 { let x = (Float(i) / 4 - 1) * size; iron.beam(p + V(x, 0.012, -size), p + V(x, 0.012, size), 0.03, 0.022, grain: false, bevel: 0.006) }
        for i in 0...3 { let z = (Float(i) / 1.5 - 1) * size; iron.beam(p + V(-size, 0.014, z), p + V(size, 0.014, z), 0.04, 0.028, grain: false, bevel: 0.006) }
        for s in [Float(-1), 1] {
            trim.beam(p + V(-size - 0.18, 0.005, s * (size + 0.09)), p + V(size + 0.18, 0.005, s * (size + 0.09)), 0.17, 0.03, grain: false, bevel: 0.008)
            trim.beam(p + V(s * (size + 0.09), 0.005, -size), p + V(s * (size + 0.09), 0.005, size), 0.17, 0.03, grain: false, bevel: 0.008)
        }
    }

    func puddle(_ p: V, _ size: Float, _ seed: Int) {
        let c = wet.vertex(p + up * 0.007, up, P(0, 0))
        let ring = (0...28).map { k -> UInt32 in
            let a = Float(k % 28) / 14 * .pi
            let q = size * (0.62 + 0.5 * keepSwell(V(cos(a) * 1.4 + Float(seed), sin(a) * 1.4, 3)))
            return wet.vertex(p + V(cos(a) * q, 0.007, sin(a) * q * 0.7), up, P(0, 0))
        }
        for k in 1..<ring.count { wet.triangle(c, ring[k - 1], ring[k]) }
    }

    func star(_ p: V, _ size: Float) {
        for (k, tone) in [(0, V(0.20, 0.17, 0.15)), (1, V(0.46, 0.33, 0.17))] {
            paint.tint = tone
            for i in 0..<8 where i % 2 == k {
                let a = Float(i) / 4 * .pi, b = a + .pi / 8, c = a - .pi / 8
                let q = k == 0 ? size : size * 0.72
                let tip = p + V(cos(a) * q, 0.008, sin(a) * q)
                paint.quad(p + up * 0.008, p + V(cos(b) * q * 0.3, 0.008, sin(b) * q * 0.3), tip, p + V(cos(c) * q * 0.3, 0.008, sin(c) * q * 0.3), up)
            }
        }
        paint.tint = V(0.30, 0.22, 0.14)
        for (a, b) in [(size * 1.02, size * 1.1), (size * 1.16, size * 1.19)] {
            paint.stitch([a, b].map { q in (0...48).map { let t = Float($0) / 24 * .pi; return paint.vertex(p + V(cos(t) * q, 0.008, sin(t) * q), up, P(0, 0)) } })
        }
    }

    func column(_ p: V, _ h: Float) {
        trim.box(p + up * 0.1, V(0.72, 0.2, 0.72), bevel: 0.03)
        trim.lathe(p, [P(0.35, 0.2), P(0.36, 0.27), P(0.29, 0.33), P(0.31, 0.39), P(0.245, 0.46), P(0.225, h * 0.5), P(0.215, h - 0.62), P(0.25, h - 0.6), P(0.24, h - 0.54), P(0.22, h - 0.52), P(0.27, h - 0.34), P(0.38, h - 0.16)], sides: 28)
        for k in 0..<12 {
            let a = Float(k) / 6 * .pi, q = V(cos(a), 0, sin(a))
            trim.tube([p + q * 0.23 + up * (h - 0.5), p + q * 0.28 + up * (h - 0.33), p + q * 0.38 + up * (h - 0.21), p + q * 0.41 + up * (h - 0.27)], 0.03, sides: 6)
        }
        trim.box(p + up * (h - 0.08), V(0.84, 0.17, 0.84), bevel: 0.035)
        let c = p + V(spec.x, spec.base, spec.z)
        solids.append(KeepBlock(low: c - V(0.34, 0, 0.34), high: c + V(0.34, h, 0.34)))
    }

    func brazier(_ p: V) {
        for k in 0..<3 {
            let a = Float(k) / 1.5 * .pi, q = V(cos(a), 0, sin(a))
            iron.tube([p + q * 0.36, p + q * 0.2 + up * 0.36, p + q * 0.31 + up * 0.72], 0.018, sides: 6)
        }
        iron.lathe(p, [P(0.001, 0.52), P(0.2, 0.55), P(0.33, 0.7), P(0.37, 0.8), P(0.34, 0.8), P(0.3, 0.71), P(0.001, 0.68)], sides: 20)
        for i in 0..<22 {
            let a = keepHash(i, 1, 4) * 6.28, q = keepHash(i, 2, 4) * 0.25
            (i % 4 == 0 ? iron : ember).lathe(p + V(cos(a) * q, 0.71, sin(a) * q), [P(0.05, 0), P(0.045, 0.04), P(0.001, 0.07)], sides: 6)
        }
        for i in 0..<4 { let a = Float(i) * 1.7; fire(p + V(cos(a) * 0.12, 0.72, sin(a) * 0.12), 0.3, 0.42 + keepHash(i, 3, 4) * 0.2) }
        lamp(p + up * 1.25, 26, reach: 8, color: NSColor(srgbRed: 1, green: 0.68, blue: 0.40, alpha: 1), seed: Double(p.x))
        let c = p + V(spec.x, spec.base, spec.z)
        solids.append(KeepBlock(low: c - V(0.34, 0, 0.34), high: c + V(0.34, 1, 0.34)))
    }

    func hung(_ p: V, _ long: Float, _ kind: Int) {
        let e = p - up * long
        iron.tube([p, e], 0.007, sides: 5)
        switch kind % 3 {
        case 0:
            iron.lathe(e, [P(0.001, -0.3), P(0.1, -0.29), P(0.15, -0.2), P(0.14, -0.1), P(0.155, -0.09), P(0.13, -0.1), P(0.12, -0.2), P(0.001, -0.26)], sides: 16)
            iron.tube((0...10).map { let a = Float($0) / 10 * .pi; return e + V(cos(a) * 0.14, -0.1 + sin(a) * 0.1, 0) }, 0.007, sides: 5)
        case 1:
            paint.tint = V(0.33, 0.13, 0.08)
            paint.lathe(e, [P(0.001, -0.44), P(0.07, -0.42), P(0.11, -0.32), P(0.09, -0.18), P(0.035, -0.06), P(0.025, 0), P(0.001, 0.01)], sides: 14)
        default:
            paint.tint = V(0.66, 0.60, 0.48)
            for i in 0..<9 { let a = Float(i) * 2.2; paint.lathe(e + V(cos(a) * 0.04, -0.06 - Float(i) * 0.042, sin(a) * 0.04), [P(0.001, -0.04), P(0.033, -0.02), P(0.03, 0.01), P(0.001, 0.04)], sides: 8) }
        }
    }

    func seat(_ f: KeepFrame) {
        trim.box(f.at(0, 0.22, 0.24), V(1.9, 0.44, 0.44), axes: f.axes, bevel: 0.03)
        trim.box(f.at(0, 0.47, 0.25), V(2.05, 0.08, 0.52), axes: f.axes, bevel: 0.03)
        paint.tint = V(0.24, 0.06, 0.06)
        for s in [Float(-1), 1] { paint.box(f.at(s * 0.46, 0.545, 0.25), V(0.84, 0.08, 0.42), axes: f.axes, bevel: 0.035) }
        block(f, V(-1.03, 0, 0), V(1.03, 0.6, 0.5))
    }

    func window(_ k: Int, _ shift: Float = 0, y: Float, width w: Float, height h: Float, lit: Bool = true) {
        let (middle, r, n, _) = side(k)
        let o = middle + r * shift
        let axes = simd_float3x3(r, up, n)
        func at(_ u: Float, _ v: Float, _ d: Float) -> V { o + r * u + up * (y + v) + n * d }
        let spring = h - w / 2, pane: Float = -3.2
        var edge = [P(w / 2, 0)]
        for i in 0...10 { let a = Float(i) / 20 * .pi; edge.append(P(cos(a) * w / 2, spring + sin(a) * w / 2)) }
        for i in 1..<edge.count {
            let a = edge[i - 1], b = edge[i]
            func uv(_ x: Float, _ y: Float) -> P { P(x / w + 0.5, 1 - y / h) }
            glass.quad(at(-a.x, a.y, pane), at(a.x, a.y, pane), at(b.x, b.y, pane), at(-b.x, b.y, pane), n, uv: [uv(-a.x, a.y), uv(a.x, a.y), uv(b.x, b.y), uv(-b.x, b.y)])
        }
        let bars = w > 2 ? 3 : 1
        for i in 1...bars {
            let x = -w / 2 + w * Float(i) / Float(bars + 1)
            trim.beam(at(x, 0, pane + 0.05), at(x, spring + max(0, w * w / 4 - x * x).squareRoot(), pane + 0.05), 0.09, 0.1, grain: false)
        }
        for v in stride(from: spring / 3, to: spring + 0.1, by: spring / 3) { iron.beam(at(-w / 2, v, pane + 0.03), at(w / 2, v, pane + 0.03), 0.03, 0.03, grain: false, bevel: 0.004) }
        _ = axes
        let reach: Float = min(6, (k % 2 == 0 ? spec.d : spec.w) * 0.62)
        for i in 0..<5 {
            let x = (Float(i) / 4 - 0.5) * w * 0.72
            let a = at(x - 0.35, spring, 0.12), b = at(x + 0.35, spring * 0.45, 0.12)
            let go = n * reach + up * (-(y + spring * 0.45)) + r * (x * 0.4)
            shaft.quad(a, b, b + go, a + go, up, uv: [P(0, 0), P(1, 0), P(1, 1), P(0, 1)])
        }
        guard lit else { return }
        let l = SCNLight()
        l.type = .spot
        l.color = NSColor(srgbRed: 0.42, green: 0.62, blue: 1, alpha: 1)
        l.intensity = 165
        l.spotInnerAngle = 25
        l.spotOuterAngle = 78
        l.attenuationStartDistance = 1
        l.attenuationEndDistance = 15
        l.attenuationFalloffExponent = 1.4
        let light = SCNNode()
        light.light = l
        light.simdPosition = at(0, h * 0.6, 0.3)
        light.simdLook(at: at(0, h * 0.6, 0.3) + n * reach - up * (y + h * 0.6), up: up, localFront: V(0, 0, -1))
        node.addChildNode(light)
    }

    func paving() {
        func place(_ x: Float, _ z: Float) -> Float { 0.55 + 0.45 * smooth(0, 1.2, min(spec.w / 2 - abs(x), spec.d / 2 - abs(z))) }
        if style.paving == 2 {
            let nx = Int(spec.w / 0.62), nz = Int(spec.d / 0.62), w = spec.w / Float(nx), d = spec.d / Float(nz)
            floor.scale = 3
            for i in 0..<nx {
                for j in 0..<nz {
                    let a = Float(i) * w - spec.w / 2, b = Float(j) * d - spec.d / 2
                    let tone = (i + j) % 2 == 0 ? V(1, 0.98, 0.94) : V(0.27, 0.29, 0.33)
                    floor.tint = tone * (0.86 + keepHash(i, j, 41) * 0.24)
                    let shift = P(keepHash(i, j, 42), keepHash(j, i, 43)), g: Float = 0.004
                    let q = [P(a + g, b + g), P(a + w - g, b + g), P(a + w - g, b + d - g), P(a + g, b + d - g)]
                    floor.quad(V(q[0].x, 0, q[0].y), V(q[1].x, 0, q[1].y), V(q[2].x, 0, q[2].y), V(q[3].x, 0, q[3].y), up, uv: q.map { P($0.x - a, $0.y - b) / 5 + shift }, shade: q.map { place($0.x, $0.y) })
                }
            }
            floor.tint = V(repeating: 0.2)
            floor.quad(V(-spec.w / 2, -0.004, -spec.d / 2), V(spec.w / 2, -0.004, -spec.d / 2), V(spec.w / 2, -0.004, spec.d / 2), V(-spec.w / 2, -0.004, spec.d / 2), up)
            floor.tint = V(1, 1, 1)
            return
        }
        floor.scale = finish.scanned ? (style.paving == 1 ? 3 : 4) : style.paving == 1 ? 2.6 : style.paving == 3 ? 3.4 : 4
        func lines(_ size: Float, _ cuts: [Float]) -> [Float] {
            let n = Int(size / (spec.w > 20 ? 0.5 : 0.25))
            let even = (0...n).map { (Float($0) / Float(n) - 0.5) * size }.filter { e in !cuts.contains { abs($0 - e) < 0.08 && abs(abs($0) - size / 2) > 0.01 } }
            return (even + cuts.filter { abs(abs($0) - size / 2) > 0.01 }).sorted()
        }
        let xs = lines(spec.w, void.map { [$0.low.x, $0.high.x] } ?? []), zs = lines(spec.d, void.map { [$0.low.y, $0.high.y] } ?? [])
        let rows = zs.map { z in
            xs.map { x in
                let worn = 1 + 0.14 * max(exp(-x * x), exp(-z * z))
                return floor.vertex(V(x, 0, z), up, P(x, z) / floor.scale, place(x, z) * worn)
            }
        }
        for j in 1..<zs.count {
            for i in 1..<xs.count where !(void?.holds((xs[i] + xs[i - 1]) / 2, (zs[j] + zs[j - 1]) / 2) ?? false) {
                floor.triangle(rows[j - 1][i - 1], rows[j - 1][i], rows[j][i])
                floor.triangle(rows[j - 1][i - 1], rows[j][i], rows[j][i - 1])
            }
        }
    }

    func vault(spring: Float, rise: Float, nx: Int, nz: Int) {
        let bx = spec.w / Float(nx), bz = spec.d / Float(nz), steps = nx * nz > 3 ? 14 : 24
        func height(_ s: Float, _ t: Float) -> Float { spring + rise * max(max(0, 1 - s * s).squareRoot(), max(0, 1 - t * t).squareRoot()) }
        for i in 0..<nx {
            for j in 0..<nz {
                let c = V((Float(i) + 0.5) * bx - spec.w / 2, 0, (Float(j) + 0.5) * bz - spec.d / 2)
                func g(_ k: Int) -> Float { k == 0 ? -1 : k == steps ? 1 : sin((Float(k) / Float(steps) - 0.5) * .pi) }
                func point(_ s: Float, _ t: Float) -> V { c + V(s * bx / 2, height(s, t), t * bz / 2) }
                func emit(_ q: [P]) {
                    let m = (q[0] + q[1] + q[2]) / 3
                    let inX = abs(m.x) < abs(m.y)
                    let id = q.map { p -> UInt32 in
                        let v = inX ? p.x : p.y
                        let half = (inX ? bx : bz) / 2
                        let y = max(0, 1 - v * v).squareRoot()
                        let n = simd_normalize(V(inX ? -v / half : 0, -y / rise, inX ? 0 : -v / half))
                        let w = point(p.x, p.y)
                        return wall.vertex(w, n, P(inX ? w.z : w.x, asin(max(-1, min(1, v))) * (half + rise) / 2) / wall.scale, 0.6 + 0.35 * y)
                    }
                    wall.triangle(id[0], id[1], id[2])
                }
                for a in 0..<steps {
                    for b in 0..<steps {
                        let p = P(g(a), g(b)), q = P(g(a + 1), g(b)), r = P(g(a + 1), g(b + 1)), s = P(g(a), g(b + 1))
                        if (a < steps / 2) == (b < steps / 2) { emit([p, q, r]); emit([p, r, s]) } else { emit([p, q, s]); emit([q, r, s]) }
                    }
                }
                for f in [Float(-1), 1] {
                    trim.tube((0...30).map { let s = sin((Float($0) / 30 - 0.5) * .pi); return point(s, s * f) - up * 0.03 }, 0.115)
                    if j == 0 || f > 0 { trim.tube((0...30).map { let s = sin((Float($0) / 30 - 0.5) * .pi); return point(s, f) - up * 0.02 }, 0.13) }
                    if i == 0 || f > 0 { trim.tube((0...30).map { let s = sin((Float($0) / 30 - 0.5) * .pi); return point(f, s) - up * 0.02 }, 0.13) }
                }
                let key = c + V(0, spring + rise - 0.1, 0)
                trim.lathe(key, [P(0.001, -0.17), P(0.12, -0.16), P(0.17, -0.09), P(0.26, -0.06), P(0.3, 0.02), P(0.24, 0.12)])
                for k in 0..<8 {
                    let a = Float(k) / 4 * .pi
                    trim.lathe(key + V(cos(a) * 0.19, 0, sin(a) * 0.19), [P(0.001, -0.15), P(0.05, -0.12), P(0.065, -0.07), P(0.04, 0)], sides: 8)
                }
                for x in [Float(-1), 1] {
                    for z in [Float(-1), 1] {
                        let foot = c + V(x * bx / 2, spring, z * bz / 2)
                        if abs(abs(foot.x) - spec.w / 2) > 0.1 && abs(abs(foot.z) - spec.d / 2) > 0.1 { continue }
                        trim.lathe(foot, [P(0.03, -0.72), P(0.1, -0.62), P(0.13, -0.46), P(0.1, -0.42), P(0.2, -0.2), P(0.3, -0.1), P(0.32, 0.02), P(0.36, 0.05), P(0.36, 0.12), P(0.01, 0.13)])
                    }
                }
            }
        }
    }

    func joists(_ y: Float) {
        let count = Int(spec.d / 0.75)
        timber.quad(V(-spec.w / 2, y, -spec.d / 2), V(spec.w / 2, y, -spec.d / 2), V(spec.w / 2, y, spec.d / 2), V(-spec.w / 2, y, spec.d / 2), -up, shade: [0.7, 0.7, 0.7, 0.7])
        for i in 0..<count {
            let z = (Float(i) + 0.5) / Float(count) * spec.d - spec.d / 2
            timber.beam(V(-spec.w / 2, y - 0.12, z), V(spec.w / 2, y - 0.12, z), 0.17, 0.24)
        }
        for s in [Float(-1), 1] {
            let x = s * spec.w * 0.24
            timber.beam(V(x, y - 0.42, -spec.d / 2), V(x, y - 0.42, spec.d / 2), 0.36, 0.4, bevel: 0.04)
            for e in [Float(-1), 1] {
                let z = e * spec.d / 2
                trim.box(V(x, y - 0.79, z - e * 0.2), V(0.44, 0.34, 0.42), bevel: 0.06)
                timber.beam(V(x, y - 1.7, z - e * 0.1), V(x, y - 0.6, z - e * 1.2), 0.2, 0.2)
            }
        }
    }

    func banner(_ at: V, _ n: V, _ w: Float, _ h: Float) {
        let r = simd_cross(up, n)
        timber.beam(at - r * (w / 2 + 0.12) + n * 0.1, at + r * (w / 2 + 0.12) + n * 0.1, 0.05, 0.05)
        var rows: [[UInt32]] = []
        for j in 0...20 {
            rows.append((0...20).map { i in
                let u = Float(i) / 20, v = Float(j) / 20
                let a = u * 19 + at.z
                let d = 0.1 + sin(a) * 0.03 * v
                let tail = j == 20 ? abs(u - 0.5) * -0.5 : 0
                let slope = cos(a) * 0.03 * v * 19 / w
                return cloth.vertex(at + r * ((u - 0.5) * w) - up * (v * h + tail * -0.6) + n * d, simd_normalize(n - r * slope), P(u, v))
            })
        }
        cloth.stitch(rows)
    }
}

final class Interior {
    struct Opening {
        let name: String
        let room: String
        let at: SIMD3<Float>
        let out: SIMD3<Float>
        let width: Float
        let height: Float
        var gate: Int? = nil
        let wall: Int
        var lit = true
    }

    static let origin = SIMD3<Float>(0, 10, -71)

    static let openings: [Opening] = [
        Opening(name: "Keep door", room: "Great Hall", at: SIMD3(0, 12.1, -58), out: SIMD3(0, 0, 1), width: 4, height: 4.2, gate: 8, wall: 7, lit: false),
        Opening(name: "Keep stair", room: "Keep Stair", at: SIMD3(-8, 14.1, -86), out: SIMD3(0, 0, -1), width: 2, height: 3, gate: 9, wall: 9, lit: false),
        Opening(name: "Armory window", room: "Armory", at: SIMD3(-20, 13.25, -64.5), out: SIMD3(-1, 0, 0), width: 1.15, height: 2.2, wall: 8),
        Opening(name: "Kitchen window", room: "Kitchen", at: SIMD3(-20, 13.25, -71.1), out: SIMD3(-1, 0, 0), width: 1.15, height: 2.2, wall: 8),
        Opening(name: "Barracks window", room: "Barracks", at: SIMD3(20, 13.25, -64.5), out: SIMD3(1, 0, 0), width: 1.15, height: 2.2, wall: 10),
        Opening(name: "Library window", room: "Library", at: SIMD3(-20, 19.45, -64.5), out: SIMD3(-1, 0, 0), width: 1.15, height: 2.2, wall: 8),
        Opening(name: "Map Room window", room: "Map Room", at: SIMD3(-20, 19.45, -74), out: SIMD3(-1, 0, 0), width: 1.15, height: 2.2, wall: 8),
        Opening(name: "Chapel window", room: "Chapel", at: SIMD3(13, 20.4, -58), out: SIMD3(0, 0, 1), width: 2.4, height: 3.6, wall: 7),
        Opening(name: "Landing window", room: "Stair Landing", at: SIMD3(20, 19.8, -74), out: SIMD3(1, 0, 0), width: 1.6, height: 2.4, wall: 10)
    ]

    let scene = SCNScene()
    let eye = SCNNode()
    let root = SCNNode()
    private(set) var room = "Great Hall"
    var rooms: [String] { specs.map(\.name) }
    var visibleRooms: [String] { specs.indices.filter { !chambers[$0].isHidden }.map { specs[$0].name } }

    private let specs: [KeepSpec]
    private let passages: [KeepPassage]
    private let shafts = [(4, 9), (4, 12)]
    private var floors: [KeepFloor] = []
    private var blocks: [KeepBlock] = []
    private var grids: [KeepGrid?] = []
    private var shadows: [[SCNLight]] = []
    private var flickers: [[KeepFlicker]] = []
    private var ambients: [[(SCNLight, CGFloat)]] = []
    private var clock = 0.0
    private var level = CGFloat(1)
    private var chambers: [SCNNode] = []
    private var tunnels: [SCNNode] = []
    private var small: [[SCNNode]] = []
    private var large: [[SCNNode]] = []
    private var fine: [Bool] = []
    private var coarse: [Bool] = []
    private var doors: [Int: SCNNode] = [:]
    private var panes: [SCNNode] = []
    private var place = P(0, 8.5)
    private var ground: Float = 0
    private var shown: Float = 0
    private var velocity = P(0, 0)
    private var yaw: Float = 0
    private var pitch: Float = 0
    private var active = -1
    private let radius: Float = 0.3

    init() {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer {
            SCNTransaction.commit()
            SCNTransaction.flush()
        }
        let storey: Float = 6.2
        specs = [
            KeepSpec(name: "Great Hall", x: 0, z: 2, w: 14, d: 18, height: 11, base: 0, ceiling: 3),
            KeepSpec(name: "Armory", x: -13, z: 6.5, w: 10, d: 9, height: 5.8, base: 0, ceiling: 0),
            KeepSpec(name: "Kitchen", x: -13, z: -3, w: 10, d: 8, height: 5, base: 0, ceiling: 2),
            KeepSpec(name: "Barracks", x: 13, z: 6.5, w: 10, d: 9, height: 5, base: 0, ceiling: 2),
            KeepSpec(name: "Grand Stair", x: 13, z: -3, w: 10, d: 8, height: 6.2, base: 0, ceiling: 5),
            KeepSpec(name: "North Passage", x: 0, z: -9.5, w: 36, d: 3, height: 3.6, base: 0, ceiling: 6),
            KeepSpec(name: "Library", x: -13, z: 6.5, w: 10, d: 9, height: 5.8, base: storey, ceiling: 0),
            KeepSpec(name: "Map Room", x: -13, z: -3, w: 10, d: 8, height: 5, base: storey, ceiling: 2),
            KeepSpec(name: "Chapel", x: 13, z: 6.5, w: 10, d: 9, height: 6.8, base: storey, ceiling: 1),
            KeepSpec(name: "Stair Landing", x: 13, z: -3, w: 10, d: 8, height: 5, base: storey, ceiling: 2),
            KeepSpec(name: "Upper Gallery", x: 0, z: -9.5, w: 36, d: 3, height: 3.6, base: storey, ceiling: 6),
            KeepSpec(name: "Cellar", x: 10.75, z: -3, w: 5.5, d: 8, height: 4.4, base: -5, ceiling: 4),
            KeepSpec(name: "Cellar Stair", x: 16.25, z: -3, w: 3.5, d: 8, height: 5, base: -5, ceiling: 7),
            KeepSpec(name: "Keep Stair", x: -8, z: -13, w: 2, d: 4, height: 5.7, base: 0, ceiling: 8)
        ]
        passages = [
            KeepPassage(a: 0, b: 1, alongX: true, x: -7.5, z: 6.5),
            KeepPassage(a: 0, b: 2, alongX: true, x: -7.5, z: -3),
            KeepPassage(a: 0, b: 3, alongX: true, x: 7.5, z: 6.5),
            KeepPassage(a: 0, b: 4, alongX: true, x: 7.5, z: -3),
            KeepPassage(a: 0, b: 5, alongX: false, x: 0, z: -7.5),
            KeepPassage(a: 2, b: 5, alongX: false, x: -13, z: -7.5, spring: 1.9),
            KeepPassage(a: 4, b: 5, alongX: false, x: 13, z: -7.5, spring: 1.9),
            KeepPassage(a: 1, b: 2, alongX: false, x: -13, z: 1.5),
            KeepPassage(a: 3, b: 4, alongX: false, x: 13, z: 1.5),
            KeepPassage(a: 6, b: 7, alongX: false, x: -13, z: 1.5, base: storey),
            KeepPassage(a: 7, b: 10, alongX: false, x: -13, z: -7.5, spring: 1.9, base: storey),
            KeepPassage(a: 9, b: 10, alongX: false, x: 13, z: -7.5, half: 0.8, spring: 2.0, base: storey),
            KeepPassage(a: 8, b: 9, alongX: false, x: 13, z: 1.5, half: 0.8, spring: 2.0, base: storey),
            KeepPassage(a: 11, b: 12, alongX: true, x: 14, z: -5.4, half: 0.8, spring: 1.6, base: -5),
            KeepPassage(a: 5, b: 13, alongX: false, x: -8, z: -11, half: 1, base: 0)
        ]
        root.name = "Keep Interior"
        let finish = KeepFinish.shared
        lay()
        for i in specs.indices { build(i, finish) }
        for i in passages.indices { bore(i, finish) }
        root.enumerateHierarchy { n, _ in if n.name == "glass" { panes.append(n) } }
        fine = Array(repeating: true, count: specs.count)
        coarse = fine
        scene.rootNode.addChildNode(root)
        light()
        placeEye()
        reveal()
    }

    func enter(_ name: String) {
        guard let s = specs.first(where: { $0.name == name }) else { return }
        place = P(s.x, s.z)
        ground = s.base
        shown = ground
        velocity = .zero
        reveal()
        placeEye()
    }

    func look(dx: Double, dy: Double) {
        yaw = remainder(yaw - Float(dx) * 0.0024, 2 * .pi)
        pitch = max(-1.4, min(1.4, pitch - Float(dy) * 0.0024))
        eye.simdEulerAngles = V(pitch, yaw, 0)
        reveal()
    }

    func walk(forward: Double, right: Double, dt: Double) {
        let step = Float(max(0, min(0.1, dt)))
        guard step > 0 else { return }
        var wish = P(Float(max(-1, min(1, right))), Float(max(-1, min(1, forward))))
        let size = simd_length(wish)
        if size > 1 { wish /= size }
        let goal = P(cos(yaw) * wish.x - sin(yaw) * wish.y, -sin(yaw) * wish.x - cos(yaw) * wish.y) * 3.4
        velocity += (goal - velocity) * (1 - exp(-step * 5))
        if simd_length(velocity) < 0.01 && size == 0 { velocity = .zero }
        let travel = velocity * step
        let parts = max(1, Int(ceil(simd_length(travel) / 0.06)))
        for _ in 0..<parts {
            let d = travel / Float(parts)
            for move in [P(d.x, 0), P(0, d.y)] where simd_length_squared(move) > 0 {
                let next = place + move
                if let y = open(next) {
                    place = next
                    ground = y
                } else if move.x != 0 { velocity.x = 0 } else { velocity.y = 0 }
            }
        }
        shown += (ground - shown) * (1 - exp(-step * 13))
        reveal()
        placeEye()
        burn(Double(step))
    }

    func setGate(_ id: Int, open: Bool) { doors[id]?.isHidden = open }

    func embed(in world: SCNNode) {
        root.simdPosition = Self.origin
        root.isHidden = true
        for n in panes { n.isHidden = true }
        world.addChildNode(root)
    }

    func expose(from p: SIMD3<Float>, through list: [Opening], pixels: Float, inside: Bool) {
        let q = p - Self.origin, at = P(q.x, q.z)
        var seen = Set<Int>(), ways = Set<Int>()
        if inside, let i = specs.firstIndex(where: { $0.holds(at, q.y - 1.75, -0.6) }) { spread(i, at, 0, -4, 4, 0, &seen, &ways) }
        for o in list {
            guard let i = specs.firstIndex(where: { $0.name == o.room }) else { continue }
            let c = o.at - Self.origin, side = V(-o.out.z, 0, o.out.x) * o.width / 2
            let facing = atan2(-(c.x - at.x), -(c.z - at.y))
            guard let (lo, hi) = arc(P(c.x - side.x, c.z - side.z), P(c.x + side.x, c.z + side.z), at, facing) else { continue }
            spread(i, at, facing, lo - 0.05, hi + 0.05, 0, &seen, &ways)
        }
        show(seen, ways)
        for k in specs.indices {
            for l in shadows[k] where l.castsShadow { l.castsShadow = false }
            guard seen.contains(k) else { continue }
            let s = specs[k]
            let near = V(max(abs(q.x - s.x) - s.w / 2, 0), max(abs(q.y - s.base) - s.height, 0), max(abs(q.z - s.z) - s.d / 2, 0))
            detail(k, pixels / max(0.5, simd_length(near)))
        }
    }

    func burn(_ step: Double, level goal: Double = 1) {
        clock += step
        let next = level + (CGFloat(goal) - level) * CGFloat(1 - exp(-step * 4))
        let faded = abs(next - level) > 0.0005
        level = next
        for k in chambers.indices where !chambers[k].isHidden {
            for f in flickers[k] {
                let a = clock * 7.4 + f.seed
                f.light.intensity = level * f.base * CGFloat(1 + sin(a) * 0.05 + sin(a * 1.61 + f.seed) * 0.045 + sin(a * 2.77) * 0.03)
            }
            if faded { for (l, base) in ambients[k] { l.intensity = base * level } }
        }
    }

    func dim() { level = 0 }

    private func detail(_ k: Int, _ perMetre: Float) {
        let a = perMetre * 0.1 > (fine[k] ? 1.2 : 1.6), b = perMetre * 0.5 > (coarse[k] ? 1.2 : 1.6)
        if a != fine[k] { fine[k] = a; for n in small[k] { n.isHidden = !a } }
        if b != coarse[k] { coarse[k] = b; for n in large[k] { n.isHidden = !b } }
    }

    private func placeEye() {
        eye.simdPosition = V(place.x, shown + 1.75, place.y)
        eye.simdEulerAngles = V(pitch, yaw, 0)
    }

    private func lay() {
        func slab(_ low: P, _ high: P, _ y: Float, _ bottom: Float) { floors.append(KeepFloor(low: low, high: high, start: y, end: y, axis: -1, bottom: bottom)) }
        for s in specs where s.name != "Grand Stair" && s.name != "Stair Landing" && s.name != "Keep Stair" { slab(P(s.x - s.w / 2, s.z - s.d / 2), P(s.x + s.w / 2, s.z + s.d / 2), s.base, s.base - 0.3) }
        for t in passages {
            let h = t.alongX ? P(KeepPassage.depth, t.half) : P(t.half, KeepPassage.depth)
            slab(P(t.x, t.z) - h, P(t.x, t.z) + h, t.base, t.base - 0.3)
        }
        let c = P(13, -3)
        for (a, b, y) in [(P(-5, -4), P(3.3, 4), Float(0)), (P(3.3, -4), P(5, -2.6), 0), (P(3.3, 2.1), P(5, 4), 0), (P(-5, -4), P(1.5, 4), 6.2), (P(1.5, -4), P(5, -2.6), 6.2)] { slab(c + a, c + b, y, y - 0.3) }
        slab(c + P(1.5, 2.1), c + P(5, 4), 3.1, 2.75)
        slab(c + P(1.5, 2.1), c + P(5, 4), -3.1, -5)
        func ramp(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ a: Float, _ b: Float, _ bottom: Float) {
            floors.append(KeepFloor(low: c + P(x0, z0), high: c + P(x1, z1), start: a, end: b, axis: 1, bottom: bottom))
        }
        ramp(1.5, 3.25, -2.6, 2.1, 0, 3.1, 0)
        ramp(3.25, 5, -2.6, 2.1, 6.2, 3.1, 2.75)
        ramp(3.25, 5, -2.6, 2.1, 0, -3.1, -5)
        ramp(1.5, 3.25, -0.8, 2.1, -5, -3.1, -5)
        ramp(-22, -20, -12, -8, 2.6, 0, -1)
    }

    private func height(_ p: P, _ y: Float) -> Float? {
        var best: Float?
        for f in floors { if let h = f.level(p), h <= y + 0.45, h > best ?? -.infinity { best = h } }
        return best
    }

    private func open(_ p: P) -> Float? {
        guard specs.contains(where: { $0.holds(p, ground, radius + 0.08) }) || passages.contains(where: { $0.contains(p, ground, radius + 0.08) }) else { return nil }
        guard let y = height(p, ground), y > ground - 0.45 else { return nil }
        for k in 0..<12 {
            let a = Float(k) / 6 * .pi
            let q = p + P(cos(a), sin(a)) * radius
            for f in floors { if let h = f.level(q), h > y + 0.5, f.bottom < y + 1.85 { return nil } }
            if let h = height(q, y), h < y - 0.75 { return nil }
        }
        for b in blocks where b.low.y < y + 1.75 && b.high.y > y + 0.35 {
            let n = P(max(b.low.x, min(b.high.x, p.x)), max(b.low.z, min(b.high.z, p.y)))
            if simd_length_squared(p - n) < radius * radius { return nil }
        }
        for (i, s) in specs.enumerated() {
            guard let g = grids[i], y < s.base + 1.2, y > s.base - 0.6, abs(p.x - s.x) < s.w / 2, abs(p.y - s.z) < s.d / 2 else { continue }
            let cx = (p.x - s.x + s.w / 2) * 10, cz = (p.y - s.z + s.d / 2) * 10
            for x in max(0, Int(cx) - 3)...max(0, min(g.wide - 1, Int(cx) + 3)) {
                for z in max(0, Int(cz) - 3)...max(0, min(g.deep - 1, Int(cz) + 3)) where g.cells[z * g.wide + x] {
                    let d = P(Float(x) + 0.5 - cx, Float(z) + 0.5 - cz)
                    if simd_length_squared(d) < 9 { return nil }
                }
            }
        }
        return y
    }

    private func arc(_ a: P, _ b: P, _ from: P, _ facing: Float) -> (Float, Float)? {
        let l = [a, b].map { remainder(atan2(-($0.x - from.x), -($0.y - from.y)) - facing, 2 * .pi) }
        if abs(l[0] - l[1]) > .pi { return nil }
        return (min(l[0], l[1]), max(l[0], l[1]))
    }

    private func spread(_ i: Int, _ from: P, _ facing: Float, _ lo: Float, _ hi: Float, _ depth: Int, _ seen: inout Set<Int>, _ ways: inout Set<Int>) {
        seen.insert(i)
        guard depth < 4 else { return }
        for (a, b) in shafts where a == i || b == i {
            let other = a == i ? b : a
            if !seen.contains(other) { spread(other, from, facing, lo, hi, depth + 1, &seen, &ways) }
        }
        for (k, t) in passages.enumerated() where t.a == i || t.b == i {
            let other = t.a == i ? t.b : t.a, s = specs[i]
            let near = t.alongX ? P(t.x + (s.x < t.x ? -0.5 : 0.5), t.z) : P(t.x, t.z + (s.z < t.z ? -0.5 : 0.5))
            let side = t.alongX ? P(0, t.half) : P(t.half, 0)
            let gap = simd_abs(from - P(t.x, t.z))
            if (t.alongX ? gap.x : gap.y) < 0.8 && (t.alongX ? gap.y : gap.x) < t.half {
                ways.insert(k)
                if !seen.contains(other) { spread(other, from, facing, lo, hi, depth + 1, &seen, &ways) }
                continue
            }
            guard let (a, b) = arc(near - side, near + side, from, facing) else { continue }
            let c = max(lo, a), d = min(hi, b)
            guard c < d else { continue }
            ways.insert(k)
            let there = t.alongX ? (from.x - t.x) * (s.x - t.x) > 0 : (from.y - t.z) * (s.z - t.z) > 0
            if there { spread(other, from, facing, c, d, depth + 1, &seen, &ways) }
        }
    }

    private func show(_ seen: Set<Int>, _ ways: Set<Int>) {
        for k in chambers.indices where chambers[k].isHidden == seen.contains(k) { chambers[k].isHidden.toggle() }
        for k in tunnels.indices where tunnels[k].isHidden == ways.contains(k) { tunnels[k].isHidden.toggle() }
    }

    private func reveal() {
        if active < 0 || !specs[active].holds(place, ground, 0) {
            if let i = specs.firstIndex(where: { $0.holds(place, ground, 0) }) ?? specs.firstIndex(where: { $0.holds(place, ground, -0.52) }), i != active {
                active = i
                room = specs[i].name
                for k in specs.indices { for l in shadows[k] where l.castsShadow != (k == i) { l.castsShadow = k == i } }
            }
        }
        guard active >= 0 else { return }
        let wide: Float = abs(pitch) > 0.8 ? 4 : 1.05
        var seen = Set<Int>(), ways = Set<Int>()
        spread(active, place, yaw, -wide, wide, 0, &seen, &ways)
        show(seen, ways)
        for k in seen {
            let s = specs[k]
            let near = V(max(abs(place.x - s.x) - s.w / 2, 0), 0, max(abs(place.y - s.z) - s.d / 2, 0))
            detail(k, 1450 / max(0.5, simd_length(near)))
        }
    }

    private func light() {
        scene.background.contents = NSColor.black
        scene.lightingEnvironment.contents = drawn(64, 32) { c in
            for y in 0..<32 {
                for x in 0..<64 {
                    let glow = pow(max(0, sin(Double(x) / 64 * .pi * 6)), 8) * exp(-pow(Double(y) - 17, 2) / 12)
                    c.setFillColor(CGColor(srgbRed: 0.22 + glow * 0.78, green: 0.23 + glow * 0.56, blue: 0.26 + glow * 0.30, alpha: 1))
                    c.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        scene.lightingEnvironment.intensity = 0.4
        scene.fogColor = NSColor(srgbRed: 0.034, green: 0.036, blue: 0.042, alpha: 1)
        scene.fogStartDistance = 8
        scene.fogEndDistance = 75
        scene.fogDensityExponent = 1
        let c = SCNCamera()
        c.fieldOfView = 68
        c.zNear = 0.05
        c.zFar = 90
        c.wantsHDR = true
        c.wantsExposureAdaptation = false
        c.exposureOffset = 0.1
        c.bloomIntensity = 0.55
        c.bloomThreshold = 0.95
        c.bloomBlurRadius = 11
        c.vignettingIntensity = 0.45
        c.vignettingPower = 0.7
        c.contrast = 0.06
        eye.camera = c
        eye.name = "Interior Eye"
        scene.rootNode.addChildNode(eye)
        let dust = SCNParticleSystem()
        dust.birthRate = 45
        dust.warmupDuration = 8
        dust.particleLifeSpan = 9
        dust.emitterShape = SCNBox(width: 9, height: 4, length: 9, chamferRadius: 0)
        dust.birthLocation = .volume
        dust.particleImage = drawn(32, 32) { c in
            for k in 0..<16 {
                c.setFillColor(CGColor(gray: 1, alpha: 0.09))
                c.fillEllipse(in: CGRect(x: k, y: k, width: 32 - k * 2, height: 32 - k * 2))
            }
        }
        dust.particleSize = 0.006
        dust.particleSizeVariation = 0.004
        dust.particleVelocity = 0.05
        dust.spreadingAngle = 180
        dust.particleColor = NSColor(srgbRed: 1, green: 0.72, blue: 0.42, alpha: 0.35)
        dust.blendMode = .additive
        dust.isLocal = false
        eye.addParticleSystem(dust)
    }

    private func holes(_ i: Int, _ k: Int) -> [KeepHole] {
        let s = specs[i]
        var all: [KeepHole] = []
        for t in passages where t.a == i || t.b == i {
            let wall = t.alongX ? (t.x > s.x ? 1 : 3) : (t.z > s.z ? 2 : 0)
            guard wall == k else { continue }
            let u = [t.x - s.x, t.z - s.z, s.x - t.x, s.z - t.z][k]
            all.append(KeepHole(kind: .door, u: u, half: t.half, sill: 0, spring: t.spring, depth: 0))
        }
        func pair(_ kind: KeepHoleKind, _ u: Float, _ half: Float, _ sill: Float, _ spring: Float, _ depth: Float) {
            for e in [Float(-1), 1] { all.append(KeepHole(kind: kind, u: u * e, half: half, sill: sill, spring: spring, depth: depth)) }
        }
        func one(_ kind: KeepHoleKind, _ u: Float, _ half: Float, _ sill: Float, _ spring: Float, _ depth: Float) { all.append(KeepHole(kind: kind, u: u, half: half, sill: sill, spring: spring, depth: depth)) }
        switch (s.name, k) {
        case ("Great Hall", 2): one(.gate, 0, 2, 0, 2.2, 0)
        case ("Great Hall", 1), ("Great Hall", 3): one(.hearth, 0, 0.95, 0, 0.8, 0.45)
        case ("Library", 2): one(.hearth, 0, 0.72, 0, 0.72, 0.62); pair(.books, 3.1, 0.42, 2.72, 3.35, 0.34)
        case ("Library", 0): pair(.statue, 3.1, 0.4, 2.72, 3.6, 0.42)
        case ("Library", _): pair(.books, 3.3, 0.42, 2.72, 3.3, 0.34)
        case ("Chapel", 0): pair(.statue, 3.4, 0.5, 2.6, 3.9, 0.45)
        case ("Chapel", 2): pair(.statue, 3.5, 0.5, 2.2, 3.6, 0.5)
        case ("Chapel", _): pair(.candles, 2.9, 0.4, 3.15, 3.75, 0.36)
        case ("Map Room", 1): one(.hearth, 0, 0.72, 0, 0.72, 0.45)
        case ("Map Room", 2): pair(.jars, 3.6, 0.4, 2.45, 2.95, 0.32)
        case ("Armory", 1): pair(.candles, 3, 0.34, 2.75, 3.2, 0.34)
        case ("Kitchen", 3): one(.hearth, 0, 1.12, 0, 0.85, 0.85)
        case ("Kitchen", 0): pair(.jars, 3.9, 0.42, 2.5, 2.95, 0.34)
        case ("Cellar", 1): one(.candles, 2.2, 0.32, 1.6, 2.0, 0.34)
        case ("Cellar", 2): one(.cask, 0, 1.0, 0, 1.25, 1.0)
        case ("Grand Stair", 3): pair(.candles, 3.2, 0.34, 1.5, 1.95, 0.34)
        case ("Stair Landing", 3): one(.statue, 0, 0.5, 1.1, 2.4, 0.45)
        case ("North Passage", 0):
            for u in [Float(-15.5), -2.2, 5, 16] { one(.statue, u, 0.42, 1.0, 2.2, 0.42) }
        case ("Upper Gallery", 0): for u in [Float(-10), -3.4, 3.4, 10] { one(.statue, u, 0.42, 1.0, 2.2, 0.42) }
        default: break
        }
        func pane(_ u: Float, _ y: Float, _ w: Float, _ h: Float) { one(.window, u, w / 2 + 0.3, y, y + h - w / 2, 3.5) }
        switch (s.name, k) {
        case ("Library", 3), ("Map Room", 3), ("Armory", 3), ("Barracks", 1): pane(0, 2.15, 1.15, 2.2)
        case ("Kitchen", 3): pane(-2.9, 2.15, 1.15, 2.2)
        case ("Chapel", 2): pane(0, 2.4, 2.4, 3.6)
        case ("Stair Landing", 1): pane(0, 2.4, 1.6, 2.4)
        default: break
        }
        return all
    }

    private func build(_ i: Int, _ finish: KeepFinish) {
        let s = specs[i]
        let r = KeepRoom(s, finish)
        if s.name == "Grand Stair" { r.void = KeepVoid(low: P(3.3, -2.6), high: P(5, 2.1)) }
        if s.name == "Stair Landing" { r.void = KeepVoid(low: P(1.5, -2.6), high: P(5, 4)) }
        for k in s.ceiling == 8 ? [1, 3] : [0, 1, 2, 3] { r.erect(k, holes(i, k), skirt: s.name != "Great Hall" && s.name != "Cellar Stair" && s.name != "Stair Landing" && s.name != "Keep Stair") }
        if s.ceiling != 8 { r.paving() }
        func hang(_ k: Int, _ u: Float, _ y: Float = 2.05) {
            let (o, x, n, _) = r.side(k)
            let p = o + x * u + up * y
            r.soot.append(KeepSoot(at: p + up * 0.42, strength: 0.7, reach: 0.95))
            r.torch(p, n, seed: Double(i * 13 + k * 5) + Double(u))
        }
        switch s.ceiling {
        case 0: r.vault(spring: 3.7, rise: 1.9, nx: 1, nz: 1)
        case 1: r.vault(spring: 4.0, rise: 2.6, nx: 1, nz: 2)
        case 2: r.joists(s.height)
        case 4: r.vault(spring: 2.5, rise: 1.7, nx: 1, nz: 1)
        case 5: well(r)
        case 6: r.vault(spring: 2.3, rise: 1.2, nx: 9, nz: 1)
        case 7: cap(r)
        case 8: soffit(r)
        default: truss(r)
        }
        switch s.name {
        case "Library":
            hang(1, -2.2); hang(0, 2.2)
            r.window(3, y: 2.15, width: 1.15, height: 2.2)
            r.chandelier(V(0, 3.25, 0), top: 5.4, radius: 0.85, candles: 9, intensity: 1200)
        case "Map Room":
            hang(2, -2.2); hang(3, 2.2)
            r.window(3, y: 2.15, width: 1.15, height: 2.2)
            r.chandelier(V(0, 3.25, 0), top: s.height, radius: 0.85, candles: 9, intensity: 1200)
            for (k, u) in [Float(-3.35), 3.35].enumerated() { r.shelf(r.frame(0, u), 3.0, 2.7, 1 - k) }
            r.star(V(0, 0, 0), 0.95)
        case "Armory":
            hang(0, 2.2); hang(1, -2.2); hang(2, -2.2)
            r.window(3, y: 2.15, width: 1.15, height: 2.2)
            for u in [Float(-3.4), 3.4] { r.trophy(r.frame(0, u), 3.75); r.trophy(r.frame(2, u), 3.75) }
            r.trophy(r.frame(2), 2.9)
            r.seat(r.frame(3))
            r.chandelier(V(0, 3.25, 0), top: 5.4, radius: 0.85, candles: 9, intensity: 1300)
            r.grate(V(0, 0, 0), 0.6)
        case "Barracks":
            hang(0, 2.2); hang(2, -2.2)
            r.window(1, y: 2.15, width: 1.15, height: 2.2)
            r.studs(0, [(-1.9, 2.6)]); r.studs(2, [(-2.6, -1.8)]); r.studs(3, [(-1.9, 1.9)])
            r.studs(1, [(-1.1, 1.1)])
            r.seat(r.frame(1))
            r.brazier(V(2.05, 0, 1.85))
            r.pegs(r.frame(2), 2.05, 1.5)
            r.chandelier(V(0, 3.25, 0), top: s.height - 0.05, radius: 0.85, candles: 9, intensity: 1300)
        case "Kitchen":
            hang(0, 2.2); hang(1, -2.2)
            r.window(3, -2.9, y: 2.15, width: 1.15, height: 2.2)
            for u in [Float(-3.4), 3.4] { r.shelf(r.frame(2, u), 2.75, 2.1, 0) }
            for (k, p) in [V(-2.4, 0, -2.6), V(-2.4, 0, -1.7), V(-2.4, 0, 1.6), V(-2.4, 0, 2.5), V(2.4, 0, -2.2), V(2.4, 0, -1.4), V(2.4, 0, 1.7), V(2.4, 0, 2.6)].enumerated() {
                r.hung(p + up * (s.height - 0.62), 0.9 + keepHash(k, 1, 2) * 0.45, k * 5 / 3)
            }
            r.grate(V(0, 0, 0), 0.42)
            r.chandelier(V(0, 3.25, 0), top: s.height - 0.05, radius: 0.85, candles: 9, intensity: 1100)
        case "Cellar":
            hang(0, -1.6); hang(3, 2.2)
            r.chandelier(V(0, 2.75, 0), top: 4.1, radius: 0.5, candles: 5, intensity: 700)
            r.grate(V(0, 0, 0), 0.55)
            for (k, p) in [(V(1.0, 0, 1.7), Float(0.8)), (V(-1.5, 0, 0.5), 0.6), (V(0.4, 0, -2.3), 0.7), (V(-0.5, 0, 3.2), 0.55)].enumerated() { r.puddle(p.0, p.1, k) }
        case "Chapel":
            hang(1, -3.75, 2.3); hang(3, 3.75, 2.3)
            r.window(2, y: 2.4, width: 2.4, height: 3.6)
            r.chandelier(V(0, 4.2, 0), top: 6.2, radius: 1.0, candles: 12, intensity: 1300)
        case "Great Hall":
            hang(1, 8.35, 2.7); hang(3, -8.35, 2.7)
            r.panelling(0, [(-1.9, 1.9)]); r.panelling(2, [(-2.75, 2.75)])
            for k in [1, 3] {
                let e: Float = k == 1 ? 1 : -1
                r.panelling(k, [(-1.9, 1.9)] + [(Float(2.75), Float(6.25)), (-6.75, -3.25)].map { e > 0 ? $0 : (-$0.1, -$0.0) } + [Float(-7.4), -2.7, 2.7, 7.4].map { ($0 * e - 0.33, $0 * e + 0.33) })
            }
            r.star(V(0, 0, 0), 1.0)
            r.chandelier(V(0, 4.9, -4.2), top: 7, radius: 1.35, candles: 14, intensity: 1500)
            r.chandelier(V(0, 4.9, 4.2), top: 7, radius: 1.35, candles: 14, intensity: 1500)
        case "Grand Stair":
            hang(3, -2.25); hang(3, 2.25)
            r.chandelier(V(-1.8, 3.5, 0), top: 5.8, radius: 0.85, candles: 9, intensity: 1300)
            stairs(r)
            r.star(V(0, 0, 0), 0.95)
        case "Stair Landing":
            hang(3, -2.25); hang(3, 2.25)
            r.window(1, y: 2.4, width: 1.6, height: 2.4)
            r.chandelier(V(-1.8, 3.25, 0), top: s.height - 0.05, radius: 0.85, candles: 9, intensity: 1200)
            rail(r, V(1.44, 0, -2.6), V(1.44, 0, 3.95))
            rail(r, V(1.5, 0, -2.66), V(3.2, 0, -2.66))
            r.banner(V(-5, 4.5, -3.2), V(1, 0, 0), 1.0, 2.2)
        case "Keep Stair":
            hang(1, 1.2, 2.3)
            flight(r, -1, 1, 2, -2, 0, 2.6, -0.4)
        case "Cellar Stair":
            hang(0, 0, 2.2)
            flight(r, -1.75, 0, -0.8, 2.1, 0, 1.9, 0)
            flight(r, 0, 1.75, 2.1, -2.6, 1.9, 5, 0)
            r.wall.box(V(0, 0.92, 3.05), V(3.5, 1.84, 1.9), bevel: 0.01)
            r.trim.box(V(0, 1.865, 3.05), V(3.5, 0.07, 1.9), bevel: 0.015)
        default:
            for u in s.base > 0 ? [Float(-16), -6.5, 6.5, 16] : [Float(-10.6), -4.4, 2, 9.5] { hang(0, u) }
            if s.base > 0 { for u in [Float(-7), 0, 7] { r.banner(V(u, 2.75, 1.5), V(0, 0, -1), 1.1, 1.7) } }
        }
        let turned = s.name == "Chapel"
        let inset: Float = s.name == "Great Hall" ? 0.9 : 0.3
        let f = furnishKeepRoom(s.name, width: Double(s.w - inset), depth: Double(s.d - inset), keep: s.name == "Cellar" ? [CGRect(x: 0, y: -3.4, width: 2.75, height: 2)] : [])
        let holder = SCNNode()
        holder.addChildNode(f)
        if turned { f.simdEulerAngles.y = .pi }
        let grid = Self.trace(holder, s)
        grids.append(grid)
        if s.ceiling != 8 { Self.ground(r.floor, grid, s) }
        Self.kindle(f, r, turned: turned)
        r.node.addChildNode(holder)
        r.seal(1 << (i + 1), stained: turned)
        small.append(f.childNodes.filter { $0.name == "small" })
        large.append(f.childNodes.filter { $0.name == "large" })
        blocks += r.solids
        shadows.append(r.shadow)
        flickers.append(r.flickers)
        var steady: [(SCNLight, CGFloat)] = []
        r.node.enumerateHierarchy { n, _ in if let l = n.light, !r.flickers.contains(where: { $0.light === l }) { steady.append((l, l.intensity)) } }
        ambients.append(steady)
        chambers.append(r.node)
        for (id, room, k, u, half, spring) in [(8, "Great Hall", 2, Float(0), Float(2), Float(2.2)), (9, "Keep Stair", 0, 0, 1, 2.0)] where room == s.name {
            let leaf = Self.leaf(KeepFrame(o: r.frame(k, u).at(0, id == 9 ? 2.6 : 0, id == 9 ? 0.4 : 0), r: r.frame(k).r, n: r.frame(k).n), half, spring, finish, 1 << (i + 1))
            doors[id] = leaf
            r.node.addChildNode(leaf)
        }
        root.addChildNode(r.node)
    }

    fileprivate static func leaf(_ f: KeepFrame, _ half: Float, _ spring: Float, _ finish: KeepFinish, _ mask: Int) -> SCNNode {
        let r = KeepRoom(KeepSpec(name: "Leaf", x: 0, z: 0, w: 1, d: 1, height: 1, base: 0, ceiling: 0), finish)
        r.planked(f, half, spring, -0.14)
        r.timber.box(f.at(0, spring * 0.55, 0), V(half * 1.9, 0.2, 0.14), axes: f.axes, bevel: 0.02, grain: true)
        for s in [Float(-1), 1] { r.iron.box(f.at(s * half * 0.55, spring * 0.55, 0.04), V(0.09, 0.3, 0.2), axes: f.axes, bevel: 0.01) }
        for i in r.timber.colors.indices { r.timber.colors[i] *= V(0.42, 0.33, 0.25) }
        let out = SCNNode()
        for (m, x) in [(r.timber, finish.timber), (r.iron, finish.iron)] {
            let n = m.node(x)
            n.categoryBitMask = mask
            out.addChildNode(n)
        }
        return out
    }

    fileprivate static func kindle(_ f: SCNNode, _ r: KeepRoom, turned: Bool) {
        var glows: [(V, Float)] = []
        f.enumerateChildNodes { n, _ in if n.name == "glow" { glows.append((turned ? n.simdPosition * V(-1, 1, -1) : n.simdPosition, Float(n.opacity))) } }
        for g in glows { f.childNode(withName: "glow", recursively: false)?.removeFromParentNode(); _ = g }
        let room = ["Great Hall": 0, "Library": 2, "Kitchen": 2, "Chapel": 2, "Cellar": 2, "Map Room": 2, "Armory": 1, "Barracks": 1][r.spec.name] ?? 1
        var chosen: [V] = []
        while chosen.count < room {
            var best: (V, Float)?
            for (p, _) in glows where !chosen.contains(where: { simd_distance($0, p) < 3.5 }) {
                let near = glows.filter { simd_distance($0.0, p) < 0.9 }
                let total = near.reduce(Float(0)) { $0 + $1.1 }
                if total > (best?.1 ?? 0) { best = (near.reduce(V.zero) { $0 + $1.0 * $1.1 } / total, total) }
            }
            guard let b = best else { break }
            chosen.append(b.0)
            r.lamp(b.0 + up * 0.28, CGFloat(min(16, 4 + b.1 * 1.6)), reach: 5, color: NSColor(srgbRed: 1, green: 0.80, blue: 0.56, alpha: 1), seed: Double(b.0.x * 3 + b.0.z))
        }
    }

    private func truss(_ r: KeepRoom) {
        let s = r.spec, half = s.w / 2, eave: Float = 7, ridge: Float = 10.8
        for e in [Float(-1), 1] {
            let n = simd_normalize(V(-e * (ridge - eave), -half, 0))
            r.timber.quad(V(e * half, eave, -s.d / 2), V(e * half, eave, s.d / 2), V(0, ridge, s.d / 2), V(0, ridge, -s.d / 2), n, uv: [P(0, 0), P(6, 0), P(6, 2.6), P(0, 2.6)], shade: [0.75, 0.75, 0.55, 0.55])
            for y in [Float(0.25), 0.5, 0.75] {
                let q = V(e * half * (1 - y), eave + (ridge - eave) * y - 0.12, 0)
                r.timber.beam(q - V(0, 0, s.d / 2), q + V(0, 0, s.d / 2), 0.2, 0.22)
            }
            r.timber.beam(V(e * (half - 0.12), eave, -s.d / 2), V(e * (half - 0.12), eave, s.d / 2), 0.3, 0.34)
        }
        for z in [Float(-7.4), -2.7, 2.7, 7.4] {
            r.timber.beam(V(-half, eave, z), V(half, eave, z), 0.32, 0.42, bevel: 0.04)
            r.timber.beam(V(0, eave, z), V(0, ridge, z), 0.26, 0.26)
            for e in [Float(-1), 1] {
                r.timber.beam(V(e * half, eave, z), V(0, ridge - 0.1, z), 0.26, 0.32)
                r.timber.beam(V(e * half * 0.5, eave, z), V(e * half * 0.5, eave + 1.75, z), 0.2, 0.2)
                r.timber.beam(V(0, eave + 0.3, z), V(e * half * 0.42, eave + 2, z), 0.18, 0.18)
                let arc = (0...7).map { k -> V in
                    let a = Float(k) / 7 * .pi / 2
                    return V(e * (half - 0.3 - 2.7 * (1 - cos(a))), 4.5 + 2.35 * sin(a), z)
                }
                for k in 1..<arc.count { r.timber.beam(arc[k - 1], arc[k], 0.24, 0.24, bevel: 0.03) }
                let x = e * (half - 0.16)
                r.trim.box(V(x, 0.2, z), V(0.56, 0.4, 0.86), bevel: 0.04)
                for y in 0..<9 { r.trim.box(V(e * (half - 0.13), 0.62 + Float(y) * 0.44, z), V(0.42, 0.432, y % 2 == 0 ? 0.66 : 0.62), bevel: 0.022) }
                r.trim.box(V(x, 4.42, z), V(0.66, 0.16, 0.86), bevel: 0.05)
                blocks.append(KeepBlock(low: V(s.x + x - 0.28, 0, s.z + z - 0.43), high: V(s.x + x + 0.28, 4.5, s.z + z + 0.43)))
            }
        }
        for e in [Float(-1), 1] {
            for z in [Float(-5.05), 5.05] { r.banner(V(e * half, 6.3, z), V(-e, 0, 0), 1.25, 2.6) }
            r.banner(V(-4.4, 6.2, e * s.d / 2), V(0, 0, -e), 1.4, 3)
            r.banner(V(4.4, 6.2, e * s.d / 2), V(0, 0, -e), 1.4, 3)
        }
    }

    private func flight(_ r: KeepRoom, _ x0: Float, _ x1: Float, _ za: Float, _ zb: Float, _ ya: Float, _ yb: Float, _ solid: Float?) {
        let n = Int(((yb - ya) / 0.172).rounded()), rise = (yb - ya) / Float(n), go = (zb - za) / Float(n), c = (x0 + x1) / 2, w = x1 - x0
        for k in 0..<n {
            let y = ya + Float(k + 1) * rise, z = za + (Float(k) + 0.5) * go
            let foot = solid ?? y - 0.42
            r.wall.box(V(c, (foot + y - 0.05) / 2, z), V(w, max(0.02, y - 0.05 - foot), abs(go) + 0.002), bevel: 0.002)
            r.trim.box(V(c, y - 0.03, z - (go > 0 ? 0.02 : -0.02)), V(w + 0.02, 0.06, abs(go) + 0.05), bevel: 0.014)
        }
    }

    private func stairs(_ r: KeepRoom) {
        flight(r, 1.5, 3.25, -2.6, 2.1, 0, 3.1, 0)
        flight(r, 3.25, 5, 2.1, -2.6, 3.1, 6.2, nil)
        r.wall.box(V(3.25, 2.9, 3.05), V(3.5, 0.32, 1.9), bevel: 0.01)
        r.trim.box(V(3.25, 3.065, 3.05), V(3.54, 0.07, 1.94), bevel: 0.015)
        r.timber.beam(V(1.5, 2.62, 2.2), V(5, 2.62, 2.2), 0.24, 0.26)
        rail(r, V(1.56, 0.1, -2.5), V(1.56, 3.1, 2.1))
        rail(r, V(1.56, 3.1, 2.15), V(1.56, 3.1, 3.95))
        rail(r, V(3.25, 0.1, -2.5), V(3.25, 3.1, 2.1))
        rail(r, V(3.31, 6.2, -2.6), V(3.31, 3.2, 2.05))
        rail(r, V(3.3, 0, 2.16), V(4.95, 0, 2.16))
    }

    private func well(_ r: KeepRoom) {
        let y: Float = 5.95
        r.timber.quad(V(-5, y, -4), V(1.5, y, -4), V(1.5, y, 4), V(-5, y, 4), -up, shade: [0.7, 0.7, 0.7, 0.7])
        r.timber.quad(V(1.5, y, -4), V(5, y, -4), V(5, y, -2.6), V(1.5, y, -2.6), -up, shade: [0.7, 0.7, 0.7, 0.7])
        for k in 0..<10 {
            let z = -3.7 + Float(k) * 0.82
            r.timber.beam(V(-5, y - 0.12, z), V(z < -2.7 ? 5 : 1.5, y - 0.12, z), 0.17, 0.24)
        }
        r.timber.beam(V(1.5, y, -2.6), V(1.5, y, 4), 0.26, 0.46, bevel: 0.03)
        r.timber.beam(V(1.4, y, -2.6), V(5, y, -2.6), 0.26, 0.46, bevel: 0.03)
        r.timber.beam(V(-1.75, y - 0.42, -4), V(-1.75, y - 0.42, 4), 0.34, 0.38, bevel: 0.04)
    }

    private func soffit(_ r: KeepRoom) {
        r.wall.stitch((0...16).map { j in
            let t = Float(j) / 16, z = 2 - 4 * t
            return (0...16).map { i in
                let a = Float(i) / 16 * .pi
                let n = simd_normalize(V(-cos(a), -sin(a), 0))
                return r.wall.vertex(V(cos(a), 2.1 + 2.5 * t + sin(a), z), n, P(a, z) / 4, 0.6 + 0.3 * t)
            }
        })
        for t in [Float(0.02), 0.5, 0.98] {
            r.trim.tube((0...20).map { let a = Float($0) / 20 * .pi; return V(cos(a) * 0.98, 2.1 + 2.5 * t + sin(a) * 0.98, 2 - 4 * t) }, 0.08)
        }
    }

    private func cap(_ r: KeepRoom) {
        let y: Float = 4.78
        for (a, b) in [(P(-1.75, -4), P(0.05, 4)), (P(0.05, -4), P(1.75, -2.6)), (P(0.05, 2.1), P(1.75, 4))] {
            r.wall.quad(V(a.x, y, a.y), V(b.x, y, a.y), V(b.x, y, b.y), V(a.x, y, b.y), -up, shade: [0.6, 0.6, 0.6, 0.6])
        }
        for (a, b) in [(P(0.05, -2.6), P(1.75, -2.6)), (P(0.05, 2.1), P(1.75, 2.1)), (P(0.05, -2.6), P(0.05, 2.1))] { r.trim.beam(V(a.x, y + 0.1, a.y), V(b.x, y + 0.1, b.y), 0.1, 0.24, grain: false, bevel: 0.01) }
    }

    private func rail(_ r: KeepRoom, _ a: V, _ b: V) {
        let count = max(2, Int(simd_length(b - a) / 0.24))
        for k in 0...count {
            let p = a + (b - a) * Float(k) / Float(count)
            if k % 8 == 0 || k == count { r.timber.box(p + V(0, 0.55, 0), V(0.13, 1.1, 0.13), bevel: 0.02, grain: true) }
            else { r.timber.lathe(p, [P(0.025, 0), P(0.03, 0.12), P(0.045, 0.28), P(0.025, 0.42), P(0.028, 0.75), P(0.022, 0.96)], sides: 8) }
        }
        r.timber.beam(a + V(0, 1, 0), b + V(0, 1, 0), 0.13, 0.09)
        r.timber.beam(a + V(0, 0.06, 0), b + V(0, 0.06, 0), 0.1, 0.07)
    }

    private func bore(_ index: Int, _ finish: KeepFinish) {
        let t = passages[index], d = KeepPassage.depth
        let r = KeepRoom(KeepSpec(name: "Passage", x: t.x, z: t.z, w: 1, d: 1, height: t.spring + t.half, base: t.base, ceiling: 0), finish)
        if index != 14 { Self.tunnel(r, alongX: t.alongX, half: t.half, spring: t.spring, depth: d) }
        r.seal(1 << (index + 15), stained: false)
        tunnels.append(r.node)
        root.addChildNode(r.node)
    }

    fileprivate static func tunnel(_ r: KeepRoom, alongX: Bool, half: Float, spring: Float, depth: Float) {
        let along = alongX ? V(1, 0, 0) : V(0, 0, 1), across = alongX ? V(0, 0, 1) : V(1, 0, 0)
        func at(_ l: Float, _ u: Float, _ y: Float) -> V { along * l + across * u + up * y }
        var profile: [(P, P, Float)] = []
        for k in 0...6 { profile.append((P(-half, spring * Float(k) / 6), P(1, 0), spring * Float(k) / 6)) }
        for k in 1...20 {
            let a = Float.pi * Float(k) / 20
            profile.append((P(-cos(a) * half, spring + sin(a) * half), P(cos(a), -sin(a)), spring + a * half))
        }
        for k in 1...6 { profile.append((P(half, spring - spring * Float(k) / 6), P(-1, 0), spring + .pi * half + spring * Float(k) / 6)) }
        let rows = max(2, Int(depth / 0.2))
        r.wall.stitch((0...rows).map { j in
            let l = (Float(j) / Float(rows) * 2 - 1) * depth
            return profile.map { p, n, e in r.wall.vertex(at(l, p.x, p.y), across * n.x + up * n.y, P(l, e) / 4, 0.6 + 0.4 * smooth(0, 1, p.y)) }
        })
        r.floor.quad(at(-depth, -half, 0), at(depth, -half, 0), at(depth, half, 0), at(-depth, half, 0), up, shade: [0.75, 0.75, 0.75, 0.75])
    }

    private static func ground(_ floor: KeepMesh, _ grid: KeepGrid, _ s: KeepSpec) {
        for i in floor.points.indices {
            let x = Int((floor.points[i].x + s.w / 2) * 10), z = Int((floor.points[i].z + s.d / 2) * 10)
            var sum: Float = 0
            for a in -4...4 {
                for b in -4...4 where a * a + b * b <= 16 {
                    let u = x + a, v = z + b
                    if u >= 0, v >= 0, u < grid.wide, v < grid.deep, grid.cells[v * grid.wide + u] { sum += 1 }
                }
            }
            floor.colors[i] *= 1 - 0.6 * min(1, sum / 22)
        }
    }

    fileprivate static func trace(_ root: SCNNode, _ s: KeepSpec) -> KeepGrid {
        let wide = Int(ceil(s.w * 10)), deep = Int(ceil(s.d * 10))
        var grid = KeepGrid(wide: wide, deep: deep, cells: Array(repeating: false, count: wide * deep))
        root.enumerateHierarchy { n, _ in
            guard let g = n.geometry, let source = g.sources(for: .vertex).first, source.usesFloatComponents, source.bytesPerComponent == 4 else { return }
            let m = n.simdConvertTransform(matrix_identity_float4x4, to: root)
            let raw = source.data
            let points: [V] = (0..<source.vectorCount).map { i in
                let o = source.dataOffset + i * source.dataStride
                let p = raw.withUnsafeBytes { b in V(b.loadUnaligned(fromByteOffset: o, as: Float.self), b.loadUnaligned(fromByteOffset: o + 4, as: Float.self), b.loadUnaligned(fromByteOffset: o + 8, as: Float.self)) }
                let q = m * SIMD4<Float>(p, 1)
                return V(q.x, q.y, q.z)
            }
            for e in g.elements where e.primitiveType == .triangles || e.primitiveType == .triangleStrip {
                let strip = e.primitiveType == .triangleStrip
                let count = strip ? e.primitiveCount + 2 : e.primitiveCount * 3
                let bytes = e.bytesPerIndex, data = e.data
                guard data.count >= count * bytes else { continue }
                let ids: [Int] = data.withUnsafeBytes { b in
                    (0..<count).map { bytes == 1 ? Int(b[$0]) : bytes == 2 ? Int(b.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) : Int(b.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) }
                }
                for k in Swift.stride(from: 0, to: count - 2, by: strip ? 1 : 3) {
                    guard ids[k] < points.count, ids[k + 1] < points.count, ids[k + 2] < points.count else { continue }
                    let a = points[ids[k]], b = points[ids[k + 1]], c = points[ids[k + 2]]
                    if max(a.y, max(b.y, c.y)) < 0.3 || min(a.y, min(b.y, c.y)) > 1.7 { continue }
                    let size = max(simd_length(b - a), max(simd_length(c - a), simd_length(c - b)))
                    let steps = max(1, min(300, Int(ceil(size / 0.07))))
                    for i in 0...steps {
                        for j in 0...(steps - i) {
                            let p = a + (b - a) * Float(i) / Float(steps) + (c - a) * Float(j) / Float(steps)
                            guard p.y > 0.3, p.y < 1.7, abs(p.x) > 1.2, abs(p.z) > 1.2 else { continue }
                            let x = Int((p.x + s.w / 2) * 10), z = Int((p.z + s.d / 2) * 10)
                            if x >= 0, z >= 0, x < wide, z < deep { grid.cells[z * wide + x] = true }
                        }
                    }
                }
            }
        }
        return grid
    }
}

final class InteriorAnnex {
    enum Kind { case tower, postern }
    struct Plan {
        let name: String
        let kind: Kind
        let at: SIMD3<Float>
        let out: SIMD3<Float>
        let width: Float
        let depth: Float
        var gate: Int? = nil
        let wall: Int
        var doors: [Float] = []
    }

    static func tower(_ name: String, centre: SIMD3<Float>, radius: Float, doors: [Float], wall: Int) -> Plan {
        Plan(name: name, kind: .tower, at: centre, out: SIMD3(0, 0, 1), width: radius * 2, depth: radius * 2, wall: wall, doors: doors)
    }

    static let posterns: [Plan] = {
        var all: [Plan] = []
        for g in Site.gates where g.ring == .outer && (g.kind == .postern || g.kind == .watergate) {
            guard let w = Site.walls.filter({ $0.ring == .outer }).min(by: { Site.distance(g.at, $0.from, $0.to) < Site.distance(g.at, $1.from, $1.to) }) else { continue }
            let d = simd_normalize(SIMD3(Float(w.to.x - w.from.x), 0, Float(w.to.z - w.from.z)))
            var out = SIMD3(d.z, 0, -d.x)
            if simd_dot(out, SIMD3(Float(g.at.x), 0, Float(g.at.z) + 50)) < 0 { out = -out }
            all.append(Plan(name: g.name, kind: .postern, at: SIMD3(Float(g.at.x), Float(Site.height(g.at.x, g.at.z)), Float(g.at.z)), out: out, width: Float(g.width), depth: Float(w.thickness), gate: g.id, wall: w.id))
        }
        return all
    }()

    let node = SCNNode()
    private var flickers: [KeepFlicker] = []
    private var steady: [(SCNLight, CGFloat)] = []
    private var leaf: SCNNode?
    private var small: [SCNNode] = []
    private var clock = 0.0

    init(_ plan: Plan) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer {
            SCNTransaction.commit()
            SCNTransaction.flush()
        }
        let finish = KeepFinish.shared, mask = 1 << 30
        let tower = plan.kind == .tower
        let r = KeepRoom(KeepSpec(name: tower ? "Guard Room" : "Passage", x: 0, z: 0, w: plan.width, d: plan.depth, height: 3.4, base: 0, ceiling: 2), finish)
        if tower {
            let radius = plan.width / 2
            Self.roundel(r, radius, plan.doors)
            let free = (0..<24).map { Float($0) / 12 * .pi }.max { a, b in
                func gap(_ x: Float) -> Float { plan.doors.map { abs(remainder(x - $0, 2 * .pi)) }.min() ?? .pi }
                return gap(a) < gap(b)
            } ?? 0
            let n = V(-sin(free), 0, -cos(free)), p = -n * radius + up * 1.9
            r.soot.append(KeepSoot(at: p + up * 0.42, strength: 0.7, reach: 0.95))
            r.torch(p, n, seed: Double(plan.wall))
            let side = radius * 1.41
            if side > 4 {
                let f = furnishKeepRoom("Guard Room", width: Double(side), depth: Double(side))
                Interior.kindle(f, r, turned: false)
                small = f.childNodes.filter { $0.name == "small" }
                r.node.addChildNode(f)
            } else {
                let q = -n * (radius - 0.45)
                r.timber.lathe(q, [P(0.001, 0), P(0.2, 0), P(0.24, 0.35), P(0.2, 0.7), P(0.17, 0.68), P(0.001, 0.66)], sides: 18)
                for y in [Float(0.12), 0.56] { r.iron.lathe(q, [P(0.226, y), P(0.236, y + 0.02), P(0.226, y + 0.05)], sides: 18) }
            }
        } else {
            Interior.tunnel(r, alongX: false, half: plan.width / 2, spring: 2.1 - max(0, plan.width / 2 - 1.2), depth: plan.depth / 2)
            let (o, _, n, _) = r.side(1)
            r.soot.append(KeepSoot(at: o + up * 2.1, strength: 0.7, reach: 0.95))
            r.torch(o + up * 1.7, n, seed: Double(plan.wall))
            let door = Interior.leaf(KeepFrame(o: V(0, 0, plan.depth * 0.25), r: V(-1, 0, 0), n: V(0, 0, -1)), plan.width / 2, 2.1 - max(0, plan.width / 2 - 1.2), finish, mask)
            leaf = door
            r.node.addChildNode(door)
        }
        r.seal(mask, stained: false)
        flickers = r.flickers
        r.node.enumerateHierarchy { n, _ in if let l = n.light, !r.flickers.contains(where: { $0.light === l }) { steady.append((l, l.intensity)) } }
        node.name = plan.name
        node.addChildNode(r.node)
        node.simdPosition = plan.at
        if !tower { node.simdEulerAngles.y = atan2(plan.out.x, plan.out.z) }
    }

    private static func roundel(_ r: KeepRoom, _ radius: Float, _ doors: [Float]) {
        let sides = 72, spring: Float = 2.45, rise = min(0.95, radius * 0.4)
        func at(_ a: Float, _ q: Float, _ y: Float) -> V { V(sin(a) * q, y, cos(a) * q) }
        func open(_ a: Float, _ y: Float) -> Bool { y < 1.95 && doors.contains { abs(remainder(a - $0, 2 * .pi)) * radius < 0.5 } }
        let rows = (0...10).map { j -> [UInt32] in
            let y = Float(j) / 10 * spring
            return (0...sides).map { i in
                let a = Float(i) / Float(sides) * 2 * .pi
                return r.wall.vertex(at(a, radius, y), -at(a, 1, 0), P(a * radius, -y) / 4, 0.65 + 0.35 * smooth(0, 0.7, y))
            }
        }
        for j in 0..<10 {
            for i in 0..<sides where !open((Float(i) + 0.5) / Float(sides) * 2 * .pi, (Float(j) + 0.5) / 10 * spring) {
                r.wall.triangle(rows[j][i], rows[j][i + 1], rows[j + 1][i + 1])
                r.wall.triangle(rows[j][i], rows[j + 1][i + 1], rows[j + 1][i])
            }
        }
        r.wall.stitch((0...10).map { j in
            let t = Float(j) / 10 * .pi / 2
            return (0...sides).map { i in
                let a = Float(i) / Float(sides) * 2 * .pi
                return r.wall.vertex(at(a, max(0.001, cos(t)) * radius, spring + sin(t) * rise), simd_normalize(-at(a, cos(t), 0) - up * max(0.05, sin(t))), P(a * radius, t * radius) / 4, 0.75 - 0.2 * sin(t))
            }
        })
        r.floor.stitch((0...8).map { j in
            (0...sides).map { i in
                let q = at(Float(i) / Float(sides) * 2 * .pi, max(0.001, Float(j) / 8 * radius), 0)
                return r.floor.vertex(q, up, P(q.x, q.z) / 4, 1 - 0.45 * smooth(0.6, 1, Float(j) / 8))
            }
        })
        for d in doors {
            for s in [Float(-1), 1] { for j in 0..<5 { r.trim.box(at(d + s * 0.58 / radius, radius, 0.2 + Float(j) * 0.4), V(0.24, 0.385, 0.24), bevel: 0.02) } }
            let a = at(d - 0.72 / radius, radius, 2.08), b = at(d + 0.72 / radius, radius, 2.08)
            r.trim.beam(a, b, 0.28, 0.26, grain: false, bevel: 0.03)
        }
        for k in 0..<6 {
            let a = Float(k) / 3 * .pi
            r.trim.tube((0...10).map { let t = Float($0) / 10 * .pi / 2; return at(a, max(0.02, cos(t)) * (radius - 0.03), spring + sin(t) * (rise - 0.03)) }, 0.07, sides: 8)
        }
    }

    func update(_ dt: Double, open: Bool, fine: Bool) {
        clock += dt
        leaf?.isHidden = open
        for n in small where n.isHidden == fine { n.isHidden = !fine }
        for f in flickers { f.light.intensity = f.base * CGFloat(1 + sin(clock * 7.4 + f.seed) * 0.06 + sin(clock * 11.9 + f.seed) * 0.05) }
    }
}

final class InteriorHost {
    static let gateWall: [Int: Int] = [8: 7, 9: 9]
    private enum Stage { case empty, building, ready }
    private weak var world: SCNNode?
    private var stage = Stage.empty
    private var keep: Interior?
    private var showing = false
    private var quiet = 0.0
    private var annexes: [Int: InteriorAnnex] = [:]
    private var pending = Set<Int>()
    private var live = Set<Int>()
    var openGates = Set<Int>()
    var plans = InteriorAnnex.posterns {
        didSet {
            for a in annexes.values { a.node.removeFromParentNode() }
            annexes = [:]
            pending = []
            live = []
            wave += 1
        }
    }
    private var wave = 0
    var breachedWalls = Set<Int>()
    var visible: Bool { showing || !live.isEmpty }
    var rooms: [String] { showing ? keep?.visibleRooms ?? [] : [] }

    init(world: SCNNode) { self.world = world }

    func update(eye: SCNNode, viewport: CGSize, bias: Double = 1, dt: Double) {
        guard let camera = eye.camera, viewport.height > 0, let world else { return }
        let at = eye.simdWorldPosition, look = -eye.simdWorldTransform.columns.2
        let ahead = simd_normalize(SIMD3(look.x, look.y, look.z))
        let angle = Float(camera.fieldOfView) * .pi / 360
        let span = Float(camera.projectionDirection == .vertical ? viewport.height : viewport.width) / 2
        let focal = span / tan(angle) * Float(max(0.25, min(1.5, bias)))
        let wide = min(1.5, atan(tan(angle) * Float(max(viewport.width, viewport.height)) / Float(camera.projectionDirection == .vertical ? viewport.height : viewport.width)))
        func size(_ p: SIMD3<Float>, _ out: SIMD3<Float>, _ metres: Float, _ sided: Bool) -> Float {
            let d = p - at, far = max(0.3, simd_length(d))
            if sided && simd_dot(-d / far, out) < 0.08 { return 0 }
            if far > metres * 2 && acos(max(-1, min(1, simd_dot(d / far, ahead)))) > wide + metres / far { return 0 }
            return metres * focal / far
        }
        let local = at - Interior.origin
        let inside = abs(local.x) < 18.3 && abs(local.z) < 11.3 && local.y > -5.2 && local.y < 13
        let slack: Float = showing ? 0.75 : 1
        var through: [Interior.Opening] = []
        for o in Interior.openings {
            let broken = breachedWalls.contains(o.wall)
            guard broken || o.gate.map(openGates.contains) ?? true else { continue }
            let need: Float = o.gate != nil || broken ? 36 : 110
            if size(o.at, o.out, min(o.width, o.height), true) > need * slack {
                through.append(broken ? Interior.Opening(name: o.name, room: o.room, at: o.at, out: o.out, width: 9, height: o.height, gate: o.gate, wall: o.wall) : o)
            }
        }
        if inside || !through.isEmpty {
            quiet = 0
            if stage == .empty {
                stage = .building
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let made = Offstage.build { Interior() }
                    DispatchQueue.main.async {
                        guard let self, let world = self.world else { return }
                        made.embed(in: world)
                        self.keep = made
                        self.stage = .ready
                    }
                }
            }
        } else { quiet += dt }
        if let keep {
            let want = inside || !through.isEmpty || (showing && quiet < 0.4)
            if want != showing {
                showing = want
                keep.root.isHidden = !want
                if want { keep.dim() }
            }
            if showing {
                for g in [8, 9] { keep.setGate(g, open: openGates.contains(g) || breachedWalls.contains(Self.gateWall[g]!)) }
                if inside || !through.isEmpty { keep.expose(from: at, through: through, pixels: focal, inside: inside) }
                keep.burn(dt)
            }
        }
        for (i, p) in plans.enumerated() {
            let broken = breachedWalls.contains(p.wall), near = simd_distance(at, p.at) < p.depth
            let ready = near || broken || p.gate.map(openGates.contains) ?? false
            let middle = p.at + SIMD3(0, 1.5, 0)
            let seen = ready ? size(middle, p.out, min(p.width, 3), false) : 0
            let want = seen > (live.contains(i) ? 45 : 60)
            if want, annexes[i] == nil, pending.insert(i).inserted {
                let turn = wave
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let made = Offstage.build { InteriorAnnex(p) }
                    DispatchQueue.main.async {
                        guard let self, self.wave == turn else { return }
                        made.node.isHidden = !self.live.contains(i)
                        self.world?.addChildNode(made.node)
                        self.annexes[i] = made
                    }
                }
            }
            if want != live.contains(i) {
                if want { live.insert(i) } else { live.remove(i) }
                annexes[i]?.node.isHidden = !want
            }
            if want { annexes[i]?.update(dt, open: p.gate.map(openGates.contains) ?? true, fine: seen / min(p.width, 3) * 0.1 > 1.4) }
        }
        _ = world
    }
}
