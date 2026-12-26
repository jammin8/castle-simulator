import Metal
import SceneKit
import AppKit
import simd

@main
struct FormDrawCheck {
    static let wide = 2842, high = 1727, pictures = 720

    static func look(_ eye: SIMD3<Float>, _ at: SIMD3<Float>, _ lens: Float) -> FormView {
        let f = simd_normalize(at - eye), r = simd_normalize(simd_cross(f, SIMD3(0, 1, 0))), u = simd_cross(r, f), ty = tan(lens * 0.5 * .pi / 180)
        return FormView(eye: eye, forward: f, right: r, up: u, tanX: ty * Float(wide) / Float(high), tanY: ty, height: Float(high), near: 0.1, far: 4000)
    }

    static func stage(_ root: SCNNode, _ device: MTLDevice, shadows: Bool) -> (SCNRenderer, SCNNode) {
        let scene = SCNScene(), eye = SCNNode(), moon = SCNNode(), sky = SCNNode()
        scene.rootNode.addChildNode(root)
        eye.camera = SCNCamera(); eye.camera!.zNear = 0.1; eye.camera!.zFar = 4000; eye.camera!.projectionDirection = .vertical
        moon.light = SCNLight(); moon.light!.type = .directional; moon.light!.intensity = 1800
        moon.simdLook(at: -simd_normalize(SIMD3(-0.80, 0.50, 0.33)), up: [0, 1, 0], localFront: [0, 0, -1])
        sky.light = SCNLight(); sky.light!.type = .ambient; sky.light!.intensity = 350
        let l = moon.light!
        l.castsShadow = shadows; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 2048, height: 2048); l.shadowCascadeCount = 3; l.shadowCascadeSplittingFactor = 0.55
        l.maximumShadowDistance = 340; l.automaticallyAdjustsShadowProjection = true; l.shadowSampleCount = 16; l.shadowRadius = 6; l.shadowBias = 1; l.shadowColor = NSColor.black
        for n in [eye, moon, sky] { scene.rootNode.addChildNode(n) }
        scene.background.contents = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
        let r = SCNRenderer(device: device, options: nil)
        r.scene = scene; r.pointOfView = eye; r.autoenablesDefaultLighting = false
        return (r, eye)
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count > 2 else { print("formdrawcheck <world.form> <folder> [times]"); exit(64) }
        let world = try FormWorld(path: args[1]), device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
        func target(_ f: MTLPixelFormat, _ use: MTLTextureUsage) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: wide, height: high, mipmapped: false)
            d.usage = use; d.storageMode = f == .depth32Float ? .private : .shared
            return device.makeTexture(descriptor: d)!
        }
        let colour = target(.rgba8Unorm_srgb, [.renderTarget, .shaderRead]), dark = target(.depth32Float, .renderTarget)
        let started = DispatchTime.now().uptimeNanoseconds
        let clay = SCNMaterial(); clay.lightingModel = .physicallyBased; clay.diffuse.contents = NSColor(white: 0.62, alpha: 1); clay.roughness.contents = 0.95; clay.metalness.contents = 0.0
        let bare = clay.copy() as! SCNMaterial
        guard let one = FormDraw(world, queue, skin: clay) else { print("no renderer"); exit(1) }
        print(String(format: "start %.1f ms", Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6))
        let timed = args.contains("times") || args.contains("late") || args.contains("shade") || args.contains("shadows") || args.contains("read") || args.contains("bow") || args.contains("fall") || args.contains("sight")
        let (mine, eye) = stage(one.root, device, shadows: timed)
        one.watch(eye.camera)
        func put(_ e: SCNNode, _ from: SIMD3<Float>, _ to: SIMD3<Float>, _ lens: Float) { e.simdPosition = from; e.simdLook(at: to, up: [0, 1, 0], localFront: [0, 0, -1]); e.camera!.fieldOfView = CGFloat(lens) }
        func draw(_ r: SCNRenderer) -> MTLCommandBuffer {
            let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = colour; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1); p.colorAttachments[0].storeAction = .store
            p.depthAttachment.texture = dark; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .dontCare; p.depthAttachment.clearDepth = r.usesReverseZ ? 0 : 1
            r.render(atTime: 1, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
            return c
        }
        func pixels(_ name: String?) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: wide * high * 4)
            colour.getBytes(&out, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
            if let name {
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: wide * 4, bitsPerPixel: 32)!
                memcpy(rep.bitmapData!, out, out.count)
                try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2] + "/" + name + ".png"))
            }
            return out
        }
        func height(_ x: Float, _ z: Float) -> Float { world.surface(x, z).height }
        func drawn(_ p: [UInt8]) -> Double { var n = 0; for i in stride(from: 0, to: p.count, by: 4) where !(p[i] > 240 && p[i + 1] < 15 && p[i + 2] > 240) { n += 1 }; return Double(n) * 4 / Double(p.count) }
        let spots: [(String, SIMD3<Float>, SIMD3<Float>, Float)] = [
            ("overview", SIMD3(-150, 125, 150), SIMD3(0, 11, -45), 36), ("meadow", SIMD3(4, height(4, 150) + 1.7, 150), SIMD3(0, 24, -60), 40),
            ("high", SIMD3(240, 760, 1270), SIMD3(0, 10, -40), 48), ("ward", SIMD3(0, height(0, -30) + 9, -30), SIMD3(12, height(0, -30), -60), 60), ("east", SIMD3(90, 60, 20), SIMD3(0, 10, -40), 30),
        ]
        if args.contains("slots") {
            for (name, from, to, lens) in spots { for k in 0..<4 {
                put(eye, from, to, lens); one.settle(look(from, to, lens)); SCNTransaction.flush()
                let c = draw(mine); c.commit(); c.waitUntilCompleted()
                let p = pixels(nil), lit = stride(from: 0, to: p.count, by: 4).reduce(0) { $0 + (p[$1] > 0 ? 1 : 0) }
                print("\(name) \(k) slot \(one.tally.slot): \(lit) pixels lit, \(one.tally.triangles) triangles")
            } }
            return
        }
        if !timed {
            guard let many = WorldForm(world) else { exit(1) }
            many.choice = one.choice
            let (theirs, other) = stage(many.root, device, shadows: false)
            for (name, from, to, lens) in spots {
                let view = look(from, to, lens)
                put(eye, from, to, lens); put(other, from, to, lens)
                one.settle(view); many.settle(view); SCNTransaction.flush()
                func shot(_ r: SCNRenderer, _ n: String) -> [UInt8] { for _ in 0..<2 { let c = draw(r); c.commit(); c.waitUntilCompleted(); if let e = c.error { print("fault \(e)") } }; return pixels(n) }
                let a = shot(mine, name + " one"), b = shot(theirs, name + " many")
                var off = 0, worst = 0
                for i in stride(from: 0, to: a.count, by: 4) { let d = (0..<3).map { abs(Int(a[i + $0]) - Int(b[i + $0])) }.max()!; if d > 8 { off += 1 }; worst = max(worst, d) }
                let same = zip(one.levels, many.levels).reduce(0) { $0 + ($1.0 == $1.1 ? 1 : 0) }
                print("\(name): \(one.tally.triangles) triangles in one draw, \(many.count(view).triangles) in \(many.count(view).draws); levels equal \(same) of \(world.tiles.count); pixels off by more than 8: \(off), worst \(worst); lists cut \(one.tally.cut)")
            }
            let view = look(spots[0].1, spots[0].2, spots[0].3), all = world.index.pieces.indices.max { a, b in world.tiles.reduce(0) { $0 + ($1.levels[0]?.ranges.filter { $0[0] == a }.count ?? 0) } < world.tiles.reduce(0) { $0 + ($1.levels[0]?.ranges.filter { $0[0] == b }.count ?? 0) } }!
            put(eye, spots[0].1, spots[0].2, spots[0].3); one.settle(view); let whole = one.tally.triangles
            one.setPiece(all, hidden: true); one.settle(view); let less = one.tally.triangles
            one.setPiece(all, hidden: false); one.settle(view)
            print("piece \(world.index.pieces[all]) hidden: \(whole) then \(less) then \(one.tally.triangles)")
            return
        }
        let stops: [(Float, SIMD3<Float>, SIMD3<Float>)] = [(0, SIMD3(240, 760, 1270), SIMD3(0, 10, -40)), (0.35, SIMD3(130, 260, 480), SIMD3(0, 12, -40)), (0.6, SIMD3(40, 40, 130), SIMD3(0, 12, -30)), (0.8, SIMD3(4, height(4, 34) + 5, 34), SIMD3(0, 12, -30)), (1, SIMD3(-20, 40, -20), SIMD3(0, 20, -80))]
        var chip = [Double](repeating: 0, count: pictures), main = chip, choose = chip, tris = [Int](repeating: 0, count: pictures)
        let gate = DispatchSemaphore(value: 3), lock = NSLock()
        func way(_ i: Int) -> (SIMD3<Float>, SIMD3<Float>) {
            let t = Float(i) / Float(pictures - 1), k = min(stops.count - 2, stops.lastIndex { $0.0 <= t }!), a = stops[k], b = stops[k + 1], u = simd_smoothstep(0, 1, (t - a.0) / (b.0 - a.0))
            return (simd_mix(a.1, b.1, SIMD3(repeating: u)), simd_mix(a.2, b.2, SIMD3(repeating: u)))
        }
        let count = try device.makeComputePipelineState(function: device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        kernel void count(texture2d<float> t [[texture(0)]], device atomic_uint* n [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
            float3 c = t.read(at * 4).rgb;
            if (min(c.r, c.b) - c.g < 0.25) { atomic_fetch_add_explicit(n, 1, memory_order_relaxed); }
        }
        """, options: nil).makeFunction(name: "count")!)
        let spots60 = device.makeBuffer(length: pictures * 4, options: .storageModeShared)!
        memset(spots60.contents(), 0, pictures * 4)
        func cover(_ i: Int) {
            guard let c = queue.makeCommandBuffer(), let e = c.makeComputeCommandEncoder() else { return }
            e.setComputePipelineState(count); e.setTexture(colour, index: 0); e.setBuffer(spots60, offset: i * 4, index: 0)
            e.dispatchThreads(MTLSize(width: wide / 4, height: high / 4, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.endEncoding(); c.commit()
        }
        func share(_ i: Int) -> Double { Double(spots60.contents().load(fromByteOffset: i * 4, as: UInt32.self)) / Double((wide / 4) * (high / 4)) }
        if args.contains("shadows") {
            guard let many = WorldForm(world) else { exit(1) }
            many.choice = one.choice
            let (theirs, other) = stage(many.root, device, shadows: true)
            for (name, from, to, lens) in spots {
                let view = look(from, to, lens)
                put(eye, from, to, lens); put(other, from, to, lens)
                one.settle(view); many.settle(view); SCNTransaction.flush()
                func shot(_ r: SCNRenderer, _ n: String) -> ([UInt8], Double) { var t = [Double](); for _ in 0..<6 { let c = draw(r); c.commit(); c.waitUntilCompleted(); t.append((c.gpuEndTime - c.gpuStartTime) * 1000) }; return (pixels(n), t.sorted()[2]) }
                let a = shot(mine, name + " shadow one"), b = shot(theirs, name + " shadow many")
                var off = 0
                for i in stride(from: 0, to: a.0.count, by: 4) where (0..<3).contains(where: { abs(Int(a.0[i + $0]) - Int(b.0[i + $0])) > 24 }) { off += 1 }
                print(String(format: "%@: one %.2f ms, many %.2f ms, %.2f %% of the pixels differ by more than 24", name, a.1, b.1, 100 * Double(off) / Double(wide * high)))
            }
            return
        }
        if args.contains("fall") {
            let more: [(String, SIMD3<Float>, SIMD3<Float>, Float)] = spots + [("gate", SIMD3(10, 8, 26), SIMD3(0, 3, 2), 48), ("edge", SIMD3(170, 320, 370), SIMD3(0, 10, -20), 48), ("field", SIMD3(20, height(20, 110) + 6, 110), SIMD3(-10, 6, 0), 48), ("west", SIMD3(60, 40, 60), SIMD3(-80, 10, -40), 48)]
            for (name, from, to, lens) in more where !args.contains("wide") || ["edge", "overview"].contains(name) {
                put(eye, from, to, lens)
                func shot(_ reach: Float, _ n: String?) -> ([UInt8], Int, Int) {
                    one.shadeReach = reach
                    one.settle(look(from, to, lens)); SCNTransaction.flush()
                    for _ in 0..<2 { let c = draw(mine); c.commit(); c.waitUntilCompleted() }
                    return (pixels(n), one.tally.casters, one.tally.cut)
                }
                let tries: [Float] = args.contains("wide") ? [340, 480, 560] : [340, 480], b = shot(9000, nil), none = shot(0, nil)
                func gap(_ x: [UInt8], _ y: [UInt8]) -> Double { var n = 0; for i in stride(from: 0, to: x.count, by: 4) where abs(Int(x[i + 1]) - Int(y[i + 1])) > 8 { n += 1 }; return 100 * Double(n) / Double(wide * high) }
                for t in tries { let a = shot(t, t == 340 ? name + " fall" : nil); print(String(format: "%@ %.0f m: casters %dk against %dk with everything that could reach, lists cut %d %d; pixels that differ %.4f %%, without any casters %.1f %%", name, t, a.1 / 1000, b.1 / 1000, a.2, b.2, gap(a.0, b.0), gap(b.0, none.0))) }
            }
            return
        }
        #if BOW
        if args.contains("bow") {
            let near: [(String, SIMD3<Float>, SIMD3<Float>, Float)] = [("tower", SIMD3(-60, height(-60, 40) + 6, 40), SIMD3(-22, height(-22, 0) + 9, 0), 40), ("ward", SIMD3(0, height(0, -30) + 9, -30), SIMD3(12, height(0, -30), -60), 60), ("overview", SIMD3(-150, 125, 150), SIMD3(0, 11, -45), 36), ("meadow", SIMD3(4, height(4, 150) + 1.7, 150), SIMD3(0, 24, -60), 40)]
            var stages: [(Float, FormDraw, SCNRenderer, SCNNode)] = []
            for lift in [Float(0), 1.5, 3] {
                MoonRead.lift = lift
                let twin = FormDraw(world, queue, skin: bare.copy() as! SCNMaterial)!
                twin.choice = one.choice
                let (r, e) = stage(twin.root, device, shadows: true)
                twin.watch(e.camera)
                twin.root.enumerateHierarchy { n, _ in for m in n.geometry?.materials ?? [] { var parts = m.shaderModifiers ?? [:]; parts[.surface] = MoonRead.merge(parts[.surface] ?? ""); m.shaderModifiers = parts } }
                stages.append((lift, twin, r, e))
            }
            for (name, from, to, lens) in near {
                var base: [UInt8] = []
                for (lift, twin, r, e) in stages {
                    put(e, from, to, lens); twin.settle(look(from, to, lens)); SCNTransaction.flush()
                    for _ in 0..<2 { let c = draw(r); c.commit(); c.waitUntilCompleted() }
                    let p = pixels("bow-\(name)-\(lift)")
                    let seen = drawn(p)
                    guard seen > 0.6 else { print(String(format: "bow %@ lift %.1f points: only %.0f %% of the picture is drawn, this says nothing", name, lift, seen * 100)); exit(2) }
                    if base.isEmpty { base = p; continue }
                    var up = 0, down = 0
                    for i in stride(from: 0, to: p.count, by: 4) { let d = Int(p[i + 1]) - Int(base[i + 1]); if d > 25 { up += 1 }; if d < -25 { down += 1 } }
                    print(String(format: "bow %@ lift %.1f points: brighter %.3f %%, darker %.3f %%", name, lift, Double(up) * 400 / Double(p.count), Double(down) * 400 / Double(p.count)))
                }
            }
            return
        }
        #endif
        #if MOONREAD
        if args.contains("read") {
            let twin = FormDraw(world, queue, skin: bare.copy() as! SCNMaterial)!
            twin.choice = one.choice
            let (ours, third) = stage(twin.root, device, shadows: true)
            twin.watch(third.camera)
            let moons = [mine, ours].map { r in r.scene!.rootNode.childNodes.compactMap(\.light).first { $0.type == .directional }! }
            twin.root.enumerateHierarchy { n, _ in for m in n.geometry?.materials ?? [] { var parts = m.shaderModifiers ?? [:]; parts[.surface] = MoonRead.merge(parts[.surface] ?? ""); m.shaderModifiers = parts } }
            var found = [String: [Double]](), first = [UInt8]()
            for _ in 0..<3 { for (name, from, to, lens) in spots {
                let view = look(from, to, lens)
                put(eye, from, to, lens); put(third, from, to, lens); one.settle(view); twin.settle(view)
                for (way, r, on) in [("SceneKit's reading", mine, true), ("my reading", ours, true), ("no moon shadow", mine, false)] {
                    moons[0].castsShadow = on
                    SCNTransaction.flush()
                    for k in 0..<9 { let c = draw(r); c.commit(); c.waitUntilCompleted(); if k > 2 { found[name + "|" + way, default: []].append((c.gpuEndTime - c.gpuStartTime) * 1000) } }
                    guard found[name + "|" + way]!.count == 6 else { continue }
                    let p = pixels("read-\(name)-\(way.replacingOccurrences(of: " ", with: "-"))"), seen = drawn(p)
                    if seen < 0.6 { print(String(format: "read %@, %@: only %.0f %% of the picture is drawn, its time says nothing", name, way, seen * 100)) }
                    if r === ours { var off = 0; for i in stride(from: 0, to: p.count, by: 4) where abs(Int(p[i + 1]) - Int(first[i + 1])) > 25 { off += 1 }; print(String(format: "read %@: %.3f %% of the pixels differ by more than 25 from SceneKit's reading", name, 400 * Double(off) / Double(p.count))) } else if on { first = p }
                }
            } }
            for (name, _, _, _) in spots { print(name.padding(toLength: 10, withPad: " ", startingAt: 0) + ["SceneKit's reading", "my reading", "no moon shadow"].map { let v = found[name + "|" + $0]!.sorted(); return String(format: "%@ %.2f", $0, v[v.count / 2]) }.joined(separator: " | ")) }
            return
        }
        #endif
        if args.contains("sight") {
            let steps: [Float] = [1, 1.25, 1.5, 1.64]
            var found = [String: [Double]](), tris = [String: (Int, Int)](), first = [String: [UInt8]](), told = [String: String]()
            for round in 0..<3 { for (name, from, to, lens) in spots { for e in steps {
                let key = "\(name)|\(e)"
                one.choice.pixelError = e
                put(eye, from, to, lens); one.settle(look(from, to, lens)); SCNTransaction.flush()
                for k in 0..<9 { let c = draw(mine); c.commit(); c.waitUntilCompleted(); if k > 2 { found[key, default: []].append((c.gpuEndTime - c.gpuStartTime) * 1000) } }
                tris[key] = (one.tally.triangles, one.tally.casters)
                guard round == 0 else { continue }
                let p = pixels("sight-\(name)-\(e)")
                guard drawn(p) > 0.6 || name == "high" else { print("sight \(name): empty picture"); exit(2) }
                guard let b = first[name] else { first[name] = p; continue }
                var off = 0; for i in stride(from: 0, to: p.count, by: 4) where abs(Int(p[i + 1]) - Int(b[i + 1])) > 25 { off += 1 }
                told[key] = String(format: ", %.2f %% of the pixels differ by more than 25", 400 * Double(off) / Double(p.count))
            } } }
            for (name, _, _, _) in spots { for e in steps { let v = found["\(name)|\(e)"]!.sorted(), t = tris["\(name)|\(e)"]!; print(String(format: "sight %@ %.2f pixels: %.2f ms (%.2f to %.2f), %dk triangles, %dk casters", name, e, v[v.count / 2], v[0], v[v.count - 1], t.0 / 1000, t.1 / 1000) + (told["\(name)|\(e)"] ?? "")) } }
            return
        }
        if args.contains("shade") {
            let ways: [(String, Float, Int)] = [("none", 0, 2), ("340 m, 2 coarser", 340, 2), ("340 m, same", 340, 0), ("340 m, 3 coarser", 340, 3), ("150 m, 2 coarser", 150, 2), ("60 m, 2 coarser", 60, 2)]
            var found = [String: [Double]](), casters = [String: Int]()
            for _ in 0..<3 { for (name, from, to, lens) in spots { for (way, reach, step) in ways {
                (one.shadeReach, one.shadeStep) = (reach, step)
                put(eye, from, to, lens); one.settle(look(from, to, lens)); SCNTransaction.flush()
                for k in 0..<9 { let c = draw(mine); c.commit(); c.waitUntilCompleted(); if k > 1 { found[name + "|" + way, default: []].append((c.gpuEndTime - c.gpuStartTime) * 1000) } }
                casters[name + "|" + way] = one.tally.casters
            } } }
            for (name, _, _, _) in spots { print(name.padding(toLength: 10, withPad: " ", startingAt: 0) + ways.map { let v = found[name + "|" + $0.0]!.sorted(); return String(format: "%@: %.2f ms, %dk casters", $0.0, v[v.count / 2], casters[name + "|" + $0.0]! / 1000) }.joined(separator: " | ")) }
            return
        }
        if args.contains("late") {
            var most = (0, 0), reach: Float = 0, open = 0, looked = 0, least = (1.0, 0), changed = 0
            var last = [Int](), single = [Int: Float]()
            func off(_ a: [UInt8], _ b: [UInt8]) -> Int { stride(from: 0, to: a.count, by: 4).reduce(0) { n, i in n + ((0..<3).contains { abs(Int(a[i + $0]) - Int(b[i + $0])) > 8 } ? 1 : 0) } }
            func step(_ from: SIMD3<Float>, _ to: SIMD3<Float>) { put(eye, from, to, 48); one.update(look(from, to, 48)); SCNTransaction.flush() }
            func shoot() -> [UInt8] { let c = draw(mine); c.commit(); c.waitUntilCompleted(); return pixels(nil) }
            for i in 0..<pictures {
                let (from, to) = way(i), view = look(from, to, 48)
                if i == 0 { put(eye, from, to, 48); one.settle(view); last = one.levels }
                step(from, to)
                usleep(6000)
                if i % 15 == 0 {
                    let late = one.levels, a = shoot()
                    cover(i)
                    let free = max(FormChoice.floor, view.pixels * view.bias / one.choice.pixelError)
                    for t in late.indices where view.sees(one.boxes[t].0, one.boxes[t].1) {
                        let far = max(view.distance(one.boxes[t].0, one.boxes[t].1), 0.1), px = world.index.errors[late[t]] * view.pixels / far
                        let finest = world.tiles[t].levels.firstIndex { $0 != nil }! >= late[t]
                        if finest { if px > 1.65 && single[t] == nil { single[t] = px; print("  tile \(t) has nothing finer than level \(late[t]): \((world.tiles[t].levels[late[t]]?.indexCount ?? 0) / 3) triangles, from \(one.boxes[t].0) to \(one.boxes[t].1), \(px) pixels if its error is the full \(world.index.errors[late[t]]) m") }; continue }
                        if px > 2 && px > reach { print(String(format: "  picture %d tile %d level %d of %d, %.1f m away, error %.3f m, %.2f pixels, budget share %.2f", i, t, late[t], world.depth, far, world.index.errors[late[t]], px, one.share)) }
                    }
                    for t in late.indices where view.sees(one.boxes[t].0, one.boxes[t].1) && world.tiles[t].levels.firstIndex(where: { $0 != nil })! < late[t] { reach = max(reach, world.index.errors[late[t]] * view.pixels / max(view.distance(one.boxes[t].0, one.boxes[t].1), 0.1)) }
                    _ = free
                    let r = world.cracks(late, eye: from, scale: view.pixels); open += r.open; looked += 1
                    one.settle(view); let b = shoot(), n = off(a, b)
                    if n > most.0 { most = (n, i) }
                    let c = share(i); if c < least.0 { least = (c, i) }
                    guard c >= 0.6 else { print("picture \(i): only \(Int(c * 100)) % covered"); exit(2) }
                }
                changed += zip(last, one.levels).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }; last = one.levels
            }
            print(String(format: "%d places: least covered %.0f %% at %d; level changes %d; coarsest shown tile off by %.2f pixels; open edges %d; late picture against settled one, most pixels off by more than 8: %d at %d", looked, least.0 * 100, least.1, changed, reach, open, most.0, most.1))
            var turned = (0, 0)
            let stand = SIMD3<Float>(4, height(4, 34) + 1.7, 34)
            func toward(_ i: Int) -> SIMD3<Float> { let a = Float(i) * 3 * .pi / 180; return stand + SIMD3(sin(a), 0, -cos(a)) }
            put(eye, stand, toward(0), 48); one.settle(look(stand, toward(0), 48))
            for i in 1...120 {
                step(stand, toward(i)); usleep(6000)
                if i % 8 == 0 { let a = shoot(); one.settle(look(stand, toward(i), 48)); let n = off(a, shoot()); if n > turned.0 { turned = (n, i) } }
            }
            print("turning 180 degrees a second: most pixels off by more than 8: \(turned.0) of \(wide * high) at \(turned.1)")
            return
        }
        for round in 0..<2 {
            for i in 0..<pictures where round == 1 || i % 40 == 0 {
                let (from, to) = way(i), view = look(from, to, 48)
                gate.wait()
                if i == 0 { one.settle(view) }
                put(eye, from, to, 48); one.update(view); SCNTransaction.flush()
                (main[i], choose[i], tris[i]) = (one.tally.main, one.tally.choosing, one.tally.triangles)
                let c = draw(mine)
                c.addCompletedHandler { b in lock.withLock { chip[i] = (b.gpuEndTime - b.gpuStartTime) * 1000 }; gate.signal() }
                c.commit()
                if round == 1 { cover(i) }
            }
            for _ in 0..<3 { gate.wait() }
            for _ in 0..<3 { gate.signal() }
        }
        if let last = queue.makeCommandBuffer() { last.commit(); last.waitUntilCompleted() }
        let least = (0..<pictures).min { share($0) < share($1) }!
        guard share(least) >= 0.6 else { print("picture \(least): only \(Int(share(least) * 100)) % covered by the world"); exit(2) }
        print("least covered picture \(least): \(Int(share(least) * 100)) %")
        func line(_ n: String, _ v: [Double]) { let s = v.sorted(); print(String(format: "%@ ms middle %.2f, 95 of 100 %.2f, longest %.2f at %d, then %.2f", n, s[s.count / 2], s[s.count * 95 / 100], s.last!, v.firstIndex(of: s.last!)!, s[s.count - 2])) }
        line("chip", chip); line("main thread", main); line("choosing, on its own thread", choose)
        print("triangles middle \(tris.sorted()[tris.count / 2]) most \(tris.max()!), memory \(device.currentAllocatedSize / 1_000_000) MB")
    }
}
