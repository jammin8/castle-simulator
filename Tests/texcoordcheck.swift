import AppKit
import Metal
import QuartzCore
import SceneKit

@main
struct Check {
  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let device = MTLCreateSystemDefaultDevice()!, side = 32
    let queue = device.makeCommandQueue()!
    func texture(_ kind: MTLTextureType) -> MTLTexture {
      let d = MTLTextureDescriptor()
      d.textureType = kind
      d.pixelFormat = .rgba8Unorm
      d.width = 4
      d.height = 4
      if kind == .type2DArray { d.arrayLength = 2 }
      d.usage = .shaderRead
      d.storageMode = .shared
      let t = device.makeTexture(descriptor: d)!
      let white = [UInt8](repeating: 255, count: 64)
      for slice in 0..<(kind == .typeCube ? 6 : (kind == .type2DArray ? 2 : 1)) { t.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, slice: slice, withBytes: white, bytesPerRow: 16, bytesPerImage: 64) }
      return t
    }
    let flat = texture(.type2D), stack = texture(.type2DArray), cube = texture(.typeCube)
    let world2D = "#pragma arguments\ntexture2d<float> extra;\n#pragma body\nconstexpr sampler s(address::repeat);\n_surface.diffuse = float4(extra.sample(s, _surface.position.xy).rgb, 1.0);"
    let cases: [(String, (SCNMaterial) -> Void)] = [
      ("plain colour", { _ in }),
      ("diffuse map", { $0.diffuse.contents = flat }),
      ("normal map", { $0.normal.contents = flat }),
      ("roughness map", { $0.roughness.contents = flat }),
      ("ambient occlusion map", { $0.ambientOcclusion.contents = flat }),
      ("custom 2D map, sampled by position", { $0.shaderModifiers = [.surface: world2D]; $0.setValue(SCNMaterialProperty(contents: flat), forKey: "extra") }),
      ("custom 2D array, sampled by position", { $0.shaderModifiers = [.surface: world2D.replacingOccurrences(of: "texture2d<", with: "texture2d_array<").replacingOccurrences(of: ".xy)", with: ".xy, 0)")]; $0.setValue(SCNMaterialProperty(contents: stack), forKey: "extra") }),
      ("custom cube map", { $0.shaderModifiers = [.surface: world2D.replacingOccurrences(of: "texture2d<", with: "texturecube<").replacingOccurrences(of: ".position.xy", with: ".normal.xyz")]; $0.setValue(SCNMaterialProperty(contents: cube), forKey: "extra") }),
      ("geometry text reads texcoords[0]", { $0.shaderModifiers = [.geometry: "_geometry.position.z += _geometry.texcoords[0].x * 0.0;"] }),
      ("surface text reads diffuseTexcoord", { $0.shaderModifiers = [.surface: "_surface.diffuse.rgb += _surface.diffuseTexcoord.x * 0.0;"] }),
      ("12 custom maps, sampled by position", { m in
        let names = (0..<12).map { "extra\($0)" }
        m.shaderModifiers = [.surface: "#pragma arguments\n" + names.map { "texture2d<float> \($0);" }.joined(separator: "\n") + "\n#pragma body\nconstexpr sampler s(address::repeat);\nfloat4 sum = float4(0.0);\n" + names.map { "sum += \($0).sample(s, _surface.position.xy);" }.joined(separator: "\n") + "\n_surface.diffuse = float4(sum.rgb / 12.0, 1.0);"]
        for name in names { m.setValue(SCNMaterialProperty(contents: flat), forKey: name) }
      }),
      ("surface text that names neither", { $0.shaderModifiers = [.surface: "_surface.diffuse.rgb *= 1.0;"] }),
    ]
    for (name, dress) in cases {
      var result = [Bool](), cost = [Double]()
      for withMap in [false, true] {
        let renderer = SCNRenderer(device: device, options: nil), world = SCNScene()
        renderer.scene = world
        renderer.autoenablesDefaultLighting = true
        world.background.contents = NSColor.black
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.position = SCNVector3(0, 0, 3)
        world.rootNode.addChildNode(eye)
        renderer.pointOfView = eye
        let points = [SCNVector3(-2, -2, 0), SCNVector3(2, -2, 0), SCNVector3(2, 2, 0), SCNVector3(-2, 2, 0)]
        var sources = [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: [SCNVector3](repeating: SCNVector3(0, 0, 1), count: 4))]
        if withMap { sources.append(SCNGeometrySource(textureCoordinates: [CGPoint](repeating: CGPoint(x: 0.5, y: 0.5), count: 4))) }
        let shape = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: [Int32(0), 1, 2, 0, 2, 3], primitiveType: .triangles)])
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor.white
        dress(material)
        shape.materials = [material]
        world.rootNode.addChildNode(SCNNode(geometry: shape))
        let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        what.usage = [.renderTarget, .shaderRead]
        what.storageMode = .shared
        let target = device.makeTexture(descriptor: what)!
        let deep = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: side, height: side, mipmapped: false)
        deep.usage = .renderTarget
        deep.storageMode = .private
        let depth = device.makeTexture(descriptor: deep)!
        SCNTransaction.flush()
        var spent = 0.0
        for k in 0..<30 {
          if k == 0 || k == 10 { print("@ \(name) | \(withMap ? "with" : "without") | \(k == 0 ? "first 10" : "next 20")") }
          let began = CACurrentMediaTime()
          let pass = MTLRenderPassDescriptor()
          pass.colorAttachments[0].texture = target
          pass.colorAttachments[0].loadAction = .clear
          pass.colorAttachments[0].storeAction = .store
          pass.depthAttachment.texture = depth
          pass.depthAttachment.loadAction = .clear
          pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
          let buffer = queue.makeCommandBuffer()!
          renderer.render(atTime: Double(k) / 60, viewport: CGRect(x: 0, y: 0, width: side, height: side), commandBuffer: buffer, passDescriptor: pass)
          buffer.commit()
          if k >= 10 { spent += CACurrentMediaTime() - began }
          buffer.waitUntilCompleted()
        }
        cost.append(spent * 50)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        target.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let at = (side / 2 * side + side / 2) * 4
        result.append(Int(pixels[at]) + Int(pixels[at + 1]) + Int(pixels[at + 2]) > 30)
      }
      print(name.padding(toLength: 38, withPad: " ", startingAt: 0), "without coordinates:", result[0] ? "drawn    " : "NOT DRAWN", " with:", result[1] ? "drawn    " : "NOT DRAWN", String(format: "  processor ms a picture %6.2f and %6.2f", cost[0], cost[1]))
    }
  }
}
