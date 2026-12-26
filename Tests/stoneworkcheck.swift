import AppKit
import Metal
import SceneKit
import simd

private typealias V = SIMD3<Float>
private typealias P = SIMD2<Float>
setvbuf(stdout, nil, _IONBF, 0)
let arguments = CommandLine.arguments
let folder = arguments[1], timing = arguments.contains("time"), old = arguments.contains("old"), dusk = arguments.contains("dusk")
let wide = timing ? 3024 : 1512, high = timing ? 1964 : 982
let device = MTLCreateSystemDefaultDevice()!
let world = SCNScene()
let root = SCNNode()
world.rootNode.addChildNode(root)
let began = CACurrentMediaTime()

let rampart = StoneMesh(), dressed = StoneMesh(), paving = StoneMesh(), slate = StoneMesh(), timber = StoneMesh(), window = StoneMesh()
let half: Float = 15, tall: Float = 6.4, thick: Float = 4, gateX: Float = -6, gateHalf: Float = 3.5, spring: Float = 2.6, crown: Float = 4.7
let towerX: Float = 7, towerR: Float = 3.2, towerTall: Float = 10.5

private func arch(_ x: Float) -> Float {
    let d = min(1, abs(x - gateX) / gateHalf)
    return spring + (crown - spring) * (1 - d * d).squareRoot()
}

private func face(_ x0: Float, _ x1: Float, _ z: Float, _ out: Float, corners: P) {
    let xs = StoneMesh.steps(x0, x1, 0.6)
    let over = x0 >= gateX - gateHalf - 0.01 && x1 <= gateX + gateHalf + 0.01
    rampart.sheet(out > 0 ? xs : xs.reversed(), StoneMesh.steps(0, 1, 0.1)) { x, t in
        let low = over ? arch(x) : 0, y = low + (tall - low) * t
        let batter = max(0, 1.4 - y) * 0.16
        let p = StoneMesh.worn(V(x, y, z + out * batter))
        return StonePoint(point: p, normal: simd_normalize(V(0, y < 1.4 ? 0.15 : 0, out)), mark: SIMD4(y, tall - 0.35 - y, 1, 0), at: P(x * out, y),
                          ends: P(corners.x > 0 ? x - x0 : 99, corners.y > 0 ? x1 - x : 99))
    }
}
for (z, out) in [(Float(0), Float(1)), (-thick, -1)] {
    face(-half, gateX - gateHalf, z, out, corners: P(1, 0))
    face(gateX - gateHalf, gateX + gateHalf, z, out, corners: .zero)
    face(gateX + gateHalf, half, z, out, corners: P(0, 1))
}
for side in [Float(-1), 1] {
    rampart.sheet(StoneMesh.steps(0, thick, 0.6), StoneMesh.steps(0, tall, 0.7)) { s, y in
        let z = side > 0 ? -s : s - thick
        return StonePoint(point: StoneMesh.worn(V(side * half, y, z)), normal: V(side, 0, 0), mark: SIMD4(y, tall - y, 1, 0), at: P(s + 40, y), ends: P(s, thick - s))
    }
    dressed.sheet(StoneMesh.steps(0, thick, 0.5), StoneMesh.steps(0, spring, 0.5)) { s, y in
        let z = side < 0 ? -s : s - thick
        return StonePoint(point: V(gateX + side * gateHalf, y, z), normal: V(-side, 0, 0), mark: SIMD4(y, 4, 0.5, 0), at: P(s + 60, y), ends: P(99, 99))
    }
}
dressed.sheet(StoneMesh.steps(0, 1, 0.05), StoneMesh.steps(0, thick, 0.5)) { t, s in
    let a = Float.pi * (1 - t), x = gateX + cos(a) * gateHalf, y = spring + sin(a) * (crown - spring)
    return StonePoint(point: V(x, y, s - thick), normal: simd_normalize(V(-cos(a), -sin(a), 0)), mark: SIMD4(y, 0.3, 0.35, 0), at: P(s, t * 9), ends: P(99, 99))
}
let stones = 19
for k in 0..<stones {
    let gap: Float = 0.004
    let a0 = Float.pi * (Float(k) / Float(stones) + gap), a1 = Float.pi * (Float(k + 1) / Float(stones) - gap)
    let deep: Float = 0.52 + 0.12 * StoneMesh.hash(V(Float(k), 2, 3)), proud: Float = 0.06 + 0.035 * StoneMesh.hash(V(Float(k), 7, 3))
    dressed.sheet(StoneMesh.steps(0, 1, 0.34), StoneMesh.steps(0, 1, 0.5)) { s, t in
        let a = a1 + (a0 - a1) * s, r = t * deep
        let p = V(gateX + cos(a) * (gateHalf + r), spring + sin(a) * (crown - spring + r), proud)
        return StonePoint(point: p, normal: V(0, 0, 1), mark: SIMD4(p.y, 1.5, 1, Float(200 + k)), at: P((s - 0.5) * 0.5, r), ends: P(s, t))
    }
}
private func crownwork(_ from: Float, _ to: Float, _ z: Float, _ out: Float) {
    var x = from, k = 0
    while x < to - 0.5 {
        let w = 1.25 + 0.3 * StoneMesh.hash(V(x, 1, z)), gap = 0.72 + 0.18 * StoneMesh.hash(V(x, 4, z))
        let end = min(to, x + w), h = 0.98 + 0.12 * StoneMesh.hash(V(x, 9, z)) - (k % 7 == 4 ? 0.34 : 0)
        rampart.block(V((x + end) / 2, tall + 0.72, z), V(end - x, h, 0.6), V(0, 0, out), at: P((x + end) / 2, 0), ledge: 1)
        dressed.block(V((x + end) / 2, tall + 0.72 + h, z), V(end - x + 0.12, 0.16, 0.74), V(0, 0, out), fitted: true, bottom: true)
        x = end + gap
        k += 1
    }
    var c = from
    while c < to - 0.05 {
        let w = min(to - c, 0.9 + 0.7 * StoneMesh.hash(V(c, 3, z)))
        dressed.block(V(c + w / 2, tall - 0.3, z + out * 0.12), V(w - 0.012, 0.26, 0.5), V(0, 0, out), fitted: true, bottom: true)
        c += w
    }
    rampart.block(V((from + to) / 2, tall - 0.05, z), V(to - from, 0.77, 0.6), V(0, 0, out), at: P((from + to) / 2, 0), ledge: 0.8, chip: 0.6)
}
crownwork(-half, half, -0.3, 1)
crownwork(-half, half, -thick + 0.3, -1)
paving.sheet(StoneMesh.steps(-half, half, 1), StoneMesh.steps(-thick, 0, 1)) { x, z in
    StonePoint(point: V(x, tall, -thick - z), normal: V(0, 1, 0), mark: SIMD4(3, 2, 0.75, 0), at: P(x, z), ends: P(99, 99))
}
private func round(_ y0: Float, _ y1: Float, _ r0: Float, _ r1: Float, _ mesh: StoneMesh, ledge: Float) {
    mesh.sheet(StoneMesh.steps(0, 1, 1.0 / 48), StoneMesh.steps(0, 1, 0.7 / max(0.7, y1 - y0))) { s, t in
        let a = s * 2 * .pi, y = y0 + (y1 - y0) * t, r = r0 + (r1 - r0) * t + max(0, 1.6 - y) * 0.16
        let n = V(sin(a), 0, cos(a))
        return StonePoint(point: StoneMesh.worn(V(towerX, y, 0) + n * r), normal: n, mark: SIMD4(y, ledge - y, 1, 0), at: P(s * 2 * .pi * towerR, y), ends: P(99, 99))
    }
}
round(0, towerTall, towerR + 0.12, towerR, rampart, ledge: towerTall)
round(towerTall - 0.001, towerTall + 0.7, towerR + 0.32, towerR + 0.32, rampart, ledge: towerTall + 1)
for k in 0..<26 {
    let a = Float(k) / 26 * 2 * .pi, n = V(sin(a), 0, cos(a))
    dressed.block(V(towerX, towerTall - 0.55, 0) + n * (towerR + 0.13), V(0.34, 0.55, 0.42), n, fitted: true, ledge: 0.2, bottom: true)
}
for k in 0..<11 where k != 4 {
    let a = Float(k) / 11 * 2 * .pi, n = V(sin(a), 0, cos(a))
    rampart.block(V(towerX, towerTall + 0.65, 0) + n * (towerR + 0.02), V(1.25, 1.05, 0.55), n, at: P(Float(k) * 3, 0), ledge: 1)
    dressed.block(V(towerX, towerTall + 1.7, 0) + n * (towerR + 0.02), V(1.35, 0.15, 0.68), n, fitted: true, bottom: true)
}
private func opening(_ c: V, _ n: V, _ w: Float, _ h: Float, _ lit: Float, _ seed: Float) {
    let side = simd_normalize(simd_cross(V(0, 1, 0), n))
    for s in [Float(-1), 1] {
        for j in 0..<3 {
            let wideJamb: Float = j % 2 == 0 ? 0.36 : 0.22
            dressed.block(c + side * s * (w / 2 + wideJamb / 2) + V(0, h * Float(j) / 3, 0) + n * -0.16, V(wideJamb, h / 3 - 0.01, 0.52), n, fitted: true, ledge: 0.6, open: 0.8)
        }
    }
    dressed.block(c + V(0, h, 0) - n * 0.16, V(w + 0.7, 0.3, 0.52), n, fitted: true, bottom: true)
    dressed.block(c - V(0, 0.18, 0) - n * 0.13, V(w + 0.55, 0.18, 0.62), n, fitted: true)
    window.sheet([0, w], [0, h]) { x, y in
        StonePoint(point: c + side * (x - w / 2) + V(0, y, 0) - n * 0.02 + n * 0.03, normal: n, mark: SIMD4(w, h, lit, seed), at: P(x, y), ends: .zero)
    }
}
opening(V(towerX, 7.2, towerR + 0.05), V(0, 0, 1), 0.42, 1.25, 1, 0.37)
opening(V(1.6, 3.4, 0.06), V(0, 0, 1), 0.16, 1.1, 0, 0.7)
opening(V(-12.4, 3.4, 0.06), V(0, 0, 1), 0.16, 1.1, 0, 0.2)
timber.sheet([gateX - gateHalf, gateX, gateX + gateHalf], [0, crown]) { x, y in
    StonePoint(point: V(x, y, -2.4), normal: V(0, 0, 1), mark: SIMD4(y, 1, 0.45, floor((x + 40) / 0.31)), at: P(y, x), ends: .zero)
}

let field = StoneMesh()
field.sheet(StoneMesh.steps(-60, 60, 3), StoneMesh.steps(-40, 60, 3)) { x, z in
    StonePoint(point: V(x, -0.06 + 0.12 * StoneMesh.noise(V(x, 0, z) * 0.4), -z), normal: V(0, 1, 0), mark: SIMD4(0, 9, 1, 0), at: P(x, z), ends: P(99, 99))
}
let soil = SCNMaterial()
Scans.shared.dress(soil, .dirt)
let earth = SCNNode(geometry: field.geometry(soil))
root.addChildNode(earth)

lightValley(world, clouds: false)
private let places = [V(gateX - 4.7, 4.1, 0.85), V(gateX + 4.7, 4.1, 0.85), V(13, 4.3, 0.85)]
let lamps = SCNNode()
world.rootNode.addChildNode(lamps)
for p in places {
    let ball = SCNSphere(radius: 0.13), glow = SCNMaterial()
    glow.lightingModel = .constant
    glow.diffuse.contents = LightScale.color(LightScale.flameKelvin, radiance: 5)
    ball.materials = [glow]
    let node = SCNNode(geometry: ball)
    node.simdPosition = p
    node.simdScale = V(0.8, 1.9, 0.8)
    node.castsShadow = false
    lamps.addChildNode(node)
    let light = LightScale.flame(LightScale.torchCandela)
    light.categoryBitMask = old ? -1 : ~Stonework.lightMask
    let source = SCNNode()
    source.light = light
    source.simdPosition = p
    lamps.addChildNode(source)
}
Stonework.shared.flames = places.map { StoneFlame(place: $0, candela: Float(LightScale.torchCandela)) }
Stonework.shared.wetness = arguments.contains("wet") ? 0.95 : 0.35
for (mesh, kind) in [(rampart, StoneKind.rampart), (dressed, .dressed), (paving, .paving), (timber, .timber), (window, .window)] {
    let node = mesh.node(kind)
    if old, kind != .window {
        let m = SCNMaterial()
        StoneSkin.wall.apply(m)
        for part in [m.diffuse, m.normal, m.roughness] { part.contentsTransform = SCNMatrix4MakeScale(0.25, 0.25, 1); part.wrapS = .repeat; part.wrapT = .repeat }
        node.geometry!.materials = [m]
    }
    if let live = arguments.first(where: { $0.hasPrefix("live=") }), !old, let text = try? String(contentsOfFile: "\(live.dropFirst(5))/\(kind.rawValue).txt", encoding: .utf8) {
        node.geometry!.firstMaterial!.shaderModifiers![.surface] = text
    }
    if !old { node.categoryBitMask = Stonework.lightMask }
    root.addChildNode(node)
}
print(String(format: "built %.2f s, triangles %d", CACurrentMediaTime() - began, [rampart, dressed, paving, timber, window].reduce(0) { $0 + $1.links.count / 3 }))
if dusk { SkyCycle(world).update(time: 0, night: 1, cover: 1, moonlight: 0) }

let eye = SCNNode()
eye.camera = SCNCamera()
eye.camera!.zNear = 0.1
eye.camera!.zFar = 700
eye.camera!.fieldOfView = 42
world.rootNode.addChildNode(eye)
let lens = Lens(eye: eye)
lens.effects = [.exposure, .bloom, .shade]
let renderer = SCNRenderer(device: device, options: nil)
renderer.scene = world
renderer.pointOfView = eye
let queue = device.makeCommandQueue()!
private func texture(_ format: MTLPixelFormat, _ mode: MTLStorageMode) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = format == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead]
    d.storageMode = mode
    return device.makeTexture(descriptor: d)!
}
let color = texture(.bgra8Unorm_srgb, .shared), depth = texture(.depth32Float, .private)
private func frame(_ time: Double) -> Double {
    SCNTransaction.flush()
    let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = color
    p.colorAttachments[0].loadAction = .clear
    p.colorAttachments[0].storeAction = .store
    p.depthAttachment.texture = depth
    p.depthAttachment.loadAction = .clear
    p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
    renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
    c.commit()
    c.waitUntilCompleted()
    return (c.gpuEndTime - c.gpuStartTime) * 1000
}
private var views: [(String, V, V)] = [
    ("over", V(-14, 17, 38), V(0, 3.4, 0)), ("foot", V(-1.5, 1.7, 8.5), V(3.5, 3.3, 0)), ("gate", V(-11, 1.7, 9), V(-5, 3.4, 0)),
    ("arm", V(-0.4, 1.6, 1.5), V(0.5, 1.75, 0.1)), ("corner", V(16.5, 1.7, 3.4), V(14.2, 1.9, 0)), ("top", V(-3.5, 8.6, 4.5), V(1, 7, -0.4))
]
for text in arguments where text.hasPrefix("at=") {
    let n = text.dropFirst(3).split(separator: ",").compactMap { Float($0) }
    if n.count == 6 { views.append(("spot\(views.count)", V(n[0], n[1], n[2]), V(n[3], n[4], n[5]))) }
}
print("flame", LightScale.linear(LightScale.flameKelvin))
for (name, from, to) in views where name.hasPrefix("spot") || !arguments.contains("only") || arguments.contains(name) {
    eye.simdPosition = from
    eye.simdLook(at: to)
    lens.reset()
    let first = frame(100)
    if timing {
        var all = [Double]()
        for k in 0..<40 { all.append(frame(100 + Double(k) / 60)) }
        all.sort()
        print(name, String(format: "%@ first %.1f min %.2f median %.2f", old ? "old" : "new", first, all[0], all[20]))
    } else {
        for k in 0..<30 { _ = frame(100 + Double(k) / 10) }
        var pixels = [UInt8](repeating: 0, count: wide * high * 4)
        color.getBytes(&pixels, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        print("wrote", name)
    }
}
