import AppKit
import Metal
import QuartzCore
import SceneKit

@main
enum LightSeatCheck {
  static func oldSeat(_ seat: Int) -> SCNNode {
    let name = Selector(("nodeRef"))
    var passed = [SCNNode]()
    for _ in 0..<4000 {
      let node = SCNNode()
      let place = Int(UInt(bitPattern: node.perform(name).toOpaque()) % 91)
      if place % 7 == seat, place % 13 == seat { return node }
      passed.append(node)
    }
    return SCNNode()
  }

  static func main() {
    let began = CACurrentMediaTime()
    let some = (0..<40).map { LightSeat.node($0 % 2) }
    print(String(format: "one place %.3f ms, right %d of 40", (CACurrentMediaTime() - began) / 40 * 1e3, some.enumerated().filter { LightSeat.seat(of: $1) == $0 % 2 }.count))
    let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
    let paint = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 32, height: 32, mipmapped: false)
    paint.usage = [.renderTarget]; paint.storageMode = .private
    let target = device.makeTexture(descriptor: paint)!
    var kept = [Any]()
    for way in ["none", "old", "new"] {
      for count in [2, 3, 4, 6] {
        for n in 0..<8 {
          let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: device, options: nil)
          eye.camera = SCNCamera(); eye.position = SCNVector3(0, 0, 6); scene.rootNode.addChildNode(eye)
          let box = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)), look = SCNMaterial()
          look.lightingModel = .physicallyBased
          look.shaderModifiers = [.surface: "_surface.roughness = 0.5; // seat \(way) \(count) \(n)"]
          box.geometry?.materials = [look]; scene.rootNode.addChildNode(box)
          for i in 0..<count {
            let node = way == "new" ? LightSeat.node(i) : way == "old" ? oldSeat(i) : SCNNode(), light = SCNLight()
            light.type = i < 2 ? .directional : .spot
            light.castsShadow = i == 0
            if i == 0 { light.shadowMapSize = CGSize(width: 256, height: 256) }
            node.light = light; node.position = SCNVector3(0, 2, 4); scene.rootNode.addChildNode(node)
          }
          renderer.scene = scene; renderer.pointOfView = eye
          let pass = MTLRenderPassDescriptor()
          pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
          let b = queue.makeCommandBuffer()!
          renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: 32, height: 32), commandBuffer: b, passDescriptor: pass)
          b.commit(); b.waitUntilCompleted()
          kept.append((scene, renderer))
        }
      }
    }
  }
}
