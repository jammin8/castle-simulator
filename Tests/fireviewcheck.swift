import AppKit
import Metal
import SceneKit
import simd

private struct Dice {
  var state: UInt64
  mutating func unit() -> Float {
    state ^= state << 13
    state ^= state >> 7
    state ^= state << 17
    return Float(state >> 40) / 16_777_216
  }
  mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

private final class BarnFire {
  enum Kind { case post, beam, rafter, plank, thatch }

  final class Part {
    let kind: Kind
    let node: SCNNode
    let home: SIMD3<Float>
    let turn: simd_quatf
    let size: SIMD3<Float>
    let spread: SIMD3<Float>
    let luck: Float
    var near = [Int]()
    var warmth: Float = 0
    var heat: Float = 0
    var char: Float = 0
    var fall: Float = -1
    var speed: Float = 0
    var drop: Float = 0
    var rest: Float = 0
    var tilt = SIMD3<Float>()
    init(_ kind: Kind, _ node: SCNNode, _ size: SIMD3<Float>, _ luck: Float) {
      self.kind = kind
      self.node = node
      home = node.simdPosition
      turn = node.simdOrientation
      self.size = size
      let m = simd_float3x3(turn)
      spread = abs(m.columns.0) * size.x + abs(m.columns.1) * size.y + abs(m.columns.2) * size.z
      self.luck = luck
    }
    var pace: Float {
      switch kind {
      case .post: 210
      case .beam: 170
      case .rafter: 105
      case .plank: 62
      case .thatch: 46
      }
    }
    var flame: Float {
      switch kind {
      case .post, .beam: 1.6
      case .rafter: 2.6
      case .plank: 3.4
      case .thatch: 5.6
      }
    }
  }

  let root = SCNNode()
  let place: FirePlace
  var parts = [Part]()
  var clock: Float = 0
  var puffs = [(place: SIMD3<Float>, wide: Float, mass: Float, rise: Float, age: Float)]()
  var debt: Float = 0
  private var dice = Dice(state: 0x5eed_cafe_1234)

  init(at: SIMD3<Float>, heading: Float) {
    place = FirePlace(group: 1, at: at, heading: heading, size: SIMD3(18, 9, 9))
    root.simdPosition = at
    root.simdOrientation = simd_quatf(angle: heading, axis: SIMD3(0, 1, 0))
    build()
    for i in parts.indices {
      for j in parts.indices where i != j {
        let gap = max(SIMD3(repeating: 0), abs(parts[i].home - parts[j].home) - (parts[i].spread + parts[j].spread) / 2)
        if simd_length(gap) < 0.75 { parts[i].near.append(j) }
      }
    }
  }

  private func add(_ kind: Kind, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ wide: Float, _ thick: Float, _ up: SIMD3<Float>) {
    let along = simd_normalize(b - a), side = simd_normalize(simd_cross(along, up)), top = simd_cross(side, along)
    let size = SIMD3(simd_distance(a, b), thick, wide)
    let box = SCNBox(width: CGFloat(size.x), height: CGFloat(thick), length: CGFloat(wide), chamferRadius: kind == .thatch ? 0.1 : 0.012)
    let node = SCNNode(geometry: kind == .thatch ? Self.bundle(size, &dice) : box)
    node.simdPosition = (a + b) / 2
    node.simdOrientation = simd_quatf(simd_float3x3(along, top, side))
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    _ = Scans.shared.dress(m, kind == .thatch ? .thatch : kind == .plank ? .timber : .beam, unit: 1)
    m.diffuse.contentsTransform = SCNMatrix4MakeScale(CGFloat(size.x) / 2, CGFloat(wide) / 2, 1)
    m.normal.contentsTransform = m.diffuse.contentsTransform
    m.roughness.contentsTransform = m.diffuse.contentsTransform
    m.isDoubleSided = kind == .thatch
    m.shaderModifiers = [.surface: """
    #pragma arguments
    float barnChar;
    float barnHeat;
    #pragma declaration
    \(FireOptics.timber)
    #pragma body
    float3 barnAt = (scn_node.inverseModelTransform * scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz + scn_node.modelTransform[0].xyz * 7.0;
    float3 barnDye = _surface.diffuse.rgb * float3(0.62, 0.6, 0.58);
    float barnRough = _surface.roughness;
    float3 barnGlow = 0.0;
    timberChar(barnAt, barnChar, barnHeat, scn_frame.time, barnDye, barnRough, barnGlow);
    _surface.diffuse.rgb = barnDye;
    _surface.roughness = barnRough;
    _surface.emission.rgb = barnGlow;
    """]
    m.setValue(NSNumber(value: Float(0)), forKey: "barnChar")
    m.setValue(NSNumber(value: Float(0)), forKey: "barnHeat")
    node.geometry!.materials = [m]
    root.addChildNode(node)
    parts.append(Part(kind, node, size, dice.unit()))
  }

  private static func bundle(_ size: SIMD3<Float>, _ dice: inout Dice) -> SCNGeometry {
    var p = [SCNVector3](), n = [SCNVector3](), t = [CGPoint](), index = [UInt32]()
    let across = max(3, Int(size.z / 0.035)), h = size / 2
    for k in 0..<across * 2 {
      let z = -h.z + size.z * (Float(k) + 0.5) / Float(across * 2) + dice.span(-0.02, 0.02)
      let y = dice.span(-0.3, 1) * h.y, x0 = -h.x + dice.span(-0.14, 0.1), x1 = h.x + dice.span(-0.1, 0.16), w = dice.span(0.02, 0.05)
      let base = UInt32(p.count), droop = dice.span(-0.05, 0.03)
      let normal = simd_normalize(SIMD3(0, 1, dice.span(-0.8, 0.8)))
      for (x, y1) in [(x0, y - 0.06), (0, y + 0.02), (x1, y + droop)] {
        for s: Float in [-1, 1] {
          p.append(SCNVector3(x, y1, z + s * w))
          n.append(SCNVector3(normal))
          t.append(CGPoint(x: Double(x / size.x + 0.5), y: Double((z + s * w) / size.z + 0.5)))
        }
      }
      for q in 0..<2 { let b = base + UInt32(q * 2); index += [b, b + 1, b + 2, b + 2, b + 1, b + 3] }
    }
    let core = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y * 0.8), length: CGFloat(size.z), chamferRadius: 0)
    let base = UInt32(p.count)
    let cv = core.sources(for: .vertex)[0], cn = core.sources(for: .normal)[0], ct = core.sources(for: .texcoord)[0]
    func read(_ s: SCNGeometrySource, _ i: Int, _ k: Int) -> Float {
      s.data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + k * 4, as: Float.self) }
    }
    for i in 0..<cv.vectorCount {
      p.append(SCNVector3(read(cv, i, 0), read(cv, i, 1), read(cv, i, 2)))
      n.append(SCNVector3(read(cn, i, 0), read(cn, i, 1), read(cn, i, 2)))
      t.append(CGPoint(x: Double(read(ct, i, 0)), y: Double(read(ct, i, 1))))
    }
    let e = core.elements[0]
    for f in core.elements {
      f.data.withUnsafeBytes { raw in
        for i in 0..<f.primitiveCount * 3 { index.append(base + (e.bytesPerIndex == 2 ? UInt32(raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)) : raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self))) }
      }
    }
    return SCNGeometry(sources: [SCNGeometrySource(vertices: p), SCNGeometrySource(normals: n), SCNGeometrySource(textureCoordinates: t)], elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
  }

  private func build() {
    let up = SIMD3<Float>(0, 1, 0), hx: Float = 8.7, hz: Float = 4.2, eave: Float = 3.8, ridge: Float = 8.7
    for i in 0..<6 {
      let x = -hx + 2 * hx * Float(i) / 5
      for z in [-hz, hz] {
        add(.post, SIMD3(x, -0.6, z), SIMD3(x, 2, z), 0.26, 0.26, SIMD3(1, 0, 0))
        add(.post, SIMD3(x, 2, z), SIMD3(x, eave, z), 0.26, 0.26, SIMD3(1, 0, 0))
      }
      add(.beam, SIMD3(x, eave, -hz), SIMD3(x, eave, 0), 0.24, 0.28, up)
      add(.beam, SIMD3(x, eave, 0), SIMD3(x, eave, hz), 0.24, 0.28, up)
      add(.post, SIMD3(x, eave, 0), SIMD3(x, ridge - 0.4, 0), 0.2, 0.2, SIMD3(1, 0, 0))
    }
    for i in 0..<5 {
      let a = -hx + 2 * hx * Float(i) / 5, b = a + 2 * hx / 5
      for z in [-hz, hz] { add(.beam, SIMD3(a, eave + 0.05, z), SIMD3(b, eave + 0.05, z), 0.24, 0.26, up) }
      add(.beam, SIMD3(a, ridge - 0.25, 0), SIMD3(b, ridge - 0.25, 0), 0.2, 0.26, up)
    }
    for i in 0..<14 {
      let x = -hx + 2 * hx * Float(i) / 13
      for s: Float in [-1, 1] {
        let low = SIMD3(x, eave - 0.1, s * (hz + 0.35)), top = SIMD3(x, ridge - 0.12, 0), mid = (low + top) / 2
        add(.rafter, low, mid, 0.12, 0.15, up)
        add(.rafter, mid, top, 0.12, 0.15, up)
      }
    }
    func wall(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ top: (Float) -> Float, _ skip: (Float) -> Bool) {
      let n = Int(simd_distance(from, to) / 0.29)
      for i in 0..<n {
        let u = (Float(i) + 0.5) / Float(n), p = simd_mix(from, to, SIMD3(repeating: u)), t = top(u)
        if skip(u) { continue }
        let out = simd_normalize(simd_cross(to - from, up)), low = dice.span(0.05, 0.16), half = (t + low) / 2 + dice.span(-0.3, 0.3)
        let off = out * dice.span(0.0, 0.035)
        add(.plank, p + off + SIMD3(0, low, 0), p + off + SIMD3(0, half, 0), dice.span(0.25, 0.285), 0.035, out)
        add(.plank, p + off + SIMD3(0, half, 0), p + off + SIMD3(0, t, 0), dice.span(0.25, 0.285), 0.035, out)
      }
    }
    wall(SIMD3(-hx, 0, hz + 0.16), SIMD3(hx, 0, hz + 0.16), { _ in eave }, { abs($0 - 0.5) < 0.092 })
    wall(SIMD3(hx, 0, -hz - 0.16), SIMD3(-hx, 0, -hz - 0.16), { _ in eave }, { _ in false })
    let gable: (Float) -> Float = { eave + (ridge - eave - 0.1) * (1 - abs($0 * 2 - 1)) }
    wall(SIMD3(hx + 0.16, 0, hz), SIMD3(hx + 0.16, 0, -hz), gable, { _ in false })
    wall(SIMD3(-hx - 0.16, 0, -hz), SIMD3(-hx - 0.16, 0, hz), gable, { _ in false })
    let long = simd_length(SIMD2(hz + 0.6, ridge - eave + 0.6))
    for s: Float in [-1, 1] {
      let down = simd_normalize(SIMD3(0, -(ridge - eave), s * hz)), out = simd_normalize(SIMD3(0, hz, s * (ridge - eave)))
      for row in 0..<6 {
        for i in 0..<14 {
          let x = -hx - 0.35 + (2 * hx + 0.7) * (Float(i) + 0.5) / 14
          let a = SIMD3(x, ridge + 0.12, 0) + down * (long * Float(row) / 6) + out * (0.2 + 0.02 * Float(row % 2))
          add(.thatch, a, a + down * (long / 6 + 0.16), (2 * hx + 0.7) / 14 + 0.06, 0.3, out)
        }
      }
    }
  }

  func light(at p: SIMD3<Float>, radius: Float) {
    for q in parts where simd_distance(q.home, p) < radius { q.warmth = 1.2 }
  }

  func step(_ dt: Float) {
    clock += dt
    var gain = [Float](repeating: 0, count: parts.count)
    for (i, p) in parts.enumerated() where p.heat < 0.05 && p.char < 0.3 {
      for j in p.near where parts[j].heat > 0.25 {
        let rise = parts[j].home.y - p.home.y
        gain[i] += parts[j].heat * (rise < -0.3 ? 0.075 : rise < 0.3 ? 0.028 : 0.009) * (parts[j].kind == .thatch ? 1.5 : 1)
      }
    }
    let all = parts.reduce(Float(0)) { $0 + $1.heat } / Float(parts.count)
    var stood: Float = 0, held: Float = 0
    for p in parts where p.kind == .rafter {
      held += 1
      stood += p.fall < 0 ? max(0, 1 - p.char * 1.1) : 0
    }
    let support = stood / held
    for (i, p) in parts.enumerated() {
      let hard: Float = p.kind == .thatch ? 0.7 : p.kind == .plank ? 1 : 1.4
      p.warmth += (gain[i] + all * 0.06) * dt / hard
      if p.warmth > 0.8 + p.luck * 0.5, p.char < 1 {
        let fuel = p.char < 0.8 ? Float(1) : max(0.16, (1 - p.char) * 5)
        p.heat += (fuel * (0.72 + 0.28 * p.luck) - p.heat) * min(1, dt / 5)
        p.char = min(1, p.char + dt * p.heat / p.pace)
      } else if p.char >= 1 { p.heat += (0.10 + 0.32 * p.luck * exp(-max(0, clock - 170) / 260) - p.heat) * min(1, dt / 9) }
      var drops = false
      switch p.kind {
      case .thatch: drops = p.char > 0.62 + 0.36 * p.luck || (support < 0.34 + 0.2 * p.luck && p.char > 0.2)
      case .rafter: drops = p.char > 0.66 + 0.3 * p.luck || support < 0.2 + 0.12 * p.luck
      case .plank: drops = p.char > 0.72 + 0.4 * p.luck
      case .beam: drops = p.char > 0.72 + 0.6 * p.luck
      case .post: drops = p.char > 0.8 + 0.9 * p.luck && p.home.y > 1.6
      }
      if drops, p.fall < 0, p.home.y > 0.3 {
        p.fall = clock
        p.rest = min(p.home.y, 0.12 + 1.15 * p.luck * (1 - abs(p.home.x) / 14))
        p.tilt = SIMD3(p.luck - 0.5, (p.luck * 7).truncatingRemainder(dividingBy: 1) - 0.5, (p.luck * 13).truncatingRemainder(dividingBy: 1) - 0.5)
      }
      if p.fall >= 0, p.home.y - p.drop > p.rest {
        p.speed += 9.8 * dt * (p.kind == .thatch ? 0.8 : 1)
        p.drop = min(p.home.y - p.rest, p.drop + p.speed * dt)
      }
    }
    debt += dt
    let power = parts.reduce(Float(0)) { $0 + ($1.kind == .thatch ? 1.6 : 1) * $1.heat } / Float(parts.count)
    while debt > 0.45 {
      debt -= 0.45
      guard power > 0.004 else { continue }
      let top: Float = 13 + 15 * min(1, power * 2.4), blow = Air.shared.wind(x: place.at.x, y: place.at.y + top * 0.6, z: place.at.z)
      let carried = blow * 1.9
      puffs.append((place.at + SIMD3(carried.x + dice.span(-3, 3), top, carried.y + dice.span(-3, 3)), 4.2, 520 * min(1.2, power * 3 + 0.05), 4.6, 0))
      if puffs.count % 3 == 0 { puffs.append((place.at + SIMD3(blow.x * 1.5 + dice.span(-6, 6), 2.2, blow.y * 1.5 + dice.span(-5, 5)), 3.2, 90 * min(1, power * 3 + 0.1), 0.05, 0)) }
    }
    for i in puffs.indices {
      let p = puffs[i].place, w = Air.shared.wind(x: p.x, y: max(p.y, place.at.y + 2), z: p.z)
      puffs[i].place += SIMD3(w.x, puffs[i].rise, w.y) * dt
      puffs[i].rise *= exp(-dt * 0.11)
      puffs[i].wide += dt * (0.26 + 0.05 * simd_length(w))
      puffs[i].age += dt
    }
    puffs.removeAll { $0.age > 75 || $0.wide > 17 }
  }

  func pose() {
    let sag = parts.reduce(Float(0)) { $0 + ($1.kind == .rafter ? $1.char : 0) } / 56
    for p in parts {
      let u = p.home.x / 9.0, gone: Float = p.kind == .thatch || p.kind == .plank ? max(0.05, 1 - max(0, p.char - 0.72) * 3.2) : 1 - 0.3 * p.char
      let bend = p.home.y > 3.9 ? sag * 1.7 * max(0, 1 - u * u) * (p.home.y - 3.6) / 5 : 0
      let t = p.home.y > p.rest ? min(1, p.drop / max(0.5, p.home.y - p.rest)) : 0
      p.node.simdPosition = p.home - SIMD3(0, max(bend, p.drop), 0) + SIMD3(p.tilt.x, 0, p.tilt.z) * (t * 1.6) * (abs(p.home.z) > 3.9 ? -p.home.z / 8 : 1)
      p.node.simdOrientation = simd_quatf(angle: t * p.tilt.y * 2.4, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: t * p.tilt.x * 2.2, axis: SIMD3(1, 0, 0)) * p.turn
      p.node.simdScale = SIMD3(1, gone, p.kind == .thatch ? gone : 1)
      let m = p.node.geometry!.firstMaterial!
      m.setValue(NSNumber(value: p.char), forKey: "barnChar")
      m.setValue(NSNumber(value: p.char > 0.1 ? min(1, p.heat * 1.15) : p.heat * 0.4), forKey: "barnHeat")
    }
  }

  func input(rain: Float = 0.3, flash: Float = 0, haze: Bool = true) -> FireInput {
    var input = FireInput()
    input.places = [place]
    input.rain = rain
    input.flash = flash
    input.moonlight = 0.7
    for p in parts {
      let q = root.simdOrientation.act(p.node.simdPosition) + root.simdPosition
      let c = cos(place.heading), s = sin(place.heading)
      let wide = SIMD3(abs(c) * p.spread.x + abs(s) * p.spread.z, p.spread.y, abs(s) * p.spread.x + abs(c) * p.spread.z)
      let shell: Float = p.kind == .thatch ? 1 : p.kind == .plank ? 0.85 : 0
      let fallen: Float = p.fall >= 0 ? 0.55 : 1
      input.cells.append(FireCell(
        group: 1, place: q, size: simd_max(wide, SIMD3(repeating: 0.25)), heat: p.char >= 1 ? p.heat * 0.3 : p.heat, flame: p.flame * fallen * (p.char >= 1 ? 0.2 : 1), char: p.char,
        closed: p.fall >= 0 ? 0 : shell * max(0, 1 - p.char * 2.2), steam: p.kind == .thatch ? max(0, min(1, p.warmth) - p.char * 3) * 0.7 * min(1, p.warmth * 1.4) : 0))
    }
    guard haze else { return input }
    let step = SIMD3<Float>(4, 4, 4), count = SIMD3(52, 18, 36), origin = SIMD3<Float>(-106, place.at.y - 4, -42)
    var d = [Float](repeating: 0, count: count.x * count.y * count.z)
    for p in puffs {
      let tall = p.rise < 0.2 && p.place.y < place.at.y + 12 ? p.wide * 0.4 : p.wide * 0.75
      let old = max(0, min(1, (75 - p.age) / 25)) * min(1, p.age / 1.5)
      let peak = p.mass * old / (15.7 * p.wide * p.wide * tall)
      let q = (p.place - origin) / step - 0.5, r = SIMD3(p.wide, tall, p.wide) / step
      let low = simd_max(SIMD3<Int>(q - r * 2.4, rounding: .up), SIMD3(0, 0, 0)), high = simd_min(SIMD3<Int>(q + r * 2.4, rounding: .down), count &- 1)
      guard low.x <= high.x, low.y <= high.y, low.z <= high.z else { continue }
      for z in low.z...high.z { for y in low.y...high.y { for x in low.x...high.x {
        let e = (SIMD3(Float(x), Float(y), Float(z)) - q) / r
        d[(z * count.y + y) * count.x + x] += peak * exp(-simd_dot(e, e) * 0.5)
      } } }
    }
    input.smoke = FireSmoke(origin: origin, step: step, count: count, density: d, version: Int(clock * 60))
    return input
  }
}

private final class Rig {
  let device = MTLCreateSystemDefaultDevice()!
  let queue: MTLCommandQueue
  let scene = SCNScene()
  let eye = SCNNode()
  let renderer: SCNRenderer
  let lens: Lens
  let fire: FireView
  let barn: BarnFire
  let color: MTLTexture, shared: MTLTexture, depth: MTLTexture
  let wide: Int, high: Int
  var clock = 100.0
  var focus = SIMD3<Float>()
  var base = SIMD3<Float>()
  var breaths = [FireBreath]()

  init(scale: Double) {
    wide = Int(2842 * scale) / 4 * 4
    high = Int(1727 * scale) / 4 * 4
    queue = device.makeCommandQueue()!
    let valley = ProcessInfo.processInfo.environment["FIRE_BARE"] == nil
    if valley { scene.rootNode.addChildNode(makeValley()) }
    lightValley(scene)
    if !valley {
      let floor = SCNNode(geometry: SCNPlane(width: 400, height: 400))
      floor.eulerAngles.x = -.pi / 2
      floor.simdPosition.y = groundHeight(70, 40)
      floor.geometry!.firstMaterial!.lightingModel = .physicallyBased
      _ = Scans.shared.dress(floor.geometry!.firstMaterial!, .mud, unit: 1)
      floor.geometry!.firstMaterial!.diffuse.contentsTransform = SCNMatrix4MakeScale(130, 130, 1)
      floor.geometry!.firstMaterial!.normal.contentsTransform = SCNMatrix4MakeScale(130, 130, 1)
      scene.rootNode.addChildNode(floor)
    }
    base = SIMD3(70, groundHeight(70, 40), 40)
    Air.shared.ground = { valley ? groundHeight($0, $1) : groundHeight(70, 40) }
    for _ in 0..<300 { Air.shared.update(blow: SIMD2(-3.6, -0.7), gust: 0.45, dt: 0.1) }
    barn = BarnFire(at: base, heading: 0.35)
    scene.rootNode.addChildNode(barn.root)
    for (i, spot) in [SIMD2<Float>(70, 57), SIMD2(57, 51), SIMD2(48, 34)].enumerated() {
      let men = makeArmy(attacker: i != 1, kind: i)
      men.simdPosition = SIMD3(spot.x, valley ? groundHeight(spot.x, spot.y) : base.y, spot.y)
      men.eulerAngles.y = CGFloat(i) * 1.3
      scene.rootNode.addChildNode(men)
    }
    eye.camera = SCNCamera()
    eye.camera!.fieldOfView = 48
    eye.camera!.zNear = 0.4
    eye.camera!.zFar = 900
    scene.rootNode.addChildNode(eye)
    if let folder = ProcessInfo.processInfo.environment["FIRE_LIVE"], let a = try? String(contentsOfFile: folder + "/sim.metal", encoding: .utf8),
      let b = try? String(contentsOfFile: folder + "/view.metal", encoding: .utf8) { FireView.override = (a, b) }
    Lens.weavers = [(source: FireView.shader, weave: FireView.join)]
    lens = Lens(eye: eye)
    print("lens ready", lens.ready)
    do { _ = try device.makeLibrary(source: FireView.shader, options: nil) } catch { print("fire shader", error) }
    fire = FireView(scene: scene, eye: eye)
    fire.viewport = CGSize(width: wide, height: high)
    renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    let gpu = device
    func make(_ format: MTLPixelFormat, _ mode: MTLStorageMode, _ use: MTLTextureUsage) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Int(2842 * scale) / 4 * 4, height: Int(1727 * scale) / 4 * 4, mipmapped: false)
      d.usage = use
      d.storageMode = mode
      return gpu.makeTexture(descriptor: d)!
    }
    color = make(.bgra8Unorm_srgb, .private, [.renderTarget, .shaderRead])
    shared = make(.bgra8Unorm_srgb, .shared, [.shaderRead])
    depth = make(.depth32Float, .private, [.renderTarget])
  }

  func look(_ name: String) {
    let spots: [String: (SIMD3<Float>, SIMD3<Float>, Double)] = [
      "close": (SIMD3(-7, 2.2, 19), SIMD3(0, 5.2, 0), 48),
      "middle": (SIMD3(-26, 13, 52), SIMD3(-3, 8, 0), 48),
      "sixty": (SIMD3(-30, 9, 52), SIMD3(-2, 7, 0), 40),
      "far": (SIMD3(-95, 34, 118), SIMD3(-22, 10, -8), 48),
      "breath": (SIMD3(-14, 6, 40), SIMD3(-2, 7, 8), 48),
      "under": (SIMD3(-44, 3, 14), SIMD3(-12, 9, -2), 48),
    ]
    let v = spots[name]!
    var p = base + v.0
    p.y = max(p.y, Air.shared.ground(p.x, p.z) + 1.7)
    eye.simdPosition = p
    focus = base + v.1
    eye.simdLook(at: focus, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    eye.camera!.fieldOfView = v.2
  }

  func burn(to time: Float) {
    while barn.clock < time {
      barn.step(1.0 / 20)
      Air.shared.update(blow: SIMD2(-3.6, -0.7), gust: 0.45, dt: 1.0 / 20)
    }
  }

  func tick(_ dt: Double, haze: Bool = true) {
    clock += dt
    barn.step(Float(dt))
    barn.pose()
    Air.shared.update(blow: SIMD2(-3.6, -0.7), gust: 0.45, dt: Float(dt))
    for i in breaths.indices { breaths[i].age += Float(dt) }
    var input = barn.input(haze: haze)
    input.breaths = breaths
    fire.update(input, time: clock, queue: queue)
    lens.update(focus: focus, distance: Double(simd_distance(focus, eye.simdPosition)), time: clock, dt: dt)
  }

  func warm(_ count: Int) {
    for i in 0..<count {
      tick(1.0 / 30, haze: i % 5 == 0 || i > count - 3)
      if i % 20 == 19 { drain() }
    }
    drain()
  }

  func drain() {
    let c = queue.makeCommandBuffer()!
    c.commit()
    c.waitUntilCompleted()
  }

  @discardableResult func frame(copy: Bool = false) -> Double {
    SCNTransaction.flush()
    let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = color
    p.colorAttachments[0].loadAction = .clear
    p.colorAttachments[0].storeAction = .store
    p.depthAttachment.texture = depth
    p.depthAttachment.loadAction = .clear
    p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
    renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
    if copy, let b = c.makeBlitCommandEncoder() {
      b.copy(from: color, to: shared)
      b.endEncoding()
    }
    c.commit()
    c.waitUntilCompleted()
    return (c.gpuEndTime - c.gpuStartTime) * 1000
  }

  func picture(_ path: String) {
    for _ in 0..<14 {
      tick(1.0 / 60)
      frame()
    }
    tick(1.0 / 60)
    frame(copy: true)
    var bytes = [UInt8](repeating: 0, count: wide * high * 4)
    shared.getBytes(&bytes, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
    let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let image = CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.makeImage()!
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print(path)
  }
}

private func bench(_ s: Rig) {
  s.burn(to: 50)
  s.look("middle")
  s.warm(120)
  for name in ["middle", "close", "far"] {
    s.look(name)
    for _ in 0..<8 { s.tick(1.0 / 60); s.frame() }
    var with = [Double](), without = [Double](), sim = [Double]()
    for round in 0..<12 {
      s.fire.muted = round % 2 == 1
      for n in 0..<6 {
        s.tick(1.0 / 60)
        let ms = s.frame()
        if n > 1 { if s.fire.muted { without.append(ms) } else { with.append(ms); sim.append(s.fire.gpuTime * 1000) } }
      }
    }
    s.fire.muted = false
    func low(_ v: [Double]) -> Double { v.sorted()[v.count / 3] }
    print(name, String(format: "frame with fire %.2f ms, without %.2f ms, view %.2f ms, simulation step %.2f ms (every other frame)", low(with), low(without), low(with) - low(without), low(sim)))
  }
}

@main private struct FireTest {
  static func main() {
    setbuf(stdout, nil)
    _ = NSApplication.shared
    var args = Array(CommandLine.arguments.dropFirst())
    func value(_ name: String) -> String? {
      guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
      defer { args.removeSubrange(i...i + 1) }
      return args[i + 1]
    }
    let folder = value("--out") ?? "Build/Evidence/fire", scale = value("--scale").flatMap(Double.init) ?? 1
    let started = Date()
    let s = Rig(scale: scale)
    print("stage", Date().timeIntervalSince(started))
    s.barn.light(at: SIMD3(-6.5, 1, 4.2), radius: 1.6)
    if args.first == "bench" {
      bench(s)
      exit(0)
    }
    let moments: [(String, Float)] = [("ignition", 9), ("full", 50), ("collapse", 84), ("embers", 210)]
    for (moment, time) in moments {
      let views = args.filter { $0.hasPrefix(moment + ":") }.map { String($0.dropFirst(moment.count + 1)) }
      if views.isEmpty { continue }
      s.burn(to: time)
      s.look(views[0])
      s.warm(110)
      for view in views {
        s.look(view)
        s.picture("\(folder)/\(moment)-\(view).png")
      }
    }
    if args.contains("breath") {
      s.look("breath")
      s.breaths = [FireBreath(group: 9, place: s.base + SIMD3(-24, 13, 14), way: simd_normalize(SIMD3(1, -0.42, 0.05)), heat: 1, age: 0, duration: 4)]
      for _ in 0..<50 { s.tick(1.0 / 30) }
      s.drain()
      s.picture("\(folder)/breath.png")
    }
    print("done", Date().timeIntervalSince(started))
    exit(0)
  }
}
