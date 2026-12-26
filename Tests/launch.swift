import AppKit
import Darwin
import Foundation
import Metal
import SceneKit

struct Metrics {
    var cpuMs: Double
    var wallMs: Double
    var physMB: Double
    var peakMB: Double
    var maxRssMB: Double
}

func currentCPU() -> Double {
    var ru = rusage()
    getrusage(RUSAGE_SELF, &ru)
    let user = Double(ru.ru_utime.tv_sec) * 1000.0 + Double(ru.ru_utime.tv_usec) / 1000.0
    let sys = Double(ru.ru_stime.tv_sec) * 1000.0 + Double(ru.ru_stime.tv_usec) / 1000.0
    return user + sys
}

func currentMemory() -> (physMB: Double, peakMB: Double, maxRssMB: Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    var ru = rusage()
    getrusage(RUSAGE_SELF, &ru)
    let rss = Double(ru.ru_maxrss) / (1024.0 * 1024.0)
    if kr == KERN_SUCCESS {
        let phys = Double(info.phys_footprint) / (1024.0 * 1024.0)
        let peak = Double(info.ledger_phys_footprint_peak) / (1024.0 * 1024.0)
        return (phys, peak, rss)
    }
    return (0, 0, rss)
}

func measure<T>(_ label: String, _ block: () -> T) -> (T, Metrics) {
    let cpu0 = currentCPU()
    let wall0 = CACurrentMediaTime()
    let mem0 = currentMemory()
    let result = block()
    let cpu1 = currentCPU()
    let wall1 = CACurrentMediaTime()
    let mem1 = currentMemory()
    let m = Metrics(
        cpuMs: cpu1 - cpu0,
        wallMs: (wall1 - wall0) * 1000.0,
        physMB: mem1.physMB,
        peakMB: mem1.peakMB,
        maxRssMB: mem1.maxRssMB
    )
    let dPhys = mem1.physMB - mem0.physMB
    print(String(
        format: "BENCH %-26s cpu=%8.1fms wall=%8.1fms phys=%6.1fMB (d=%+6.1fMB) peak=%6.1fMB rss=%6.1fMB",
        (label as NSString).utf8String!, m.cpuMs, m.wallMs, m.physMB, dPhys, m.peakMB, m.maxRssMB
    ))
    return (result, m)
}

struct Hasher64 {
    var value: UInt64 = 14695981039346656037

    mutating func mix(_ bytes: UnsafeRawBufferPointer) {
        for b in bytes {
            value ^= UInt64(b)
            value = value &* 1099511628211
        }
    }

    mutating func mixData(_ data: Data) {
        data.withUnsafeBytes { mix($0) }
    }

    mutating func mixInt(_ v: Int) {
        var x = UInt64(bitPattern: Int64(v))
        withUnsafeBytes(of: &x) { mix($0) }
    }
}

struct SceneInventory {
    var nodes = 0
    var geometries = 0
    var vertices = 0
    var triangles = 0
    var vertexBytes = 0
    var indexBytes = 0
    var textureBytes = 0
    var textureDetails: [(desc: String, bytes: Int, hash: UInt64)] = []
    var geomHash: UInt64 = 0
    var texHash: UInt64 = 0
}

func hashImage(_ img: CGImage) -> (bytes: Int, desc: String, hash: UInt64) {
    let w = img.width
    let h = img.height
    let bpp = img.bitsPerPixel
    let bytes = w * h * max(1, bpp / 8)
    var h64 = Hasher64()
    h64.mixInt(w)
    h64.mixInt(h)
    if let data = img.dataProvider?.data as Data? {
        h64.mixData(data)
    }
    return (bytes, "\(w)x\(h)x\(bpp)b", h64.value)
}

func inspectScene(_ root: SCNNode, background: Any? = nil, environment: Any? = nil) -> SceneInventory {
    var inv = SceneInventory()
    var seenGeom = Set<ObjectIdentifier>()
    var seenSourceData = Set<Int>()
    var seenImg = Set<ObjectIdentifier>()
    var seenTex = Set<ObjectIdentifier>()
    var gh = Hasher64()
    var th = Hasher64()

    func recordContent(_ obj: Any?, _ tag: String) {
        guard let obj else { return }
        if CFGetTypeID(obj as CFTypeRef) == CGImage.typeID {
            let img = obj as! CGImage
            let id = ObjectIdentifier(img)
            if seenImg.insert(id).inserted {
                let info = hashImage(img)
                inv.textureBytes += info.bytes
                inv.textureDetails.append(("\(tag):CGImage:\(info.desc)", info.bytes, info.hash))
                th.mixInt(Int(truncatingIfNeeded: info.hash))
            }
        } else if let nsimg = obj as? NSImage {
            let id = ObjectIdentifier(nsimg)
            if seenImg.insert(id).inserted {
                let w = Int(nsimg.size.width)
                let h = Int(nsimg.size.height)
                let bytes = w * h * 4
                inv.textureBytes += bytes
                inv.textureDetails.append(("\(tag):NSImage:\(w)x\(h)", bytes, UInt64(w * 10000 + h)))
            }
        } else if let mtl = obj as? MTLTexture {
            let id = ObjectIdentifier(mtl as AnyObject)
            if seenTex.insert(id).inserted {
                let bpp: Int
                switch mtl.pixelFormat {
                case .rgba16Float: bpp = 8
                case .r8Unorm: bpp = 1
                case .rg11b10Float, .rgba8Unorm, .bgra8Unorm, .rgba8Unorm_srgb, .bgra8Unorm_srgb: bpp = 4
                default: bpp = 4
                }
                let faces = mtl.textureType == .typeCube ? 6 : mtl.arrayLength
                var bytes = 0
                var mw = mtl.width
                var mh = mtl.height
                for _ in 0..<mtl.mipmapLevelCount {
                    bytes += mw * mh * max(1, mtl.depth) * faces * bpp
                    mw = max(1, mw / 2)
                    mh = max(1, mh / 2)
                }
                inv.textureBytes += bytes
                inv.textureDetails.append(("\(tag):MTLTexture:\(mtl.width)x\(mtl.height)x\(faces)m\(mtl.mipmapLevelCount)f\(mtl.pixelFormat.rawValue)", bytes, UInt64(bytes)))
            }
        }
    }

    recordContent(background, "sky.bg")
    recordContent(environment, "sky.env")

    func visit(_ node: SCNNode) {
        inv.nodes += 1
        if let g = node.geometry {
            let gid = ObjectIdentifier(g)
            if seenGeom.insert(gid).inserted {
                inv.geometries += 1
                var maxVerts = 0
                for s in g.sources {
                    maxVerts = max(maxVerts, s.vectorCount)
                    let data = s.data
                    if !data.isEmpty {
                        let ptrHash = data.withUnsafeBytes { Int(bitPattern: $0.baseAddress) } ^ data.count
                        if seenSourceData.insert(ptrHash).inserted {
                            inv.vertexBytes += data.count
                        }
                        gh.mixData(data)
                    } else if s.semantic == .vertex {
                        inv.vertexBytes += s.vectorCount * s.dataStride
                    }
                    gh.mixInt(s.vectorCount)
                    gh.mixInt(s.componentsPerVector)
                }
                inv.vertices += maxVerts
                for e in g.elements {
                    inv.indexBytes += e.data.count
                    if e.primitiveType == .triangles {
                        inv.triangles += e.primitiveCount
                    }
                    gh.mixInt(e.primitiveCount)
                    gh.mixData(e.data)
                }
                for m in g.materials {
                    let prefix = node.name ?? "unnamed"
                    recordContent(m.diffuse.contents, "\(prefix).diff")
                    recordContent(m.normal.contents, "\(prefix).norm")
                    recordContent(m.roughness.contents, "\(prefix).rough")
                    recordContent(m.multiply.contents, "\(prefix).mult")
                    recordContent(m.metalness.contents, "\(prefix).metal")
                    recordContent(m.emission.contents, "\(prefix).emit")
                    if let dm = m.value(forKey: "detailMap") as? SCNMaterialProperty {
                        recordContent(dm.contents, "\(prefix).detail")
                    }
                }
            }
        }
        for c in node.childNodes { visit(c) }
    }
    visit(root)
    inv.geomHash = gh.value
    inv.texHash = th.value
    return inv
}

func makeOffscreenRenderer(_ scene: SCNScene, _ eye: SCNNode) -> (SCNRenderer, MTLCommandQueue, MTLTexture)? {
    guard let device = MTLCreateSystemDefaultDevice(),
          let queue = device.makeCommandQueue() else { return nil }
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    renderer.autoenablesDefaultLighting = false
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1280, height: 800, mipmapped: false)
    desc.usage = [.renderTarget, .shaderRead]
    desc.storageMode = .private
    guard let color = device.makeTexture(descriptor: desc) else { return nil }
    return (renderer, queue, color)
}

func renderFrame(_ renderer: SCNRenderer, _ queue: MTLCommandQueue, _ color: MTLTexture, at time: Double) {
    guard let cb = queue.makeCommandBuffer() else { return }
    let rp = MTLRenderPassDescriptor()
    rp.colorAttachments[0].texture = color
    rp.colorAttachments[0].loadAction = .clear
    rp.colorAttachments[0].storeAction = .store
    rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    let vp = CGRect(x: 0, y: 0, width: color.width, height: color.height)
    renderer.render(atTime: time, viewport: vp, commandBuffer: cb, passDescriptor: rp)
    cb.commit()
    cb.waitUntilCompleted()
}

func runLongSiege(_ field: Field, _ renderer: SCNRenderer, _ queue: MTLCommandQueue, _ color: MTLTexture) {
    print("=== LONG RUN (60 MIN SIEGE MEMORY GROWTH) ===")
    var battle = Battle(attacker: true)
    field.reset(battle)
    let m0 = currentMemory()
    print(String(format: "LONGRUN min=%2d phys=%6.1fMB peak=%6.1fMB", 0, m0.physMB, m0.peakMB))
    var simTime = 0.0
    for minute in 1...60 {
        autoreleasepool {
            if battle.winner != nil {
                battle = Battle(attacker: true)
                field.reset(battle)
            }
            for stepIdx in 0..<60 {
                battle.step(1.0)
                simTime += 1.0
                if stepIdx % 10 == 0 {
                    field.sync(battle, Set([0, 1, 2]), simTime)
                    field.weather(simTime)
                }
            }
            let x = Double((minute % 5) - 2) * 15.0
            let z = Double((minute % 3) * 15)
            field.engines.launch(attacker: true, target: SCNVector3(x, 0, z), time: simTime)
            field.collapse.hit(index: minute % 8, x: x, y: 3, z: 2, destroyed: false, time: simTime)
            field.grass.scar(x: x, z: z, radius: 3.5)
            field.focusX = x * 0.5
            field.focusZ = 15.0 + Double(minute % 10)
            field.distance = (minute % 2 == 0) ? 18.0 : 115.0
            field.aim()
            field.weather(simTime + 0.05)
            field.sync(battle, Set([0, 1, 2]), simTime + 0.05)
            renderFrame(renderer, queue, color, at: simTime + 0.05)
        }
        if minute % 5 == 0 {
            let m = currentMemory()
            print(String(format: "LONGRUN min=%2d phys=%6.1fMB (d=%+5.1fMB) peak=%6.1fMB", minute, m.physMB, m.physMB - m0.physMB, m.peakMB))
        }
    }
}

@main
struct LaunchBench {
    static func main() {
        setbuf(stdout, nil)
        let mode = CommandLine.arguments.dropFirst().first ?? "all"
        let _ = NSApplication.shared

        if mode == "components" || mode == "all" {
            print("=== COMPONENT BREAKDOWN ===")
            let (_, _) = measure("armies(6)") {
                let nodes = (0..<6).map { makeArmy(attacker: $0 < 3, kind: $0 % 3) }
                let parent = SCNNode()
                for n in nodes { parent.addChildNode(n) }
                let inv = inspectScene(parent)
                print(String(format: "  INFO armies verts=%d tris=%d vb=%.2fMB ib=%.2fMB ghash=%016llx", inv.vertices, inv.triangles, Double(inv.vertexBytes)/1048576, Double(inv.indexBytes)/1048576, inv.geomHash))
            }
            let (_, _) = measure("makeValley") {
                let n = makeValley()
                let inv = inspectScene(n)
                print(String(format: "  INFO valley verts=%d tris=%d vb=%.2fMB ib=%.2fMB tex=%.2fMB ghash=%016llx thash=%016llx", inv.vertices, inv.triangles, Double(inv.vertexBytes)/1048576, Double(inv.indexBytes)/1048576, Double(inv.textureBytes)/1048576, inv.geomHash, inv.texHash))
            }
            let (_, _) = measure("makeHighlands") {
                let n = makeHighlands()
                let inv = inspectScene(n)
                print(String(format: "  INFO highlands verts=%d tris=%d vb=%.2fMB ib=%.2fMB ghash=%016llx", inv.vertices, inv.triangles, Double(inv.vertexBytes)/1048576, Double(inv.indexBytes)/1048576, inv.geomHash))
            }
            let (_, _) = measure("makeCitadel") {
                let n = makeCitadel()
                let inv = inspectScene(n)
                print(String(format: "  INFO citadel verts=%d tris=%d vb=%.2fMB ib=%.2fMB tex=%.2fMB ghash=%016llx thash=%016llx", inv.vertices, inv.triangles, Double(inv.vertexBytes)/1048576, Double(inv.indexBytes)/1048576, Double(inv.textureBytes)/1048576, inv.geomHash, inv.texHash))
            }
            let (_, _) = measure("lightValley") {
                let s = SCNScene()
                lightValley(s)
                let inv = inspectScene(s.rootNode, background: s.background.contents, environment: s.lightingEnvironment.contents)
                print(String(format: "  INFO sky tex=%.2fMB", Double(inv.textureBytes)/1048576))
            }
            let (_, _) = measure("SiegeGates") {
                let r = SCNNode()
                let g = SiegeGates(root: r)
                let inv = inspectScene(r)
                print(String(format: "  INFO gates verts=%d tris=%d tex=%.2fMB thash=%016llx", inv.vertices, inv.triangles, Double(inv.textureBytes)/1048576, inv.texHash))
                _ = g
            }
            let (_, _) = measure("Atmosphere") {
                let r = SCNNode()
                let a = Atmosphere(root: r)
                _ = a
            }
            let (_, _) = measure("Storm") {
                let s = SCNScene()
                let eye = SCNNode()
                let st = Storm(scene: s, eye: eye)
                let inv = inspectScene(s.rootNode)
                print(String(format: "  INFO storm verts=%d tris=%d vb=%.2fMB", inv.vertices, inv.triangles, Double(inv.vertexBytes)/1048576))
                _ = st
            }
            let (_, _) = measure("Understory") {
                let r = SCNNode()
                let u = Understory(root: r)
                _ = u
            }
            let (_, _) = measure("Beacons") {
                let s = SCNScene()
                let b = Beacons(s)
                _ = b
            }
            let (_, _) = measure("Engines") {
                let r = SCNNode()
                let e = Engines(root: r)
                let inv = inspectScene(r)
                print(String(format: "  INFO engines verts=%d tris=%d tex=%.2fMB thash=%016llx", inv.vertices, inv.triangles, Double(inv.textureBytes)/1048576, inv.texHash))
                _ = e
            }
            let (_, _) = measure("Collapse") {
                let r = SCNNode()
                let c = Collapse(root: r)
                _ = c
            }
            let (_, _) = measure("Volleys") {
                let r = SCNNode()
                let v = Volleys(r)
                _ = v
            }
        }

        if mode == "field" || mode == "field-prep" || mode == "longrun" || mode == "all" {
            print("=== FULL FIELD LAUNCH & HITCHES (\(mode)) ===")
            let (field, _) = measure("Field.init") {
                Field(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), options: nil)
            }
            let (_, _) = measure("Field.setup") {
                field.setup()
            }
            let battle = Battle(attacker: true)
            let (_, _) = measure("Field.reset(first)") {
                field.reset(battle)
            }

            let inv = inspectScene(field.world.rootNode, background: field.world.background.contents, environment: field.world.lightingEnvironment.contents)
            print(String(
                format: "SCENE nodes=%d geoms=%d verts=%d tris=%d vb=%.2fMB ib=%.2fMB tex=%.2fMB ghash=%016llx thash=%016llx",
                inv.nodes, inv.geometries, inv.vertices, inv.triangles,
                Double(inv.vertexBytes)/1048576, Double(inv.indexBytes)/1048576,
                Double(inv.textureBytes)/1048576, inv.geomHash, inv.texHash
            ))
            for t in inv.textureDetails.sorted(by: { $0.bytes > $1.bytes }) {
                print(String(format: "  TEX %-44s %7.2fMB hash=%016llx", (t.desc as NSString).utf8String!, Double(t.bytes)/1048576, t.hash))
            }

            if let (renderer, queue, color) = makeOffscreenRenderer(field.world, field.eye) {
                if mode == "field-prep" || mode == "longrun" {
                    let (_, _) = measure("SCNRenderer.prepare") {
                        #if LAUNCH_OPT
                        field.prepareShaders(renderer)
                        #else
                        renderer.prepare(field.world, shouldAbortBlock: nil)
                        #endif
                    }
                }
                let (_, _) = measure("render.frame0") {
                    renderFrame(renderer, queue, color, at: 0.0)
                }
                let (_, _) = measure("render.frame1") {
                    renderFrame(renderer, queue, color, at: 1.0 / 60.0)
                }
                if mode == "longrun" {
                    runLongSiege(field, renderer, queue, color)
                } else {
                    let (_, _) = measure("render.steady10") {
                        for i in 2..<12 {
                            renderFrame(renderer, queue, color, at: Double(i) / 60.0)
                        }
                    }

                    let (_, _) = measure("battle.advance34s") {
                        battle.step(34)
                    }
                    let (_, _) = measure("sync.midbattle.first") {
                        field.sync(battle, Set([0, 1, 2]), 34.0)
                    }
                    let (_, _) = measure("collapse.wall") {
                        field.collapse.hit(index: 0, x: -15, y: 3, z: 2, destroyed: true, time: 34.0)
                    }
                    let (_, _) = measure("collapse.tower") {
                        field.collapse.hit(index: 2, x: -36.65, y: 4, z: 2.5, destroyed: true, time: 34.1)
                    }
                    let (_, _) = measure("engines.launch") {
                        field.engines.launch(attacker: true, target: SCNVector3(-15, 0, 0), time: 34.2)
                    }
                    let (_, _) = measure("render.postCollapse0") {
                        renderFrame(renderer, queue, color, at: 34.25)
                    }
                    let (_, _) = measure("render.postCollapse1") {
                        renderFrame(renderer, queue, color, at: 34.3)
                    }
                    let (_, _) = measure("sync+render.60frames") {
                        var t = 34.3
                        for _ in 0..<60 {
                            battle.step(1.0 / 60.0)
                            t += 1.0 / 60.0
                            field.sync(battle, Set([0, 1, 2]), t)
                            field.weather(t)
                            renderFrame(renderer, queue, color, at: t)
                        }
                    }
                    field.distance = 16
                    field.focusX = 0
                    field.focusZ = 20
                    field.aim()
                    let (_, _) = measure("understory.zoomed10") {
                        var t = 36.0
                        for _ in 0..<10 {
                            t += 0.05
                            field.weather(t)
                            Thread.sleep(forTimeInterval: 0.02)
                        }
                        renderFrame(renderer, queue, color, at: t)
                    }
                }
            }
            let finalMem = currentMemory()
            print(String(format: "FINAL phys=%.1fMB peak=%.1fMB rss=%.1fMB", finalMem.physMB, finalMem.peakMB, finalMem.maxRssMB))
        }
    }
}
