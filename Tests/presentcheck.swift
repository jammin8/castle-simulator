import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

@main
struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let queue = device.makeCommandQueue()!
  static let wide = 960, high = 600
  static var bad = 0

  static func say(_ ok: Bool, _ text: String) {
    if !ok { bad += 1 }
    print(ok ? "ok  " : "BAD ", text)
  }

  static func world() -> (SCNScene, SCNNode, SCNNode) {
    let scene = SCNScene(), eye = SCNNode()
    scene.background.contents = NSColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1)
    eye.camera = SCNCamera()
    eye.camera?.zNear = 0.2
    eye.camera?.zFar = 1200
    eye.camera?.fieldOfView = 48
    eye.position = SCNVector3(0, 1.6, 0)
    scene.rootNode.addChildNode(eye)
    let moon = SCNNode()
    moon.light = SCNLight()
    moon.light?.type = .directional
    moon.light?.castsShadow = true
    moon.eulerAngles = SCNVector3(-0.9, 0.5, 0)
    scene.rootNode.addChildNode(moon)
    func add(_ g: SCNGeometry, _ p: SCNVector3, _ color: NSColor) -> SCNNode {
      g.firstMaterial?.lightingModel = .physicallyBased
      g.firstMaterial?.diffuse.contents = color
      let n = SCNNode(geometry: g)
      n.position = p
      scene.rootNode.addChildNode(n)
      return n
    }
    _ = add(SCNPlane(width: 400, height: 400), SCNVector3(0, 0, 0), .gray)
    scene.rootNode.childNodes.last?.eulerAngles = SCNVector3(-Double.pi / 2, 0, 0)
    for i in 0..<9 {
      let post = add(SCNBox(width: 0.12, height: 6, length: 0.12, chamferRadius: 0), SCNVector3(Double(i) - 4, 3, -6 - Double(i) * 3), .lightGray)
      post.eulerAngles = SCNVector3(0, 0.3, 0.07 * Double(i - 4))
    }
    let wall = add(SCNPlane(width: 3, height: 3), SCNVector3(-3, 1.6, -10), .brown)
    let fire = add(SCNSphere(radius: 0.35), SCNVector3(1.4, 1.5, -5), .black)
    fire.geometry?.firstMaterial?.lightingModel = .constant
    fire.geometry?.firstMaterial?.shaderModifiers = [.fragment: "_output.color = float4(9.0, 4.0, 1.2, 1.9);"]
    return (scene, eye, wall)
  }

  static func texture(_ format: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
  }

  static func copy(_ from: MTLTexture, _ c: MTLCommandBuffer) -> MTLBuffer {
    let size = from.pixelFormat == .rgba16Float ? 8 : 4
    let b = device.makeBuffer(length: wide * high * size, options: .storageModeShared)!
    let e = c.makeBlitCommandEncoder()!
    e.copy(from: from, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: wide, height: high, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: wide * size, destinationBytesPerImage: wide * high * size)
    e.endEncoding()
    return b
  }

  static func halves(_ b: MTLBuffer) -> [Float] {
    let p = b.contents().bindMemory(to: Float16.self, capacity: wide * high * 4)
    return (0..<wide * high * 4).map { Float(p[$0]) }
  }

  static func floats(_ b: MTLBuffer) -> [Float] {
    let p = b.contents().bindMemory(to: Float.self, capacity: wide * high)
    return (0..<wide * high).map { p[$0] }
  }

  static func shot(_ samples: Int, deep: Bool, chain: PresentChain? = nil, scene: SCNScene, eye: SCNNode, frames: Int = 1, each: (Int) -> Void = { _ in }) -> (color: [Float], depth: [Float], final: [Float], gpu: Double) {
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    let stage = PresentStage(device: device, shape: .init(width: wide, height: high, scale: 1, samples: samples, deep: deep))!
    let target = texture(.rgba16Float)
    var out = ([Float](), [Float](), [Float](), 0.0)
    for k in 0..<frames {
      each(k)
      SCNTransaction.flush()
      let c = queue.makeCommandBuffer()!
      stage.draw(renderer, at: 1 + Double(k) / 60, in: c)
      if let chain, let depth = stage.depth { chain.run(color: stage.color, depth: depth, in: c) { target } }
      let last = k == frames - 1
      let a = last ? copy(stage.color, c) : nil, b = last ? stage.depth.map { copy($0, c) } : nil, f = last && chain != nil ? copy(target, c) : nil
      c.commit()
      c.waitUntilCompleted()
      if let e = c.error { say(false, "graphics error \(e)") }
      if last { out = (a.map(halves) ?? [], b.map(floats) ?? [], f.map(halves) ?? [], (c.gpuEndTime - c.gpuStartTime) * 1000) }
    }
    return out
  }

  static func save(_ v: [Float], _ name: String) {
    guard let folder = CommandLine.arguments.dropFirst().first else { return }
    var bytes = [UInt8](repeating: 255, count: wide * high * 4)
    for i in 0..<wide * high { for k in 0..<3 { bytes[i * 4 + k] = UInt8(min(255, max(0, pow(max(0, v[i * 4 + k]), 1 / 2.2) * 255))) } }
    let data = CGDataProvider(data: Data(bytes) as CFData)!
    let image = CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
  }

  static let reader = try! device.makeComputePipelineState(function: device.makeLibrary(source: "#include <metal_stdlib>\nusing namespace metal; kernel void read(texture2d<float> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]], uint2 id [[thread_position_in_grid]]) { b.write(a.read(id), id); }", options: nil).makeFunction(name: "read")!)

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let (scene, eye, _) = world()
    let one = shot(1, deep: true, scene: scene, eye: eye), four = shot(4, deep: true, scene: scene, eye: eye), flat = shot(4, deep: false, scene: scene, eye: eye)
    let apart = zip(four.color, flat.color).map { abs($0 - $1) }.max()!
    say(apart == 0, "keeping the depth changes no colour: largest difference \(apart)")
    let near = 0.2, far = 1200.0
    func reach(_ d: Float) -> Double { near * far / (near + Double(d) * (far - near)) }
    let at = (high / 2) * wide + Int(Double(wide) / 2 * (1 - 0.3 / tan(24 * Double.pi / 180) * Double(high) / Double(wide)))
    say(abs(reach(four.depth[at]) - 10) < 0.05, "depth of a wall 10 m away reads \(reach(four.depth[at])) m, single sample \(reach(one.depth[at])) m")
    say(four.depth.min()! >= 0 && four.depth.max()! <= 1 && four.depth.max()! > 0, "depth from \(four.depth.min()!) to \(four.depth.max()!)")
    var wrong = 0, edge = 0
    for i in 0..<wide * high where four.depth[i] != one.depth[i] {
      edge += 1
      let r = reach(four.depth[i])
      let x = i % wide, y = i / wide
      var close = false
      for dy in -1...1 { for dx in -1...1 {
        let u = min(wide - 1, max(0, x + dx)), v = min(high - 1, max(0, y + dy))
        if abs(reach(one.depth[v * wide + u]) - r) < r * 0.2 + 0.1 { close = true }
      } }
      if !close { wrong += 1 }
    }
    say(wrong < wide * high / 2000, "depth is a real sample, never an average: \(wrong) of \(edge) differing pixels match no neighbour")
    let alpha = stride(from: 3, to: four.color.count, by: 4).map { four.color[$0] }.max()!
    say(alpha > 1.8, "the fire mark in alpha survives: \(alpha)")

    let recipe = Lens.recipe()
    guard let chain = PresentChain(device: device, source: recipe.source, plan: recipe.plan) else {
      say(false, "the lens's list does not build")
      exit(1)
    }
    let own = Lens(eye: eye, chained: false)
    chain.set(own.panel, for: "lensKnobs")
    say(chain.missing.isEmpty, "every picture the lens asks for is there, missing: \(chain.missing)")
    for n in chain.needs { print("     ", n.pass, "->", n.target, "reads", n.pictures.joined(separator: " ")) }
    if chain.needs.allSatisfy({ $0.pictures.isEmpty }) { say(false, "no pass reads any picture") }
    func turn(_ lens: Lens) -> (Int) -> Void { { k in lens.update(focus: SIMD3(0, 1.5, -10), distance: 10, time: 1 + Double(k) / 60, dt: 1 / 60) } }
    let ours = shot(1, deep: true, chain: chain, scene: scene, eye: eye, frames: 40, each: turn(own))
    let smooth = shot(4, deep: true, chain: chain, scene: scene, eye: eye, frames: 40, each: turn(own))
    for name in Set(chain.needs.map(\.target)).sorted() {
      guard let from = chain.picture(name) else { continue }
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: from.width, height: from.height, mipmapped: false)
      d.usage = [.shaderWrite]
      d.storageMode = .shared
      let to = device.makeTexture(descriptor: d)!, c = queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
      e.setComputePipelineState(reader)
      e.setTextures([from, to], range: 0..<2)
      e.dispatchThreads(MTLSize(width: from.width, height: from.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
      e.endEncoding()
      c.commit()
      c.waitUntilCompleted()
      var v = [SIMD4<Float>](repeating: .zero, count: from.width * from.height)
      v.withUnsafeMutableBytes { to.getBytes($0.baseAddress!, bytesPerRow: from.width * 16, from: MTLRegionMake2D(0, 0, from.width, from.height), mipmapLevel: 0) }
      print("     ", name, from.width, from.height, "mean", v.reduce(.zero, +) / Float(v.count))
    }
    func mean(_ v: [Float]) -> Float { v.reduce(0, +) / Float(max(1, v.count)) }
    print("      scene behind the lens: colour mean", mean(ours.color), "top", ours.color.max()!, "depth top", ours.depth.max()!, "| alone:", mean(one.color), one.color.max()!, one.depth.max()!)
    if let panel = own.panel {
      var v = [SIMD4<Float>](repeating: .zero, count: panel.width)
      v.withUnsafeMutableBytes { panel.getBytes($0.baseAddress!, bytesPerRow: panel.width * 16, from: MTLRegionMake2D(0, 0, panel.width, 1), mipmapLevel: 0) }
      print("      settings picture \(panel.width) wide, usage \(panel.usage.rawValue), storage \(panel.storageMode.rawValue): \(v.prefix(9))")
    }
    let first = shot(1, deep: true, chain: chain, scene: scene, eye: eye, frames: 1)
    print("      one picture only: final mean", mean(first.final), "colour", mean(first.color))
    save(ours.final, "ours-1")
    save(smooth.final, "ours-4")

    let theirs = Lens(eye: eye)
    let plain = shot(1, deep: false, scene: scene, eye: eye, frames: 40, each: turn(theirs))
    save(plain.color, "technique-1")
    eye.camera?.technique = nil
    var sum = 0.0, most: Float = 0, off = 0
    for i in 0..<wide * high { for k in 0..<3 {
      let d = abs(min(1, ours.final[i * 4 + k]) - min(1, plain.color[i * 4 + k]))
      sum += Double(d)
      most = max(most, d)
      if d > 4.0 / 255 { off += 1 }
    } }
    let mean = sum / Double(wide * high * 3)
    say(mean < 0.002 && off < wide * high * 3 / 200, "lens by our runner against SceneKit's: mean difference \(mean), largest \(most), \(off) of \(wide * high * 3) values off by more than 4/255")
    print("graphics time of one picture, not a quiet Mac: ours \(ours.gpu) ms, 4 samples \(smooth.gpu) ms, SceneKit's \(plain.gpu) ms")
    exit(bad == 0 ? 0 : 1)
  }
}
