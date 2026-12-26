import AppKit
import Metal
import QuartzCore
import SceneKit

final class World {
  static let device = MTLCreateSystemDefaultDevice()!
  static let side = 64
  let scene = SCNScene(), eye = SCNNode(), node = SCNNode(), other = SCNNode(), sun = SCNNode(), lamp = SCNNode()
  let renderer = SCNRenderer(device: World.device, options: nil)
  let material = SCNMaterial()
  var shapes = [SCNGeometry]()
  let maps = 12
  var text = ""
  let bare: Bool

  static func texture(_ level: UInt8) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 4, mipmapped: false)
    d.usage = .shaderRead
    d.storageMode = .shared
    let t = device.makeTexture(descriptor: d)!
    t.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: [UInt8](repeating: level, count: 64), bytesPerRow: 16)
    return t
  }
  let light = World.texture(255), dark = World.texture(120)

  func shape(_ size: Double, extra: Bool = false) -> SCNGeometry {
    let points = [SCNVector3(-size, -size, 0), SCNVector3(size, -size, 0), SCNVector3(size, size, 0), SCNVector3(-size, size, 0)]
    var sources = [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: [SCNVector3](repeating: SCNVector3(0, 0, 1), count: 4)), SCNGeometrySource(textureCoordinates: [CGPoint](repeating: .zero, count: 4))]
    if bare { sources.removeLast() }
    if extra { sources.append(SCNGeometrySource(textureCoordinates: [CGPoint](repeating: .zero, count: 4))) }
    let g = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: [Int32(0), 1, 2, 0, 2, 3], primitiveType: .triangles)])
    g.materials = [material]
    return g
  }

  init(bare: Bool = false) {
    self.bare = bare
    renderer.scene = scene
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 4)
    scene.rootNode.addChildNode(eye)
    renderer.pointOfView = eye
    let names = (0..<maps).map { "extra\($0)" }
    text = "#pragma arguments\nfloat4 lens;\n" + names.map { "texture2d<float> \($0);" }.joined(separator: "\n") + "\n#pragma body\nconstexpr sampler s(address::repeat);\nfloat4 sum = float4(0.0);\n" + names.map { "sum += \($0).sample(s, _surface.position.xy);" }.joined(separator: "\n") + "\n_surface.diffuse = float4(sum.rgb / 12.0 + lens.rgb * 0.0001, 1.0);\n// \(UUID().uuidString)"
    material.lightingModel = .physicallyBased
    material.shaderModifiers = [.surface: text]
    for name in names { material.setValue(SCNMaterialProperty(contents: light), forKey: name) }
    material.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "lens")
    shapes = [shape(1), shape(1.1), shape(1, extra: true)]
    node.geometry = shapes[0]
    other.geometry = shapes[1]
    other.isHidden = true
    scene.rootNode.addChildNode(node)
    scene.rootNode.addChildNode(other)
    sun.light = SCNLight()
    sun.light?.type = .directional
    sun.light?.castsShadow = true
    scene.rootNode.addChildNode(sun)
    lamp.light = SCNLight()
    lamp.light?.type = .omni
    lamp.light?.intensity = 500
    lamp.position = SCNVector3(0, 1, 2)
    scene.rootNode.addChildNode(lamp)
  }
}

@main
struct Check {
  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let cases: [(String, (World, Int) -> Void)] = [
      ("nothing", { _, _ in }),
      ("setValue of a number vector", { w, k in w.material.setValue(NSValue(scnVector4: SCNVector4(Double(k), 0, 0, 0)), forKey: "lens") }),
      ("setValue of a new picture property", { w, k in w.material.setValue(SCNMaterialProperty(contents: k % 2 == 0 ? w.light : w.dark), forKey: "extra3") }),
      ("other contents in the same property", { w, k in (w.material.value(forKey: "extra3") as? SCNMaterialProperty)?.contents = k % 2 == 0 ? w.light : w.dark }),
      ("shaderModifiers set again, same text", { w, _ in w.material.shaderModifiers = [.surface: w.text] }),
      ("a new mesh every picture", { w, _ in w.node.geometry = w.shape(1) }),
      ("swap between two old meshes", { w, k in w.node.geometry = w.shapes[k % 2] }),
      ("swap, second mesh has one source more", { w, k in w.node.geometry = w.shapes[k % 2 * 2] }),
      ("hide one, show the other", { w, k in w.node.isHidden = k % 2 == 0; w.other.isHidden = k % 2 == 1 }),
      ("materials set again on the mesh", { w, _ in w.node.geometry?.materials = [w.material] }),
      ("a copy of the material every picture", { w, _ in w.node.geometry?.materials = [w.material.copy() as! SCNMaterial] }),
      ("triangle range", { w, k in w.shapes[0].elements[0].primitiveRange = NSRange(location: 0, length: 1 + k % 2) }),
      ("bounding box", { w, k in w.shapes[0].boundingBox = (SCNVector3(-1.0 - Double(k) * 0.01, -1, -0.1), SCNVector3(1, 1, 0.1)) }),
      ("node opacity below 1", { w, k in w.node.opacity = 0.5 + 0.01 * Double(k) }),
      ("node opacity between 1 and below", { w, k in w.node.opacity = k % 2 == 0 ? 1 : 0.5 }),
      ("diffuse colour", { w, k in w.material.diffuse.contents = NSColor(white: 0.5 + 0.01 * Double(k), alpha: 1) }),
      ("diffuse between colour and picture", { w, k in w.material.diffuse.contents = k % 2 == 0 ? NSColor.white : w.light }),
      ("light brightness", { w, k in w.lamp.light?.intensity = 500 + CGFloat(k) }),
      ("light brightness between 0 and 500", { w, k in w.lamp.light?.intensity = k % 2 == 0 ? 0 : 500 }),
      ("light hidden and shown", { w, k in w.lamp.isHidden = k % 2 == 0 }),
      ("light out of reach and back", { w, k in w.lamp.light?.attenuationEndDistance = 3; w.lamp.position = SCNVector3(0, 1, k % 2 == 0 ? 2 : 500) }),
      ("one light more every picture, then none", { w, k in let n = SCNNode(); n.name = "more"; n.light = SCNLight(); n.light?.type = .omni; if k % 4 == 0 { w.scene.rootNode.childNodes.filter { $0.name == "more" }.forEach { $0.removeFromParentNode() } } else { w.scene.rootNode.addChildNode(n) } }),
      ("shadow on and off", { w, k in w.sun.light?.castsShadow = k % 2 == 0 }),
      ("shadow map size", { w, k in w.sun.light?.shadowMapSize = CGSize(width: k % 2 == 0 ? 512 : 1024, height: 512) }),
      ("cull side", { w, k in w.material.isDoubleSided = k % 2 == 0 }),
      ("fog distance", { w, k in w.scene.fogColor = NSColor.gray; w.scene.fogStartDistance = 1; w.scene.fogEndDistance = 50 + CGFloat(k) }),
      ("fog on and off", { w, k in w.scene.fogEndDistance = k % 2 == 0 ? 0 : 50 }),
      ("surroundings brightness", { w, k in w.scene.lightingEnvironment.contents = w.light; w.scene.lightingEnvironment.intensity = 1 + CGFloat(k) * 0.01 }),
    ]
    let wanted = ["nothing", "setValue of a number vector", "a new mesh every picture", "hide one, show the other", "diffuse colour", "light brightness", "light hidden and shown", "bounding box"]
    let all = cases.map { ($0.0, false, $0.1) } + cases.filter { wanted.contains($0.0) }.map { ("NO COORDINATES " + $0.0, true, $0.1) }
    let queue = World.device.makeCommandQueue()!, side = World.side
    func surface(_ format: MTLPixelFormat, _ mode: MTLStorageMode) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: false)
      d.usage = .renderTarget
      d.storageMode = mode
      return World.device.makeTexture(descriptor: d)!
    }
    let color = surface(.bgra8Unorm, .private), depth = surface(.depth32Float, .private)
    for (name, bare, change) in (CommandLine.arguments.contains("--bare") ? all.filter { $0.1 } : all) {
      let w = World(bare: bare)
      var spent = [Double]()
      for k in 0..<36 {
        if k == 0 { print("@ \(name) | first 12") }
        if k == 12 { print("@ \(name) | next 24") }
        if k >= 4 { change(w, k) }
        SCNTransaction.flush()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = w.renderer.usesReverseZ ? 0 : 1
        let buffer = queue.makeCommandBuffer()!, began = CACurrentMediaTime()
        w.renderer.render(atTime: Double(k) / 60, viewport: CGRect(x: 0, y: 0, width: side, height: side), commandBuffer: buffer, passDescriptor: pass)
        if k >= 12 { spent.append((CACurrentMediaTime() - began) * 1000) }
        buffer.commit()
        buffer.waitUntilCompleted()
      }
      spent.sort()
      print("= \(name.padding(toLength: 40, withPad: " ", startingAt: 0)) \(String(format: "median %6.2f  worst %6.2f ms a picture", spent[spent.count / 2], spent.last!))")
    }
  }
}
