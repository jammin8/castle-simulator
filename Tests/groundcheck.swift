import Metal
import SceneKit
import simd

@main struct GroundCheck {
    nonisolated(unsafe) static var bad = 0
    static func expect(_ name: String, _ ok: Bool, _ more: String = "") { print("\(ok ? "ok  " : "FAIL") \(name) \(more)"); if !ok { bad += 1 } }

    static func land(_ size: SIMD2<Float>, _ corner: SIMD2<Float>, _ height: (Float, Float) -> Float) -> SCNGeometry {
        let n = 161
        var points: [SIMD3<Float>] = [], turns: [SIMD3<Float>] = [], looks: [SIMD2<Float>] = [], order: [UInt32] = []
        for j in 0..<n { for i in 0..<n {
            let x = corner.x + size.x * Float(i) / Float(n - 1), z = corner.y + size.y * Float(j) / Float(n - 1)
            points.append(SIMD3(x, height(x, z), z))
            turns.append(simd_normalize(SIMD3(height(x - 1, z) - height(x + 1, z), 2, height(x, z - 1) - height(x, z + 1))))
            looks.append(SIMD2(x, z))
            if i > 0, j > 0 { let k = UInt32(j * n + i), w = UInt32(n); order += [k - w - 1, k - 1, k, k - w - 1, k, k - w] }
        } }
        func source(_ list: [SIMD3<Float>], _ what: SCNGeometrySource.Semantic) -> SCNGeometrySource { SCNGeometrySource(data: list.withUnsafeBytes { Data($0) }, semantic: what, vectorCount: list.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 16) }
        let marks = SCNGeometrySource(data: looks.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: looks.count, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        return SCNGeometry(sources: [source(points, .vertex), source(turns, .normal), marks], elements: [SCNGeometryElement(indices: order, primitiveType: .triangles)])
    }

    static func skin(_ kind: Int?) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.blendMode = .replace
        m.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 alpineWorld;\n#pragma body\nout.alpineWorld = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;\n",
                             .surface: "#pragma arguments\nfloat unused;\n#pragma varyings\nfloat3 alpineWorld;\n#pragma declaration\nstatic float bump(float x) { return sin(x) * 0.5 + 0.5; }\n#pragma body\nfloat span = length(_surface.position);\n_surface.diffuse = float4(0.1 + 0.3 * bump(in.alpineWorld.x * 0.2), 0.2, 0.1 + span * 1e-5, 1.0);\n_surface.roughness = 0.8;\n_surface.metalness = 0.0;\n"]
        return m
    }

    static func read(_ t: MTLTexture, _ u: Float, _ v: Float) -> SIMD4<Float> {
        let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!, out = device.makeBuffer(length: 16, options: .storageModeShared)!
        let library = try! device.makeLibrary(source: "#include <metal_stdlib>\nusing namespace metal; kernel void one(texture2d<float> t [[texture(0)]], device float4 *o [[buffer(0)]], constant float2 &at [[buffer(1)]]) { constexpr sampler s(filter::linear); o[0] = t.sample(s, at, level(0.0)); }", options: nil)
        let pipe = try! device.makeComputePipelineState(function: library.makeFunction(name: "one")!), buffer = queue.makeCommandBuffer()!, work = buffer.makeComputeCommandEncoder()!
        var at = SIMD2(u, v)
        work.setComputePipelineState(pipe); work.setTexture(t, index: 0); work.setBuffer(out, offset: 0, index: 0); work.setBytes(&at, length: 8, index: 1)
        work.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        work.endEncoding(); buffer.commit(); buffer.waitUntilCompleted()
        return out.contents().load(as: SIMD4<Float>.self)
    }

    static func main() {
        for (name, size, corner) in [("wide land", SIMD2<Float>(700, 420), SIMD2<Float>(-90, -350)), ("deep land", SIMD2<Float>(400, 640), SIMD2<Float>(-200, -300))] {
            let mesh = land(size, corner) { x, z in 30 * sinf(x * 0.05) + (z > corner.y + size.y * 0.8 ? (z - corner.y - size.y * 0.8) * 3 : 0) }
            let heart = corner + size / 2, sheets = GroundSheet.cover(corner, corner + size, heart: heart, middle: heart)
            let tiles = GroundTiles(mesh, sheets, kinds: 2, steepest: 2.2, make: skin) { a, _, _, _ in a.x < heart.x ? 0 : 1 }
            var far = 0, near = 0, steep = 0
            tiles.node.enumerateChildNodes { n, _ in
                let c = n.geometry!.elements.reduce(0) { $0 + $1.primitiveCount }
                if n.name == "Ground far" { far += c } else if n.name == "Ground steep" { steep += c } else { near += c }
            }
            let all = mesh.elements[0].primitiveCount
            expect("\(name): every triangle once far, once near or steep", far == near && far + steep == all, "\(far) far, \(near) near, \(steep) steep of \(all)")
            expect("\(name): cliffs keep the full shader", steep > 0)
            tiles.see(SIMD3(heart.x, 5, heart.y)); let close = tiles.shown
            tiles.see(SIMD3(heart.x, 400, heart.y)); let high = tiles.shown
            expect("\(name): near tiles only near", close > 0 && close < tiles.count && high == 0, "\(close) and \(high) of \(tiles.count)")
            var bench: GroundSheet.Bench?
            GroundSheet.paint(mesh, sheets, { skin(nil) }) { bench = $0 }
            let end = Date() + 20
            while bench == nil, Date() < end { RunLoop.main.run(until: Date() + 0.02) }
            expect("\(name): painted", sheets.allSatisfy { $0.good })
            let bytes = sheets.reduce(0) { $0 + $1.bytes }
            expect("\(name): at most 110 MB", bytes <= 110_000_000, String(format: "%.1f MB", Double(bytes) / 1e6))
            guard bench != nil else { continue }
            tiles.fill()
            var worst: Float = 0
            for sheet in sheets { for k in 0..<12 {
                let u = 0.1 + Float(k) * 0.07, v = 0.2 + Float(k) * 0.04, x = sheet.corner.x + sheet.size.x * u, z = sheet.corner.y + sheet.size.y * v
                guard x > corner.x + 1, z > corner.y + 1, x < corner.x + size.x - 1, z < corner.y + size.y - 1 else { continue }
                let got = read(sheet.look!, u, v), want = 0.1 + 0.3 * (sinf(x * 0.2) * 0.5 + 0.5)
                worst = max(worst, abs(got.x - want))
            } }
            expect("\(name): colour in its place", worst < 0.03, String(format: "worst %.3f", worst))
        }
        print(bad == 0 ? "PASS" : "FAILED \(bad)")
        exit(bad == 0 ? 0 : 1)
    }
}
