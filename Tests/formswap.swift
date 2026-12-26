import Metal
import SceneKit

final class SwapDelegate: NSObject, SCNSceneRendererDelegate {
    var work: (() -> Void)?
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) { work?(); work = nil }
}

@main
struct FormSwap {
    static func main() {
        let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!, side = 96, tiles = 64, each = 8
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        func make(_ t: Int, _ level: Int) -> SCNGeometry {
            var points = [SIMD4<Int16>](), order = [UInt16]()
            for z in 0...side { for x in 0...side { points.append(SIMD4(Int16(x * 8), Int16((x * 7 + z * 13 + level) % 9), Int16(z * 8), 0)) } }
            for z in 0..<side { for x in 0..<side { let a = UInt16(z * (side + 1) + x), b = a + UInt16(side + 1); order += [a, b, a + 1, a + 1, b, b + 1] } }
            let p = device.makeBuffer(bytes: points, length: points.count * 8)!, o = device.makeBuffer(bytes: order, length: order.count * 2)!
            let g = SCNGeometry(sources: [SCNGeometrySource(buffer: p, vertexFormat: .short4, semantic: .vertex, vertexCount: points.count, dataOffset: 0, dataStride: 8), SCNGeometrySource(buffer: p, vertexFormat: .char3Normalized, semantic: .normal, vertexCount: points.count, dataOffset: 0, dataStride: 8)], elements: [SCNGeometryElement(buffer: o, primitiveType: .triangles, primitiveCount: order.count / 3, bytesPerIndex: 2)])
            _ = g.boundingBox
            g.boundingBox = (SCNVector3(0, 0, 0), SCNVector3(768, 9, 768))
            g.shaderModifiers = [.geometry: "#pragma arguments\nfloat4 formPlace;\n#pragma body\n_geometry.position.xyz += formPlace.xyz;"]
            g.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 1)), forKey: "formPlace")
            g.materials = [material]
            return g
        }
        let target = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 640, height: 360, mipmapped: false)
        target.usage = [.renderTarget]; target.storageMode = .private
        let color = device.makeTexture(descriptor: target)!
        func spent(_ body: () -> Void) -> Double { let a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); body(); return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - a) / 1e6 }
        func change(_ body: () -> Void) { SCNTransaction.begin(); SCNTransaction.disableActions = true; body(); SCNTransaction.commit() }
        for way in ["geometry and materials", "geometry only", "geometry only, in updateAtTime", "hide and show nodes", "hide and show nodes, in updateAtTime", "put hidden nodes in", "take hidden nodes out"] {
            let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: device), told = SwapDelegate()
            eye.camera = SCNCamera(); eye.camera!.zFar = 20000; eye.position = SCNVector3(3000, 4000, 9000); eye.look(at: SCNVector3(3000, 0, 2500)); scene.rootNode.addChildNode(eye)
            renderer.scene = scene; renderer.pointOfView = eye; renderer.delegate = told
            let shapes = (0..<tiles).map { t in (0..<2).map { make(t, $0) } }
            let nodes = (0..<tiles).map { t in (0..<2).map { k -> SCNNode in let n = SCNNode(geometry: shapes[t][k]); n.position = SCNVector3(Double(t % 8) * 768, 0, Double(t / 8) * 768); n.isHidden = k == 1; return n } }
            let both = way.contains("nodes") && !way.contains("put")
            nodes.forEach { scene.rootNode.addChildNode($0[0]); if both { scene.rootNode.addChildNode($0[1]) } }
            var at = [Int](repeating: 0, count: tiles), costs = [Double](), draws = [Double]()
            func draw(_ time: Double) {
                let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = color; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
                let b = queue.makeCommandBuffer()!; let c = spent { renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: 640, height: 360), commandBuffer: b, passDescriptor: pass) }; b.commit(); b.waitUntilCompleted(); draws.append(c)
            }
            for f in 0..<6 { draw(Double(f)) }
            draws = []
            let rounds = way.contains("in") && !way.contains("up") && !way.contains("and") || way.contains("out") ? 8 : 40
            for f in 0..<rounds {
                let picks = (0..<each).map { (f * each + $0) % tiles }
                let work = {
                    change {
                        for t in picks {
                            at[t] = 1 - at[t]
                            switch way {
                            case "geometry and materials": shapes[t][at[t]].materials = [material]; nodes[t][0].geometry = shapes[t][at[t]]
                            case "geometry only", "geometry only, in updateAtTime": nodes[t][0].geometry = shapes[t][at[t]]
                            case "put hidden nodes in": scene.rootNode.addChildNode(nodes[t][1])
                            case "take hidden nodes out": nodes[t][1].removeFromParentNode()
                            default: nodes[t][at[t]].isHidden = false; nodes[t][1 - at[t]].isHidden = true
                            }
                        }
                    }
                }
                if way.contains("updateAtTime") { var c = 0.0; told.work = { c = spent(work) }; draw(Double(10 + f)); costs.append(c) } else { costs.append(spent { work(); SCNTransaction.flush() }); draw(Double(10 + f)) }
            }
            costs.sort(); draws.sort()
            print(String(format: "%-38@ 8 tiles: median %.3f ms, worst %.3f ms; the picture's own processor time after it: median %.2f, worst %.2f ms", way as NSString, costs[costs.count / 2], costs.last!, draws[draws.count / 2], draws.last!))
        }
    }
}
