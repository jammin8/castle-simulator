import AppKit
import SceneKit

@main struct MeshStoreCheck {
  static func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Double(info.phys_footprint) / 1_048_576
  }
  static func main() {
    let stored = CommandLine.arguments.contains("--store"), device = MTLCreateSystemDefaultDevice()!
    let renderer = SCNRenderer(device: device, options: nil), scene = SCNScene()
    renderer.scene = scene
    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(0, 0, 60)
    scene.rootNode.addChildNode(camera)
    renderer.pointOfView = camera
    let sun = SCNNode()
    sun.light = SCNLight()
    sun.light!.type = .directional
    scene.rootNode.addChildNode(sun)
    let side = 150, meshes = 60, start = footprint(), began = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
    var held = 0
    for m in 0..<meshes {
      var p = [SIMD3<Float>](), n = [SIMD3<Float>](), t = [SIMD2<Float>](), idx = [UInt32]()
      for j in 0..<side { for i in 0..<side {
        let u = Float(i) / Float(side - 1), v = Float(j) / Float(side - 1)
        p.append(SIMD3(u * 5 - 2.5, v * 5 - 2.5, sin(u * 9 + Float(m)) * cos(v * 7) * 0.4))
        n.append(simd_normalize(SIMD3(-cos(u * 9 + Float(m)) * 0.7, sin(v * 7) * 0.5, 1)))
        t.append(SIMD2(u, v))
        if i + 1 < side, j + 1 < side {
          let a = UInt32(j * side + i), b = a + 1, c = a + UInt32(side), d = c + 1
          idx += [a, b, d, a, d, c]
        }
      } }
      held += p.count * 40 + idx.count * 4
      let g: SCNGeometry
      if stored {
        g = SCNGeometry(sources: [MeshStore.source(p, .vertex, .float3)!, MeshStore.source(n, .normal, .float3)!, MeshStore.source(t, .texcoord, .float2)!], elements: [MeshStore.element(idx, vertices: p.count)!])
      } else {
        func source<T>(_ v: [T], _ s: SCNGeometrySource.Semantic, _ c: Int) -> SCNGeometrySource {
          SCNGeometrySource(data: v.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: s, vectorCount: v.count, usesFloatComponents: true, componentsPerVector: c, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        g = SCNGeometry(sources: [source(p, .vertex, 3), source(n, .normal, 3), source(t, .texcoord, 2)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
      }
      g.firstMaterial?.diffuse.contents = NSColor(hue: CGFloat(m) / 60, saturation: 0.6, brightness: 0.8, alpha: 1)
      g.firstMaterial?.isDoubleSided = true
      let node = SCNNode(geometry: g)
      node.position = SCNVector3(Double(m % 10) * 6 - 27, Double(m / 10) * 6 - 15, 0)
      scene.rootNode.addChildNode(node)
    }
    let built = footprint()
    let picture = renderer.snapshot(atTime: 0, with: CGSize(width: 960, height: 600), antialiasingMode: .none)
    for i in 0..<20 { _ = renderer.snapshot(atTime: Double(i), with: CGSize(width: 960, height: 600), antialiasingMode: .none) }
    let end = footprint(), used = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - began) / 1e6
    print(String(format: "%@ mesh bytes %.0f MB, built +%.0f MB, after drawing +%.0f MB, processor %.0f ms, bounds %@", stored ? "store" : "data", Double(held) / 1_048_576, built - start, end - start, used, String(describing: scene.rootNode.boundingBox.max)))
    if let tiff = picture.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
      try? png.write(to: URL(fileURLWithPath: "Build/Processor/runs/mesh-\(stored ? "store" : "data").png"))
    }
  }
}
