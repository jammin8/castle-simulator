import AppKit
import Metal
import QuartzCore
import SceneKit

@main
struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let side = 32
  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let queue = device.makeCommandQueue()!
    func surface(_ format: MTLPixelFormat, _ mode: MTLStorageMode) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: false)
      d.usage = .renderTarget
      d.storageMode = mode
      return device.makeTexture(descriptor: d)!
    }
    let color = surface(.rgba16Float, .shared), depth = surface(.depth32Float, .private)

    func world(_ what: String) -> (SCNRenderer, SCNScene) {
      let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: device, options: nil)
      eye.camera = SCNCamera()
      eye.position = SCNVector3(0, 0, 3)
      scene.rootNode.addChildNode(eye)
      scene.background.contents = NSColor.black
      renderer.scene = scene
      renderer.pointOfView = eye
      let board = SCNNode(geometry: SCNPlane(width: 8, height: 8))
      let m = board.geometry!.firstMaterial!
      m.lightingModel = .constant
      scene.rootNode.addChildNode(board)
      switch what {
      case "surface": m.shaderModifiers = [.fragment: "_output.color = float4(fract(scn_frame.time), fmod(floor(scn_frame.time), 1024.0), floor(scn_frame.time / 1024.0), 1.0);"]
      case "geometry": m.shaderModifiers = [.geometry: "#pragma varyings\nfloat clock;\n#pragma body\nout.clock = scn_frame.time;", .fragment: "_output.color = float4(fract(in.clock), fmod(floor(in.clock), 1024.0), floor(in.clock / 1024.0), 1.0);"]
      case "sprites":
        board.isHidden = true
        let p = SCNParticleSystem()
        p.birthRate = 400
        p.particleLifeSpan = 1
        p.particleVelocity = 1
        p.spreadingAngle = 180
        p.particleSize = 0.2
        p.particleColor = .white
        p.warmupDuration = 1
        scene.rootNode.addParticleSystem(p)
      case "action":
        m.diffuse.contents = NSColor.red
        board.geometry = SCNPlane(width: 1, height: 1)
        board.geometry!.firstMaterial = m
        board.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: 3, duration: 1)))
      default:
        m.diffuse.contents = NSColor.red
        board.geometry = SCNPlane(width: 1, height: 1)
        board.geometry!.firstMaterial = m
        let spin = CABasicAnimation(keyPath: "eulerAngles.z")
        spin.toValue = 6
        spin.duration = 2
        spin.repeatCount = .infinity
        board.addAnimation(spin, forKey: nil)
      }
      return (renderer, scene)
    }

    func picture(_ renderer: SCNRenderer, _ time: Double) -> [Float] {
      SCNTransaction.flush()
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = color
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.depthAttachment.texture = depth
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
      let buffer = queue.makeCommandBuffer()!
      renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: side, height: side), commandBuffer: buffer, passDescriptor: pass)
      buffer.commit()
      buffer.waitUntilCompleted()
      var out = [Float16](repeating: 0, count: side * side * 4)
      out.withUnsafeMutableBytes { color.getBytes($0.baseAddress!, bytesPerRow: side * 8, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
      return out.map(Float.init)
    }
    func clock(_ p: [Float]) -> Double {
      let i = (side / 2 * side + side / 2) * 4
      return Double(p[i]) + Double(p[i + 1]) + Double(p[i + 2]) * 1024
    }
    func apart(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).map { abs($0 - $1) }.max()! }

    let start = CACurrentMediaTime()
    print("clock of the Mac now \(start)")
    for (label, base) in [("from 100 s", 100.0), ("from the Mac's clock", start), ("from 20 days", 1_728_000.0)] {
      for what in ["surface", "geometry"] {
        let (renderer, scene) = world(what)
        for k in 0..<5 { _ = picture(renderer, base + Double(k) / 60) }
        let seen = (5..<9).map { k in clock(picture(renderer, base + Double(k) / 60)) }
        let steps = zip(seen.dropFirst(), seen).map { String(format: "%.2f", ($0 - $1) * 1000) }
        let one = picture(renderer, base + 1)
        Thread.sleep(forTimeInterval: 0.3)
        let two = picture(renderer, base + 1), three = picture(renderer, base + 1)
        print("\(what) \(label): asked \(base + 8.0 / 60), shader saw \(seen.last!), steps of 16.67 ms seen as \(steps.joined(separator: " ")) ms; drawn again 0.3 s later at the same time, difference \(apart(one, two)) and \(apart(two, three))")
        _ = scene
      }
    }
    for what in ["sprites", "action", "animation"] {
      let (renderer, scene) = world(what)
      for k in 0..<30 { _ = picture(renderer, 100 + Double(k) / 60) }
      let one = picture(renderer, 100.5)
      Thread.sleep(forTimeInterval: 0.3)
      let two = picture(renderer, 100.5), next = picture(renderer, 100.7)
      let back = picture(renderer, 100.5)
      print("\(what): same time again, difference \(apart(one, two)); 0.2 s later \(apart(two, next)); back to the first time \(apart(two, back))")
      scene.isPaused = true
      let still = picture(renderer, 100.9), also = picture(renderer, 101.4)
      print("\(what), scene.isPaused, time runs on: difference \(apart(still, also))")
    }
    let (renderer, scene) = world("surface")
    _ = picture(renderer, 100)
    scene.isPaused = true
    print("surface, scene.isPaused, asked 100.5: shader saw \(clock(picture(renderer, 100.5)))")
  }
}
