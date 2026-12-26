import AppKit
import Metal
import SceneKit
import simd

@main
private struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let queue = device.makeCommandQueue()!

  static func texture(_ format: MTLPixelFormat, _ wide: Int, _ high: Int, _ mode: MTLStorageMode) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = mode
    return device.makeTexture(descriptor: d)!
  }

  static func save(_ t: MTLTexture, _ path: String) {
    let w = t.width, h = t.height
    var v = [Float16](repeating: 0, count: w * h * 4), out = [UInt8](repeating: 255, count: w * h * 4)
    v.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
    for i in v.indices where i % 4 < 3 {
      let x = min(1, max(0, Float(v[i])))
      out[i] = UInt8((x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5)
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let image = out.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! }
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let words = Array(CommandLine.arguments.dropFirst()), out = words[0], away = Float(words[1])!, blow = Float(words[2])!, shots = Int(words[3])!
    let mode = words.count > 4 ? words[4] : "picture"
    let large = mode != "picture", wide = large ? 2560 : 900, high = large ? 1600 : 900
    let scene = SCNScene(), eye = SCNNode()
    scene.background.contents = NSColor(red: 0.004, green: 0.006, blue: 0.011, alpha: 1)
    eye.camera = SCNCamera()
    eye.camera!.zNear = 0.2
    eye.camera!.zFar = 900
    eye.camera!.fieldOfView = large ? 48 : 30
    scene.rootNode.addChildNode(eye)
    let wall = SCNNode(geometry: SCNBox(width: 80, height: 14, length: 1, chamferRadius: 0))
    wall.position = SCNVector3(0, 5, 0.5)
    wall.geometry!.firstMaterial!.lightingModel = .physicallyBased
    wall.geometry!.firstMaterial!.diffuse.contents = NSColor(white: Double(ProcessInfo.processInfo.environment["WALL"] ?? "0.12")!, alpha: 1)
    wall.geometry!.firstMaterial!.roughness.contents = 0.9
    scene.rootNode.addChildNode(wall)
    Air.shared.update(blow: SIMD2(blow, 0), gust: 0.2, dt: 5)
    let beacons = Beacons(scene)
    if words.count > 5, let node = scene.rootNode.childNode(withName: "beacon-fire", recursively: true), let text = try? String(contentsOfFile: words[5], encoding: .utf8) {
      let parts = text.components(separatedBy: "//FRAGMENT\n")
      node.geometry!.firstMaterial!.shaderModifiers = [.geometry: parts[0].replacingOccurrences(of: "//AIR", with: Air.metal), .fragment: parts[1]]
      if parts.count > 2, let coals = scene.rootNode.childNode(withName: "beacon-coals", recursively: true) { coals.geometry!.firstMaterial!.shaderModifiers = [.fragment: parts[2]] }
    }
    if mode == "none", let coals = scene.rootNode.childNode(withName: "beacon-coals", recursively: true) { coals.isHidden = true }
    if mode == "none" { scene.rootNode.childNode(withName: "beacon-fire", recursively: true)!.isHidden = true }
    let lamp = SCNNode()
    lamp.light = LightScale.flame(LightScale.torchCandela)
    lamp.simdPosition = SIMD3(3.89, 5.8, 3)
    scene.rootNode.addChildNode(lamp)
    let aim = SIMD3<Float>(3.89, 5.75, 2.96)
    eye.simdPosition = aim + SIMD3(away * 0.35, away * (Float(ProcessInfo.processInfo.environment["RISE"] ?? "") ?? -0.08), away * 0.93)
    eye.simdLook(at: aim, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    let lens = Lens(eye: eye)
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    let target = texture(.rgba16Float, wide, high, .shared), deep = texture(.depth32Float, wide, high, .private)
    var clock = 20.0
    func draw() -> Double {
      clock += 1 / 60
      beacons.update(clock)
      lens.update(focus: aim, distance: Double(away), time: clock, dt: 1 / 60)
      SCNTransaction.flush()
      let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
      p.colorAttachments[0].texture = target
      p.colorAttachments[0].loadAction = .clear
      p.colorAttachments[0].storeAction = .store
      p.depthAttachment.texture = deep
      p.depthAttachment.loadAction = .clear
      p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
      renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
      c.commit()
      c.waitUntilCompleted()
      return (c.gpuEndTime - c.gpuStartTime) * 1000
    }
    for _ in 0..<90 { _ = draw() }
    if mode == "time" || mode == "none" {
      let all = (0..<150).map { _ in draw() }.sorted()
      print(String(format: "gpu ms: least %.3f, quarter %.3f, middle %.3f", all[0], all[37], all[75]))
      return
    }
    for k in 0..<shots {
      for _ in 0..<(Int(ProcessInfo.processInfo.environment["STEP"] ?? "") ?? 13) { _ = draw() }
      save(target, "\(out)-\(k).png")
    }
    print("ready", lens.ready)
  }
}
