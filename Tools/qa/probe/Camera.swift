import Cocoa
import SceneKit
@testable import vesper

enum Camera {
  struct Leg { var name: String; var pose: CameraPose; var keys: [UInt16]; var fast = false; var seconds = 6.0; var turn = 0.0; var dip = 0.0 }

  static func run() {
    let g = Stand.headless()
    Stand.night(g, seed: 7, minute: 3)
    let f = g.field!
    var legs: [Leg] = [
      Leg(name: "south wall to keep, low", pose: CameraPose(x: 0, z: 30, rise: 3, angle: 0, pitch: 0.1, distance: 20), keys: [13]),
      Leg(name: "over west wall, low", pose: CameraPose(x: -75, z: -40, rise: 12, angle: -1.57, pitch: 0.1, distance: 20), keys: [13]),
      Leg(name: "over north wall, low", pose: CameraPose(x: 8, z: -120, rise: 20, angle: .pi, pitch: 0.1, distance: 20), keys: [13]),
      Leg(name: "over east wall, low", pose: CameraPose(x: 78, z: -40, rise: 6, angle: 1.57, pitch: 0.1, distance: 20), keys: [13]),
      Leg(name: "high, fast, forward", pose: CameraPose(x: 0, z: 60, rise: 2, angle: 0, pitch: 0.7, distance: 190), keys: [13], fast: true),
      Leg(name: "sink to the ground", pose: CameraPose(x: 0, z: 30, rise: 2, angle: 0, pitch: 0.4, distance: 30), keys: [12]),
      Leg(name: "sink into the castle", pose: CameraPose(x: 0, z: -20, rise: 2, angle: 0, pitch: 0.6, distance: 40), keys: [12]),
      Leg(name: "sideways along the south wall", pose: CameraPose(x: -40, z: 4, rise: 3, angle: 0.2, pitch: 0.1, distance: 10), keys: [2]),
      Leg(name: "forward while looking round", pose: CameraPose(x: 0, z: 40, rise: 3, angle: 0, pitch: 0.2, distance: 30), keys: [13], turn: 6),
      Leg(name: "forward while looking down and up", pose: CameraPose(x: 20, z: 45, rise: 3, angle: 0, pitch: 0.2, distance: 30), keys: [13], dip: 5),
      Leg(name: "west shoulder low", pose: CameraPose(x: -84, z: 10, rise: 9, angle: 0, pitch: 0.1, distance: 12), keys: [13]),
      Leg(name: "stream gully low", pose: CameraPose(x: 88, z: 30, rise: 3, angle: 0, pitch: 0.1, distance: 12), keys: [13]),
      Leg(name: "to the far south edge", pose: CameraPose(x: 0, z: 60, rise: 6, angle: .pi, pitch: 0.2, distance: 60), keys: [13], fast: true),
    ]
    if Stand.flag("random") != nil {
      var seed = UInt64(Stand.number("random", 1))
      func r(_ a: Double, _ b: Double) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return a + (b - a) * Double(seed >> 33) / Double(1 << 31)
      }
      legs = (0..<60).map { i in
        let x = r(-130, 130), z = r(-150, 80)
        return Leg(name: "random \(i)", pose: CameraPose(x: x, z: z, rise: Double(groundHeight(Float(x), Float(z))) + r(1, 25), angle: r(-3.1, 3.1), pitch: r(-0.1, 1), distance: r(5, 120)),
          keys: [[13, 1, 0, 2, 14, 12][Int(r(0, 5.99))], [13, 2, 0, 14][Int(r(0, 3.99))]], fast: r(0, 1) > 0.6, seconds: 5, turn: r(-5, 5), dip: r(-2, 2))
      }
    }
    let dt = 1.0 / 60
    var bad = 0
    for leg in legs {
      g.flight.stop()
      f.fly(leg.pose)
      for k in leg.keys { g.flight.press(k) }
      g.flight.fast = leg.fast
      var last = f.eye.simdWorldPosition, front = f.eye.simdWorldFront, v = SIMD3<Float>.zero, first = true
      var jump: Float = 0, jumpAt = SIMD3<Float>(), jumpT = 0.0, kick: Float = 0, kickT = 0.0, kickAt = SIMD3<Float>(), spin: Float = 0, spinT = 0.0
      var under = 0, inside = 0, frames = 0, top: Float = 0, paceStep = 0.0, paceT = 0.0, oldDistance = f.distance, lowest: Float = 99
      let n = Int(leg.seconds / dt)
      var trace = ["t,x,y,z,ground,clear,distance,pace"]
      for i in 0..<(n + 60) {
        if i == n { for k in leg.keys { g.flight.release(k) } }
        if i < n, leg.turn != 0 || leg.dip != 0 { g.look(leg.turn, leg.dip * sin(Double(i) * 0.05)) }
        #if FLOOR
        if g.flight.active { f.fly(g.flight.update(f.pose, dt: dt, floor: f.cameraFloor)) }
        #else
        if g.flight.active { f.fly(g.flight.update(f.pose, dt: dt)) }
        #endif
        let p = f.eye.simdWorldPosition, look = f.eye.simdWorldFront
        let step = p - last, now = step / Float(dt)
        frames += 1
        if !first {
          top = max(top, simd_length(now))
          let change = simd_length(now - v)
          if change > kick { kick = change; kickT = Double(i) * dt; kickAt = p }
          if simd_length(step) > jump { jump = simd_length(step); jumpT = Double(i) * dt; jumpAt = p }
          let bend = acos(min(1, max(-1, simd_dot(front, look)))) * 180 / .pi
          let own = Float(abs(leg.turn) + abs(leg.dip)) * 0.0045 * 180 / .pi
          if bend - own > spin { spin = bend - own; spinT = Double(i) * dt }
          let leap = abs(f.distance - oldDistance) / max(1, min(f.distance, oldDistance))
          if leap > paceStep { paceStep = leap; paceT = Double(i) * dt }
        }
        oldDistance = f.distance
        let floor = groundHeight(p.x, p.z)
        trace.append(String(format: "%.3f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.1f", Double(i) * dt, p.x, p.y, p.z, floor, fortressClearance(x: Double(p.x), z: Double(p.z), margin: 0.8), f.distance, first ? 0 : simd_length(now)))
        lowest = min(lowest, p.y - floor)
        if p.y < floor + 0.6 { under += 1 }
        if Double(p.y) < fortressClearance(x: Double(p.x), z: Double(p.z), margin: 0.1) { inside += 1 }
        if let w = MotionProbe.insideWall(Double(p.x), Double(p.z), g.after), Double(p.y) < Stage.deck(w, Double(p.x), Double(p.z)) { inside += 1 }
        v = now
        last = p
        front = look
        first = false
      }
      let faulty = kick > 12 || spin > 1.5 || under > 0 || inside > 0
      if faulty { bad += 1 }
      if faulty, let folder = Stand.flag("out") {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? trace.joined(separator: "\n").write(toFile: folder + "/" + leg.name.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: ",", with: "") + ".csv", atomically: true, encoding: .utf8)
      }
      if faulty || legs.count < 30 {
        say(String(format: "%@ %@: top %.0f m/s, sharpest change %.1f m/s in one frame at %.2f s (%.0f %.0f %.0f), longest step %.2f m at %.2f s (%.0f %.0f %.0f), view snaps %.1f deg at %.2f s, look distance leaps %.0f%% at %.2f s, under ground %d, in walls %d of %d frames, lowest %.2f m",
          faulty ? "FAIL" : "ok  ", leg.name, top, kick, kickT, kickAt.x, kickAt.y, kickAt.z, jump, jumpT, jumpAt.x, jumpAt.y, jumpAt.z, spin, spinT, paceStep * 100, paceT, under, inside, frames, lowest))
      }
    }
    say("CAMERA legs with faults:", bad, "of", legs.count)
  }
}
