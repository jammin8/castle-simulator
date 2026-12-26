import AppKit
import Metal
import SceneKit

final class Hook: NSObject, SCNSceneRendererDelegate {
  var at = "", job: () -> Void = {}
  func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) { if at == "updateAtTime" { job() } }
  func renderer(_ r: SCNSceneRenderer, didApplyAnimationsAtTime t: TimeInterval) { if at == "didApplyAnimations" { job() } }
  func renderer(_ r: SCNSceneRenderer, didSimulatePhysicsAtTime t: TimeInterval) { if at == "didSimulatePhysics" { job() } }
  func renderer(_ r: SCNSceneRenderer, willRenderScene s: SCNScene, atTime t: TimeInterval) { if at == "willRenderScene" { job() } }
}

@main
struct Check {
  static func main() {
    for place in ["before render, flushed", "action", "action, no transaction", "action, flushed", "updateAtTime", "updateAtTime, no transaction", "didApplyAnimations", "didSimulatePhysics", "willRenderScene"] { run(place) }
  }

  static func run(_ place: String) {
    let hook = Hook(), plain = place.contains("no transaction"), flushed = place.contains("flushed")
    let device = MTLCreateSystemDefaultDevice()!, side = 64
    let renderer = SCNRenderer(device: device, options: nil)
    let world = SCNScene()
    renderer.scene = world
    let eye = SCNNode()
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 5)
    world.rootNode.addChildNode(eye)
    renderer.pointOfView = eye
    world.background.contents = NSColor.black
    var points = [SCNVector3](), order = [Int32]()
    for k in 0..<2 {
      let x = k == 0 ? -1.2 : 1.2
      let base = Int32(points.count)
      points += [SCNVector3(x - 1, -1, 0), SCNVector3(x + 1, -1, 0), SCNVector3(x + 1, 1, 0), SCNVector3(x - 1, 1, 0)]
      order += [base, base + 1, base + 2, base, base + 2, base + 3]
    }
    let element = SCNGeometryElement(indices: order, primitiveType: .triangles)
    let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: points)], elements: [element])
    shape.firstMaterial?.lightingModel = .constant
    shape.firstMaterial?.diffuse.contents = NSColor.white
    let near = SCNNode(geometry: shape), flag = SCNNode(geometry: SCNPlane(width: 1, height: 0.8))
    flag.geometry?.firstMaterial?.lightingModel = .constant
    flag.geometry?.firstMaterial?.diffuse.contents = NSColor.white
    flag.position = SCNVector3(0, 1.8, 0)
    world.rootNode.addChildNode(near)
    world.rootNode.addChildNode(flag)
    let runner = SCNNode(), ball = SCNNode(geometry: SCNPlane(width: 1, height: 0.8))
    ball.geometry?.firstMaterial?.lightingModel = .constant
    ball.geometry?.firstMaterial?.diffuse.contents = NSColor.white
    ball.position = SCNVector3(-50, -1.8, 0)
    runner.addChildNode(ball)
    world.rootNode.addChildNode(runner)
    var frame = 0, onMain = 0, runs = 0
    let job = {
      runs += 1
      if Thread.isMainThread { onMain += 1 }
      if !plain {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
      }
      element.primitiveRange = NSRange(location: 0, length: frame % 2 == 0 ? 2 : 4)
      flag.isHidden = frame % 2 == 0
      runner.simdPosition.x = frame % 2 == 0 ? 0 : 50
      if !plain { SCNTransaction.commit() }
      if flushed { SCNTransaction.flush() }
    }
    if place.hasPrefix("action") { runner.runAction(.repeatForever(SCNAction.customAction(duration: 3600) { _, _ in job() })) }
    hook.job = job
    hook.at = place.components(separatedBy: ",")[0]
    renderer.delegate = hook
    SCNTransaction.flush()
    let queue = device.makeCommandQueue()!
    let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
    what.usage = [.renderTarget, .shaderRead]
    what.storageMode = .shared
    let target = device.makeTexture(descriptor: what)!
    var range = [0, 0], hidden = [0, 0], moved = [0, 0]
    let done = DispatchSemaphore(value: 0)
    Thread {
      for k in 0..<60 {
        frame = k
        if place.hasPrefix("before") { job() }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let buffer = queue.makeCommandBuffer()!
        renderer.render(atTime: 1 + Double(k) / 60, viewport: CGRect(x: 0, y: 0, width: side, height: side), commandBuffer: buffer, passDescriptor: pass)
        buffer.commit()
        buffer.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        target.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        func lit(_ x: Double, _ y: Double) -> Bool {
          let p = eye.simdPosition, focal = Double(side) / 2 / tan(30 * .pi / 180)
          let column = Int(Double(side) / 2 + x / Double(p.z) * focal), row = Int(Double(side) / 2 - y / Double(p.z) * focal)
          return pixels[(row * side + column) * 4] > 100
        }
        guard k >= 10 else { continue }
        range[lit(1.2, 0) == (k % 2 == 1) ? 0 : 1] += 1
        moved[lit(0, -1.8) == (k % 2 == 1) ? 0 : 1] += 1
        hidden[lit(0, 1.8) == (k % 2 == 1) ? 0 : 1] += 1
      }
      done.signal()
    }.start()
    while done.wait(timeout: .now()) != .success { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    print(place.padding(toLength: 32, withPad: " ", startingAt: 0), "ran \(runs), on main \(onMain) | right/late: index range \(range[0])/\(range[1]), isHidden \(hidden[0])/\(hidden[1]), position \(moved[0])/\(moved[1])")
  }
}
