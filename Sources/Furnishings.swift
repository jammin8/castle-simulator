import AppKit
import SceneKit
import simd

private typealias F3 = SIMD3<Float>
private typealias F2 = SIMD2<Float>

private enum Finish: Int, CaseIterable {
    case wood, iron, brass, cloth, leather, stone, clay, matter, print, flame
}

private struct FurnishVertex {
    var position: F3
    var normal: F3
    var tangent: SIMD4<Float>
    var color: SIMD4<Float>
    var uv: F2
}

private struct FurnishBatch {
    var vertices: [FurnishVertex] = []
    var indices: [UInt32] = []
}

private struct Paint {
    static let oak = 0x7D5F43
    static let darkOak = 0x563F2B
    static let walnut = 0x463222
    static let pine = 0x9A7F5C
    static let ash = 0xB59A73
    static let grey = 0x857660
    static let iron = 0x55575C
    static let steel = 0x9DA3AB
    static let brass = 0xD6A24A
    static let copper = 0xC4714A
    static let pewter = 0x8E9093
    static let linen = 0xD9CCB0
    static let wool = 0x8D8069
    static let crimson = 0x86202A
    static let teal = 0x1F5A62
    static let moss = 0x4D5B36
    static let ochre = 0xB07F33
    static let hide = 0x6A4128
    static let tan = 0x9A6A40
    static let black = 0x2A211C
    static let parchment = 0xE3D2A6
    static let wax = 0xEFE2BE
    static let bread = 0xB97A3C
    static let stone = 0xB3AB9C
    static let clay = 0xA9623E
    static let glaze = 0x5F6F4C
    static let straw = 0xC9A857
}

private func furnishHash(_ x: Int, _ y: Int, _ seed: Int) -> Float {
    var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 1442695041)
    n = (n ^ (n >> 13)) &* 1274126177
    n = (n ^ (n >> 16)) &* 2246822519
    return Float((n ^ (n >> 15)) >> 8) / 16777216
}

private func furnishNoise(_ u: Float, _ v: Float, _ fx: Int, _ fy: Int, _ octaves: Int, _ seed: Int) -> Float {
    var sum: Float = 0, gain: Float = 0.5, total: Float = 0
    var px = fx, py = fy
    for octave in 0..<octaves {
        let x = u * Float(px), y = v * Float(py)
        let i = Int(floor(x)), j = Int(floor(y))
        var s = x - Float(i), t = y - Float(j)
        s = s * s * (3 - 2 * s)
        t = t * t * (3 - 2 * t)
        let l = ((i % px) + px) % px, b = ((j % py) + py) % py
        let r = (l + 1) % px, c = (b + 1) % py
        let k = seed + octave * 17
        let low = furnishHash(l, b, k) * (1 - s) + furnishHash(r, b, k) * s
        let high = furnishHash(l, c, k) * (1 - s) + furnishHash(r, c, k) * s
        sum += (low + (high - low) * t) * gain
        total += gain
        gain *= 0.5
        px *= 2
        py *= 2
    }
    return sum / total
}

private func furnishStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func furnishColor(_ hex: Int, _ gain: Float = 1) -> SIMD4<Float> {
    let c = F3(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255)) / 255
    return SIMD4(pow(c.x, 2.2) * gain, pow(c.y, 2.2) * gain, pow(c.z, 2.2) * gain, 1)
}

private struct FurnishTexel {
    var height: Float
    var color: F3
    var rough: Float
}

private enum FurnishFinish {
    static func image(_ size: Int, linear: Bool, _ body: (Int, Int) -> F3) -> CGImage {
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        pixels.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            DispatchQueue.concurrentPerform(iterations: size) { y in
                for x in 0..<size {
                    let c = simd_clamp(body(x, y), F3(repeating: 0), F3(repeating: 1)) * 255
                    let k = (y * size + x) * 4
                    out[k] = UInt8(c.x)
                    out[k + 1] = UInt8(c.y)
                    out[k + 2] = UInt8(c.z)
                }
            }
        }
        let space = CGColorSpace(name: linear ? CGColorSpace.linearSRGB : CGColorSpace.sRGB)!
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    static func set(_ property: SCNMaterialProperty, _ image: CGImage) {
        property.contents = image
        property.wrapS = .repeat
        property.wrapT = .repeat
        property.mipFilter = .linear
        property.maxAnisotropy = 8
    }

    static func make(_ size: Int, relief: Float, metal: CGFloat = 0, _ body: (Float, Float) -> FurnishTexel) -> SCNMaterial {
        var texels = [FurnishTexel](repeating: FurnishTexel(height: 0, color: .zero, rough: 1), count: size * size)
        texels.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            DispatchQueue.concurrentPerform(iterations: size) { y in
                for x in 0..<size { out[y * size + x] = body((Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size)) }
            }
        }
        func height(_ x: Int, _ y: Int) -> Float { texels[((y + size) % size) * size + (x + size) % size].height }
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.metalness.contents = metal
        set(material.diffuse, image(size, linear: false) { x, y in texels[y * size + x].color })
        set(material.roughness, image(size, linear: true) { x, y in F3(repeating: texels[y * size + x].rough) })
        set(material.normal, image(size, linear: true) { x, y in
            simd_normalize(F3((height(x - 1, y) - height(x + 1, y)) * relief, (height(x, y - 1) - height(x, y + 1)) * relief, 1)) * 0.5 + 0.5
        })
        return material
    }

    static func wood() -> SCNMaterial {
        make(1024, relief: 5) { x, y in
            var u = x, ring: Float = 0
            for k in 0..<5 {
                var dx = x - furnishHash(k, 1, 7), dy = (y - furnishHash(k, 2, 7)) * 0.42
                dx -= dx.rounded()
                if abs(y - furnishHash(k, 2, 7)) > 0.5 { dy = (1 - abs(y - furnishHash(k, 2, 7))) * 0.42 }
                let d = sqrt(dx * dx + dy * dy)
                u += dx * 0.75 * exp(-d * d * 900)
                ring = max(ring, exp(-d * d * 14000))
            }
            let warp = furnishNoise(x, y, 5, 2, 3, 11)
            let band = 0.5 + 0.5 * sin((u * 22 + warp * 3.4) * 2 * .pi)
            let fibre = furnishNoise(u, y, 150, 5, 3, 21)
            let pore = furnishStep(0.63, 0.78, furnishNoise(u, y, 230, 14, 2, 29))
            let broad = furnishNoise(x, y, 4, 3, 3, 35)
            let crack = furnishStep(0.80, 0.86, furnishNoise(u, y, 46, 2, 2, 53))
            let wear = furnishStep(0.55, 0.8, furnishNoise(x, y, 9, 7, 4, 61))
            let tone = 0.50 + 0.17 * band + 0.24 * fibre + 0.30 * broad - 0.24 * pore - 0.4 * crack - 0.45 * ring + 0.08 * wear
            let color = F3(1.0, 0.955, 0.89) * tone + F3(0.05, 0.01, -0.03) * band
            return FurnishTexel(height: 0.32 * fibre + 0.12 * band - 0.3 * pore - 0.9 * crack - 0.25 * ring, color: color, rough: 0.74 - 0.16 * wear + 0.14 * pore - 0.08 * band)
        }
    }

    static func metal(_ base: Float, _ shine: CGFloat, _ seed: Int) -> SCNMaterial {
        make(512, relief: 2.4, metal: shine) { x, y in
            let dent = furnishNoise(x, y, 18, 18, 2, seed)
            let grime = furnishNoise(x, y, 16, 16, 5, seed + 5)
            let scratch = furnishStep(0.70, 0.82, furnishNoise(x + y, y, 9, 190, 2, seed + 9))
            let patina = furnishStep(0.38, 0.86, grime)
            let color = F3(repeating: 0.88 - 0.12 * dent) * (1 - 0.26 * patina) + F3(0.03, 0.008, -0.012) * patina
            return FurnishTexel(height: dent * 0.5 + grime * 0.15 - scratch * 0.06, color: color, rough: base + 0.32 * patina + 0.1 * dent - 0.08 * scratch)
        }
    }

    static func cloth() -> SCNMaterial {
        let material = make(512, relief: 2.6) { x, y in
            let a = sin(x * 96 * 2 * .pi), b = sin(y * 96 * 2 * .pi)
            let over = sin(x * 48 * 2 * .pi) * sin(y * 48 * 2 * .pi) > 0
            let weave = over ? abs(a) : abs(b)
            let fuzz = furnishNoise(x, y, 60, 60, 3, 71), fade = furnishNoise(x, y, 5, 5, 4, 75)
            return FurnishTexel(height: weave * 0.4 + fuzz * 0.4, color: F3(repeating: 0.52 + 0.17 * weave + 0.18 * fuzz + 0.3 * fade), rough: 0.95)
        }
        material.isDoubleSided = true
        return material
    }

    static func leather() -> SCNMaterial {
        make(512, relief: 4) { x, y in
            let cell = abs(furnishNoise(x, y, 52, 52, 2, 81) - 0.5) * 2
            let crease = furnishStep(0.0, 0.16, abs(furnishNoise(x, y, 9, 9, 4, 85) - 0.5))
            let worn = furnishNoise(x, y, 5, 5, 4, 89)
            return FurnishTexel(height: furnishStep(0, 0.3, cell) * 0.35 + crease * 0.25, color: F3(1, 0.94, 0.88) * (0.45 + 0.18 * crease + 0.52 * worn), rough: 0.72 - 0.3 * worn + 0.12 * (1 - crease))
        }
    }

    static func stone() -> SCNMaterial {
        make(512, relief: 4) { x, y in
            let grain = furnishNoise(x, y, 40, 40, 4, 91), broad = furnishNoise(x, y, 5, 5, 4, 95)
            let pit = furnishStep(0.63, 0.78, furnishNoise(x, y, 36, 36, 2, 99))
            return FurnishTexel(height: grain * 0.5 + broad * 0.6 - pit * 0.5, color: F3(1, 0.98, 0.94) * (0.52 + 0.24 * grain + 0.4 * broad - 0.24 * pit), rough: 0.9 - 0.18 * broad)
        }
    }

    static func ceramic() -> SCNMaterial {
        make(256, relief: 1.6) { x, y in
            let throwing = furnishNoise(x, y, 3, 60, 2, 103), mottle = furnishNoise(x, y, 14, 14, 4, 107)
            return FurnishTexel(height: throwing * 0.35, color: F3(repeating: 0.62 + 0.2 * throwing + 0.34 * mottle), rough: 0.34 + 0.34 * mottle)
        }
    }

    static func matter() -> SCNMaterial {
        make(256, relief: 2) { x, y in
            let fine = furnishNoise(x, y, 34, 34, 3, 111), broad = furnishNoise(x, y, 6, 6, 3, 115)
            return FurnishTexel(height: fine * 0.4, color: F3(repeating: 0.6 + 0.24 * fine + 0.3 * broad), rough: 0.66 + 0.2 * fine)
        }
    }

    static func print(_ weave: SCNMaterial) -> SCNMaterial {
        let size = 2048
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var seed = 0
        func roll() -> CGFloat {
            seed += 1
            return CGFloat(furnishHash(seed, 3, 131))
        }
        func fill(_ hex: Int, _ alpha: CGFloat = 1) {
            context.setFillColor(CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha))
        }
        func pen(_ hex: Int, _ width: CGFloat, _ alpha: CGFloat = 1) {
            context.setStrokeColor(CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha))
            context.setLineWidth(width)
        }
        func quadrant(_ x: CGFloat, _ y: CGFloat, _ body: () -> Void) {
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.clip(to: CGRect(x: 0, y: 0, width: 1024, height: 1024))
            body()
            context.restoreGState()
        }
        func age(_ count: Int) {
            for _ in 0..<count {
                fill(0x5A3512, 0.018)
                let r = 20 + roll() * 170
                context.fillEllipse(in: CGRect(x: roll() * 1024 - r, y: roll() * 1024 - r, width: r * 2, height: r * 2))
            }
        }
        quadrant(0, 0) {
            fill(0xDEC896)
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            age(150)
            pen(0x4A3018, 6)
            context.stroke(CGRect(x: 40, y: 40, width: 944, height: 944))
            pen(0x8A3A22, 3)
            context.stroke(CGRect(x: 56, y: 56, width: 912, height: 912))
            pen(0x49301B, 0.8, 0.3)
            for k in 0..<16 {
                let angle = CGFloat(k) * .pi / 8
                context.move(to: CGPoint(x: 780, y: 240))
                context.addLine(to: CGPoint(x: 780 + cos(angle) * 1200, y: 240 + sin(angle) * 1200))
            }
            context.strokePath()
            for (hex, width) in [(0x2F5C6A, 20.0), (0x86A7A0, 13.0)] {
                pen(hex, width)
                context.move(to: CGPoint(x: 60, y: 660))
                context.addCurve(to: CGPoint(x: 520, y: 500), control1: CGPoint(x: 220, y: 760), control2: CGPoint(x: 330, y: 420))
                context.addCurve(to: CGPoint(x: 964, y: 610), control1: CGPoint(x: 700, y: 570), control2: CGPoint(x: 760, y: 700))
                context.strokePath()
            }
            pen(0x3B2512, 3)
            for _ in 0..<64 {
                let x = 90 + roll() * 820, y = 730 + roll() * 170, h = 24 + roll() * 46
                fill(0xCBB27C)
                context.move(to: CGPoint(x: x - h * 0.7, y: y))
                context.addLine(to: CGPoint(x: x, y: y + h))
                context.addLine(to: CGPoint(x: x + h * 0.7, y: y))
                context.drawPath(using: .fillStroke)
                for k in 1..<5 {
                    context.move(to: CGPoint(x: x + CGFloat(k) * h * 0.06, y: y + h - CGFloat(k) * h * 0.15))
                    context.addLine(to: CGPoint(x: x + CGFloat(k) * h * 0.12, y: y))
                }
                context.strokePath()
            }
            for _ in 0..<130 {
                let x = 90 + roll() * 440, y = 100 + roll() * 300
                fill(0x57683A, 0.85)
                context.fillEllipse(in: CGRect(x: x, y: y, width: 17, height: 21))
                pen(0x3B2512, 2)
                context.strokeEllipse(in: CGRect(x: x, y: y, width: 17, height: 21))
                context.strokeLineSegments(between: [CGPoint(x: x + 8, y: y), CGPoint(x: x + 8, y: y - 8)])
            }
            pen(0x7F2418, 5)
            context.setLineDash(phase: 0, lengths: [20, 12])
            context.move(to: CGPoint(x: 110, y: 110))
            context.addCurve(to: CGPoint(x: 540, y: 650), control1: CGPoint(x: 600, y: 120), control2: CGPoint(x: 640, y: 400))
            context.addLine(to: CGPoint(x: 900, y: 790))
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
            for (x, y) in [(540, 650), (250, 560), (840, 500), (610, 330)] {
                fill(0x8C2A1D)
                pen(0x2E1B0D, 3)
                for (dx, h) in [(-24, 34), (0, 54), (24, 34)] {
                    context.addRect(CGRect(x: x + dx - 10, y: y, width: 20, height: h))
                }
                context.drawPath(using: .fillStroke)
            }
            pen(0x4A2C14, 3)
            for radius in [96, 84, 34] { context.strokeEllipse(in: CGRect(x: 780 - radius, y: 240 - radius, width: radius * 2, height: radius * 2)) }
            for k in 0..<8 {
                let a = CGFloat(k) * .pi / 4, r: CGFloat = k % 2 == 0 ? 120 : 70
                fill(k % 2 == 0 ? 0x8C2A1D : 0x2E5560)
                context.move(to: CGPoint(x: 780 + cos(a) * r, y: 240 + sin(a) * r))
                context.addLine(to: CGPoint(x: 780 + cos(a + 0.5) * 20, y: 240 + sin(a + 0.5) * 20))
                context.addLine(to: CGPoint(x: 780 + cos(a - 0.5) * 20, y: 240 + sin(a - 0.5) * 20))
                context.fillPath()
            }
        }
        quadrant(1024, 0) {
            fill(0x5E1C21)
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            for (inset, hex, width) in [(26, 0xB98A3E, 14), (74, 0x1E3E4A, 52), (118, 0xB98A3E, 10), (190, 0x1E3E4A, 8)] {
                pen(hex, CGFloat(width))
                context.stroke(CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2))
            }
            func diamond(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: Int) {
                fill(hex)
                context.move(to: CGPoint(x: x - r, y: y))
                context.addLine(to: CGPoint(x: x, y: y + r))
                context.addLine(to: CGPoint(x: x + r, y: y))
                context.addLine(to: CGPoint(x: x, y: y - r))
                context.fillPath()
            }
            for k in 0..<18 {
                let p = CGFloat(k) * 51.5 + 74
                for (x, y) in [(p, 74.0), (p, 950.0), (74.0, p), (950.0, p)] { diamond(x, y, 17, 0xC79B52) }
            }
            for i in 0..<5 {
                for j in 0..<5 {
                    let x = 512 + CGFloat(i - 2) * 145, y = 512 + CGFloat(j - 2) * 145
                    diamond(x, y, 66, (i + j) % 2 == 0 ? 0xB98A3E : 0x1E3E4A)
                    diamond(x, y, 48, (i + j) % 2 == 0 ? 0x1E3E4A : 0x7D2529)
                    diamond(x, y, 22, 0xD2B073)
                }
            }
            for k in 0..<512 {
                fill(k % 2 == 0 ? 0x000000 : 0xFFE0B0, 0.05 + roll() * 0.05)
                context.fill(CGRect(x: 0, y: k * 2, width: 1024, height: 1))
            }
        }
        quadrant(0, 1024) {
            fill(0xE2D2A8)
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            age(90)
            for page in 0..<2 {
                let left = CGFloat(page) * 512 + 70
                for line in 0..<26 {
                    let y = 910 - CGFloat(line) * 31
                    var x = left + (line < 5 && page == 0 ? 130 : 0)
                    while x < left + 360 {
                        let w = 10 + roll() * 38
                        fill(line == 0 ? 0x8C2A1D : 0x2C1C10, 0.85)
                        var t: CGFloat = 0
                        while t < w {
                            context.fill(CGRect(x: x + t, y: y, width: 3, height: 9 + (roll() > 0.8 ? 7 : 0)))
                            context.fill(CGRect(x: x + t, y: y + (roll() > 0.5 ? 7 : 0), width: 6, height: 2.4))
                            t += 6
                        }
                        x += w + 9
                    }
                }
            }
            fill(0x1F4E6B)
            context.fill(CGRect(x: 70, y: 790, width: 116, height: 134))
            pen(0xC4953F, 9)
            context.stroke(CGRect(x: 75, y: 795, width: 106, height: 124))
            context.strokeEllipse(in: CGRect(x: 98, y: 815, width: 60, height: 82))
            fill(0x3A2412, 0.45)
            context.fill(CGRect(x: 505, y: 0, width: 14, height: 1024))
        }
        quadrant(1024, 1024) {
            fill(0x173F49)
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            pen(0xB98A3E, 24)
            context.stroke(CGRect(x: 40, y: 40, width: 944, height: 944))
            for _ in 0..<150 {
                let x = 80 + roll() * 850, y = 80 + roll() * 850
                fill(roll() > 0.5 ? 0x5C7A4C : 0x8E3B33)
                for k in 0..<5 {
                    let a = CGFloat(k) * 1.257
                    context.fillEllipse(in: CGRect(x: x + cos(a) * 9 - 6, y: y + sin(a) * 9 - 6, width: 12, height: 12))
                }
                fill(0xD8B764)
                context.fillEllipse(in: CGRect(x: x - 5, y: y - 5, width: 10, height: 10))
            }
            fill(0x173F49)
            context.fillEllipse(in: CGRect(x: 200, y: 170, width: 624, height: 684))
            pen(0xD2A14C, 12)
            context.strokeEllipse(in: CGRect(x: 212, y: 182, width: 600, height: 660))
            fill(0xD6A850)
            for k in 0..<8 {
                let a = CGFloat(k) * .pi / 4 + .pi / 2, r: CGFloat = k % 2 == 0 ? 250 : 140
                context.move(to: CGPoint(x: 512 + cos(a) * r, y: 512 + sin(a) * r * 1.1))
                context.addLine(to: CGPoint(x: 512 + cos(a + 0.4) * 60, y: 512 + sin(a + 0.4) * 60))
                context.addLine(to: CGPoint(x: 512 + cos(a - 0.4) * 60, y: 512 + sin(a - 0.4) * 60))
                context.fillPath()
            }
            fill(0x7C2027)
            context.fillEllipse(in: CGRect(x: 462, y: 462, width: 100, height: 100))
            for k in 0..<341 {
                fill(0x000000, 0.04 + roll() * 0.1)
                context.fill(CGRect(x: k * 3, y: 0, width: 1, height: 1024))
            }
        }
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = context.makeImage()!
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        material.roughness.contents = 0.92
        material.metalness.contents = 0.0
        material.isDoubleSided = true
        material.normal.contents = weave.normal.contents
        material.normal.wrapS = .repeat
        material.normal.wrapT = .repeat
        material.normal.mipFilter = .linear
        material.normal.contentsTransform = SCNMatrix4MakeScale(9, 9, 1)
        material.normal.intensity = 0.7
        return material
    }

    static func flame() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor.white
        material.diffuse.intensity = 1.6
        return material
    }

    static let all: [SCNMaterial] = {
        let fabric = cloth()
        return [wood(), metal(0.42, 0.8, 41), metal(0.24, 0.95, 47), fabric, leather(), stone(), ceramic(), matter(), print(fabric), flame()]
    }()
}

private enum Side { case z, x, island, turned }

private final class Workshop {
    var batches = [FurnishBatch](repeating: FurnishBatch(), count: Finish.allCases.count * 2)
    var frame = matrix_identity_float4x4
    var state: UInt64
    let half: F2
    let clear: Float = 1.25
    var floor: [(F2, F2)] = []
    var walls: [(F2, F2)] = []
    var glows: [(F3, Float)] = []

    init(_ width: Double, _ depth: Double, _ seed: UInt64) {
        half = F2(Float(width), Float(depth)) / 2
        state = seed
    }

    func random(_ low: Float = 0, _ high: Float = 1) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Float((state >> 33) & 0xFFFFFF) / 16777216
    }

    func pick(_ values: [Int]) -> Int { values[min(values.count - 1, Int(random() * Float(values.count)))] }

    func at(_ x: Float, _ y: Float, _ z: Float, yaw: Float = 0, pitch: Float = 0, roll: Float = 0, scale: F3 = F3(1, 1, 1), _ body: () -> Void) {
        let saved = frame
        var move = matrix_identity_float4x4
        move.columns.3 = SIMD4(x, y, z, 1)
        let turn = simd_quatf(angle: yaw, axis: F3(0, 1, 0)) * simd_quatf(angle: pitch, axis: F3(1, 0, 0)) * simd_quatf(angle: roll, axis: F3(0, 0, 1))
        frame = saved * move * simd_float4x4(turn) * simd_float4x4(diagonal: SIMD4(scale, 1))
        body()
        frame = saved
    }

    func surface(_ finish: Finish, _ points: [(F3, F3, F2)], _ faces: [(Int, Int, Int)], _ tint: Int, _ gain: Float = 1) {
        let upper = simd_float3x3(F3(frame.columns.0.x, frame.columns.0.y, frame.columns.0.z), F3(frame.columns.1.x, frame.columns.1.y, frame.columns.1.z), F3(frame.columns.2.x, frame.columns.2.y, frame.columns.2.z))
        let turned = upper.inverse.transpose
        let color = furnishColor(tint, gain)
        var made: [FurnishVertex] = []
        made.reserveCapacity(points.count)
        for (p, n, uv) in points {
            let world = frame * SIMD4(p, 1)
            let shade = finish == .flame ? 1 : 0.55 + 0.45 * furnishStep(-0.02, 0.32, world.y)
            made.append(FurnishVertex(position: F3(world.x, world.y, world.z), normal: simd_normalize(turned * n), tangent: SIMD4(0, 0, 0, 1), color: SIMD4(color.x * shade, color.y * shade, color.z * shade, 1), uv: uv))
        }
        var sums = [F3](repeating: .zero, count: made.count)
        let low = made.reduce(F3(repeating: .infinity)) { simd_min($0, $1.position) }, high = made.reduce(F3(repeating: -.infinity)) { simd_max($0, $1.position) }
        let slot = finish.rawValue + (simd_reduce_max(high - low) < 0.22 ? Finish.allCases.count : 0)
        let base = UInt32(batches[slot].vertices.count)
        for (a, b, c) in faces {
            let e = made[b].position - made[a].position, f = made[c].position - made[a].position
            let normal = simd_cross(e, f)
            if simd_length_squared(normal) < 1e-16 { continue }
            let flip = simd_dot(normal, made[a].normal + made[b].normal + made[c].normal) < 0
            batches[slot].indices += [base + UInt32(a), base + UInt32(flip ? c : b), base + UInt32(flip ? b : c)]
            let s = made[b].uv - made[a].uv, t = made[c].uv - made[a].uv
            let area = s.x * t.y - s.y * t.x
            if abs(area) > 1e-10 {
                let tangent = (e * t.y - f * s.y) / area
                sums[a] += tangent
                sums[b] += tangent
                sums[c] += tangent
            }
        }
        for i in made.indices {
            let n = made[i].normal
            var t = sums[i] - n * simd_dot(n, sums[i])
            if simd_length_squared(t) < 1e-10 { t = simd_cross(n, abs(n.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0)) }
            made[i].tangent = SIMD4(simd_normalize(t), 1)
        }
        batches[slot].vertices += made
    }

    func box(_ finish: Finish, _ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ tint: Int, bevel: Float = 0.008) {
        let size = F3(w, h, d) / 2
        let b = min(bevel, min(w, min(h, d)) * 0.3)
        let shift = F2(random(), random())
        let gain = finish == .wood ? random(0.80, 1.16) : random(0.94, 1.06)
        var points: [(F3, F3, F2)] = []
        var slots = [Int](repeating: 0, count: 24)
        for corner in 0..<8 {
            let sign = F3(corner & 1 == 0 ? -1 : 1, corner & 2 == 0 ? -1 : 1, corner & 4 == 0 ? -1 : 1)
            for axis in 0..<3 {
                var p = sign * (size - F3(repeating: b))
                p[axis] = sign[axis] * size[axis]
                var n = F3.zero
                n[axis] = sign[axis]
                var u = (axis + 1) % 3, v = (axis + 2) % 3
                if size[u] > size[v] { swap(&u, &v) }
                slots[corner * 3 + axis] = points.count
                points.append((p + F3(x, y, z), n, F2(p[u], p[v]) + shift))
            }
        }
        var faces: [(Int, Int, Int)] = []
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int) { faces += [(a, b, c), (a, c, d)] }
        for axis in 0..<3 {
            let u = 1 << ((axis + 1) % 3), v = 1 << ((axis + 2) % 3), a = 1 << axis
            for side in [0, a] { quad(side * 3 + axis, (side + u) * 3 + axis, (side + u + v) * 3 + axis, (side + v) * 3 + axis) }
            let i = (axis + 1) % 3, j = (axis + 2) % 3
            for edge in [0, u, v, u + v] { quad(edge * 3 + i, (edge + a) * 3 + i, (edge + a) * 3 + j, edge * 3 + j) }
        }
        for corner in 0..<8 { faces.append((corner * 3, corner * 3 + 1, corner * 3 + 2)) }
        surface(finish, points, faces, tint, gain)
    }

    func lathe(_ finish: Finish, _ x: Float, _ y: Float, _ z: Float, _ profile: [(Float, Float)], _ tint: Int, sides: Int = 16, flat: Bool = false) {
        var points: [(F3, F3, F2)] = []
        var faces: [(Int, Int, Int)] = []
        let normals: [F2] = (1..<profile.count).map { i in
            let dr = profile[i].0 - profile[i - 1].0, dy = profile[i].1 - profile[i - 1].1
            let length = max(1e-6, sqrt(dr * dr + dy * dy))
            return F2(dy, -dr) / length
        }
        var run: Float = random()
        let shift = F2(run, run * 0.37)
        for i in 0..<normals.count {
            let (r0, y0) = profile[i], (r1, y1) = profile[i + 1]
            let step = sqrt((r1 - r0) * (r1 - r0) + (y1 - y0) * (y1 - y0))
            if step < 1e-6 { continue }
            var n0 = normals[i], n1 = normals[i]
            if i > 0 && simd_dot(normals[i - 1], n0) > 0.6 { n0 = simd_normalize(normals[i - 1] + normals[i]) }
            if i + 1 < normals.count && simd_dot(normals[i + 1], normals[i]) > 0.6 { n1 = simd_normalize(normals[i + 1] + normals[i]) }
            let planar = finish == .wood && abs(normals[i].y) > 0.8
            let around = max(0.08, max(r0, r1) * 2 * .pi)
            for k in 0..<sides {
                let base = points.count
                if flat || k == 0 {
                    for q in 0...(flat ? 1 : sides) {
                        let a = Float(k + q) / Float(sides) * 2 * .pi
                        let m = flat ? (Float(k) + 0.5) / Float(sides) * 2 * .pi : a
                        let u = Float(k + q) / Float(sides) * around
                        points.append((F3(cos(a) * r0 + x, y0 + y, sin(a) * r0 + z), F3(cos(m) * n0.x, n0.y, sin(m) * n0.x), planar ? F2(cos(a), sin(a)) * r0 + shift : F2(u, run)))
                        points.append((F3(cos(a) * r1 + x, y1 + y, sin(a) * r1 + z), F3(cos(m) * n1.x, n1.y, sin(m) * n1.x), planar ? F2(cos(a), sin(a)) * r1 + shift : F2(u, run + step)))
                    }
                    for q in 0..<(flat ? 1 : sides) {
                        let o = base + q * 2
                        faces += [(o, o + 1, o + 3), (o, o + 3, o + 2)]
                    }
                }
            }
            run += step
        }
        surface(finish, points, faces, tint, random(0.92, 1.08))
    }

    func tube(_ finish: Finish, _ path: [F3], _ radii: [Float], _ tint: Int, sides: Int = 8) {
        var points: [(F3, F3, F2)] = []
        var faces: [(Int, Int, Int)] = []
        var side = F3(0, 0, 0), run: Float = random()
        for i in path.indices {
            let direction = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
            if i == 0 { side = abs(direction.y) > 0.8 ? F3(1, 0, 0) : F3(0, 1, 0) } else { run += simd_distance(path[i], path[i - 1]) }
            side = simd_normalize(side - direction * simd_dot(side, direction))
            let other = simd_cross(direction, side)
            let r = radii.count == 1 ? radii[0] : radii[min(i, radii.count - 1)]
            for k in 0...sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                let n = side * cos(a) + other * sin(a)
                points.append((path[i] + n * r, n, F2(Float(k) / Float(sides) * max(0.05, r * 2 * .pi), run)))
            }
            if i > 0 {
                for k in 0..<sides {
                    let a = i * (sides + 1) + k, b = a - sides - 1
                    faces += [(a, b, b + 1), (a, b + 1, a + 1)]
                }
            }
        }
        for end in [0, path.count - 1] {
            let base = end * (sides + 1), start = points.count
            let inner = path[end == 0 ? 1 : end - 1]
            let n = simd_normalize(path[end] - inner)
            for k in 0..<sides { points.append((points[base + k].0, n, F2(points[base + k].0.x + points[base + k].0.y, points[base + k].0.z))) }
            for k in 1..<(sides - 1) { faces.append((start, start + k, start + k + 1)) }
        }
        surface(finish, points, faces, tint, random(0.9, 1.1))
    }

    func rod(_ finish: Finish, _ a: F3, _ b: F3, _ r: Float, _ tint: Int, sides: Int = 8) { tube(finish, [a, b], [r], tint, sides: sides) }

    func ball(_ finish: Finish, _ x: Float, _ y: Float, _ z: Float, _ r: F3, _ tint: Int, sides: Int = 12) {
        let rings = max(3, sides / 2)
        at(x, y, z, scale: r) {
            lathe(finish, 0, 0, 0, (0...rings).map { i in
                let a = Float(i) / Float(rings) * .pi - .pi / 2
                return (max(0, cos(a)), sin(a))
            }, tint, sides: sides)
        }
    }

    func sheet(_ finish: Finish, _ nu: Int, _ nv: Int, _ tint: Int, uv: (F2, F2) = (F2(0, 0), F2(1, 1)), _ body: (Float, Float) -> F3) {
        var points: [(F3, F3, F2)] = []
        var faces: [(Int, Int, Int)] = []
        let e: Float = 0.002
        for j in 0...nv {
            for i in 0...nu {
                let u = Float(i) / Float(nu), v = Float(j) / Float(nv)
                let n = simd_cross(body(u, v + e) - body(u, v - e), body(u + e, v) - body(u - e, v))
                points.append((body(u, v), simd_length_squared(n) > 1e-18 ? simd_normalize(n) : F3(0, 1, 0), uv.0 + (uv.1 - uv.0) * F2(u, v)))
                if i > 0 && j > 0 {
                    let a = j * (nu + 1) + i
                    faces += [(a, a - 1, a - nu - 2), (a, a - nu - 2, a - nu - 1)]
                }
            }
        }
        surface(finish, points, faces, tint)
    }

    func plate(_ finish: Finish, _ outline: [F2], _ thick: Float, _ dome: Float, _ tint: Int) {
        let center = outline.reduce(F2.zero, +) / Float(outline.count)
        var points: [(F3, F3, F2)] = []
        var faces: [(Int, Int, Int)] = []
        for side: Float in [1, -1] {
            let c = points.count
            points.append((F3(center.x, center.y, side * thick / 2 + dome), F3(0, 0, side), center))
            for p in outline {
                let away = simd_normalize(p - center) * (dome > 0 ? 0.35 : 0)
                points.append((F3(p.x, p.y, side * thick / 2), simd_normalize(F3(away.x * side, away.y * side, side)), p))
            }
            for i in outline.indices { faces.append((c, c + 1 + i, c + 1 + (i + 1) % outline.count)) }
        }
        for i in outline.indices {
            let a = outline[i], b = outline[(i + 1) % outline.count], d = b - a, o = points.count
            var n = simd_normalize(F3(d.y, -d.x, 0))
            if simd_dot(F2(n.x, n.y), (a + b) / 2 - center) < 0 { n = -n }
            for p in [a, b] {
                points.append((F3(p.x, p.y, thick / 2), n, p))
                points.append((F3(p.x, p.y, -thick / 2), n, p + F2(0, thick)))
            }
            faces += [(o, o + 1, o + 3), (o, o + 3, o + 2)]
        }
        surface(finish, points, faces, tint)
    }

    func rivet(_ x: Float, _ y: Float, _ z: Float, _ finish: Finish = .iron, _ tint: Int = Paint.iron, r: Float = 0.011) {
        at(x, y, z, pitch: .pi / 2) { lathe(finish, 0, 0, 0, [(r, 0), (r * 0.75, r * 0.5), (0, r * 0.75)], tint, sides: 6) }
    }

    func place(_ sx: Float, _ sz: Float, _ side: Side, _ w: Float, _ d: Float, y: Float = 0, high: Bool = false, gap: Float = 0.06, bias: F2 = F2(0.5, 0.5), _ body: () -> Void) {
        let edge: Float = high ? 0.0 : 0.05
        let swap = side == .x || side == .turned
        let size = swap ? F2(d, w) : F2(w, d)
        let near = F2(clear, clear) + size / 2, far = half - F2(edge, edge) - size / 2
        if near.x > far.x + 0.001 || near.y > far.y + 0.001 { return }
        let middle = near + (far - near) * bias
        var spots: [F2] = []
        let steps = 48
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            switch side {
            case .z: spots.append(F2(far.x + (near.x - far.x) * t, far.y))
            case .x: spots.append(F2(far.x, far.y + (near.y - far.y) * t))
            default:
                for j in 0...12 {
                    let s = Float(j) / 12
                    spots.append(F2(near.x + (far.x - near.x) * s, near.y + (far.y - near.y) * t))
                }
            }
        }
        if side == .island || side == .turned { spots.sort { simd_distance_squared($0, middle) < simd_distance_squared($1, middle) } }
        let taken = high ? walls : floor
        for spot in spots {
            let c = F2(spot.x * sx, spot.y * sz)
            let low = c - size / 2 - F2(repeating: gap), top = c + size / 2 + F2(repeating: gap)
            if taken.contains(where: { low.x < $0.1.x && top.x > $0.0.x && low.y < $0.1.y && top.y > $0.0.y }) { continue }
            if high { walls.append((c - size / 2, c + size / 2)) } else { floor.append((c - size / 2, c + size / 2)) }
            let yaw: Float = swap ? (sx < 0 ? .pi / 2 : -.pi / 2) : (sz < 0 ? 0 : .pi)
            at(c.x, y, c.y, yaw: yaw) { at(0, 0, -d / 2) { body() } }
            return
        }
    }

    func glow(_ x: Float, _ y: Float, _ z: Float, _ power: Float) {
        let p = frame * SIMD4(x, y, z, 1)
        glows.append((F3(p.x, p.y, p.z), power))
    }

    func node(_ name: String) -> SCNNode {
        let root = SCNNode()
        root.name = name
        for (p, power) in glows {
            let mark = SCNNode()
            mark.name = "glow"
            mark.simdPosition = p
            mark.opacity = CGFloat(min(1, power))
            root.addChildNode(mark)
        }
        for (slot, batch) in batches.enumerated() {
            let small = slot >= Finish.allCases.count
            let finish = Finish.allCases[slot % Finish.allCases.count]
            if batch.indices.isEmpty { continue }
            let data = batch.vertices.withUnsafeBytes { Data($0) }
            let stride = MemoryLayout<FurnishVertex>.stride
            func source(_ semantic: SCNGeometrySource.Semantic, _ count: Int, _ offset: Int) -> SCNGeometrySource {
                SCNGeometrySource(data: data, semantic: semantic, vectorCount: batch.vertices.count, usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4, dataOffset: offset, dataStride: stride)
            }
            let geometry = SCNGeometry(sources: [
                source(.vertex, 3, MemoryLayout<FurnishVertex>.offset(of: \.position)!),
                source(.normal, 3, MemoryLayout<FurnishVertex>.offset(of: \.normal)!),
                source(.tangent, 4, MemoryLayout<FurnishVertex>.offset(of: \.tangent)!),
                source(.color, 4, MemoryLayout<FurnishVertex>.offset(of: \.color)!),
                source(.texcoord, 2, MemoryLayout<FurnishVertex>.offset(of: \.uv)!)
            ], elements: [SCNGeometryElement(data: batch.indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: batch.indices.count / 3, bytesPerIndex: 4)])
            geometry.materials = [FurnishFinish.all[finish.rawValue]]
            let child = SCNNode(geometry: geometry)
            child.name = small ? "small" : "large"
            child.castsShadow = finish != .flame && !small
            root.addChildNode(child)
        }
        return root
    }
}

private extension Workshop {
    func candle(_ x: Float, _ y: Float, _ z: Float, _ h: Float = 0.16, r: Float = 0.016) {
        lathe(.matter, x, y, z, [(r * 1.5, 0), (r * 1.2, 0.008), (r, 0.02), (r, h - 0.006), (r * 0.8, h), (r * 0.3, h - 0.006), (0, h - 0.006)], Paint.wax, sides: 10)
        for _ in 0..<3 {
            let a = random(0, 6.28), l = random(0.2, 0.7) * h
            tube(.matter, [F3(x + cos(a) * r, y + h - 0.002, z + sin(a) * r), F3(x + cos(a) * r * 1.05, y + h - l, z + sin(a) * r * 1.05)], [0.002, 0.004], Paint.wax, sides: 5)
        }
        rod(.matter, F3(x, y + h - 0.008, z), F3(x + 0.002, y + h + 0.012, z), 0.0016, Paint.black, sides: 4)
        glow(x, y + h + 0.03, z, 0.5)
        lathe(.flame, x, y + h + 0.008, z, [(0, 0), (0.007, 0.008), (0.0085, 0.016), (0.005, 0.034), (0, 0.052)], 0xFFB852, sides: 8)
        lathe(.flame, x, y + h + 0.006, z, [(0, 0), (0.0088, 0.007), (0.0088, 0.012)], 0xFF7A22, sides: 8)
    }

    func candlestick(_ x: Float, _ y: Float, _ z: Float, _ h: Float = 0.2) {
        lathe(.brass, x, y, z, [(0, 0), (0.062, 0), (0.064, 0.008), (0.045, 0.018), (0.016, 0.03), (0.012, h * 0.35), (0.022, h * 0.42), (0.012, h * 0.5), (0.011, h * 0.85), (0.034, h * 0.93), (0.036, h), (0.018, h), (0, h - 0.004)], Paint.brass, sides: 14)
        candle(x, y + h, z, random(0.09, 0.19))
    }

    func candelabrum() {
        for k in 0..<3 {
            let a = Float(k) * 2.094 + 0.5
            tube(.iron, [F3(0, 0.24, 0), F3(cos(a) * 0.09, 0.17, sin(a) * 0.09), F3(cos(a) * 0.17, 0.05, sin(a) * 0.17), F3(cos(a) * 0.21, 0.014, sin(a) * 0.21)], [0.012, 0.012, 0.011, 0.014], Paint.iron)
        }
        rod(.iron, F3(0, 0.2, 0), F3(0, 1.45, 0), 0.013, Paint.iron)
        for y: Float in [0.3, 0.8, 1.2] { ball(.iron, 0, y, 0, F3(0.028, 0.022, 0.028), Paint.iron, sides: 8) }
        for k in 0..<5 {
            let a = Float(k) * 1.2566
            let c = F3(cos(a), 0, sin(a))
            tube(.iron, [F3(0, 1.16, 0), c * 0.09 + F3(0, 1.12, 0), c * 0.17 + F3(0, 1.2, 0), c * 0.19 + F3(0, 1.36, 0)], [0.008], Paint.iron, sides: 6)
            lathe(.iron, c.x * 0.19, 1.35, c.z * 0.19, [(0, 0), (0.034, 0.006), (0.04, 0.018), (0.036, 0.018), (0, 0.01)], Paint.iron, sides: 10)
            candle(c.x * 0.19, 1.36, c.z * 0.19, random(0.08, 0.16))
        }
        lathe(.iron, 0, 1.44, 0, [(0, 0), (0.04, 0.01), (0.046, 0.022), (0, 0.014)], Paint.iron, sides: 10)
        candle(0, 1.456, 0, 0.17)
    }

    func planks(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ d: Float, _ thick: Float, _ count: Int, _ tint: Int) {
        for i in 0..<count {
            let each = d / Float(count)
            box(.wood, x + random(-0.004, 0.004), y + random(-0.0015, 0.0015), z - d / 2 + each * (Float(i) + 0.5), w + random(-0.012, 0.004), thick, each - 0.004, tint)
        }
    }

    func table(_ l: Float, _ d: Float, _ h: Float, _ tint: Int = Paint.oak) {
        planks(0, h - 0.025, d / 2, l, d, 0.05, 4, tint)
        for s: Float in [-1, 1] {
            let x = s * (l / 2 - 0.28)
            box(.wood, x, h - 0.085, d / 2, 0.1, 0.07, d - 0.1, Paint.darkOak)
            box(.wood, x, 0.045, d / 2, 0.12, 0.09, d - 0.06, Paint.darkOak, bevel: 0.016)
            box(.wood, x, h / 2 - 0.015, d / 2, 0.075, h - 0.21, 0.24, tint, bevel: 0.014)
            for t: Float in [-1, 1] {
                at(x, h * 0.42, d / 2 + t * d * 0.22, pitch: t * -0.55) { box(.wood, 0, 0, 0, 0.055, h * 0.72, 0.055, Paint.darkOak) }
                for q: Float in [-0.12, 0.12] { box(.wood, x + q, h + 0.0005, d / 2 + t * d * 0.32, 0.016, 0.006, 0.016, Paint.walnut, bevel: 0.002) }
            }
            box(.wood, s * (l / 2 - 0.19), h * 0.38, d / 2, 0.035, 0.15, 0.03, Paint.walnut)
        }
        box(.wood, 0, h * 0.38, d / 2, l - 0.34, 0.1, 0.05, Paint.darkOak)
    }

    func bench(_ l: Float, _ z: Float) {
        box(.wood, 0, 0.44, z, l, 0.045, 0.27, Paint.oak, bevel: 0.012)
        for s: Float in [-1, 1] {
            at(s * (l / 2 - 0.2), 0.21, z, roll: s * 0.1) { box(.wood, 0, 0, 0, 0.045, 0.43, 0.22, Paint.darkOak) }
            box(.wood, s * (l / 2 - 0.2), 0.464, z, 0.05, 0.004, 0.07, Paint.walnut, bevel: 0.001)
        }
        box(.wood, 0, 0.3, z, l - 0.36, 0.07, 0.03, Paint.darkOak)
    }

    func stool(_ x: Float, _ z: Float, _ h: Float = 0.46) {
        lathe(.wood, x, h - 0.045, z, [(0, 0), (0.15, 0), (0.165, 0.012), (0.165, 0.034), (0.155, 0.045), (0.07, 0.038), (0, 0.036)], Paint.oak, sides: 18)
        let twist = random(0, 2)
        for k in 0..<3 {
            let a = Float(k) * 2.094 + twist, c = F3(cos(a), 0, sin(a))
            tube(.wood, [F3(x, h - 0.03, z) + c * 0.1, F3(x, h * 0.5, z) + c * 0.13, F3(x, 0, z) + c * 0.165], [0.016, 0.022, 0.014], Paint.darkOak)
        }
    }

    func cup(_ x: Float, _ y: Float, _ z: Float) {
        if random() > 0.5 {
            lathe(.brass, x, y, z, [(0, 0), (0.036, 0), (0.037, 0.006), (0.012, 0.016), (0.009, 0.05), (0.016, 0.056), (0.034, 0.075), (0.04, 0.105), (0.037, 0.135), (0.034, 0.135), (0.036, 0.105), (0, 0.095)], random() > 0.5 ? Paint.pewter : Paint.brass, sides: 14)
            lathe(.matter, x, y + 0.112, z, [(0.036, 0), (0, 0.0005)], 0x4A0E16, sides: 12)
        } else {
            lathe(.wood, x, y, z, [(0, 0), (0.038, 0), (0.044, 0.05), (0.04, 0.11), (0.036, 0.11), (0.037, 0.03), (0, 0.03)], Paint.oak, sides: 14)
            for q: Float in [0.02, 0.085] { lathe(.iron, x, y + q, z, [(0.044, 0), (0.046, 0.004), (0.044, 0.012)], Paint.iron, sides: 14) }
            tube(.wood, [F3(x + 0.04, y + 0.09, z), F3(x + 0.07, y + 0.085, z), F3(x + 0.07, y + 0.035, z), F3(x + 0.042, y + 0.025, z)], [0.007], Paint.darkOak, sides: 6)
        }
    }

    func jug(_ x: Float, _ y: Float, _ z: Float, _ s: Float = 1, _ tint: Int = Paint.clay) {
        at(x, y, z, yaw: random(0, 6.28), scale: F3(repeating: s)) {
            lathe(.clay, 0, 0, 0, [(0, 0), (0.055, 0), (0.06, 0.008), (0.085, 0.07), (0.09, 0.11), (0.075, 0.165), (0.045, 0.205), (0.042, 0.235), (0.052, 0.258), (0.046, 0.258), (0.036, 0.235), (0.034, 0.2), (0, 0.19)], tint, sides: 18)
            tube(.clay, [F3(0.045, 0.235, 0), F3(0.085, 0.24, 0), F3(0.115, 0.2, 0), F3(0.108, 0.15, 0), F3(0.082, 0.125, 0)], [0.01, 0.011, 0.01, 0.01, 0.013], tint, sides: 7)
        }
    }

    func bowl(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ finish: Finish, _ tint: Int) {
        lathe(finish, x, y, z, [(0, 0), (r * 0.45, 0), (r * 0.48, r * 0.08), (r * 0.85, r * 0.32), (r, r * 0.6), (r * 0.94, r * 0.61), (r * 0.78, r * 0.36), (r * 0.4, r * 0.15), (0, r * 0.12)], tint, sides: 18)
    }

    func loaf(_ x: Float, _ y: Float, _ z: Float, _ s: Float = 1) {
        at(x, y, z, yaw: random(0, 3)) {
            ball(.matter, 0, 0.032 * s, 0, F3(0.115, 0.048, 0.07) * s, Paint.bread, sides: 14)
            for q: Float in [-0.045, 0, 0.045] {
                tube(.matter, [F3(q - 0.01, 0.068, -0.035) * s, F3(q, 0.081, 0) * s, F3(q + 0.01, 0.068, 0.035) * s], [0.003 * s, 0.006 * s, 0.003 * s], 0xE6C487, sides: 5)
            }
        }
    }

    func apple(_ x: Float, _ y: Float, _ z: Float) {
        let r = random(0.031, 0.038)
        lathe(.clay, x, y, z, [(0, 0.006), (r * 0.5, 0), (r * 0.95, r * 0.7), (r, r * 1.15), (r * 0.65, r * 1.75), (r * 0.25, r * 1.8), (0, r * 1.55)], pick([0xA8321F, 0xB5432A, 0x93A03C, 0xC08A34]), sides: 12)
        rod(.wood, F3(x, y + r * 1.5, z), F3(x + 0.006, y + r * 2.2, z), 0.002, Paint.walnut, sides: 4)
    }

    func fruit(_ x: Float, _ y: Float, _ z: Float) {
        bowl(x, y, z, 0.15, .brass, Paint.pewter)
        for k in 0..<6 {
            let a = Float(k) * 1.047
            apple(x + cos(a) * 0.075, y + 0.04, z + sin(a) * 0.075)
        }
        apple(x, y + 0.085, z)
    }

    func cheese(_ x: Float, _ y: Float, _ z: Float) {
        lathe(.wood, x, y, z, [(0, 0), (0.15, 0), (0.155, 0.012), (0, 0.016)], Paint.pine, sides: 18)
        var points: [F2] = [F2(0, 0)]
        for k in 0...16 { points.append(F2(cos(0.5 + Float(k) * 0.33), sin(0.5 + Float(k) * 0.33)) * 0.105) }
        at(x, y + 0.053, z, pitch: -.pi / 2) { plate(.matter, points, 0.072, 0, 0xD9AE55) }
    }

    func roast(_ x: Float, _ y: Float, _ z: Float) {
        at(x, y, z, scale: F3(1.45, 1, 1)) { lathe(.brass, 0, 0, 0, [(0, 0), (0.1, 0), (0.15, 0.018), (0.146, 0.021), (0.1, 0.008), (0, 0.006)], Paint.pewter, sides: 24) }
        ball(.clay, x, y + 0.075, z, F3(0.12, 0.068, 0.085), 0x9C5524, sides: 18)
        for s: Float in [-1, 1] {
            ball(.clay, x + 0.075, y + 0.08, z + s * 0.06, F3(0.062, 0.036, 0.034), 0x8A461D, sides: 12)
            rod(.matter, F3(x + 0.12, y + 0.09, z + s * 0.062), F3(x + 0.18, y + 0.115, z + s * 0.055), 0.008, 0xE0CDA2, sides: 6)
            ball(.matter, x + 0.182, y + 0.116, z + s * 0.055, F3(0.012, 0.012, 0.012), 0xE0CDA2, sides: 6)
        }
        for k in 0..<12 {
            let a = Float(k) * 0.5236
            ball(.matter, x + cos(a) * 0.17, y + 0.026, z + sin(a) * 0.112, F3(0.022, 0.016, 0.02), pick([0x5C7434, 0xC27D35, 0x74833E]), sides: 7)
        }
    }

    func setting(_ x: Float, _ y: Float, _ z: Float, _ s: Float) {
        lathe(random() > 0.4 ? .wood : .brass, x, y, z, [(0, 0), (0.08, 0), (0.112, 0.012), (0.109, 0.016), (0.078, 0.007), (0, 0.006)], random() > 0.4 ? Paint.pine : Paint.pewter, sides: 18)
        at(x + 0.15, y + 0.004, z, yaw: random(-0.2, 0.2)) {
            box(.iron, 0, 0, -s * 0.035, 0.016, 0.003, 0.12, Paint.steel, bevel: 0.001)
            box(.wood, 0, 0.002, s * 0.065, 0.018, 0.012, 0.085, Paint.walnut, bevel: 0.004)
        }
        cup(x - 0.15, y, z - s * 0.07)
        if random() > 0.35 { loaf(x + random(-0.01, 0.01), y + 0.008, z, 0.55) }
    }

    func feast(_ l: Float) {
        let d: Float = 0.85, z: Float = 0.42 + 0.425
        at(0, 0, 0.42) { table(l, d, 0.78) }
        bench(l - 0.2, 0.18)
        bench(l - 0.2, 1.51)
        let y: Float = 0.783
        sheet(.cloth, 24, 10, Paint.crimson, uv: (F2(0, 0), F2(0.32, l))) { u, v in
            let t = (v - 0.5) * (l + 0.5), over = max(0, abs(t) - l / 2)
            let s: Float = t < 0 ? -1 : 1
            return F3(s * min(abs(t), l / 2 + 0.006 + 0.012 * sin(u * 18) * min(1, over * 6)), y + 0.003 - over, z + (u - 0.5) * 0.3)
        }
        let seats = max(2, Int(l / 0.72))
        for i in 0..<seats {
            let x = (Float(i) + 0.5) / Float(seats) * (l - 0.2) - (l - 0.2) / 2
            setting(x, y, z - 0.29, -1)
            setting(x, y, z + 0.29, 1)
        }
        roast(0, y + 0.004, z)
        for s: Float in [-1, 1] {
            candlestick(s * 0.36, y + 0.004, z, 0.22)
            if l > 1.7 { s < 0 ? fruit(s * 0.62, y + 0.004, z) : cheese(s * 0.62, y + 0.004, z) }
            if l > 2.3 { jug(s * 0.92, y + 0.004, z, 1, s < 0 ? Paint.glaze : Paint.clay) }
            if l > 2.8 { loaf(s * 1.2, y + 0.004, z, 1.2) }
        }
    }

    func throne() {
        planks(0, 0.07, 0.5, 1.2, 1.0, 0.14, 5, Paint.darkOak)
        at(0, 0.14, 0) {
            for s: Float in [-1, 1] {
                box(.wood, s * 0.34, 0.75, 0.12, 0.085, 1.5, 0.085, Paint.walnut, bevel: 0.014)
                lathe(.brass, s * 0.34, 1.5, 0.12, [(0.04, 0), (0.046, 0.012), (0.02, 0.03), (0.042, 0.065), (0.036, 0.1), (0.01, 0.14), (0, 0.15)], Paint.brass, sides: 12)
                box(.wood, s * 0.34, 0.35, 0.66, 0.085, 0.7, 0.085, Paint.walnut, bevel: 0.014)
                box(.wood, s * 0.34, 0.72, 0.4, 0.11, 0.05, 0.64, Paint.walnut, bevel: 0.018)
                at(s * 0.34, 0.72, 0.73, roll: .pi / 2) { lathe(.wood, 0, -0.055, 0, [(0, 0), (0.055, 0), (0.06, 0.01), (0.06, 0.1), (0.055, 0.11), (0, 0.11)], Paint.walnut, sides: 14) }
                box(.wood, s * 0.34, 0.24, 0.4, 0.04, 0.26, 0.5, Paint.darkOak)
                for q: Float in [0.3, 0.42, 0.54] { rod(.wood, F3(s * 0.34, 0.45, q), F3(s * 0.34, 0.7, q), 0.014, Paint.oak) }
            }
            box(.wood, 0, 0.42, 0.4, 0.62, 0.06, 0.58, Paint.darkOak)
            box(.wood, 0, 0.3, 0.66, 0.6, 0.18, 0.04, Paint.oak)
            box(.wood, 0, 0.98, 0.1, 0.6, 1.02, 0.035, Paint.oak)
            box(.cloth, 0, 0.94, 0.135, 0.46, 0.78, 0.05, Paint.crimson, bevel: 0.024)
            ball(.cloth, 0, 0.47, 0.41, F3(0.28, 0.07, 0.25), Paint.crimson, sides: 20)
            for i in 0..<8 {
                for s: Float in [-1, 1] { rivet(s * 0.25, 0.58 + Float(i) * 0.103, 0.12, .brass, Paint.brass) }
            }
            var crest: [F2] = [F2(0.38, 0), F2(0.38, 0.1), F2(0.2, 0.16), F2(0.09, 0.32), F2(0, 0.38)]
            crest += [F2(-0.09, 0.32), F2(-0.2, 0.16), F2(-0.38, 0.1), F2(-0.38, 0)]
            at(0, 1.47, 0.12) {
                plate(.wood, crest, 0.06, 0, Paint.walnut)
                for k in 0..<8 {
                    at(0, 0.17, 0.034, roll: Float(k) * .pi / 4) { plate(.brass, [F2(0, k % 2 == 0 ? 0.13 : 0.08), F2(0.018, 0.02), F2(-0.018, 0.02)], 0.01, 0.006, Paint.brass) }
                }
            }
        }
    }

    func chest(_ w: Float, _ d: Float, _ h: Float, _ tint: Int = Paint.oak) {
        let body = h * 0.66
        for i in 0..<3 {
            let y = 0.04 + (Float(i) + 0.5) * (body - 0.04) / 3, each = (body - 0.04) / 3 - 0.004
            box(.wood, 0, y, d - 0.03, w, each, 0.04, tint)
            box(.wood, 0, y, 0.03, w, each, 0.04, tint)
            for s: Float in [-1, 1] { box(.wood, s * (w / 2 - 0.02), y, d / 2, 0.04, each, d - 0.09, tint) }
        }
        box(.wood, 0, 0.02, d / 2, w + 0.03, 0.05, d, Paint.darkOak)
        let staves = 7
        let radius = (d - 0.02) / 2, rise = h - body
        func arc(_ t: Float, _ lift: Float) -> F3 { F3(0, body + 0.006 + sin(t) * (rise - 0.02 + lift), d / 2 - cos(t) * (radius + lift - 0.012)) }
        for i in 0..<staves {
            let a = arc(Float(i) / Float(staves) * .pi, 0), b = arc(Float(i + 1) / Float(staves) * .pi, 0), c = (a + b) / 2
            at(0, c.y, c.z, pitch: -atan2(b.y - a.y, b.z - a.z)) { box(.wood, 0, 0, 0, w, 0.03, simd_distance(a, b) - 0.002, tint) }
        }
        for s: Float in [-1, 1] {
            var end: [F2] = []
            for k in 0...10 {
                let p = arc(Float(k) / 10 * .pi, -0.01)
                end.append(F2(p.z, p.y))
            }
            at(s * (w / 2 - 0.022), 0, 0, yaw: -.pi / 2) { plate(.wood, end, 0.03, 0, Paint.darkOak) }
        }
        for x in [-w * 0.32, 0, w * 0.32] {
            box(.iron, x, body / 2 + 0.01, d - 0.005, 0.045, body, 0.008, Paint.iron, bevel: 0.002)
            sheet(.iron, 1, 12, Paint.iron, uv: (F2(0, 0), F2(0.05, d * 1.5))) { u, v in arc(0.02 + v * 3.1, 0.022) + F3(x + (u - 0.5) * 0.045, 0, 0) }
            for q in [0.08, body * 0.5, body - 0.04] { rivet(x, q, d - 0.001) }
        }
        for s: Float in [-1, 1] {
            for t: Float in [0.03, d - 0.03] { box(.iron, s * (w / 2 - 0.012), body / 2, t, 0.036, body - 0.02, 0.055, Paint.iron, bevel: 0.003) }
            tube(.iron, [F3(s * w / 2, body * 0.6, d * 0.36), F3(s * (w / 2 + 0.03), body * 0.5, d * 0.4), F3(s * (w / 2 + 0.03), body * 0.5, d * 0.6), F3(s * w / 2, body * 0.6, d * 0.64)], [0.008], Paint.iron, sides: 6)
        }
        box(.iron, 0, body - 0.06, d + 0.006, 0.12, 0.13, 0.014, Paint.iron, bevel: 0.005)
        box(.brass, 0, body - 0.075, d + 0.015, 0.03, 0.045, 0.006, Paint.brass, bevel: 0.002)
        box(.iron, 0, body + 0.03, d + 0.008, 0.04, 0.1, 0.012, Paint.iron, bevel: 0.003)
    }

    func barrel(_ r: Float, _ h: Float, _ tint: Int = Paint.oak, open: Bool = false) {
        let staves = 18
        func bulge(_ t: Float) -> Float { r * (0.82 + 0.18 * sin(t * .pi)) }
        for k in 0..<staves {
            let a0 = (Float(k) + 0.02) / Float(staves) * 2 * .pi, a1 = (Float(k) + 0.98) / Float(staves) * 2 * .pi
            let shift = random(), lift = random(-0.002, 0.002)
            var points: [(F3, F3, F2)] = []
            var faces: [(Int, Int, Int)] = []
            for i in 0...8 {
                let t = Float(i) / 8, q = bulge(t) + lift
                for a in [a0, a1] { points.append((F3(cos(a) * q, t * h, sin(a) * q), F3(cos(a), -0.4 * cos(t * .pi), sin(a)), F2(shift + (a - a0) * r, shift + t * h))) }
                if i > 0 {
                    let o = i * 2
                    faces += [(o, o - 2, o - 1), (o, o - 1, o + 1)]
                }
            }
            surface(.wood, points, faces, tint, random(0.75, 1.15))
        }
        let rim = r * 0.82
        lathe(.wood, 0, 0, 0, [(rim, h), (rim - 0.022, h), (rim - 0.024, open ? h * 0.35 : h - 0.035), (0, open ? h * 0.35 : h - 0.035)], Paint.darkOak, sides: 24)
        lathe(.wood, 0, 0, 0, [(0, 0.03), (rim - 0.024, 0.03), (rim - 0.022, 0), (rim, 0)], Paint.darkOak, sides: 24)
        if !open {
            for k in 0..<5 {
                let x = (Float(k) - 2) * rim * 0.38, reach = sqrt(max(0.001, (rim - 0.024) * (rim - 0.024) - pow(abs(x) + rim * 0.17, 2)))
                box(.wood, x, h - 0.03, 0, rim * 0.375, 0.014, reach * 2, tint, bevel: 0.003)
            }
        }
        for t: Float in [0.05, 0.2, 0.8, 0.95] {
            let a = bulge(t - 0.025) + 0.004, b = bulge(t + 0.025) + 0.004
            lathe(.iron, 0, 0, 0, [(a - 0.004, (t - 0.025) * h), (a + 0.003, (t - 0.025) * h), (b + 0.003, (t + 0.025) * h), (b - 0.004, (t + 0.025) * h)], Paint.iron, sides: 24)
            at(0, 0, 0, yaw: random(0, 6)) { rivet(0, t * h, bulge(t) + 0.005) }
        }
    }

    func cask(_ x: Float, _ y: Float, _ r: Float, _ l: Float) {
        at(x, y, l + 0.05, pitch: -.pi / 2) { barrel(r, l) }
        at(x, y, l + 0.05) {
            rod(.brass, F3(0, -r * 0.52, -0.05), F3(0, -r * 0.52, 0.09), 0.013, Paint.brass)
            rod(.brass, F3(0, -r * 0.52, 0.075), F3(0, -r * 0.52 - 0.045, 0.082), 0.01, Paint.brass)
            rod(.wood, F3(0, -r * 0.52, 0.045), F3(0, -r * 0.52 + 0.05, 0.045), 0.008, Paint.walnut)
            box(.wood, 0, -r * 0.52 + 0.055, 0.045, 0.05, 0.014, 0.014, Paint.walnut)
        }
        rod(.wood, F3(x, y + r * 0.96, l * 0.5 + 0.05), F3(x, y + r + 0.025, l * 0.5 + 0.05), 0.026, Paint.pine)
    }

    func caskRack(_ w: Float) {
        let l: Float = 0.85, r: Float = 0.33, count = max(1, Int(w / 0.76))
        for z: Float in [0.22, 0.74] {
            box(.wood, 0, 0.09, z, w, 0.16, 0.12, Paint.darkOak, bevel: 0.015)
        }
        for i in 0..<count {
            let x = (Float(i) - Float(count - 1) / 2) * 0.74
            cask(x, 0.49, r, l)
            for s: Float in [-1, 1] {
                for z: Float in [0.22, 0.74] { at(x + s * 0.22, 0.2, z, roll: s * 0.6) { box(.wood, 0, 0, 0, 0.15, 0.06, 0.1, Paint.oak) } }
            }
            if i > 0 { cask(x - 0.37, 0.49 + 0.575, r, l) }
        }
        bucket(count > 1 ? 0.0 : 0.2, 1.05, 0.11)
    }

    func bucket(_ x: Float, _ z: Float, _ r: Float) {
        lathe(.wood, x, 0, z, [(0, 0.01), (r * 0.82, 0.01), (r * 0.82, 0), (r, r * 1.7), (r * 0.92, r * 1.7), (r * 0.78, 0.1), (0, 0.1)], Paint.oak, sides: 14, flat: true)
        for t: Float in [0.25, 1.35] { lathe(.iron, x, r * t, z, [(r * (0.83 + t * 0.105), 0), (r * (0.85 + t * 0.105), 0.022), (r * (0.8 + t * 0.105), 0.022)], Paint.iron, sides: 14) }
        tube(.iron, (0...8).map { k in F3(x + cos(Float(k) / 8 * .pi) * r, r * 1.5 + sin(Float(k) / 8 * .pi) * r * 0.9, z) }, [0.005], Paint.iron, sides: 5)
    }

    func sack(_ x: Float, _ y: Float, _ z: Float, _ s: Float, _ tint: Int = Paint.linen, open: Bool = false) {
        let phase = random(0, 6)
        let shape: [(Float, Float)] = open ? [(0.0, 0.0), (0.2, 0.0), (0.245, 0.08), (0.25, 0.22), (0.22, 0.4), (0.225, 0.44), (0.24, 0.45), (0.2, 0.43), (0.19, 0.38), (0, 0.4)] : [(0.0, 0.0), (0.2, 0.0), (0.25, 0.08), (0.255, 0.22), (0.2, 0.4), (0.085, 0.5), (0.045, 0.54), (0.09, 0.6), (0.075, 0.61), (0, 0.55)]
        at(x, y, z, scale: F3(repeating: s)) {
            sheet(.cloth, 22, shape.count * 2 - 2, tint, uv: (F2(0, 0), F2(1.4, 0.9))) { u, v in
                let t = max(0, min(Float(shape.count) - 1.001, v * Float(shape.count - 1))), i = Int(t), f = t - Float(i)
                let r = shape[i].0 + (shape[i + 1].0 - shape[i].0) * f, h = shape[i].1 + (shape[i + 1].1 - shape[i].1) * f
                let a = -u * 2 * .pi, fold = 1 + 0.05 * sin(a * 3 + phase) + (h > 0.36 ? 0.07 * sin(a * 9 + phase) : 0.018 * sin(a * 7 + h * 14))
                return F3(cos(a) * r * fold, h, sin(a) * r * fold)
            }
            if open {
                for _ in 0..<26 {
                    let a = random(0, 6.28), q = sqrt(random()) * 0.16
                    ball(.matter, cos(a) * q, 0.41 + random(0, 0.03), sin(a) * q, F3(0.034, 0.028, 0.03), pick([0xA9834F, 0x9A7444, 0xB59059]), sides: 6)
                }
            } else {
                lathe(.leather, 0, 0.53, 0, [(0.05, 0), (0.06, 0.008), (0.06, 0.02), (0.05, 0.028)], Paint.tan, sides: 12)
            }
        }
    }

    func crate(_ x: Float, _ y: Float, _ z: Float, _ s: Float, yaw: Float = 0) {
        at(x, y, z, yaw: yaw) {
            for i in 0..<4 {
                let q = (Float(i) + 0.5) / 4 * s
                for t: Float in [-1, 1] {
                    box(.wood, 0, q, t * (s / 2 - 0.01), s - 0.02, s / 4 - 0.012, 0.018, Paint.pine)
                    box(.wood, t * (s / 2 - 0.01), q, 0, 0.018, s / 4 - 0.012, s - 0.05, Paint.pine)
                }
                box(.wood, 0, s - 0.004, q - s / 2, s, 0.018, s / 4 - 0.008, Paint.pine)
            }
            for t: Float in [-1, 1] {
                for q: Float in [-1, 1] {
                    box(.wood, t * (s / 2 - 0.04), s / 2, q * (s / 2 + 0.008), 0.06, s, 0.018, Paint.ash)
                    for h: Float in [0.12, 0.88] { at(0, 0, 0, yaw: q > 0 ? 0 : .pi) { rivet(t * (s / 2 - 0.04), s * h, s / 2 + 0.017, r: 0.006) } }
                }
            }
        }
    }

    func sword(_ l: Float = 0.92) {
        at(0, 0.24, 0, scale: F3(1, 1, 0.2)) { lathe(.iron, 0, 0, 0, [(0.027, 0), (0.023, l * 0.7), (0.016, l * 0.93), (0, l)], Paint.steel, sides: 4, flat: true) }
        box(.iron, 0, 0.23, 0, 0.2, 0.022, 0.03, Paint.pewter, bevel: 0.007)
        for s: Float in [-1, 1] { ball(.iron, s * 0.1, 0.23, 0, F3(0.015, 0.015, 0.016), Paint.pewter, sides: 8) }
        rod(.leather, F3(0, 0.07, 0), F3(0, 0.22, 0), 0.014, Paint.hide)
        for k in 0..<5 { lathe(.brass, 0, 0.08 + Float(k) * 0.03, 0, [(0.014, 0), (0.0165, 0.002), (0.014, 0.004)], Paint.brass, sides: 8) }
        ball(.brass, 0, 0.045, 0, F3(0.028, 0.028, 0.018), Paint.brass, sides: 12)
    }

    func shield(_ s: Float, _ field: Int, _ band: Int) {
        var outline: [F2] = [F2(-0.3, 0.36), F2(-0.15, 0.385), F2(0, 0.39), F2(0.15, 0.385), F2(0.3, 0.36)]
        let edge: [F2] = [F2(0.305, 0.12), F2(0.27, -0.08), F2(0.18, -0.27), F2(0, -0.44)]
        outline += edge + edge.dropLast().reversed().map { F2(-$0.x, $0.y) }
        outline = outline.map { $0 * s }
        at(0, 0, 0.03) {
            plate(.wood, outline, 0.02, 0.05 * s, field)
            tube(.iron, (outline + [outline[0]]).map { F3($0.x, $0.y, 0) }, [0.014 * s], Paint.pewter, sides: 7)
            for p in outline { rivet(p.x * 0.93, p.y * 0.93, 0.02, .brass, Paint.brass, r: 0.009) }
            at(0, 0, 0.012) {
                for k in 0..<4 { at(0, -0.01, 0.05 * s, roll: Float(k) * .pi / 2) { plate(.leather, [F2(0, 0), F2(0.03, 0.05) * s, F2(0, k == 2 ? 0.27 : 0.2) * s, F2(-0.03, 0.05) * s], 0.012, 0, band) } }
            }
            at(0, -0.01, 0.055 * s, pitch: .pi / 2) { lathe(.iron, 0, 0, 0, [(0.075 * s, 0), (0.07 * s, 0.012), (0.045 * s, 0.04 * s), (0, 0.055 * s)], Paint.steel, sides: 16) }
        }
    }

    func polearm(_ kind: Int, _ h: Float) {
        rod(.wood, F3(0, 0, 0), F3(0, h, 0), 0.016, Paint.ash)
        lathe(.iron, 0, 0, 0, [(0, 0), (0.019, 0.02), (0.019, 0.08), (0.016, 0.08)], Paint.iron, sides: 8)
        lathe(.iron, 0, h - 0.12, 0, [(0.018, 0), (0.021, 0.01), (0.017, 0.14), (0.01, 0.16)], Paint.iron, sides: 8)
        at(0, h + 0.02, 0, scale: F3(1, 1, 0.25)) { lathe(.iron, 0, 0, 0, [(0.012, 0), (0.036, 0.06), (0.026, 0.15), (0, 0.29)], Paint.steel, sides: 4, flat: true) }
        if kind == 1 {
            at(0, h - 0.04, 0) {
                plate(.iron, [F2(0.01, 0.05), F2(0.13, 0.13), F2(0.17, 0), F2(0.13, -0.14), F2(0.01, -0.05)], 0.009, 0.003, Paint.steel)
                plate(.iron, [F2(-0.01, 0.03), F2(-0.12, -0.03), F2(-0.01, -0.03)], 0.009, 0.003, Paint.steel)
            }
        }
    }

    func weaponRack(_ w: Float) {
        for s: Float in [-1, 1] {
            box(.wood, s * (w / 2 - 0.05), 0.78, 0.08, 0.08, 1.56, 0.08, Paint.darkOak, bevel: 0.012)
            box(.wood, s * (w / 2 - 0.05), 0.05, 0.25, 0.09, 0.1, 0.5, Paint.darkOak, bevel: 0.014)
        }
        for y: Float in [0.42, 1.18] {
            box(.wood, 0, y, 0.14, w - 0.04, 0.09, 0.05, Paint.oak)
            for s: Float in [-1, 1] { rivet(s * (w / 2 - 0.05), y, 0.167) }
        }
        box(.wood, 0, 0.1, 0.3, w - 0.1, 0.05, 0.3, Paint.oak)
        let count = Int((w - 0.24) / 0.19)
        for i in 0..<count {
            let x = (Float(i) - Float(count - 1) / 2) * 0.19
            for s: Float in [-1, 1] { rod(.wood, F3(x + s * 0.035, 1.18, 0.15), F3(x + s * 0.035, 1.2, 0.27), 0.009, Paint.walnut, sides: 6) }
            if i % 3 == 2 {
                at(x, 0.12, 0.34, pitch: -0.11) { polearm(i % 2, 1.75) }
            } else {
                at(x, 1.38, 0.215, roll: .pi) { sword(random(0.84, 0.98)) }
            }
        }
    }

    func poleRack(_ w: Float) {
        for y: Float in [0.3, 1.25] { box(.wood, 0, y, 0.14, w, 0.07, 0.24, Paint.darkOak, bevel: 0.012) }
        for s: Float in [-1, 1] { box(.wood, s * (w / 2 - 0.03), 0.65, 0.04, 0.06, 1.3, 0.06, Paint.oak) }
        let count = Int((w - 0.12) / 0.21)
        for i in 0..<count {
            let x = (Float(i) - Float(count - 1) / 2) * 0.21
            at(x, 0, 0.17, yaw: i % 2 == 1 ? random(0.5, 1.0) : 0) { polearm(i % 2, random(1.85, 2.0)) }
        }
    }

    func armour(_ cloth: Int) {
        box(.wood, 0, 0.03, 0.32, 0.52, 0.06, 0.09, Paint.darkOak)
        box(.wood, 0, 0.03, 0.32, 0.09, 0.06, 0.5, Paint.darkOak)
        rod(.wood, F3(0, 0.05, 0.32), F3(0, 1.55, 0.32), 0.025, Paint.oak)
        box(.wood, 0, 1.38, 0.32, 0.42, 0.05, 0.05, Paint.oak)
        at(0, 0, 0.32) {
            at(0, 0, 0, scale: F3(1, 1, 0.72)) {
                lathe(.iron, 0, 0, 0, [(0.165, 0.99), (0.175, 0.995), (0.168, 1.03), (0.19, 1.1), (0.215, 1.22), (0.205, 1.32), (0.16, 1.41), (0.095, 1.45), (0.088, 1.47), (0.08, 1.45)], Paint.steel, sides: 26)
                for k in 0..<4 {
                    let y = 0.98 - Float(k) * 0.055
                    lathe(.iron, 0, y, 0, [(0.17 + Float(k) * 0.011, 0.02), (0.186 + Float(k) * 0.013, -0.045), (0.178 + Float(k) * 0.013, -0.045)], Paint.steel, sides: 24)
                }
                lathe(.leather, 0, 0.985, 0, [(0.172, 0), (0.182, 0.004), (0.182, 0.038), (0.172, 0.042)], Paint.hide, sides: 22)
            }
            sheet(.cloth, 26, 5, cloth, uv: (F2(0, 0), F2(1.1, 0.3))) { u, v in
                let a = -u * 2 * .pi, r = 0.18 + v * 0.045 + 0.014 * v * sin(a * 11)
                return F3(cos(a) * r, 0.83 - v * 0.24, sin(a) * r * 0.76)
            }
            box(.brass, 0, 1.005, 0.137, 0.05, 0.05, 0.012, Paint.brass, bevel: 0.004)
            tube(.iron, [F3(0, 1.06, 0.135), F3(0, 1.2, 0.163), F3(0, 1.33, 0.146)], [0.004, 0.007, 0.004], Paint.steel, sides: 6)
            for s: Float in [-1, 1] {
                for k in 0..<4 { at(s * (0.225 + Float(k) * 0.014), 1.375 - Float(k) * 0.05, 0, roll: -s * (0.35 + Float(k) * 0.14), scale: F3(1, 0.75, 1.1)) { lathe(.iron, 0, 0, 0, [(0.1, -0.05), (0.095, 0.0), (0.066, 0.052), (0, 0.075)], Paint.steel, sides: 16) } }
                tube(.iron, [F3(s * 0.285, 1.22, 0), F3(s * 0.305, 1.08, 0.01), F3(s * 0.3, 0.98, 0.03)], [0.058, 0.05, 0.044], Paint.steel, sides: 14)
                ball(.iron, s * 0.303, 0.98, 0.03, F3(0.055, 0.05, 0.058), Paint.steel, sides: 12)
                tube(.iron, [F3(s * 0.3, 0.96, 0.04), F3(s * 0.29, 0.82, 0.08), F3(s * 0.285, 0.75, 0.1)], [0.046, 0.036, 0.046], Paint.steel, sides: 14)
                for k in 0..<3 { rivet(s * 0.12, 1.32 - Float(k) * 0.02, 0.13, .brass, Paint.brass, r: 0.006) }
            }
            at(0, 1.5, 0, scale: F3(0.86, 1, 1)) {
                lathe(.iron, 0, 0, 0, [(0.135, 0), (0.12, 0.03), (0.118, 0.12), (0.125, 0.18), (0.11, 0.25), (0.06, 0.305), (0, 0.32)], Paint.steel, sides: 24)
                lathe(.brass, 0, 0.0, 0, [(0.137, -0.004), (0.142, 0.004), (0.132, 0.016)], Paint.brass, sides: 24)
            }
            box(.matter, 0, 1.665, 0.111, 0.16, 0.014, 0.025, 0x0A0A0B, bevel: 0.002)
            box(.brass, 0, 1.6, 0.121, 0.016, 0.17, 0.012, Paint.brass, bevel: 0.003)
            for s: Float in [-1, 1] {
                for i in 0..<3 {
                    for j in 0..<2 { ball(.matter, s * (0.03 + Float(j) * 0.02), 1.56 + Float(i) * 0.022, 0.117 - Float(j) * 0.005, F3(0.004, 0.004, 0.004), 0x0A0A0B, sides: 5) }
                }
            }
            for k in 0..<8 {
                let a = Float(k) * 0.16
                tube(.cloth, [F3(0, 1.81 - a * 0.01, -0.01 - a * 0.03), F3(sin(Float(k)) * 0.015, 1.89 - a * 0.07, -0.05 - a * 0.07), F3(sin(Float(k) * 2) * 0.025, 1.8 - a * 0.14, -0.15 - a * 0.05)], [0.01, 0.026, 0.005], cloth, sides: 7)
            }
        }
    }

    func grindstone() {
        for s: Float in [-1, 1] {
            for t: Float in [-1, 1] { at(s * 0.17, 0.33, 0.4 + t * 0.14, pitch: -t * 0.32) { box(.wood, 0, 0, 0, 0.05, 0.7, 0.06, Paint.darkOak) } }
            box(.wood, s * 0.17, 0.22, 0.4, 0.045, 0.05, 0.46, Paint.oak)
            box(.wood, s * 0.17, 0.66, 0.4, 0.07, 0.07, 0.16, Paint.oak)
        }
        at(-0.05, 0.66, 0.4, roll: -.pi / 2) { lathe(.stone, 0, 0, 0, [(0, 0), (0.25, 0), (0.262, 0.008), (0.262, 0.092), (0.25, 0.1), (0, 0.1)], Paint.stone, sides: 32) }
        rod(.iron, F3(-0.22, 0.66, 0.4), F3(0.28, 0.66, 0.4), 0.014, Paint.iron)
        tube(.iron, [F3(0.28, 0.66, 0.4), F3(0.28, 0.79, 0.45)], [0.011], Paint.iron)
        rod(.wood, F3(0.27, 0.79, 0.45), F3(0.36, 0.79, 0.45), 0.017, Paint.walnut)
        at(0, 0.29, 0.4) {
            box(.wood, 0, 0, 0, 0.26, 0.03, 0.4, Paint.oak)
            for s: Float in [-1, 1] { box(.wood, 0, 0.05, s * 0.2, 0.26, 0.1, 0.02, Paint.oak) }
        }
    }

    func arrows() {
        barrel(0.24, 0.58, Paint.oak, open: true)
        for _ in 0..<26 {
            let a = random(0, 6.28), r = sqrt(random()) * 0.14, h = random(0.76, 0.86)
            at(cos(a) * r, 0.21, sin(a) * r, pitch: sin(a) * 0.14, roll: -cos(a) * 0.14) {
                rod(.wood, F3(0, 0, 0), F3(0, h, 0), 0.0045, Paint.pine, sides: 5)
                let shade = pick([0xE4DCCB, 0x8E2B29, 0x9A9080])
                for k in 0..<3 { at(0, h - 0.1, 0, yaw: Float(k) * 2.094) { plate(.cloth, [F2(0.004, -0.05), F2(0.022, -0.03), F2(0.022, 0.05), F2(0.004, 0.06)], 0.0015, 0, shade) } }
            }
        }
    }

    func anvil() {
        lathe(.wood, 0, 0, 0.32, [(0, 0), (0.25, 0), (0.24, 0.06), (0.225, 0.5), (0.215, 0.52), (0, 0.525)], Paint.grey, sides: 20)
        for y: Float in [0.1, 0.42] { lathe(.iron, 0, y, 0.32, [(0.236, 0), (0.246, 0.003), (0.243, 0.04), (0.23, 0.042)], Paint.iron, sides: 20) }
        at(0, 0.52, 0.32) {
            box(.iron, 0, 0.03, 0, 0.26, 0.06, 0.18, Paint.iron, bevel: 0.016)
            box(.iron, 0, 0.1, 0, 0.15, 0.1, 0.1, Paint.iron, bevel: 0.02)
            box(.iron, 0.02, 0.19, 0, 0.32, 0.085, 0.13, Paint.pewter, bevel: 0.01)
            tube(.iron, [F3(-0.12, 0.185, 0), F3(-0.21, 0.195, 0), F3(-0.32, 0.215, 0)], [0.052, 0.036, 0.006], Paint.pewter, sides: 14)
            at(0.04, 0.255, 0.02, yaw: 0.6) {
                rod(.wood, F3(-0.02, 0, 0), F3(0.24, 0, 0), 0.013, Paint.ash)
                box(.iron, -0.02, 0, 0, 0.05, 0.05, 0.12, Paint.iron)
            }
        }
    }

    func scroll(_ x: Float, _ y: Float, _ z: Float, _ l: Float, _ r: Float, yaw: Float) {
        at(x, y + r, z, yaw: yaw, roll: .pi / 2) {
            lathe(.matter, 0, -l / 2, 0, [(0, 0.004), (r * 0.35, 0.004), (r * 0.45, 0.001), (r * 0.6, 0.004), (r * 0.72, 0), (r, 0), (r, l), (r * 0.72, l), (r * 0.6, l - 0.004), (r * 0.45, l), (0, l - 0.004)], Paint.parchment, sides: 12)
            lathe(.cloth, 0, -0.006, 0, [(r, 0), (r + 0.0025, 0.002), (r + 0.0025, 0.012), (r, 0.014)], pick([Paint.crimson, Paint.teal]), sides: 12)
        }
    }

    func book(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ tint: Int, plain: Bool = false) {
        if plain {
            block(.leather, x, y, z, w, h, d, tint)
            if random() > 0.5 { spine(.brass, x, y + h * 0.7, z + d / 2 + 0.001, w * 0.8, 0.022, Paint.brass) }
            return
        }
        box(.leather, x, y + h / 2, z, w, h, d, tint, bevel: min(0.006, w * 0.25))
        box(.matter, x, y + h + 0.0004, z - 0.004, w * 0.72, 0.002, d * 0.93, Paint.parchment, bevel: 0)
        for t: Float in [0.16, 0.5, 0.84] { box(.leather, x, y + h * t, z + d / 2 + 0.001, w * 0.94, 0.007, 0.006, tint, bevel: 0) }
        if random() > 0.5 { box(.brass, x, y + h * 0.67, z + d / 2 + 0.0008, w * 0.72, 0.028, 0.003, Paint.brass, bevel: 0) }
    }

    func block(_ finish: Finish, _ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ tint: Int) {
        let a = w / 2, b = d / 2, shift = F2(random(), random()), round = min(0.4, w * 5)
        let front = simd_normalize(F3(round, 0, 1)), other = F3(-front.x, 0, front.z)
        let points: [(F3, F3, F2)] = [
            (F3(x - a, y, z + b), other, shift), (F3(x + a, y, z + b), front, shift + F2(w, 0)), (F3(x + a, y + h, z + b), front, shift + F2(w, h)), (F3(x - a, y + h, z + b), other, shift + F2(0, h)),
            (F3(x - a, y + h, z + b), F3(0, 1, 0), shift), (F3(x + a, y + h, z + b), F3(0, 1, 0), shift + F2(w, 0)), (F3(x + a, y + h, z - b), F3(0, 1, 0), shift + F2(w, d)), (F3(x - a, y + h, z - b), F3(0, 1, 0), shift + F2(0, d)),
            (F3(x + a, y, z + b), F3(1, 0, 0), shift), (F3(x + a, y, z - b), F3(1, 0, 0), shift + F2(d, 0)), (F3(x + a, y + h, z - b), F3(1, 0, 0), shift + F2(d, h)), (F3(x + a, y + h, z + b), F3(1, 0, 0), shift + F2(0, h)),
            (F3(x - a, y, z + b), F3(-1, 0, 0), shift), (F3(x - a, y, z - b), F3(-1, 0, 0), shift + F2(d, 0)), (F3(x - a, y + h, z - b), F3(-1, 0, 0), shift + F2(d, h)), (F3(x - a, y + h, z + b), F3(-1, 0, 0), shift + F2(0, h))
        ]
        surface(finish, points, (0..<4).flatMap { (i: Int) -> [(Int, Int, Int)] in let k = i * 4; return [(k, k + 1, k + 2), (k, k + 2, k + 3)] }, tint, random(0.85, 1.15))
    }

    func spine(_ finish: Finish, _ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ tint: Int) {
        let n = F3(0, 0, 1)
        surface(finish, [(F3(x - w / 2, y, z), n, F2(0, 0)), (F3(x + w / 2, y, z), n, F2(w, 0)), (F3(x + w / 2, y + h, z), n, F2(w, h)), (F3(x - w / 2, y + h, z), n, F2(0, h))], [(0, 1, 2), (0, 2, 3)], tint)
    }

    func flatBook(_ x: Float, _ y: Float, _ z: Float, _ s: Float, yaw: Float) -> Float {
        let h = random(0.03, 0.062), tint = pick([Paint.hide, 0x5B1F22, 0x27414A, 0x3D4A2C, Paint.black, Paint.tan])
        at(x, y, z, yaw: yaw) {
            for q in [0.003, h - 0.003] { box(.leather, 0, q, 0, 0.18 * s, 0.006, 0.25 * s, tint, bevel: 0.002) }
            box(.matter, 0.004, h / 2, 0, 0.168 * s, h - 0.01, 0.236 * s, Paint.parchment, bevel: 0.002)
            box(.leather, -0.088 * s, h / 2, 0, 0.008, h, 0.25 * s, tint, bevel: 0.003)
            for t: Float in [-1, 1] { box(.brass, 0.08 * s, h / 2, t * 0.07 * s, 0.026, h + 0.002, 0.014, Paint.brass, bevel: 0.002) }
        }
        return h
    }

    func openBook(_ w: Float, _ d: Float) {
        box(.leather, 0, 0.005, 0, w + 0.02, 0.008, d + 0.02, Paint.hide, bevel: 0.003)
        for s: Float in [-1, 1] { box(.matter, s * w / 4, 0.017, 0, w / 2 - 0.012, 0.018, d - 0.008, Paint.parchment, bevel: 0.004) }
        sheet(.print, 20, 2, 0xFFFFFF, uv: (F2(0.004, 0.496), F2(0.496, 0.004))) { u, v in
            let t = abs(u - 0.5) * 2
            return F3((u - 0.5) * w, 0.02 + 0.026 * sin(pow(t, 0.55) * .pi) * (1 - t * 0.3) + 0.007 * t, (v - 0.5) * -d)
        }
        box(.cloth, 0.012, 0.024, d / 2 + 0.02, 0.012, 0.002, 0.07, Paint.crimson, bevel: 0.0005)
    }

    func inkwell(_ x: Float, _ y: Float, _ z: Float) {
        lathe(.clay, x, y, z, [(0, 0), (0.028, 0), (0.032, 0.012), (0.027, 0.035), (0.013, 0.042), (0.016, 0.05), (0.01, 0.05), (0.009, 0.042), (0, 0.04)], 0x2B3438, sides: 12)
        tube(.matter, [F3(x, y + 0.04, z), F3(x + 0.03, y + 0.14, z - 0.01), F3(x + 0.075, y + 0.24, z - 0.02)], [0.002], 0xE9E3D3, sides: 5)
        at(x + 0.05, y + 0.18, z - 0.014, roll: -0.42) { plate(.cloth, [F2(0, -0.07), F2(0.018, -0.03), F2(0.02, 0.05), F2(0.002, 0.1), F2(-0.012, 0.04), F2(-0.01, -0.04)], 0.001, 0, 0xEDE7DA) }
    }

    func helm(_ x: Float, _ y: Float, _ z: Float) {
        at(x, y, z, yaw: random(-0.7, 0.7), scale: F3(0.86, 1, 1)) {
            lathe(.iron, 0, 0, 0, [(0.12, 0.03), (0.13, 0), (0.136, 0), (0.126, 0.035), (0.122, 0.1), (0.108, 0.17), (0.06, 0.22), (0, 0.235)], Paint.steel, sides: 24)
            lathe(.brass, 0, 0.03, 0, [(0.127, 0), (0.132, 0.003), (0.128, 0.022)], Paint.brass, sides: 24)
            box(.iron, 0, -0.005, 0.13, 0.022, 0.12, 0.007, Paint.steel, bevel: 0.002)
            for k in 0..<10 { at(0, 0, 0, yaw: Float(k) * 0.628) { rivet(0, 0.041, 0.129, .brass, Paint.brass, r: 0.006) } }
        }
    }

    func workbench(_ l: Float) {
        table(l, 0.78, 0.84, Paint.oak)
        let y: Float = 0.842
        box(.cloth, 0.1, y + 0.002, 0.42, 0.95, 0.003, 0.4, Paint.wool, bevel: 0)
        for k in 0..<2 { at(0.62, y + 0.022, 0.34 + Float(k) * 0.15, roll: .pi / 2) { at(0, 0, 0, yaw: .pi / 2) { sword(0.8) } } }
        helm(-l / 2 + 0.3, y + 0.055, 0.25)
        helm(-l / 2 + 0.36, y + 0.055, 0.56)
        at(l / 2 - 0.2, y + 0.02, 0.4, yaw: 0.5) {
            box(.stone, 0, 0, 0, 0.09, 0.035, 0.22, Paint.stone, bevel: 0.01)
        }
        at(0.1, y + 0.02, 0.17, yaw: 0.2) {
            rod(.wood, F3(0, 0, 0), F3(0.28, 0, 0), 0.014, Paint.ash)
            box(.iron, 0.28, 0.004, 0, 0.045, 0.045, 0.11, Paint.iron)
        }
        for i in 0..<16 { lathe(.iron, -0.24 + Float(i % 4) * 0.02 + random(-0.004, 0.004), y, 0.12 + Float(i / 4) * 0.02, [(0.007, 0), (0.0085, 0.003), (0.004, 0.007)], Paint.iron, sides: 6) }
        candlestick(l / 2 - 0.18, y, 0.16, 0.16)
        at(0, 0, 0) { shieldLean(l) }
    }

    func shieldLean(_ l: Float) {
        for s: Float in [-0.38, 0.36] { at(s, 0.43, 0.68, pitch: -0.2) { shield(0.9, s < 0 ? 0x8E2B29 : 0x25616B, 0xE0C27A) } }
    }

    func mapTable(_ l: Float, _ d: Float) {
        table(l, d, 0.86, Paint.walnut)
        let y: Float = 0.862
        let w = l - 0.3, h = d - 0.16
        sheet(.print, 28, 20, 0xFFFFFF, uv: (F2(0.002, 0.998), F2(0.498, 0.502))) { u, v in
            let curl = pow(abs(u - 0.5) * 2, 10) * 0.03
            return F3((u - 0.5) * w, y + 0.003 + curl + 0.0015 * sin(u * 21) * sin(v * 17), d / 2 + (v - 0.5) * h)
        }
        for (i, p) in [F2(-0.28, 0.1), F2(-0.2, 0.02), F2(-0.31, -0.04), F2(0.05, -0.1), F2(0.13, -0.14), F2(0.1, -0.02), F2(0.25, 0.08)].enumerated() {
            let red = i < 3
            lathe(.wood, p.x * w, y + 0.005, d / 2 + p.y * h, [(0, 0), (0.021, 0), (0.021, 0.008), (0.01, 0.018), (0.008, 0.036), (0.014, 0.042), (0.012, 0.056), (0, 0.062)], red ? 0xA8342B : 0x2C7680, sides: 12)
            rod(.brass, F3(p.x * w, y + 0.05, d / 2 + p.y * h), F3(p.x * w, y + 0.12, d / 2 + p.y * h), 0.0016, Paint.brass, sides: 5)
            at(p.x * w, y + 0.105, d / 2 + p.y * h) { plate(.cloth, [F2(0, 0.014), F2(0.04, 0), F2(0, -0.014)], 0.0015, 0, red ? Paint.crimson : Paint.teal) }
        }
        candlestick(-l / 2 + 0.11, y, 0.12, 0.2)
        inkwell(l / 2 - 0.1, y, 0.14)
        at(0.1 * w, y + 0.008, d / 2 + h * 0.22, yaw: 0.5) {
            for s: Float in [-1, 1] { at(0, 0, 0, yaw: s * 0.22) { tube(.brass, [F3(0, 0.004, 0), F3(0, 0.004, 0.11), F3(0, 0.001, 0.17)], [0.005, 0.004, 0.0008], Paint.brass, sides: 6) } }
            ball(.brass, 0, 0.005, 0, F3(0.01, 0.007, 0.01), Paint.brass, sides: 8)
        }
        at(w * 0.36, y + 0.012, d / 2 + h * 0.2) {
            lathe(.brass, 0, 0, 0, [(0, 0), (0.05, 0), (0.054, 0.006), (0.054, 0.02), (0.048, 0.022), (0.046, 0.014), (0, 0.014)], Paint.brass, sides: 22)
            lathe(.matter, 0, 0.0145, 0, [(0.046, 0), (0, 0.0004)], Paint.wax, sides: 18)
            at(0, 0.018, 0, yaw: 0.7, pitch: -.pi / 2) { plate(.iron, [F2(0, 0.038), F2(0.006, 0), F2(0, -0.038), F2(-0.006, 0)], 0.0015, 0.001, 0x2F4F6A) }
        }
        scroll(0, y, 0.1, 0.4, 0.022, yaw: 0.05)
        scroll(0.12, y, d - 0.05, 0.34, 0.018, yaw: -0.08)
        at(-w * 0.42, y + 0.008, d * 0.74, yaw: 0.8, pitch: -.pi / 2) { at(0, -0.2, 0, scale: F3(0.55, 0.42, 0.6)) { sword(0.62) } }
    }

    func shelfFrame(_ w: Float, _ h: Float, _ d: Float, _ shelves: Int, _ tint: Int) -> Float {
        for s: Float in [-1, 1] {
            box(.wood, s * (w / 2 - 0.022), h / 2, d / 2, 0.044, h, d, tint, bevel: 0.01)
            box(.wood, s * (w / 2 - 0.022), 0.06, d / 2 + 0.006, 0.062, 0.12, d + 0.012, Paint.walnut)
        }
        let boards = max(3, Int(w / 0.2))
        for i in 0..<boards { box(.wood, (Float(i) + 0.5) / Float(boards) * (w - 0.08) - (w - 0.08) / 2, h / 2, 0.012, (w - 0.08) / Float(boards) - 0.003, h - 0.06, 0.018, tint) }
        let step = (h - 0.16) / Float(shelves)
        for i in 0...shelves { box(.wood, 0, 0.1 + Float(i) * step, d / 2, w - 0.07, 0.03, d - 0.02, tint) }
        box(.wood, 0, h + 0.012, d / 2 + 0.008, w + 0.05, 0.045, d + 0.03, Paint.walnut, bevel: 0.014)
        box(.wood, 0, h - 0.03, d - 0.002, w - 0.02, 0.05, 0.018, Paint.walnut, bevel: 0.007)
        return step
    }

    func bookcase(_ w: Float, _ h: Float) {
        let d: Float = 0.36, rows = Int(h / 0.4), step = shelfFrame(w, h, d, rows, Paint.darkOak)
        for row in 0..<rows {
            var x = -w / 2 + 0.055
            let y = 0.116 + Float(row) * step
            while x < w / 2 - 0.1 {
                let kind = random()
                if kind < 0.07 && x < w / 2 - 0.36 {
                    var lift = y
                    for _ in 0..<3 { lift += flatBook(x + 0.13, lift, 0.17, 0.95, yaw: 1.57 + random(-0.12, 0.12)) }
                    x += 0.27
                } else if kind < 0.1 && x < w / 2 - 0.3 {
                    for k in 0..<3 { scroll(x + 0.05 + Float(k % 2) * 0.05, y + Float(k / 2) * 0.05, 0.18, 0.24, 0.025, yaw: .pi / 2) }
                    x += 0.17
                } else if kind < 0.14 {
                    x += random(0.03, 0.09)
                } else {
                    let t = min(random(0.03, 0.075), w / 2 - 0.05 - x), bh = random(0.66, 0.87) * (step - 0.04), bd = random(0.19, 0.25)
                    let lean: Float = random() > 0.9 ? 0.11 : 0
                    at(x + t / 2 + lean * bh * 0.4, y, 0.32 - bd / 2, roll: lean) { book(0, 0, 0, t, bh, bd, pick([Paint.hide, 0x5B1F22, 0x27414A, 0x3D4A2C, Paint.black, Paint.tan, 0x7A5730, 0x4A2A3A, 0xB59C74]), plain: random() > 0.14) }
                    x += t + 0.0015 + lean * bh
                }
            }
        }
    }

    func scrollRack(_ w: Float) {
        let h: Float = 1.7, d: Float = 0.34, rows = 6, step = shelfFrame(w, h, d, rows, Paint.oak)
        let cells = Int((w - 0.08) / 0.24), each = (w - 0.08) / Float(cells)
        for row in 0..<rows {
            let y = 0.115 + Float(row) * step
            for i in 0..<cells {
                let x = -w / 2 + 0.04 + each * (Float(i) + 0.5)
                if i > 0 { box(.wood, x - each / 2, y + step / 2 - 0.015, d / 2, 0.016, step - 0.03, d - 0.04, Paint.oak, bevel: 0.003) }
                let count = Int(random(1, 6))
                for k in 0..<count {
                    let r: Float = 0.024
                    scroll(x + (Float(k % 3) - 1) * 0.058 + (k > 2 ? 0.029 : 0), y + (k > 2 ? 0.044 : 0), 0.19 + random(-0.01, 0.025), 0.27, r, yaw: .pi / 2)
                }
            }
        }
        var lift = h + 0.036
        for _ in 0..<3 { lift += flatBook(-w * 0.2, lift, 0.18, 1, yaw: random(1.2, 1.9)) }
        jug(w * 0.25, h + 0.036, 0.18, 1.1, Paint.glaze)
    }

    func bed(_ tint: Int, bunk: Bool) {
        let w: Float = 0.92, l: Float = 1.98, tiers: [Float] = bunk ? [0.36, 1.24] : [0.4]
        let top: Float = bunk ? 1.68 : 0.86
        for s: Float in [-1, 1] {
            for t: Float in [0.05, l - 0.05] {
                box(.wood, s * (w / 2 - 0.04), top / 2, t, 0.08, top, 0.08, Paint.darkOak, bevel: 0.014)
                lathe(.wood, s * (w / 2 - 0.04), top, t, [(0.03, 0), (0.024, 0.012), (0.036, 0.035), (0.026, 0.06), (0, 0.068)], Paint.darkOak, sides: 10)
            }
        }
        for y in tiers {
            for s: Float in [-1, 1] { box(.wood, s * (w / 2 - 0.035), y - 0.06, l / 2, 0.045, 0.14, l - 0.12, Paint.oak) }
            for t: Float in [0.05, l - 0.05] {
                box(.wood, 0, y - 0.05, t, w - 0.14, 0.12, 0.04, Paint.oak)
                box(.wood, 0, y + 0.24, t, w - 0.14, 0.11, 0.03, Paint.oak)
            }
            for i in 0..<9 { box(.wood, 0, y - 0.07, 0.16 + Float(i) * 0.205, w - 0.12, 0.02, 0.09, Paint.pine) }
            box(.cloth, 0, y + 0.02, l / 2, w - 0.12, 0.15, l - 0.16, Paint.linen, bevel: 0.05)
            at(0, y + 0.13, 0.28, yaw: random(-0.1, 0.1)) { ball(.cloth, 0, 0, 0, F3(0.29, 0.07, 0.16), 0xE6DCC4, sides: 18) }
            let phase = random(0, 6), width = w - 0.02
            sheet(.cloth, 34, 30, tint, uv: (F2(0, 0), F2(1.25, 1.5))) { u, v in
                let across = (u - 0.5) * 1.3, limit = width / 2 - 0.045
                let over = max(0, abs(across) - limit), side: Float = across < 0 ? -1 : 1
                let z = 0.56 + v * (l - 0.7) + 0.02 * sin(u * 9 + phase)
                let rise = 0.012 * sin(across * 14 + v * 7 + phase) + 0.01 * sin(v * 23 + across * 9) + 0.035 * exp(-pow((v - 0.03) * 16, 2))
                let bow = 0.022 * (1 - pow(across / 0.65, 2))
                if over > 0 { return F3(side * (limit + 0.068 * min(1, over * 14) + 0.01 * sin(z * 24 + phase) * min(1, over * 5)), y + 0.115 + rise * 0.4 - over * 0.95, z) }
                return F3(across, y + 0.112 + rise + bow, z)
            }
            sheet(.cloth, 20, 5, 0xE0D4B8, uv: (F2(0, 0), F2(1, 0.2))) { u, v in
                F3((u - 0.5) * (w - 0.12), y + 0.158 + 0.01 * sin(u * 13 + phase) + 0.018 * sin(v * .pi), 0.5 + v * 0.2)
            }
        }
        if bunk {
            for s: Float in [-0.17, 0.17] { box(.wood, s, 0.7, l + 0.01, 0.045, 1.36, 0.035, Paint.oak) }
            for i in 0..<4 { rod(.wood, F3(-0.17, 0.28 + Float(i) * 0.27, l + 0.01), F3(0.17, 0.28 + Float(i) * 0.27, l + 0.01), 0.015, Paint.ash) }
        }
    }

    func boots(_ x: Float, _ z: Float) {
        for s: Float in [-1, 1] {
            at(x + s * 0.065, 0, z, yaw: s * random(0.02, 0.3)) {
                lathe(.leather, 0, 0.03, -0.03, [(0.04, 0), (0.044, 0.08), (0.055, 0.24), (0.062, 0.29), (0.055, 0.29), (0.046, 0.2), (0, 0.18)], Paint.hide, sides: 14)
                ball(.leather, 0, 0.045, 0.035, F3(0.044, 0.042, 0.105), Paint.hide, sides: 12)
                box(.leather, 0, 0.01, 0.025, 0.084, 0.02, 0.23, Paint.black, bevel: 0.008)
                lathe(.leather, 0, 0.1, -0.03, [(0.046, 0), (0.051, 0.004), (0.051, 0.018), (0.046, 0.022)], Paint.black, sides: 12)
            }
        }
    }

    func pegs(_ w: Float) {
        box(.wood, 0, 0.3, 0.02, w, 0.12, 0.035, Paint.oak)
        let count = max(3, Int(w / 0.3))
        for i in 0..<count {
            let x = (Float(i) + 0.5) / Float(count) * w - w / 2
            rod(.wood, F3(x, 0.3, 0.03), F3(x, 0.33, 0.13), 0.012, Paint.walnut)
            if i % 3 == 0 {
                let tint = pick([Paint.crimson, Paint.teal, Paint.moss]), phase = random(0, 6)
                sheet(.cloth, 22, 14, tint, uv: (F2(0, 0), F2(0.8, 1.1))) { u, v in
                    let spread = 0.04 + 0.13 * min(1, v * 2.2), a = (u - 0.5) * .pi
                    return F3(x + sin(a) * spread, 0.34 - v * 1.02, 0.045 + cos(a) * (0.05 + 0.05 * v) + 0.013 * sin(u * 26 + phase) * min(1, v * 3))
                }
            } else if i % 3 == 1 {
                tube(.leather, (0...12).map { k in F3(x + sin(Float(k) / 12 * 2 * .pi) * 0.07, 0.17 + cos(Float(k) / 12 * 2 * .pi) * 0.17, 0.09) }, [0.012], Paint.hide, sides: 6)
                box(.brass, x, 0.0, 0.092, 0.05, 0.045, 0.012, Paint.brass)
            } else {
                at(x, -0.72, 0.09) { sword(0.8) }
            }
        }
    }

    func board(_ w: Float) {
        table(w, 0.72, 0.76, Paint.pine)
        let y: Float = 0.763
        candlestick(0, y, 0.2, 0.12)
        for s: Float in [-1, 1] {
            cup(s * 0.3, y, 0.36 + s * 0.12)
            bowl(s * 0.16, y, 0.5, 0.085, .wood, Paint.oak)
        }
        for _ in 0..<5 { at(random(-0.2, 0.2), y + 0.008, random(0.25, 0.42), yaw: random(0, 3)) { box(.matter, 0, 0, 0, 0.016, 0.016, 0.016, 0xE9DFC6, bevel: 0.002) } }
        for k in 0..<7 { lathe(.brass, -0.05 + random(-0.03, 0.03), y + Float(k) * 0.003, 0.38, [(0, 0), (0.012, 0), (0.012, 0.003), (0, 0.003)], Paint.brass, sides: 10) }
    }

    func hearth(_ w: Float) {
        let d: Float = 0.95
        for i in 0..<3 {
            let cuts: [Float] = i % 2 == 0 ? [0, 0.3, 0.62, 1] : [0, 0.16, 0.5, 0.82, 1]
            for k in 1..<cuts.count {
                let a = cuts[k - 1] * w - w / 2, b = cuts[k] * w - w / 2
                box(.stone, (a + b) / 2, 0.07 + Float(i) * 0.14, d - 0.1, b - a - 0.008, 0.132, 0.2, pick([Paint.stone, 0x9E968A, 0xA99A86]), bevel: 0.016)
            }
            for s: Float in [-1, 1] {
                for k in 0..<3 { box(.stone, s * (w / 2 - 0.1), 0.07 + Float(i) * 0.14, 0.13 + Float(k) * 0.25, 0.2, 0.132, 0.242, pick([Paint.stone, 0x9E968A, 0xA99A86]), bevel: 0.016) }
            }
        }
        box(.matter, 0, 0.2, d / 2 - 0.05, w - 0.38, 0.3, d - 0.28, 0x211D1A)
        for _ in 0..<34 {
            let hot = random() > 0.45
            ball(hot ? .flame : .matter, random(-0.27, 0.27), 0.36, random(0.24, 0.6), F3(random(0.02, 0.04), 0.022, random(0.02, 0.04)), hot ? pick([0xC83A10, 0xE0591A, 0x9E2408]) : 0x2B2522, sides: 6)
        }
        for k in 0..<5 {
            let a = Float(k) * 1.2566 + 0.3
            tube(.wood, [F3(cos(a) * 0.29, 0.38, 0.42 + sin(a) * 0.25), F3(cos(a) * 0.04, 0.47, 0.42 + sin(a) * 0.04)], [0.036, 0.03], 0x3A2A20, sides: 9)
            for j in 0..<2 {
                let q = random(0.02, 0.1), b = a + Float(j) * 0.6, h = random(0.1, 0.2)
                at(cos(b) * q, 0.4, 0.42 + sin(b) * q, roll: random(-0.2, 0.2), scale: F3(1, 1, 0.6)) {
                    lathe(.flame, 0, 0, 0, [(0, 0), (0.03, h * 0.18), (0.034, h * 0.34), (0.014, h * 0.7), (0, h)], pick([0xFF8A24, 0xFFB44A, 0xFF6A16]), sides: 8)
                }
            }
        }
        for _ in 0..<8 { glow(0, 0.75, 0.55, 1) }
        for s: Float in [-1, 1] {
            rod(.iron, F3(s * (w / 2 - 0.1), 0.4, 0.42), F3(s * (w / 2 - 0.1), 1.5, 0.42), 0.016, Paint.iron)
            ball(.iron, s * (w / 2 - 0.1), 1.51, 0.42, F3(0.026, 0.026, 0.026), Paint.iron, sides: 8)
        }
        rod(.iron, F3(-w / 2 + 0.08, 1.45, 0.42), F3(w / 2 - 0.08, 1.45, 0.42), 0.015, Paint.iron)
        chain(F3(0, 1.45, 0.42), F3(0, 1.06, 0.42))
        at(0, 0.64, 0.42) {
            lathe(.iron, 0, 0, 0, [(0, 0), (0.12, 0.012), (0.2, 0.08), (0.215, 0.16), (0.185, 0.24), (0.19, 0.265), (0.205, 0.275), (0.19, 0.282), (0.172, 0.24), (0.18, 0.21), (0, 0.21)], 0x35363A, sides: 26)
            lathe(.clay, 0, 0.215, 0, [(0.178, 0), (0.1, 0.004), (0, 0.003)], 0x8A5426, sides: 20)
            for _ in 0..<9 { ball(.matter, random(-0.11, 0.11), 0.219, random(-0.11, 0.11), F3(0.02, 0.009, 0.017), pick([0xC77A33, 0x71803A, 0xD9C08D]), sides: 7) }
            tube(.iron, (0...10).map { k in F3(cos(Float(k) / 10 * .pi) * 0.2, 0.25 + sin(Float(k) / 10 * .pi) * 0.17, 0) }, [0.008], Paint.iron, sides: 6)
            tube(.wood, [F3(0.05, 0.18, 0.04), F3(0.16, 0.44, 0.1)], [0.01], Paint.pine, sides: 6)
        }
        for k in 0..<7 {
            let row = k < 4 ? 0 : 1
            tube(.wood, [F3(-w / 2 - 0.06 - 0.0, 0.05 + Float(row) * 0.085, 0.1 + Float(k % 4) * 0.1 + Float(row) * 0.05), F3(-w / 2 - 0.42, 0.05 + Float(row) * 0.085, 0.1 + Float(k % 4) * 0.1 + Float(row) * 0.05)], [random(0.04, 0.048)], Paint.grey, sides: 9)
        }
    }

    func chain(_ a: F3, _ b: F3) {
        let length = simd_distance(a, b), count = max(1, Int(length / 0.045))
        for i in 0..<count {
            let c = a + (b - a) * ((Float(i) + 0.5) / Float(count))
            at(c.x, c.y, c.z, yaw: i % 2 == 0 ? 0 : .pi / 2) {
                tube(.iron, (0...8).map { k in F3(cos(Float(k) * .pi / 4) * 0.012, sin(Float(k) * .pi / 4) * 0.028, 0) }, [0.004], Paint.iron, sides: 5)
            }
        }
    }

    func kitchenTable(_ l: Float) {
        table(l, 0.8, 0.86, Paint.pine)
        let y: Float = 0.862
        box(.wood, -l * 0.2, y + 0.014, 0.52, 0.42, 0.028, 0.28, Paint.ash, bevel: 0.008)
        for k in 0..<4 {
            at(-l * 0.2 - 0.12 + Float(k) * 0.055, y + 0.046, 0.55, yaw: random(-0.3, 0.3), pitch: .pi / 2) { lathe(.clay, 0, 0, 0, [(0, -0.09), (0.008, -0.05), (0.018, 0.05), (0.014, 0.066), (0, 0.07)], 0xCC6D26, sides: 9) }
            for j in 0..<3 { tube(.matter, [F3(-l * 0.2 - 0.12 + Float(k) * 0.055, y + 0.046, 0.49), F3(-l * 0.2 - 0.12 + Float(k) * 0.055 + Float(j - 1) * 0.02, y + 0.06, 0.4)], [0.003, 0.005], 0x55752F, sides: 4) }
        }
        at(-l * 0.2 + 0.15, y + 0.032, 0.5, yaw: 0.3) {
            at(0, 0, 0, pitch: -.pi / 2) { plate(.iron, [F2(-0.022, -0.02), F2(-0.022, 0.12), F2(0.004, 0.2), F2(0.022, 0.13), F2(0.022, -0.02)], 0.003, 0.0005, Paint.steel) }
            box(.wood, 0, 0.004, 0.07, 0.024, 0.02, 0.11, Paint.walnut, bevel: 0.007)
        }
        loaf(l * 0.12, y, 0.3, 1.3)
        loaf(l * 0.16, y, 0.52, 1.15)
        bowl(l * 0.34, y, 0.45, 0.16, .clay, Paint.clay)
        lathe(.matter, l * 0.34, y + 0.055, 0.45, [(0.12, 0), (0.07, 0.022), (0, 0.032)], 0xEDE3CC, sides: 14)
        tube(.wood, [F3(l * 0.34 - 0.03, y + 0.06, 0.45), F3(l * 0.34 + 0.13, y + 0.19, 0.38)], [0.012, 0.009], Paint.pine)
        jug(-l * 0.4, y, 0.2, 1.05, Paint.glaze)
        for i in 0..<5 { ball(.clay, -l * 0.08 + Float(i % 3) * 0.07, y + 0.03, 0.17 + Float(i / 3) * 0.07, F3(0.034, 0.03, 0.034), 0xC58E4B, sides: 10) }
        cabbage(l * 0.02, y, 0.62)
        cabbage(-l * 0.4, y, 0.6)
    }

    func cabbage(_ x: Float, _ y: Float, _ z: Float) {
        ball(.matter, x, y + 0.07, z, F3(0.068, 0.066, 0.068), 0x9DB168, sides: 12)
        for k in 0..<7 {
            let a = Float(k) * 0.9
            sheet(.matter, 6, 6, k % 2 == 0 ? 0x6F8F43 : 0x86A354, uv: (F2(0, 0), F2(0.3, 0.3))) { u, v in
                let s = (u - 0.5) * 1.5 * sin(max(0.05, v) * 2.6), h = v * 1.75, r = 0.074 + 0.01 * v + 0.005 * sin(u * 16) * v
                return F3(x + cos(a + s) * sin(h) * r, y + 0.07 - cos(h) * 0.07, z + sin(a + s) * sin(h) * r)
            }
        }
    }

    func dresser(_ w: Float) {
        let h: Float = 1.85, d: Float = 0.38, step = shelfFrame(w, h, d, 4, Paint.oak)
        for row in 0..<4 {
            let y = 0.116 + Float(row) * step, count = Int((w - 0.16) / 0.24)
            for i in 0..<count {
                let x = (Float(i) - Float(count - 1) / 2) * 0.24
                switch row {
                case 0: i % 2 == 0 ? jug(x, y, 0.2, 1.3, Paint.clay) : bucketPot(x, y, 0.2)
                case 1:
                    for k in 0..<Int(random(2, 5)) { bowl(x, y + Float(k) * 0.022, 0.2, 0.1, .clay, pick([Paint.clay, Paint.glaze, 0xC9B48A])) }
                case 2: random() > 0.5 ? jug(x, y, 0.2, 1, pick([Paint.glaze, 0xB99B6B])) : cup(x, y, 0.22)
                default: at(x, y + 0.115, 0.07, pitch: -0.18) { at(0, 0, 0, pitch: .pi / 2) { lathe(.brass, 0, 0, 0, [(0, 0), (0.07, 0), (0.105, 0.014), (0.102, 0.018), (0.068, 0.007), (0, 0.006)], Paint.pewter, sides: 20) } }
                }
            }
        }
    }

    func bucketPot(_ x: Float, _ y: Float, _ z: Float) {
        lathe(.brass, x, y, z, [(0, 0), (0.08, 0), (0.095, 0.02), (0.095, 0.13), (0.105, 0.14), (0.09, 0.14), (0.085, 0.03), (0, 0.02)], Paint.copper, sides: 20)
        lathe(.brass, x, y + 0.14, z, [(0.1, 0), (0.06, 0.018), (0.012, 0.024), (0.016, 0.04), (0, 0.046)], Paint.copper, sides: 20)
    }

    func hangingRail(_ w: Float) {
        rod(.iron, F3(-w / 2, 0.55, 0.14), F3(w / 2, 0.55, 0.14), 0.01, Paint.iron)
        for s: Float in [-1, 1] { tube(.iron, [F3(s * (w / 2 - 0.05), 0.62, 0), F3(s * (w / 2 - 0.05), 0.6, 0.08), F3(s * (w / 2 - 0.05), 0.55, 0.14)], [0.009], Paint.iron, sides: 6) }
        let count = Int(w / 0.22)
        for i in 0..<count {
            let x = (Float(i) - Float(count - 1) / 2) * 0.22
            tube(.iron, [F3(x, 0.57, 0.14), F3(x, 0.52, 0.152), F3(x, 0.48, 0.14)], [0.004], Paint.iron, sides: 5)
            switch i % 4 {
            case 0:
                rod(.iron, F3(x, 0.24, 0.14), F3(x, 0.49, 0.14), 0.008, Paint.iron)
                at(x, 0.14, 0.12, pitch: .pi / 2) { lathe(.brass, 0, 0, 0, [(0, 0), (0.09, 0), (0.105, 0.04), (0.1, 0.04), (0.085, 0.006), (0, 0.006)], Paint.copper, sides: 20) }
            case 1:
                for k in 0..<16 {
                    let a = Float(k) * 0.7, r = random(0.02, 0.06)
                    tube(.matter, [F3(x, 0.48, 0.14), F3(x + cos(a) * r * 0.4, 0.35, 0.14 + sin(a) * r * 0.4), F3(x + cos(a) * r, 0.2, 0.14 + sin(a) * r)], [0.002, 0.007, 0.003], pick([0x6B7A45, 0x7F8553, 0x54653A]), sides: 4)
                }
            case 2:
                lathe(.clay, x, 0.1, 0.14, [(0, 0), (0.05, 0.02), (0.07, 0.1), (0.06, 0.2), (0.025, 0.3), (0.012, 0.37), (0, 0.38)], 0x8C4A34, sides: 14)
            default:
                for k in 0..<8 { ball(.clay, x + (k % 2 == 0 ? 0.022 : -0.022), 0.44 - Float(k) * 0.036, 0.14 + (k % 3 == 0 ? 0.018 : -0.012), F3(0.028, 0.026, 0.028), 0xDCCBA8, sides: 8) }
            }
        }
    }

    func altar(_ w: Float) {
        box(.stone, 0, 0.06, 0.5, w + 0.3, 0.12, 0.98, 0xA39B8D, bevel: 0.018)
        box(.stone, 0, 0.53, 0.42, w - 0.16, 0.82, 0.56, Paint.stone, bevel: 0.014)
        box(.stone, 0, 0.17, 0.42, w - 0.06, 0.1, 0.66, Paint.stone, bevel: 0.03)
        box(.stone, 0, 0.98, 0.42, w, 0.09, 0.7, 0xC9C0AF, bevel: 0.022)
        let arches = 4
        for i in 0..<arches {
            let each = (w - 0.3) / Float(arches), x = (Float(i) - Float(arches - 1) / 2) * each
            var path: [F3] = [F3(-each * 0.38, 0.26, 0.708), F3(-each * 0.38, 0.62, 0.708)]
            for k in 1..<8 { path.append(F3(-cos(Float(k) / 8 * .pi) * each * 0.38, 0.62 + sin(Float(k) / 8 * .pi) * each * 0.45, 0.708)) }
            path += [F3(each * 0.38, 0.62, 0.708), F3(each * 0.38, 0.26, 0.708)]
            tube(.stone, path.map { $0 + F3(x, 0, 0) }, [0.016], 0xC9C0AF, sides: 7)
        }
        let y: Float = 1.028
        sheet(.cloth, 30, 22, 0xEFE7D5, uv: (F2(0, 0), F2(w * 0.6, 1.2))) { u, v in
            let t = v * 1.0, over = max(0, t - 0.68)
            return F3((u - 0.5) * (w * 0.62), y + 0.002 - over, min(0.09 + t, 0.775) + 0.009 * sin(u * 34) * min(1, over * 6))
        }
        for i in 0..<34 {
            let x = (Float(i) / 33 - 0.5) * w * 0.62
            rod(.cloth, F3(x, y - 0.315, 0.776), F3(x, y - 0.365, 0.778), 0.004, Paint.ochre, sides: 4)
        }
        box(.cloth, 0, y - 0.29, 0.79, w * 0.6, 0.02, 0.003, Paint.ochre, bevel: 0.001)
        at(0, y, 0.2) {
            lathe(.brass, 0, 0, 0, [(0, 0), (0.1, 0), (0.1, 0.02), (0.07, 0.03), (0.03, 0.06), (0.014, 0.09), (0.014, 0.12)], Paint.brass, sides: 18)
            box(.brass, 0, 0.38, 0, 0.034, 0.56, 0.022, Paint.brass)
            box(.brass, 0, 0.47, 0, 0.32, 0.034, 0.022, Paint.brass)
            for p in [F2(0.17, 0.47), F2(-0.17, 0.47), F2(0, 0.67)] { ball(.brass, p.x, p.y, 0, F3(0.028, 0.028, 0.016), Paint.brass, sides: 10) }
            ball(.clay, 0, 0.47, 0.014, F3(0.022, 0.022, 0.012), 0x9C1022, sides: 12)
        }
        for s: Float in [-1, 1] {
            candlestick(s * w * 0.24, y, 0.2, 0.3)
            candlestick(s * w * 0.37, y, 0.22, 0.22)
        }
        at(-w * 0.17, y + 0.02, 0.5, yaw: 0.12, pitch: 0.12) { openBook(0.34, 0.24) }
        lathe(.brass, w * 0.15, y, 0.5, [(0, 0), (0.05, 0), (0.052, 0.008), (0.016, 0.022), (0.011, 0.06), (0.022, 0.072), (0.011, 0.084), (0.032, 0.105), (0.047, 0.15), (0.05, 0.19), (0.046, 0.19), (0.042, 0.15), (0, 0.12)], Paint.brass, sides: 20)
        lathe(.brass, w * 0.29, y, 0.52, [(0, 0), (0.05, 0), (0.075, 0.012), (0.072, 0.015), (0.048, 0.005), (0, 0.004)], Paint.brass, sides: 20)
    }

    func pew(_ l: Float) {
        box(.wood, 0, 0.44, 0.3, l - 0.06, 0.045, 0.36, Paint.oak, bevel: 0.01)
        for i in 0..<3 { at(0, 0.6 + Float(i) * 0.13, 0.085 - Float(i) * 0.012, pitch: -0.1) { box(.wood, 0, 0, 0, l - 0.06, 0.122, 0.028, Paint.oak) } }
        box(.wood, 0, 0.965, 0.06, l, 0.05, 0.075, Paint.walnut, bevel: 0.016)
        box(.wood, 0, 0.22, 0.14, l - 0.06, 0.36, 0.025, Paint.oak)
        for s: Float in [-1, 1] {
            at(s * (l / 2 - 0.02), 0, 0, yaw: -.pi / 2) {
                plate(.wood, [F2(0.02, 0), F2(0.02, 1.0), F2(0.09, 1.05), F2(0.14, 1.0), F2(0.17, 0.76), F2(0.28, 0.64), F2(0.46, 0.62), F2(0.5, 0.56), F2(0.47, 0.44), F2(0.5, 0)], 0.055, 0, Paint.darkOak)
            }
            rod(.wood, F3(s * (l / 2 - 0.05), 0.48, 0.42), F3(s * (l / 2 - 0.05), 0.5, 0.42), 0.02, Paint.walnut)
        }
        _ = flatBook(l * 0.2, 0.464, 0.32, 0.75, yaw: 0.2)
        box(.cloth, -l * 0.18, 0.48, 0.3, 0.38, 0.035, 0.32, Paint.crimson, bevel: 0.014)
    }

    func font() {
        at(0, 0, 0.42) {
            lathe(.stone, 0, 0, 0, [(0, 0), (0.38, 0), (0.38, 0.09), (0.3, 0.1), (0.3, 0.18), (0.2, 0.22), (0.15, 0.3), (0.15, 0.6), (0.2, 0.67), (0.33, 0.76), (0.35, 0.79), (0.35, 0.98), (0.33, 1.0), (0.27, 1.0), (0.24, 0.9), (0, 0.86)], Paint.stone, sides: 8, flat: true)
            lathe(.clay, 0, 0.955, 0, [(0.255, 0), (0, 0.0005)], 0x33545A, sides: 24)
            for k in 0..<8 {
                at(0, 0.885, 0, yaw: (Float(k) + 0.5) * .pi / 4) {
                    at(0, 0, 0.325) {
                        box(.stone, 0, 0, 0, 0.02, 0.13, 0.014, 0xD2C9B7, bevel: 0.004)
                        box(.stone, 0, 0.02, 0, 0.075, 0.02, 0.014, 0xD2C9B7, bevel: 0.004)
                    }
                }
            }
        }
    }

    func votive(_ w: Float) {
        for i in 0..<3 {
            let y = 0.62 + Float(i) * 0.14, z = 0.44 - Float(i) * 0.13
            box(.iron, 0, y, z, w, 0.014, 0.12, Paint.iron, bevel: 0.003)
            box(.iron, 0, y + 0.012, z + 0.06, w, 0.03, 0.005, Paint.iron, bevel: 0.001)
            for k in 0..<Int(w / 0.1) { candle((Float(k) + 0.5) * 0.1 - w / 2, y + 0.007, z, random(0.04, 0.14), r: 0.021) }
        }
        for s: Float in [-1, 1] {
            tube(.iron, [F3(s * (w / 2 - 0.02), 0, 0.5), F3(s * (w / 2 - 0.02), 0.62, 0.44), F3(s * (w / 2 - 0.02), 0.9, 0.18), F3(s * (w / 2 - 0.02), 1.05, 0.12)], [0.011], Paint.iron)
            rod(.iron, F3(s * (w / 2 - 0.02), 0, 0.08), F3(s * (w / 2 - 0.02), 0.9, 0.18), 0.011, Paint.iron)
        }
        rod(.iron, F3(-w / 2, 0.2, 0.46), F3(w / 2, 0.2, 0.46), 0.009, Paint.iron)
    }

    func lectern() {
        at(0, 0, 0.3) {
            lathe(.wood, 0, 0, 0, [(0, 0), (0.23, 0), (0.24, 0.02), (0.22, 0.06), (0.1, 0.09), (0.055, 0.14), (0.042, 0.4), (0.06, 0.46), (0.07, 0.5), (0.06, 0.54), (0.04, 0.6), (0.036, 0.94), (0.07, 0.99), (0, 1.0)], Paint.walnut, sides: 20)
            at(0, 1.07, 0, pitch: -0.55 + .pi) { at(0, 0, 0, pitch: .pi) {
                box(.wood, 0, 0, 0, 0.56, 0.03, 0.42, Paint.oak)
                box(.wood, 0, 0.026, -0.2, 0.56, 0.05, 0.025, Paint.walnut)
                at(0, 0.017, 0.0, yaw: .pi) { openBook(0.44, 0.31) }
            } }
        }
    }

    func desk(_ w: Float) {
        table(w, 0.72, 0.78, Paint.walnut)
        let y: Float = 0.782
        at(-0.05, y, 0.42) { openBook(0.42, 0.3) }
        var lift = y
        for _ in 0..<4 { lift += flatBook(-w / 2 + 0.2, lift, 0.24, 1, yaw: random(-0.3, 0.3)) }
        lift = y
        for _ in 0..<2 { lift += flatBook(w / 2 - 0.18, lift, 0.26, 1, yaw: random(-0.3, 0.3)) }
        candlestick(w / 2 - 0.18, lift, 0.26, 0.14)
        candlestick(-0.12, y, 0.14, 0.2)
        inkwell(0.24, y, 0.32)
        scroll(0.16, y, 0.12, 0.3, 0.02, yaw: 0.15)
        at(0, 0, 0.72) { stool(0, 0.18) }
    }

    func sphere() {
        at(0, 0, 0.36) {
            for k in 0..<4 {
                let a = Float(k) * .pi / 2 + 0.78
                tube(.wood, [F3(cos(a) * 0.3, 0.72, sin(a) * 0.3), F3(cos(a) * 0.29, 0.4, sin(a) * 0.29), F3(cos(a) * 0.32, 0, sin(a) * 0.32)], [0.02, 0.026, 0.018], Paint.walnut)
            }
            box(.wood, 0, 0.2, 0, 0.42, 0.03, 0.035, Paint.walnut)
            box(.wood, 0, 0.2, 0, 0.035, 0.03, 0.42, Paint.walnut)
            lathe(.wood, 0, 0.72, 0, [(0.285, 0), (0.345, 0), (0.35, 0.01), (0.345, 0.026), (0.285, 0.026), (0.285, 0)], Paint.oak, sides: 36)
            for k in 0..<5 {
                at(0, 0.75, 0, yaw: Float(k) * 0.63, pitch: k == 0 ? .pi / 2 : 0.4) {
                    tube(.brass, (0...32).map { i in F3(cos(Float(i) / 16 * .pi) * 0.265, sin(Float(i) / 16 * .pi) * 0.265, 0) }, [0.0075], Paint.brass, sides: 6)
                }
            }
            rod(.iron, F3(-0.11, 0.5, 0), F3(0.11, 1.0, 0), 0.006, Paint.iron)
            ball(.clay, 0, 0.75, 0, F3(0.075, 0.075, 0.075), 0x2C5A66, sides: 20)
        }
    }

    func ladder(_ h: Float) {
        for s: Float in [-1, 1] { tube(.wood, [F3(s * 0.21, 0, 0.46), F3(s * 0.17, h, 0.05)], [0.024], Paint.oak) }
        for i in 1..<Int(h / 0.28) {
            let t = Float(i) * 0.28 / h, x = 0.21 - 0.04 * t, z = 0.46 - 0.41 * t
            rod(.wood, F3(-x, h * t, z), F3(x, h * t, z), 0.016, Paint.ash)
        }
    }

    func bottles(_ w: Float) {
        let h: Float = 1.45, step = shelfFrame(w, h, 0.34, 6, Paint.grey)
        for row in 0..<6 {
            let y = 0.115 + Float(row) * step, count = Int((w - 0.1) / 0.115)
            for i in 0..<count where random() > 0.14 {
                at((Float(i) - Float(count - 1) / 2) * 0.115, y + 0.044, 0.05, pitch: .pi / 2) {
                    lathe(.clay, 0, 0, 0, [(0, 0.01), (0.036, 0), (0.042, 0.02), (0.042, 0.16), (0.034, 0.195), (0.015, 0.225), (0.013, 0.29), (0.017, 0.295), (0.017, 0.306), (0.012, 0.308)], pick([0x26402B, 0x3B4A2A, 0x4A3222]), sides: 12)
                    rod(.matter, F3(0, 0.3, 0), F3(0, 0.322, 0), 0.0105, random() > 0.5 ? 0x8C2A24 : 0xB88B58, sides: 8)
                }
            }
        }
        for k in 0..<3 { jug((Float(k) - 1) * 0.24, h + 0.036, 0.18, 1.1, pick([Paint.clay, Paint.glaze, 0xB99B6B])) }
    }

    func rope(_ x: Float, _ z: Float) {
        var path: [F3] = []
        for k in 0..<100 {
            let a = Float(k) * 0.39, t = Float(k) / 100
            path.append(F3(x + cos(a) * (0.16 - 0.02 * sin(t * 21)), 0.018 + t * 0.15, z + sin(a) * (0.16 - 0.02 * sin(t * 21))))
        }
        tube(.cloth, path, [0.018], 0xAE8F5C, sides: 7)
    }

    func tapestry(_ w: Float, _ h: Float, _ which: Int) {
        rod(.wood, F3(-w / 2 - 0.05, h, 0.05), F3(w / 2 + 0.05, h, 0.05), 0.016, Paint.walnut)
        for s: Float in [-1, 1] { ball(.brass, s * (w / 2 + 0.05), h, 0.05, F3(0.028, 0.028, 0.028), Paint.brass, sides: 10) }
        let low: F2 = which == 0 ? F2(0.502, 0.002) : F2(0.502, 0.502)
        sheet(.print, 36, 16, 0xE8E0D4, uv: (low, low + F2(0.496, 0.496))) { u, v in
            F3((u - 0.5) * w, h - v * h, 0.07 + 0.014 * sin(u * 23) * (0.3 + v) + 0.006 * sin(v * 9 + u * 5))
        }
        for i in 0...Int(w / 0.03) {
            let x = min(w / 2, Float(i) * 0.03 - w / 2)
            rod(.cloth, F3(x, 0.004, 0.07), F3(x + random(-0.006, 0.006), -0.055, 0.072), 0.005, Paint.ochre, sides: 4)
        }
    }

    func rug(_ sx: Float, _ sz: Float) {
        let size = half - F2(clear + 0.25, clear + 0.25), c = F2(sx * (clear + 0.1 + size.x / 2), sz * (clear + 0.1 + size.y / 2))
        if min(size.x, size.y) < 1 { return }
        sheet(.print, 30, 30, 0xCFC4B4, uv: (F2(0.502, 0.998), F2(0.998, 0.502))) { u, v in
            F3(c.x + (u - 0.5) * size.x, 0.011 + 0.003 * sin(u * 25 + v * 7) * sin(v * 19), c.y + (v - 0.5) * size.y)
        }
        for i in 0..<Int(size.x / 0.035) {
            for s: Float in [-1, 1] {
                let x = c.x - size.x / 2 + Float(i) * 0.035 + 0.017, z = c.y + s * size.y / 2
                rod(.cloth, F3(x, 0.008, z), F3(x + random(-0.012, 0.012), 0.005, z + s * 0.055), 0.0035, Paint.linen, sides: 4)
            }
        }
    }

    func straw(_ sx: Float, _ sz: Float, _ count: Int) {
        for _ in 0..<count {
            let x = sx * random(clear, half.x - 0.1), z = sz * random(clear, half.y - 0.1), a = random(0, 6.28), l = random(0.04, 0.11)
            rod(.matter, F3(x - cos(a) * l, 0.004, z - sin(a) * l), F3(x + cos(a) * l, random(0.004, 0.014), z + sin(a) * l), 0.0018, pick([Paint.straw, 0xB4924A, 0xD8BC72]), sides: 3)
        }
    }
}

private extension Workshop {
    func chair(_ tint: Int = Paint.oak, cushion: Int = Paint.crimson) {
        for s: Float in [-1, 1] {
            box(.wood, s * 0.24, 0.24, 0.55, 0.055, 0.48, 0.055, tint)
            at(s * 0.24, 0.58, 0.08, pitch: -0.07) { box(.wood, 0, 0, 0, 0.055, 1.16, 0.055, tint) }
            box(.wood, s * 0.24, 0.7, 0.33, 0.06, 0.035, 0.52, Paint.darkOak)
            box(.wood, s * 0.24, 0.58, 0.55, 0.045, 0.22, 0.045, tint)
            box(.wood, s * 0.24, 0.17, 0.32, 0.03, 0.05, 0.42, Paint.darkOak)
        }
        box(.wood, 0, 0.44, 0.33, 0.52, 0.04, 0.5, tint)
        box(.cloth, 0, 0.485, 0.34, 0.44, 0.06, 0.42, cushion, bevel: 0.025)
        for (y, h) in [(Float(0.68), Float(0.08)), (0.88, 0.16), (1.08, 0.13)] { at(0, y, 0.085 - (y - 0.58) * 0.07, pitch: -0.07) { box(.wood, 0, 0, 0, 0.44, h, 0.028, Paint.darkOak) } }
    }

    func roundTable(_ r: Float, _ h: Float = 0.74) {
        lathe(.wood, 0, h - 0.05, r, [(0, 0), (r - 0.03, 0), (r, 0.012), (r, 0.038), (r - 0.012, 0.05), (0, 0.05)], Paint.oak, sides: 32)
        lathe(.wood, 0, 0.06, r, [(0, 0), (0.09, 0), (0.1, 0.06), (0.06, 0.13), (0.05, 0.3), (0.085, 0.42), (0.05, 0.52), (0.09, h - 0.11), (0, h - 0.11)], Paint.darkOak, sides: 16)
        for k in 0..<4 { at(0, 0, r, yaw: Float(k) * .pi / 2 + 0.78) { tube(.wood, [F3(0, 0.2, 0.04), F3(0, 0.13, 0.2), F3(0, 0.03, r * 0.72)], [0.04, 0.035, 0.032], Paint.darkOak) } }
    }

    func gathering(_ r: Float, _ kind: Int) {
        at(0, 0, 0.42) {
            roundTable(r)
            candlestick(0, 0.742, r, 0.14)
            for k in 0..<3 {
                let a = Float(k) * 2.094 + 0.4, x = cos(a) * r * 0.6, z = r + sin(a) * r * 0.6
                switch kind {
                case 0: cup(x, 0.742, z); if k == 0 { jug(x * 0.3 - 0.14, 0.742, z, 0.9) } else { loaf(x * 0.5, 0.742, r + (z - r) * 0.4, 0.6) }
                case 1: _ = flatBook(x, 0.742, z, 0.9, yaw: a)
                default: scroll(x, 0.768, z, 0.26, 0.024, yaw: a)
                }
            }
        }
        for k in 0..<3 {
            let a = Float(k) * 2.094 - 0.5
            stool(cos(a) * (r + 0.2), 0.42 + r + sin(a) * (r + 0.2))
        }
    }

    func firewood(_ w: Float) {
        for row in 0..<4 {
            for i in 0..<(Int(w / 0.12) - row) {
                let x = -w / 2 + 0.07 + (Float(i) + Float(row) * 0.5) * 0.12, y = 0.055 + Float(row) * 0.1, long = random(0.36, 0.44)
                tube(.wood, [F3(x, y, 0.24 - long / 2), F3(x + random(-0.01, 0.01), y, 0.24 + long / 2)], [random(0.05, 0.06)], Paint.grey, sides: 8)
                for s: Float in [-1, 1] { at(x, y, 0.24 + s * long / 2, pitch: s * .pi / 2) { lathe(.wood, 0, 0, 0, [(0.05, 0), (0.03, 0.002), (0, 0.003)], Paint.pine, sides: 8) } }
            }
        }
    }

    func basket(_ s: Float, _ kind: Int) {
        for k in 0..<7 {
            let y = Float(k) * 0.045 * s, r = (0.17 + Float(k) * 0.011) * s
            tube(.matter, (0...18).map { let a = Float($0) / 9 * .pi; return F3(cos(a) * r, y + 0.024 + sin(a * 9 + Float(k) * .pi) * 0.007, 0.25 + sin(a) * r) }, [0.022 * s], k % 2 == 0 ? Paint.tan : Paint.ochre, sides: 5)
        }
        tube(.matter, (0...12).map { let a = Float($0) / 12 * .pi; return F3(cos(a) * 0.24 * s, 0.3 * s + sin(a) * 0.2 * s, 0.25) }, [0.013], Paint.tan, sides: 6)
        for k in 0..<9 {
            let a = Float(k) * 2.4, q = 0.05 * Float(k).squareRoot() * s
            if kind == 0 { apple(cos(a) * q, 0.24 * s, 0.25 + sin(a) * q) }
            else if kind == 1 { ball(.cloth, cos(a) * q, 0.27 * s, 0.25 + sin(a) * q, F3(0.085, 0.05, 0.08), pick([Paint.linen, Paint.wool, Paint.teal]), sides: 8) }
            else { loaf(cos(a) * q, 0.24 * s, 0.25 + sin(a) * q, 0.45) }
        }
    }

    func settle(_ w: Float) {
        for s: Float in [-1, 1] {
            box(.wood, s * (w / 2 - 0.03), 0.62, 0.08, 0.06, 1.24, 0.07, Paint.darkOak)
            box(.wood, s * (w / 2 - 0.03), 0.33, 0.45, 0.06, 0.66, 0.07, Paint.darkOak)
            box(.wood, s * (w / 2 - 0.03), 0.67, 0.27, 0.075, 0.04, 0.48, Paint.oak)
        }
        planks(0, 0.44, 0.28, w - 0.06, 0.42, 0.04, 3, Paint.oak)
        for k in 0..<Int(w / 0.22) { box(.wood, -w / 2 + 0.14 + Float(k) * 0.22, 0.84, 0.07, 0.19, 0.72, 0.025, Paint.oak) }
        box(.wood, 0, 1.24, 0.08, w + 0.06, 0.07, 0.1, Paint.darkOak)
        box(.wood, 0, 0.36, 0.45, w - 0.1, 0.1, 0.03, Paint.darkOak)
        for s: Float in [-1, 1] { box(.cloth, s * w * 0.23, 0.49, 0.28, w * 0.4, 0.06, 0.37, s > 0 ? Paint.teal : Paint.crimson, bevel: 0.025) }
    }

    func standard(_ tint: Int) {
        lathe(.wood, 0, 0, 0.25, [(0, 0), (0.2, 0), (0.21, 0.03), (0.08, 0.07), (0.035, 0.12), (0, 0.12)], Paint.darkOak, sides: 16)
        rod(.wood, F3(0, 0.1, 0.25), F3(0, 2.35, 0.25), 0.018, Paint.walnut)
        lathe(.brass, 0, 2.34, 0.25, [(0, 0), (0.03, 0.01), (0.022, 0.05), (0.04, 0.09), (0, 0.2)], Paint.brass, sides: 10)
        rod(.wood, F3(-0.34, 2.2, 0.27), F3(0.34, 2.2, 0.27), 0.013, Paint.walnut)
        sheet(.cloth, 18, 14, tint) { u, v in F3((u - 0.5) * 0.62, 2.2 - v * (1.15 + 0.14 * abs(u - 0.5) * 2), 0.285 + 0.025 * sin(u * 15) * v) }
        sheet(.cloth, 10, 2, Paint.ochre) { u, v in F3((u - 0.5) * 0.62, 1.92 - v * 0.09, 0.3 + 0.025 * sin(u * 15) * 0.25) }
    }

    func kneeler(_ w: Float) {
        for s: Float in [-1, 1] { box(.wood, s * (w / 2 - 0.03), 0.34, 0.12, 0.05, 0.68, 0.24, Paint.darkOak) }
        at(0, 0.7, 0.12, pitch: 0.25) { box(.wood, 0, 0, 0, w + 0.04, 0.035, 0.3, Paint.oak) }
        box(.wood, 0, 0.42, 0.04, w - 0.08, 0.4, 0.025, Paint.oak)
        box(.cloth, 0, 0.13, 0.42, w - 0.05, 0.1, 0.26, Paint.crimson, bevel: 0.03)
    }

    func grandStair() {
        place(-1, -1, .x, 0.78, 0.66) { armour(Paint.teal) }
        place(-1, 1, .x, 0.78, 0.66) { armour(Paint.crimson) }
        place(-1, 1, .z, 1.5, 0.55) { settle(1.45) }
        place(-1, -1, .z, 1.0, 0.55) { chest(0.95, 0.5, 0.58, Paint.darkOak) }
        for z: Float in [-1, 1] {
            place(-1, z, .z, 0.7, 0.5) { standard(z < 0 ? 0x25616B : 0x8E2B29) }
            place(-1, z, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
        }
        place(-1, 1, .x, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.29, 0.82) } }
        place(-1, -1, .x, 0.6, 0.5) { basket(1, 1) }
    }

    func landing() {
        for z: Float in [-1, 1] {
            rug(-1, z)
            place(-1, z, .z, 1.5, 0.55) { settle(1.45) }
            place(-1, z, .z, 0.7, 0.5) { standard(z > 0 ? 0x25616B : 0xB98A3E) }
            place(-1, z, .x, 1.0, 0.55) { chest(0.95, 0.5, 0.58, z > 0 ? Paint.oak : Paint.darkOak) }
            place(-1, z, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
            place(-1, z, .x, 1.4, 0.12, y: 1.25, high: true) { tapestry(1.25, 1.5, z > 0 ? 1 : 0) }
        }
        place(-1, 1, .island, 1.35, 1.75) { gathering(0.42, 2) }
    }

    func guardRoom() {
        place(-1, -1, .x, 0.8, 0.46) { chest(0.74, 0.42, 0.46, Paint.pine) }
        place(1, -1, .x, 0.52, 0.52) { at(0, 0, 0.26) { arrows() } }
        place(1, 1, .x, 0.52, 0.52) { at(0, 0, 0.26) { arrows() } }
        place(-1, 1, .z, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.28, 0.78) } }
        place(1, -1, .z, 0.4, 0.4) { stool(0, 0.2) }
        place(1, 1, .z, 0.6, 0.5) { firewood(0.55) }
    }
}

private let furnishCorners: [(Float, Float)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]

private extension Workshop {
    func greatHall() {
        let l = min(3.4, half.x - clear - 0.15)
        for z in [Float(4.5), -5] {
            for s: Float in [-1, 1] { floor.append((F2(s > 0 ? clear : -half.x, z - 1.15), F2(s > 0 ? half.x : -clear, z + 1.15))) }
        }
        for s: Float in [-1, 1] { place(s, 1, .x, 0.7, 0.5) { firewood(0.7) } }
        place(-1, -1, .z, 1.3, 1.05) { throne() }
        place(1, -1, .z, 1.0, 0.55) { chest(0.95, 0.5, 0.6) }
        for (x, z) in furnishCorners {
            rug(x, z)
            if half.y > 6 {
                place(x, z, .island, l, 1.7, gap: 0.03, bias: F2(0.4, 0.12)) { feast(l) }
                place(x, z, .island, l, 1.7, gap: 0.03, bias: F2(0.4, 0.72)) { feast(l) }
            } else if z > 0 || half.y > 5 {
                place(x, z, .island, l, 1.7, gap: 0.03) { feast(l) }
            }
            place(x, z, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
            place(x, z, .z, 1.35, 0.12, y: 1.15, high: true) { tapestry(1.2, 1.7, x * z > 0 ? 1 : 0) }
            place(x, z, .x, 0.8, 0.14, y: 1.9, high: true) { shield(1, x > 0 ? 0x8E2B29 : 0x25616B, x > 0 ? 0xE0C27A : 0xD8D3C4) }
        }
        for (x, z) in furnishCorners {
            place(x, z, .z, 1.5, 0.55) { settle(1.45) }
            place(x, z, .z, 0.7, 0.5) { standard(x * z > 0 ? 0x8E2B29 : 0x25616B) }
            place(x, z, .z, 0.55, 0.5) { basket(1, 2) }
        }
        place(1, -1, .x, 0.95, 0.6) { table(0.95, 0.6, 0.8); jug(-0.2, 0.803, 0.3, 1.2); fruit(0.2, 0.803, 0.3) }
    }

    func armory() {
        let w = min(1.75, half.x - clear - 0.1)
        for (i, (x, z)) in furnishCorners.enumerated() {
            place(x, z, .z, w, 0.55) { i % 2 == 0 ? weaponRack(w) : poleRack(w) }
            place(x, z, .x, 0.78, 0.66) { armour([Paint.crimson, Paint.teal, Paint.ochre, Paint.crimson][i]) }
            place(x, z, .x, 0.8, 0.16, y: 2.3, high: true) { shield(1, [0x8E2B29, 0x25616B, 0xB98A3E, 0x3A4A2E][i], [0xE0C27A, 0xD8D3C4, 0x5B1F22, 0xE0C27A][i]) }
            place(x, z, .z, 0.75, 0.16, y: 2.42, high: true) { shield(0.85, [0x25616B, 0x8E2B29, 0x3A4A2E, 0xB98A3E][i], 0xE0C27A) }
            place(x, z, .z, 0.75, 0.16, y: 2.42, high: true) { shield(0.85, [0xB98A3E, 0x3A4A2E, 0x8E2B29, 0x25616B][i], 0xD8D3C4) }
        }
        if half.y > 6 {
            for (i, (x, z)) in furnishCorners.enumerated() {
                place(x, z, .x, 0.78, 0.66) { armour([Paint.teal, Paint.crimson, Paint.crimson, Paint.ochre][i]) }
                place(x, z, .x, w, 0.55) { weaponRack(w) }
                place(x, z, .x, 0.95, 0.55) { chest(0.9, 0.5, 0.56, i % 2 == 0 ? Paint.oak : Paint.darkOak) }
                place(x, z, .turned, 1.9, 0.8, bias: F2(0.25, 0.5)) { workbench(1.9) }
            }
        }
        for (x, z) in furnishCorners {
            place(x, z, .island, 0.8, 0.8, bias: F2(0.2, 0.05)) { crate(0, 0, 0.4, 0.6, yaw: x * 0.2); helm(0, 0.6, 0.4) }
            place(x, z, .island, 1.5, 0.5, bias: F2(0.7, 0.15)) { bench(1.5, 0.25) }
        }
        place(-1, 1, .island, 0.8, 0.8) { grindstone() }
        place(1, 1, .island, 0.7, 0.62) { anvil() }
        place(1, -1, .x, 0.52, 0.52) { at(0, 0, 0.26) { arrows() } }
        place(-1, -1, .x, 0.52, 0.52) { at(0, 0, 0.26) { arrows() } }
        place(1, -1, .x, 1.0, 0.55) { chest(0.95, 0.5, 0.58, Paint.darkOak) }
        place(-1, -1, .x, 1.0, 0.55) { chest(0.95, 0.5, 0.58) }
        place(-1, 1, .x, 0.5, 0.5) { bucket(0, 0.25, 0.14) }
        place(1, 1, .x, 0.6, 0.6) { crate(0, 0, 0.3, 0.5, yaw: 0.1) }
    }

    func mapRoom() {
        let w = min(1.6, half.x - clear - 0.1), l = min(2.3, half.x - clear - 0.15)
        for (x, z) in furnishCorners { rug(x, z) }
        place(-1, -1, .z, w, 0.4) { scrollRack(w) }
        place(1, 1, .z, w, 0.4) { bookcase(w, 1.9) }
        place(1, -1, .island, l, 1.15) { mapTable(l, 1.15) }
        place(-1, 1, .island, l, 1.0) { mapTable(l, 1.0) }
        place(1, 1, .island, 0.8, 0.75) { sphere() }
        place(-1, -1, .island, min(1.5, l), 1.1) { desk(min(1.5, l)) }
        for (x, z) in furnishCorners {
            place(x, z, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
            place(x, z, .x, 1.4, 0.12, y: 1.15, high: true) { tapestry(1.25, 1.5, x > 0 ? 1 : 0) }
        }
        for z: Float in [-1, 1] {
            place(1, z, .island, 0.62, 0.66, bias: F2(0.8, 0)) { chair(cushion: Paint.teal) }
            place(1, z, .x, 0.6, 0.5) { z > 0 ? firewood(0.6) : basket(0.9, 1) }
            place(-1, z, .z, 0.7, 0.5) { standard(z > 0 ? 0x25616B : 0xB98A3E) }
        }
        place(-1, 1, .island, 1.35, 1.75, bias: F2(0.8, 0.9)) { gathering(0.42, 2) }
        place(1, 1, .island, 1.35, 1.75, bias: F2(0.2, 0.2)) { gathering(0.42, 2) }
        place(-1, 1, .x, 1.0, 0.55) { chest(0.9, 0.5, 0.56) }
        place(1, 1, .x, 0.4, 0.4) { stool(0, 0.2) }
        place(1, -1, .x, 0.4, 0.4) { stool(0, 0.2) }
    }

    func barracks() {
        let tints = [0x6B2A2C, 0x35525A, 0x59623F, Paint.wool]
        for (i, (x, z)) in furnishCorners.enumerated() {
            place(x, z, .z, 0.95, 2.05) { bed(tints[i], bunk: true) }
            place(x, z, .z, 0.95, 2.05, gap: 0.3) { bed(tints[(i + 1) % 4], bunk: i % 2 == 0) }
            place(x, z, .x, 0.8, 0.46) { chest(0.74, 0.42, 0.46, i % 2 == 0 ? Paint.pine : Paint.oak) }
            place(x, z, .z, 0.32, 0.4) { boots(0, 0.2) }
            if half.y > 6 {
                for k in 0..<2 {
                    place(x, z, .x, 0.95, 2.05) { bed(tints[(i + k + 2) % 4], bunk: k == 1) }
                    place(x, z, .x, 0.8, 0.46) { chest(0.74, 0.42, 0.46, k == 0 ? Paint.oak : Paint.pine) }
                }
            }
            place(x, z, .x, 1.2, 0.2, y: 1.45, high: true) { pegs(1.15) }
            straw(x, z, 45)
        }
        floor.append((F2(1.55, 1.35), F2(2.55, 2.35)))
        place(1, 1, .island, 1.35, 1.75, bias: F2(0.2, 0.25)) { gathering(0.45, 0) }
        place(-1, -1, .island, 1.35, 1.75, bias: F2(0.2, 0.1)) { gathering(0.45, 0) }
        place(-1, 1, .island, 1.35, 1.75, bias: F2(0.3, 0.1)) { gathering(0.42, 0) }
        for (x, z) in furnishCorners { place(x, z, .island, 0.5, 0.5, bias: F2(0.4, 0.4)) { basket(1, 1) } }
        place(1, -1, .z, 0.8, 0.5) { firewood(0.75) }
        place(1, 1, .island, 1.15, 0.78) { board(1.15) }
        place(1, 1, .island, 0.4, 0.4) { stool(0, 0.2) }
        place(-1, 1, .island, 0.4, 0.4) { stool(0, 0.2) }
        place(-1, 1, .x, 0.4, 0.4) { bucket(0, 0.2, 0.13) }
        place(1, -1, .x, 0.4, 0.4) { boots(0, 0.2) }
    }

    func kitchen() {
        let w = min(1.6, half.x - clear - 0.1), l = min(2.2, half.x - clear - 0.15)
        place(-1, -1, .z, 1.9, 1.0) { at(0.22, 0, 0) { hearth(1.05) } }
        place(1, -1, .z, w, 0.44) { dresser(w) }
        place(1, -1, .island, l, 0.85) { kitchenTable(l) }
        place(-1, 1, .island, l, 0.85) { kitchenTable(l) }
        place(1, 1, .z, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.29, 0.82) } }
        place(1, 1, .z, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.29, 0.82, Paint.darkOak) } }
        for k in 0..<3 { place(1, 1, .x, 0.52, 0.52) { sack(0, 0, 0.26, 0.92, k == 1 ? Paint.wool : Paint.linen, open: k != 1) } }
        place(1, 1, .island, 0.55, 0.55) { crate(0, 0, 0.27, 0.42, yaw: 0.2); cabbage(-0.07, 0.42, 0.22); cabbage(0.09, 0.42, 0.33) }
        place(-1, 1, .z, w, 0.44) { dresser(w) }
        place(-1, 1, .x, 0.4, 0.4) { bucket(0, 0.2, 0.14) }
        place(-1, -1, .x, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.29, 0.82, open: true) } }
        place(-1, -1, .x, 0.5, 0.5) { sack(0, 0, 0.25, 0.85) }
        place(-1, -1, .x, 0.5, 0.5) { sack(0, 0, 0.25, 0.8, Paint.wool, open: true) }
        place(-1, -1, .island, min(1.5, l), 0.85, bias: F2(0.4, 0.15)) { kitchenTable(min(1.5, l)) }
        place(-1, -1, .x, 1.5, 0.26, y: 1.45, high: true) { hangingRail(1.45) }
        place(1, 1, .z, 1.0, 0.5) { firewood(0.95) }
        place(-1, 1, .z, 0.6, 0.5) { firewood(0.6) }
        place(1, 1, .island, l, 0.85, bias: F2(0.5, 0.2)) { kitchenTable(l) }
        for (k, (x, z)) in furnishCorners.enumerated() {
            place(x, z, .island, 0.5, 0.5, bias: F2(0.15, 0.3)) { basket(1.1, k % 2 == 0 ? 0 : 2) }
            place(x, z, .island, 0.4, 0.4, bias: F2(0.2, 0.05)) { stool(0, 0.2) }
            place(x, z, .x, 0.62, 0.62) { at(0, 0, 0.31) { barrel(0.28, 0.78, k % 2 == 0 ? Paint.oak : Paint.darkOak) } }
        }
        place(1, -1, .x, 0.4, 0.4) { stool(0, 0.2) }
        for (x, z) in [(1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { place(x, z, .x, 1.5, 0.26, y: 1.45, high: true) { hangingRail(1.45) } }
    }

    func chapel() {
        let w = min(2.1, half.x - clear - 0.4), l = min(2.3, half.x - clear - 0.15)
        place(-1, -1, .z, w + 0.32, 1.02) { altar(w) }
        place(1, -1, .z, 0.85, 0.85) { font() }
        place(1, -1, .z, 0.9, 0.55) { votive(0.85) }
        place(1, -1, .island, 0.62, 0.62) { lectern() }
        for (x, z) in furnishCorners where z > 0 {
            for _ in 0..<3 {
                let depth = half.y - 0.07 - clear
                if depth > 0.6 { pewRow(x, z, l) }
            }
        }
        place(-1, -1, .island, 0.62, 0.62) { lectern() }
        for x: Float in [-1, 1] {
            floor.append((F2(x > 0 ? 1.9 : -2.75, -2.1), F2(x > 0 ? 2.75 : -1.9, -1.25)))
            place(x, -1, .island, 0.9, 0.6, bias: F2(0.75, 0.3)) { kneeler(0.85) }
            place(x, -1, .island, 0.9, 0.6, bias: F2(0.95, 0.1)) { kneeler(0.85) }
            place(x, -1, .x, 0.7, 0.5) { standard(x > 0 ? 0xD8CDB0 : 0x25616B) }
            place(x, -1, .x, 1.0, 0.55) { chest(0.95, 0.5, 0.58, Paint.darkOak) }
            place(x, 1, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
        }
        for (x, z) in furnishCorners {
            if z < 0 { rug(x, z) }
            place(x, z, .x, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } }
            place(x, z, .x, 1.4, 0.12, y: 1.25, high: true) { tapestry(1.2, 1.6, 1) }
        }
    }

    func pewRow(_ x: Float, _ z: Float, _ l: Float) {
        place(x, z, .z, l, 0.52) { pew(l) }
        let rows = Int((half.y - 0.07 - clear) / 0.98)
        if floor.filter({ $0.0.y > 0 && ($0.0.x > 0) == (x > 0) }).count < rows {
            let taken = floor.filter { $0.0.y > 0 && ($0.0.x > 0) == (x > 0) }.map { $0.0.y }.min() ?? half.y
            let front = taken - 0.42 - 0.52
            if front >= clear {
                let c = x * (half.x - 0.07 - l / 2)
                floor.append((F2(c - l / 2, front), F2(c + l / 2, front + 0.52)))
                at(c, 0, front + 0.52, yaw: .pi) { pew(l) }
            }
        }
    }

    func cellar() {
        let w = min(2.3, half.x - clear - 0.1), b = min(1.4, half.x - clear - 0.1)
        place(-1, -1, .z, w, 1.2) { caskRack(w) }
        place(1, 1, .z, w, 1.2) { caskRack(w) }
        place(1, -1, .z, b, 0.4) { bottles(b) }
        place(-1, 1, .z, b, 0.4) { bottles(b) }
        for (x, z) in furnishCorners {
            place(x, z, .x, 0.64, 0.64) { at(0, 0, 0.32) { barrel(0.3, 0.86, x > 0 ? Paint.oak : Paint.darkOak) } }
            place(x, z, .x, 0.64, 0.64) { at(0, 0, 0.32) { barrel(0.3, 0.86) } }
            place(x, z, .x, 0.6, 0.6) { crate(0, 0, 0.3, 0.5, yaw: -0.1) }
            place(x, z, .x, 0.52, 0.52) { sack(0, 0, 0.26, 0.95, z > 0 ? Paint.wool : Paint.linen, open: x > 0) }
            straw(x, z, 60)
            for k in 0..<2 { place(x, z, .x, 0.64, 0.64) { at(0, 0, 0.32) { barrel(0.3, 0.86, k == 0 ? Paint.grey : Paint.oak) } } }
            place(x, z, .island, 0.5, 0.5, bias: F2(0.8, 0.1)) { basket(1.05, 0) }
        }
        for (x, z) in [(-1, -1), (1, 1)] as [(Float, Float)] {
            place(x, z, .island, 1.15, 0.78, bias: F2(0.35, 0.1)) { board(1.15) }
            place(x, z, .island, 0.4, 0.4, bias: F2(0.3, 0)) { stool(0, 0.2) }
        }
        for (x, z) in [(1, -1), (-1, 1)] as [(Float, Float)] {
            place(x, z, .island, 0.78, 0.78) { crate(0, 0, 0.38, 0.6, yaw: 0.08); crate(0.03, 0.605, 0.36, 0.42, yaw: 0.35) }
            place(x, z, .island, 0.44, 0.44) { rope(0, 0.22) }
            place(x, z, .island, 0.68, 0.68) { at(0, 0, 0.34) { barrel(0.31, 0.88) }; candlestick(0, 0.862, 0.34, 0.1); cup(0.13, 0.862, 0.38) }
        }
    }

    func library() {
        let w = min(1.75, half.x - clear - 0.1), v = min(1.6, half.y - clear - 0.55)
        for (x, z) in furnishCorners {
            rug(x, z)
            place(x, z, .z, w, 0.42) { bookcase(w, 2.4) }
            if v > 0.7 { place(x, z, .x, v, 0.42) { bookcase(v, 2.4) } }
        }
        place(-1, -1, .island, 1.5, 1.15) { desk(1.5) }
        place(1, 1, .island, 1.5, 1.15) { desk(1.5) }
        place(1, -1, .island, 0.76, 0.76) { sphere() }
        place(-1, 1, .island, 0.62, 0.62) { lectern() }
        place(1, -1, .z, 0.5, 0.52) { ladder(2.2) }
        for z: Float in [-1, 1] {
            place(-1, z, .island, 0.62, 0.66, bias: F2(0.8, 0)) { chair(cushion: z > 0 ? Paint.teal : Paint.crimson) }
            place(-1, z, .x, 0.6, 0.5) { z > 0 ? firewood(0.6) : basket(0.9, 1) }
        }
        place(1, -1, .island, 1.35, 1.75, bias: F2(0.15, 0.2)) { gathering(0.45, 1) }
        place(-1, 1, .island, 1.35, 1.75, bias: F2(0.5, 0.5)) { gathering(0.42, 1) }
        place(1, 1, .island, 0.62, 0.66, bias: F2(0.1, 0)) { chair(Paint.walnut, cushion: Paint.moss) }
        for (x, z) in furnishCorners { place(x, z, .island, 0.5, 0.5) { at(0, 0, 0.25) { candelabrum() } } }
        place(-1, 1, .island, 0.45, 0.45) {
            var lift: Float = 0.0
            for _ in 0..<7 { lift += flatBook(0, lift, 0.22, 1.1, yaw: random(-0.5, 0.5)) }
        }
    }
}

func furnishKeepRoom(_ name: String, width: Double, depth: Double, keep: [CGRect] = []) -> SCNNode {
    let seed = name.unicodeScalars.reduce(UInt64(1469)) { $0 &* 31 &+ UInt64($1.value) }
    let shop = Workshop(width, depth, seed)
    for r in keep { shop.floor.append((F2(Float(r.minX), Float(r.minY)), F2(Float(r.maxX), Float(r.maxY)))) }
    switch name {
    case "Great Hall": shop.greatHall()
    case "Armory": shop.armory()
    case "Map Room": shop.mapRoom()
    case "Barracks": shop.barracks()
    case "Kitchen": shop.kitchen()
    case "Chapel": shop.chapel()
    case "Cellar": shop.cellar()
    case "Library": shop.library()
    case "Grand Stair": shop.grandStair()
    case "Stair Landing": shop.landing()
    case "Guard Room": shop.guardRoom()
    default: break
    }
    return shop.node("Furnishings-" + name)
}
