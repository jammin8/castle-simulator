import Foundation

extension SightLand {
  func sees(opening id: Int, from eye: SightLedger.Eye, _ scene: SightScene) -> Bool {
    let p = Openings.plan[id], gate = p.of ?? id
    let wall = Site.gates.indices.contains(gate) ? Site.course.legs[Site.course.gates[gate]].wall : -1
    let o = Observer(x: eye.x, z: eye.z, eye: eye.y, front: SIMD2(0, 1), arc: 1)
    return line(o, Double(p.at.x), Double(p.at.z), nil, scene, skip: wall) > 0.3
  }
}

extension Openings.State {
  func kept(_ id: Int) -> Bool {
    let gate = Openings.plan[id].of ?? id
    return Site.gates.indices.contains(gate) && Site.gates[gate].kind != .ramp && now[gate].strength > 0 && ![.broken, .gone].contains(now[gate].state)
  }

  func gates(by attacker: Bool, knows: Bool) -> [SightGate] {
    Openings.plan.map { p in
      func at(_ e: SightLedger.Eye) -> SIMD3<Float> { SIMD3(Float(e.x), Float(e.y), Float(e.z)) }
      return SightGate(id: p.id, x: Double(p.at.x), z: Double(p.at.z), secret: Openings.secret.contains(p.id) && !knows, watched: kept(p.id),
                       admits: { p.admits(at($0)) }, reads: { p.reads(attacker, from: at($0)) })
    }
  }

  mutating func look(by attacker: Bool, _ eyes: [SightLedger.Eye], tick: Int, knows: Bool, line: (Int, SightLedger.Eye) -> Bool) {
    for g in gates(by: attacker, knows: knows) {
      for s in SightLedger.glimpses(attacker, eyes, [g], line: { e, _, _ in line(g.id, e) }) { look(s.gate, by: attacker, tick: tick, exact: s.exact) }
    }
  }

  func fact(_ id: Int, by attacker: Bool) -> SightFact? {
    guard let s = seen(id, by: attacker) else { return nil }
    let p = Openings.plan[id]
    return SightFact(value: Double(s.strength), x: Double(p.at.x), z: Double(p.at.z), seenAt: Double(s.tick) / Siege.rate, rough: !s.exact)
  }
}
