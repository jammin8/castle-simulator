import Cocoa
import Metal
import SceneKit
import simd

private let moteVertex = """
#pragma varyings
float2 moteUV;
float4 moteTint;
float moteWear;

#pragma body
out.moteUV = _geometry.texcoords[0];
out.moteTint = _geometry.color;
out.moteWear = _geometry.normal.z;
_geometry.position.xyz += scn_frame.inverseViewTransform[0].xyz * _geometry.normal.x
  + scn_frame.inverseViewTransform[1].xyz * _geometry.normal.y;
"""

private let moteFragment = """
#pragma arguments
texture2d<float> moteAtlas;

#pragma transparent
#pragma body
constexpr sampler moteSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);
half shape = half(moteAtlas.sample(moteSampler, in.moteUV).a);
half wear = half(in.moteWear);
shape = wear < 0.0h ? shape * shape : saturate((shape - wear) / (1.0h - wear));
_output.color = float4(half4(in.moteTint) * shape);
"""

final class Atmosphere {
  private enum Kind: Int { case spray, drop, smoke, haze, flame, ember, dust }

  private struct Style {
    var life: Float, lifeSpread: Float
    var speed: Float, speedSpread: Float
    var size: Float, sizeSpread: Float
    var cone: Float
    var turn: Float, spin: Float
    var pull: SIMD3<Float>
    var aim: SIMD3<Float>
    var box: SIMD3<Float>
    var tile: Int, tiles: Int
    var body: Float
    var drag: Float = 0
    var opacity: [SIMD2<Float>]
    var growth: [SIMD2<Float>]
    var tint: [SIMD3<Float>]
  }

  private struct Mote {
    var place: SIMD3<Float>
    var speed: SIMD3<Float>
    var age: Float
    var life: Float
    var size: Float
    var angle: Float
    var spin: Float
    var rank: Float
    var tone: Float
    var tile: Int32
    var kind: Int32
    var air = SIMD2<Float>.zero
    var fresh = true
  }

  private struct Vertex {
    var place: SIMD3<Float> = .zero
    var offset: SIMD3<Float> = .zero
    var tint: SIMD4<Float> = .zero
    var uv: SIMD2<Float> = .zero
  }

  private struct Hearth {
    var glow: SCNNode
    var base: SIMD3<Float>
    var out: SIMD3<Float>
    var heat = 0.0
    var breach: Double?
    var debts = SIMD4<Float>.zero
  }

  private static let capacity = 2048
  private static let sides = 8
  private static let bins = 256
  private static let atlas = makeAtlas()

  private let group = SCNNode()
  private let cloud = SCNNode()
  private weak var world: SCNNode?
  private weak var eye: SCNNode?
  private var pages: [(geometry: SCNGeometry, buffer: MTLBuffer, used: Int)] = []
  private var page = 0
  private var motes: [Mote] = []
  private var keys = [Int32](repeating: 0, count: Atmosphere.capacity)
  private var order = [Int32](repeating: 0, count: Atmosphere.capacity)
  private var starts = [Int32](repeating: 0, count: Atmosphere.bins + 1)
  private var hearths: [Hearth] = []
  private var debts: [SIMD3<Float>] = []
  private var places: [SIMD2<Double>] = []
  private var paces: [Double] = []
  private var hazeDebt: Float = 0
  private var clock: Float = 0
  private var turn = 0
  var fallen: Set<Int>?
  private var living: [Bool] = []
  private var last: Double?
  private var density: Float = 1
  private var seed: UInt64 = 0x9e37_79b9_7f4a_7c15

  var wetness = 0.6 {
    didSet { wetness = min(1, max(0, wetness)) }
  }
  var rain = 0.0 {
    didSet { rain = min(1, max(0, rain)) }
  }
  var quality = 1.0 {
    didSet { quality = min(1, max(0, quality)) }
  }

  init(root: SCNNode) {
    group.name = "atmosphere"
    world = root
    root.addChildNode(group)
    motes.reserveCapacity(Self.capacity)
    Firelight.fires.removeAll(keepingCapacity: true)
    for gate in Site.gates where gate.kind != .ramp {
      let wall = Site.walls.min {
        ($0.ring == gate.ring ? 0 : 99) + Site.distance(gate.at, $0.from, $0.to)
          < ($1.ring == gate.ring ? 0 : 99) + Site.distance(gate.at, $1.from, $1.to)
      }!
      let run = simd_normalize(SIMD2(Float(wall.to.x - wall.from.x), Float(wall.to.z - wall.from.z)))
      var out = SIMD3(-run.y, 0, run.x)
      let away = SIMD3(Float(gate.at.x), 0, Float(gate.at.z) + (gate.ring == .outer ? 48 : 71))
      if simd_dot(out, away) < 0 { out = -out }
      let x = Float(gate.at.x), z = Float(gate.at.z)
      let base = SIMD3(x, gate.side == .south && gate.ring == .outer ? 0 : groundHeight(x + out.x * 3, z + out.z * 3), z)
      hearths.append(Hearth(glow: makeGlow(base, out), base: base, out: out))
      Firelight.fires.append(SIMD4(base + out * 2.8 + SIMD3(0, 1.4, 0), 0))
    }
    makePages()
    fillHaze()
  }

  func reset() {
    last = nil
    places.removeAll(keepingCapacity: true)
    paces.removeAll(keepingCapacity: true)
    debts.removeAll(keepingCapacity: true)
    living.removeAll(keepingCapacity: true)
    motes.removeAll(keepingCapacity: true)
    for i in hearths.indices {
      hearths[i].glow.opacity = 0
      hearths[i].heat = 0
      hearths[i].breach = nil
      hearths[i].debts = .zero
    }
    for i in Firelight.fires.indices { Firelight.fires[i].w = 0 }
    clock = 0
    fillHaze()
  }

  func update(_ battle: Battle, time: Double) {
    if let last, time < last { reset() }
    let first = last == nil || places.count != battle.units.count
    let dt = first ? 0 : time - last!
    if first {
      places.removeAll(keepingCapacity: true)
      for u in battle.units { places.append(SIMD2(u.x, u.z)) }
      while paces.count < places.count { paces.append(0) }
      while debts.count < places.count { debts.append(.zero) }
    }
    guard first || dt > 0 else { return }
    last = time
    let step = Float(min(dt, 2))
    density += (Float(0.3 + 0.7 * quality) - density) * (1 - exp(-step * 2.5))
    clock = Float(time.truncatingRemainder(dividingBy: 3600))
    advance(step)
    for u in battle.units {
      let here = SIMD2(u.x, u.z)
      let old = places[u.id]
      let velocity = dt > 0 && dt < 0.5 ? (here - old) / dt : .zero
      places[u.id] = here
      let pace = u.hp > 0 ? min(1.3, simd_length(velocity) / 3.4) : 0
      paces[u.id] += (pace - paces[u.id]) * (1 - exp(-dt * 6))
      guard u.hp > 0, paces[u.id] > 0.06 else { continue }
      let paved = u.z < -1.8 ? 0.4 : 1.0
      let force = paces[u.id] * (u.kind == 2 ? 1.35 : 1) * (0.45 + 0.55 * u.hp)
      let from = SIMD3(Float(u.x), groundLevel(Float(u.x), Float(u.z)) + 0.3, Float(u.z))
      let damp = Float(min(1, wetness * 1.6)), dry = dryness
      let back = SIMD3(Float(velocity.x), 0, Float(velocity.y))
      emit(.spray, Float(force * paved * 18) * damp, from, back, step, &debts[u.id].x)
      emit(.drop, Float(force * (0.5 + 0.5 * paved) * 64) * damp, from - SIMD3(0, 0.22, 0), back, step, &debts[u.id].y)
      if dry > 0.01 {
        emit(.dust, Float(force * paved) * (u.kind == 2 ? 11 : 7) * dry, from, back, step, &debts[u.id].z)
      }
    }
    while living.count < battle.units.count { living.append(true) }
    for u in battle.units {
      if living[u.id], u.hp <= 0, fallen?.contains(u.id) ?? true {
        raise(at: SIMD3(Float(u.x), groundLevel(Float(u.x), Float(u.z)), Float(u.z)), mass: 5, spread: 3)
      }
      living[u.id] = u.hp > 0
    }
    for i in 0..<min(hearths.count, battle.gates.count) { burn(i, battle.gates[i], time, dt, step) }
    emit(.haze, 3, SIMD3(0, 1.3, 27), .zero, step, &hazeDebt)
    draw()
  }

  private var dryness: Float {
    let dry = Float(max(0, 1 - wetness * 1.25))
    return dry * dry * Float(1 - rain)
  }

  private func groundLevel(_ x: Float, _ z: Float) -> Float {
    abs(x) < 46 && z > -44 && z < 76 ? 0 : groundHeight(x, z)
  }

  func raise(at place: SIMD3<Float>, mass: Double, spread: Double = 2, stone: Bool = false) {
    let dry = stone ? 0.35 + 0.65 * dryness : dryness
    let count = min(48, Int((Float(mass) * 2.2 * dry).rounded()))
    for _ in 0..<max(0, count) {
      let turn = random() * 2 * .pi, reach = Float(spread) * random().squareRoot()
      spawn(.dust, place + SIMD3(cos(turn) * reach, 0.2 + random() * Float(spread) * 0.4, sin(turn) * reach), 0)
    }
  }

  func opticalDepth(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
    let from = SIMD3<Float>(a), gap = SIMD3<Float>(b) - from
    let length = simd_length(gap)
    guard length > 0.01 else { return 0 }
    let way = gap / length
    var total: Float = 0
    Self.styles.withUnsafeBufferPointer { styles in
      for mote in motes {
        let kind = Int(mote.kind)
        guard styles[kind].body > 0, kind != Kind.drop.rawValue else { continue }
        let to = mote.place - from
        let along = simd_dot(to, way)
        let t = min(1, mote.age / mote.life)
        let size = Self.ramp(styles[kind].growth, t) * mote.size
        guard along > -size, along < length + size else { continue }
        let off = simd_length_squared(to - way * min(length, max(0, along)))
        guard off < size * size else { continue }
        let cover = min(0.95, Self.ramp(styles[kind].opacity, t) * 0.7)
        let edge = 1 - off / (size * size)
        total -= log(1 - cover) * edge * edge
      }
    }
    return Double(total) + rain * 0.0035 * Double(length)
  }

  private func burn(_ i: Int, _ health: Double, _ time: Double, _ dt: Double, _ step: Float) {
    if health <= 0, hearths[i].breach == nil { hearths[i].breach = time }
    var goal = health < 0.97 ? 0.2 + 0.8 * min(1, (1 - health) / 0.85) : 0
    if let breach = hearths[i].breach { goal = 0.32 + 0.68 * exp(-(time - breach) / 14) }
    hearths[i].heat += (goal - hearths[i].heat) * (1 - exp(-dt * 1.8))
    let heat = hearths[i].heat < 0.01 ? 0 : hearths[i].heat
    Firelight.fires[i].w = Float(heat * (0.88 + 0.12 * sin(time * 9 + Double(i) * 2))) * 24
    if heat == 0 {
      if hearths[i].glow.opacity != 0 { hearths[i].glow.opacity = 0 }
      return
    }
    let warm = Float(heat), out = hearths[i].out, base = hearths[i].base
    let side = SIMD3(out.z, 0, -out.x)
    func spot(_ along: Float, _ up: Float, _ away: Float) -> SIMD3<Float> {
      base + side * along + out * away + SIMD3(0, up, 0)
    }
    emit(.flame, warm * 21, spot(-2.85, 0.45, 2.15), .zero, step, &hearths[i].debts.x, out)
    emit(.flame, warm * 21, spot(2.85, 0.45, 2.15), .zero, step, &hearths[i].debts.y, out)
    emit(.smoke, warm * 9, spot(0, 1.6, 2.5), .zero, step, &hearths[i].debts.z, out)
    emit(.ember, warm * warm * 15, spot(0, 0.9, 2.3), .zero, step, &hearths[i].debts.w, out)
    let phase = time * 7 + Double(i) * 2.4
    let flicker = 0.82 + 0.11 * sin(phase) + 0.07 * sin(phase * 2.37 + 1)
    hearths[i].glow.opacity = CGFloat(heat * flicker * 0.42)
  }

  private func random() -> Float {
    seed ^= seed << 13
    seed ^= seed >> 7
    seed ^= seed << 17
    return Float(seed >> 40) / 16_777_216
  }

  private func spread() -> Float { random() * 2 - 1 }

  private func emit(
    _ kind: Kind, _ rate: Float, _ place: SIMD3<Float>, _ motion: SIMD3<Float>, _ step: Float,
    _ debt: inout Float, _ out: SIMD3<Float> = SIMD3(0, 0, 1)
  ) {
    debt += rate * step
    while debt >= 1 {
      debt -= 1
      let age = step * random()
      spawn(kind, place - motion * age, age, out)
    }
  }

  private func spawn(_ kind: Kind, _ place: SIMD3<Float>, _ age: Float, _ out: SIMD3<Float> = SIMD3(0, 0, 1)) {
    guard motes.count < Self.capacity else { return }
    Self.styles.withUnsafeBufferPointer { styles in
      let style = styles[kind.rawValue]
      let life = style.life + style.lifeSpread * spread()
      guard age < life else { return }
      let tilt = style.cone * random().squareRoot(), around = random() * 2 * .pi
      let side = simd_normalize(simd_cross(style.aim, SIMD3(0.31, 0.12, 0.94)))
      let other = simd_cross(style.aim, side)
      let way = style.aim * cos(tilt) + (side * cos(around) + other * sin(around)) * sin(tilt)
      let speed = way * (style.speed + style.speedSpread * spread())
      let local = SIMD3(spread(), spread(), spread()) * style.box * 0.5
      let offset = SIMD3(local.x * out.z + local.z * out.x, local.y, local.z * out.z - local.x * out.x)
      motes.append(
        Mote(
          place: place + offset + speed * age + style.pull * (0.5 * age * age), speed: speed + style.pull * age,
          age: age, life: life, size: max(0.01, style.size + style.sizeSpread * spread()),
          angle: style.turn * spread(), spin: style.spin * spread(), rank: random(),
          tone: 1 + 0.12 * spread(), tile: Int32(style.tile + min(style.tiles - 1, Int(random() * Float(style.tiles)))),
          kind: Int32(kind.rawValue)))
    }
  }

  private func fillHaze() {
    for _ in 0..<39 { spawn(.haze, SIMD3(0, 1.3, 27), 13 * random()) }
  }

  private func advance(_ step: Float) {
    guard step > 0 else { return }
    turn = (turn + 1) % 8
    let wash = 1 + 3.5 * Float(rain)
    let grip = 1 - exp(-step * 0.75)
    Self.styles.withUnsafeBufferPointer { styles in
      var i = 0
      while i < motes.count {
        motes[i].age += step * (motes[i].kind == Int32(Kind.dust.rawValue) ? wash : 1)
        if motes[i].age >= motes[i].life {
          motes.swapAt(i, motes.count - 1)
          motes.removeLast()
          continue
        }
        let pull = styles[Int(motes[i].kind)].pull
        let drag = styles[Int(motes[i].kind)].drag
        if drag > 0 {
          let p = motes[i].place
          if motes[i].fresh || i % 8 == turn {
            motes[i].air = Air.shared.wind(x: p.x, y: p.y, z: p.z)
            motes[i].fresh = false
          }
          let speed = simd_length(motes[i].air)
          let a: Float = sin(p.y * 1.1 + clock * 1.7 + motes[i].rank * 6)
          let b: Float = 0.7 * sin(p.x * 0.9 - clock * 1.3)
          let c: Float = cos(p.x * 0.8 + p.y * 0.7 + clock * 1.1)
          let swirl = SIMD3<Float>(a, b, c) * ((0.25 + 0.22 * speed) * min(1, motes[i].age))
          let lift: Float = drag * max(0.15, 1 - motes[i].age / motes[i].life)
          let goal = SIMD3<Float>(motes[i].air.x, lift, motes[i].air.y) + swirl
          motes[i].speed += (goal - motes[i].speed) * grip
        }
        motes[i].place += motes[i].speed * step + pull * (0.5 * step * step)
        motes[i].speed += pull * step
        motes[i].angle += motes[i].spin * step
        i += 1
      }
    }
  }

  private static func ramp(_ keys: [SIMD2<Float>], _ t: Float) -> Float {
    var i = 1
    while i < keys.count - 1, t > keys[i].x { i += 1 }
    let a = keys[i - 1], b = keys[i]
    return a.y + (b.y - a.y) * min(1, max(0, (t - a.x) / (b.x - a.x)))
  }

  private static func ramp(_ keys: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
    guard keys.count > 1 else { return keys[0] }
    let place = t * Float(keys.count - 1)
    let i = min(keys.count - 2, Int(place))
    return simd_mix(keys[i], keys[i + 1], SIMD3(repeating: place - Float(i)))
  }

  private func draw() {
    if eye == nil { eye = world?.childNodes.first { $0.camera != nil } }
    let view = eye?.simdWorldTransform ?? matrix_identity_float4x4
    let from = SIMD3(view.columns.3.x, view.columns.3.y, view.columns.3.z)
    let right = SIMD3(view.columns.0.x, view.columns.0.y, view.columns.0.z)
    let up = SIMD3(view.columns.1.x, view.columns.1.y, view.columns.1.z)
    let back = SIMD3(view.columns.2.x, view.columns.2.y, view.columns.2.z)
    for i in starts.indices { starts[i] = 0 }
    for i in motes.indices {
      let depth = simd_dot(from - motes[i].place, back)
      let bin = depth < -4 ? 0 : Int(min(255, max(1, 32 * log2(max(1, depth + 2)))))
      let key = bin == 0 ? 0 : 256 - bin
      keys[i] = Int32(key)
      starts[key + 1] += 1
    }
    for i in 0..<Self.bins { starts[i + 1] += starts[i] }
    let hidden = Int(starts[1])
    for i in motes.indices {
      let key = Int(keys[i])
      order[Int(starts[key])] = Int32(i)
      starts[key] += 1
    }

    page = (page + 1) % pages.count
    let out = pages[page].buffer.contents().assumingMemoryBound(to: Vertex.self)
    var used = 0
    let hulls = Self.atlas.hulls
    for slot in hidden..<max(hidden, motes.count) {
      let mote = motes[Int(order[slot])]
      let style = Self.styles[Int(mote.kind)]
      let t = mote.age / mote.life
      let gap = from - mote.place
      let range = simd_length(gap)
      let size = Self.ramp(style.growth, t) * mote.size
      var strength = Self.ramp(style.opacity, t) * min(1, max(0, (density * 1.2 - mote.rank) * 5))
      if mote.kind == Kind.drop.rawValue { strength *= min(1, max(0, (34 - range) / 14)) }
      if style.body > 0, size > 0.5 { strength *= min(1, max(0, (range / size - 0.25) * 2)) }
      if strength < 0.004 { continue }
      let color = Self.ramp(style.tint, t) * (mote.tone * strength)
      let lit = style.body > 0
      let light = lit ? Firelight.smoke(color, mote.place) : (cool: color, warm: SIMD3<Float>.zero)
      let wear: Float = lit ? (size > 0.5 ? 0.06 + 0.42 * t : 0) : -1
      var along = SIMD2(-sin(mote.angle), cos(mote.angle))
      var across = SIMD2(cos(mote.angle), sin(mote.angle))
      if mote.kind == Kind.drop.rawValue || mote.kind == Kind.ember.rawValue {
        let sweep = SIMD2(simd_dot(mote.speed, right), simd_dot(mote.speed, up))
        let pace = simd_length(sweep)
        if pace > 0.01 {
          along = sweep / pace * (1 + pace * 0.02 / size)
          across = SIMD2(sweep.y, -sweep.x) / pace
        }
      }
      let start = Int(mote.tile) * Self.sides
      let cell = SIMD2(Float(mote.tile % 4), Float(mote.tile / 4))
      for corner in 0..<Self.sides {
        let p = hulls[start + corner]
        let offset = (across * p.x - along * p.y) * size
        let shade = light.cool + light.warm * Firelight.under(offset.y / size)
        out[used * Self.sides + corner] = Vertex(
          place: mote.place, offset: SIMD3(offset.x, offset.y, wear),
          tint: SIMD4(shade.x, shade.y, shade.z, strength * style.body),
          uv: (cell + p * 0.496 + 0.5) / SIMD2(4, 3))
      }
      used += 1
    }
    if pages[page].used > used {
      for i in used * Self.sides..<pages[page].used * Self.sides { out[i] = Vertex() }
    }
    pages[page].used = used
    cloud.geometry = pages[page].geometry
    if cloud.isHidden != (used == 0) { cloud.isHidden = used == 0 }
  }

  private func makePages() {
    let count = Self.capacity * Self.sides
    let stride = MemoryLayout<Vertex>.stride
    var indices = [UInt16]()
    for i in 0..<Self.capacity {
      let base = i * Self.sides
      for j in 1..<Self.sides - 1 {
        indices += [UInt16(base), UInt16(base + j), UInt16(base + j + 1)]
      }
    }
    let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.isDoubleSided = true
    material.writesToDepthBuffer = false
    material.blendMode = .alpha
    material.shaderModifiers = [.geometry: moteVertex, .fragment: moteFragment]
    let atlas = SCNMaterialProperty(contents: Self.atlas.image)
    atlas.mipFilter = .linear
    material.setValue(atlas, forKey: "moteAtlas")
    let device = MTLCreateSystemDefaultDevice()!
    for _ in 0..<4 {
      let buffer = device.makeBuffer(length: count * stride, options: .storageModeShared)!
      memset(buffer.contents(), 0, buffer.length)
      func source(_ semantic: SCNGeometrySource.Semantic, _ format: MTLVertexFormat, _ offset: Int) -> SCNGeometrySource {
        SCNGeometrySource(
          buffer: buffer, vertexFormat: format, semantic: semantic, vertexCount: count, dataOffset: offset,
          dataStride: stride)
      }
      let geometry = SCNGeometry(
        sources: [
          source(.vertex, .float3, 0), source(.normal, .float3, 16), source(.color, .float4, 32),
          source(.texcoord, .float2, 48),
        ], elements: [element])
      geometry.materials = [material]
      pages.append((geometry, buffer, 0))
    }
    cloud.boundingBox = (SCNVector3(-190, -20, -200), SCNVector3(190, 110, 130))
    cloud.castsShadow = false
    cloud.renderingOrder = 100
    cloud.isHidden = true
    group.addChildNode(cloud)
  }

  private func makeGlow(_ base: SIMD3<Float>, _ out: SIMD3<Float>) -> SCNNode {
    let plane = SCNPlane(width: 9.5, height: 5)
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.diffuse.contents = Self.glowImage()
    material.multiply.contents = NSColor(srgbRed: 1, green: 0.36, blue: 0.1, alpha: 1)
    material.blendMode = .add
    material.writesToDepthBuffer = false
    plane.materials = [material]
    let glow = SCNNode(geometry: plane)
    glow.simdPosition = base + out * 3.2 + SIMD3(0, 0.1, 0)
    glow.eulerAngles = SCNVector3(-CGFloat.pi / 2, CGFloat(atan2(out.x, out.z)), 0)
    glow.castsShadow = false
    glow.opacity = 0
    group.addChildNode(glow)
    return glow
  }

  private static func linear(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> {
    func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return SIMD3(decode(r), decode(g), decode(b))
  }

  private static func curve(_ values: [Float], _ times: [Float]) -> [SIMD2<Float>] {
    zip(times, values).map { SIMD2($0, $1) }
  }

  private static let styles: [Style] = [
    Style(
      life: 1.05, lifeSpread: 0.3, speed: 0.8, speedSpread: 0.3, size: 0.62, sizeSpread: 0.2,
      cone: 0.87, turn: .pi, spin: 0.24, pull: SIMD3(0.2, -0.9, 0.03),
      aim: simd_normalize(SIMD3(0.1, 1, 0.05)), box: SIMD3(5.6, 0.1, 4.6), tile: 0, tiles: 4, body: 1,
      opacity: curve([0, 0.15, 0.08, 0], [0, 0.14, 0.5, 1]), growth: curve([0.3, 0.75, 1.05], [0, 0.4, 1]),
      tint: [linear(0.36, 0.325, 0.285)]),
    Style(
      life: 0.5, lifeSpread: 0.12, speed: 2.3, speedSpread: 0.8, size: 0.022, sizeSpread: 0.01,
      cone: 0.73, turn: 0, spin: 0, pull: SIMD3(0.2, -9, 0), aim: SIMD3(0, 1, 0),
      box: SIMD3(5.6, 0.05, 4.6), tile: 8, tiles: 1, body: 1,
      opacity: curve([0.6, 0.5, 0], [0, 0.6, 1]), growth: curve([1, 1], [0, 1]),
      tint: [linear(0.45, 0.43, 0.4)]),
    Style(
      life: 6.2, lifeSpread: 1.3, speed: 2.2, speedSpread: 0.5, size: 1.5, sizeSpread: 0.4,
      cone: 0.175, turn: .pi, spin: 0.6, pull: .zero,
      aim: simd_normalize(SIMD3(0.14, 1, 0.1)), box: SIMD3(6, 1.4, 0.5), tile: 0, tiles: 4, body: 1, drag: 2.1,
      opacity: curve([0, 0.48, 0.3, 0], [0, 0.16, 0.6, 1]), growth: curve([0.6, 1.3, 2.4], [0, 0.4, 1]),
      tint: [linear(0.34, 0.2, 0.13), linear(0.25, 0.245, 0.25), linear(0.31, 0.325, 0.35)]),
    Style(
      life: 13, lifeSpread: 3, speed: 0.8, speedSpread: 0.3, size: 3.2, sizeSpread: 0.8,
      cone: 0.14, turn: .pi, spin: 0.07, pull: .zero, aim: simd_normalize(SIMD3(1, 0.04, 0.12)),
      box: SIMD3(100, 0.6, 50), tile: 0, tiles: 4, body: 1, drag: 0.03,
      opacity: curve([0, 0.075, 0.06, 0], [0, 0.3, 0.7, 1]), growth: curve([1, 1], [0, 1]),
      tint: [linear(0.3, 0.35, 0.42)]),
    Style(
      life: 0.85, lifeSpread: 0.25, speed: 2.6, speedSpread: 0.7, size: 1.1, sizeSpread: 0.35,
      cone: 0.157, turn: 0.244, spin: 0.24, pull: .zero, aim: simd_normalize(SIMD3(0.06, 1, 0)),
      box: SIMD3(1.2, 0.6, 0.35), tile: 4, tiles: 4, body: 0,
      opacity: curve([0, 0.75, 0.5, 0], [0, 0.12, 0.5, 1]), growth: curve([0.7, 1, 0.25], [0, 0.3, 1]),
      tint: [linear(1, 0.72, 0.3), linear(1, 0.38, 0.09), linear(0.6, 0.09, 0.02)]),
    Style(
      life: 2.4, lifeSpread: 1, speed: 2.8, speedSpread: 1.2, size: 0.045, sizeSpread: 0.022,
      cone: 0.42, turn: 0, spin: 0, pull: .zero, aim: simd_normalize(SIMD3(0.12, 1, 0.2)),
      box: SIMD3(6.2, 1, 0.5), tile: 8, tiles: 1, body: 0, drag: 1.9,
      opacity: curve([0, 1, 0.8, 0], [0, 0.08, 0.6, 1]), growth: curve([1, 1], [0, 1]),
      tint: [linear(1, 0.75, 0.35), linear(1, 0.4, 0.1), linear(0.6, 0.1, 0.02)]),
    Style(
      life: 6.5, lifeSpread: 2.5, speed: 0.7, speedSpread: 0.35, size: 1, sizeSpread: 0.35,
      cone: 0.9, turn: .pi, spin: 0.4, pull: .zero, aim: simd_normalize(SIMD3(0.05, 1, 0.05)),
      box: SIMD3(5.2, 0.3, 4.4), tile: 0, tiles: 4, body: 1, drag: 0.3,
      opacity: curve([0, 0.22, 0.10, 0], [0, 0.08, 0.45, 1]), growth: curve([0.45, 1.5, 3.2], [0, 0.3, 1]),
      tint: [linear(0.42, 0.37, 0.31)]),
  ]

  private static func image(_ width: Int, _ height: Int, _ alpha: (Int, Int) -> Float) -> CGImage {
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        let value = UInt8(255 * min(1, max(0, alpha(x, y))))
        for c in 0..<4 { pixels[(y * width + x) * 4 + c] = value }
      }
    }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
      shouldInterpolate: true, intent: .defaultIntent)!
  }

  private static func glowImage() -> CGImage {
    image(64, 64) { x, y in glow(SIMD2(Float(x) - 31.5, Float(y) - 31.5) / 31.5) }
  }

  private static func glow(_ p: SIMD2<Float>) -> Float {
    let f = max(0, 1 - simd_length(p))
    return f * f * (3 - 2 * f)
  }

  private static func hash(_ x: Int, _ y: Int) -> Float {
    var n = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
    n = (n ^ (n >> 13)) &* 1_274_126_177
    return Float((n ^ (n >> 16)) & 0xffff) / 65535
  }

  private static func noise(_ p: SIMD2<Float>) -> Float {
    let cell = p.rounded(.down)
    let f = p - cell
    let s = f * f * (3 - 2 * f)
    let x = Int(cell.x), y = Int(cell.y)
    let a = simd_mix(hash(x, y), hash(x + 1, y), s.x)
    let b = simd_mix(hash(x, y + 1), hash(x + 1, y + 1), s.x)
    return simd_mix(a, b, s.y)
  }

  private static func turbulence(_ p: SIMD2<Float>) -> Float {
    var q = p, sum: Float = 0, gain: Float = 0.53
    for _ in 0..<4 {
      sum += noise(q) * gain
      q = q * 2.03 + 17
      gain *= 0.5
    }
    return sum
  }

  private static func makeAtlas() -> (image: CGImage, hulls: [SIMD2<Float>]) {
    let axes = (0..<sides).map { i -> SIMD2<Float> in
      let angle = Float(i) * 2 * .pi / Float(sides)
      return SIMD2(cos(angle), sin(angle))
    }
    var reach = [Float](repeating: 0.02, count: 9 * sides)
    let picture = image(512, 384) { x, y in
      let tile = x / 128 + 4 * (y / 128)
      guard tile < 9 else { return 0 }
      let p = (SIMD2(Float(x % 128), Float(y % 128)) - 63.5) / 63.5
      let value = tile == 8 ? glow(p) : puff(p, Float(tile % 4), flame: tile > 3)
      if value > 0.012 {
        for i in 0..<sides { reach[tile * sides + i] = max(reach[tile * sides + i], simd_dot(p, axes[i]) + 0.024) }
      }
      return value
    }
    var hulls = [SIMD2<Float>]()
    for tile in 0..<9 {
      for i in 0..<sides {
        let j = (i + 1) % sides
        let a = axes[i], b = axes[j], u = reach[tile * sides + i], v = reach[tile * sides + j]
        let scale = 1 / (a.x * b.y - a.y * b.x)
        let p = SIMD2(u * b.y - v * a.y, v * a.x - u * b.x) * scale
        hulls.append(simd_clamp(p, SIMD2(repeating: -1), SIMD2(repeating: 1)))
      }
    }
    return (picture, hulls)
  }

  private static func puff(_ p: SIMD2<Float>, _ tile: Float, flame: Bool) -> Float {
    let seed = SIMD2(tile * 23 + 40, tile * 11 + 90)
    let warp = SIMD2(turbulence(p * 2 + seed), turbulence(p * 2 + seed + 57)) - 0.5
    if flame {
      let height = (1 - p.y) * 0.5
      let sway = warp.x * 1.1 * height
      let width = 0.62 * pow(max(0, 1 - height), 0.7) * min(1, height * 5 + 0.25)
      let body = 1 - abs(p.x + sway) / max(0.02, width)
      let edge = min(1, max(0, (0.94 - simd_length(p)) * 6))
      return min(1, max(0, body * 1.5)) * edge * (0.45 + 0.75 * turbulence(p * 3 + seed))
    }
    let r = simd_length(p + warp * 0.75)
    let edge = min(1, max(0, (0.96 - simd_length(p)) * 4))
    let body = min(1, max(0, (0.86 - r) * 1.7))
    return body * edge * (0.25 + 1.1 * turbulence(p * 3.2 + seed + 9))
  }
}
