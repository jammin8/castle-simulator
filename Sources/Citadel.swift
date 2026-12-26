import AppKit
import SceneKit
import simd

private typealias V = SIMD3<Float>
private typealias P = SIMD2<Float>
private let up = V(0, 1, 0)
private let east = V(1, 0, 0)
private let south = V(0, 0, 1)

private func blend(_ a: V, _ b: V, _ t: Float) -> V { a + (b - a) * t }
private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func hash(_ x: Int, _ y: Int, _ seed: Int = 0) -> Float {
    var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 1442695041)
    n = (n ^ (n >> 13)) &* 1274126177
    n = (n ^ (n >> 16)) &* 2246822519
    return Float((n ^ (n >> 15)) >> 8) / 16777216
}

private func noise(_ u: Float, _ v: Float, _ fx: Int, _ fy: Int, _ octaves: Int, _ seed: Int) -> Float {
    var sum: Float = 0
    var gain: Float = 0.5
    var total: Float = 0
    var px = fx
    var py = fy
    for octave in 0..<octaves {
        let x = u * Float(px)
        let y = v * Float(py)
        let i = Int(floor(x))
        let j = Int(floor(y))
        var s = x - Float(i)
        var t = y - Float(j)
        s = s * s * (3 - 2 * s)
        t = t * t * (3 - 2 * t)
        let l = ((i % px) + px) % px
        let r = (l + 1) % px
        let b = ((j % py) + py) % py
        let c = (b + 1) % py
        let k = seed + octave * 17
        let low = hash(l, b, k) * (1 - s) + hash(r, b, k) * s
        let high = hash(l, c, k) * (1 - s) + hash(r, c, k) * s
        sum += (low + (high - low) * t) * gain
        total += gain
        gain *= 0.5
        px *= 2
        py *= 2
    }
    return sum / total
}

private struct Texel {
    var height: Float
    var color: V
    var rough: Float
}

struct StoneSkin {
    var color: CGImage
    var normal: CGImage
    var gloss: SIMD2<Float>

    static let wall = masonry()
    static let dressed = ashlar()

    func apply(_ material: SCNMaterial) {
        material.lightingModel = .physicallyBased
        material.metalness.contents = 0.0
        material.roughness.contents = 0.7
        tiled(material.diffuse, color)
        tiled(material.normal, normal)
        material.shaderModifiers = [.surface: "half stoneTone = dot(half3(_surface.diffuse.rgb), half3(0.3h, 0.59h, 0.11h));\n_surface.roughness = clamp(\(gloss.x)h + \(gloss.y)h * stoneTone, 0.34h, 0.94h);"]
    }
}

private func picture(_ pixels: [UInt8], _ size: Int, linear: Bool) -> CGImage {
    let space = CGColorSpace(name: linear ? CGColorSpace.linearSRGB : CGColorSpace.sRGB)!
    return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

private func bytes(_ size: Int, _ body: (Int, Int) -> V) -> [UInt8] {
    var pixels = [UInt8](repeating: 255, count: size * size * 4)
    pixels.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let out = buffer
        DispatchQueue.concurrentPerform(iterations: size) { y in
            for x in 0..<size {
                let c = simd_clamp(body(x, y), V(repeating: 0), V(repeating: 1)) * 255
                let k = (y * size + x) * 4
                out[k] = UInt8(c.x)
                out[k + 1] = UInt8(c.y)
                out[k + 2] = UInt8(c.z)
            }
        }
    }
    return pixels
}

private func bake(_ size: Int, _ relief: Float, _ body: (Float, Float) -> Texel) -> StoneSkin {
    var texels = [Texel](repeating: Texel(height: 0, color: .zero, rough: 1), count: size * size)
    texels.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let out = buffer
        DispatchQueue.concurrentPerform(iterations: size) { y in
            for x in 0..<size {
                out[y * size + x] = body((Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size))
            }
        }
    }
    func height(_ x: Int, _ y: Int) -> Float { texels[((y + size) % size) * size + (x + size) % size].height }
    let color = bytes(size) { x, y in texels[y * size + x].color }
    let normal = bytes(size) { x, y in
        let dx = height(x + 1, y) - height(x - 1, y)
        let dy = height(x, y + 1) - height(x, y - 1)
        return simd_normalize(V(-dx * relief, -dy * relief, 1)) * 0.5 + 0.5
    }
    var sum = SIMD4<Float>.zero, cross: Float = 0
    for i in stride(from: 0, to: texels.count, by: 7) {
        let c = texels[i].color * texels[i].color
        let tone = c.x * 0.3 + c.y * 0.59 + c.z * 0.11, rough = texels[i].rough
        sum += SIMD4(1, tone, rough, tone * tone)
        cross += tone * rough
    }
    let slope = (cross * sum.x - sum.y * sum.z) / max(1e-6, sum.w * sum.x - sum.y * sum.y)
    return StoneSkin(color: picture(color, size, linear: false), normal: picture(normal, size, linear: true), gloss: SIMD2((sum.z - slope * sum.y) / sum.x, slope))
}

private func masonry() -> StoneSkin {
    let courses = 14
    var levels: [Float] = [0]
    for i in 0..<courses { levels.append(levels[i] + 0.75 + 0.5 * hash(i, 4, 91)) }
    levels = levels.map { $0 / levels[courses] }
    let joints: [[Float]] = (0..<courses).map { row in
        let count = 7 + Int(hash(row, 8, 22) * 3)
        var edges: [Float] = [0]
        for i in 0..<count { edges.append(edges[i] + 0.6 + 0.9 * hash(i, row, 37)) }
        return edges.map { $0 / edges[count] }
    }
    return bake(1024, 5) { x, y in
        let warpX = (noise(x, y, 24, 24, 2, 3) - 0.5) * 0.006
        let warpY = (noise(x, y, 20, 20, 2, 8) - 0.5) * 0.006
        let v = (y + warpY + 1).truncatingRemainder(dividingBy: 1)
        var row = 0
        while row < courses - 1 && v >= levels[row + 1] { row += 1 }
        let u = (x + warpX + hash(row, 2, 5) + 1).truncatingRemainder(dividingBy: 1)
        let edges = joints[row]
        var column = 0
        while column < edges.count - 2 && u >= edges[column + 1] { column += 1 }
        let dx = min(u - edges[column], edges[column + 1] - u)
        let dy = min(v - levels[row], levels[row + 1] - v)
        let corner: Float = 0.007
        let qx = max(0, corner - dx)
        let qy = max(0, corner - dy)
        let distance = corner - sqrt(qx * qx + qy * qy)
        let grain = noise(x, y, 60, 60, 4, 12)
        let broad = noise(x, y, 12, 12, 4, 15)
        let face = ramp(0.0002, 0.0052, distance + (grain - 0.5) * 0.0026)
        let id = hash(column, row, 61)
        let hue = hash(column, row, 77)
        let pit = ramp(0.66, 0.8, noise(x, y, 90, 90, 2, 19))
        var stone = blend(V(0.43, 0.44, 0.45), V(0.60, 0.555, 0.48), hue)
        if hue > 0.91 { stone = V(0.50, 0.43, 0.375) }
        stone *= 0.70 + 0.48 * id
        stone *= 0.68 + 0.30 * grain + 0.36 * broad - pit * 0.2
        let mortar = V(0.27, 0.255, 0.23) * (0.7 + 0.6 * grain)
        let level = face * (0.72 + 0.34 * id) + face * ((grain - 0.5) * 0.32 + (broad - 0.5) * 0.5 - pit * 0.18)
        return Texel(height: level, color: blend(mortar, stone, face), rough: 0.88 - face * (0.24 + 0.22 * broad + 0.12 * id))
    }
}

private func ashlar() -> StoneSkin {
    bake(512, 4) { x, y in
        let grain = noise(x, y, 48, 48, 4, 31)
        let broad = noise(x, y, 5, 5, 4, 34)
        let tooling = noise(x, y, 70, 9, 2, 38)
        let pit = ramp(0.64, 0.78, noise(x, y, 40, 40, 2, 41))
        let color = V(0.59, 0.555, 0.49) * (0.62 + 0.26 * grain + 0.38 * broad + 0.1 * tooling - 0.24 * pit)
        return Texel(height: grain * 0.35 + broad * 0.6 + tooling * 0.2 - pit * 0.4, color: color, rough: 0.76 - broad * 0.28)
    }
}

private func slates() -> StoneSkin {
    let rows = 10
    let columns = 9
    return bake(512, 3.2) { x, y in
        let v = y * Float(rows)
        let row = min(rows - 1, Int(v))
        let rise = v - Float(row)
        let u = x * Float(columns) + (row % 2 == 0 ? 0 : 0.5) + hash(row, 3, 9) * 0.22
        let column = Int(u) % columns
        let across = u - floor(u)
        let id = hash(column, row, 53)
        let chip = noise(x, y, 40, 40, 3, 57)
        let lip = ramp(0.02, 0.10, rise - (id - 0.5) * 0.09 - (chip - 0.5) * 0.14)
        let gap = ramp(0.01, 0.06, min(across, 1 - across) + (chip - 0.5) * 0.03)
        let moss = ramp(0.57, 0.76, noise(x, y, 6, 6, 4, 59))
        var color = blend(V(0.27, 0.31, 0.36), V(0.37, 0.355, 0.37), hash(column, row, 71)) * (0.66 + 0.55 * id)
        color = blend(color, V(0.27, 0.31, 0.20), moss * 0.5) * (0.72 + 0.5 * chip)
        let solid = lip * gap
        return Texel(height: solid * (1 - rise * 0.55 + id * 0.28) + chip * 0.18, color: color * (0.28 + 0.72 * solid), rough: 0.68 - 0.27 * id * solid)
    }
}

private func weathering() -> CGImage {
    let pixels = bytes(512) { x, y in
        let u = (Float(x) + 0.5) / 512
        let v = (Float(y) + 0.5) / 512
        let streak = ramp(0.50, 0.78, noise(u, v, 64, 4, 3, 101)) * ramp(0.35, 0.65, noise(u, v, 9, 7, 3, 107))
        let blotch = noise(u, v, 6, 7, 5, 113)
        let lichen = ramp(0.58, 0.74, noise(u, v, 11, 13, 5, 127))
        let value = 0.70 + 0.44 * blotch - 0.38 * streak
        return V(repeating: value) * blend(V(1, 0.985, 0.95), V(0.80, 0.90, 0.67), lichen * 0.75)
    }
    return picture(pixels, 512, linear: false)
}

private func canvas(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    return context.makeImage()!
}

private func heraldry() -> CGImage {
    canvas(1024, 512) { c in
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) { c.setFillColor(red: r, green: g, blue: b, alpha: a) }
        fill(0.065, 0.25, 0.285)
        c.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
        fill(0.63, 0.45, 0.19)
        for x: CGFloat in [18, 480] { c.fill(CGRect(x: x, y: 0, width: 14, height: 512)) }
        c.fill(CGRect(x: 0, y: 478, width: 512, height: 14))
        c.fill(CGRect(x: 512, y: 466, width: 512, height: 18))
        c.fill(CGRect(x: 512, y: 28, width: 512, height: 18))
        func sun(_ x: CGFloat, _ y: CGFloat, _ sx: CGFloat, _ sy: CGFloat) {
            fill(0.70, 0.51, 0.22)
            for i in 0..<32 {
                let a = CGFloat(i) * .pi / 16
                let r: CGFloat = i % 2 == 1 ? 0.46 : (i % 4 == 0 ? 1 : 0.76)
                let p = CGPoint(x: x + sin(a) * r * sx, y: y + cos(a) * r * sy)
                if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
            }
            c.fillPath()
            fill(0.065, 0.25, 0.285)
            c.fillEllipse(in: CGRect(x: x - sx * 0.36, y: y - sy * 0.36, width: sx * 0.72, height: sy * 0.72))
            fill(0.70, 0.51, 0.22)
            c.fillEllipse(in: CGRect(x: x - sx * 0.25, y: y - sy * 0.25, width: sx * 0.5, height: sy * 0.5))
        }
        sun(256, 300, 150, 76)
        sun(665, 256, 82, 135)
        for i in 0..<2600 {
            let shade = CGFloat(hash(i, 4, 201))
            fill(shade > 0.6 ? 0.8 : 0, shade > 0.6 ? 0.75 : 0, shade > 0.6 ? 0.6 : 0, 0.035 + shade * 0.04)
            c.fill(CGRect(x: CGFloat(hash(i, 1, 201)) * 1024, y: CGFloat(hash(i, 2, 201)) * 512, width: 2 + CGFloat(hash(i, 3, 201)) * 9, height: 10 + CGFloat(hash(i, 5, 201)) * 60))
        }
    }
}

private func leadedGlass() -> CGImage {
    canvas(128, 256) { c in
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let glow = CGGradient(colorSpace: space, colorComponents: [1, 0.96, 0.78, 1, 0.98, 0.76, 0.46, 1, 0.62, 0.35, 0.16, 1], locations: [0, 0.45, 1], count: 3)!
        c.drawRadialGradient(glow, startCenter: CGPoint(x: 64, y: 84), startRadius: 0, endCenter: CGPoint(x: 64, y: 100), endRadius: 176, options: .drawsAfterEndLocation)
        for row in 0..<13 {
            for column in 0..<6 {
                c.setFillColor(red: 0.12, green: 0.05, blue: 0.01, alpha: 0.26 * CGFloat(hash(column, row, 301)))
                c.fill(CGRect(x: column * 22, y: row * 20, width: 22, height: 20))
            }
        }
        c.setStrokeColor(red: 0.10, green: 0.055, blue: 0.035, alpha: 1)
        c.setLineWidth(2.5)
        for x in stride(from: 21, to: 128, by: 21.5) { c.stroke(CGRect(x: x, y: -4, width: 0.1, height: 270)) }
        for y in stride(from: 20, to: 256, by: 20) { c.stroke(CGRect(x: -4, y: CGFloat(y), width: 140, height: 0.1)) }
        c.setLineWidth(10)
        c.stroke(CGRect(x: 64, y: -4, width: 0.1, height: 270))
        c.stroke(CGRect(x: -4, y: 158, width: 140, height: 0.1))
        c.stroke(CGRect(x: 1, y: 1, width: 126, height: 254))
    }
}

private func halo() -> CGImage {
    picture(bytes(128) { x, y in
        let p = P(Float(x) - 63.5, Float(y) - 63.5) / 63.5
        let r = max(0, 1 - simd_length(p))
        return V(1, 0.48, 0.15) * r * r
    }, 128, linear: true)
}

private struct CastleVertex {
    var point: V
    var normal: V
    var tangent: SIMD4<Float>
    var tint: SIMD4<Float>
    var uv: P
    var wear: P
}

private final class CastleMesh {
    let tile: Float
    let grounded: Bool
    var vertices: [CastleVertex] = []
    var indices: [UInt32] = []
    var trim: [UInt32] = []
    var shift = P(0, 0)
    var ground: Float = 0
    var minor = false

    init(_ tile: Float, grounded: Bool = false) {
        self.tile = tile
        self.grounded = grounded
    }

    func link(_ list: [UInt32]) {
        if minor { trim += list } else { indices += list }
    }

    func add(_ p: V, _ n: V, _ t: SIMD4<Float>, _ tint: V, _ uv: P, _ wear: P) {
        var color = tint
        if grounded {
            let rise = p.y - ground
            let moss = 0.5 + 0.5 * sin(p.x * 0.83 + p.z * 1.31) * sin(p.x * 0.37 - p.z * 0.29 + 1.7)
            color *= blend(blend(V(0.46, 0.48, 0.38), V(0.42, 0.52, 0.28), moss), V(1, 1, 1), ramp(-0.4, 2.2 + 1.4 * moss, rise))
        }
        vertices.append(CastleVertex(point: p, normal: n, tangent: t, tint: SIMD4(color, 1), uv: uv, wear: wear))
    }

    func fan(_ first: UInt32, _ count: Int) {
        for i in 1..<UInt32(count - 1) { link([first, first + i, first + i + 1]) }
    }

    func poly(_ points: [V], _ tint: V, _ crown: V? = nil) {
        let cross = simd_cross(points[1] - points[0], points[2] - points[0])
        let size = simd_length(cross)
        if size < 1e-6 { return }
        let n = cross / size
        let flat = abs(n.y) > 0.8
        let t = flat ? east : simd_normalize(simd_cross(up, n))
        let rise = flat ? 1 : 1 / sqrt(1 - n.y * n.y)
        let first = UInt32(vertices.count)
        for (i, p) in points.enumerated() {
            let plain = flat ? P(p.x, p.z) : P(simd_dot(p, t), p.y * rise)
            add(p, n, SIMD4(t, flat && n.y > 0 ? -1 : 1), i > 1 ? crown ?? tint : tint, (plain + shift) / tile, plain / P(23, 25))
        }
        fan(first, points.count)
    }

    func face(_ a: V, _ b: V, _ c: V, _ d: V, _ tint: V, _ crown: V? = nil) {
        let low = min(a.y, b.y), high = max(c.y, d.y)
        if grounded && low < ground + 0.8 && high > ground + 4.2 {
            func cut(_ p: V, _ q: V) -> V { p + (q - p) * max(0, min(1, (ground + 2.8 - p.y) / (q.y - p.y))) }
            let e = cut(a, d), f = cut(b, c)
            poly([a, b, f, e], tint)
            poly([e, f, c, d], tint, crown)
        } else {
            poly([a, b, c, d], tint, crown)
        }
    }

    func prism(_ low: [V], _ high: [V], _ tint: V, _ crown: V? = nil, cap: Bool = true, base: Bool = false, back: Bool = true, small: Bool = false) {
        for i in low.indices {
            let j = (i + 1) % low.count
            if i == 2 && !back { continue }
            minor = small && i > 0
            face(low[i], low[j], high[j], high[i], tint, crown)
        }
        minor = small
        if cap { poly(high, tint) }
        if base { poly(low.reversed(), tint * 0.5) }
        minor = false
    }

    func frustum(_ foot: V, _ width: Float, _ depth: Float, _ topWidth: Float, _ topDepth: Float, _ height: Float, _ tint: V, _ direction: V = south, _ lean: Float = 0, base: Bool = false, back: Bool = true, small: Bool = false) {
        let x = simd_cross(up, direction)
        func ring(_ w: Float, _ d: Float, _ shift: Float, _ h: Float) -> [V] {
            [P(-1, 1), P(1, 1), P(1, -1), P(-1, -1)].map { foot + x * ($0.x * w * 0.5) + direction * ($0.y * d * 0.5 + shift) + up * h }
        }
        prism(ring(width, depth, 0, 0), ring(topWidth, topDepth, lean, height), tint, cap: topWidth > 0.01 && topDepth > 0.01, base: base, back: back, small: small)
    }

    func box(_ center: V, _ width: Float, _ height: Float, _ depth: Float, _ tint: V, _ direction: V = south, back: Bool = true, small: Bool = false) {
        frustum(center - up * height * 0.5, width, depth, width, depth, height, tint, direction, base: center.y - height * 0.5 > ground + 0.1, back: back, small: small)
    }

    func plate(_ center: V, _ width: Float, _ height: Float, _ tint: V, _ direction: V) {
        let x = simd_cross(up, direction) * width * 0.5, y = up * height * 0.5
        poly([center - x - y, center + x - y, center + x + y, center - x + y], tint)
    }

    func extrude(_ shape: [P], _ origin: V, _ direction: V, _ back: Float, _ front: Float, _ tint: V, skip: Set<Int> = [], small: Bool = false) {
        let x = simd_cross(up, direction)
        func at(_ p: P, _ z: Float) -> V { origin + x * p.x + up * p.y + direction * z }
        poly(shape.map { at($0, front) }, tint)
        minor = small
        for i in shape.indices where !skip.contains(i) {
            let p = shape[i], q = shape[(i + 1) % shape.count]
            poly([at(p, back), at(q, back), at(q, front), at(p, front)], tint * 0.86)
        }
        minor = false
    }

    func sleeve(_ foot: V, _ y0: Float, _ r0: Float, _ y1: Float, _ r1: Float, _ count: Int, _ low: V, _ high: V) {
        let mean = (r0 + r1) * 0.5
        let reach = max(r0, r1)
        let slope = sqrt((y1 - y0) * (y1 - y0) + (r1 - r0) * (r1 - r0))
        let first = UInt32(vertices.count)
        for i in 0...count {
            let angle = (Float(i) / Float(count) * 2 - 1) * Float.pi
            let out = V(sin(angle), 0, cos(angle))
            let n = simd_normalize(out * (y1 - y0) + up * (r0 - r1))
            for (y, r, v, tint) in [(y0, r0, y0, low), (y1, r1, y0 + slope, high)] {
                add(foot + up * y + out * r, n, SIMD4(V(cos(angle), 0, -sin(angle)), 1), tint, (P(angle * mean, v) + shift) / tile, P(angle * reach + foot.x, foot.y + y) / P(23, 25))
            }
            if i > 0 {
                let k = first + UInt32(i * 2)
                link([k - 2, k, k + 1, k - 2, k + 1, k - 1])
            }
        }
    }

    func ring(_ center: V, _ inner: Float, _ outer: Float, _ count: Int, _ tint: V, _ facing: Float) {
        let first = UInt32(vertices.count)
        for i in 0...count {
            let angle = (Float(i) / Float(count) * 2 - 1) * Float.pi
            let out = V(sin(angle), 0, cos(angle))
            for r in [inner, outer] {
                let p = center + out * r
                add(p, up * facing, SIMD4(east, -facing), tint, P(p.x, p.z) / tile, P(p.x, p.z) / 23)
            }
            if i > 0 {
                let k = first + UInt32(i * 2)
                link(facing > 0 ? [k - 2, k - 1, k + 1, k - 2, k + 1, k] : [k - 2, k + 1, k - 1, k - 2, k, k + 1])
            }
        }
    }

    func apron(_ center: V, _ inner: Float, _ outer: Float, _ dark: V) {
        let first = UInt32(vertices.count)
        for i in 0...24 {
            let angle = Float(i) / 12 * Float.pi
            let out = V(sin(angle), 0, cos(angle))
            add(center + out * inner, up, SIMD4(east, 1), dark, .zero, .zero)
            add(center + out * outer, up, SIMD4(east, 1), V(1, 1, 1), .zero, .zero)
            if i > 0 {
                let k = first + UInt32(i * 2)
                link([k - 2, k - 1, k + 1, k - 2, k + 1, k])
            }
        }
    }

    func split(_ count: Int, _ region: (V) -> Int) -> [CastleMesh] {
        let parts = (0..<count).map { _ in CastleMesh(tile, grounded: grounded) }
        var remap = [UInt32](repeating: 0, count: vertices.count)
        var owner = [Int8](repeating: -1, count: vertices.count)
        for (small, list) in [(false, indices), (true, trim)] {
            for i in stride(from: 0, to: list.count, by: 3) {
                let known = Int(owner[Int(list[i])])
                let mid = (vertices[Int(list[i])].point + vertices[Int(list[i + 1])].point + vertices[Int(list[i + 2])].point) / 3
                let k = known >= 0 ? known : region(mid)
                let part = parts[k]
                part.minor = small
                for j in i..<i + 3 {
                    let v = Int(list[j])
                    if owner[v] != Int8(k) {
                        owner[v] = Int8(k)
                        remap[v] = UInt32(part.vertices.count)
                        part.vertices.append(vertices[v])
                    }
                    if small { part.trim.append(remap[v]) } else { part.indices.append(remap[v]) }
                }
            }
        }
        return parts
    }

    func node(_ name: String, _ material: SCNMaterial, shadow: Bool) -> SCNNode {
        var low = V(repeating: .infinity), high = V(repeating: -.infinity)
        for v in vertices { low = simd_min(low, v.point); high = simd_max(high, v.point) }
        let middle = (low + high) * 0.5
        for i in vertices.indices { vertices[i].point -= middle }
        let data = vertices.withUnsafeBytes { Data($0) }
        func source(_ semantic: SCNGeometrySource.Semantic, _ path: PartialKeyPath<CastleVertex>, _ count: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: vertices.count, usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4, dataOffset: MemoryLayout<CastleVertex>.offset(of: path)!, dataStride: MemoryLayout<CastleVertex>.stride)
        }
        let sources = [source(.vertex, \.point, 3), source(.normal, \.normal, 3), source(.tangent, \.tangent, 4), source(.color, \.tint, 4), source(.texcoord, \.uv, 2), source(.texcoord, \.wear, 2)]
        func shape(_ list: [UInt32]) -> SCNGeometry {
            let geometry = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: list, primitiveType: .triangles)])
            geometry.materials = [material]
            return geometry
        }
        let geometry = shape(indices + trim)
        if !trim.isEmpty && !indices.isEmpty { geometry.levelsOfDetail = [SCNLevelOfDetail(geometry: shape(indices), worldSpaceDistance: 75)] }
        let node = SCNNode(geometry: geometry)
        node.simdPosition = middle
        node.name = name
        node.castsShadow = shadow
        return node
    }
}

private func tiled(_ property: SCNMaterialProperty, _ image: CGImage) {
    property.contents = image
    property.wrapS = .repeat
    property.wrapT = .repeat
    property.mipFilter = .linear
    property.maxAnisotropy = 4
}

private func mineral(_ surface: StoneSkin, _ wear: CGImage?) -> SCNMaterial {
    let material = SCNMaterial()
    surface.apply(material)
    if let wear {
        tiled(material.multiply, wear)
        material.multiply.mappingChannel = 1
        material.multiply.maxAnisotropy = 1
    }
    return material
}

private func unlit(_ image: CGImage?, _ mode: SCNBlendMode) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.diffuse.contents = image ?? NSColor.white
    material.diffuse.mipFilter = .linear
    material.blendMode = mode
    material.writesToDepthBuffer = mode == .replace
    return material
}

private let clothMotion = """
float loose = _geometry.texcoords[1].x;
float phase = _geometry.texcoords[1].y;
float3 p = _geometry.position.xyz;
float a = p.x * 2.6 - scn_frame.time * 6.1 + phase;
float b = p.x * 4.7 + p.y * 2.1 - scn_frame.time * 8.7 + phase * 1.7;
_geometry.position.z += loose * (sin(a) * 0.30 + sin(b) * 0.12);
_geometry.position.y += loose * sin(a * 0.7 + 1.3) * 0.13;
float slope = loose * (cos(a) * 0.78 + cos(b) * 0.56);
_geometry.normal = normalize(_geometry.normal + float3(-slope, -loose * cos(b) * 0.25, 0.0));
"""

private func bedrockFace() -> StoneSkin {
    bake(1024, 7) { x, y in
        let grain = noise(x, y, 70, 70, 4, 227)
        let broad = noise(x, y, 9, 14, 4, 229)
        let chip = noise(x, y, 24, 34, 3, 231)
        var tone = V(0.465, 0.45, 0.425) * (0.55 + 0.4 * broad + 0.42 * grain)
        tone = blend(tone, V(0.45, 0.47, 0.36), ramp(0.62, 0.78, noise(x, y, 11, 11, 4, 233)) * 0.5)
        return Texel(height: 1.1 + chip * 0.5 + grain * 0.22 + broad * 0.4, color: tone * 0.9, rough: 0.9 - 0.3 * broad)
    }
}

private final class CastleFinish {
    let rubble: SCNMaterial
    let dressed: SCNMaterial
    let roofs: SCNMaterial
    let rock: SCNMaterial
    let cloth = SCNMaterial()
    let shade = unlit(nil, .replace)
    let glass = unlit(leadedGlass(), .replace)
    let contact = unlit(nil, .multiply)
    let glow = unlit(halo(), .add)

    init() {
        nonisolated(unsafe) var skins = [StoneSkin?](repeating: nil, count: 4)
        nonisolated(unsafe) var wear: CGImage?
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 5) { k in
            if k == 4 { wear = weathering(); return }
            let skin = [{ StoneSkin.wall }, { StoneSkin.dressed }, slates, bedrockFace][k]()
            lock.withLock { skins[k] = skin }
        }
        rubble = mineral(skins[0]!, wear)
        dressed = mineral(skins[1]!, wear)
        roofs = mineral(skins[2]!, nil)
        rock = mineral(skins[3]!, nil)
        roofs.isDoubleSided = true
        shade.diffuse.contents = NSColor.black
        cloth.lightingModel = .physicallyBased
        cloth.diffuse.contents = heraldry()
        cloth.diffuse.mipFilter = .linear
        cloth.diffuse.maxAnisotropy = 4
        cloth.roughness.contents = 0.82
        cloth.metalness.contents = 0.0
        cloth.isDoubleSided = true
        cloth.shaderModifiers = [.geometry: clothMotion]
    }
}

private struct RockGround {
    static func height(_ x: Float, _ z: Float) -> Float {
        guard let s = Bedrock.sample(x, z) else { return max(abs(x) - 46.2, -44.2 - z) < 0 ? 0 : alpineHeight(x, z) }
        return s.weight >= 1 ? s.height : alpineHeight(x, z) * (1 - s.weight) + s.height * s.weight
    }

    static func lowest(_ points: [P]) -> Float { points.map { height($0.x, $0.y) }.min() ?? 0 }
}

private final class CastleParts {
    let rubble = CastleMesh(5.2, grounded: true)
    let dressed = CastleMesh(3, grounded: true)
    let roofs = CastleMesh(3.4)
    let rock = CastleMesh(9)
    let glass = CastleMesh(1)
    let glow = CastleMesh(1)
    let cloth = CastleMesh(1)
    let contact = CastleMesh(1)
    let shade = CastleMesh(1)
}

private final class CitadelBuilder {
    let stone = V(1, 1, 1)
    let trim = V(1.06, 1.03, 0.97)
    let shadow = V(0.10, 0.10, 0.11)
    let iron = V(0.09, 0.095, 0.105)
    let timber = V(0.30, 0.225, 0.165)
    var parts = CastleParts()
    var jobs: [(String, CastleParts)] = []
    var rubble: CastleMesh { parts.rubble }
    var dressed: CastleMesh { parts.dressed }
    var roofs: CastleMesh { parts.roofs }
    var glass: CastleMesh { parts.glass }
    var glow: CastleMesh { parts.glow }
    var cloth: CastleMesh { parts.cloth }
    var contact: CastleMesh { parts.contact }
    var shade: CastleMesh { parts.shade }
    var seed: UInt32 = 32675

    func random() -> Float {
        seed = seed &* 1664525 &+ 1013904223
        return Float(seed >> 8) / 16777216
    }

    func spread(_ a: Float, _ b: Float) -> Float { a + (b - a) * random() }
    func variation() -> Float { 0.80 + random() * 0.36 }
    func radial(_ angle: Float) -> V { V(sin(angle), 0, cos(angle)) }

    func level(_ y: Float) {
        rubble.ground = y
        dressed.ground = y
    }

    func mass(_ center: V, _ width: Float, _ height: Float, _ depth: Float, _ direction: V = south) {
        shade.box(center, width - 0.12, height - 0.12, depth - 0.12, .zero, direction)
    }

    func cut(_ center: V, _ width: Float, _ height: Float, _ depth: Float, _ tint: V, _ direction: V = south, back: Bool = false) {
        dressed.shift = P(random(), random()) * 3
        dressed.box(center, width, height, depth, tint * variation(), direction, back: back, small: true)
    }

    func course(_ center: V, _ width: Float, _ height: Float, _ depth: Float, _ direction: V = south) {
        dressed.box(center - up * height * 0.12, width, height * 0.76, depth, trim, direction)
        dressed.frustum(center + up * height * 0.26, width, depth, width, depth - 0.24, height * 0.24, trim, direction)
    }

    func merlon(_ foot: V, _ width: Float, _ height: Float, _ depth: Float, _ direction: V, loop: Bool) {
        let x = simd_cross(up, direction)
        let worn = random()
        let tall = height * (worn < 0.09 ? spread(0.45, 0.7) : spread(0.93, 1.04))
        let tone = stone * variation()
        rubble.shift = P(random(), random()) * 5.2
        let w = width * 0.5, d = depth * 0.5
        let ring = [P(-w, d), P(w, d), P(w, -d), P(-w, -d)]
        let low = ring.map { foot + x * $0.x + direction * $0.y }
        let high = ring.map { foot + x * ($0.x + spread(-0.05, 0.02) * sign($0.x)) + direction * ($0.y - spread(0, 0.04) * sign($0.y)) + up * (tall + (worn < 0.09 ? spread(-0.2, 0.12) : spread(-0.03, 0.03))) }
        rubble.prism(low, high, tone)
        rubble.shift = .zero
        shade.box(foot + up * tall * 0.48, width - 0.1, tall * 0.94, depth - 0.1, .zero, direction)
        if worn >= 0.09 {
            dressed.shift = P(random(), random()) * 3
            let top = foot + up * (tall + 0.02)
            let skew = spread(-0.025, 0.025)
            dressed.frustum(top + x * skew, width + 0.12, depth + 0.13, width + 0.04, 0.12, 0.2, trim * variation(), direction, small: true)
        }
        if loop && worn >= 0.09 {
            for side: Float in [-1, 1] { dressed.plate(foot + up * height * 0.5 + direction * side * (d + 0.012), 0.09, height * 0.5, shadow, direction * side) }
        }
    }

    func sheet(_ rows: Int, _ columns: Int, _ point: (Float, Float) -> V, _ uv: (Float, Float) -> P, _ loose: (Float, Float) -> Float, _ phase: Float, _ tint: V) {
        let first = UInt32(cloth.vertices.count)
        for j in 0...rows {
            for i in 0...columns {
                let s = Float(i) / Float(columns), t = Float(j) / Float(rows)
                let dx = point(s + 0.02, t) - point(s - 0.02, t)
                let dy = point(s, t - 0.02) - point(s, t + 0.02)
                cloth.add(point(s, t), simd_normalize(simd_cross(dx, dy)), SIMD4(simd_normalize(dx), 1), tint, uv(s, t), P(loose(s, t), phase))
                if i > 0 && j > 0 {
                    let k = first + UInt32(j * (columns + 1) + i)
                    let above = k - UInt32(columns + 1)
                    cloth.link([k - 1, k, above, k - 1, above, above - 1])
                }
            }
        }
    }

    func pennant(_ foot: V, _ size: Float) {
        let s = size * 0.72
        dressed.sleeve(foot, -0.2, 0.055, 3.9 * s, 0.03, 6, iron, iron)
        let head = foot + up * 3.72 * s
        let phase = random() * 6.28
        let sag = 0.25 + random() * 0.2
        sheet(4, 12, { a, b in
            let half = 0.5 * (1 - 0.68 * a)
            let ripple = sin(a * 8 + phase) * a * 0.13
            return head + V(2.9 * a, -0.55 - sag * a * a + (0.5 - b) * 2 * half + ripple * 0.3, ripple) * s
        }, { a, b in P(0.5 + a * 0.5, b) }, { a, _ in a * s * 0.8 }, phase, V(repeating: 0.7 + random() * 0.2))
    }

    func banner(_ top: V, _ w: Float) {
        dressed.box(top + up * 0.03, 1.22 * w, 0.09, 0.09, timber, small: true)
        let phase = random() * 6.28
        sheet(8, 5, { a, b in
            let x = a - 0.5
            let length = 1.72 + 0.48 * (1 - abs(x) * 2)
            let fold = (sin(x * 15 + phase) * 0.035 + sin(x * 7 - b * 3) * 0.03) * (0.25 + b)
            return top + V(x * (1 - 0.05 * b), -b * length, 0.05 + fold) * w
        }, { a, b in P(a * 0.5, b) }, { _, b in b * b * 0.16 * w }, phase, V(repeating: 0.7 + random() * 0.2))
    }

    func window(_ center: V, _ direction: V, _ height: Float, _ light: Bool) {
        let w = height * 0.40
        let half = w * 0.5
        let crown = min(half * 1.05, height * 0.3)
        let spring = height * 0.5 - crown
        let jamb = max(0.12, w * 0.24)
        let x = simd_cross(up, direction)
        let tone = trim * variation()
        dressed.shift = P(random(), random()) * 3
        for side: Float in [-1, 1] {
            dressed.box(center + x * side * (half + jamb * 0.5) + up * (spring - height * 0.5) * 0.5 + direction * 0.05, jamb, spring + height * 0.5, 0.24, tone, direction, back: false, small: true)
        }
        let steps = 4
        func arc(_ i: Int, _ extra: Float) -> P {
            let a = Float(i) / Float(steps) * Float.pi
            return P(cos(a) * (half + extra), spring + sin(a) * (crown + extra))
        }
        for i in 0..<steps {
            dressed.extrude([arc(i, jamb), arc(i + 1, jamb), arc(i + 1, 0), arc(i, 0)], center, direction, -0.09, 0.17, tone * (0.86 + 0.24 * random()), skip: [1, 3], small: true)
        }
        dressed.frustum(center - up * (height * 0.5 + 0.12), w + jamb * 3, 0.46, w + jamb * 2.7, 0.32, 0.13, tone, direction, base: true, back: false, small: true)
        var pane = [P(-half, -height * 0.5), P(half, -height * 0.5)]
        for i in 0...steps { pane.append(arc(i, 0)) }
        let tint = light ? V(1.0, 0.56, 0.20) * (0.45 + 0.4 * random()) : V(0.022, 0.030, 0.042)
        let first = UInt32(glass.vertices.count)
        for p in pane {
            glass.add(center + x * p.x + up * p.y + direction * 0.03, direction, SIMD4(x, 1), tint, P(p.x / w + 0.5, 0.5 - p.y / height), .zero)
        }
        glass.fan(first, pane.count)
        if light {
            let reach = P(w * 1.3 + 0.3, height * 0.7 + 0.3)
            let start = UInt32(glow.vertices.count)
            for q in [P(-1, -1), P(1, -1), P(1, 1), P(-1, 1)] {
                glow.add(center + x * q.x * reach.x + up * (q.y * reach.y - height * 0.1) + direction * 0.26, direction, SIMD4(x, 1), V(repeating: 0.12), q * 0.5 + 0.5, .zero)
            }
            glow.fan(start, 4)
        }
    }

    func arrowLoop(_ center: V, _ direction: V) {
        dressed.shift = P(random(), random()) * 3
        dressed.box(center, 0.46, 1.42, 0.13, trim * variation(), direction, back: false, small: true)
        dressed.plate(center + direction * 0.075, 0.11, 1.16, shadow, direction)
        dressed.minor = true
        dressed.plate(center + direction * 0.076 + up * 0.12, 0.32, 0.11, shadow, direction)
        dressed.minor = false
    }

    func scar(_ center: V, _ width: Float, _ height: Float, _ direction: V) {
        let x = simd_cross(up, direction)
        let tone = random() < 0.5 ? V(0.80, 0.84, 0.90) : V(1.12, 1.02, 0.88)
        rubble.shift = P(random(), random()) * 5.2
        let count = 9
        let ring = (0..<count).map { i -> V in
            let a = Float(i) / Float(count) * 2 * Float.pi
            let r = spread(0.72, 1.08)
            return center + direction * 0.018 + x * (cos(a) * width * 0.5 * r) + up * (sin(a) * height * 0.5 * r)
        }
        rubble.poly(ring, tone * variation())
        rubble.shift = .zero
    }

    func spire(_ foot: V, _ r: Float, _ sides: Int) {
        let rise = r * 0.52
        let tone = V(repeating: variation() * 0.8)
        roofs.shift = P(random(), 0) * 3.4
        for (a, b) in [(Float(0), Float(0.5)), (0.5, 1)] {
            roofs.sleeve(foot, a * rise, r * (1 - a) + 0.04, b * rise, r * (1 - b) + 0.04, sides, tone, tone)
        }
        roofs.shift = .zero
        dressed.ring(foot, r * 0.6, r + 0.04, sides, timber * 0.35, -1)
        shade.sleeve(foot, 0, r * 0.95, rise * 0.95, 0.05, 10, .zero, .zero)
    }

    func hoarding(_ foot: V, _ r: Float, _ sides: Int) {
        let tone = timber * variation()
        dressed.shift = P(random(), random()) * 3
        dressed.ring(foot, r - 0.7, r + 0.75, sides, tone * 0.4, -1)
        dressed.sleeve(foot, 0, r + 0.75, 1.75, r + 0.75, sides, tone, tone * 0.8)
        for i in 0..<sides {
            let direction = radial((Float(i) + 0.5) / Float(sides) * 2 * Float.pi)
            let reach = (r + 0.75) * cos(Float.pi / Float(sides))
            dressed.plate(foot + direction * (reach + 0.012) + up * 1.12, 0.52, 0.34, shadow, direction)
            dressed.box(foot + direction * (r + 0.36) - up * 0.16, 0.16, 0.2, 0.9, tone * 0.7, direction, small: true)
        }
        shade.sleeve(foot, 0.05, r + 0.62, 1.7, r + 0.62, 12, .zero, .zero)
        spire(foot + up * 1.75, r + 1.2, sides)
    }

    func drum(_ center: V, _ r: Float, _ h: Float, roofed: Bool = false, flag: Bool = false, foundation: Float = 0, batter: Float = 0.18, lights: Float = 0.5, sides: Int = 0, over: Float = 0) {
        func at(_ y: Float) -> V { center + up * y }
        let count = sides > 0 ? sides : r > 4 ? 28 : 22
        let tone = stone * (0.9 + 0.18 * random())
        let lift = over > 0 ? over : r * 0.15
        level(center.y)
        rubble.shift = P(random(), random()) * 5.2
        let low = -foundation
        let bulge = min(4.2, h * 0.36)
        rubble.sleeve(center, low, r * (1 + batter) + foundation * 0.10, 0, r * (1 + batter), count, tone * 0.92, tone * 0.92)
        rubble.sleeve(center, 0, r * (1 + batter), bulge, r * (1 + batter * 0.14), count, tone, tone)
        rubble.sleeve(center, bulge, r * (1 + batter * 0.14), bulge + 0.5, r, count, tone * 0.9, tone)
        var y = bulge + 0.5
        while y < h - 1.75 {
            let next = min(h - 1.7, y + 5.2)
            rubble.sleeve(center, y, r, next, r, count, tone * spread(0.93, 1.05), tone)
            y = next
        }
        rubble.sleeve(center, h - 1.7, r, h - 0.45, r, count, tone, tone * 0.5)
        rubble.shift = .zero
        let levels = max(1, Int(h / 4))
        for j in 0..<levels {
            for k in 0..<4 {
                let direction = radial((Float(k) * 2 + Float(j % 2)) * Float.pi / 4 + spread(-0.12, 0.12) * (r > 3 ? 1 : 0))
                if direction.z < -0.8 && center.z < -40 { continue }
                let spot = at(h - 1.9 - Float(j) * 3.7) + direction * (r - 0.02)
                if j == 0 && k % 2 == 0 && direction.z > -0.3 { window(spot, direction, 1.15, lights > 0.45) } else if (j + k) % 2 == 0 { arrowLoop(spot, direction) }
            }
        }
        dressed.sleeve(center, h - 0.45, r, h + 0.1, r + lift, count, trim * 0.32, trim * 0.6)
        dressed.sleeve(center, h + 0.02, r + lift + 0.04, h + 0.16, r + lift + 0.04, count, trim, trim)
        rubble.sleeve(center, h + 0.16, r + lift, h + 0.80, r + lift, count, tone, tone)
        dressed.ring(at(h + 0.80), 0, r + lift, count, trim * 0.62, 1)
        shade.sleeve(center, low, r * 0.97, h - 0.35, r * 0.97, 14, .zero, .zero)
        shade.sleeve(center, h - 0.35, r * 0.97, h + 0.1, r + lift * 0.75, 14, .zero, .zero)
        shade.sleeve(center, h + 0.1, r + lift * 0.75, h + 0.74, r + lift * 0.75, 14, .zero, .zero)
        shade.ring(at(h + 0.74), 0, r + lift * 0.75, 14, .zero, 1)
        let brackets = max(12, Int(r * 6))
        for k in 0..<brackets {
            let direction = radial(Float(k) * 2 * Float.pi / Float(brackets))
            dressed.shift = P(random(), random()) * 3
            dressed.frustum(at(h - 0.88) + direction * r, 0.27, 0.14, 0.31, lift * 1.9, 0.98, trim * 0.8 * variation(), direction, 0.02, back: false, small: true)
        }
        if roofed {
            hoarding(at(h + 0.6), r + lift, max(10, count / 2))
        } else {
            let teeth = max(8, Int(2 * Float.pi * (r + lift) / 1.95))
            for k in 0..<teeth {
                let direction = radial(Float(k) * 2 * Float.pi / Float(teeth))
                merlon(at(h + 0.78) + direction * (r + lift - 0.29), 1.08, 0.98, 0.56, direction, loop: k % 2 == 0)
            }
        }
        if flag { pennant(at(h + (roofed ? 4.4 : 0.8)), 1.5) }
        if center.y < 0.5 { contact.apron(center + up * 0.035, r * 1.1, r * 1.18 + 1.5, V(repeating: 0.34)) }
        level(0)
    }

    func wall(_ left: Float, _ right: Float) {
        let width = right - left
        let mid = (right + left) * 0.5
        level(0)
        for row in 0..<3 { rubble.box(V(mid, 1.07 + Float(row) * 2.14, 0), width, 2.14, 3.76, stone) }
        mass(V(mid, 3.5, 0), width, 7, 3.76)
        for z: Float in [-1, 1] {
            let direction = south * z
            rubble.frustum(V(mid, 0, z * 1.88), width, 1.0, width, 0.02, 3.6, stone * 0.95, direction, 0, back: false)
            for _ in 0..<Int(width * 0.55) {
                let size = 0.35 + random() * 0.55
                cut(V(left + size + random() * (width - 2 * size), 3.8 + random() * 2.1, z * 1.87), size, 0.2 + random() * 0.2, 0.07 + random() * 0.05, V(0.80, 0.82, 0.86), direction)
            }
            if width > 5 { scar(V(spread(left + 1.8, right - 1.8), spread(4.6, 5.3), z * 1.88), spread(1.4, 2.8), spread(0.8, 1.5), direction) }
            var x = left + 1.3
            while x < right - 1 {
                if width < 8 || abs(x - mid + 3) > 1 && abs(x - mid - 3) > 1 && abs(x - mid) > 1.4 { arrowLoop(V(x, 4.6, z * 1.86), direction) }
                x += 2.7
            }
            contact.poly(z > 0 ? [V(left, 0.03, 4.3), V(right, 0.03, 4.3), V(right, 0.03, 2.3), V(left, 0.03, 2.3)] : [V(right, 0.03, -4.3), V(left, 0.03, -4.3), V(left, 0.03, -2.3), V(right, 0.03, -2.3)], V(1, 1, 1), V(repeating: 0.28))
        }
        var x = left
        while x < right - 0.01 {
            let part = min(spread(1.4, 2.6), right - x)
            course(V(x + part * 0.5, 6.56 + spread(-0.025, 0.025), 0), part - 0.015, 0.27, 4.08 + spread(-0.06, 0.06))
            x += part
        }
        rubble.box(V(mid, 6.89, 0), width, 0.4, 4.32, stone * 0.9)
        let count = Int((width / 1.7).rounded())
        for z: Float in [-1.85, 1.85] { rubble.box(V(mid, 7.24, z), width, 0.32, 0.5, stone * 0.88) }
        for i in 0..<count {
            let x = left + (Float(i) + 0.5) * width / Float(count)
            for z: Float in [-1.85, 1.85] {
                let direction = south * (z > 0 ? 1 : -1)
                merlon(V(x, 7.05, z), 1.03, 0.98, 0.6, direction, loop: i % 2 == 0)
                dressed.shift = P(random(), random()) * 3
                dressed.frustum(V(x, 5.62, z), 0.34, 0.12, 0.42, 0.6, 0.84, trim * 0.75 * variation(), direction, 0.02, back: false, small: true)
            }
        }
        if width < 8 { return }
        for x in [mid - 3, mid + 3] {
            rubble.box(V(x, 2.7, 2.1), 1.02, 5.4, 1.24, stone * 0.95, back: false)
            mass(V(x, 2.7, 2.1), 1.02, 5.4, 1.24)
            dressed.frustum(V(x, 5.4, 2.1), 1.12, 1.36, 1.02, 0.5, 0.72, trim, south, -0.42, back: false)
            rubble.box(V(x, 0.95, 2.28), 1.34, 1.9, 1.4, stone * 0.92, back: false)
            dressed.frustum(V(x, 1.9, 2.28), 1.4, 1.45, 1.04, 1.1, 0.34, trim, south, -0.16, back: false)
            for row in 0..<7 {
                cut(V(x + (row % 2 == 0 ? -0.33 : 0.33), 2.45 + Float(row) * 0.44, 2.12), 0.42, 0.35, 1.26, trim)
            }
        }
        if abs(mid) == 15 { banner(V(mid, 6.6, 2.98), 1.5) }
    }

    func gate(_ x: Float) {
        level(0)
        rubble.box(V(x, 7.35, 0), 7, 2.7, 3.6, stone * 0.9)
        mass(V(x, 7.35, 0), 7, 2.7, 3.6)
        for i in -4...4 {
            let low = Float(i) * 0.752, high = Float(i) * 0.80
            let key: Float = i == 0 ? 0.16 : 0
            for (direction, sign) in [(south, Float(1)), (-south, Float(-1))] {
                dressed.shift = P(random(), random()) * 3
                dressed.extrude([P(low * sign - 0.367, 0), P(low * sign + 0.367, 0), P(high * sign + 0.39, 0.78 + key), P(high * sign - 0.39, 0.78 + key)], V(x, 6.0, 0), direction, 0, 1.985 + key * 0.5, trim * variation())
            }
        }
        for dx: Float in [-3.44, 3.44] {
            for row in 0..<12 {
                let long: Float = (row % 2 == 0 ? 0.62 : 0.4) + spread(-0.05, 0.08)
                let edge = dx > 0 ? x + 3.5 + long * 0.5 : x - 3.5 - long * 0.5
                cut(V(edge, 0.25 + Float(row) * 0.5, 1.5), long, 0.47, 0.88, trim, back: true)
                cut(V(edge, 0.25 + Float(row) * 0.5, -1.5), long, 0.47, 0.88, trim, back: true)
            }
        }
        course(V(x, 8.68, 0), 7.5, 0.28, 4.13)
        for z: Float in [-1.67, 1.67] { rubble.box(V(x, 8.96, z), 7.2, 0.3, 0.48, stone * 0.88) }
        for j in -2...2 {
            let px = x + Float(j) * 1.45
            merlon(V(px, 8.8, 1.67), 0.85, 0.89, 0.58, south, loop: j % 2 == 0)
            if j % 2 == 0 { arrowLoop(V(px, 7.6, 1.80), south) } else { window(V(px, 7.72, 1.80), south, 0.85, j > 0) }
            cut(V(px + 0.72, 8.36, 1.86), 0.26, 0.36, 0.34, trim)
        }
        for dx: Float in [-6.65, 6.65] {
            let loc = V(x + dx, 0, 0)
            detach("tower\(Int(x / 30 + 1) * 2 + (dx > 0 ? 1 : 0))") {
                drum(loc, 2.48, x == 0 ? 12.4 : 10.5, roofed: x == 0, flag: x == 0 && dx > 0, batter: 0.17)
                if x == 0 { banner(loc + V(0, 8.7, 2.98), 1.4) }
            }
        }
    }

    func detach(_ name: String, _ body: () -> Void) {
        let main = parts
        parts = CastleParts()
        body()
        jobs.append((name, parts))
        parts = main
    }

    func rampart(_ a: P, _ b: P, _ from: Float, _ to: Float, thick: Float = 3.4, batter: Float = 0.10, buttress: Bool = false, inner: Bool = true, openings: Float = 0, age: Float = 0.5) {
        let run = simd_length(b - a)
        let along = (b - a) / run
        let ahead = V(along.x, 0, along.y)
        let out = V(-along.y, 0, along.x)
        let count = max(1, Int((run / 5.2).rounded()))
        let hue = blend(V(0.70, 0.72, 0.75), V(1.10, 1.04, 0.95), age)
        func spot(_ t: Float, _ side: Float) -> P { a + along * (run * t) + P(out.x, out.z) * side }
        for i in 0..<count {
            let t0 = Float(i) / Float(count), t1 = Float(i + 1) / Float(count)
            let top = ((from + (to - from) * (t0 + t1) * 0.5) / 0.6).rounded() * 0.6
            let probes = [t0, (t0 + t1) * 0.5, t1].flatMap { t in [spot(t, thick * 0.5 + 1), spot(t, 0), spot(t, -thick * 0.5)] }
            let ground = RockGround.lowest(probes)
            let foot = min(top - 3, ground - 1.4)
            level(ground)
            let tall = top - foot
            func corner(_ t: Float, _ side: Float, _ y: Float) -> V { let p = spot(t, side); return V(p.x, y, p.y) }
            let tone = hue * spread(0.90, 1.08)
            let knee = min(top - 2.6, foot + tall * 0.62)
            let spreadOut = thick * 0.5 + batter * (knee - foot)
            rubble.prism([corner(t0, spreadOut, foot), corner(t1, spreadOut, foot), corner(t1, -thick * 0.5, foot), corner(t0, -thick * 0.5, foot)],
                         [corner(t0, thick * 0.5, knee), corner(t1, thick * 0.5, knee), corner(t1, -thick * 0.5, knee), corner(t0, -thick * 0.5, knee)], tone, cap: false)
            rubble.prism([corner(t0, thick * 0.5, knee), corner(t1, thick * 0.5, knee), corner(t1, -thick * 0.5, knee), corner(t0, -thick * 0.5, knee)],
                         [corner(t0, thick * 0.5, top), corner(t1, thick * 0.5, top), corner(t1, -thick * 0.5, top), corner(t0, -thick * 0.5, top)], tone, tone * 0.8)
            let mid = corner((t0 + t1) * 0.5, 0, 0)
            let wide = run / Float(count)
            mass(mid + up * (foot + top) * 0.5, wide + 0.1, tall, thick, out)
            dressed.shift = P(random(), random()) * 3
            dressed.frustum(mid + up * (top - 0.42) + out * thick * 0.5, wide, 0.1, wide, 0.62, 0.34, trim * 0.8, out, 0.05, back: false)
            let ledge = mid + up * top + out * (thick * 0.5 + 0.06)
            rubble.box(ledge + up * 0.14, wide, 0.44, 0.56, tone * 0.95, out)
            let teeth = max(1, Int((wide / 1.95).rounded()))
            for k in 0..<teeth {
                merlon(ledge + ahead * ((Float(k) + 0.5) / Float(teeth) - 0.5) * wide + up * 0.34, 1.12, 1.0, 0.56, out, loop: k % 2 == 0)
            }
            if inner { rubble.box(mid + up * (top + 0.42) - out * (thick * 0.5 - 0.2), wide, 0.9, 0.36, tone * 0.9, out) }
            if tall > 6 {
                let h = foot + tall * spread(0.68, 0.8)
                let face = mid + up * h + out * (thick * 0.5 - 0.02)
                if h > knee + 0.7 {
                    if random() < openings { window(face, out, 1.1, true) } else if i % 2 == 0 { arrowLoop(face, out) }
                }
                if random() < 0.45 && top - knee > 3 { scar(mid + ahead * spread(-1, 1) + up * (knee + (top - knee) * 0.45) + out * thick * 0.5, spread(1.6, 3.6), spread(0.9, 1.8), out) }
                if random() < 0.35 { drain(face - up * 1.8 + ahead * 1.6, out) }
            }
            if buttress && i > 0 {
                let base = corner(t0, 0, 0)
                let high = foot + tall * spread(0.68, 0.84)
                pier(base + out * thick * 0.5, foot, high, spread(1.5, 2.1), 1.1 + tall * 0.13, out)
            }
        }
        level(0)
    }

    func pier(_ at: V, _ foot: Float, _ top: Float, _ width: Float, _ depth: Float, _ out: V) {
        let base = V(at.x, foot, at.z)
        let tall = top - foot
        rubble.shift = P(random(), random()) * 5.2
        rubble.frustum(base, width * 1.12, depth * 2, width, depth * 0.72, tall, stone * variation(), out, 0, back: false)
        rubble.shift = .zero
        dressed.frustum(base + up * tall, width + 0.1, depth * 0.74, width, 0.1, depth * 0.5, trim * 0.9, out, -depth * 0.3, back: false)
        shade.frustum(base, width, depth * 1.85, width * 0.9, depth * 0.6, tall * 0.98, .zero, out)
    }

    func drain(_ at: V, _ out: V) {
        dressed.box(at + out * 0.22, 0.3, 0.2, 0.6, trim * 0.7, out, small: true)
        stain(at - up * 0.1, 0.7, 4.2, 0.45, out)
    }

    func stain(_ top: V, _ width: Float, _ length: Float, _ dark: Float, _ out: V) {
        let x = simd_cross(up, out) * width * 0.5
        let p = top + out * 0.03
        contact.poly([p - x * 0.5 - up * length, p + x * 0.6 - up * length, p + x, p - x], V(1, 1, 1), V(repeating: dark))
    }

    func block(_ center: P, _ width: Float, _ depth: Float, _ foot: Float, _ top: Float, _ direction: V, batter: Float = 0.05, pilasters: Int = 3, lit: Float = 0.5, crowned: Bool = true, rows: ClosedRange<Float>? = nil) {
        let x = simd_cross(up, direction)
        let base = V(center.x, foot, center.y)
        let tall = top - foot
        level(foot + 1.4)
        let knee = tall * 0.55
        let grow = batter * knee * 2
        rubble.shift = P(random(), random()) * 5.2
        rubble.frustum(base, width + grow, depth + grow, width, depth, knee, stone * 0.96, direction)
        rubble.shift = .zero
        var y = knee
        while y < tall - 0.1 {
            let next = min(tall, y + 6.2)
            rubble.shift = P(random(), 0) * 5.2
            rubble.box(base + up * (y + next) * 0.5, width, next - y, depth, stone * spread(0.93, 1.05), direction)
            if next < tall { course(base + up * next, width + 0.34, 0.3, depth + 0.34, direction) }
            y = next
        }
        rubble.shift = .zero
        mass(base + up * tall * 0.5, width, tall, depth, direction)
        for (d, w, r) in [(direction, width, depth * 0.5), (-direction, width, depth * 0.5), (x, depth, width * 0.5), (-x, depth, width * 0.5)] {
            let side = simd_cross(up, d)
            if d.z < -0.7 { continue }
            for k in 0...pilasters {
                let s = Float(k) / Float(pilasters) - 0.5
                let high = tall - (k == 0 || k == pilasters ? 0.8 : spread(2.5, 6))
                pier(base + side * s * (w - 1.7) + d * r, foot, foot + high, 1.7, 0.7 + tall * 0.045, d)
            }
            let range = rows ?? (foot + knee * 0.9)...(top - 2.4)
            var h = top - 3.1
            let face = d.z > 0.5
            for k in 0..<pilasters {
                let s = (Float(k) + 0.5) / Float(pilasters) - 0.5
                let spot = base + side * s * (w - 1.7) + d * r
                if face || k == 0 { window(V(spot.x, h, spot.z), d, 1.7, face && Float(k) < Float(pilasters) * lit * 1.3) }
            }
            h -= 5.2
            let stair = base + side * (0.5 / Float(pilasters) - 0.5 + 0.04) * (w - 1.7) + d * r
            var turn: Float = 0
            while h > range.lowerBound {
                arrowLoop(V(stair.x, h, stair.z) + side * (turn - 0.5) * 0.9, d)
                if face && tall > 24 && turn > 0.5 {
                    let hall = base + side * (0.5 - 1 / Float(pilasters)) * (w - 1.7) * 0.55 + d * r
                    window(V(hall.x, h, hall.z), d, 1.3, random() < lit)
                    if pilasters > 2 { window(V(hall.x, h, hall.z) + side * 2.1, d, 1.3, random() < lit) }
                }
                turn = 1 - turn
                h -= 4.4
            }
            if h < top - 6 { scar(base + side * spread(-0.3, 0.3) * w + d * r + up * tall * 0.72, 3.4, 2.2, d) }
            if crowned {
                let brackets = Int(w / 1.25)
                for k in 0..<brackets {
                    let s = ((Float(k) + 0.5) / Float(brackets) - 0.5) * w
                    dressed.shift = P(random(), random()) * 3
                    dressed.frustum(base + side * s + d * r + up * (tall - 1.15), 0.34, 0.14, 0.4, 1.2, 1.05, trim * 0.78 * variation(), d, 0.05, back: false, small: true)
                }
                let teeth = max(2, Int((w + 1.2) / 2.0))
                for k in 0..<teeth {
                    let s = ((Float(k) + 0.5) / Float(teeth) - 0.5) * (w + 0.9)
                    merlon(base + side * s + d * (r + 0.34) + up * (tall + 0.75), 1.16, 1.05, 0.6, d, loop: k % 2 == 0)
                }
            }
        }
        if crowned {
            rubble.box(base + up * (tall + 0.4), width + 1.24, 0.92, depth + 1.24, stone * 0.92, direction)
            mass(base + up * (tall + 0.4), width + 1.24, 0.92, depth + 1.24, direction)
        }
        level(0)
    }

    func gable(_ center: V, _ width: Float, _ depth: Float, _ direction: V, pitch: Float = 0.5) {
        let x = simd_cross(up, direction)
        let rise = depth * 0.5 * pitch
        let ridge = center + up * rise
        let tone = V(repeating: variation() * 0.85)
        for sign: Float in [-1, 1] {
            let eave = center + direction * sign * (depth * 0.5 + 0.45) - up * 0.45 * pitch
            let half = x * (width * 0.5 + 0.2) * sign
            roofs.shift = P(random(), random()) * 3.4
            roofs.poly([eave - half, eave + half, ridge + half, ridge - half], tone * 0.9, tone)
            let end = x * sign
            rubble.extrude([P(-depth * 0.5, 0), P(depth * 0.5, 0), P(0, rise * 0.98)], center + end * width * 0.5, end, -0.4, 0, stone * 0.92)
        }
        roofs.shift = .zero
        dressed.box(ridge + up * 0.04, width + 0.4, 0.18, 0.3, iron * 2, direction)
        shade.extrude([P(-depth * 0.46, 0), P(depth * 0.46, 0), P(0, rise * 0.9)], center, x, -width * 0.48, width * 0.48, .zero)
    }

    func chimney(_ foot: V, _ height: Float) {
        rubble.box(foot + up * height * 0.5, 0.95, height, 0.8, stone * 0.8)
        dressed.box(foot + up * (height + 0.08), 1.1, 0.16, 0.95, trim * 0.7)
        mass(foot + up * height * 0.5, 0.95, height, 0.8)
    }

    func hall(_ center: P, _ width: Float, _ depth: Float, _ foot: Float, _ top: Float, _ direction: V, pitch: Float = 0.55, lit: Float = 0.6) {
        block(center, width, depth, foot, top, direction, batter: 0.06, pilasters: max(2, Int(width / 4.6)), lit: lit, crowned: false)
        gable(V(center.x, top, center.y), width, depth, direction, pitch: pitch)
        chimney(V(center.x + simd_cross(up, direction).x * width * 0.28, top + 0.4, center.y - 0.6), depth * 0.5 * pitch + 1.2)
    }

    func stair(_ a: V, _ b: V, _ width: Float) {
        let flat = V(b.x - a.x, 0, b.z - a.z)
        let run = simd_length(flat)
        let ahead = flat / run
        let side = simd_cross(up, ahead)
        let count = max(1, Int((run / 3.4).rounded()))
        for i in 0..<count {
            let t0 = Float(i) / Float(count), t1 = Float(i + 1) / Float(count)
            let p = a + (b - a) * t0, q = a + (b - a) * t1
            let probes = [p + side * width * 0.5, p - side * width * 0.5, q + side * width * 0.5, q - side * width * 0.5]
            let ground = RockGround.lowest(probes.map { P($0.x, $0.z) })
            let foot = min(min(p.y, q.y) - 0.4, ground - 1)
            level(ground)
            let grow: Float = 0.06
            func at(_ o: V, _ s: Float, _ y: Float) -> V { V(o.x + side.x * s, y, o.z + side.z * s) }
            let half = width * 0.5
            let wide = half + grow * (min(p.y, q.y) - foot)
            let ring = [at(p, wide, foot), at(q, wide, foot), at(q, -wide, foot), at(p, -wide, foot)]
            let top = [at(p, half, p.y), at(q, half, q.y), at(q, -half, q.y), at(p, -half, p.y)]
            let order = simd_dot(simd_cross(ring[1] - ring[0], up), side) > 0
            rubble.prism(order ? ring : ring.reversed(), order ? top : top.reversed(), stone * spread(0.9, 1.05), cap: false)
            shade.prism(order ? ring : ring.reversed(), (order ? top : top.reversed()).map { $0 - up * 0.15 }, .zero)
            let steps = max(1, Int((abs(q.y - p.y) / 0.36).rounded()))
            for s in 0..<steps {
                let u = (Float(s) + 0.5) / Float(steps)
                let m = p + (q - p) * u
                dressed.shift = P(random(), random()) * 3
                dressed.box(V(m.x, m.y - 0.1, m.z), width - 0.5, 0.36, run / Float(count) / Float(steps) + 0.02, trim * variation(), ahead)
            }
            for s: Float in [-1, 1] {
                let o = side * s * (half - 0.2)
                let ins = [p + o + side * 0.2, q + o + side * 0.2, q + o - side * 0.2, p + o - side * 0.2]
                let list = order ? ins : ins.reversed()
                rubble.prism(list.map { $0 - up * 0.2 }, list.map { $0 + up * 0.95 }, stone * 0.92)
            }
        }
        level(0)
    }

    func door() {
        dressed.box(V(0, 1.75, -32.36), 5.3, 3.5, 0.34, shadow)
        let half: Float = 2.5
        func arch(_ i: Int, _ extra: Float) -> P {
            let a = Float(i) / 13 * Float.pi
            return P(cos(a) * (half + extra), 3.2 + sin(a) * (1.25 + extra))
        }
        var hollow = [P(-half, 0), P(half, 0)]
        for i in 0...13 { hollow.append(arch(i, 0)) }
        dressed.extrude(hollow, V(0, 0, -32.5), south, 0, 0.36, shadow)
        for i in -6...6 {
            let x = Float(i) * 0.38
            let top = 3.2 + 1.25 * sqrt(max(0, 1 - (x / half) * (x / half)))
            cut(V(x, top * 0.5, -32.08), 0.355, top, 0.14, timber)
        }
        for y: Float in [0.67, 2.0, 3.25] {
            dressed.box(V(0, y, -31.98), 4.7, 0.17, 0.09, iron)
            for i in -6...6 { dressed.frustum(V(Float(i) * 0.38, y - 0.045, -31.92), 0.09, 0.07, 0.05, 0.03, 0.09, iron * 1.6, small: true) }
        }
        dressed.box(V(0, 2.1, -31.96), 0.07, 4.2, 0.1, iron)
        for i in 0..<13 {
            dressed.shift = P(random(), random()) * 3
            dressed.extrude([arch(i, 0.42), arch(i + 1, 0.42), arch(i + 1, 0), arch(i, 0)], V(0, 0, -32.5), south, 0, i == 6 ? 0.92 : 0.8, trim * variation())
        }
        for side: Float in [-1, 1] {
            for row in 0..<7 { cut(V(side * 2.71, 0.23 + Float(row) * 0.457, -32.1), 0.42, 0.44, 0.8, trim) }
        }
        for i in 0..<4 {
            let z = -30.15 - Float(i) * 0.46
            let width = 8 - Float(i) * 0.4
            for part in 0..<5 {
                dressed.shift = P(random(), random()) * 3
                dressed.box(V((Float(part) - 2) * width / 5, 0.12 * Float(i), z), width / 5 - 0.012, 0.24, 1, trim * 1.1)
            }
        }
    }

    func forecourt() {
        level(0)
        rubble.box(V(0, 5, -39.5), 34, 10, 14, stone * 0.95)
        mass(V(0, 5, -39.5), 34, 10, 14)
        for side: Float in [-1, 1] { course(V(side * 10.1, 1.2, -39.5), 14.2, 0.4, 14.6) }
        course(V(0, 9.8, -39.5), 34.6, 0.4, 14.6)
        for i in -8...8 {
            let x = Float(i) * 1.95
            merlon(V(x, 10.05, -32.48), 1.08, 1.0, 0.7, south, loop: i % 2 == 0)
            cut(V(x + 0.97, 9.38, -32.35), 0.28, 0.42, 0.42, trim)
            if i % 2 == 0 { window(V(x + spread(-0.3, 0.3), 7.5, -32.48), south, 1.45, random() < 0.6) }
            if abs(i) > 2 && i % 3 == 0 { arrowLoop(V(x, 3.4, -32.46), south) }
        }
        for x: Float in [-16.2, -9.4, 9.4, 16.2] { pier(V(x, 0, -32.5), -0.3, x.magnitude > 12 ? 9.2 : 7.4, 1.7, 1.2, south) }
        rubble.box(V(0, 10.22, -32.48), 34, 0.44, 0.5, stone * 0.88)
        contact.poly([V(-17, 0.03, -30), V(17, 0.03, -30), V(17, 0.03, -32.3), V(-17, 0.03, -32.3)], V(1, 1, 1), V(repeating: 0.28))
        for side: Float in [-1, 1] {
            drum(V(side * 5.3, 0, -33.4), 2.32, 14.2, roofed: false, lights: 0.6)
            banner(V(side * 5.3, 9.6, -30.95), 1.8)
        }
        drum(V(-18.6, 0, -37), 3.5, 15.6, roofed: true, lights: 0.6)
        block(P(19.6, -38.4), 8.4, 9.6, -0.6, 18.4, south, batter: 0.045, pilasters: 2)
        door()
    }

    func wards() {
        rampart(P(-46.4, -41.8), P(-33, -40.6), 9.6, 9.6, thick: 3.4, batter: 0.16, buttress: true, age: 0.2)
        rampart(P(31, -41.8), P(39.5, -41.2), 7.2, 7.2, thick: 3.0, batter: 0.2, buttress: true, age: 0.8)
        rampart(P(-49.6, -9), P(-50.4, -24), 14.4, 15.6, thick: 2.6, batter: 0.05, age: 0.35)
        rampart(P(50.2, -40), P(49.8, -21), 21, 18.6, thick: 2.6, batter: 0.05, age: 0.65)
        stair(V(-21.6, 0.2, -39.6), V(-33.6, 9.4, -39.2), 2.2)
        stair(V(-34, 9.6, -43.2), V(-44, 13.8, -46.4), 2.2)
        for sign: Float in [-1, 1] { drum(V(sign * 46, 0, 0), 3.7, 13.5, foundation: 0, batter: 0.16, lights: 0.4) }
        for i in 0..<11 {
            let x: Float = i < 6 ? -24 - Float(i) * 0.4 : 24.5 + Float(i - 6) * 4.4
            shelf(P(x + spread(-1, 1), -43.2), spread(2.4, 4.6), spread(1.4, 2.6), spread(0.7, 2.6))
        }
    }

    func shelf(_ center: P, _ width: Float, _ depth: Float, _ height: Float) {
        let mesh = parts.rock
        let count = 9
        let turn = spread(-0.3, 0.3)
        let y = RockGround.height(center.x, center.y)
        var rings: [[V]] = []
        var out: Float = 1
        let layers = max(2, Int(height / 0.38) + 1)
        let radii = (0..<count).map { _ in spread(0.74, 1.12) }
        for j in 0...layers {
            let h = Float(j) / Float(layers) * height
            for step in 0..<(j == layers ? 1 : 2) {
                if step == 1 { out -= spread(0.03, 0.17) }
                rings.append((0..<count).map { i in
                    let a = Float(i) / Float(count) * 2 * Float.pi + turn
                    let c = cos(a), s = sin(a)
                    let square = 1 / max(abs(c), abs(s)) * 0.55 + 0.45
                    let r = radii[i] * out * square + spread(-0.03, 0.03)
                    let q = V(center.x + c * r * width * 0.5, 0, center.y + s * r * depth * 0.5)
                    return q + up * (y + h - (j == 0 && step == 0 ? 0.5 : 0) - (q.x * 0.135 - q.z * 0.085 - center.x * 0.135 + center.y * 0.085))
                })
            }
        }
        let tone = V(1, 0.98, 0.95) * spread(0.72, 0.98)
        mesh.shift = P(random(), random()) * 9
        for j in 1..<rings.count {
            for i in 0..<count {
                let k = (i + 1) % count
                mesh.poly([rings[j - 1][k], rings[j - 1][i], rings[j][i], rings[j][k]], tone * (j < 3 ? 0.72 : 1))
            }
        }
        mesh.poly(rings.last!.reversed(), blend(tone, V(0.42, 0.52, 0.27), 0.45))
        mesh.shift = .zero
    }

    func skirting() {
        let gaps: [Float] = [-30, 0, 30]
        for side: Float in [-1, 1] {
            var x: Float = -46
            while x < 46 {
                let wide = spread(1.0, 3.4)
                let mid = x + wide * 0.5
                x += wide * spread(0.7, 1.7)
                if gaps.contains(where: { abs(mid - $0) < 4.6 + wide * 0.5 }) || abs(abs(mid) - 40.7) < 2 + wide * 0.5 { continue }
                let bastion = [Float(-36.65), -23.35, -6.65, 6.65, 23.35, 36.65, -15, 15].contains { abs(mid - $0) < 2.6 }
                let z: Float = bastion ? 3.05 : 2.5
                shelf(P(mid, side * z), wide, spread(0.7, 1.2), spread(0.18, 0.75))
            }
            for lane in gaps {
                for dx: Float in [-1, 1] { shelf(P(lane + dx * 4.9, side * 3.0), 1.3, 1.0, spread(0.5, 0.85)) }
            }
            for x: Float in [-43.4, -18.6, 12.2, 25, 38.3] {
                drain(V(x, 2.1, side * 2.28), south * side)
                stain(V(x, 0.05, side * 2.4) + up * 1.9, 0.6, 1.9, 0.4, south * side)
            }
            for x in stride(from: Float(-44), to: 44, by: 3.1) {
                let far = spread(4.6, 6.4), wide = spread(2.2, 4), dark = V(0.62, 0.58, 0.52)
                let q = side > 0 ? [V(x - wide, 0.028, far), V(x + wide, 0.028, far), V(x + wide * 0.8, 0.028, 2.4), V(x - wide * 0.8, 0.028, 2.4)]
                    : [V(x + wide, 0.028, -far), V(x - wide, 0.028, -far), V(x - wide * 0.8, 0.028, -2.4), V(x + wide * 0.8, 0.028, -2.4)]
                contact.poly(q, V(1, 1, 1), dark)
            }
        }
    }

    func flanks() {
        let west = RockGround.lowest([P(-55, 2), P(-61, 2), P(-55, -10), P(-61, -10), P(-58, -4)])
        block(P(-56.2, -5), 12.5, 13, west - 2, 21.5, simd_normalize(V(-0.12, 0, 1)), batter: 0.09, pilasters: 3, lit: 0.35)
        let east = RockGround.lowest([P(50, 4), P(62, 4), P(56, -1), P(56, 7), P(62, -8)])
        drum(V(56.5, east, -3.5), 7.2, 23.5 - east, foundation: 3, batter: 0.2, lights: 0.4, over: 0.7)
        rampart(P(-66.5, -27), P(-60.5, -11), 29, 21, thick: 3.2)
        let watch = RockGround.lowest([P(-70, -26), P(-63, -26), P(-70, -34), P(-63, -34)])
        block(P(-67, -30.5), 7.4, 7.4, watch - 2, 41, simd_normalize(V(0.25, 0, 1)), batter: 0.045, pilasters: 1, lit: 0.4)
        rampart(P(-66, -58), P(-68, -34), 37, 31, thick: 3.2)
        rampart(P(66, -31), P(61.5, -9), 31, 23, thick: 3.4)
        let drumBase = RockGround.lowest([P(60, -36), P(74, -36), P(67, -29), P(67, -43)])
        drum(V(66.8, drumBase, -36.5), 6.2, 39 - drumBase, roofed: true, foundation: 4, batter: 0.16, lights: 0.4, over: 0.6)
        rampart(P(68, -57), P(68, -42), 41, 34, thick: 3.4)
    }

    func terraces() {
        let line: [(P, Float)] = [(P(-49, -51), 21), (P(-31, -49.2), 20.4), (P(-19, -52.6), 18.6), (P(-3, -50.2), 18), (P(12, -54.2), 18), (P(31, -50.6), 20.4), (P(49.6, -48.6), 24)]
        for i in 1..<line.count { rampart(line[i - 1].0, line[i].0, line[i - 1].1, line[i].1, thick: 3.4, batter: 0.12, buttress: i % 2 == 0, age: hash(i, 3, 91)) }
        func planted(_ p: P, _ r: Float, _ top: Float, _ roofed: Bool) {
            let base = RockGround.lowest([p + P(0, r), p + P(r, 0), p - P(r, 0), p - P(0, r)])
            drum(V(p.x, base, p.y), r, top - base, roofed: roofed, foundation: 4, batter: 0.16, lights: 0.5, over: 0.55)
        }
        planted(P(-31, -49), 4.4, 26, false)
        planted(P(49.6, -48.6), 5.2, 32, false)
        planted(P(31, -51), 3.2, 25, false)
        hall(P(-8, -57), 17, 8.4, 11, 20.6, simd_normalize(V(0.06, 0, 1)))
        hall(P(28, -58.6), 14, 7.6, 11, 21.4, simd_normalize(V(-0.08, 0, 1)), pitch: 0.48)
        stair(V(-22, 13.6, -56), V(-37, 23.4, -65), 2.8)
        let upper: [(P, Float)] = [(P(-57, -51), 35), (P(-44, -65), 33), (P(-27, -71), 29.4), (P(-11, -67.4), 28.2), (P(6, -73), 27.6), (P(24, -69), 29.4), (P(37, -64), 36), (P(52, -59), 41), (P(66, -57), 41)]
        for i in 1..<upper.count { rampart(upper[i - 1].0, upper[i].0, upper[i - 1].1, upper[i].1, thick: 3.6, batter: 0.12, buttress: i % 2 == 1, age: hash(i, 4, 92)) }
        planted(P(-11, -67), 3.6, 31, false)
        planted(P(24, -68.4), 4.4, 34.5, false)
        planted(P(38, -63.6), 5.4, 45, false)
        hall(P(-26, -76.5), 17, 8.6, 20, 31.4, simd_normalize(V(0.10, 0, 1)), pitch: 0.45)
        let west = simd_normalize(V(0.22, 0, 1))
        block(P(-58, -68), 13, 12, 30, 53, west, batter: 0.06, pilasters: 2, lit: 0.45)
        block(P(-47.5, -72), 8, 10, 26, 43, west, batter: 0.06, pilasters: 1, lit: 0.5)
        planted(P(-66, -60), 4.2, 47, true)
    }

    func summit() {
        let face = simd_normalize(V(-0.14, 0, 1))
        block(P(58, -80), 25, 18, 36, 78, face, batter: 0.06, pilasters: 4, lit: 0.42)
        gable(V(58, 78.6, -80), 18, 11, face, pitch: 0.42)
        block(P(42.6, -76.5), 11.5, 14, 30, 60, face, batter: 0.06, pilasters: 2, lit: 0.45)
        block(P(73.5, -75), 12, 13, 30, 57.5, face, batter: 0.06, pilasters: 2, lit: 0.4)
        drum(V(69.8, 54, -72.4), 3.2, 31, flag: true, batter: 0.02, lights: 0.5, over: 0.5)
        drum(V(48, 50, -72.6), 2.4, 19.5, roofed: true, batter: 0.02, lights: 0.5, over: 0.45)
        for x: Float in [38, 46.5, 54, 62, 70, 78] {
            let z: Float = -69.5 + (x - 58) * 0.14
            let foot = RockGround.lowest([P(x - 1.5, z + 6), P(x + 1.5, z + 6), P(x, z + 3)])
            pier(V(x, 0, z), foot - 2, spread(48, 55), 2.6, 5.4, face)
        }
    }

    func bedrock() {
        func axis(_ low: Float, _ high: Float, _ fineLow: Float, _ fineHigh: Float) -> [Float] {
            var list: [Float] = []
            var v = low
            while v < high - 0.01 { list.append(v); v += v < fineLow - 0.01 || v >= fineHigh - 0.01 ? 2.4 : 1.1 }
            return list + [high]
        }
        let xs = axis(-106, 106, -80, 80), zs = axis(-134, 15, -99.2, 4)
        let width = xs.count
        var points = [V](repeating: .zero, count: width * zs.count)
        var tones = [V](repeating: .one, count: points.count)
        points.withUnsafeMutableBufferPointer { p in
            tones.withUnsafeMutableBufferPointer { t in
                nonisolated(unsafe) let place = p
                nonisolated(unsafe) let tone = t
                DispatchQueue.concurrentPerform(iterations: zs.count) { j in
                    for i in 0..<width {
                        let x = xs[i], z = zs[j]
                        let h = RockGround.height(x, z)
                        let g = P(RockGround.height(x + 0.7, z) - RockGround.height(x - 0.7, z), RockGround.height(x, z + 0.7) - RockGround.height(x, z - 0.7)) / 1.4
                        let steep = simd_length(g)
                        var q = V(x, h, z)
                        let bed = simd_dot(q, Bedrock.bedding)
                        if steep > 0.5 {
                            let layer = bed / 1.35
                            let part = layer - floor(layer)
                            let lip = hash(Int(floor(layer)), 5, 77) * 0.9 + ramp(0.7, 1, part) * 0.5 - 0.5
                            let joint = Bedrock.noise(x * 0.42 + floor(layer) * 7, z * 0.42) - 0.5
                            let push = (lip + joint * 1.2) * min(1, steep - 0.5)
                            q.x -= g.x / steep * push
                            q.z -= g.y / steep * push
                        }
                        if max(abs(x) - 46.2, -44.2 - z) < 0.5 { q.y -= 0.6 }
                        let edge = Bedrock.weight(x, z)
                        q.y -= 0.8 * (1 - ramp(0.05, 0.4, edge))
                        place[j * width + i] = q
                        let s = Bedrock.sample(x, z)
                        let damp = s?.drain ?? 0, fresh = s?.cut ?? 0, loose = s?.scree ?? 0
                        let flat = 1 - ramp(0.45, 1.1, steep)
                        var c = V(repeating: 0.82 + 0.36 * hash(Int(floor(bed / 2.7)), 9, 4)) * (0.8 + 0.4 * Bedrock.noise(x * 0.11, z * 0.11 + 5))
                        c = blend(c, c * V(1.08, 1.05, 1.0), fresh * 0.5)
                        c = blend(c, V(0.42, 0.52, 0.27) * (0.7 + 0.6 * Bedrock.noise(x * 0.5, z * 0.5)), flat * (1 - loose) * ramp(0.35, 0.6, Bedrock.noise(x * 0.17 + 8, z * 0.17)) * 0.85)
                        tone[j * width + i] = c * (1 - 0.45 * damp)
                    }
                }
            }
        }
        var normals = [V](repeating: .zero, count: points.count)
        var cells: [(Int, Int, Int)] = []
        for j in 1..<zs.count {
            for i in 1..<width {
                if max(abs(xs[i - 1]), abs(xs[i])) < 46.6 && zs[j - 1] > -44.6 { continue }
                let k = j * width + i
                let list = (i + j) % 2 == 0 ? [(k - width - 1, k - 1, k), (k - width - 1, k, k - width)] : [(k - width - 1, k - 1, k - width), (k - 1, k, k - width)]
                for (a, b, c) in list {
                    let n = simd_cross(points[b] - points[a], points[c] - points[a])
                    normals[a] += n; normals[b] += n; normals[c] += n
                    cells.append((a, b, c))
                }
            }
        }
        let mesh = parts.rock
        var shared: [Int: UInt32] = [:]
        for (a, b, c) in cells {
            let n = simd_normalize(simd_cross(points[b] - points[a], points[c] - points[a]))
            let kind = abs(n.y) > 0.62 ? 0 : abs(n.x) > abs(n.z) ? (n.x > 0 ? 1 : 2) : (n.z > 0 ? 3 : 4)
            let t = [east, V(0, 0, -1), V(0, 0, 1), east, -east][kind]
            for k in [a, b, c] {
                let key = k * 5 + kind
                if let known = shared[key] { mesh.indices.append(known); continue }
                let p = points[k]
                let plain = kind == 0 ? P(p.x, p.z) : P(simd_dot(p, t), simd_dot(p, Bedrock.bedding))
                let normal = simd_normalize(simd_normalize(normals[k]) + n * 0.7)
                shared[key] = UInt32(mesh.vertices.count)
                mesh.indices.append(UInt32(mesh.vertices.count))
                mesh.add(p, normal, SIMD4(t, kind == 0 ? -1 : 1), tones[k], plain / mesh.tile, plain / P(23, 25))
            }
        }
    }

    func litter() {
        for _ in 0..<150 {
            let x = random() * 88 - 44
            let side: Float = random() < 0.5 ? -1 : 1
            if [-30, 0, 30].contains(where: { abs(x - Float($0)) < 4.3 }) { continue }
            let size = 0.10 + random() * random() * 0.5
            dressed.shift = P(random(), random()) * 3
            dressed.frustum(V(x, -0.05, side * (2.6 + random() * 1.0)), size * 1.5, size, size * (0.7 + random() * 0.4), size * 0.55, size * 0.7, stone * variation(), radial(random() * 6.28), size * 0.1, small: true)
        }
    }

    func assemble() {
        for (a, b) in [(Float(-47), Float(-33.5)), (-26.5, -20), (-10, -3.5), (3.5, 10), (20, 26.5), (33.5, 47)] { wall(a, b) }
        for (i, x) in [Float(-15), 15].enumerated() {
            detach("breach\(i)") {
                wall(x - 5, x + 5)
                drum(V(x, 0, 0), 2.52, 9.4, batter: 0.16)
            }
        }
        for x: Float in [-30, 0, 30] { gate(x) }
        litter()
        skirting()
        forecourt()
        wards()
        flanks()
        terraces()
        summit()
        bedrock()
        jobs.append(("", parts))
    }

    static func region(_ p: V) -> Int {
        if p.z > -7 && abs(p.x) < 47.5 { return p.x < -16 ? 0 : p.x < 16 ? 1 : 2 }
        if abs(p.x) > 46 && p.z > -47 { return p.x < 0 ? 3 : 4 }
        if p.z > -46.5 { return 5 }
        if p.x > 36 && p.z < -56 { return 8 }
        return p.x < 0 ? 6 : 7
    }

    func build() -> SCNNode {
        let root = SCNNode()
        root.name = "Vesper Reach"
        nonisolated(unsafe) var finish: CastleFinish?
        nonisolated(unsafe) let me = self
        DispatchQueue.concurrentPerform(iterations: 2) { k in
            Offstage.build { if k == 0 { finish = CastleFinish() } else { me.assemble() } }
        }
        guard let finish else { return root }
        var pieces: [(Int, String, CastleMesh, SCNMaterial, Int, Bool)] = []
        for (n, job) in jobs.enumerated() {
            let p = job.1
            for (name, mesh, material, order, shadow) in [
                ("Weathered masonry", p.rubble, finish.rubble, 0, false), ("Dressed stone", p.dressed, finish.dressed, 0, false),
                ("Slate roofs", p.roofs, finish.roofs, 0, false), ("Bedrock", p.rock, finish.rock, 0, true),
                ("Storm banners", p.cloth, finish.cloth, 0, true), ("Leaded windows", p.glass, finish.glass, 0, false),
                ("Masonry shade", p.shade, finish.shade, 0, true), 
                ("Window glow", p.glow, finish.glow, 20, false)
            ] {
                if mesh.vertices.isEmpty { continue }
                let list = job.0.isEmpty ? mesh.split(9, CitadelBuilder.region) : [mesh]
                for part in list where !part.vertices.isEmpty { pieces.append((n, name, part, material, order, shadow)) }
            }
        }
        var nodes = [SCNNode?](repeating: nil, count: pieces.count)
        nodes.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            nonisolated(unsafe) let work = pieces
            DispatchQueue.concurrentPerform(iterations: work.count) { k in
                out[k] = Offstage.build {
                    let node = work[k].2.node(work[k].1, work[k].3, shadow: work[k].5)
                    node.renderingOrder = work[k].4
                    return node
                }
            }
        }
        let groups = jobs.map { job -> SCNNode in
            if job.0.isEmpty { return root }
            let group = SCNNode()
            group.name = job.0
            root.addChildNode(group)
            return group
        }
        for (k, piece) in pieces.enumerated() { groups[piece.0].addChildNode(nodes[k]!) }
        return root
    }
}

func makeCitadel() -> SCNNode {
    CitadelBuilder().build()
}
