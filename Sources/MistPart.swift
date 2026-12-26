import Metal
import QuartzCore
import SceneKit
import simd

final class MistPart: ScenePart {
  private(set) static weak var live: MistPart?
  private(set) var mist: Mist?
  private let line = DispatchQueue(label: "mist.field", qos: .userInitiated)
  private var sockets = [String: SCNMaterialProperty]()
  private var own: SCNTechnique?
  private weak var worn: SCNTechnique?
  private var busy = false
  private var search = [SCNNode]()
  private var found = [Spot]()
  private var spots = [Spot]()
  private(set) var lamps = [Mist.Lamp]()
  private var frame = 0
  private var blownAt = -1.0
  private var stirredAt = -1.0
  private weak var clouds: CloudView?
  private var peaks: ObjectIdentifier?
  private var born = false
  private weak var veiled: MTLTexture?

  private struct Spot {
    weak var node: SCNNode?
    weak var light: SCNLight?
  }

  override func prepare() {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let ground = host.ground
    mist = Mist(device: device, field: MistField(seed: 1, land: Self.land(ground)))
  }

  static func land(_ ground: @escaping (Float, Float) -> Float) -> MistField.Land {
    MistField.Land(ground: ground, water: { x, z in
      let w = Water.near(x, z)
      let mark = AlpineLand.shared.mark(x, z).z
      return w.x >= 60 && w.z == 0 ? SIMD4(mark > 0.9 ? 0 : 60, 0, mark, 0) : SIMD4(w.x, w.y, max(w.z, mark * 0.6), w.w)
    })
  }

  override func attach() {
    guard let mist else { return }
    MistPart.live = self
    HazeLaw.drawn = true
    HazeLaw.veil(host.scene)
    CloudView.mistElsewhere = true
    Sight.shared.mist = { [weak mist] in mist?.depth($0, $1) ?? 0 }
    for name in Mist.maps { sockets[name] = SCNMaterialProperty(contents: mist.texture(name) ?? mist.clear) }
    Lens.weavers.append((source: Self.tail(Mist.source), weave: Mist.weave))
  }

  private static func tail(_ text: String) -> String {
    text.replacingOccurrences(of: "#include <metal_stdlib>\nusing namespace metal;\n", with: "")
  }

  override func reset(_ m: Moment) {
    guard let mist else { return }
    let seed = m.siege?.start.seed ?? 1, air = Self.air(m.sky), field = mist.field, fresh = !born
    born = true
    blownAt = -1
    let work = {
      field.reset(seed: UInt64(truncatingIfNeeded: seed))
      field.advance(to: 0) { _ in air }
      mist.post()
    }
    if fresh { line.sync(execute: work) } else { line.async(execute: work) }
  }

  static func air(_ s: WeatherState) -> MistField.Air {
    MistField.Air(wind: SIMD2<Float>(Float(s.wind.x), Float(s.wind.y)), gust: Float(s.gust), fog: Float(s.fog), bank: Float(min(1, max(0, (s.fog - 0.3) / 0.5))), wetness: Float(s.wetness), rain: Float(s.rain), temperature: Float(s.temperature), base: Float(s.cloudBase))
  }

  override func update(_ m: Moment) {
    guard let mist else { return }
    frame += 1
    look()
    if m.time > mist.stamp + MistField.beat || m.time < mist.stamp - 2 {
      let air = Self.air(m.sky), field = mist.field, goal = m.time
      let fires = lamps.filter { $0.power > 45 }.prefix(24).map { MistField.Fire(x: $0.at.x, z: $0.at.z, power: min(3, $0.power / 25)) }
      let past = abs(goal - mist.stamp) > 6 ? m.siege.map { Weather(seed: $0.start.seed, length: $0.start.tuning.length, storm: $0.start.storm) } : nil
      let work = {
        field.set(fires: Array(fires))
        field.advance(to: goal) { t in
          guard let past else { return air }
          past.step(t - past.elapsed)
          return Self.air(past.state)
        }
        mist.post()
      }
      if abs(m.time - mist.stamp) > 6 { line.sync(execute: work) } else if !busy {
        busy = true
        line.async { [weak self] in
          work()
          DispatchQueue.main.async { self?.busy = false }
        }
      }
    }
    if blownAt >= 0, m.time > blownAt { mist.blow(SIMD2<Float>(Float(m.sky.wind.x), Float(m.sky.wind.y)), dt: min(1, m.time - blownAt)) }
    blownAt = m.time
    light(mist, m)
    let camera = host.eye.camera, size = host.viewport()
    let half = tan(Double(camera?.fieldOfView ?? 48) * .pi / 360), shape = Double(size.width / max(1, size.height))
    let tall = camera?.projectionDirection != .horizontal
    mist.aim(host.eye.simdWorldTransform, near: camera?.zNear ?? 0.55, far: camera?.zFar ?? 700, tx: tall ? half * shape : half, ty: tall ? half : half / shape, time: m.time, lamps: lamps, dither: own != nil ? 0.008 : 0)
    if frame % 12 == 1 { mist.kindle(lamps) }
    let shade = clouds?.shade, stir = frame % 4 == 1 || abs(m.time - stirredAt) > 1 || shade !== veiled
    if stir { (stirredAt, veiled) = (m.time, shade) }
    mist.serve(on: host.queue, stir: stir, clouds: shade, camp: CampGlow.map)
    wear(mist)
  }

  private func light(_ mist: Mist, _ m: Moment) {
    let flash = Float(min(1, max(0, SkyCycle.flash)))
    mist.light.moon = LightScale.moonDirection
    mist.light.moonTone = SIMD3<Float>(SkyCycle.moonLight) * Float(SkyCycle.direct) * Mist.shine + SIMD3<Float>(SkyCycle.boltLight) * flash * 0.03
    let lit = min(1, 0.32 + 1.1 * Float(max(0, m.sky.moonlight)))
    mist.light.skyTone = SIMD3<Float>(SkyCycle.horizon * 0.55 + SkyCycle.zenith * 0.45) * (1 + 2.5 * flash) * lit
    mist.light.warmTone = SIMD3<Float>(LightScale.linear(LightScale.flameKelvin))
    mist.light.hazeTone = SIMD3<Float>(HazeLaw.tone) * lit
    mist.light.extinction = Float(HazeLaw.extinction)
    mist.light.scaleHeight = Float(HazeLaw.scaleHeight)
    mist.light.shade = 0.40 * (0.35 + 0.65 * Float(m.sky.moonlight))
    let blow = Float((m.sky.wind * m.sky.wind).sum().squareRoot())
    mist.light.dew = 0.045 * (0.25 + 0.75 * Float(m.sky.fog)) * min(1, max(0, (11 - blow) / 6)) * (1 - 0.7 * Float(min(1, m.sky.rain)))
  }

  private func look() {
    if search.isEmpty {
      spots = found
      found.removeAll(keepingCapacity: true)
      search = [host.scene.rootNode]
    }
    var left = 240
    while left > 0, let node = search.popLast() {
      left -= 1
      if node.isHidden { continue }
      if let light = node.light, light.type == .omni || light.type == .spot { found.append(Spot(node: node, light: light)) }
      search.append(contentsOf: node.childNodes)
    }
    guard frame % 3 == 1 else { return }
    lamps.removeAll(keepingCapacity: true)
    for spot in spots {
      guard let node = spot.node, let light = spot.light, !node.isHidden, light.intensity > 1 else { continue }
      let at = node.simdWorldPosition, power = Float(light.intensity / .pi)
      if let twin = lamps.firstIndex(where: { simd_distance_squared($0.at, at) < 0.3 }) {
        lamps[twin].power = min(80, lamps[twin].power + power)
      } else {
        lamps.append(Mist.Lamp(at: at, power: min(80, power), reach: min(14, max(6, Float(light.attenuationEndDistance)))))
      }
    }
  }

  private func wear(_ mist: Mist) {
    guard let camera = host.eye.camera else { return }
    if camera.technique == nil, own == nil, let library = Optional(mist.library), let chain = SCNTechnique(dictionary: Mist.plain) {
      chain.library = library
      own = chain
      camera.technique = chain
    }
    if frame % 30 == 1 {
      if clouds == nil { clouds = CloudView.live }
      if let map = clouds?.peaks, ObjectIdentifier(map) != peaks {
        peaks = ObjectIdentifier(map)
        line.async { mist.cast(peaks: map) }
      }
    }
    if let chain = camera.technique, chain !== worn {
      for (name, socket) in sockets { chain.setValue(socket, forKey: name) }
      worn = chain
    }
  }
}
