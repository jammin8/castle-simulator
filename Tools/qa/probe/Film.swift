import Cocoa
import SceneKit
import simd
@testable import vesper

enum Film {
  #if FILM
  struct Mark { var t: Double; var p: SIMD3<Double>; var f: SIMD3<Double>; var cut: Int; var lens: Double; var on: Bool; var near: Int; var low: Double; var wall: Bool; var pose: CameraPose }

  static func run() {
    let g = Stand.headless()
    Stand.night(g, seed: UInt64(Stand.number("seed", 7)), minute: Stand.number("minute", 0))
    g.sound.volume = 0
    let hands = Hands(g)
    var marks: [Mark] = []
    let began = CACurrentMediaTime()
    g.previous = began

    func step() {
      g.tick()
      let eye = g.field.eye, p = SIMD3<Double>(eye.simdWorldPosition), f = SIMD3<Double>(eye.simdWorldFront)
      let lens = Double(eye.camera?.fieldOfView ?? 48), half = cos((lens / 2 + 12) * .pi / 180)
      let s = g.field.stage ?? g.after
      let near = s.figures.filter { q in
        guard q.shown else { return false }
        let to = SIMD3(q.x, q.y + 1, q.z) - p, d = simd_length(to)
        return d < 120 && simd_dot(to / max(d, 0.1), f) > half
      }.count
      let wall = MotionProbe.insideWall(p.x, p.z, s).map { p.y < Stage.deck($0, p.x, p.z) } ?? false
      marks.append(Mark(t: CACurrentMediaTime() - began, p: p, f: f, cut: DirectorPart.live?.shot?.cut ?? -1, lens: lens, on: DirectorPart.live?.filming ?? false, near: near,
        low: p.y - Double(groundHeight(Float(p.x), Float(p.z))), wall: wall, pose: g.field.pose))
    }
    func roll(_ seconds: Double, _ each: ((Double) -> Void)? = nil) {
      let from = CACurrentMediaTime()
      var next = from
      while CACurrentMediaTime() - from < seconds {
        each?(CACurrentMediaTime() - from)
        step()
        next += 1.0 / 60
        RunLoop.main.run(until: Date(timeIntervalSinceNow: max(0.001, next - CACurrentMediaTime())))
      }
    }
    func moved(_ a: Mark, _ b: Mark) -> (Double, Double) {
      (simd_distance(a.p, b.p), acos(min(1, max(-1, simd_dot(a.f, b.f)))) * 180 / .pi)
    }

    let watch = Stand.number("seconds", 600)
    roll(watch)
    var shots: [(Double, Double, Int, Double, Double)] = [], open = marks[0], travel = 0.0, turned = 0.0
    var jumps: [(Double, Double, Double, SIMD3<Double>)] = [], fastest = (0.0, 0.0), spin = (0.0, 0.0), sharp = (0.0, 0.0)
    var empty = 0.0, off = 0.0, low = 0, walls = 0, lowest = (99.0, 0.0), v0 = SIMD3<Double>.zero, longEmpty = 0.0, emptyFor = 0.0
    for (a, b) in zip(marks, marks.dropFirst()) {
      let dt = max(0.004, b.t - a.t), m = moved(a, b)
      if b.near == 0 { empty += dt; emptyFor += dt; longEmpty = max(longEmpty, emptyFor) } else { emptyFor = 0 }
      if !b.on { off += dt }
      if b.low < 0.8 { low += 1 }
      if b.wall { walls += 1 }
      if b.low < lowest.0 { lowest = (b.low, b.t) }
      if b.cut != a.cut {
        shots.append((open.t, b.t - open.t, open.cut, travel, turned))
        open = b; travel = 0; turned = 0; v0 = .zero
        continue
      }
      travel += m.0; turned += m.1
      let v = (b.p - a.p) / dt
      if m.0 / dt > fastest.0 { fastest = (m.0 / dt, b.t) }
      if m.1 / dt > spin.0 { spin = (m.1 / dt, b.t) }
      if v0 != .zero, simd_length(v - v0) > sharp.0 { sharp = (simd_length(v - v0), b.t) }
      if m.0 > 1.2 || m.1 > 4 { jumps.append((b.t, m.0, m.1, b.p)) }
      v0 = v
    }
    shots.append((open.t, marks.last!.t - open.t, open.cut, travel, turned))
    let long = shots.map(\.1)
    say(String(format: "FILM %.0f s untouched, %d updates, battle %.0f to %.0f s", watch, marks.count, Stand.number("minute", 0) * 60, g.elapsed))
    say(String(format: "views %d, length p5 %.1f p50 %.1f p95 %.1f shortest %.1f longest %.1f s; under 20 s: %d", shots.count, pct(long, 0.05), pct(long, 0.5), pct(long, 0.95), long.min()!, long.max()!, long.filter { $0 < 20 }.count))
    say(String(format: "within a view: fastest %.1f m/s at %.1f s, fastest turn %.0f deg/s at %.1f s, sharpest change %.1f m/s at %.1f s, jumps over 1.2 m or 4 degrees: %d", fastest.0, fastest.1, spin.0, spin.1, sharp.0, sharp.1, jumps.count))
    for j in jumps.sorted(by: { $0.1 + $0.2 / 4 > $1.1 + $1.2 / 4 }).prefix(8) { say(String(format: "  jump at %.2f s: %.2f m, %.1f degrees, at (%.0f %.0f %.0f)", j.0, j.1, j.2, j.3.x, j.3.y, j.3.z)) }
    say(String(format: "nobody within 120 m in the picture: %.0f%% of the time, longest %.1f s; film off %.1f s; under 0.8 m from the ground %d updates, lowest %.2f m at %.1f s; inside walls %d updates", 100 * empty / watch, longEmpty, off, low, lowest.0, lowest.1, walls))
    for s in shots { say(String(format: "  view %d from %.1f s for %.1f s, travelled %.0f m, turned %.0f degrees", s.2, s.0, s.1, s.3, s.4)) }

    say("SPACE")
    var from = marks.count - 1
    let frozen = g.elapsed
    hands.press(49, " ")
    roll(4)
    var span = marks[from...]
    var drift = moved(span.first!, span.last!)
    say(String(format: "after Space: paused %@, battle went on %.2f s, camera drifted %.2f m and %.1f degrees in 4 s, largest step %.2f m", "\(g.paused)", g.elapsed - frozen, drift.0, drift.1, zip(span, span.dropFirst()).map { moved($0, $1).0 }.max()!))
    say("ORBIT while frozen")
    from = marks.count - 1
    let spot = CGPoint(x: 800, y: 460)
    hands.mouse(.rightMouseDown, spot)
    var way = 0.0
    roll(2) { t in
      let x = 260 * t / 2
      hands.mouse(.rightMouseDragged, CGPoint(x: spot.x + x, y: spot.y + 30 * t / 2))
      way = x
    }
    hands.mouse(.rightMouseUp, CGPoint(x: spot.x + way, y: spot.y + 30))
    hands.twist(20, spot)
    hands.twist(20, spot)
    roll(1)
    span = marks[from...]
    drift = moved(span.first!, span.last!)
    say(String(format: "right-drag and twist: turned %.1f degrees, moved %.2f m, largest single turn %.1f degrees; paused %@", drift.1, drift.0, zip(span, span.dropFirst()).map { moved($0, $1).1 }.max()!, "\(g.paused)"))
    from = marks.count - 1
    roll(3)
    drift = moved(marks[from], marks.last!)
    say(String(format: "left alone while frozen, 3 s: moved %.2f m, %.1f degrees", drift.0, drift.1))
    say("RESUME")
    from = marks.count - 1
    let at = marks.last!.t, clock = g.elapsed
    hands.press(49, " ")
    roll(25)
    let after = Array(marks[from...])
    say(String(format: "after Space: paused %@, battle ran %.1f s in 25 s", "\(g.paused)", g.elapsed - clock))
    if let i = after.firstIndex(where: \.on) {
      say(String(format: "the film took the view back by itself %.1f s after resuming", after[i].t - at))
      let a = after[max(0, i - 1)], b = after[i], c = after.first { $0.t > b.t + 1 } ?? after.last!, one = moved(a, b), two = moved(a, c)
      say(String(format: "at that moment: %.2f m and %.1f degrees in one picture, %.1f m and %.0f degrees in the next second, same view number %@", one.0, one.1, two.0, two.1, "\(a.cut == b.cut)"))
    } else { say("the film did not take the view back in 25 s") }
    let before = after.prefix { !$0.on }
    if let a = before.first, let b = before.last { let d = moved(a, b); say(String(format: "until then the view moved %.2f m and %.1f degrees by itself", d.0, d.1)) }
  }
  #else
  static func run() { say("this build has no film camera wired in") }
  #endif
}
