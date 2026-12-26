import Foundation

struct Limits {
  var speed = 4.5
  var gain = 5.0
  var turnStill = 200.0
  var turnMoving = 120.0
  var jerk = 60.0
  static let man = Limits()
  static let troll = Limits(speed: 4, gain: 2.5, turnStill: 90, turnMoving: 60, jerk: 25)
  static let flyer = Limits(speed: 45, gain: 14, turnStill: 90, turnMoving: 90, jerk: 60)
  static let engine = Limits(speed: 1.6, gain: 0.6, turnStill: 12, turnMoving: 12, jerk: 6)
}

final class Tracker {
  struct State { var p = SIMD3<Double>(); var v = SIMD3<Double>(); var a = SIMD3<Double>(); var h = 0.0; var n = 0; var t = 0.0 }
  struct Fault { var what: String; var id: Int; var t: Double; var value: Double; var at: SIMD3<Double> }
  private var states: [Int: State] = [:]
  private(set) var worst: [String: Fault] = [:]
  private(set) var counts: [String: Int] = [:]
  private(set) var who: [String: Set<Int>] = [:]
  private(set) var samples = 0
  var peaks: [String: [Double]] = [:]
  let name: String
  init(_ name: String) { self.name = name }

  func forget(_ id: Int) { states[id] = nil }

  private func fault(_ what: String, _ id: Int, _ t: Double, _ value: Double, _ at: SIMD3<Double>) {
    counts[what, default: 0] += 1
    who[what, default: []].insert(id)
    if value > worst[what]?.value ?? 0 { worst[what] = Fault(what: what, id: id, t: t, value: value, at: at) }
  }

  func feed(_ id: Int, _ p: SIMD3<Double>, heading: Double, t: Double, dt: Double, _ limit: Limits = .man) {
    guard var s = states[id] else {
      states[id] = State(p: p, h: heading, n: 1, t: t)
      return
    }
    guard dt > 1e-6 else { return }
    samples += 1
    let d = p - s.p
    let flat = (d.x * d.x + d.z * d.z).squareRoot()
    let v = d / dt
    let speed = flat / dt
    let turn = abs(atan2(sin(heading - s.h), cos(heading - s.h))) * 180 / .pi / dt
    if flat > max(0.6, limit.speed * dt * 3) { fault("jump m", id, t, flat, p) } else if speed > limit.speed { fault("speed m/s", id, t, speed, p) }
    let top = speed > 1 ? limit.turnMoving : limit.turnStill
    if turn > top { fault(speed > 1 ? "turn while moving deg/s" : "turn deg/s", id, t, turn, p) }
    if abs(d.y) / dt > 3 { fault("height m/s", id, t, abs(d.y) / dt, p) }
    if s.n >= 2 {
      let a = (v - s.v) / dt
      let pull = (a.x * a.x + a.z * a.z).squareRoot()
      if pull > limit.gain { fault("start or stop m/s2", id, t, pull, p) }
      if speed > 0.3, s.v.x * s.v.x + s.v.z * s.v.z > 0.09 {
        let c = (d.x * sin(heading) + d.z * cos(heading)) / max(1e-9, flat)
        if abs(c) < 0.5 { fault("moves sideways m/s", id, t, speed, p) }
        if c > 0.5 { counts["along +z heading", default: 0] += 1 } else if c < -0.5 { counts["along -z heading", default: 0] += 1 }
      }
      s.a = a
    }
    s.v = v
    s.p = p
    s.h = heading
    s.n += 1
    s.t = t
    states[id] = s
  }

  func report() {
    say("TRACK \(name): \(states.count) bodies, \(samples) steps")
    for (k, n) in counts.sorted(by: { $0.key < $1.key }) {
      if let w = worst[k] {
        say(String(format: "  %@: %d steps (%.2f%%), %d bodies, worst %.2f by %d at t=%.1f (%.1f, %.1f, %.1f)",
          k, n, 100 * Double(n) / Double(max(1, samples)), who[k]?.count ?? 0, w.value, w.id, w.t, w.at.x, w.at.y, w.at.z))
      } else { say("  \(k): \(n)") }
    }
  }
}
