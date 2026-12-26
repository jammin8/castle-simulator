import AppKit
import Metal
import QuartzCore
import SceneKit

final class Yard {
  static let device = MTLCreateSystemDefaultDevice()!
  static let side = 64
  static let seated = CommandLine.arguments.contains("--seats")
  let scene = SCNScene(), eye = SCNNode()
  let moon = Yard.seated ? LightSeat.node(LightSeat.moon) : SCNNode(), flash = Yard.seated ? LightSeat.node(LightSeat.flash) : SCNNode()
  let renderer = SCNRenderer(device: Yard.device, options: nil)
  var spots = [SCNNode](), boxes = [SCNNode]()

  init() {
    renderer.scene = scene
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 2, 12)
    scene.rootNode.addChildNode(eye)
    renderer.pointOfView = eye
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.shaderModifiers = [.surface: "_surface.roughness = 0.5; // \(UUID().uuidString)"]
    for x in [-3.0, 3.0] {
      let box = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
      box.geometry?.materials = [material]
      box.position = SCNVector3(x, 0, 0)
      scene.rootNode.addChildNode(box)
      boxes.append(box)
    }
    moon.light = SCNLight()
    moon.light?.type = .directional
    moon.light?.castsShadow = true
    moon.light?.shadowCascadeCount = 3
    moon.light?.shadowMapSize = CGSize(width: 512, height: 512)
    moon.light?.automaticallyAdjustsShadowProjection = true
    moon.light?.maximumShadowDistance = 60
    moon.eulerAngles = SCNVector3(-0.8, 0.4, 0)
    scene.rootNode.addChildNode(moon)
    flash.light = SCNLight()
    flash.light?.type = .directional
    flash.light?.intensity = 0.01
    scene.rootNode.addChildNode(flash)
    for i in 0..<4 {
      let spot = Yard.seated ? LightSeat.node(LightSeat.casters + i) : SCNNode()
      spot.light = SCNLight()
      spot.light?.type = .spot
      spot.light?.castsShadow = true
      spot.light?.shadowMapSize = CGSize(width: 256, height: 256)
      spot.light?.intensity = 400
      spot.light?.attenuationEndDistance = 30
      spot.light?.spotOuterAngle = 120
      spot.position = SCNVector3(Double(i) * 2 - 3, 4, 3)
      spot.look(at: SCNVector3(0, 0, 0))
      scene.rootNode.addChildNode(spot)
      spots.append(spot)
    }
  }
}

@main
struct Check {
  static func whereabouts() {
    if Yard.seated {
      let began = CACurrentMediaTime()
      let nodes = (0..<60).map { LightSeat.node($0 % 6) }
      print("one place takes \((CACurrentMediaTime() - began) / 60 * 1e3) ms, right \(nodes.enumerated().filter { LightSeat.seat(of: $1) == $0 % 6 }.count) of 60")
    }
    var kept = [Yard]()
    for n in 0..<14 {
      let y = Yard()
      kept.append(y)
      let all = [("D*3", y.moon), ("D", y.flash)] + y.spots.map { ("S*", $0) }
      func ref(_ o: NSObject, _ name: String) -> UInt {
        let s = Selector((name))
        guard o.responds(to: s), let p = o.perform(s) else { return 0 }
        return UInt(bitPattern: p.toOpaque())
      }
      print("@ \(CACurrentMediaTime()) yard\(n) " + all.map { "\($0.0)=\(String(ref($0.1.light!, "lightRef"), radix: 16)),\(String(ref($0.1, "nodeRef"), radix: 16)),\(String(UInt(bitPattern: Unmanaged.passUnretained($0.1.light!).toOpaque()), radix: 16))" }.joined(separator: " "))
      SCNTransaction.flush()
      _ = y.renderer.snapshot(atTime: 0, with: CGSize(width: 32, height: 32), antialiasingMode: .none)
    }
    print("@ \(CACurrentMediaTime()) end")
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let cases: [(String, (Yard, Int) -> Void)] = [
      ("nothing", { _, _ in }),
      ("shadow steps 3 and 2", { y, k in y.moon.light?.shadowCascadeCount = 3 - k % 2 }),
      ("shadow map 512 and 1024", { y, k in y.moon.light?.shadowMapSize = CGSize(width: 512 + 512 * (k % 2), height: 512 + 512 * (k % 2)) }),
      ("flash brightness up and down", { y, k in y.flash.light?.intensity = k % 2 == 1 ? 5000 : 0.01 }),
      ("moon brightness below a spot", { y, k in y.moon.light?.intensity = k % 2 == 1 ? 1 : 1000 }),
      ("spot brightness swapped", { y, k in for (i, s) in y.spots.enumerated() { s.light?.intensity = CGFloat(100 + 900 * ((i + k) % 4)) } }),
      ("spots swap places", { y, k in for (i, s) in y.spots.enumerated() { s.position = SCNVector3(Double((i + k) % 4) * 2 - 3, 4, 3) } }),
      ("one spot far away and back", { y, k in y.spots[1].position = SCNVector3(-1, 4, k % 2 == 1 ? 500 : 3) }),
      ("camera to the other side", { y, k in y.eye.position = SCNVector3(k % 2 == 1 ? 6 : -6, 2, 12) }),
      ("one spot hidden and shown", { y, k in y.spots[1].isHidden = k % 2 == 1 }),
      ("one spot's shadow off and on", { y, k in y.spots[1].light?.castsShadow = k % 2 == 0 }),
      ("one spot taken out and put back", { y, k in if k % 2 == 1 { y.spots[1].removeFromParentNode() } else { y.scene.rootNode.addChildNode(y.spots[1]) } }),
      ("flash taken out and put back at once", { y, _ in y.flash.removeFromParentNode(); y.scene.rootNode.addChildNode(y.flash) }),
      ("each spot's node made anew", { y, k in let s = y.spots[k % 4], l = s.light; s.light = nil; s.light = l }),
      ("flash light set again", { y, _ in let l = y.flash.light; y.flash.light = nil; y.flash.light = l }),
      ("fog on and off", { y, k in y.scene.fogColor = NSColor.gray; y.scene.fogEndDistance = k % 2 == 1 ? 50 : 0 }),
    ]
    if CommandLine.arguments.contains("--where") {
      whereabouts()
      return
    }
    let queue = Yard.device.makeCommandQueue()!, side = Yard.side
    func surface(_ format: MTLPixelFormat) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: false)
      d.usage = .renderTarget
      d.storageMode = .private
      return Yard.device.makeTexture(descriptor: d)!
    }
    let color = surface(.bgra8Unorm), depth = surface(.depth32Float)
    for (name, change) in cases {
      let y = Yard()
      for k in 0..<16 {
        if k == 0 { print("@ \(CACurrentMediaTime()) first \(name)") }
        if k == 4 { print("@ \(CACurrentMediaTime()) then \(name)") }
        if k >= 4 { change(y, k) }
        SCNTransaction.flush()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = y.renderer.usesReverseZ ? 0 : 1
        let buffer = queue.makeCommandBuffer()!
        y.renderer.render(atTime: Double(k) / 60, viewport: CGRect(x: 0, y: 0, width: side, height: side), commandBuffer: buffer, passDescriptor: pass)
        buffer.commit()
        buffer.waitUntilCompleted()
      }
    }
    print("@ \(CACurrentMediaTime()) end")
  }
}
