import Cocoa
import ImageIO
import Metal
import SceneKit
import UniformTypeIdentifiers
import simd

struct CameraPreset {
    let name: String
    let side: String
    let zoom: String
    let focusX: Double
    let focusY: Double
    let focusZ: Double
    let angle: Double
    let pitch: Double
    let distance: Double
    let useFieldAim: Bool
}

struct ModuleStats {
    var mainDraws: Int = 0
    var shadowDraws: Int = 0
    var mainTriangles: Int = 0
    var shadowTriangles: Int = 0
    var gpuDeltaMs: Double = 0
}

struct SceneMetrics {
    var mainDraws: Int = 0
    var shadowDraws: Int = 0
    var mainTriangles: Int = 0
    var shadowTriangles: Int = 0
    var particleSystems: Int = 0
    var textureBytes: Int = 0
    var shadowMapBytes: Int = 0
    var modules: [String: ModuleStats] = [:]
}

private func pixelFormatBytes(_ format: MTLPixelFormat) -> Double {
    switch format {
    case .a8Unorm, .r8Unorm, .r8Unorm_srgb, .r8Snorm, .r8Uint, .r8Sint: return 1
    case .r16Unorm, .r16Snorm, .r16Uint, .r16Sint, .r16Float, .rg8Unorm, .rg8Unorm_srgb, .rg8Snorm, .rg8Uint, .rg8Sint, .b5g6r5Unorm, .a1bgr5Unorm, .abgr4Unorm, .bgr5A1Unorm: return 2
    case .r32Uint, .r32Sint, .r32Float, .rg16Unorm, .rg16Snorm, .rg16Uint, .rg16Sint, .rg16Float, .rgba8Unorm, .rgba8Unorm_srgb, .rgba8Snorm, .rgba8Uint, .rgba8Sint, .bgra8Unorm, .bgra8Unorm_srgb, .rgb10a2Unorm, .rgb10a2Uint, .rg11b10Float, .rgb9e5Float, .depth32Float: return 4
    case .rg32Uint, .rg32Sint, .rg32Float, .rgba16Unorm, .rgba16Snorm, .rgba16Uint, .rgba16Sint, .rgba16Float: return 8
    case .rgba32Uint, .rgba32Sint, .rgba32Float: return 16
    case .astc_4x4_srgb, .astc_4x4_ldr, .astc_4x4_hdr: return 1
    case .astc_6x6_srgb, .astc_6x6_ldr, .astc_6x6_hdr: return 16.0 / 36.0
    case .astc_8x8_srgb, .astc_8x8_ldr, .astc_8x8_hdr: return 0.25
    case .bc1_rgba, .bc1_rgba_srgb: return 0.5
    case .bc3_rgba, .bc3_rgba_srgb, .bc7_rgbaUnorm, .bc7_rgbaUnorm_srgb: return 1
    default: return 4
    }
}

private func mtlTextureBytes(_ tex: MTLTexture) -> Int {
    if tex.storageMode == .memoryless { return 0 }
    let bpp = pixelFormatBytes(tex.pixelFormat)
    let faces = (tex.textureType == .typeCube || tex.textureType == .typeCubeArray) ? 6 : 1
    let slices = max(1, tex.arrayLength) * faces
    var total = 0.0
    var w = tex.width
    var h = tex.height
    var d = tex.depth
    for _ in 0..<max(1, tex.mipmapLevelCount) {
        total += Double(w * h * d * slices) * bpp
        w = max(1, w >> 1)
        h = max(1, h >> 1)
        d = max(1, d >> 1)
    }
    return Int(total.rounded())
}

private func textureBytesFromObject(_ obj: Any?, mipmapped: Bool, seen: inout Set<ObjectIdentifier>) -> Int {
    guard let obj else { return 0 }
    if let tex = obj as? MTLTexture {
        let id = ObjectIdentifier(tex as AnyObject)
        guard seen.insert(id).inserted else { return 0 }
        return mtlTextureBytes(tex)
    }
    if CFGetTypeID(obj as CFTypeRef) == CGImage.typeID {
        let img = obj as! CGImage
        let id = ObjectIdentifier(img)
        guard seen.insert(id).inserted else { return 0 }
        let base = img.width * img.height * max(1, img.bitsPerPixel / 8)
        return mipmapped ? (base * 4) / 3 : base
    }
    if let nsImg = obj as? NSImage {
        let id = ObjectIdentifier(nsImg)
        guard seen.insert(id).inserted else { return 0 }
        if let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let base = cg.width * cg.height * max(1, cg.bitsPerPixel / 8)
            return mipmapped ? (base * 4) / 3 : base
        }
        let w = max(1, Int(nsImg.size.width))
        let h = max(1, Int(nsImg.size.height))
        return w * h * 4
    }
    return 0
}

private func geometryTriangles(_ geom: SCNGeometry) -> Int {
    var total = 0
    for el in geom.elements {
        switch el.primitiveType {
        case .triangles, .triangleStrip:
            total += el.primitiveCount
        case .polygon:
            total += el.primitiveCount * 2
        default:
            break
        }
    }
    return total
}

private func activeGeometry(_ node: SCNNode, cameraPos: SIMD3<Float>) -> SCNGeometry? {
    guard let geom = node.geometry else { return nil }
    guard let lods = geom.levelsOfDetail, !lods.isEmpty else { return geom }
    let worldPos = SIMD3<Float>(node.worldPosition)
    let dist = Double(simd_distance(cameraPos, worldPos))
    var chosen: SCNGeometry = geom
    var bestThreshold = -1.0
    for lod in lods {
        let t = Double(lod.worldSpaceDistance)
        if t > 0 && dist >= t && t > bestThreshold, let g = lod.geometry {
            bestThreshold = t
            chosen = g
        }
    }
    return chosen
}

private func classifyRootChild(_ node: SCNNode, field: Field) -> String {
    if node === field.eye || node === field.objective || node === field.effects { return "Field" }
    if let name = node.name, !name.isEmpty {
        switch name {
        case "The Windward Vale": return "Valley"
        case "Highlands": return "Highlands"
        case "Vesper Reach": return "Citadel"
        case "Understory": return "Understory"
        case "storm": return "Storm"
        case "atmosphere": return "Atmosphere"
        case "engines": return "Engines"
        case "Collapse": return "Collapse"
        case "valley-lighting": return "Sky"
        case "cloud-view": return "CloudView"
        default:
            if name.hasPrefix("attacker-army-") || name.hasPrefix("defender-army-") { return "Army" }
            return name
        }
    }
    if node.geometry is SCNTorus { return "Field" }
    if let geom = node.geometry, geom.elements.count == 2, abs(node.position.z) < 1.0,
       abs(abs(node.position.x) - 30.0) < 1.0 || abs(node.position.x) < 1.0
    {
        return "Gates"
    }
    var hasOmni = false
    node.enumerateChildNodes { child, stop in
        if child.light?.type == .omni {
            hasOmni = true
            stop.pointee = true
        }
    }
    if hasOmni { return "Beacons" }
    if node.childNodes.isEmpty && node.geometry == nil { return "Volleys" }
    if let first = node.childNodes.first?.name, !first.isEmpty { return first }
    return "Other"
}

private func moduleGroups(_ field: Field) -> [String: [SCNNode]] {
    var groups: [String: [SCNNode]] = [:]
    for child in field.world.rootNode.childNodes {
        let key = classifyRootChild(child, field: field)
        if key == "Field" { continue }
        groups[key, default: []].append(child)
    }
    return groups
}

private func inspectScene(_ field: Field, renderer: SCNRenderer, pov: SCNNode) -> SceneMetrics {
    let scene = field.world
    var metrics = SceneMetrics()
    var seenTextures = Set<ObjectIdentifier>()
    var seenMaterials = Set<ObjectIdentifier>()
    var shadowCascades = 0
    var maxShadowDist: Double = 0

    metrics.textureBytes += textureBytesFromObject(scene.background.contents, mipmapped: false, seen: &seenTextures)
    metrics.textureBytes += textureBytesFromObject(scene.lightingEnvironment.contents, mipmapped: true, seen: &seenTextures)

    let camPos = SIMD3<Float>(pov.worldPosition)

    func scanMaterial(_ mat: SCNMaterial) {
        let id = ObjectIdentifier(mat)
        guard seenMaterials.insert(id).inserted else { return }
        let props = [
            mat.diffuse, mat.normal, mat.roughness, mat.metalness, mat.multiply,
            mat.specular, mat.emission, mat.transparent, mat.ambientOcclusion, mat.selfIllumination
        ]
        for p in props {
            metrics.textureBytes += textureBytesFromObject(p.contents, mipmapped: p.mipFilter != .none, seen: &seenTextures)
        }
        if let detail = mat.value(forKey: "detailMap") as? SCNMaterialProperty {
            metrics.textureBytes += textureBytesFromObject(detail.contents, mipmapped: detail.mipFilter != .none, seen: &seenTextures)
        }
    }

    func walkLights(_ node: SCNNode, visible: Bool) {
        let vis = visible && !node.isHidden && node.opacity > 0.001
        if vis, let light = node.light, light.castsShadow {
            let cascades = light.type == .directional ? max(1, light.shadowCascadeCount) : 1
            shadowCascades += cascades
            maxShadowDist = max(maxShadowDist, Double(light.maximumShadowDistance))
            let w = Int(light.shadowMapSize.width > 0 ? light.shadowMapSize.width : 1024)
            let h = Int(light.shadowMapSize.height > 0 ? light.shadowMapSize.height : 1024)
            metrics.shadowMapBytes += w * h * 4 * cascades
        }
        for child in node.childNodes { walkLights(child, visible: vis) }
    }
    walkLights(scene.rootNode, visible: true)

    func walk(_ node: SCNNode, visible: Bool, moduleName: String) {
        let vis = visible && !node.isHidden && node.opacity > 0.001
        guard vis else { return }
        if let geom = activeGeometry(node, cameraPos: camPos) {
            for m in geom.materials { scanMaterial(m) }
            let draws = geom.elements.count
            let tris = geometryTriangles(geom)
            if renderer.isNode(node, insideFrustumOf: pov) {
                metrics.mainDraws += draws
                metrics.mainTriangles += tris
                metrics.modules[moduleName, default: ModuleStats()].mainDraws += draws
                metrics.modules[moduleName, default: ModuleStats()].mainTriangles += tris
            }
            if node.castsShadow && shadowCascades > 0 {
                let dist = Double(simd_distance(camPos, SIMD3<Float>(node.worldPosition)))
                if maxShadowDist <= 0 || dist <= maxShadowDist + 160 {
                    metrics.shadowDraws += draws * shadowCascades
                    metrics.shadowTriangles += tris * shadowCascades
                    metrics.modules[moduleName, default: ModuleStats()].shadowDraws += draws * shadowCascades
                    metrics.modules[moduleName, default: ModuleStats()].shadowTriangles += tris * shadowCascades
                }
            }
        }
        if let systems = node.particleSystems {
            for s in systems {
                if let img = s.particleImage {
                    metrics.textureBytes += textureBytesFromObject(img, mipmapped: false, seen: &seenTextures)
                }
                if s.birthRate > 0 {
                    metrics.particleSystems += 1
                    metrics.mainDraws += 1
                    metrics.modules[moduleName, default: ModuleStats()].mainDraws += 1
                }
            }
        }
        for child in node.childNodes { walk(child, visible: vis, moduleName: moduleName) }
    }

    for child in scene.rootNode.childNodes {
        let mod = classifyRootChild(child, field: field)
        walk(child, visible: true, moduleName: mod)
    }
    return metrics
}

private func savePNG(texture: MTLTexture, to url: URL) -> Bool {
    let w = texture.width
    let h = texture.height
    let rowBytes = w * 4
    var pixels = [UInt8](repeating: 0, count: rowBytes * h)
    texture.getBytes(&pixels, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    for i in stride(from: 0, to: pixels.count, by: 4) {
        let b = pixels[i]
        pixels[i] = pixels[i + 2]
        pixels[i + 2] = b
        pixels[i + 3] = 255
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let image = CGImage(
              width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
              space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          ),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

private func percentile(_ sorted: [Double], _ p: Double) -> Double {
    guard !sorted.isEmpty else { return 0 }
    let idx = min(Double(sorted.count - 1), max(0, p * Double(sorted.count - 1)))
    let lo = Int(floor(idx))
    let hi = Int(ceil(idx))
    if lo == hi { return sorted[lo] }
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - Double(lo))
}

private func hideMatching(_ node: SCNNode, patterns: [String]) {
    if let name = node.name?.lowercased() {
        for pat in patterns where name.contains(pat) {
            node.isHidden = true
            return
        }
    }
    for child in node.childNodes { hideMatching(child, patterns: patterns) }
}

private func collectShadowLights(_ node: SCNNode, into list: inout [(SCNLight, Bool)]) {
    if let light = node.light, light.castsShadow {
        list.append((light, true))
    }
    for child in node.childNodes { collectShadowLights(child, into: &list) }
}

private func disableShadows(_ node: SCNNode) {
    if let light = node.light { light.castsShadow = false }
    for child in node.childNodes { disableShadows(child) }
}

private func applyShadowPreset(_ scene: SCNScene, preset: String, sizeOverride: Int, cascadeOverride: Int, sampleOverride: Int) {
    var keyApplied = false
    scene.rootNode.enumerateChildNodes { node, _ in
        guard let l = node.light, l.type == .directional else { return }
        if node.name == "moon-soft" {
            switch preset {
            case "3x2048", "2x1536":
                l.castsShadow = false
            default:
                break
            }
            return
        }
        guard node.name == "moon-key" || (!keyApplied && l.castsShadow) else { return }
        keyApplied = true
        switch preset {
        case "3x2048":
            l.castsShadow = true
            l.shadowMapSize = CGSize(width: 2048, height: 2048)
            l.shadowCascadeCount = 3
            l.automaticallyAdjustsShadowProjection = true
            l.shadowCascadeSplittingFactor = 0.3
            l.maximumShadowDistance = 260
            l.shadowSampleCount = 4
            l.shadowRadius = 2.0
            l.shadowBias = 1.5
        case "2x1536":
            l.castsShadow = true
            l.shadowMapSize = CGSize(width: 1536, height: 1536)
            l.shadowCascadeCount = 2
            l.automaticallyAdjustsShadowProjection = true
            l.shadowCascadeSplittingFactor = 0.25
            l.maximumShadowDistance = 220
            l.shadowSampleCount = 4
            l.shadowRadius = 2.0
            l.shadowBias = 1.5
        case "1x4096":
            l.castsShadow = true
            l.shadowMapSize = CGSize(width: 4096, height: 4096)
            l.shadowCascadeCount = 1
            l.automaticallyAdjustsShadowProjection = false
            l.orthographicScale = 74
            l.zNear = 88
            l.zFar = 300
            l.maximumShadowDistance = 400
            l.shadowSampleCount = 16
            l.shadowRadius = 3.0
            l.shadowBias = 1.0
        default:
            break
        }
        if sizeOverride > 0 { l.shadowMapSize = CGSize(width: sizeOverride, height: sizeOverride) }
        if cascadeOverride > 0 { l.shadowCascadeCount = cascadeOverride }
        if sampleOverride > 0 { l.shadowSampleCount = sampleOverride }
    }
}

private func positionCamera(_ field: Field, _ cam: CameraPreset) {
    field.focusX = cam.focusX
    field.focusZ = cam.focusZ
    field.angle = cam.angle
    field.pitch = cam.pitch
    field.distance = cam.distance
    if cam.useFieldAim {
        field.aim()
    } else {
        let fx = cam.focusX
        let fz = cam.focusZ
        let fy = max(cam.focusY, Double(groundHeight(Float(fx), Float(fz))) + 2.0)
        let ex = fx + sin(cam.angle) * cam.distance * cos(cam.pitch)
        let ez = fz + cos(cam.angle) * cam.distance * cos(cam.pitch)
        let baseY = cam.distance * sin(cam.pitch) + fy
        let clearY = max(baseY, Double(groundHeight(Float(ex), Float(ez))) + 3.0)
        field.eye.position = SCNVector3(ex, clearY, ez)
        field.eye.eulerAngles = SCNVector3Zero
        field.eye.look(
            at: SCNVector3(fx, fy, fz),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1))
    }
}

private func pumpUnderstory(_ field: Field, time: Double) {
    if field.distance < 48 {
        for i in 0..<48 {
            field.grass.update(x: field.focusX, z: field.focusZ, distance: field.distance)
            if i % 4 == 0 { Thread.sleep(forTimeInterval: 0.004) }
        }
    } else {
        field.grass.update(x: field.focusX, z: field.focusZ, distance: field.distance)
    }
    field.storm.update(time: time)
    field.beacons.update(time)
    field.clouds.update(field.sky.state, time: time)
}

private func timeFrames(
    field: Field,
    renderer: SCNRenderer,
    queue: MTLCommandQueue,
    viewport: CGRect,
    rpd: MTLRenderPassDescriptor,
    renderTime: inout Double,
    warmup: Int,
    frames: Int,
    firstWall: inout Double,
    firstGpu: inout Double,
    didFirst: inout Bool
) -> [Double] {
    for _ in 0..<warmup {
        renderTime += 1.0 / 60.0
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        field.storm.update(time: renderTime)
        field.beacons.update(renderTime)
        SCNTransaction.commit()
        SCNTransaction.flush()
        let t0 = CACurrentMediaTime()
        renderer.update(atTime: renderTime)
        guard let cb = queue.makeCommandBuffer() else { continue }
        renderer.render(withViewport: viewport, commandBuffer: cb, passDescriptor: rpd)
        cb.commit()
        cb.waitUntilCompleted()
        if !didFirst {
            firstWall = (CACurrentMediaTime() - t0) * 1000.0
            firstGpu = (cb.gpuEndTime - cb.gpuStartTime) * 1000.0
            didFirst = true
        }
    }
    var samples: [Double] = []
    samples.reserveCapacity(frames)
    for _ in 0..<frames {
        renderTime += 1.0 / 60.0
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        field.storm.update(time: renderTime)
        field.beacons.update(renderTime)
        SCNTransaction.commit()
        SCNTransaction.flush()
        renderer.update(atTime: renderTime)
        guard let cb = queue.makeCommandBuffer() else { continue }
        renderer.render(withViewport: viewport, commandBuffer: cb, passDescriptor: rpd)
        cb.commit()
        cb.waitUntilCompleted()
        let gpuMs = (cb.gpuEndTime - cb.gpuStartTime) * 1000.0
        if gpuMs > 0 { samples.append(gpuMs) }
    }
    samples.sort()
    return samples
}

@main
struct RenderBench {
    static func main() {
        let args = CommandLine.arguments
        var width = 3024
        var height = 1964
        var warmup = 4
        var frames = 15
        var msaa = 1
        var outDir: String? = nil
        var tag = ""
        var hidePatterns: [String] = []
        var noShadows = false
        var shadowPreset = ""
        var shadowSizeOverride = 0
        var cascadeOverride = 0
        var sampleOverride = 0
        var doPrepare = false
        var auditMode = false
        var perModuleGpu = false

        var i = 1
        while i < args.count {
            switch args[i] {
            case "--frames":
                i += 1; if i < args.count { frames = max(3, Int(args[i]) ?? frames) }
            case "--warmup":
                i += 1; if i < args.count { warmup = max(1, Int(args[i]) ?? warmup) }
            case "--width":
                i += 1; if i < args.count { width = max(64, Int(args[i]) ?? width) }
            case "--height":
                i += 1; if i < args.count { height = max(64, Int(args[i]) ?? height) }
            case "--msaa":
                i += 1; if i < args.count { msaa = max(1, Int(args[i]) ?? msaa) }
            case "--out":
                i += 1; if i < args.count { outDir = args[i] }
            case "--tag":
                i += 1; if i < args.count { tag = args[i] }
            case "--hide":
                i += 1; if i < args.count { hidePatterns.append(args[i].lowercased()) }
            case "--no-shadows":
                noShadows = true
            case "--shadow-preset":
                i += 1; if i < args.count { shadowPreset = args[i] }
            case "--shadow-size":
                i += 1; if i < args.count { shadowSizeOverride = Int(args[i]) ?? 0 }
            case "--cascades":
                i += 1; if i < args.count { cascadeOverride = Int(args[i]) ?? 0 }
            case "--shadow-samples":
                i += 1; if i < args.count { sampleOverride = Int(args[i]) ?? 0 }
            case "--prepare":
                doPrepare = true
            case "--audit":
                auditMode = true
                perModuleGpu = true
            case "--per-module":
                perModuleGpu = true
            default:
                break
            }
            i += 1
        }

        _ = NSApplication.shared
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue()
        else {
            fputs("ERROR: No Metal device available\n", stderr)
            exit(1)
        }

        let setupStart = CACurrentMediaTime()
        let field = Field(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), options: nil)
        field.setup()
        field.clouds.waits = true
        field.clouds.viewport = CGSize(width: width, height: height)
        let battle = Battle(attacker: true)
        field.reset(battle)
        var simTime = 0.0
        for _ in 0..<(36 * 10) {
            battle.step(0.1)
            simTime += 0.1
            if simTime > 33.5 {
                field.sync(battle, [], simTime)
                field.weather(simTime)
            }
        }
        for k in 0..<3 {
            if battle.gates[k] > 0.7 { battle.gates[k] = 0.65 }
        }
        field.sync(battle, [], simTime + 0.1)
        field.weather(simTime + 0.1)
        SCNTransaction.flush()
        let setupMs = (CACurrentMediaTime() - setupStart) * 1000.0

        if !hidePatterns.isEmpty {
            hideMatching(field.world.rootNode, patterns: hidePatterns)
        }
        if noShadows {
            disableShadows(field.world.rootNode)
        }
        let presets = shadowPreset.isEmpty ? [""] : shadowPreset.split(separator: ",").map(String.init)
        if let first = presets.first, !first.isEmpty || shadowSizeOverride > 0 || cascadeOverride > 0 || sampleOverride > 0 {
            applyShadowPreset(
                field.world, preset: first,
                sizeOverride: shadowSizeOverride,
                cascadeOverride: cascadeOverride,
                sampleOverride: sampleOverride)
        }

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = field.world
        renderer.pointOfView = field.eye
        renderer.autoenablesDefaultLighting = false

        var prepareMs = 0.0
        if doPrepare {
            let p0 = CACurrentMediaTime()
            _ = renderer.prepare(field.world, shouldAbortBlock: nil)
            prepareMs = (CACurrentMediaTime() - p0) * 1000.0
        }

        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        colorDesc.usage = [.renderTarget, .shaderRead]
        colorDesc.storageMode = .private
        guard let colorTex = device.makeTexture(descriptor: colorDesc) else {
            fputs("ERROR: Failed to create color texture\n", stderr)
            exit(1)
        }

        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        depthDesc.usage = .renderTarget
        depthDesc.storageMode = .memoryless
        if msaa > 1 {
            depthDesc.textureType = .type2DMultisample
            depthDesc.sampleCount = msaa
        }
        guard let depthTex = device.makeTexture(descriptor: depthDesc) else {
            fputs("ERROR: Failed to create depth texture\n", stderr)
            exit(1)
        }

        var msaaTex: MTLTexture? = nil
        if msaa > 1 {
            let mDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
            mDesc.textureType = .type2DMultisample
            mDesc.sampleCount = msaa
            mDesc.usage = .renderTarget
            mDesc.storageMode = .memoryless
            msaaTex = device.makeTexture(descriptor: mDesc)
        }

        let readbackDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        readbackDesc.usage = [.shaderRead]
        readbackDesc.storageMode = .shared
        let readbackTex = outDir != nil ? device.makeTexture(descriptor: readbackDesc) : nil

        let defaultCameras = [
            CameraPreset(name: "overview", side: "south", zoom: "far", focusX: 0, focusY: 2.0, focusZ: 9, angle: 0.0, pitch: 0.89, distance: 115, useFieldAim: true),
            CameraPreset(name: "wall", side: "south", zoom: "middle", focusX: 0, focusY: 1.8, focusZ: 3, angle: 0.25, pitch: 0.30, distance: 34, useFieldAim: true),
            CameraPreset(name: "melee", side: "south", zoom: "close", focusX: 0, focusY: 1.1, focusZ: 8, angle: 0.36, pitch: 0.24, distance: 14, useFieldAim: true),
        ]

        let auditCameras = [
            CameraPreset(name: "south-far", side: "south", zoom: "far", focusX: 0, focusY: 2.0, focusZ: 9, angle: 0.0, pitch: 0.85, distance: 115, useFieldAim: true),
            CameraPreset(name: "south-mid", side: "south", zoom: "middle", focusX: 0, focusY: 2.0, focusZ: 3, angle: 0.25, pitch: 0.32, distance: 38, useFieldAim: true),
            CameraPreset(name: "south-close", side: "south", zoom: "close", focusX: 0, focusY: 1.1, focusZ: 8, angle: 0.36, pitch: 0.24, distance: 14, useFieldAim: true),
            CameraPreset(name: "west-far", side: "west", zoom: "far", focusX: -42, focusY: 6.0, focusZ: -35, angle: -.pi / 2, pitch: 0.78, distance: 115, useFieldAim: false),
            CameraPreset(name: "west-mid", side: "west", zoom: "middle", focusX: -50, focusY: 5.0, focusZ: -35, angle: -.pi / 2, pitch: 0.36, distance: 42, useFieldAim: false),
            CameraPreset(name: "west-close", side: "west", zoom: "close", focusX: -52, focusY: 3.0, focusZ: -35, angle: -.pi / 2, pitch: 0.26, distance: 16, useFieldAim: false),
            CameraPreset(name: "north-far", side: "north", zoom: "far", focusX: 4, focusY: 8.0, focusZ: -86, angle: .pi, pitch: 0.78, distance: 115, useFieldAim: false),
            CameraPreset(name: "north-mid", side: "north", zoom: "middle", focusX: 8, focusY: 6.0, focusZ: -96, angle: .pi, pitch: 0.36, distance: 42, useFieldAim: false),
            CameraPreset(name: "north-close", side: "north", zoom: "close", focusX: 8, focusY: 4.0, focusZ: -98, angle: .pi, pitch: 0.26, distance: 16, useFieldAim: false),
            CameraPreset(name: "east-far", side: "east", zoom: "far", focusX: 42, focusY: 6.0, focusZ: -35, angle: .pi / 2, pitch: 0.78, distance: 115, useFieldAim: false),
            CameraPreset(name: "east-mid", side: "east", zoom: "middle", focusX: 50, focusY: 5.0, focusZ: -35, angle: .pi / 2, pitch: 0.36, distance: 42, useFieldAim: false),
            CameraPreset(name: "east-close", side: "east", zoom: "close", focusX: 52, focusY: 3.0, focusZ: -35, angle: .pi / 2, pitch: 0.26, distance: 16, useFieldAim: false),
        ]

        let cameras = auditMode ? auditCameras : defaultCameras
        let viewport = CGRect(x: 0, y: 0, width: width, height: height)
        var renderTime = simTime + 1.0

        print(String(
            format: "DEVICE %@ RES %dx%d MSAA %dx SETUP %.1fms PREPARE %.1fms MODE %@",
            device.name, width, height, msaa, setupMs, prepareMs, auditMode ? "audit" : "standard"))

        var firstFrameWallMs = 0.0
        var firstFrameGpuMs = 0.0
        var didFirst = false

        let groups = moduleGroups(field)
        let moduleNames = groups.keys.sorted()

        for preset in presets {
            if !preset.isEmpty || shadowSizeOverride > 0 || cascadeOverride > 0 || sampleOverride > 0 {
                applyShadowPreset(
                    field.world, preset: preset,
                    sizeOverride: shadowSizeOverride,
                    cascadeOverride: cascadeOverride,
                    sampleOverride: sampleOverride)
            }
            if presets.count > 1 {
                print("PRESET \(preset)")
            }

            var accumGpu: [String: (sum: Double, max: Double, count: Int)] = [:]
            var accumTris: [String: (sum: Double, max: Int, count: Int)] = [:]
            var accumDraws: [String: (sum: Double, max: Int, count: Int)] = [:]

            for cam in cameras {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                positionCamera(field, cam)
                pumpUnderstory(field, time: renderTime)
                SCNTransaction.commit()
                SCNTransaction.flush()

                let rpd = MTLRenderPassDescriptor()
                if let msaaTex {
                    rpd.colorAttachments[0].texture = msaaTex
                    rpd.colorAttachments[0].resolveTexture = colorTex
                    rpd.colorAttachments[0].storeAction = .multisampleResolve
                } else {
                    rpd.colorAttachments[0].texture = colorTex
                    rpd.colorAttachments[0].storeAction = .store
                }
                rpd.colorAttachments[0].loadAction = .clear
                rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0.04, green: 0.06, blue: 0.1, alpha: 1)
                rpd.depthAttachment.texture = depthTex
                rpd.depthAttachment.loadAction = .clear
                rpd.depthAttachment.storeAction = .dontCare
                rpd.depthAttachment.clearDepth = 1.0

                let fullSamples = timeFrames(
                    field: field, renderer: renderer, queue: queue, viewport: viewport, rpd: rpd,
                    renderTime: &renderTime, warmup: auditMode ? 2 : warmup, frames: auditMode ? 7 : frames,
                    firstWall: &firstFrameWallMs, firstGpu: &firstFrameGpuMs, didFirst: &didFirst)

                var metrics = inspectScene(field, renderer: renderer, pov: field.eye)
                let med = percentile(fullSamples, 0.5)
                let p95 = percentile(fullSamples, 0.95)
                let lo = fullSamples.first ?? 0
                let hi = fullSamples.last ?? 0
                let noisy = med > 0 && (p95 / med > 1.35) ? " NOISY" : ""
                let texMB = Double(metrics.textureBytes) / (1024.0 * 1024.0)
                let smMB = Double(metrics.shadowMapBytes) / (1024.0 * 1024.0)

                print(String(
                    format: "CAM %-11s EYE(%.0f,%.0f,%.0f) GPU_MED %6.2fms GPU_P95 %6.2fms (min %.2f max %.2f)%@ | DRAWS %d (+%d sh) | TRIS %d (+%d sh) | TEX %.1fMB (+%.1fMB sm) | PS %d",
                    (cam.name as NSString).utf8String!,
                    field.eye.position.x, field.eye.position.y, field.eye.position.z,
                    med, p95, lo, hi, noisy,
                    metrics.mainDraws, metrics.shadowDraws,
                    metrics.mainTriangles, metrics.shadowTriangles,
                    texMB, smMB, metrics.particleSystems
                ))

                if perModuleGpu {
                    var shadowLights: [(SCNLight, Bool)] = []
                    collectShadowLights(field.world.rootNode, into: &shadowLights)
                    if !shadowLights.isEmpty {
                        for (l, _) in shadowLights { l.castsShadow = false }
                        SCNTransaction.flush()
                        var dummy1 = 0.0, dummy2 = 0.0, dummyFlag = true
                        let noSh = timeFrames(
                            field: field, renderer: renderer, queue: queue, viewport: viewport, rpd: rpd,
                            renderTime: &renderTime, warmup: 1, frames: 3,
                            firstWall: &dummy1, firstGpu: &dummy2, didFirst: &dummyFlag)
                        for (l, was) in shadowLights { l.castsShadow = was }
                        SCNTransaction.flush()
                        let delta = max(0, med - percentile(noSh, 0.5))
                        metrics.modules["Shadows", default: ModuleStats()].gpuDeltaMs = delta
                        metrics.modules["Shadows", default: ModuleStats()].shadowDraws = metrics.shadowDraws
                        metrics.modules["Shadows", default: ModuleStats()].shadowTriangles = metrics.shadowTriangles
                    }

                    for mod in moduleNames {
                        guard let nodes = groups[mod], !nodes.isEmpty else { continue }
                        let st = metrics.modules[mod] ?? ModuleStats()
                        if mod != "Sky" && st.mainDraws == 0 && st.shadowDraws == 0 { continue }
                        var savedHidden: [Bool] = []
                        var targets: [SCNNode] = []
                        if mod == "Sky" {
                            for root in nodes {
                                for sub in root.childNodes where sub.light == nil {
                                    targets.append(sub)
                                    savedHidden.append(sub.isHidden)
                                    sub.isHidden = true
                                }
                            }
                        } else {
                            for n in nodes {
                                targets.append(n)
                                savedHidden.append(n.isHidden)
                                n.isHidden = true
                            }
                        }
                        if targets.isEmpty { continue }
                        SCNTransaction.flush()
                        var dummy1 = 0.0, dummy2 = 0.0, dummyFlag = true
                        let without = timeFrames(
                            field: field, renderer: renderer, queue: queue, viewport: viewport, rpd: rpd,
                            renderTime: &renderTime, warmup: 1, frames: 3,
                            firstWall: &dummy1, firstGpu: &dummy2, didFirst: &dummyFlag)
                        for idx in targets.indices { targets[idx].isHidden = savedHidden[idx] }
                        SCNTransaction.flush()
                        let delta = max(0, med - percentile(without, 0.5))
                        metrics.modules[mod, default: ModuleStats()].gpuDeltaMs = delta
                    }

                    let ranked = metrics.modules.sorted {
                        if abs($0.value.gpuDeltaMs - $1.value.gpuDeltaMs) > 0.05 {
                            return $0.value.gpuDeltaMs > $1.value.gpuDeltaMs
                        }
                        return ($0.value.mainTriangles + $0.value.shadowTriangles) > ($1.value.mainTriangles + $1.value.shadowTriangles)
                    }
                    for (mod, st) in ranked {
                        let g = accumGpu[mod] ?? (0, 0, 0)
                        accumGpu[mod] = (g.sum + st.gpuDeltaMs, max(g.max, st.gpuDeltaMs), g.count + 1)
                        let tr = accumTris[mod] ?? (0, 0, 0)
                        let totTris = st.mainTriangles + st.shadowTriangles
                        accumTris[mod] = (tr.sum + Double(totTris), max(tr.max, totTris), tr.count + 1)
                        let dr = accumDraws[mod] ?? (0, 0, 0)
                        let totDraws = st.mainDraws + st.shadowDraws
                        accumDraws[mod] = (dr.sum + Double(totDraws), max(dr.max, totDraws), dr.count + 1)
                        print(String(
                            format: "  MOD %-12s GPU %5.2fms | DRAWS %3d (+%3d sh) | TRIS %7d (+%7d sh)",
                            (mod as NSString).utf8String!, st.gpuDeltaMs,
                            st.mainDraws, st.shadowDraws, st.mainTriangles, st.shadowTriangles
                        ))
                    }
                }

                if let outDir, let readbackTex {
                    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
                    if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
                        blit.copy(
                            from: colorTex, sourceSlice: 0, sourceLevel: 0,
                            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                            sourceSize: MTLSize(width: width, height: height, depth: 1),
                            to: readbackTex, destinationSlice: 0, destinationLevel: 0,
                            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                        )
                        blit.endEncoding()
                        cb.commit()
                        cb.waitUntilCompleted()
                    }
                    let baseTag = presets.count > 1 ? (tag.isEmpty ? preset : "\(tag)-\(preset)") : tag
                    let prefix = baseTag.isEmpty ? "" : "\(baseTag)-"
                    let url = URL(fileURLWithPath: outDir).appendingPathComponent("\(prefix)\(cam.name).png")
                    _ = savePNG(texture: readbackTex, to: url)
                }
            }

            if perModuleGpu && !accumGpu.isEmpty {
                print("WORST_OFFENDERS (mean / peak across \(cameras.count) views):")
                let sorted = accumGpu.keys.sorted {
                    let a = accumGpu[$0]!
                    let b = accumGpu[$1]!
                    return (a.sum / Double(max(1, a.count))) > (b.sum / Double(max(1, b.count)))
                }
                for mod in sorted {
                    let g = accumGpu[mod]!
                    let tr = accumTris[mod]!
                    let dr = accumDraws[mod]!
                    print(String(
                        format: "  RANK %-12s GPU_MEAN %5.2fms (peak %5.2fms) | DRAWS_MEAN %5.0f (peak %4d) | TRIS_MEAN %8.0f (peak %7d)",
                        (mod as NSString).utf8String!,
                        g.sum / Double(max(1, g.count)), g.max,
                        dr.sum / Double(max(1, dr.count)), dr.max,
                        tr.sum / Double(max(1, tr.count)), tr.max
                    ))
                }
            }
        }
        print(String(format: "FIRST_FRAME_WALL %.1fms FIRST_FRAME_GPU %.2fms", firstFrameWallMs, firstFrameGpuMs))
    }
}
