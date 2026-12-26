import Cocoa
import SceneKit

let scarlet = NSColor(srgbRed: 1, green: 0.36, blue: 0.23, alpha: 1)
let jade = NSColor(srgbRed: 0.24, green: 0.91, blue: 0.84, alpha: 1)
let gold = NSColor(srgbRed: 0.99, green: 0.82, blue: 0.51, alpha: 1)

final class Field: SCNView {
  let world = SCNScene()
  let eye = SCNNode()
  lazy var desk = EyeDesk(eye: eye, pose: EyePose(at: SIMD3(0, 40, 100), turn: 0, tilt: -0.3))
  let objective = SCNNode()
  var troops = [SCNNode]()
  private var troopKinds = [Int]()
  private var troopPool = [[SCNNode]](repeating: [], count: 6)
  lazy var gates = SiegeGates(root:world.rootNode)
  lazy var atmosphere = Atmosphere(root:world.rootNode)
  lazy var storm = Storm(scene:world,eye:eye)
  lazy var grass = Understory(root:world.rootNode)
  lazy var beacons = Beacons(world)
  lazy var clouds = CloudView(scene:world,eye:eye)
  lazy var skies = SkyCycle(world)
  var sky = Weather(seed: 1)
  var ahead = 0.0
  var air: WeatherState { ahead > 0 ? sky.forecast(ahead) : sky.state }
  var night = 0.0
  lazy var engines = Engines(root:world.rootNode)
  lazy var collapse = Collapse(root:world.rootNode)
  lazy var volleys = Volleys(world.rootNode)
  var structures = [SCNNode]()
  var lastWeather = -1.0
  var lastAir = -1.0
  static let cloudy = !CommandLine.arguments.contains("--clear")
  var cleanView = false
  var rings = [SCNNode]()
  private var ringPool = [SCNNode]()
  private lazy var ringGeometry: SCNTorus = {
    let loop = SCNTorus(ringRadius: 3.95, pipeRadius: 0.09)
    loop.firstMaterial?.lightingModel = .constant
    loop.firstMaterial?.diffuse.contents = gold
    return loop
  }()
  var effects = SCNNode()
  var focusX = 0.0, focusZ = 4.0, angle = 0.32, pitch = 0.32, distance = 105.0
  var rise = 0.0
  var sweeping = false
  var guided = false
  private var lookBase: Double { min(2.0, 0.63 + distance * 0.035) }
  var pose: CameraPose {
    get { CameraPose(x: focusX, z: focusZ, rise: lookBase + rise, angle: angle, pitch: pitch, distance: distance) }
    set {
      focusX = newValue.x
      focusZ = newValue.z
      angle = newValue.angle
      pitch = newValue.pitch
      distance = newValue.distance
      rise = newValue.rise - lookBase
    }
  }
  func fly(_ next: CameraPose) {
    sweeping = false
    pose = Flight.settle(next, ground: { Double(groundHeight(Float($0), Float($1))) }, floor: cameraFloor)
    aim()
  }
  func cameraFloor(_ x: Double, _ z: Double) -> Double {
    max(Double(groundHeight(Float(x), Float(z))) + 1.5, fortressClearance(x: x, z: z, margin: 0.8))
  }
  var lastSync = -1.0
  var stage: Stage?
  private var warmed = false
  var parts: PartList?
  static let form = CommandLine.arguments.first { $0.hasPrefix("--form=") }.map { String($0.dropFirst(7)) }
  func showForm() {
    guard let form = Field.form else { return }
    let clay = SCNMaterial()
    clay.lightingModel = .lambert
    clay.diffuse.contents = NSColor(white: 0.62, alpha: 1)
    clay.isDoubleSided = true
    clay.fillMode = form == "wire" ? .lines : .fill
    world.rootNode.enumerateHierarchy { node, _ in
      if node.light != nil { node.light = nil }
      guard let g = node.geometry else { return }
      let solid = g.sources(for: .normal).count > 0 && g.materials.allSatisfy { $0.blendMode == .alpha || $0.blendMode == .replace } && g.program == nil
      if solid && node.renderingOrder < 5 { g.materials = [clay] } else { node.isHidden = true }
    }
    let sun = SCNNode()
    sun.light = SCNLight()
    sun.light?.type = .directional
    sun.light?.intensity = 800
    sun.light?.castsShadow = form != "wire"
    sun.light?.maximumShadowDistance = 500
    sun.light?.shadowMapSize = CGSize(width: 4096, height: 4096)
    sun.eulerAngles = SCNVector3(-0.9, 0.7, 0)
    world.rootNode.addChildNode(sun)
    let fill = SCNNode()
    fill.light = SCNLight()
    fill.light?.type = .ambient
    fill.light?.intensity = 420
    world.rootNode.addChildNode(fill)
    world.fogEndDistance = 0
    world.background.contents = NSColor(white: 0.86, alpha: 1)
    world.lightingEnvironment.contents = nil
    technique = nil
    eye.camera?.wantsHDR = false
  }
  var pictureSize: CGSize {
    guard let scale = layer?.contentsScale, scale > 0 else { return convertToBacking(bounds).size }
    return CGSize(width: bounds.width * scale, height: bounds.height * scale)
  }
  func loadParts() {
    var host = PartHost(scene: world, eye: eye, ground: groundHeight) { [unowned self] in self.pictureSize }
    host.queue = commandQueue
    GiantPart.beasts = { $0.beasts }
    let list = PartList(PartCatalog.all, host: host)
    parts = list
    list.load()
    FlyerPart.source = { $0.beasts }
    if list.has("Machine") { engines.retire() }
  }
  private func warm() {
    guard !warmed, parts != nil, Field.form == nil else { return }
    warmed = true
    if CommandLine.arguments.contains("--cold") { return prepare([world], completionHandler: nil) }
    weather(CACurrentMediaTime())
    Warmup.run(self, world, waiting: true)
  }
  func perform(_ m: Moment) {
    SCNTransaction.disableActions = true
    MachinePart.trolls = m.trolls
    parts?.update(m)
  }
  func show(_ s: Stage, _ b: Battle) {
    SCNTransaction.disableActions = true
    stage = s
    guard s.time != lastSync else { return }
    let dt = max(0, s.time - lastSync)
    lastSync = s.time
    night = s.night
    let crowded = parts?.has("Army") ?? false
    gates.update(Array(s.gates.prefix(3)), time: s.time)
    atmosphere.fallen = Set(s.figures.lazy.filter { $0.known && $0.hp <= 0 }.map(\.id))
    atmosphere.update(b, time: s.time)
    engines.update(time: s.time)
    collapse.update(time: s.time)
    volleys.update(b, s.time)
    for f in s.figures {
      let n = troops[f.id]
      let fresh = n.isHidden || dt > 0.5
      n.isHidden = !f.shown || crowded
      rings[f.id].isHidden = true
      if crowded { continue }
      guard f.shown else { continue }
      poseArmy(n, moving: f.speed > 0.05, fighting: f.fighting, strength: f.hp)
      n.position = SCNVector3(f.x, f.y, f.z)
      let turn = f.heading + .pi - n.eulerAngles.y
      n.eulerAngles.y += atan2(sin(turn), cos(turn)) * (fresh ? 1 : min(1, dt * 4))
    }
  }

  let armies = (0..<6).map { makeArmy(attacker: $0 < 3, kind: $0 % 3) }
  func setup() {
    scene = world
    preferredFramesPerSecond = 60
    isPlaying = true
    antialiasingMode = .none
    autoenablesDefaultLighting = false
    world.rootNode.addChildNode(makeValley())
    world.rootNode.addChildNode(makeHighlands())
    let fortress = makeCitadel()
    world.rootNode.addChildNode(fortress)
    structures = (0..<8).map { i in
      let name = i<2 ? "breach\(i)" : "tower\(i-2)"
      return fortress.childNode(withName:name, recursively:true)!
    }
    world.rootNode.addChildNode(effects)
    let keep = Site.zones[Siege.keepZone]
    let zone = SCNTorus(ringRadius: Game.sieging ? keep.radius : Battle.captureRadius, pipeRadius: 0.08)
    zone.ringSegmentCount = 100
    zone.firstMaterial?.lightingModel = .constant
    zone.firstMaterial?.diffuse.contents = gold
    objective.geometry = zone
    objective.position = Game.sieging ? SCNVector3(keep.at.x, keep.height + 0.12, keep.at.z) : SCNVector3(0, 0.12, -25)
    objective.opacity = 0.74
    objective.isHidden = true
    world.rootNode.addChildNode(objective)
    lightValley(world)
    _ = skies
    _ = desk
    world.rootNode.addChildNode(eye)
    pointOfView = eye
    beacons.update(0)
    Air.shared.ground = { groundHeight($0, $1) }
    storm.update(time:0)
    aim()
    if !Game.sieging {
      _ = prepare(world, shouldAbortBlock: nil)
      for army in armies { _ = prepare(army, shouldAbortBlock: nil) }
    }
  }
  func weather(_ t: Double) {
    let step = lastAir < 0 ? 0 : min(0.1, max(0, t - lastAir))
    lastAir = t
    let now = air
    Air.shared.update(blow: SIMD2(Float(now.wind.x), Float(now.wind.y)), gust: Float(now.gust), dt: Float(step))
    SCNTransaction.disableActions = true
    if Field.cloudy {
      clouds.viewport = convertToBacking(bounds).size
      clouds.update(now, time: sky.elapsed + ahead)
    }
    if t-lastWeather > 1/50 {
        SCNTransaction.disableActions = true
        storm.rain = now.rain
        storm.flash = now.flash
        storm.strike = now.strike
        storm.moonlight = now.moonlight
        atmosphere.rain = now.rain
        atmosphere.wetness = now.wetness
        storm.update(time:t)
        SkyCycle.flash = now.flash
        skies.fit(distance:distance)
        skies.update(time:t,night:night,cover:now.cloudCover,moonlight:now.moonlight,rain:now.rain)
        beacons.update(t)
        grass.update(x:focusX,z:focusZ,distance:distance)
        lastWeather=t
    }
  }
  func aim() {
    pitch = min(1.5, max(-0.7, pitch))
    pose = Flight.bound(pose)
    let targetY = pose.rise
    let place = pose.eye
    let floor = guided ? Double(groundHeight(Float(place.x), Float(place.z))) + 0.5 : sweeping ? valleyCameraHeight(x: place.x, z: place.z, focusX: focusX, focusZ: focusZ) : cameraFloor(place.x, place.z)
    let at = SIMD3(place.x, max(place.y, floor), place.z), way = SIMD3(focusX, targetY, focusZ) - at
    let who = guided ? EyeHolder.film : .hand
    if guided { desk.give(.hand) } else { desk.take(.hand) }
    var next = desk.pose
    next.at = at
    next.turn = atan2(-way.x, -way.z)
    next.tilt = asin(max(-1, min(1, way.y / max(1e-6, simd_length(way)))))
    if !guided { next.angle += (48 - next.angle) * 0.12 }
    desk.set(next, by: who)
  }
  func reset(_ b: Battle) {
    for (node, kind) in zip(troops, troopKinds) {
      node.isHidden = true
      troopPool[kind].append(node)
    }
    for r in rings {
      r.isHidden = true
      ringPool.append(r)
    }
    effects.childNodes.forEach { $0.removeFromParentNode() }
    troops.removeAll(keepingCapacity: true)
    troopKinds.removeAll(keepingCapacity: true)
    rings.removeAll(keepingCapacity: true)
    lastSync = -1
    grass.reset()
    clouds.reset()
    resetMeadow()
    gates.reset()
    atmosphere.reset()
    engines.reset()
    collapse.reset()
    volleys.reset()
    structures.forEach{$0.isHidden=false}
    for u in b.units {
      let kind = (u.attacker ? 0 : 3) + u.kind
      let n: SCNNode
      if let reused = troopPool[kind].popLast() {
        n = reused
        n.isHidden = parts?.has("Army") ?? false
      } else {
        n = armies[kind].clone()
        n.isHidden = parts?.has("Army") ?? false
        world.rootNode.addChildNode(n)
      }
      troops.append(n)
      troopKinds.append(kind)
      let r: SCNNode
      if let reused = ringPool.popLast() {
        r = reused
        r.isHidden = false
      } else {
        r = SCNNode(geometry: ringGeometry)
        world.rootNode.addChildNode(r)
      }
      rings.append(r)
    }
    if stage == nil { sync(b, [], 0) }
    warm()
  }
  func target(at p: CGPoint) -> (x: Double, y: Double, z: Double)? {
    let k = 2 * tan(24 * Double.pi / 180) / bounds.height
    let local = SIMD4<Float>(Float((p.x - bounds.midX) * k), Float((p.y - bounds.midY) * k), -1, 0)
    let ray = eye.simdWorldTransform * local
    let from = eye.simdWorldPosition
    let face: Float = from.z > 0 ? 2.4 : -2.4
    if abs(ray.z) > 1e-4 {
      let d = (face - from.z) / ray.z
      let x = from.x + ray.x * d, y = from.y + ray.y * d
      if d > 0, abs(x) < 43, y > 0.2, y < 9 { return (Double(x), Double(y), Double(face)) }
    }
    guard ray.y < -1e-4 else { return nil }
    let d = -from.y / ray.y
    let x = Double(from.x + ray.x * d), z = Double(from.z + ray.z * d)
    return abs(x) < 52 && z > -40 && z < 56 ? (x, 0, z) : nil
  }
  func impact(_ hit: Artillery.Impact, time: Double) {
    let s = hit.shell
    if let i = hit.structure {
      collapse.hit(index: i, x: s.x, y: s.y, z: s.z, destroyed: hit.destroyed, time: time)
      if hit.destroyed { structures[i].isHidden = true }
    } else if abs(s.z) > 4 {
      grass.scar(x: s.x, z: s.z, radius: 3.2)
      scarMeadow(x: s.x, z: s.z, radius: 3.2)
    }
  }
  func point(_ p: SCNVector3) -> CGPoint? {
    let v = eye.simdWorldTransform.inverse * SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1)
    guard v.z < -0.55 else { return nil }
    let scale = -bounds.height / (2 * tan(24 * Double.pi / 180) * Double(v.z))
    return CGPoint(x: bounds.midX + Double(v.x) * scale, y: bounds.midY + Double(v.y) * scale)
  }
  func sync(_ b:Battle,_ selection:Set<Int>,_ time:Double) {
    SCNTransaction.disableActions = true
    for u in b.units {rings[u.id].isHidden = cleanView || !selection.contains(u.id) || u.hp <= 0}
    guard time != lastSync else {return}
    let dt = max(0,time-lastSync)
    lastSync=time
    night=min(1,max(0,time/Battle.duration))
    gates.update(b.gates,time:time)
    atmosphere.update(b,time:time)
    engines.update(time:time)
    collapse.update(time:time)
    volleys.update(b,time)
    for u in b.units {
        let n = troops[u.id]
        let old = n.position
        let spawned = n.isHidden || time == 0 || dt>0.5
        n.isHidden = u.hp<=0
        guard u.hp>0 else {continue}
        let dx = old.x-u.x, dz = old.z-u.z
        let moving = !spawned && hypot(dx,dz)>0.001
        let ramming = u.attacker && u.kind == 2 && u.z>3 && u.z<7 && b.gates[u.lane]>0
        poseArmy(n,moving:moving,fighting:u.target != nil || ramming,strength:u.hp)
        let thrust = ramming ? 0.48*pow(max(0,sin(time*3.5)),6) : 0
        n.position = SCNVector3(u.x,0,u.z-thrust)
        rings[u.id].position=SCNVector3(u.x,0.15,u.z)
        var yaw = u.attacker ? 0.0 : Double.pi
        if let id=u.target {
           let foe=b.units[id]
           yaw=atan2(u.x-foe.x,u.z-foe.z)
        } else if moving && !ramming {yaw=atan2(dx,dz)}
        if abs(u.z)<4 {yaw=0}
        let delta=yaw-n.eulerAngles.y
        n.eulerAngles.y += atan2(sin(delta),cos(delta)) * (spawned ? 1 : min(1,dt*6))
    }
  }
}
