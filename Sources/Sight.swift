import Foundation

enum SightCause: String { case unseen, sight, torch, contact, fire, lightning, volley, open }

struct SightFire {
  var x: Double
  var z: Double
  var power: Double
}

struct SightScene {
  var weather = WeatherState()
  var fires = [SightFire]()
  var openings = [(x: Double, z: Double, width: Double)]()
  var lostBuildings = Set<Int>()
  var depths = [(SIMD3<Double>, SIMD3<Double>) -> Double]()
  var misty = false
  var flash = 0.0

  var reach: Double {
    let gloom = min(1, 0.52 * weather.rain + (misty ? 0 : 0.5 * weather.fog))
    return max(26, 62 - 34 * gloom + 22 * (weather.moonlight - 0.55)) + 140 * day
  }

  var day: Double { weather.dawn * ease(0.25, 0.9, weather.dawn) }
}

struct SightTarget {
  var id = 0
  var x = 0.0
  var y = 0.0
  var z = 0.0
  var wall = -1
  var lit = true
  var bulk = 1.0
  var shot = 99.0
}

struct SightSound: Equatable {
  var x = 0.0
  var z = 0.0
  var spread = 0.0
  var at = -1.0
}

struct SightTrace: Equatable {
  var fade = 0.0
  var seenAt = 0.0
}

struct SightView: Equatable {
  var id = 0
  var level = 0.0
  var cause = SightCause.unseen
  var seen = false
  var x = 0.0
  var z = 0.0
  var seenAt = -1.0
  var sure = false
  var memory = 0.0
  var sound: SightSound?
  var drawn: Bool { level > 0.012 }
  var heard: Bool { seen && level > 0.08 }
  var hits: Bool { seen && level > 0.45 }
}

private func ease(_ a: Double, _ b: Double, _ x: Double) -> Double {
  let t = min(1, max(0, (x - a) / (b - a)))
  return t * t * (3 - 2 * t)
}

struct SightLand {
  struct Observer {
    var x: Double
    var z: Double
    var eye: Double
    var front: SIMD2<Double>
    var arc: Double
    var wall = -1
    var keen = 1.0
  }

  static let west = -160.0, north = -200.0, cell = 2.5, side = 128
  let heights: [Float]
  let sentries: [(wall: Int, post: Observer)]

  init(_ height: (Double, Double) -> Double) {
    let n = Self.side
    var h = [Float](repeating: 0, count: n * n)
    for j in 0..<n {
      for i in 0..<n { h[j * n + i] = Float(height(Self.west + (Double(i) + 0.5) * Self.cell, Self.north + (Double(j) + 0.5) * Self.cell)) }
    }
    heights = h
    var posts = [(wall: Int, post: Observer)]()
    let course = Site.course
    for w in Site.walls {
      let span = course.lengths[w.id], count = max(1, Int(span / 22))
      for k in 0..<count {
        let run = (Double(k) + 0.5) / Double(count) * span
        let g = course.legs[course.leg(at: run, on: w.id)], t = (run - g.start) / g.length
        let x = g.from.x + (g.to.x - g.from.x) * t + g.out.x * g.thickness * 0.5, z = g.from.z + (g.to.z - g.from.z) * t + g.out.z * g.thickness * 0.5
        posts.append((w.id, Observer(x: x, z: z, eye: (g.walk ?? height(x, z) + g.height) + 1.7, front: SIMD2(g.out.x, g.out.z), arc: 0, wall: w.id)))
      }
    }
    sentries = posts
  }

  @inline(__always) func ground(_ x: Double, _ z: Double) -> Double {
    let n = Self.side
    let u = min(Float(n) - 1.001, max(0, Float((x - Self.west) / Self.cell) - 0.5))
    let v = min(Float(n) - 1.001, max(0, Float((z - Self.north) / Self.cell) - 0.5))
    let i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j), k = j * n + i
    return heights.withUnsafeBufferPointer { h in
      let low = h[k] + (h[k + 1] - h[k]) * a, high = h[k + n] + (h[k + n + 1] - h[k + n]) * a
      return Double(low + (high - low) * b)
    }
  }

  func line(_ o: Observer, _ x: Double, _ z: Double, _ top: Double?, _ scene: SightScene, skip: Int = -1) -> Double {
    let dx = x - o.x, dz = z - o.z, far = hypot(dx, dz)
    guard far > 1 else { return 1 }
    let end = top ?? ground(x, z) + 1.9
    var open = 1.0
    let steps = max(1, min(70, Int(far / 2.5)))
    for k in 1..<max(2, steps) {
      let t = Double(k) / Double(steps)
      let gap = o.eye + (end - o.eye) * t - ground(o.x + dx * t, o.z + dz * t)
      if gap < 0.7 {
        open = min(open, max(0, (gap + 0.5) / 1.2))
        if open <= 0 { return 0 }
      }
    }
    let legs = Site.course.legs
    let west = min(o.x, x) - 0.01, east = max(o.x, x) + 0.01, north = min(o.z, z) - 0.01, south = max(o.z, z) + 0.01
    for w in legs where w.wall != skip && w.wall != o.wall {
      if w.high.x < west || w.low.x > east || w.high.z < north || w.low.z > south { continue }
      let ex = w.to.x - w.from.x, ez = w.to.z - w.from.z
      let cross = dx * ez - dz * ex
      guard abs(cross) > 1e-9 else { continue }
      let gx = w.from.x - o.x, gz = w.from.z - o.z
      let t = (gx * ez - gz * ex) / cross, s = (gx * dz - gz * dx) / cross
      guard t > 0.001, t < 0.999, s >= 0, s <= 1 else { continue }
      let px = o.x + dx * t, pz = o.z + dz * t
      let top = w.walk ?? ground(px, pz) + w.height
      let gap = o.eye + (end - o.eye) * t - top
      if gap > 0.4 { continue }
      if scene.openings.contains(where: { hypot(px - $0.x, pz - $0.z) < $0.width / 2 }) { continue }
      open = min(open, max(0, (gap + 0.4) / 0.8))
      if open <= 0 { return 0 }
    }
    for b in Site.buildings where !scene.lostBuildings.contains(b.id) {
      let reach = (b.width + b.depth) / 2
      let near = min(1, max(0, ((b.at.x - o.x) * dx + (b.at.z - o.z) * dz) / (far * far)))
      guard hypot(o.x + dx * near - b.at.x, o.z + dz * near - b.at.z) < reach else { continue }
      let c = cos(b.heading), n = sin(b.heading)
      let ox = o.x - b.at.x, oz = o.z - b.at.z
      let px = ox * c - oz * n, pz = ox * n + oz * c, qx = dx * c - dz * n, qz = dx * n + dz * c
      var a = 0.0, z = 1.0
      for (p, q, half) in [(px, qx, b.width / 2), (pz, qz, b.depth / 2)] {
        if abs(q) < 1e-9 {
          if abs(p) > half { a = 2 }
          continue
        }
        let u = (-half - p) / q, v = (half - p) / q
        a = max(a, min(u, v))
        z = min(z, max(u, v))
      }
      guard a < z, a > 0.001 || z < 0.999, z - a < 0.999 else { continue }
      let gap = o.eye + (end - o.eye) * z - ground(b.at.x, b.at.z) - b.height * 0.8
      open = min(open, max(0, (gap + 0.4) / 0.8))
      if open <= 0 { return 0 }
    }
    open *= woods(o, x, z, end)
    for depth in scene.depths { open *= exp(-max(0, depth(SIMD3(o.x, o.eye, o.z), SIMD3(x, end, z)))) }
    return open
  }

  static let thickets = Site.zones.filter { !$0.inside && $0.cover >= 0.25 }

  func woods(_ o: Observer, _ x: Double, _ z: Double, _ end: Double) -> Double {
    let dx = x - o.x, dz = z - o.z, far = max(1, hypot(dx, dz))
    var thick = 0.0
    for w in Self.thickets {
      let along = ((w.at.x - o.x) * dx + (w.at.z - o.z) * dz) / far
      let off = hypot(o.x + dx / far * along - w.at.x, o.z + dz / far * along - w.at.z)
      guard off < w.radius else { continue }
      let half = (w.radius * w.radius - off * off).squareRoot()
      let a = max(0, along - half), b = min(far, along + half)
      guard b > a else { continue }
      var within = 0.0
      for k in 0..<4 {
        let d = a + (b - a) * (Double(k) + 0.5) / 4, t = d / far
        if o.eye + (end - o.eye) * t - ground(o.x + dx * t, o.z + dz * t) < 8 { within += (b - a) / 4 }
      }
      thick += w.cover * within / 9
    }
    return exp(-thick)
  }

  func facing(_ o: Observer, _ x: Double, _ z: Double) -> Double {
    let dx = x - o.x, dz = z - o.z, far = max(0.5, hypot(dx, dz))
    let front = (dx * o.front.x + dz * o.front.y) / far
    if o.arc <= 0 { return ease(0.02, 0.4, front) }
    return max(o.arc, o.arc + (1 - o.arc) * ease(-0.4, 0.7, front))
  }

  func height(gain o: Observer, _ x: Double, _ z: Double) -> Double {
    1 + min(0.7, max(-0.12, (o.eye - 1.7 - ground(x, z)) * 0.016))
  }

  func cover(_ x: Double, _ z: Double) -> Double {
    var c = 0.0
    for zone in Site.zones where zone.cover > 0 {
      let d = hypot(x - zone.at.x, z - zone.at.z)
      if d < zone.radius * 1.3 { c = max(c, zone.cover * (1 - ease(zone.radius * 0.7, zone.radius * 1.3, d))) }
    }
    return c
  }
}

extension SightScene {
  func light(_ x: Double, _ z: Double) -> Double {
    var sum = 0.12 + 0.25 * weather.moonlight + day
    for f in fires {
      let d = hypot(x - f.x, z - f.z)
      sum += f.power / (1 + d * d / 60)
    }
    return min(1.5, sum)
  }
}

extension SightScene {
  func glare(_ o: SightLand.Observer, _ x: Double, _ z: Double) -> (blind: Double, behind: Double) {
    let dx = x - o.x, dz = z - o.z, far = max(1, hypot(dx, dz))
    var blind = 0.0, behind = 0.0
    for f in fires {
      let fx = f.x - o.x, fz = f.z - o.z, d = hypot(fx, fz)
      guard d > 2.5, d < 110 else { continue }
      let front = (fx * dx + fz * dz) / (d * far)
      guard front > 0.86 else { continue }
      let aligned = ease(0.86, 0.995, front)
      if d < far - 5 { blind += f.power * aligned * 26 / (18 + d) }
      if d > far + 1.5 { behind = max(behind, min(1, f.power * 1.6) * ease(0.93, 0.997, front) * (1 - ease(20, 55, d - far))) }
    }
    return (1 / (1 + 0.6 * blind), behind)
  }
}

extension SightLand {
  func judge(_ u: SightTarget, _ watching: [Observer], _ scene: SightScene) -> (clarity: Double, cause: SightCause) {
    var best = 0.0
    var cause = SightCause.unseen
    let light = scene.light(u.x, u.z), hidden = 1 - 0.55 * cover(u.x, u.z)
    for o in watching {
      let d = hypot(o.x - u.x, o.z - u.z)
      let base = scene.reach * height(gain: o, u.x, u.z) * hidden * o.keen * u.bulk
      guard d < base * 2.7 || scene.flash > 0.15 && d < 130 else { continue }
      let front = facing(o, u.x, u.z)
      guard front > 0.01 else { continue }
      let (blind, behind) = scene.glare(o, u.x, u.z)
      var value = 0.0, why = SightCause.sight
      func offer(_ v: Double, _ c: SightCause) { if v > value { (value, why) = (v, c) } }
      let face = 1 - 0.62 * ease(46, 62, d) * (1 - ease(0.6, 0.95, light))
      offer(min(face, 1 - ease(0.45, 1.05, d / (base * front * blind * (0.66 + 0.55 * min(1.2, light))))), light > 0.75 ? .fire : .sight)
      if behind > 0.05 { offer(0.62 * behind * (1 - ease(0.9, 1.7, d / (base * front))), .fire) }
      if u.lit { offer(0.2 * (1 - ease(1.2, 2.4, d / (base * front * blind))), .torch) }
      if scene.flash > 0.15 { offer(0.85 * ease(0.1, 0.6, scene.flash) * (1 - ease(70, 130, d)), .lightning) }
      if u.shot < 1.2 { offer(0.3 * (1 - ease(1.1, 1.9, d / (base * front))), .volley) }
      guard value > best else { continue }
      value *= line(o, u.x, u.z, u.y, scene, skip: u.wall)
      if value > best { (best, cause) = (value, why) }
      if best > 0.97 { break }
    }
    return (best, cause)
  }
}

final class Sight {
  static let shared = Sight()

  private struct Mind {
    var level = 0.0
    var speed = 0.0
    var goal = 0.0
    var brief = false
    var seen = false
    var cause = SightCause.unseen
    var figure: Stage.Figure?
    var seenAt = -1.0
    var sure = false
    var sound: SightSound?
    var was: SIMD3<Double>?
  }

  var on = false
  private weak var night: Siege?
  var mist: ((SIMD3<Double>, SIMD3<Double>) -> Double)?
  var smoke: ((SIMD3<Double>, SIMD3<Double>) -> Double)?
  private(set) var land: SightLand?
  private(set) var open = true
  private(set) var side = true
  private(set) var views = [SightView]()
  private var minds = [Mind]()
  private struct Memo<Thing> {
    var thing: Thing
    var seenAt: Double
    var live: Bool
    var plain = true
  }
  private var engines = [Int: Memo<Siege.Engine>]()
  private var ladders = [Int: Memo<Siege.Ladder>]()
  static let ladderFade = 60.0, ladderMemory = 240.0, engineFade = 120.0, engineMemory = 480.0
  private var clock = -1.0
  private var looked = -100.0
  private var turn = 0
  private static let shifts = 3
  static let spread = 26.0
  static let memory = 90.0
  private var flash = 0.0
  private let men = UnsafeMutablePointer<Crowd.Soldier>.allocate(capacity: Crowd.capacity)
  private var blows: UnsafeMutablePointer<Crowd.Event>?
  private var room = 0

  static let hearths: [SightFire] = Site.gates.prefix(3).flatMap { g in
    let leg = Site.course.legs[Site.course.gates[g.id]]
    return [(-3.9, 3, 0.42), (3.9, 3, 0.42), (-9.8, 2.5, 0.3), (9.8, 2.5, 0.3)].map { (along: Double, out: Double, power: Double) in
      SightFire(x: g.at.x + leg.along.x * along + leg.out.x * out, z: g.at.z + leg.along.z * along + leg.out.z * out, power: power)
    }
  }

  deinit {
    men.deallocate()
    blows?.deallocate()
  }

  func prepare(_ height: (Double, Double) -> Double) { land = SightLand(height) }

  func begin(_ siege: Siege?) {
    if siege == nil || night !== siege { reset() }
  }

  func reset() {
    minds = []
    views = []
    engines = [:]
    ladders = [:]
    clock = -1
    looked = -100
    flash = 0
    open = true
  }

  func look(_ siege: Siege, sky: WeatherState, open all: Bool, height: (Double, Double) -> Double) -> Stage {
    var stage = Stage(siege, height: height)
    if night !== siege || stage.time < clock || minds.count != stage.figures.count || side != stage.playerAttacks {
      reset()
      night = siege
      side = stage.playerAttacks
      minds = [Mind](repeating: Mind(), count: stage.figures.count)
    }
    let first = clock < 0, dt = first ? 0 : stage.time - clock
    clock = stage.time
    open = all || !on || siege.start.options.fullSight
    flash = max(sky.flash, flash * exp(-dt * 4))
    guard on else {
      publish(stage)
      return stage
    }
    if land == nil { prepare(height) }
    if first || stage.time - looked >= 0.099 {
      looked = stage.time
      turn = (turn + 1) % Sight.shifts
      observe(stage, siege, sky, all: first)
    }
    refresh(stage)
    for i in stage.figures.indices where stage.figures[i].attacker != side {
      if stage.figures[i].hp <= 0 || stage.figures[i].gone { (minds[i].goal, minds[i].seen) = (0, false) }
      if minds[i].seen { (minds[i].figure, minds[i].seenAt) = (stage.figures[i], stage.time) }
      if !minds[i].seen, stage.time - minds[i].seenAt > Sight.memory { minds[i].sure = false }
      if first { minds[i].level = minds[i].goal }
      stage.figures[i].known = open || minds[i].seen || minds[i].level > 0.012
    }
    publish(stage)
    return stage
  }

  private func refresh(_ stage: Stage) {
    for l in stage.ladders where ladders[l.id]?.live == true { (ladders[l.id]!.thing, ladders[l.id]!.seenAt) = (l, stage.time) }
    for e in stage.engines where engines[e.id]?.live == true { engines[e.id] = Memo(thing: e, seenAt: stage.time, live: true) }
    let standing = Set(stage.ladders.map(\.id))
    for (id, m) in ladders where m.live && !m.plain && !standing.contains(id) { ladders[id]!.live = false }
    ladders = ladders.filter { id, m in m.live ? standing.contains(id) : stage.time - m.seenAt < Sight.ladderMemory }
    engines = engines.filter { id, m in m.live ? stage.engines.contains { $0.id == id } : stage.time - m.seenAt < Sight.engineMemory }
  }

  var liveLadders: Set<Int> { Set(ladders.filter(\.value.live).keys) }
  var liveEngines: Set<Int> { Set(engines.filter(\.value.live).keys) }

  static func target(_ l: Siege.Ladder, _ land: SightLand) -> SightTarget {
    let course = Site.course, g = course.legs[course.foot(l.at, on: l.wall).leg], out = g.thickness / 2 + 2
    let x = l.at.x + g.out.x * out, z = l.at.z + g.out.z * out
    return SightTarget(x: x, y: land.ground(x, z) + 3, z: z, wall: -1, lit: false)
  }

  func trace(ladder id: Int) -> SightTrace? {
    open ? nil : ladders[id].map { SightTrace(fade: $0.live ? 0 : min(1, max(0, clock - $0.seenAt) / Sight.ladderFade), seenAt: $0.seenAt) }
  }

  func trace(engine id: Int) -> SightTrace? {
    open ? nil : engines[id].map { SightTrace(fade: $0.live ? 0 : min(1, max(0, clock - $0.seenAt) / Sight.engineFade), seenAt: $0.seenAt) }
  }

  private func observe(_ stage: Stage, _ siege: Siege, _ sky: WeatherState, all: Bool) {
    guard let land else { return }
    var scene = SightScene()
    scene.weather = sky
    scene.flash = flash
    scene.depths = [mist, smoke].compactMap { $0 }
    scene.misty = mist != nil
    scene.fires = Sight.hearths + stage.places.filter { $0.fire > 0.05 }.map { SightFire(x: Site.buildings[$0.id].at.x, z: Site.buildings[$0.id].at.z, power: 1.4 * $0.fire) }
    scene.openings = Site.gates.filter { stage.gates[$0.id] <= 0 }.map { ($0.at.x, $0.at.z, $0.width) }
      + Siege.sections.filter { stage.sections[$0.id] <= 0 }.map { ($0.at.x, $0.at.z, 8) }
    scene.lostBuildings = Set(stage.places.filter { !$0.usable }.map(\.id))
    var watching = [SightLand.Observer]()
    let own = stage.figures.filter { $0.attacker == side && $0.hp > 0 && !$0.gone && !$0.routed }
    for f in own {
      let lift = f.inside.map { Site.buildings[$0].height * 0.6 } ?? 0
      watching.append(SightLand.Observer(x: f.x, z: f.z, eye: f.y + 1.7 + lift, front: SIMD2(sin(f.heading), cos(f.heading)), arc: 0.62, wall: f.onWall ?? -1, keen: f.people.night))
    }
    if !side {
      watching += land.sentries.compactMap { s in
        own.first { $0.onWall == s.wall && hypot($0.x - s.post.x, $0.z - s.post.z) < Sight.spread }.map { f in
          var post = s.post
          post.keen = f.people.night
          return post
        }
      }
    }
    func nearest(_ x: Double, _ z: Double) -> [SightLand.Observer] {
      watching.map { ($0, ($0.x - x) * ($0.x - x) + ($0.z - z) * ($0.z - z)) }.sorted { $0.1 < $1.1 }.map(\.0)
    }
    let wings = siege.night.wings, companies = siege.night.companies, reported = siege.night.seen[side ? 0 : 1]
    for f in stage.figures where f.attacker != side && f.hp > 0 && !f.gone && (all || f.id % Sight.shifts == turn) {
      var t = SightTarget(id: f.id, x: f.x, y: f.y + 1.9, z: f.z, wall: f.onWall ?? -1)
      t.shot = stage.time - f.lastShot
      t.lit = wings[companies[f.id].wing].intent.torches != .dark && f.inside == nil
      if f.inside != nil { t.bulk = 0.35 }
      var (clarity, cause) = land.judge(t, nearest(t.x, t.z), scene)
      if reported.indices.contains(f.id), reported[f.id], clarity < 0.07 { (clarity, cause) = (0.07, .sight) }
      let gaps = own.map { ($0, hypot($0.x - f.x, $0.z - f.z) - ($0.target == f.id || f.target == $0.id ? 6 : 0)) }
      if let (o, near) = gaps.min(by: { $0.1 < $1.1 }), clarity < 1, near < 12 {
        let eye = SightLand.Observer(x: o.x, z: o.z, eye: o.y + 1.7, front: SIMD2(0, 1), arc: 1, wall: o.onWall ?? -1)
        if near < 6 || land.line(eye, f.x, f.z, t.y, scene, skip: t.wall) > 0.3 { (clarity, cause) = (1, .contact) }
      }
      var m = minds[f.id]
      if clarity > 0.45 { m.sure = true }
      let pace = m.was.map { p in stage.time > p.z ? hypot(f.x - p.x, f.z - p.y) / (stage.time - p.z) : 0 } ?? 0
      m.was = SIMD3(f.x, f.z, stage.time)
      m.sound = hear(f, pace, own, sky) ?? m.sound
      let was = m.seen
      m.seen = clarity > (was ? 0.03 : 0.06)
      m.brief = cause == .lightning || cause == .volley
      m.goal = !m.seen ? 0 : was && clarity < m.goal ? max(clarity, m.goal - 0.07) : clarity
      m.cause = m.seen ? cause : .unseen
      minds[f.id] = m
    }
    func plain(_ x: Double, _ z: Double, _ up: Double, _ wall: Int, _ bulk: Double, _ lit: Bool) -> Bool {
      let t = SightTarget(x: x, y: land.ground(x, z) + up, z: z, wall: wall, lit: lit, bulk: bulk)
      return land.judge(t, nearest(x, z), scene).clarity > 0.12
    }
    let guns = Dictionary(uniqueKeysWithValues: stage.engines.filter { $0.attacker != side }.map { ($0.id, $0) })
    for id in Set(guns.keys).union(engines.keys) where all || id % Sight.shifts == turn {
      if let e = guns[id], plain(e.at.x, e.at.z, 4, -1, 1.5, true) {
        engines[id] = Memo(thing: e, seenAt: stage.time, live: true)
      } else if let old = engines[id] {
        if plain(old.thing.at.x, old.thing.at.z, 4, -1, 1.5, true) { engines[id] = nil } else { engines[id]!.live = false }
      }
    }
    if !side {
      let now = Dictionary(uniqueKeysWithValues: stage.ladders.map { ($0.id, $0) })
      for id in Set(now.keys).union(ladders.keys) where all || id % Sight.shifts == turn {
        guard let l = now[id] ?? ladders[id]?.thing else { continue }
        let crew = now[id] != nil && stage.figures.contains { f in f.attacker && f.hp > 0 && !f.gone && minds[f.id].seen && hypot(f.x - l.at.x, f.z - l.at.z) < 25 }
        let mark = Sight.target(l, land), plain = land.judge(mark, nearest(mark.x, mark.z), scene).clarity > 0.12
        if crew || plain {
          ladders[id] = now[id].map { Memo(thing: $0, seenAt: stage.time, live: true, plain: plain) }
          if now[id] != nil {
            for (old, m) in ladders where now[old] == nil && m.thing.wall == l.wall && hypot(m.thing.at.x - l.at.x, m.thing.at.z - l.at.z) < 7 { ladders[old] = nil }
          }
        } else if ladders[id] != nil {
          ladders[id]!.live = false
        }
      }
    }
  }

  private func hear(_ f: Stage.Figure, _ pace: Double, _ own: [Stage.Figure], _ sky: WeatherState) -> SightSound? {
    let loud = f.fighting ? 85.0 : pace > 0.3 && pace < 12 ? 42 : 0
    guard loud > 0 else { return nil }
    let range = loud * (1 - 0.55 * sky.rain) * (0.5 + 0.5 * min(1, f.hp))
    guard let d = own.map({ hypot($0.x - f.x, $0.z - f.z) + ($0.fighting ? 30 : 0) }).min(), d < range else { return nil }
    let spread = 5 + d * 0.3, beat = UInt32(max(0, clock) / 8)
    let r = Sight.turn(0, UInt32(f.id) &* 7919 &+ beat) * 97, a = r * 2 * .pi
    return SightSound(x: f.x + cos(a) * spread * 0.7, z: f.z + sin(a) * spread * 0.7, spread: spread, at: clock)
  }

  func advance(_ dt: Double) {
    guard dt > 0 else { return }
    for i in minds.indices {
      let goal = minds[i].goal, rise = goal > minds[i].level
      let pull = rise ? (minds[i].brief ? 15.0 : 2.9) : 2.4
      let offset = minds[i].level - goal, fade = exp(-pull * dt), drive = (minds[i].speed + pull * offset) * dt
      minds[i].speed = (minds[i].speed - pull * drive) * fade
      minds[i].level = min(1, max(0, goal + (offset + drive) * fade))
      if goal == 0, minds[i].level < 0.012 { (minds[i].level, minds[i].speed) = (0, 0) }
    }
  }

  private func publish(_ stage: Stage) {
    views = stage.figures.map { f in
      if open || f.attacker == side { return SightView(id: f.id, level: 1, cause: .open, seen: true, x: f.x, z: f.z, seenAt: stage.time, sure: true, memory: 1) }
      let m = minds[f.id], at = m.figure
      return SightView(id: f.id, level: m.level, cause: m.cause, seen: m.seen, x: at?.x ?? 0, z: at?.z ?? 0, seenAt: m.seenAt, sure: m.sure,
                       memory: m.seenAt < 0 ? 0 : max(0, 1 - (stage.time - m.seenAt) / Sight.memory), sound: m.sound.flatMap { stage.time - $0.at < 8 ? $0 : nil })
    }
  }

  func veil(_ stage: Stage) -> Stage {
    if open || minds.count != stage.figures.count { return stage }
    publish(stage)
    var out = stage
    for i in out.figures.indices {
      let f = out.figures[i]
      if f.attacker == side {
        if let t = f.target, out.figures[t].attacker != side, !views[t].heard { out.figures[i].target = nil }
        continue
      }
      let v = views[i]
      if v.drawn {
        out.figures[i].known = true
        if !v.sure { out.figures[i] = guess(out.figures[i]) }
        if !v.heard { (out.figures[i].target, out.figures[i].fighting, out.figures[i].lastShot) = (nil, false, -100) }
        continue
      }
      var blank = Stage.Figure()
      (blank.id, blank.attacker, blank.known) = (f.id, f.attacker, false)
      if v.sure { (blank.kind, blank.people) = (f.kind, f.people) }
      if let last = minds[i].figure.map({ v.sure ? $0 : guess($0) }), v.memory > 0 { (blank.x, blank.y, blank.z, blank.heading, blank.hp) = (last.x, last.y, last.z, last.heading, last.hp) } else { blank.gone = true }
      out.figures[i] = blank
    }
    if !side {
      let now = Dictionary(uniqueKeysWithValues: stage.ladders.map { ($0.id, $0) })
      out.ladders = ladders.keys.sorted().compactMap { ladders[$0]!.live ? now[$0] ?? ladders[$0]!.thing : ladders[$0]!.thing }
    }
    let guns = Dictionary(uniqueKeysWithValues: stage.engines.map { ($0.id, $0) })
    out.engines.removeAll { $0.attacker != side }
    out.engines += engines.keys.compactMap { engines[$0]!.live ? guns[$0] ?? engines[$0]!.thing : engines[$0]!.thing }
    out.engines.sort { $0.id < $1.id }
    out.shells = out.shells.map { s in
      hidden(engine: s.engine, of: s.attacker) ? Siege.Shell(attacker: s.attacker, engine: -1, x: s.x, y: s.y, z: s.z, lands: s.lands) : s
    }
    return out
  }

  private func guess(_ f: Stage.Figure) -> Stage.Figure {
    var g = f
    (g.kind, g.people, g.job) = (0, .men, .hold)
    (g.hp, g.cohesion, g.morale, g.fatigue) = (f.hp > 0.6 ? 1 : 0.5, 1, 1, 0)
    return g
  }

  private func hidden(engine: Int, of attacker: Bool) -> Bool { attacker != side && engine >= 0 && engines[engine]?.live != true }

  static func turn(_ role: UInt8, _ seed: UInt32) -> Double {
    let r = Double((seed &* 2_654_435_769) >> 8) / 16_777_216
    if role != 0 { return 0.04 + 0.05 * r }
    return r < 0.06 ? 0.06 + r * 2 : 0.24 + 0.48 * (r - 0.06) / 0.94
  }

  func shows(company: Int, role: UInt8, seed: UInt32) -> Bool {
    open || !views.indices.contains(company) || views[company].level > Sight.turn(role, seed)
  }

  func veil(_ soldiers: UnsafeBufferPointer<Crowd.Soldier>) -> UnsafeBufferPointer<Crowd.Soldier> {
    if open || soldiers.isEmpty || soldiers.count > Crowd.capacity { return soldiers }
    let n = soldiers.count
    men.update(from: soldiers.baseAddress!, count: n)
    let hidden: (Int) -> Bool = { [self] i in
      let s = soldiers[i]
      return !shows(company: Int(s.company), role: s.role, seed: s.seed)
    }
    var gone = [Bool](repeating: false, count: n)
    for i in 0..<n where hidden(i) {
      gone[i] = true
      var s = Crowd.Soldier()
      (s.id, s.seed, s.company, s.kind, s.people, s.role, s.y) = (soldiers[i].id, soldiers[i].seed, soldiers[i].company, soldiers[i].kind, soldiers[i].people, soldiers[i].role, -500)
      s.flags = soldiers[i].flags & 1
      men[i] = s
    }
    for i in 0..<n where !gone[i] {
      men[i].flags |= 2
      let o = Int(men[i].opponentIndex)
      if o >= 0, o < n, gone[o] { (men[i].opponentIndex, men[i].opponent) = (-1, 0) }
    }
    return UnsafeBufferPointer(start: men, count: n)
  }

  func veil(_ events: UnsafeBufferPointer<Crowd.Event>) -> UnsafeBufferPointer<Crowd.Event> {
    if open || events.isEmpty { return events }
    if events.count > room {
      blows?.deallocate()
      room = events.count * 2
      blows = UnsafeMutablePointer<Crowd.Event>.allocate(capacity: room)
    }
    guard let blows else { return events }
    var n = 0
    for e in events where views.indices.contains(Int(e.company)) && views[Int(e.company)].heard {
      blows[n] = e
      n += 1
    }
    return UnsafeBufferPointer(start: blows, count: n)
  }

  func veil(_ news: [Siege.Event]) -> [Siege.Event] {
    if open { return news }
    return news.compactMap { e in
      var e = e
      if e.kind == .captain || e.kind == .engine {
        return e.side == side || views.contains { v in v.heard && v.cause != .open && hypot(v.x - e.x, v.z - e.z) < 24 } ? e : nil
      }
      if e.kind == .volley, e.source == .shell {
        if hidden(engine: e.target, of: e.side) { e.target = -1 }
        return e
      }
      guard views.indices.contains(e.unit) else { return e }
      guard views[e.unit].heard else { return nil }
      if e.kind == .volley || e.kind == .death, views.indices.contains(e.target), !views[e.target].heard {
        if e.kind == .volley { (e.x, e.z) = (views[e.target].x, views[e.target].z) }
        e.target = -1
      }
      return e
    }
  }
}
