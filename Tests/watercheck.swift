import AppKit
import Metal
import SceneKit

@main
enum WaterCheck {
    static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        let words = CommandLine.arguments, out = words.count > 1 ? words[1] : "/tmp/water/out"
        func value(_ key: String) -> String? { words.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) } }
        let bench = words.contains("bench"), scale = Double(value("scale") ?? "1")!, wide = Int(3024 * scale), tall = Int(1964 * scale)
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        if let folder = value("text") {
            func load(_ name: String, _ path: WritableKeyPath<WaterText, String>) { if let s = try? String(contentsOfFile: "\(folder)/\(name).metal", encoding: .utf8) { Water.text[keyPath: path] = s; print("text", name) } }
            load("streamVertex", \.streamVertex); load("streamSurface", \.streamSurface); load("puddleSurface", \.puddleSurface); load("light", \.light); load("output", \.output)
            load("vapourVertex", \.vapourVertex); load("vapourFragment", \.vapourFragment); load("sprayVertex", \.sprayVertex); load("sprayFragment", \.sprayFragment)
        }
        var clock = CACurrentMediaTime()
        func lap(_ name: String) { print(name, String(format: "%.2f s", CACurrentMediaTime() - clock)); clock = CACurrentMediaTime() }
        let world = SCNScene(), device = MTLCreateSystemDefaultDevice()!
        world.rootNode.addChildNode(makeValley())
        world.rootNode.addChildNode(makeHighlands())
        lightValley(world)
        let skies = SkyCycle(world)
        lap("valley")
        let made = Water.prepare()
        lap("prepare")
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.camera!.zFar = 700
        eye.camera!.zNear = 0.2
        eye.camera!.fieldOfView = 48
        world.rootNode.addChildNode(eye)
        let water = Water(made, scene: world, eye: eye, now: true)
        lap("attach")
        print("water nodes", water.root.childNodes.count, "triangles", water.root.childNodes.reduce(0) { $0 + ($1.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0) })
        print("near", Water.near(84, -34), Water.near(0, 30), Water.near(104, 30))
        for (x, z) in [(84.0, -64.0), (84, -34), (94, -8), (104, 30), (86, 78)] { print("spot", x, z, water.spot(Float(x), Float(z)) as Any) }
        if words.contains("fire") {
            for (x, z) in [(80.5, -31.0), (99.5, 20), (14, 30), (-10, 18)] {
                let lamp = SCNNode()
                lamp.light = LightScale.flame(LightScale.brazierCandela)
                lamp.position = SCNVector3(x, Double(groundHeight(Float(x), Float(z))) + 1.6, z)
                let glow = SCNNode(geometry: SCNSphere(radius: 0.14))
                glow.geometry!.firstMaterial!.lightingModel = .constant
                glow.geometry!.firstMaterial!.diffuse.contents = LightScale.color(LightScale.flameKelvin, radiance: LightScale.flameCoreRadiance)
                lamp.addChildNode(glow)
                world.rootNode.addChildNode(lamp)
            }
        }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = world
        renderer.pointOfView = eye
        let queue = device.makeCommandQueue()!
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: wide, height: tall, mipmapped: false)
        plan.usage = .renderTarget
        plan.storageMode = .shared
        let target = device.makeTexture(descriptor: plan)!
        var time = 40.0
        var sky = WeatherState()
        sky.rain = Double(value("rain") ?? "0")!
        sky.puddles = Double(value("puddles") ?? "0.8")!
        sky.wetness = 0.7
        func frame() -> Double {
            Air.shared.update(blow: SIMD2(3, 1), gust: 0.2, dt: 1 / 60)
            skies.update(time: time, night: Double(value("night") ?? "0")!, cover: 0.4, moonlight: 0.8)
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            water.update(time: time, weather: sky)
            SCNTransaction.commit()
            time += 1 / 60
            let commands = queue.makeCommandBuffer()!, pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: wide, height: tall), commandBuffer: commands, passDescriptor: pass)
            commands.commit()
            commands.waitUntilCompleted()
            return (commands.gpuEndTime - commands.gpuStartTime) * 1000
        }
        func save(_ name: String) {
            var bytes = [UInt8](repeating: 0, count: wide * tall * 4)
            target.getBytes(&bytes, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, tall), mipmapLevel: 0)
            bytes.withUnsafeMutableBytes { p in
                let c = CGContext(data: p.baseAddress, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
            }
        }
        let views: [(String, SIMD3<Double>, SIMD3<Double>)] = [
            ("over", SIMD3(20, 78, 105), SIMD3(20, 0, 8)),
            ("east", SIMD3(150, 62, 60), SIMD3(84, 0, -20)),
            ("meadow", SIMD3(92, 6, 44), SIMD3(104, -2.5, 18)),
            ("gully", SIMD3(82, 4.6, -26), SIMD3(84.5, 3.2, -52)),
            ("falls", SIMD3(81.5, 7.2, -58), SIMD3(84.5, 5.4, -66)),
            ("bank", SIMD3(101.4, -1.0, 30), SIMD3(104.6, -2.6, 25)),
            ("arm", SIMD3(102.8, -1.75, 24.2), SIMD3(103.6, -2.6, 23.3)),
            ("down", SIMD3(84, 4.0, -45), SIMD3(84, 1.6, -47)),
            ("field", SIMD3(8, 5, 44), SIMD3(-4, 0, 22)),
            ("puddle", SIMD3(6, 1.7, 34), SIMD3(0, 0, 26)),
        ]
        let wanted = value("views").map { Set($0.split(separator: ",").map(String.init)) }
        for (name, from, to) in views where wanted?.contains(name) ?? true {
            var from = from
            from.y = max(from.y, Double(groundSurface(Float(from.x), Float(from.z))) + 0.6)
            eye.position = SCNVector3(from.x, from.y, from.z)
            eye.look(at: SCNVector3(to.x, to.y, to.z), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
            Governor.updateView(camera: eye, drawableSize: CGSize(width: wide, height: tall))
            for _ in 0..<3 { _ = frame() }
            if words.contains("stir") {
                for k in 0..<40 {
                    if k % 9 == 0 { water.strike(x: to.x + Double(k % 4) * 0.4, z: to.z + Double(k % 3) * 0.5, mass: 12, speed: 6); water.step(x: to.x - 0.8, z: to.z + Double(k) * 0.02, speed: 1.5) }
                    _ = frame()
                }
            }
            if bench {
                var with: [Double] = [], without: [Double] = [], cpu: [Double] = []
                for lap in 0..<8 {
                    for shown in [true, false] {
                        water.root.isHidden = !shown
                        for k in 0..<8 { let g = frame(); if k > 2 && lap > 0 { if shown { with.append(g) } else { without.append(g) } } }
                    }
                }
                water.root.isHidden = false
                for _ in 0..<200 { let a = CACurrentMediaTime(); water.update(time: time, weather: sky); cpu.append((CACurrentMediaTime() - a) * 1000); time += 1 / 60 }
                with.sort(); without.sort(); cpu.sort()
                print(name, String(format: "with %.2f without %.2f water %.2f ms, main thread %.3f ms", with[with.count / 2], without[without.count / 2], with[with.count / 2] - without[without.count / 2], cpu[cpu.count / 2]))
            } else { save(name) }
        }
        lap("views")
    }
}
