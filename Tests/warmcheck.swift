import AppKit
import Metal
import QuartzCore
import SceneKit

@main
struct Check {
  static let device = MTLCreateSystemDefaultDevice()!

  static func scene() -> (SCNScene, SCNNode, SCNNode) {
    let scene = SCNScene(), eye = SCNNode(), sun = SCNNode(), lamp = SCNNode()
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 8)
    scene.rootNode.addChildNode(eye)
    sun.light = SCNLight()
    sun.light?.type = .directional
    sun.light?.castsShadow = true
    scene.rootNode.addChildNode(sun)
    lamp.light = SCNLight()
    lamp.light?.type = .spot
    lamp.position = SCNVector3(0, 4, 4)
    scene.rootNode.addChildNode(lamp)
    let holder = SCNNode()
    scene.rootNode.addChildNode(holder)
    return (scene, eye, holder)
  }

  static func box(_ name: String) -> SCNNode {
    let node = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)), material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.shaderModifiers = [.surface: "_surface.roughness = 0.5; // \(UUID().uuidString)"]
    node.geometry?.materials = [material]
    node.name = name
    return node
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let queue = device.makeCommandQueue()!
    func surface(_ format: MTLPixelFormat) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 64, height: 64, mipmapped: false)
      d.usage = .renderTarget
      d.storageMode = .private
      return device.makeTexture(descriptor: d)!
    }
    let color = surface(.rgba16Float), depth = surface(.depth32Float)
    typealias Way = (String, (SCNRenderer, SCNScene, SCNNode, SCNNode, DispatchSemaphore) -> Void)
    let ways: [Way] = [
      ("visible, scene prepared", { r, s, h, n, done in h.addChildNode(n); r.prepare([s]) { _ in done.signal() } }),
      ("hidden, scene prepared", { r, s, h, n, done in h.addChildNode(n); n.isHidden = true; r.prepare([s]) { _ in done.signal() } }),
      ("hidden, node prepared", { r, s, h, n, done in h.addChildNode(n); n.isHidden = true; r.prepare([n]) { _ in done.signal() } }),
      ("shown, scene prepared, hidden at once", { r, s, h, n, done in h.addChildNode(n); r.prepare([s]) { _ in done.signal() }; n.isHidden = true }),
      ("shown, prepared while waiting, hidden", { r, s, h, n, done in h.addChildNode(n); _ = r.prepare(s, shouldAbortBlock: nil); n.isHidden = true; done.signal() }),
      ("not in the scene, node prepared", { r, s, h, n, done in r.prepare([n]) { _ in done.signal() } }),
      ("in the scene but far away, scene prepared", { r, s, h, n, done in n.position = SCNVector3(0, 0, 5000); h.addChildNode(n); r.prepare([s]) { _ in done.signal() } }),
      ("nothing prepared", { r, s, h, n, done in done.signal() }),
    ]
    func draw(_ r: SCNRenderer, _ t: Double) {
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = color
      pass.colorAttachments[0].loadAction = .clear
      pass.depthAttachment.texture = depth
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.clearDepth = r.usesReverseZ ? 0 : 1
      let c = queue.makeCommandBuffer()!
      r.render(atTime: t, viewport: CGRect(x: 0, y: 0, width: 64, height: 64), commandBuffer: c, passDescriptor: pass)
      c.commit()
      c.waitUntilCompleted()
    }
    for (name, way) in ways {
      let (s, eye, holder) = scene(), r = SCNRenderer(device: device, options: nil), node = box(name), done = DispatchSemaphore(value: 0)
      r.scene = s
      r.pointOfView = eye
      let other = box("other")
      other.position = SCNVector3(2, 0, 0)
      holder.addChildNode(other)
      SCNTransaction.flush()
      let from = CACurrentMediaTime()
      print("@ \(from) prepare \(name)")
      way(r, s, holder, node, done)
      _ = done.wait(timeout: .now() + 5)
      let ready = CACurrentMediaTime()
      node.isHidden = false
      node.position = SCNVector3(-2, 0, 0)
      if node.parent == nil { holder.addChildNode(node) }
      SCNTransaction.flush()
      print("@ \(ready) draw \(name)")
      for k in 0..<3 { draw(r, Double(k) / 60) }
      print("@ \(CACurrentMediaTime()) rest")
      print("  \(name): prepared in \(Int((ready - from) * 1000)) ms, three pictures in \(Int((CACurrentMediaTime() - ready) * 1000)) ms")
    }
    print("@ \(CACurrentMediaTime()) end")
  }
}
