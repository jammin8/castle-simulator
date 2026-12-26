#if BEASTS && FILM && JOINED
import Cocoa
import SceneKit
import simd
@testable import vesper

@MainActor
enum Wild {
  static var log: FileHandle?
  static var next = 0.0
  static var known = Set<String>()
  static var floating = [Int: (count: Int, worst: Double)]()
  static var jumps = [Int: (count: Int, worst: Double)]()
  static var before = [Int: (clock: Double, at: SIMD3<Double>, act: Beasts.Act)]()
  static var framed = [Int: Double]()

  static func begin(_ folder: String) {
    FileManager.default.createFile(atPath: "\(folder)/beasts.csv", contents: "clock,id,kind,act,visible,x,y,z,ground,over,speed,shown,distance,size,health,alight,onGround,touch\n".data(using: .utf8))
    log = FileHandle(forWritingAtPath: "\(folder)/beasts.csv")
    log?.seekToEndOfFile()
  }

  static func name(_ b: Beasts.Pose) -> String { Beasts.roster.indices.contains(b.id) ? Beasts.roster[b.id].name : "\(b.kind) \(b.id)" }

  static func beat(_ g: Game) -> Bool {
    let now = CACurrentMediaTime()
    guard let log, now >= next, let link = g.muster?.beasts, !g.menu else { return false }
    next = now + 0.25
    let e = g.field.eye, back = simd_double4x4(Reel.SCNMatrix4ToDouble(e.worldTransform)).inverse, lens = Double(e.camera?.fieldOfView ?? 48)
    let ty = tan(lens * .pi / 360), tx = ty * Double(g.field.bounds.width / max(1, g.field.bounds.height))
    var lines = "", fresh = false
    for b in link.poses(at: g.elapsed) {
      let at = SIMD3(b.position.x, b.position.y, b.position.z), soil = Double(groundHeight(Float(at.x), Float(at.z))), c = back * SIMD4(at + SIMD3(0, 1.5, 0), 1), d = -c.z
      let inside = b.visible && d > 0.5 && abs(c.x) < tx * d && abs(c.y) < ty * d, pace = sqrt((b.velocity * b.velocity).sum())
      let size = 2.0 / max(0.01, ty * d)
      if b.visible {
        let key = "\(b.kind) \(b.act)"
        if known.insert(key).inserted {
          fresh = true
          say(String(format: "FIRST %@ (%@) at battle %.0f s, %@, %.1f m over the ground, %.0f m from the eye", key, name(b), g.elapsed, inside ? "in the picture" : "out of the picture", at.y - soil, d))
        }
        if inside, size > 0.06 { framed[b.id, default: 0] += 0.25 }
        if [.walk, .push, .batter, .hurl, .maul, .tear, .run, .load, .idle].contains(b.act), !(b.kind.flies && b.act == .idle) {
          let gap = abs(at.y - soil)
          if gap > 0.6 { let old = floating[b.id] ?? (0, 0); floating[b.id] = (old.count + 1, max(old.worst, gap)) }
        }
        if let was = before[b.id], g.elapsed > was.clock {
          let way = simd_length(at - was.at), most = max(60, pace * 2) * (g.elapsed - was.clock) + 1.5
          if way > most { let old = jumps[b.id] ?? (0, 0); jumps[b.id] = (old.count + 1, max(old.worst, way)); say(String(format: "JUMP %@ moved %.1f m in %.2f s at battle %.0f s (%@ to %@)", name(b), way, g.elapsed - was.clock, g.elapsed, "\(was.act)", "\(b.act)")) }
        }
        before[b.id] = (g.elapsed, at, b.act)
      } else { before[b.id] = nil }
      lines += String(format: "%.1f,%d,%@,%@,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.1f,%d,%.0f,%.3f,%.2f,%.2f,%.2f,%.2f\n", g.elapsed, b.id, "\(b.kind)", "\(b.act)", b.visible ? 1 : 0, at.x, at.y, at.z, soil, at.y - soil, pace, inside ? 1 : 0, d, size, b.health, b.alight, b.ground, b.touch)
    }
    log.write(lines.data(using: .utf8)!)
    return fresh
  }

  static func report() {
    try? log?.close()
    for b in Beasts.roster.indices {
      let n = Beasts.roster[b].name
      say(String(format: "BEAST %@ (%@): large enough in the picture for %.0f s; off the ground by over 0.6 m while on foot %d times, worst %.1f m; jumps %d, worst %.0f m", n, "\(Beasts.roster[b].kind)", framed[b] ?? 0, floating[b]?.count ?? 0, floating[b]?.worst ?? 0, jumps[b]?.count ?? 0, jumps[b]?.worst ?? 0))
    }
  }
}
#endif
