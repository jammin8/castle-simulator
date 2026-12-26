import Foundation
import simd

enum Picked: Equatable {
  case company(Int)
  case engine(Int)
  case opening(Int)
  case section(Int, corner: Bool)
  case building(Int)
  case ground(Site.Spot, y: Double)
}

extension HUD {
  func picked(_ p: CGPoint, past own: Bool = false) -> Picked? {
    guard let c = command else { return nil }
    let all = c.picture
    let shield = mapping ? nil : stone(p)?.far
    func clear(_ x: Double, _ z: Double) -> Bool { shield.map { hypot(eyePoint().x - x, eyePoint().z - z) < $0 + 1 } ?? true }
    func nearest(_ ids: (Body) -> Bool) -> Int? {
      bodies.filter(ids).compactMap { b -> (Int, Double)? in
        guard let o = body(b.x, b.z, b.y - ground(b.x, b.z)), o.hit(p), mapping || visible(b.x, b.y + 1.6, b.z) else { return nil }
        return (b.id, hypot(o.middle.x - p.x, o.middle.y - p.y))
      }.min { $0.1 < $1.1 }?.0
    }
    if !own {
      if let id = nearest({ $0.attacker == c.attacker && c.status($0.id) != nil }) { return .company(id) }
      if let e = all.engines.first(where: { $0.health > 0 && body($0.at.x, $0.at.z)?.hit(p) ?? false }) { return .engine(e.id) }
    }
    if let id = nearest({ $0.attacker != c.attacker && clear($0.x, $0.z) }) { return .company(id) }
    if !mapping, let people {
      var close = [(id: Int, at: SIMD3<Double>, far: Double)]()
      people(bodies.reduce(UInt32(0)) { $1.attacker != c.attacker ? $0 | 1 << UInt32($1.id) : $0 }) { id, at in
        let q = SIMD3<Double>(at)
        guard let s = screen(q.x, q.y + 0.9, q.z), bounds.insetBy(dx: -60, dy: -60).contains(s), let top = screen(q.x, q.y + 1.9, q.z) else { return }
        let d = hypot(s.x - p.x, s.y - p.y)
        if d < max(8, hypot(top.x - s.x, top.y - s.y) * 1.3), clear(q.x, q.z) { close.append((id, q, d)) }
      }
      if let one = close.sorted(by: { $0.far < $1.far }).prefix(6).first(where: { visible($0.at.x, $0.at.y + 1.6, $0.at.z) }) { return .company(one.id) }
    }

    let front = sight.blend < 0.5, eye = eyePoint()
    func depth(_ x: Double, _ z: Double) -> Double { hypot(eye.x - x, eye.z - z) }
    let houses = Site.buildings.filter { all.known.places[$0.id].standing > 0 && (house($0, front ? $0.height : 0)?.hit(p, pad: 8) ?? false) }
    if let b = houses.min(by: { depth($0.at.x, $0.at.z) < depth($1.at.x, $1.at.z) }) { return .building(b.id) }
    let gates = HUD.gateways.filter { $0.gate.kind != .ramp && (slab($0.a, $0.b, $0.thick, front ? $0.tall : 0)?.hit(p, pad: 8) ?? false) }
    if let w = gates.min(by: { depth($0.gate.at.x, $0.gate.at.z) < depth($1.gate.at.x, $1.gate.at.z) }) { return .opening(w.gate.id) }
    if front, let t = stone(p) {
      let near = Site.walls.filter { $0.ring != .keep }.min { Site.distance(t.at, $0.from, $0.to) < Site.distance(t.at, $1.from, $1.to) }!
      if Site.distance(t.at, near.from, near.to) < 3 { return Command.section(near.id, t.at).map { .section($0, corner: near.ring == .outer) } }
      let away = SIMD2(eye.x - t.at.x, eye.z - t.at.z), foot = standing(SIMD2(t.at.x, t.at.z) + away / max(0.1, hypot(away.x, away.y)) * (t.wide + 3))
      return .ground(Site.Spot(foot.x, foot.y), y: ground(foot.x, foot.y))
    }
    var best: (wall: Site.Wall, on: Site.Spot, far: Double)?
    for w in Site.walls {
      let a = SIMD2(w.from.x, w.from.z), b = SIMD2(w.to.x, w.to.z)
      guard slab(a, b, w.thickness, front ? w.height : 0)?.hit(p, pad: front && w.ring == .outer ? 4 : front ? 0 : 6) == true else { continue }
      guard let q = front ? face(a, b, w.thickness, w.height, p).map({ Site.Spot($0.x, $0.z) }) : soil(p).map({ Site.Spot($0.x, $0.y) }) else { continue }
      let d = depth(q.x, q.z)
      if d < best?.far ?? .infinity { best = (w, q, d) }
    }
    if let (w, on, _) = best {
      if w.ring == .keep {
        return Site.gates.filter { $0.ring == .keep }.min { Command.gap($0.at, on) < Command.gap($1.at, on) }.map { .opening($0.id) }
      }
      return Command.section(w.id, on).map { .section($0, corner: w.ring == .outer && min(Command.gap(on, w.from), Command.gap(on, w.to)) < 6) }
    }
    guard let g = soil(p).map(standing(_:)), g.x > Site.west, g.x < Site.east, g.y > Site.north, g.y < Site.south else { return nil }
    return .ground(Site.Spot(g.x, g.y), y: ground(g.x, g.y))
  }

  static let towers: [(at: Site.Spot, wide: Double, top: Double)] =
    [-36.65, -23.35, -6.65, 6.65, 23.35, 36.65].map { (Site.Spot($0, 0), 2.6, 12) } + [
      (Site.Spot(-46, 0), 3.7, 13.5), (Site.Spot(46, 0), 3.7, 13.5), (Site.Spot(-5.3, -33.4), 2.4, 14.2), (Site.Spot(5.3, -33.4), 2.4, 14.2),
      (Site.Spot(-18.6, -37), 3.6, 19), (Site.Spot(56.5, -3.5), 7.2, 23.5), (Site.Spot(66.8, -36.5), 6.2, 39), (Site.Spot(-31, -49), 4.4, 26),
      (Site.Spot(31, -51), 3.2, 25), (Site.Spot(49.6, -48.6), 5.2, 32),
    ]
  private func stone(_ p: CGPoint) -> (at: Site.Spot, wide: Double, top: Double, far: Double)? {
    guard toBattle == nil else { return nil }
    let r = ray(p), from = SIMD3<Double>(r.from), way = SIMD3<Double>(r.along)
    let flat = way.x * way.x + way.z * way.z
    guard flat > 1e-12 else { return nil }
    let end = soil(p).map { (($0.x - from.x) * way.x + ($0.y - from.z) * way.z) / flat } ?? .infinity
    var best: (tower: (at: Site.Spot, wide: Double, top: Double), t: Double)?
    for one in HUD.towers {
      let dx = from.x - one.at.x, dz = from.z - one.at.z
      let b = dx * way.x + dz * way.z, c = dx * dx + dz * dz - one.wide * one.wide, root = b * b - flat * c
      guard root > 0, c > 0 else { continue }
      let enter = (-b - root.squareRoot()) / flat, leave = (-b + root.squareRoot()) / flat
      let cap = way.y < 0 ? (one.top - from.y) / way.y : 0, t = max(enter, cap)
      guard t > 0, t < leave, t < end - 1e-6, from.y + way.y * t <= one.top + 0.01, t < best?.t ?? .infinity else { continue }
      best = (one, t)
    }
    return best.map { ($0.tower.at, $0.tower.wide, $0.tower.top, $0.t * flat.squareRoot()) }
  }

  func standing(_ p: SIMD2<Double>) -> SIMD2<Double> {
    var p = p
    for _ in 0..<2 {
      for w in Site.walls {
        let a = SIMD2(w.from.x, w.from.z), b = SIMD2(w.to.x, w.to.z), d = b - a, size = (d * d).sum()
        let t = min(1, max(0, ((p - a) * d).sum() / size)), foot = a + d * t, off = p - foot, gap = (off * off).sum().squareRoot()
        let need = w.thickness / 2 + 3.4
        guard gap < need, !Site.gates.contains(where: { $0.ring == w.ring && hypot($0.at.x - foot.x, $0.at.z - foot.y) < $0.width / 2 + 1 }) else { continue }
        let n = Siege.outward(w.id), side = gap > 0.05 ? off / gap : SIMD2(-n.x, -n.z)
        p = foot + side * need
      }
    }
    return p
  }

  func aimed(_ p: Picked) -> Aimed? {
    func high(_ at: Site.Spot, _ up: Double) -> Double { ground(at.x, at.z) + up }
    switch p {
    case .company(let id):
      return bodies.first { $0.id == id }.map { Aimed(thing: .foe(id), x: $0.x, y: $0.y + 1, z: $0.z) }
    case .building(let id):
      let b = Site.buildings[id]
      return Aimed(thing: .building(id), x: b.at.x, y: high(b.at, b.height * 0.5), z: b.at.z)
    case .opening(let id):
      let g = Site.gates[id]
      return Aimed(thing: g.ring == .keep ? .keep : .gate(id), x: g.at.x, y: high(g.at, 3), z: g.at.z)
    case .section(let id, let corner):
      let at = Siege.sections[id].at
      return Aimed(thing: .section(id), x: at.x, y: high(at, 2), z: at.z, tower: corner)
    case .ground(let at, let y): return Aimed(thing: .ground, x: at.x, y: y, z: at.z)
    case .engine: return nil
    }
  }
}
