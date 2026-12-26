import AppKit
import Metal
import SceneKit

struct Pose { var name: String; var eye: SIMD3<Float>; var look: SIMD3<Float> }

@main
struct FormViewer {
    static func memory() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }

    static func orbit(_ name: String, _ x: Float, _ z: Float, _ rise: Float, _ a: Float, _ p: Float, _ d: Float) -> Pose {
        Pose(name: name, eye: SIMD3(x + sin(a) * cos(p) * d, rise + sin(p) * d, z + cos(a) * cos(p) * d), look: SIMD3(x, rise, z))
    }

    static func main() throws {
        var arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count >= 2 else { print("formview <world.form | sample | large | wide> <folder> [name=ex,ey,ez,lx,ly,lz ...] [size=WxH] [hide=piece]"); exit(64) }
        var path = arguments.removeFirst()
        let folder = arguments.removeFirst()
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let sample = ["sample", "large", "wide"].contains(path)
        if sample {
            let made = folder + "/\(path).form"
            try FormSample.write(made, grid: path == "large" ? 8 : path == "wide" ? 18 : 2, detail: path == "large" ? 8 : path == "wide" ? 4 : 1, errors: path != "sample" ? [0.02, 0.06, 0.15] : [0.05, 0.3, 1.2])
            path = made
        }
        var width = 2842, height = 1727, flight: Pose?, hide: String?, zoom = false, poses = [Pose]()
        for a in arguments {
            let p = a.split(separator: "=", maxSplits: 1).map(String.init)
            guard p.count == 2 else { continue }
            if p[0] == "size" { let n = p[1].split(separator: "x").compactMap { Int($0) }; width = n[0]; height = n[1]; continue }
            if p[0] == "fly" { let v = p[1].split(separator: ",").compactMap { Float($0) }; flight = Pose(name: "", eye: SIMD3(v[0], v[1], v[2]), look: SIMD3(v[3], v[4], v[5])); continue }
            if p[0] == "zoom" { zoom = true; continue }
            if p[0] == "hide" { hide = p[1]; continue }
            let v = p[1].split(separator: ",").compactMap { Float($0) }
            guard v.count == 6 else { print("bad view \(a)"); exit(64) }
            poses.append(Pose(name: p[0], eye: SIMD3(v[0], v[1], v[2]), look: SIMD3(v[3], v[4], v[5])))
        }
        if poses.isEmpty {
            poses = sample ? [orbit("near", 0, 8, 5, 0.6, 0.35, 30), orbit("whole", 0, 0, 0, 0.7, 0.6, 85)] : [
                orbit("overview", 0, 0, 2, 0, 0.7, 190), orbit("mountain", 0, -50, 20, 0.5, 0.35, 380), orbit("west", -70, -40, 15, -1.5, 0.3, 60),
                orbit("east", 72, -35, 4, 1.4, 0.3, 60), orbit("pass", 8, -110, 14, .pi, 0.3, 70), orbit("stream", 88, 20, 0, 0.8, 0.2, 16),
            ]
        }
        let before = memory(), t0 = DispatchTime.now().uptimeNanoseconds
        let world = try FormWorld(path: path)
        let t1 = DispatchTime.now().uptimeNanoseconds
        guard let form = WorldForm(world) else { exit(1) }
        print("smallest scale \(world.smallestScale)")
        let t2 = DispatchTime.now().uptimeNanoseconds
        print(String(format: "%@: %d tiles, %.1f MB file, open %.1f ms, first tiles %.1f ms, memory +%.0f MB", (path as NSString).lastPathComponent, world.tiles.count, Double(world.bytes) / 1_048_576, Double(t1 - t0) / 1e6, Double(t2 - t1) / 1e6, memory() - before))
        if let hide, let piece = world.index.pieces.firstIndex(of: hide) { form.setPiece(piece, hidden: true) }

        let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
        let scene = SCNScene()
        scene.background.contents = NSColor(white: 0.8, alpha: 1)
        scene.rootNode.addChildNode(form.root)
        let sun = SCNNode(), sky = SCNNode(), eye = SCNNode()
        sun.light = SCNLight()
        sun.light!.type = .directional
        sun.light!.intensity = 850
        sun.light!.castsShadow = true
        sun.light!.shadowMapSize = CGSize(width: 4096, height: 4096)
        sun.light!.shadowSampleCount = 16
        sun.light!.shadowRadius = 3
        sun.light!.shadowBias = 4
        sun.light!.shadowColor = NSColor(white: 0, alpha: 0.75)
        sun.light!.automaticallyAdjustsShadowProjection = true
        sun.light!.maximumShadowDistance = 500
        sun.simdOrientation = simd_quatf(angle: 0.9, axis: [0, 1, 0]) * simd_quatf(angle: -0.75, axis: [1, 0, 0])
        sky.light = SCNLight()
        sky.light!.type = .ambient
        sky.light!.intensity = 380
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 48
        eye.camera!.zNear = 0.2
        eye.camera!.zFar = 1200
        for n in [sun, sky, eye] { scene.rootNode.addChildNode(n) }
        let renderer = SCNRenderer(device: device)
        renderer.scene = scene
        renderer.pointOfView = eye
        renderer.usesReverseZ = true

        func texture(_ f: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: width, height: height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = f == .depth32Float ? .private : .shared
            return device.makeTexture(descriptor: d)!
        }
        let color = texture(.bgra8Unorm_srgb), depth = texture(.depth32Float)
        func draw() -> Double {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = color
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1)
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
            pass.depthAttachment.storeAction = .dontCare
            let buffer = queue.makeCommandBuffer()!
            renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: buffer, passDescriptor: pass)
            buffer.commit()
            buffer.waitUntilCompleted()
            if let error = buffer.error { print("GPU error", error) }
            return (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
        }
        func save(_ file: String) {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            color.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2); bytes[i + 3] = 255 }
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32)!
            memcpy(rep.bitmapData!, bytes, bytes.count)
            try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
        }
        func aim(_ from: SIMD3<Float>, _ to: SIMD3<Float>, lens: Float = 48) -> FormView {
            eye.simdPosition = from
            eye.simdLook(at: to, up: [0, 1, 0], localFront: [0, 0, -1])
            let tanY = tan(lens / 2 * .pi / 180)
            eye.camera!.fieldOfView = CGFloat(lens)
            return FormView(eye: from, forward: eye.simdWorldFront, right: eye.simdWorldRight, up: eye.simdWorldUp, tanX: tanY * Float(width) / Float(height), tanY: tanY, height: Float(height), near: 0.2, far: 1200)
        }
        for pose in poses {
            let view = aim(pose.eye, pose.look)
            form.settle(view)
            SCNTransaction.flush()
            _ = draw()
            let clay = (0..<5).map { _ in draw() }.sorted()[2]
            save("\(folder)/\(pose.name)-clay.png")
            form.root.isHidden = true
            SCNTransaction.flush()
            let empty = (0..<5).map { _ in draw() }.sorted()[2]
            form.root.isHidden = false
            SCNTransaction.flush()
            let n = form.count(view)
            form.setWire(true)
            SCNTransaction.flush()
            _ = draw()
            save("\(folder)/\(pose.name)-wire.png")
            form.setWire(false)
            SCNTransaction.flush()
            var each = [Int](repeating: 0, count: world.depth)
            form.levels.forEach { each[$0] += 1 }
            print(String(format: "%@: %d triangles in %d draws, all %d triangles, buffers %.1f MB, tiles per level %@, GPU %.2f ms, empty %.2f ms", pose.name, n.triangles, n.draws, n.allTriangles, Double(n.bufferBytes) / 1_048_576, "\(each)", clay, empty))
        }
        if let pose = poses.first {
            func bytes() -> [UInt8] { var b = [UInt8](repeating: 0, count: width * height * 4); color.getBytes(&b, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0); return b }
            let away = pose.eye - pose.look
            form.choice.triangles = .max
            for reach in stride(from: Float(1), through: 6, by: 0.5) {
                let eye = pose.look + away * reach
                form.settle(aim(pose.look + away * reach * 0.8, pose.look)); form.settle(aim(eye, pose.look)); SCNTransaction.flush(); _ = draw(); _ = draw()
                let one = bytes(), near = form.levels
                form.settle(aim(pose.look + away * reach * 1.25, pose.look)); form.settle(aim(eye, pose.look)); SCNTransaction.flush(); _ = draw(); _ = draw()
                let two = bytes(), other = zip(near, form.levels).filter { $0 != $1 }.count
                var most = 0, count = 0
                for i in stride(from: 0, to: one.count, by: 4) { let d = abs(Int(one[i + 1]) - Int(two[i + 1])); most = max(most, d); if d > 3 { count += 1 } }
                if other > 0 { print("same place, \(other) tiles at another level: largest pixel change \(most) of 255, \(count) pixels over 3") }
            }
            form.choice.triangles = 1_000_000
        }
        if zoom, let a = poses.first {
            form.settle(aim(a.eye, a.look)); SCNTransaction.flush(); _ = draw()
            var work = [(Double, Int)](), last = form.levels, sharp = -1
            for i in 0..<150 {
                let view = aim(a.eye, a.look, lens: max(25, 48 - Float(i) * 1.15)), t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                form.update(view)
                let cost = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t) / 1e6, now = form.levels
                work.append((cost, zip(now, last).filter { $0 != $1 }.count))
                if now != last { sharp = i }
                last = now
                SCNTransaction.flush()
                _ = draw()
                usleep(12000)
            }
            let busy = work.filter { $0.1 > 0 }.sorted { $0.0 < $1.0 }
            print("zoom 48 to 25 degrees: \(busy.reduce(0) { $0 + $1.1 }) changes in \(busy.count) of 150 frames, last in frame \(sharp)")
            for n in Set(busy.map(\.1)).sorted() { let q = busy.filter { $0.1 == n }.map(\.0); print(String(format: "  %d changes at once: %d frames, main thread median %.3f ms, worst %.3f ms", n, q.count, q[q.count / 2], q.last!)) }
        }
        if let a = poses.first, let b = flight ?? poses.last {
            form.settle(aim(a.eye, a.look))
            var costs = [Double](), work = [Double](), lateness = 0, lowest = Float.infinity, swaps = 0, last = form.levels
            print("flying"); fflush(stdout)
            for i in 0..<240 {
                let t = Float(i) / 239, view = aim(a.eye + (b.eye - a.eye) * t, a.look + (b.look - a.look) * t)
                let start = DispatchTime.now().uptimeNanoseconds, spent = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                form.update(view)
                costs.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
                work.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - spent) / 1e6)
                let now = form.levels
                let changed = zip(now, last).filter { $0 != $1 }.count
                if work[i] > 1 { print(String(format: "  frame %d: own %.2f ms, %d changes, choose %.2f, swap %.2f, tidy %.2f", i, work[i], changed, form.parts[0], form.parts[1], form.parts[2])) }
                lateness += form.late
                lowest = min(lowest, form.scaleNow)
                swaps += changed
                last = now
                let open = i % 24 == 0 ? world.cracks(now, eye: view.eye, scale: form.scaleNow).open : 0
                if open > 0 { print("frame \(i): \(open) open edges") }
                usleep(8000)
            }
            costs.sort()
            work.sort()
            print("lowest scale \(lowest), at the end \(form.scaleNow), most tiles swapped in one frame \(form.most)")
            print(String(format: "main thread own work: median %.3f ms, p95 %.3f ms, worst %.3f ms", work[120], work[228], work[239]))
            print(String(format: "flight of 240 frames: %d level changes, %d late, main thread waiting included, median %.3f ms, p95 %.3f ms, worst %.3f ms, memory %.0f MB", swaps, lateness, costs[120], costs[228], costs[239], memory()))
        }
    }
}
