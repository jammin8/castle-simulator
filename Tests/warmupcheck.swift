import AppKit
import Metal
import QuartzCore
import SceneKit

@main
struct Check {
  static var bad = 0
  static let count: () -> Int = {
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "texts_count") else { return { -1 } }
    let call = unsafeBitCast(f, to: (@convention(c) () -> Int32).self)
    return { Int(call()) }
  }()

  static func say(_ ok: Bool, _ text: String) {
    if !ok { bad += 1 }
    print(ok ? "ok  " : "BAD ", text)
  }

  static func look(_ name: String) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.shaderModifiers = [.surface: "_surface.roughness = 0.5; // \(name) \(UUID().uuidString)"]
    return m
  }

  static func box(_ name: String) -> SCNNode {
    let node = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
    node.geometry?.materials = [look(name)]
    node.name = name
    return node
  }

  static func fan(_ name: String) -> (SCNNode, SCNGeometryElement) {
    let g = SCNGeometry(sources: [SCNGeometrySource(vertices: [SCNVector3(0, 0, 0), SCNVector3(1, 0, 0), SCNVector3(0, 1, 0)]), SCNGeometrySource(normals: [SCNVector3](repeating: SCNVector3(0, 0, 1), count: 3))], elements: [SCNGeometryElement(indices: [Int32(0), 1, 2], primitiveType: .triangles)])
    g.materials = [look(name)]
    g.shaderModifiers = [.geometry: "#pragma arguments\ntexture2d<float, access::read> \(name)Bones; float \(name)Lean;\n#pragma body\n_geometry.position.x += \(name)Bones.read(uint2(0, 0)).x * \(name)Lean; // \(UUID().uuidString)"]
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 1, height: 1, mipmapped: false)
    g.setValue(SCNMaterialProperty(contents: MTLCreateSystemDefaultDevice()!.makeTexture(descriptor: d)!), forKey: "\(name)Bones")
    g.setValue(NSNumber(value: Float(0)), forKey: "\(name)Lean")
    g.elements[0].primitiveRange = NSRange(location: 0, length: 0)
    return (SCNNode(geometry: g), g.elements[0])
  }

  static func chart(_ name: String) -> SCNNode {
    let node = box(name)
    node.geometry?.firstMaterial?.shaderModifiers = [.surface: "#pragma arguments\ntexture2d<float, access::sample> \(name)Map;\nfloat \(name)Depth;\n#pragma body\nconstexpr sampler tap(filter::linear);\n_surface.diffuse.rgb = \(name)Map.sample(tap, _surface.diffuseTexcoord).rgb * \(name)Depth; // \(UUID().uuidString)"]
    return node
  }

  static func paper() -> SCNMaterialProperty {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 4, mipmapped: false)
    return SCNMaterialProperty(contents: MTLCreateSystemDefaultDevice()!.makeTexture(descriptor: d)!)
  }

  static func limb(_ name: String) -> SCNNode {
    let points = [SCNVector3(0, 0, 0), SCNVector3(1, 0, 0), SCNVector3(0, 1, 0)]
    let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: [SCNVector3](repeating: SCNVector3(0, 0, 1), count: 3))], elements: [SCNGeometryElement(indices: [Int32(0), 1, 2], primitiveType: .triangles)])
    g.materials = [look(name)]
    let bones = [SCNNode(), SCNNode()], node = SCNNode(geometry: g)
    func source(_ data: Data, _ semantic: SCNGeometrySource.Semantic, _ floats: Bool, _ bytes: Int) -> SCNGeometrySource {
      SCNGeometrySource(data: data, semantic: semantic, vectorCount: 3, usesFloatComponents: floats, componentsPerVector: 4, bytesPerComponent: bytes, dataOffset: 0, dataStride: 4 * bytes)
    }
    let weights = [Float](repeating: 0.25, count: 12).withUnsafeBufferPointer { Data(buffer: $0) }, indices = [UInt16](repeating: 0, count: 12).withUnsafeBufferPointer { Data(buffer: $0) }
    node.skinner = SCNSkinner(baseGeometry: g, bones: bones, boneInverseBindTransforms: [NSValue](repeating: NSValue(scnMatrix4: SCNMatrix4Identity), count: 2), boneWeights: source(weights, .boneWeights, true, 4), boneIndices: source(indices, .boneIndices, false, 2))
    bones.forEach(node.addChildNode)
    node.name = name
    return node
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    guard count() >= 0 else { print("run it with Build/Processor/texts.dylib"); exit(2) }
    _ = NSApplication.shared
    let scene = SCNScene(), eye = SCNNode(), sun = SCNNode(), root = scene.rootNode
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 14)
    sun.light = SCNLight()
    sun.light?.type = .directional
    sun.light?.castsShadow = true
    root.addChildNode(eye)
    root.addChildNode(sun)
    let open = box("open"), hidden = box("hidden"), below = SCNNode(), child = box("child"), faded = box("faded"), (empty, element) = fan("empty"), bony = limb("bony"), dark = chart("dark"), plain = chart("plain")
    dark.isHidden = true
    bony.isHidden = true
    hidden.isHidden = true
    below.isHidden = true
    below.addChildNode(child)
    faded.opacity = 0
    for (i, n) in [open, hidden, below, faded, empty, bony, dark, plain].enumerated() {
      n.position = SCNVector3(Double(i) * 1.6 - 4, 0, 0)
      root.addChildNode(n)
    }
    let early = look("early"), late = look("late"), coat = look("coat")
    Warmup.also(bony.geometry!, [coat])
    Warmup.also(open.geometry!, [early])
    let view = SCNView(frame: NSRect(x: 0, y: 0, width: 200, height: 140), options: nil)
    view.scene = scene
    view.pointOfView = eye
    SCNTransaction.flush()
    let from = CACurrentMediaTime()
    if CommandLine.arguments.contains("--beside") {
      var told = [Double](), done = false, beat = CACurrentMediaTime(), stop = 0.0
      Warmup.begin(view, scene, told: { told.append($0) }) { done = true }
      while !done, CACurrentMediaTime() - from < 20 {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.004))
        stop = max(stop, CACurrentMediaTime() - beat)
        beat = CACurrentMediaTime()
      }
      say(done && told.last == 1 && told == told.sorted() && told.count > 1, "the share climbs to 1: \(told)")
      say(stop < 0.3, "the main thread goes on: longest stop \(Int(stop * 1000)) ms")
    } else {
      Warmup.run(view, scene, waiting: true)
    }
    print("      \(Warmup.made) stand-ins, \(count()) built in \(Int((CACurrentMediaTime() - from) * 1000)) ms")
    say(root.childNode(withName: "warmup", recursively: true) == nil, "the stand-ins are gone again")
    func step(_ name: String, _ change: () -> Void) {
      let before = count()
      change()
      SCNTransaction.flush()
      _ = view.snapshot()
      _ = view.snapshot()
      say(count() == before, "\(name): \(count() - before) built while drawing")
    }
    step("the first picture") {}
    step("a hidden object appears") { hidden.isHidden = false }
    step("an object under a hidden one appears") { below.isHidden = false }
    step("an empty mesh is filled") { element.primitiveRange = NSRange(location: 0, length: 1) }
    step("a clear object fades in") { faded.opacity = 0.5 }
    step("and is solid") { faded.opacity = 1 }
    step("a mesh with bones appears") { bony.isHidden = false }
    step("and takes a look handed over") { bony.geometry?.materials = [coat] }
    step("a hidden object gets its picture later and appears") {
      dark.geometry?.firstMaterial?.setValue(paper(), forKey: "darkMap")
      dark.isHidden = false
    }
    step("a visible object gets its picture later") { plain.geometry?.firstMaterial?.setValue(paper(), forKey: "plainMap") }
    step("a look handed over is put on") { open.geometry?.materials = [early] }
    Warmup.also(open.geometry!, [late])
    let until = Date(timeIntervalSinceNow: 8)
    while Date() < until, Warmup.batches == 0 || root.childNode(withName: "warmup", recursively: true) != nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
    say(Warmup.batches == 1, "a look handed over during play is built on its own: \(Warmup.batches) round")
    step("and is put on") { open.geometry?.materials = [late] }
    let before = count()
    let stranger = box("stranger")
    stranger.position = SCNVector3(0, 2, 0)
    root.addChildNode(stranger)
    SCNTransaction.flush()
    _ = view.snapshot()
    say(count() > before, "the count works: an object nobody handed over is built while drawing (\(count() - before))")
    exit(bad == 0 ? 0 : 1)
  }
}
