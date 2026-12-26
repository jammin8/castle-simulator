import Cocoa
import SceneKit

final class Watcher: NSObject, SCNSceneRendererDelegate {
  weak var next: SCNSceneRendererDelegate?
  let lock = NSLock()
  var places = [Float](), times = [Double](), stamps = [Double](), depth = 0, deepest = 0
  weak var eye: SCNNode?
  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
    depth += 1
    deepest = max(deepest, depth)
    next?.renderer?(renderer, updateAtTime: time)
    depth -= 1
  }
  func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
    lock.withLock {
      places.append(eye?.presentation.simdPosition.x ?? 0)
      times.append(CACurrentMediaTime())
      stamps.append(time)
    }
    next?.renderer?(renderer, willRenderScene: scene, atTime: time)
  }
  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
    next?.renderer?(renderer, didRenderScene: scene, atTime: time)
  }
}

func processor() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }

@main
final class Check: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    let check = Check()
    app.setActivationPolicy(.accessory)
    app.delegate = check
    app.run()
  }
  let arguments = CommandLine.arguments
  func value(_ name: String, _ other: Double) -> Double {
    arguments.compactMap { $0.hasPrefix("--\(name)=") ? Double($0.dropFirst(name.count + 3)) : nil }.first ?? other
  }
  var window: NSWindow!
  var view: SCNView!
  let eye = SCNNode()
  var movers = [SCNNode]()
  let watcher = Watcher()
  var pace: Pace?
  var timer: Timer?, guardian: Timer?
  var previous = 0.0, place = 0.0
  var walls = [Double](), works = [Double]()
  var modes = ["timer", "pace", "stamp", "governed", "dropped"]
  var good = true

  func applicationDidFinishLaunching(_ note: Notification) {
    let rect = NSRect(x: 0, y: 0, width: 900, height: 560)
    window = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "Pace check"
    view = SCNView(frame: rect, options: nil)
    window.contentView = view
    let world = SCNScene()
    view.scene = world
    view.preferredFramesPerSecond = 60
    view.isPlaying = true
    eye.camera = SCNCamera()
    eye.camera?.zFar = 500
    eye.position = SCNVector3(0, 4, 30)
    world.rootNode.addChildNode(eye)
    view.pointOfView = eye
    watcher.eye = eye
    let turns = Int(value("weight", 60))
    for i in 0..<Int(value("nodes", 600)) {
      let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
      box.firstMaterial?.diffuse.contents = NSColor(hue: Double(i % 97) / 97, saturation: 0.5, brightness: 0.8, alpha: 1)
      let node = SCNNode(geometry: box)
      node.position = SCNVector3(Double(i % 40) * 2 - 40, Double(i / 40) - 4, Double(i % 7) * -3)
      world.rootNode.addChildNode(node)
      movers.append(node)
    }
    let back = SCNPlane(width: 400, height: 200)
    back.firstMaterial?.lightingModel = .constant
    back.firstMaterial?.shaderModifiers = [.fragment: "float s=0.0; for(int i=0;i<\(turns * 10);i++){ s=fract(sin(s*12.9+_surface.diffuseTexcoord.x*78.2+float(i))*437.5); } _output.color=float4(s*0.2,s*0.3,0.3,1.0);"]
    let wall = SCNNode(geometry: back)
    wall.position = SCNVector3(0, 0, -40)
    world.rootNode.addChildNode(wall)
    window.setFrameOrigin(NSPoint(x: 20, y: 20))
    window.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.next() }
  }

  func turn(_ now: Double) {
    let start = CACurrentMediaTime(), work = processor()
    let dt = min(0.5, max(0, now - previous))
    previous = now
    place += dt
    SCNTransaction.disableActions = true
    eye.simdPosition = SIMD3(Float(place), 4, 30)
    for (i, node) in movers.enumerated() where i % 3 == 0 { node.eulerAngles.y = place + Double(i) }
    SCNTransaction.flush()
    walls.append((CACurrentMediaTime() - start) * 1000)
    works.append(processor() - work)
  }

  func next() {
    guard !modes.isEmpty else {
      print(good ? "PASS" : "FAIL")
      exit(good ? 0 : 1)
    }
    let mode = modes.removeFirst()
    previous = mode == "stamp" ? 0 : CACurrentMediaTime()
    place = 0
    watcher.next = nil
    view.delegate = nil
    if mode == "timer" {
      let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.turn(CACurrentMediaTime()) }
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
      view.delegate = watcher
    } else {
      timer?.invalidate()
      view.delegate = watcher
      let pace = Pace { [weak self] time in self?.turn(mode == "stamp" ? time : CACurrentMediaTime()) }
      pace.start(view)
      if mode != "dropped" { watcher.next = pace }
      view.delegate = watcher
      self.pace = pace
      if mode == "governed" {
        guardian = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
          guard let self, self.view.delegate !== self.watcher else { return }
          self.watcher.next = self.view.delegate
          self.view.delegate = self.watcher
        }
        RunLoop.main.add(guardian!, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pace.start(self.view) }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
      self.watcher.lock.withLock { self.watcher.places = []; self.watcher.times = []; self.watcher.stamps = [] }
      self.walls = []
      self.works = []
      DispatchQueue.main.asyncAfter(deadline: .now() + self.value("seconds", 6)) { self.report(mode) }
    }
  }

  func report(_ mode: String) {
    let (places, times) = watcher.lock.withLock { (watcher.places, watcher.times) }
    let span = times.last! - times.first!
    let steps = zip(places.dropFirst(), places).map { Double($0 - $1) }
    let mean = steps.reduce(0, +) / Double(steps.count)
    let still = Double(steps.filter { $0 < mean * 0.05 }.count) / Double(steps.count) * 100
    let double = Double(steps.filter { $0 > mean * 1.6 }.count) / Double(steps.count) * 100
    let uneven = (steps.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(steps.count)).squareRoot() / mean * 100
    let sorted = walls.sorted()
    func f(_ v: Double) -> String { String(format: "%.1f", v) }
    print(mode, "pictures/s", f(Double(places.count) / span), "turns/s", f(Double(walls.count) / span),
      "still%", f(still), "double%", f(double), "uneven%", f(uneven),
      "turn wall ms mean", f(walls.reduce(0, +) / Double(walls.count)), "p95", f(sorted[sorted.count * 95 / 100]),
      "cpu", String(format: "%.2f", works.reduce(0, +) / Double(works.count)), "deepest", watcher.deepest)
    if mode != "timer", still > 10 || watcher.deepest > 1 { good = false }
    guardian?.invalidate()
    pace?.stop()
    pace = nil
    next()
  }
}
